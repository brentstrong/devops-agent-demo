#!/usr/bin/env bash
# Run this after EVERY demo session. Verifies the environment is back to a
# healthy baseline and tells you exactly what to fix if not.
set -uo pipefail
cd "$(dirname "$0")/.."
REGION=us-east-1
PROBLEMS=0

echo "== 1. Is the bug still in the deployed code? =="
if grep -q 'order\["shipping_address"\]' cloudformation/orders-app-stack.yaml; then
  echo "  ✗ Bad commit still on main — run ./scenarios/scenario-2-revert.sh"
  PROBLEMS=1
else
  git fetch -q origin main
  if ! git diff --quiet HEAD origin/main -- cloudformation/orders-app-stack.yaml 2>/dev/null; then
    echo "  ! Local checkout differs from origin/main — run: git pull"
  fi
  echo "  ✓ orders template is clean"
fi

echo "== 2. Alarms =="
aws cloudwatch describe-alarms \
  --alarm-names DevOpsDemo-OrdersAPI-Throttles DevOpsDemo-OrdersAPI-HighErrorRate \
  --query 'MetricAlarms[].{a:AlarmName,s:StateValue}' --output text --region $REGION |
while read -r name state; do
  if [ "$state" = "OK" ]; then echo "  ✓ $name OK"; else echo "  ✗ $name is $state"; fi
done
if aws cloudwatch describe-alarms --alarm-names DevOpsDemo-OrdersAPI-Throttles DevOpsDemo-OrdersAPI-HighErrorRate \
   --query 'MetricAlarms[?StateValue!=`OK`]' --output text --region $REGION | grep -q .; then
  echo "  (If the bug was just reverted, alarms clear ~5 min after the deploy.)"
  PROBLEMS=1
fi

echo "== 3. Surge still running? =="
if [ -f /tmp/devops-demo-stop-surge ]; then rm -f /tmp/devops-demo-stop-surge; fi
pgrep -f scenario-1-load-surge >/dev/null && { echo "  ✗ surge loop still running — ./scenarios/stop-surge.sh"; PROBLEMS=1; } || echo "  ✓ no surge loop running"

echo "== 4. Is the orders API back to normal speed? =="
PTS=$(aws lambda get-function-configuration --function-name DevOpsDemo-orders-api \
  --query 'Environment.Variables.PROCESSING_TIME_SECONDS' --output text --region $REGION)
if [ "$PTS" = "1.2" ]; then
  echo "  ✓ PROCESSING_TIME_SECONDS is 1.2"
else
  echo "  ✗ PROCESSING_TIME_SECONDS is '$PTS' — run ./scenarios/scenario-3-restore.sh"
  PROBLEMS=1
fi

echo "== 5. Open demo tickets in ServiceNow? =="
# Uses the same creds the alarm automation uses (Secrets Manager). Checks BOTH
# auto-created ("AWS CloudWatch Alarm: ...") and agent-created tickets that
# mention orders/checkout — stale open tickets break workflows 1/3's
# "agent searches and finds nothing" opening beat.
SECRET_JSON=$(aws secretsmanager get-secret-value --secret-id servicenow-mcp/credentials \
  --query SecretString --output text --region $REGION 2>/dev/null || echo "")
if [ -n "$SECRET_JSON" ]; then
  OPEN_TICKETS=$(python3 - "$SECRET_JSON" <<'PYEOF'
import json, sys, urllib.request, base64
s = json.loads(sys.argv[1])
url = (s["instance_url"].rstrip("/") +
  "/api/now/table/incident?sysparm_query=active=true^short_descriptionLIKEDevOpsDemo^ORshort_descriptionLIKEorder^ORshort_descriptionLIKEcheckout&sysparm_fields=number,short_description&sysparm_limit=10")
req = urllib.request.Request(url, headers={"Accept": "application/json"})
tok = base64.b64encode(f"{s.get('username','')}:{s.get('password','')}".encode()).decode()
if s.get("auth_type") == "oauth":
    # fetch a client-credentials token
    import urllib.parse
    data = urllib.parse.urlencode({"grant_type":"client_credentials","client_id":s["client_id"],"client_secret":s["client_secret"]}).encode()
    t = json.load(urllib.request.urlopen(urllib.request.Request(s["instance_url"].rstrip("/")+"/oauth_token.do", data=data)))
    req.add_header("Authorization", f"Bearer {t['access_token']}")
else:
    req.add_header("Authorization", f"Basic {tok}")
try:
    rows = json.load(urllib.request.urlopen(req, timeout=15)).get("result", [])
    for r in rows:
        print(f"{r['number']} {r['short_description'][:60]}")
except Exception as e:
    print("CHECK_FAILED")
    print(f"CHECK_FAILED {e}", file=sys.stderr)
PYEOF
)
  if echo "$OPEN_TICKETS" | grep -q CHECK_FAILED; then
    echo "  ! ticket check failed — verify manually in ServiceNow"
    PROBLEMS=1
  elif [ -n "$OPEN_TICKETS" ]; then
    echo "  ✗ open demo tickets found — close them (from Quick) before the next run:"
    echo "$OPEN_TICKETS" | sed 's/^/      /'
    PROBLEMS=1
  else
    echo "  ✓ no open demo tickets"
  fi
