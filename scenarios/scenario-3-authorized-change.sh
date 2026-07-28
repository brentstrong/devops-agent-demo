#!/usr/bin/env bash
# Scenario 3, variant A -- AUTHORIZED CHANGE: file an approved ServiceNow
# change request that covers today's processing-time tuning on the orders API,
# THEN apply the config change (via scenario-3-slow-orders.sh). During the
# investigation the agent should find this CHG, recognize the config change was
# planned/approved, and read the CHG's OWN backout_plan back as the remediation
# -- "the plan had an unintended side effect", not a rogue-actor story.
#
# TIMEZONE NOTE: the ServiceNow PDI stores/returns change times in
# America/Los_Angeles (UTC-7) while CloudTrail/CloudWatch are UTC. We sidestep
# the mismatch with a FULL-DAY window (PDI-local today 00:00:00 -> 23:59:59)
# plus CONTENT corroboration -- the CHG names the function and the env var.
# Day/multi-hour-window granularity is correct ITIL behavior; real change
# windows are hours long anyway.
#
# Cleanup: ./scenario-3-restore.sh (the config) + ./cleanup-changes.sh (the CHG).
set -euo pipefail
cd "$(dirname "$0")"
REGION=us-east-1
FUNCTION=DevOpsDemo-orders-api

echo "==> Reading ServiceNow credentials from Secrets Manager (servicenow-mcp/credentials)"
SECRET_JSON=$(aws secretsmanager get-secret-value --secret-id servicenow-mcp/credentials \
  --query SecretString --output text --region $REGION)
if [ -z "$SECRET_JSON" ]; then
  echo "!! Could not read servicenow-mcp/credentials from Secrets Manager." >&2
  exit 1
fi

echo "==> Filing the change request (type=normal, approval=approved; state stays New — the PDI blocks Table-API state transitions; full-day window)"
CHG_OUT=$(python3 - "$SECRET_JSON" <<'PYEOF'
import json, sys, base64, urllib.request, urllib.parse
from datetime import datetime, timedelta, timezone

# Full-day window computed in the PDI's own timezone (America/Los_Angeles) so
# the window brackets "now" no matter how UTC and PDI-local days straddle.
try:
    from zoneinfo import ZoneInfo
    day = datetime.now(ZoneInfo("America/Los_Angeles")).strftime("%Y-%m-%d")
except Exception:
    # Fallback only if zoneinfo is unavailable; assumes PDT (UTC-7). In PST
    # season this is off by an hour and only matters within ~1h of PDI midnight.
    day = (datetime.now(timezone.utc) - timedelta(hours=7)).strftime("%Y-%m-%d")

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

payload = {
    "short_description": "Orders API processing-time tuning - raise PROCESSING_TIME_SECONDS on DevOpsDemo-orders-api",
    "type": "normal",
    # ServiceNow's Change state model rejects Table-API state transitions
    # (New -> Implement etc. all 403, even as admin), so we convey "authorized"
    # via the approval field, which IS writable at insert. The record stays in
    # state New; approval=approved is exactly what "authorized" means in ITIL.
    "approval": "approved",
    "start_date": f"{day} 00:00:00",
    "end_date": f"{day} 23:59:59",
    "category": "Software",
    "risk": "3",
    "impact": "3",
    "description": ("Planned tuning of the orders processing pipeline. Raise the "
        "PROCESSING_TIME_SECONDS environment variable on the Lambda function "
        "DevOpsDemo-orders-api (us-east-1) from 1.2 to 9 via "
        "update-function-configuration to enable the extended fraud/inventory "
        "verification pass during order processing."),
    "justification": ("Extended verification pass requires more per-order processing "
        "time; approved as part of the orders-platform tuning effort."),
    "implementation_plan": ("During the change window, raise PROCESSING_TIME_SECONDS "
        "on Lambda function DevOpsDemo-orders-api from 1.2 to 9 using "
        "aws lambda update-function-configuration (direct configuration change, "
        "no code deploy). Confirm LastUpdateStatus=Successful."),
    "backout_plan": ("Set PROCESSING_TIME_SECONDS back to 1.2 on DevOpsDemo-orders-api "
        "via aws lambda update-function-configuration."),
    "test_plan": ("After the change, place a test order and confirm it completes "
        "successfully; monitor the Lambda Duration metric and order success rate "
        "for one hour."),
}

try:
    req = urllib.request.Request(base + "/api/now/table/change_request",
        data=json.dumps(payload).encode(), headers=headers, method="POST")
    r = json.load(urllib.request.urlopen(req, timeout=30))["result"]
    number, sys_id, approval = r["number"], r["sys_id"], str(r.get("approval", ""))
    print(f"OK {number} {sys_id} {approval} {day}")
except Exception as e:
    body = getattr(e, "read", lambda: b"")()
    print(f"FAILED {e} :: {body[:200]}")
PYEOF
)

if ! echo "$CHG_OUT" | grep -q '^OK '; then
  echo "!! Change request creation FAILED -- nothing was changed in AWS." >&2
  echo "!! $CHG_OUT" >&2
  exit 1
fi
CHG_NUMBER=$(echo "$CHG_OUT" | awk '/^OK /{print $2}')
CHG_APPROVAL=$(echo "$CHG_OUT" | awk '/^OK /{print $4}')
CHG_DAY=$(echo "$CHG_OUT" | awk '/^OK /{print $5}')

echo
echo "============================================================"
echo "==> CHANGE REQUEST FILED: $CHG_NUMBER"
echo "==>   type:     normal,  approval: $CHG_APPROVAL"
echo "==>   window:   $CHG_DAY 00:00:00 -> 23:59:59 (PDI local time)"
echo "==>   backout:  set PROCESSING_TIME_SECONDS back to 1.2"
echo "============================================================"
if [ "$CHG_APPROVAL" != "approved" ]; then
  echo "!! WARNING: CHG approval is '$CHG_APPROVAL', expected 'approved'." >&2
  echo "!! Verify in ServiceNow that $CHG_NUMBER shows as approved." >&2
fi

echo
echo "==> Now applying the config change itself (scenario-3-slow-orders.sh)..."
./scenario-3-slow-orders.sh

echo
echo "==> AUTHORIZED-CHANGE variant staged. During the investigation the agent"
echo "    should find $CHG_NUMBER covering today's window and naming this"
echo "    function + env var, conclude the change was PLANNED AND APPROVED,"
echo "    and read the CHG's own backout_plan back as the remediation."
echo "==> Cleanup afterwards: ./scenario-3-restore.sh then ./cleanup-changes.sh"
