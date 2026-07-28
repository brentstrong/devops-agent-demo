#!/usr/bin/env bash
# Scenario 3, variant B -- UNAUTHORIZED / OUT-OF-PROCESS CHANGE: apply the
# latency config change with NO ServiceNow change request. This is literally
# scenario-3-slow-orders.sh's behavior; this wrapper exists to make the demo
# intent explicit next to the authorized variant.
#
# The wow: after correlating the Duration step change with the CloudTrail
# UpdateFunctionConfiguration event, the agent checks ServiceNow, finds NO
# change request covering the window or naming the orders API, and raises a
# GOVERNANCE flag -- "this change was made outside the change process."
#
# Before running: ./cleanup-changes.sh (a leftover CHG from a previous
# authorized-variant run would make the agent find an approval that shouldn't
# exist and wreck the governance beat). A PREFLIGHT GUARD below enforces this:
# if ANY active demo CHG exists (the authorized variant's approved full-day CHG
# names this same function and env var, so it matches the agent's correlation
# on all three dimensions), this script aborts instead of silently inverting
# the governance beat into a false "authorized" conclusion.
set -euo pipefail
cd "$(dirname "$0")"
REGION=us-east-1

echo "==> PREFLIGHT: checking ServiceNow for stale active demo change requests..."
SECRET_JSON=$(aws secretsmanager get-secret-value --secret-id servicenow-mcp/credentials \
  --query SecretString --output text --region $REGION 2>/dev/null || echo "")
if [ -z "$SECRET_JSON" ]; then
  echo "!! Could not read servicenow-mcp/credentials from Secrets Manager -- cannot" >&2
  echo "!! verify no stale CHG covers today. Aborting (a leftover approved CHG would" >&2
  echo "!! make the agent wrongly declare this change authorized)." >&2
  exit 1
fi

STALE_CHGS=$(python3 - "$SECRET_JSON" <<'PYEOF'
import json, sys, base64, urllib.request, urllib.parse

s = json.loads(sys.argv[1])
base = s["instance_url"].rstrip("/")

headers = {"Accept": "application/json"}
tok = base64.b64encode(f"{s.get('username','')}:{s.get('password','')}".encode()).decode()
if s.get("auth_type") == "oauth":
    # fetch a client-credentials token
    data = urllib.parse.urlencode({"grant_type": "client_credentials",
        "client_id": s["client_id"], "client_secret": s["client_secret"]}).encode()
    t = json.load(urllib.request.urlopen(urllib.request.Request(base + "/oauth_token.do", data=data)))
    headers["Authorization"] = f"Bearer {t['access_token']}"
else:
    headers["Authorization"] = f"Basic {tok}"

# Same widened net as cleanup-changes.sh / end-of-demo-check.sh section 6 --
# also catches agent-authored emergency CHGs that mention order/checkout.
query = ("active=true^short_descriptionLIKEOrders API^ORshort_descriptionLIKEDevOpsDemo"
         "^ORshort_descriptionLIKEorder^ORshort_descriptionLIKEcheckout")
url = (base + "/api/now/table/change_request?sysparm_query=" +
       urllib.parse.quote(query, safe="^=") +
       "&sysparm_fields=number,short_description&sysparm_limit=10")
try:
    rows = json.load(urllib.request.urlopen(
        urllib.request.Request(url, headers=headers), timeout=30)).get("result", [])
    if not rows:
        print("NONE")
    for r in rows:
        print(f"{r['number']} {r['short_description'][:60]}")
except Exception as e:
    print(f"CHECK_FAILED {e}")
PYEOF
)

if echo "$STALE_CHGS" | grep -q '^CHECK_FAILED'; then
  echo "!! Stale-CHG preflight check FAILED -- aborting rather than risking a" >&2
  echo "!! leftover approved CHG falsely authorizing this change:" >&2
  echo "!! $STALE_CHGS" >&2
  exit 1
elif [ "$STALE_CHGS" != "NONE" ]; then
  CHG_LIST=$(echo "$STALE_CHGS" | awk '{print $1}' | paste -sd, -)
  echo "!! Active demo CHG(s) found ($CHG_LIST) — run ./cleanup-changes.sh first" >&2
  echo "!! or the unauthorized variant will falsely correlate." >&2
  echo "$STALE_CHGS" | sed 's/^/!!   /' >&2
  exit 1
fi
echo "==> Preflight OK: no active demo change requests."

echo "============================================================"
echo "==> UNAUTHORIZED-CHANGE VARIANT"
echo "==> No change request will be filed -- this simulates an"
echo "==> out-of-process change the agent should flag: CloudTrail"
echo "==> shows WHO changed WHAT and WHEN, but ServiceNow has no"
echo "==> approved change request covering it."
echo "============================================================"
echo "(Preflight above verified no stale CHG covers today.)"
echo

./scenario-3-slow-orders.sh

echo
echo "==> OUT-OF-PROCESS variant staged. During the investigation the agent"
echo "    should search ServiceNow change requests, find nothing covering this"
echo "    change, and flag it as made outside the change-management process."
