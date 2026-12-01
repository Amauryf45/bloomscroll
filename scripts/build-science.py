#!/usr/bin/env python3
"""Builds the science cards from Wikipedia.

Reads content/science/topics.txt, downloads the opening of each article with its picture
through the public Wikipedia service, and writes App/Resources/science.json.
The text is Wikipedia's, under CC BY-SA; every card links back to its article.
"""
import json
import pathlib
import random
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOPICS = ROOT / "content/science/topics.txt"
OUT = ROOT / "App/Resources/science.json"
API = "https://en.wikipedia.org/w/api.php"
BATCH = 20
MAX_CHARS = 520


def fetch_batch(titles):
    """Asks Wikipedia for the opening, picture and address of up to 20 articles in one request.
    Returns a dictionary from the title as written in topics.txt to the page."""
    query = urllib.parse.urlencode({
        "action": "query", "format": "json", "formatversion": "2", "redirects": "1",
        "prop": "extracts|pageimages|info|pageprops", "exintro": "1", "explaintext": "1",
        "exlimit": "max", "piprop": "thumbnail", "pithumbsize": "960", "pilimit": "max",
        "inprop": "url", "ppprop": "disambiguation", "titles": "|".join(titles),
    })
    request = urllib.request.Request(API + "?" + query,
                                     headers={"User-Agent": "science-cards-builder/1.0 (personal reading app)"})
    data = None
    for attempt in range(4):
        try:
            with urllib.request.urlopen(request, timeout=30) as response:
                data = json.load(response)
            break
        except (urllib.error.HTTPError, OSError) as error:
            print("  retry after: %s" % error, flush=True)
            time.sleep(5 * (attempt + 1))
    if data is None:
        return {}
    query = data.get("query", {})
    # Wikipedia may rename a title (spelling, redirect); follow the chain back to what was asked.
    renamed = {}
    for step in query.get("normalized", []) + query.get("redirects", []):
        renamed[step["from"]] = step["to"]
    pages = {page["title"]: page for page in query.get("pages", [])}
    result = {}
    for title in titles:
        final = title
        for _ in range(4):
            final = renamed.get(final, final)
        if final in pages:
            result[title] = pages[final]
    return result


def shorten(text):
    """Keeps whole sentences up to MAX_CHARS."""
    text = re.sub(r"\s*\(\s*\)", "", text)  # empty brackets left where a pronunciation was removed
    text = re.sub(r"\s+", " ", text).strip()
    if len(text) <= MAX_CHARS:
        return text
    kept = ""
    for sentence in re.split(r"(?<=[.!?])\s+(?=[A-Z\"“(])", text):
        if kept and len(kept) + len(sentence) + 1 > MAX_CHARS:
            break
        kept = (kept + " " + sentence).strip()
    return kept if len(kept) <= MAX_CHARS + 200 else kept[:MAX_CHARS].rsplit(" ", 1)[0] + "…"


def slug(title):
    return re.sub(r"[^a-z0-9]+", "-", title.lower()).strip("-")


def main():
    facts, problems, seen, topics = [], [], set(), []
    for line in TOPICS.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        field, _, title = (part.strip() for part in line.partition("|"))
        if not title or slug(title) in seen:
            problems.append("bad or repeated line: " + line)
            continue
        seen.add(slug(title))
        topics.append((field, title))

    for start in range(0, len(topics), BATCH):
        group = topics[start:start + BATCH]
        pages = fetch_batch([title for _, title in group])
        print("  %d/%d" % (min(start + BATCH, len(topics)), len(topics)), flush=True)
        time.sleep(1)
        for field, title in group:
            page = pages.get(title)
            if (not page or page.get("missing") or "disambiguation" in page.get("pageprops", {})
                    or len(page.get("extract", "")) < 80):
                problems.append("not found or not a plain article: " + title)
                continue
            facts.append({
                "id": "sci-" + slug(title),
                "title": page["title"],
                "field": field,
                "text": shorten(page["extract"]),
                "imageURL": (page.get("thumbnail") or {}).get("source"),
                "url": page["fullurl"],
            })
    # A fixed shuffle mixes the fields while keeping the order the same from one build to the next.
    random.Random(7).shuffle(facts)
    OUT.write_text(json.dumps(facts, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    print("%d cards written to %s (%d without a picture)" % (
        len(facts), OUT.relative_to(ROOT), sum(1 for f in facts if not f["imageURL"])))
    for problem in problems:
        print("! " + problem)
    return 0


if __name__ == "__main__":
    sys.exit(main())
