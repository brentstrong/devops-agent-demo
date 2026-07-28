#!/usr/bin/env bash
# Recovery for scenario 3: set PROCESSING_TIME_SECONDS back to 1.2 the same way
# it was changed (direct config update, no deploy). Fail-loud like the
# slow-orders script. Note this restore is itself a CloudTrail
# UpdateFunctionConfiguration event -- run it AFTER the investigation segment.
set -euo pipefail
REGION=us-east-1
FUNCTION=DevOpsDemo-orders-api

echo "==> Restoring PROCESSING_TIME_SECONDS=1.2 on $FUNCTION"
# Read-modify-write: merge into the existing env map so future vars survive
VARS=$(aws lambda get-function-configuration --function-name $FUNCTION \
  --query 'Environment.Variables' --output json --region $REGION)
MERGED=$(echo "$VARS" | python3 -c 'import json,sys; v=json.load(sys.stdin) or {}; v["PROCESSING_TIME_SECONDS"]="1.2"; print(json.dumps({"Variables":v}))')
aws lambda update-function-configuration --function-name $FUNCTION \
  --environment "$MERGED" \
  --region $REGION >/dev/null

echo "==> Waiting for the config update to apply..."
STATUS=""
for _ in $(seq 1 20); do
  STATUS=$(aws lambda get-function-configuration --function-name $FUNCTION \
    --query LastUpdateStatus --output text --region $REGION)
  [ "$STATUS" = "Successful" ] && break
  if [ "$STATUS" = "Failed" ]; then
    echo "!! Config update FAILED (LastUpdateStatus=Failed). Function is still slow." >&2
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
if [ "$VALUE" != "1.2" ]; then
  echo "!! Expected PROCESSING_TIME_SECONDS=1.2 but function has '$VALUE'." >&2
  exit 1
fi
echo "==> Restored: PROCESSING_TIME_SECONDS=$VALUE. Orders return to ~1.2s on the"
echo "    next traffic cycle (~1 min)."
