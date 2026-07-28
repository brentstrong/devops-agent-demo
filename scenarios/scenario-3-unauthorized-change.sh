#!/usr/bin/env bash
# Scenario 3, variant B -- UNAUTHORIZED / OUT-OF-PROCESS CHANGE: apply the
# latency config change with NO ServiceNow change request. This is literally
# scenario-3-slow-orders.sh's behavior; this wrapper exists to make the demo
# intent explicit next to the authorized variant.
#
# The wow: after correlating the Duration step change with the CloudTrail
# UpdateFunctionConfiguration event, the agent checks ServiceNow, finds NO
# change request covering the window or naming the orders API, and raises a
# GOVERNANCE flag -- "this change was made outside the change process."
#
# Before running: ./cleanup-changes.sh (a leftover CHG from a previous
# authorized-variant run would make the agent find an approval that shouldn't
# exist and wreck the governance beat).
set -euo pipefail
cd "$(dirname "$0")"

echo "============================================================"
echo "==> UNAUTHORIZED-CHANGE VARIANT"
echo "==> No change request will be filed -- this simulates an"
echo "==> out-of-process change the agent should flag: CloudTrail"
echo "==> shows WHO changed WHAT and WHEN, but ServiceNow has no"
echo "==> approved change request covering it."
echo "============================================================"
echo "!! If a previous run used the authorized variant, run"
echo "!! ./cleanup-changes.sh FIRST so no stale CHG covers today."
echo

./scenario-3-slow-orders.sh

echo
echo "==> OUT-OF-PROCESS variant staged. During the investigation the agent"
echo "    should search ServiceNow change requests, find nothing covering this"
echo "    change, and flag it as made outside the change-management process."
