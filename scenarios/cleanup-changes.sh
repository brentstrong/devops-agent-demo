#!/usr/bin/env bash
# Cancels (state=4) any open DevOpsDemo-related change requests left over from
# demo runs -- both the pre-staged authorized CHG (scenario-3-authorized-change)
# and any emergency CHG the agent filed during workflow 2. Uses the same
# Secrets Manager creds + Table API pattern as end-of-demo-check.sh.
# Safe to run any time; it only touches active change_request rows whose
# short_description mentions "Orders API" or "DevOpsDemo".
set -euo pipefail
REGION=us-east-1

echo "==> Reading ServiceNow credentials from Secrets Manager (servicenow-mcp/credentials)"
SECRET_JSON=$(aws secretsmanager get-secret-value --secret-id servicenow-mcp/credentials \
  --query SecretString --output text --region $REGION)
if [ -z "$SECRET_JSON" ]; then
  echo "!! Could not read servicenow-mcp/credentials from Secrets Manager." >&2
  exit 1
fi

echo "==> Looking for open demo change requests..."
RESULT=$(python3 - "$SECRET_JSON" <<'PYEOF'
import json, sys, base64, urllib.request, urllib.parse

s = json.loads(sys.argv[1])
base = s["instance_url"].rstrip("/")

headers = {"Accept": "application/json", "Content-Type": "application/json"}
tok = base64.b64encode(f"{s.get('username','')}:{s.get('password','')}".encode()).decode()
if s.get("auth_type") == "oauth":
    # fetch a client-credentials token
    data = urllib.parse.urlencode({"grant_type": "client_credentials",
        "client_id": s["client_id"], "client_secret": s["client_secret"]}).encode()
    t = json.load(urllib.request.urlopen(urllib.request.Request(base + "/oauth_token.do", data=data)))
    headers["Authorization"] = f"Bearer {t['access_token']}"
else:
    headers["Authorization"] = f"Basic {tok}"

# Widened to mirror the incident net: agent-authored emergency CHGs may say
# only "order"/"checkout" (e.g. "Emergency change: revert checkout latency
# regression") and would slip past the two original arms.
query = ("active=true^short_descriptionLIKEOrders API^ORshort_descriptionLIKEDevOpsDemo"
         "^ORshort_descriptionLIKEorder^ORshort_descriptionLIKEcheckout")
url = (base + "/api/now/table/change_request?sysparm_query=" +
       urllib.parse.quote(query, safe="^=") +
       "&sysparm_fields=sys_id,number,short_description,state&sysparm_limit=50")
try:
    rows = json.load(urllib.request.urlopen(
        urllib.request.Request(url, headers=headers), timeout=30)).get("result", [])
    if not rows:
        print("NONE")
    for r in rows:
        patch = urllib.request.Request(
            base + f"/api/now/table/change_request/{r['sys_id']}",
            data=json.dumps({"state": "4"}).encode(),  # 4 = Canceled
            headers=headers, method="PATCH")
        upd = json.load(urllib.request.urlopen(patch, timeout=30))["result"]
        status = "CANCELED" if str(upd.get("state", "")) == "4" else f"STATE={upd.get('state')}"
        print(f"{status} {r['number']} {r['short_description'][:60]}")
except Exception as e:
    print(f"FAILED {e}")
PYEOF
)

if echo "$RESULT" | grep -q '^FAILED'; then
  echo "!! Change cleanup FAILED:" >&2
  echo "!! $RESULT" >&2
  exit 1
elif [ "$RESULT" = "NONE" ]; then
  echo "==> No open demo change requests found. Nothing to cancel."
else
  echo "$RESULT" | sed 's/^/    /'
  if echo "$RESULT" | grep -qv '^CANCELED'; then
    echo "!! Some change requests did not reach state=4 (Canceled) -- the change" >&2
    echo "!! state model may require intermediate states. Cancel them manually in" >&2
    echo "!! ServiceNow or from Quick." >&2
    exit 1
  fi
  echo "==> All open demo change requests canceled."
fi
