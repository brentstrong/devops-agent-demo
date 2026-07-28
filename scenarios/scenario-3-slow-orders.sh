#!/usr/bin/env bash
# Scenario 3: an "operator" changes the Lambda configuration directly, setting
# PROCESSING_TIME_SECONDS from 1.2 to 9. Orders still SUCCEED -- no errors, and
# no throttling either (4 orders/min at 9s each is ~0.6 avg concurrency vs the
# reserved limit of 5) -- so NO alarm fires and NO ticket is auto-created. Only
# users feel it: order confirmation takes ~9s instead of ~1s. The analyst
# reports "orders are running really slowly" via Quick; the agent finds no
# existing ticket, creates one, and should correlate the Duration metric step
# change (1200ms -> 9000ms) with the CloudTrail UpdateFunctionConfiguration
# event recorded at the exact same minute, by a named principal.
#
# Recovery: ./scenarios/scenario-3-restore.sh
# Timing: config change live in seconds; users feel it on the next traffic
# cycle (~1 min); the Duration step shows in the metric within 1-2 min.
# BUT CloudTrail Event history (the attribution evidence) can lag 5-15 min —
# run this >=15 min before the on-stage investigation and verify the event
# is visible (see the TIMING note this script prints at the end).
set -euo pipefail
REGION=us-east-1
FUNCTION=DevOpsDemo-orders-api

CALLER=$(aws sts get-caller-identity --query Arn --output text)
echo "==> Setting PROCESSING_TIME_SECONDS=9 on $FUNCTION (direct config change, no deploy)"
echo "==> Acting as: $CALLER"
# Read-modify-write: merge into the existing env map so future vars survive
VARS=$(aws lambda get-function-configuration --function-name $FUNCTION \
  --query 'Environment.Variables' --output json --region $REGION)
MERGED=$(echo "$VARS" | python3 -c 'import json,sys; v=json.load(sys.stdin) or {}; v["PROCESSING_TIME_SECONDS"]="9"; print(json.dumps({"Variables":v}))')
aws lambda update-function-configuration --function-name $FUNCTION \
  --environment "$MERGED" \
  --region $REGION >/dev/null
echo "==> UpdateFunctionConfiguration issued at $(date -u +%Y-%m-%dT%H:%M:%SZ) (UTC)."
echo "    CloudTrail records this exact call, timestamp, and principal -- that is"
echo "    the attribution evidence the agent should surface."

echo "==> Waiting for the config update to apply..."
STATUS=""
for _ in $(seq 1 20); do
  STATUS=$(aws lambda get-function-configuration --function-name $FUNCTION \
    --query LastUpdateStatus --output text --region $REGION)
  [ "$STATUS" = "Successful" ] && break
  if [ "$STATUS" = "Failed" ]; then
    echo "!! Config update FAILED (LastUpdateStatus=Failed). Latency change is NOT live." >&2
    exit 1
  fi
  sleep 3
done
if [ "$STATUS" != "Successful" ]; then
  echo "!! Config update did not reach Successful within ~60s (LastUpdateStatus=$STATUS)." >&2
  exit 1
fi

VALUE=$(aws lambda get-function-configuration --function-name $FUNCTION \
  --query 'Environment.Variables.PROCESSING_TIME_SECONDS' --output text --region $REGION)
if [ "$VALUE" != "9" ]; then
  echo "!! Expected PROCESSING_TIME_SECONDS=9 but function has '$VALUE'." >&2
  exit 1
fi
echo "==> Config is live: PROCESSING_TIME_SECONDS=$VALUE"

echo "==> Expected effect: every order now takes ~9s (was ~1.2s). Orders still"
echo "    SUCCEED -- no errors, no throttles -- so NO alarm fires and NO ticket"
echo "    is auto-created. Users notice within ~1 min (next traffic cycle)."
echo 'Verify: aws cloudwatch get-metric-statistics --namespace AWS/Lambda --metric-name Duration --dimensions Name=FunctionName,Value=DevOpsDemo-orders-api --statistics Average --period 60 --start-time $(date -u -v-15M +%Y-%m-%dT%H:%M:%SZ) --end-time $(date -u +%Y-%m-%dT%H:%M:%SZ) --region us-east-1'
echo
echo "!! TIMING: CloudTrail Event history can lag 5-15 minutes behind the API"
echo "   call. Run this script AT LEAST 15 MINUTES before the on-stage"
echo "   investigation, and confirm the event is visible first:"
echo '   aws cloudtrail lookup-events --lookup-attributes AttributeKey=ResourceName,AttributeValue=DevOpsDemo-orders-api --region us-east-1 --max-results 3'
echo
echo "!! CAVEAT: this is a direct config change. Any CloudFormation redeploy of"
echo "   devops-agent-orders-app (e.g. scenario 2's push or revert) will"
echo "   OVERWRITE it back to 1.2. Run ./scenarios/scenario-3-restore.sh before"
echo "   running scenario 2."
