#!/bin/bash
# Fails if the running Sol leaks Mach ports while idle. Takes 62 s, so it always covers two
# ticks of the 30 s menu bar timer, whose leak once made Sol unusably slow (see FORK.md).
set -euo pipefail

pid=$(pgrep -x sol) || { echo "Sol is not running"; exit 1; }
ports() { lsmp -p "$pid" 2>/dev/null | grep -c '^0x'; }

first=$(ports)
sleep 62
last=$(ports)
echo "Mach ports: $first -> $last over 62 s"
# The old bug leaked 3 per tick, so 6 or more here.
if [ $((last - first)) -ge 5 ]; then
  echo "LEAK: Sol gained $((last - first)) ports while idle."
  exit 1
fi
