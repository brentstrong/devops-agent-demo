#!/usr/bin/env bash
# Scenario 1: traffic surge -> Lambda throttling -> alarm -> ServiceNow incident.
# The DevOps agent should diagnose "reserved concurrency exceeded by a traffic
# surge" and recommend a capacity fix (NOT a rollback). ~2-4 min to alarm.
set -euo pipefail
REGION=us-east-1

echo "==> Sending order surge (3 bursts of 200 async orders)"
for i in 1 2 3; do
  aws lambda invoke --function-name DevOpsDemo-orders-traffic-gen \
    --invocation-type Event \
    --payload '{"burst": 200}' --cli-binary-format raw-in-base64-out \
    --region $REGION /dev/null
  sleep 20
done

echo "==> Surge sent. Watch the alarm:"
echo "aws cloudwatch describe-alarms --alarm-names DevOpsDemo-OrdersAPI-Throttles --query 'MetricAlarms[0].StateValue' --region $REGION"
echo "A ServiceNow incident will be auto-created when it fires."
