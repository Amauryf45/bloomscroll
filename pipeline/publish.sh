#!/bin/zsh
# Publishes out/feed.json to the public bloomscroll-feed GitHub repository, so that the iPhone can download it.
#
# To set up again on another Mac:
#   git clone -b feed git@github-perso:Amauryf45/bloomscroll-feed.git pipeline/feed-repo
# The file goes to the "feed" branch of that repository, which holds nothing else.
set -euo pipefail
cd "$(dirname "$0")"

if [[ ! -d feed-repo/.git ]]; then
  echo "pipeline/feed-repo is missing. Do the one-time setup first (see the README)." >&2
  exit 1
fi
if [[ ! -s out/feed.json ]]; then
  echo "out/feed.json is missing or empty. Run run.sh first." >&2
  exit 1
fi

cp out/feed.json feed-repo/feed.json
cd feed-repo
if [[ "$(git rev-parse --abbrev-ref HEAD)" != "feed" ]]; then
  echo "feed-repo is not on the feed branch. Nothing was published." >&2
  exit 1
fi
git add feed.json
if git diff --cached --quiet; then
  echo "Nothing new to publish."
  exit 0
fi
git commit -q -m "feed $(date +%Y-%m-%d)"
git push -q origin feed
echo "Published."
