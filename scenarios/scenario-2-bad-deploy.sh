#!/usr/bin/env bash
# Scenario 2: a plausible-looking commit ("fraud screening for orders") ships a
# bug -- it reads order["shipping_address"], which checkout traffic doesn't
# send. GitHub Actions deploys it, every order then fails with a KeyError, the
# error-rate alarm fires, and a ServiceNow incident is created. The DevOps
# agent should correlate the errors with this commit in GitHub.
#
# FAIL-LOUD: this script watches the Actions run and the stack until the bad
# version is actually deployed, and exits non-zero if anything stalls.
# Timing: push -> deploy ~2 min -> errors on next traffic cycle -> alarm ~1-2
# min -> incident <1 min. Budget ~6 min before you need the incident on stage.
set -euo pipefail
cd "$(dirname "$0")/.."
REGION=us-east-1

if ! git diff --quiet; then
  echo "Working tree not clean; commit or stash first." >&2
  exit 1
fi

# Guard: scenario 3's latency change must be restored first — the CFN redeploy
# this script triggers would silently reset it mid-story.
PTS=$(aws lambda get-function-configuration --function-name DevOpsDemo-orders-api \
  --query 'Environment.Variables.PROCESSING_TIME_SECONDS' --output text --region $REGION)
if [ "$PTS" != "1.2" ]; then
  echo "!! PROCESSING_TIME_SECONDS is '$PTS' (scenario 3 active?)." >&2
  echo "!! Run ./scenarios/scenario-3-restore.sh first, then re-run this." >&2
  exit 1
fi

echo "==> Applying the 'fraud screening' change to the orders API"
python3 - <<'EOF'
import re
path = "cloudformation/orders-app-stack.yaml"
src = open(path).read()

anchor = "              total = round("
addition = '''              # Fraud screening: verify shipping address matches cardholder region
              shipping = order["shipping_address"]
              region_ok = shipping.get("country", "US") in ("US", "CA")
              if not region_ok:
                  raise ValueError(f"order {order_id} failed region screening")

'''
assert anchor in src, "anchor not found (already patched?)"
src = src.replace(anchor, addition + anchor, 1)
open(path, "w").write(src)
print("patched", path)
EOF

git add cloudformation/orders-app-stack.yaml
git commit -m "Add fraud screening to order processing

Screen orders by verifying the shipping address country before payment
authorization, per the Q3 fraud-reduction initiative. Orders outside
US/CA are rejected before the payment call."
git push origin main

echo "==> Pushed. Waiting for the Deploy Orders Application workflow..."
sleep 15
RUN_ID=$(gh run list --workflow=deploy-orders.yml --limit 1 --json databaseId --jq '.[0].databaseId')
if ! gh run watch "$RUN_ID" --exit-status --interval 15; then
  echo "!! CI deploy FAILED (run $RUN_ID). The bad version is NOT live." >&2
  echo "!! Fix the pipeline or revert the commit before demoing." >&2
  exit 1
fi

STATUS=$(aws cloudformation describe-stacks --stack-name devops-agent-orders-app \
  --query 'Stacks[0].StackStatus' --output text --region $REGION)
echo "==> Deploy complete (stack: $STATUS). Errors begin on the next traffic cycle."
echo "Watch: aws cloudwatch describe-alarms --alarm-names DevOpsDemo-OrdersAPI-HighErrorRate --query 'MetricAlarms[0].StateValue' --region $REGION"