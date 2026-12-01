#!/bin/zsh
# Runs the whole news pipeline once: collect, select with Claude, build the feed file.
# The result is out/feed.json. Publishing it is a separate step: publish.sh (daily.sh runs both).
set -euo pipefail
cd "$(dirname "$0")"
export PATH="$HOME/.local/bin:/opt/homebrew/bin:$PATH"

python3 fetch.py
python3 pick.py
python3 finish.py
