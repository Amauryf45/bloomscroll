#!/usr/bin/env python3
"""Checks the Spanish unit files and merges them into the deck file shipped in the app.

Usage: python3 scripts/build-deck.py
"""
import glob
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
UNITS = sorted(glob.glob(os.path.join(ROOT, "content", "spanish", "unit-*.json")),
               key=lambda path: int(re.search(r"unit-(\d+)", path).group(1)))
OUTPUT = os.path.join(ROOT, "App", "Resources", "deck-es-core.json")
ALLOWED = {"id", "target", "fr", "en", "noteFr", "noteEn", "cloze", "tags", "produce"}

DECK = {
    "id": "es-core",
    "name": "Español",
    "summary": "Spanish from zero, for conversation in Spain. Each item is first understood, "
               "then said out loud a few days later.",
    "emoji": "🇪🇸",
    "isBuiltin": True,
    "defaultNewPerDay": 10,
}


def main():
    items, problems, seen_ids, seen_targets = [], [], set(), {}
    for path in UNITS:
        name = os.path.basename(path)
        for item in json.load(open(path, encoding="utf-8")):
            where = f"{name} {item.get('id')}"
            extra = set(item) - ALLOWED
            if extra:
                problems.append(f"{where}: unknown keys {sorted(extra)}")
            for key in ("id", "target", "fr", "en"):
                if not str(item.get(key, "")).strip():
                    problems.append(f"{where}: missing {key}")
            if item.get("id") in seen_ids:
                problems.append(f"{where}: duplicate id")
            seen_ids.add(item.get("id"))
            target = item.get("target", "").strip().lower()
            if target in seen_targets:
                problems.append(f"{where}: same target as {seen_targets[target]}")
            seen_targets[target] = item.get("id")
            if ("noteFr" in item) != ("noteEn" in item):
                problems.append(f"{where}: noteFr and noteEn must come together")
            cloze = item.get("cloze")
            if cloze is not None:
                if len(re.findall(r"\{\{.+?\}\}", cloze)) != 1:
                    problems.append(f"{where}: cloze needs exactly one {{{{gap}}}}")
                elif cloze.replace("{{", "").replace("}}", "") != item["target"]:
                    problems.append(f"{where}: cloze differs from target")
            items.append(item)

    if problems:
        print("\n".join(problems))
        sys.exit(1)

    with open(OUTPUT, "w", encoding="utf-8") as out:
        json.dump({"deck": DECK, "targetLang": "es-ES", "items": items}, out, ensure_ascii=False, indent=1)
    cards = sum(1 + (item.get("produce", True) is not False) + ("cloze" in item) for item in items)
    print(f"{len(items)} items from {len(UNITS)} files, {cards} cards -> {os.path.relpath(OUTPUT, ROOT)}")


if __name__ == "__main__":
    main()
