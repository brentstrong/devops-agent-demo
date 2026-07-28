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

echo "== 5. Reminder =="
echo "  - Close any open 'AWS CloudWatch Alarm: DevOpsDemo*' incidents in ServiceNow"
echo "    (each OK->ALARM transition creates a NEW incident, so a flapping alarm"
echo "    creates several)."
echo "  - Optional quiet mode between demo days:"
echo "    aws events disable-rule --name DevOpsDemo-orders-traffic-schedule --region $REGION"

[ "$PROBLEMS" -eq 0 ] && echo "== ALL CLEAR ==" || echo "== ISSUES FOUND — fix before next demo =="
exit $PROBLEMS
