#!/usr/bin/env bash
# Scenario 1: sustained traffic surge -> Lambda throttling -> alarm -> ServiceNow incident.
# The DevOps agent should diagnose "reserved concurrency exceeded by a traffic
# surge" and recommend a capacity fix (NOT a rollback).
#
# The surge is SUSTAINED (default 12 minutes) so the alarm stays in ALARM for
# the whole demo segment instead of self-healing while you talk. Stop early
# with Ctrl-C or: ./scenarios/stop-surge.sh
#
# Timing: first throttles ~1 min in; alarm ALARM in 2-4 min; incident <1 min later.
set -euo pipefail
REGION=us-east-1
DURATION_MIN="${1:-12}"
STOP_FLAG=/tmp/devops-demo-stop-surge
rm -f "$STOP_FLAG"
trap 'echo; echo "==> Surge stopped."; exit 0' INT

echo "==> Sustained order surge for ${DURATION_MIN} min (200 async orders every 45s)"
END=$(( $(date +%s) + DURATION_MIN * 60 ))
while [ "$(date +%s)" -lt "$END" ]; do
  if [ -f "$STOP_FLAG" ]; then rm -f "$STOP_FLAG"; echo "==> Stop flag seen; surge stopped."; exit 0; fi
  aws lambda invoke --function-name DevOpsDemo-orders-traffic-gen \
    --invocation-type Event \
    --payload '{"burst": 200}' --cli-binary-format raw-in-base64-out \
    --region $REGION /dev/null >/dev/null
  echo "$(date +%H:%M:%S) burst sent"
  sleep 45
done
echo "==> Surge window ended. Alarm should return to OK ~5 min after last burst."