#!/bin/zsh
# What the schedule runs: build the news file, then publish it.
#
# The schedule calls this several times a day, because the Mac is often asleep or offline at
# any one time. The first call that has a network connection does the work; the later calls
# of the same day see the marker file and stop at once.
set -uo pipefail
cd "$(dirname "$0")"
mkdir -p out
today="$(date +%Y-%m-%d)"

if [[ "$(cat out/last-success 2>/dev/null)" == "$today" ]]; then
  exit 0
fi

# Wait up to five minutes for the network: a Mac that just woke up needs a moment.
online=0
for attempt in {1..30}; do
  if curl -s --max-time 5 -o /dev/null https://github.com; then online=1; break; fi
  sleep 10
done

{
  echo "=== $(date) ==="
  if (( ! online )); then
    echo "No network. Will try again at the next scheduled time."
    exit 0
  fi
  if ./run.sh && ./publish.sh; then
    echo "$today" > out/last-success
  else
    echo "Failed. Will try again at the next scheduled time."
  fi
} >> out/daily.log 2>&1
