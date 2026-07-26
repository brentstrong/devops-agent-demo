#!/usr/bin/env bash
# Scenario 2: a plausible-looking commit ("fraud screening for orders") ships a
# bug -- it reads order["shipping_address"], which checkout traffic doesn't
# send. Every order then fails with a KeyError, the error-rate alarm fires, and
# a ServiceNow incident is created. The DevOps agent should correlate the
# errors with this commit in GitHub. ~4-6 min from push to incident.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! git diff --quiet; then
  echo "Working tree not clean; commit or stash first." >&2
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
assert anchor in src, "anchor not found"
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

echo "==> Pushed. The Deploy Orders Application workflow is now deploying it."
echo "==> Errors begin on the next traffic cycle after deploy (~3-4 min)."
echo "Watch: aws cloudwatch describe-alarms --alarm-names DevOpsDemo-OrdersAPI-HighErrorRate --query 'MetricAlarms[0].StateValue' --region us-east-1"
