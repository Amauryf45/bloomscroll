#!/usr/bin/env python3
"""Step 3 of the news pipeline: check the selection, find an illustration for each story,
and merge it into out/feed.json, the file the app downloads.
"""
import html
import json
import os
import re
import sys
import urllib.parse
from datetime import datetime, timedelta, timezone

import fetch

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")
KEEP_DAYS = 30
MAX_PER_RUN = 10


def og_image(url):
    """The address of the picture a page declares for link previews, or None."""
    try:
        page = fetch.get(url, timeout=15)[:400000].decode("utf-8", "ignore")
    except Exception:
        return None
    for name in ("og:image", "twitter:image"):
        for pattern in (r'<meta[^>]+(?:property|name)=["\']%s["\'][^>]+content=["\']([^"\']+)' % name,
                        r'<meta[^>]+content=["\']([^"\']+)["\'][^>]+(?:property|name)=["\']%s["\']' % name):
            found = re.search(pattern, page, re.I)
            if found:
                address = urllib.parse.urljoin(url, html.unescape(found.group(1)))
                if address.startswith("https://"):
                    return address
    return None


def clean(item):
    """Returns the item in the app's shape, or None when a required part is missing."""
    try:
        sources = [{"title": str(s["title"]).strip(), "url": str(s["url"]).strip()}
                   for s in item.get("sources", []) if str(s.get("url", "")).startswith("http")]
        result = {
            "id": re.sub(r"[^a-z0-9-]", "-", str(item["id"]).lower())[:80],
            "date": str(item["date"])[:10],
            "headline": str(item["headline"]).strip(),
            "short": str(item["short"]).strip(),
            "keyPoints": [str(p).strip() for p in item.get("keyPoints", []) if str(p).strip()],
            "whyItMatters": str(item.get("whyItMatters") or "").strip() or None,
            "sources": sources,
            "tags": [str(t) for t in item.get("tags", [])][:3],
            "importance": max(0, min(100, int(item.get("importance", 60)))),
        }
    except (KeyError, TypeError, ValueError):
        return None
    datetime.strptime(result["date"], "%Y-%m-%d")
    if not result["headline"] or not result["short"] or not sources:
        return None
    return result


def main():
    selection = json.load(open(os.path.join(OUT, "selection.json"), encoding="utf-8"))
    feed_path, state_path = os.path.join(OUT, "feed.json"), os.path.join(OUT, "state.json")
    feed = json.load(open(feed_path, encoding="utf-8")) if os.path.exists(feed_path) else {"version": 1, "items": []}
    state = json.load(open(state_path, encoding="utf-8")) if os.path.exists(state_path) else {"published": []}

    added = 0
    by_id = {item["id"]: item for item in feed["items"]}
    for raw in selection.get("items", [])[:MAX_PER_RUN]:
        try:
            item = clean(raw)
        except ValueError:
            item = None
        if item is None:
            print("skipped a malformed story: %s" % str(raw.get("headline"))[:60])
            continue
        item["imageURL"] = next((image for image in (og_image(s["url"]) for s in item["sources"][:2]) if image), None)
        if item["id"] not in by_id:
            added += 1
            state["published"].append({"id": item["id"], "date": item["date"], "headline": item["headline"],
                                       "urls": [s["url"] for s in item["sources"]]})
        by_id[item["id"]] = item
        print("+ [%d] %s%s" % (item["importance"], item["headline"], "" if item["imageURL"] else "  (no image)"))

    now = datetime.now(timezone.utc)
    oldest = (now - timedelta(days=KEEP_DAYS)).strftime("%Y-%m-%d")
    feed["items"] = sorted((i for i in by_id.values() if i["date"] >= oldest),
                           key=lambda i: (i["date"], i["importance"]), reverse=True)
    feed["version"] = 1
    feed["generatedAt"] = now.isoformat()
    state["published"] = state["published"][-200:]
    for path, content in ((feed_path, feed), (state_path, state)):
        with open(path + ".tmp", "w", encoding="utf-8") as out:
            json.dump(content, out, ensure_ascii=False, indent=1)
        os.replace(path + ".tmp", path)
    print("%d new, %d in the feed" % (added, len(feed["items"])))


if __name__ == "__main__":
    sys.exit(main())
