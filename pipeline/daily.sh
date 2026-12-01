#!/bin/zsh
# What the daily schedule runs: build the news file, then publish it.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p out
{
  echo "=== $(date) ==="
  ./run.sh
  ./publish.sh
} >> out/daily.log 2>&1