else
  echo "  ! could not read ServiceNow creds — check tickets manually"
  PROBLEMS=1
fi

echo "== 6. Open demo change requests in ServiceNow? =="
# Both scenario-3-authorized-change.sh's pre-staged CHG and any emergency CHG
# the agent filed during workflow 2 persist as active changes -- a stale open
# CHG covering "today" breaks the unauthorized-variant's governance beat.
if [ -n "$SECRET_JSON" ]; then
  OPEN_CHANGES=$(python3 - "$SECRET_JSON" <<'PYEOF'
import json, sys, urllib.request, urllib.parse, base64
s = json.loads(sys.argv[1])
# Widened to mirror the incident net (section 5): agent-authored emergency
# CHGs may say only "order"/"checkout" and would slip past the two original arms.
query = ("active=true^short_descriptionLIKEOrders API^ORshort_descriptionLIKEDevOpsDemo"
         "^ORshort_descriptionLIKEorder^ORshort_descriptionLIKEcheckout")
url = (s["instance_url"].rstrip("/") +
  "/api/now/table/change_request?sysparm_query=" + urllib.parse.quote(query, safe="^=") +
  "&sysparm_fields=number,short_description&sysparm_limit=10")
req = urllib.request.Request(url, headers={"Accept": "application/json"})
tok = base64.b64encode(f"{s.get('username','')}:{s.get('password','')}".encode()).decode()
if s.get("auth_type") == "oauth":
    # fetch a client-credentials token
    data = urllib.parse.urlencode({"grant_type":"client_credentials","client_id":s["client_id"],"client_secret":s["client_secret"]}).encode()
    t = json.load(urllib.request.urlopen(urllib.request.Request(s["instance_url"].rstrip("/")+"/oauth_token.do", data=data)))
    req.add_header("Authorization", f"Bearer {t['access_token']}")
else:
    req.add_header("Authorization", f"Basic {tok}")
try:
    rows = json.load(urllib.request.urlopen(req, timeout=15)).get("result", [])
    for r in rows:
        print(f"{r['number']} {r['short_description'][:60]}")
except Exception as e:
    print("CHECK_FAILED")
    print(f"CHECK_FAILED {e}", file=sys.stderr)
PYEOF
)
  if echo "$OPEN_CHANGES" | grep -q CHECK_FAILED; then
    echo "  ! change-request check failed — verify manually in ServiceNow"
    PROBLEMS=1
  elif [ -n "$OPEN_CHANGES" ]; then
    echo "  ✗ open demo change requests found — run ./scenarios/cleanup-changes.sh:"
    echo "$OPEN_CHANGES" | sed 's/^/      /'
    PROBLEMS=1
  else
    echo "  ✓ no open demo change requests"
  fi
else
  echo "  ! could not read ServiceNow creds — check change requests manually"
  PROBLEMS=1
fi

echo "== 7. Reminder =="
echo "  - Each alarm OK->ALARM transition creates a NEW auto-ticket; agent-created"
echo "    tickets (workflows 1/3) also persist until resolved."
echo "  - Optional quiet mode between demo days:"
echo "    aws events disable-rule --name DevOpsDemo-orders-traffic-schedule --region $REGION"

[ "$PROBLEMS" -eq 0 ] && echo "== ALL CLEAR ==" || echo "== ISSUES FOUND — fix before next demo =="
exit $PROBLEMS
