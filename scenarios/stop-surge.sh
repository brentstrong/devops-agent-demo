#!/usr/bin/env bash
# Signals a running scenario-1-load-surge.sh loop to stop after its current burst.
touch /tmp/devops-demo-stop-surge
echo "Stop flag set; the surge loop will exit within ~45s. Alarm clears ~5 min later."
