#!/bin/bash
# Fails if the running Sol leaks Mach ports while idle, or already holds far too many. Takes
# 62 s, so it always covers two ticks of the 30 s menu bar timer, whose leak once made Sol
# unusably slow (see FORK.md).
set -euo pipefail

app=${SOL_APP:-/Applications/Sol.app}
max_ports=2000 # a healthy Sol holds a few hundred

pid=$(pgrep -x sol) || { echo "Sol is not running"; exit 1; }

# After an install the old process may still be the one running. Don't test that by mistake.
started=$(date -j -f "%a %b %d %T %Y" "$(LC_ALL=C ps -o lstart= -p "$pid" | xargs)" +%s)
installed=$(stat -f %m "$app/Contents/MacOS/sol")
if [ "$started" -lt "$installed" ]; then
  echo "STALE: the running Sol (pid $pid) started before $app was installed. Quit it and reopen."
  exit 1
fi

ports() { lsmp -p "$pid" 2>/dev/null | grep -c '^0x'; }

first=$(ports)
if [ "$first" -gt "$max_ports" ]; then
  echo "LEAK: Sol already holds $first Mach ports."
  exit 1
fi
sleep 62
last=$(ports)
echo "Mach ports: $first -> $last over 62 s"
# The old bug leaked 3 per tick, so 6 or more here.
if [ $((last - first)) -ge 5 ]; then
  echo "LEAK: Sol gained $((last - first)) ports while idle."
  exit 1
fi
