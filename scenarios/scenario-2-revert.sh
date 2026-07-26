#!/usr/bin/env bash
# Recovery for scenario 2: revert the fraud-screening commit and redeploy.
# Run after the demo (or live, as the "fix" step the agent recommends).
set -euo pipefail
cd "$(dirname "$0")/.."

COMMIT=$(git log --oneline -5 --format='%H %s' | awk '/Add fraud screening/ {print $1; exit}')
if [[ -z "${COMMIT:-}" ]]; then
  echo "No fraud-screening commit found in the last 5 commits." >&2
  exit 1
fi

echo "==> Reverting $COMMIT"
git revert --no-edit "$COMMIT"
git push origin main

echo "==> Revert pushed; deploy workflow is rolling the function back."
echo "==> The error alarm should return to OK within ~5 minutes."
