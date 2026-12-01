#!/usr/bin/env python3
"""Step 1 of the news pipeline: collect candidate stories from free sources.

Writes out/candidates.json. Uses only the Python standard library.
A source that fails is reported and skipped; the run continues with the others.
"""
import gzip
import html
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from datetime import datetime, timedelta, timezone
from email.utils import parsedate_to_datetime

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")
WINDOW_HOURS = 48
USER_AGENT = "Mozilla/5.0 (Macintosh) personal-news-reader/1.0"

# name, url, kind. "primary" = a lab or vendor announcing its own news; "curator" = a human editor.
FEEDS = [
    ("openai", "https://openai.com/news/rss.xml", "primary"),
    ("deepmind", "https://deepmind.google/blog/rss.xml", "primary"),
    ("mistral", "https://mistral.ai/news/rss", "primary"),
    ("anthropic", "https://raw.githubusercontent.com/Olshansk/rss-feeds/main/feeds/feed_anthropic_news.xml", "primary"),
    ("github-blog", "https://github.blog/feed/", "primary"),
    ("simon-willison", "https://simonwillison.net/atom/everything/", "curator"),
    ("latent-space", "https://www.latent.space/feed", "curator"),
    ("tldr-ai", "https://tldr.tech/api/rss/ai", "curator"),
    ("tldr-tech", "https://tldr.tech/api/rss/tech", "curator"),
]


def get(url, timeout=25):
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept-Encoding": "gzip"})
    with urllib.request.urlopen(request, timeout=timeout) as response:
        data = response.read()
        if response.headers.get("Content-Encoding") == "gzip" or data[:2] == b"\x1f\x8b":
            data = gzip.decompress(data)
        return data


def strip_tags(text, limit=400):
    text = html.unescape(re.sub(r"<[^>]+>", " ", text or ""))
    return re.sub(r"\s+", " ", text).strip()[:limit]


def parse_date(text):
    if not text:
        return None
    text = text.strip()
    try:
        return parsedate_to_datetime(text).astimezone(timezone.utc)
    except Exception:
        pass
    try:
        return datetime.fromisoformat(text.replace("Z", "+00:00")).astimezone(timezone.utc)
    except Exception:
        return None


def local(tag):
    return tag.rsplit("}", 1)[-1]


def hacker_news(since):
    query = urllib.parse.urlencode({
        "tags": "story",
        "numericFilters": "points>150,created_at_i>%d" % int(since.timestamp()),
        "hitsPerPage": 100,
    })
    data = json.loads(get("https://hn.algolia.com/api/v1/search_by_date?" + query))
    return [{
        "source": "hacker-news",
        "title": hit.get("title"),
        "url": hit.get("url") or "https://news.ycombinator.com/item?id=%s" % hit["objectID"],
        "discussion": "https://news.ycombinator.com/item?id=%s" % hit["objectID"],
        "hn_points": hit.get("points"),
        "hn_comments": hit.get("num_comments"),
        "date": hit.get("created_at"),
    } for hit in data.get("hits", [])]


def techmeme(since):
    root = ET.fromstring(get("https://www.techmeme.com/feed.xml"))
    items = []
    for item in root.iter("item"):
        when = parse_date(item.findtext("pubDate"))
        if when and when < since:
            continue
        description = item.findtext("description") or ""
        link = re.search(r'HREF="(https?://(?!www\.techmeme\.com)[^"]+)"', description)
        items.append({
            "source": "techmeme",
            "title": item.findtext("title"),
            "url": link.group(1) if link else item.findtext("link"),
            "techmeme": True,
            "date": when.isoformat() if when else None,
        })
    return items


def kagi(category):
    data = json.loads(get("https://news.kagi.com/%s.json" % category))
    items = []
    for cluster in data.get("clusters", []):
        items.append({
            "source": "kagi-" + category,
            "title": cluster.get("title"),
            "summary": (cluster.get("short_summary") or "")[:500],
            "kagi_unique_domains": cluster.get("unique_domains"),
            "domains": [d.get("name") for d in (cluster.get("domains") or [])][:8],
        })
    return items


def feed(name, url, kind, since):
    root = ET.fromstring(get(url))
    items = []
    for node in root.iter():
        if local(node.tag) not in ("item", "entry"):
            continue
        fields = {}
        for child in node:
            tag = local(child.tag)
            if tag == "link":
                fields.setdefault("link", child.get("href") or (child.text or "").strip())
            elif tag in ("title", "pubDate", "published", "updated", "description", "summary"):
                fields.setdefault(tag, child.text or "")
        when = parse_date(fields.get("pubDate") or fields.get("published") or fields.get("updated"))
        if when is None or when < since:
            continue
        items.append({
            "source": name,
            "kind": kind,
            "title": strip_tags(fields.get("title"), 200),
            "url": fields.get("link"),
            "summary": strip_tags(fields.get("description") or fields.get("summary"), 300),
            "date": when.isoformat(),
        })
    return items[:25]


def main():
    os.makedirs(OUT, exist_ok=True)
    now = datetime.now(timezone.utc)
    since = now - timedelta(hours=WINDOW_HOURS)
    jobs = [("hacker-news", lambda: hacker_news(since)), ("techmeme", lambda: techmeme(since)),
            ("kagi-ai", lambda: kagi("ai")), ("kagi-tech", lambda: kagi("tech"))]
    jobs += [(name, (lambda n=name, u=url, k=kind: feed(n, u, k, since))) for name, url, kind in FEEDS]

    candidates, report = [], {}
    for name, job in jobs:
        try:
            found = job()
            candidates.extend(found)
            report[name] = len(found)
        except Exception as error:  # one broken source must not stop the run
            report[name] = "FAILED: %s" % error
        time.sleep(0.3)

    with open(os.path.join(OUT, "candidates.json"), "w", encoding="utf-8") as out:
        json.dump({"fetched_at": now.isoformat(), "window_hours": WINDOW_HOURS,
                   "sources": report, "candidates": candidates}, out, ensure_ascii=False, indent=1)
    for name, count in report.items():
        print("%-16s %s" % (name, count))
    working = [n for n, c in report.items() if isinstance(c, int)]
    if len(working) < 3:
        sys.exit("Too few sources answered; not continuing.")


if __name__ == "__main__":
    main()
