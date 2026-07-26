#!/usr/bin/env bash
# Recovery for scenario 2: revert the fraud-screening commit and let GitHub
# Actions redeploy the healthy version. Fail-loud like the bad-deploy script.
set -euo pipefail
cd "$(dirname "$0")/.."
REGION=us-east-1

# Find the most recent NON-revert fraud-screening commit (a prior run's
# "Revert \"Add fraud screening...\"" subject also contains the phrase).
COMMIT=$(git log -10 --format='%H %s' | awk '$2 == "Add" && /Add fraud screening/ && !/Revert/ {print $1; exit}')
if [[ -z "${COMMIT:-}" ]]; then
  echo "No fraud-screening commit found in the last 10 commits." >&2
  exit 1
fi

echo "==> Reverting $COMMIT"
git revert --no-edit "$COMMIT"
git push origin main

echo "==> Watching the redeploy..."
sleep 15
RUN_ID=$(gh run list --workflow=deploy-orders.yml --limit 1 --json databaseId --jq '.[0].databaseId')
if ! gh run watch "$RUN_ID" --exit-status --interval 15; then
  echo "!! Revert deploy FAILED (run $RUN_ID) — function is still broken." >&2
  exit 1
fi
echo "==> Healthy version redeployed. Error alarm returns to OK within ~5 min."