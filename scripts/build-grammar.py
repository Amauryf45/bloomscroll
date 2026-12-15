#!/usr/bin/env python3
"""Checks the Spanish conjugation and grammar file and writes the deck shipped in the app.

Usage: python3 scripts/build-grammar.py

The source, content/spanish-grammar/grammar.json, is a list of two kinds of entries, in the
order they are taught:

- "rule": one card, a question and its answer.
- "verb": one verb in one tense. It gives seven cards: the whole conjugation to recite,
  then one sentence to complete for each of the six persons.

Never change the `id` of an existing entry: progress is stored by card id.
"""
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = os.path.join(ROOT, "content", "spanish-grammar", "grammar.json")
OUTPUT = os.path.join(ROOT, "App", "Resources", "deck-es-grammar.json")

DECK = {
    "id": "es-grammar",
    "name": "Conjugación y gramática",
    "summary": "The common Spanish verbs, tense by tense, and the basic grammar rules. "
               "Explanations are in French.",
    "emoji": "🧩",
    "isBuiltin": True,
    "defaultNewPerDay": 6,
}
PERSONS = ["yo", "tú", "él / ella / usted", "nosotros", "vosotros", "ellos / ustedes"]
GAP = re.compile(r"\{\{(.+?)\}\}")


def main():
    entries = json.load(open(SOURCE, encoding="utf-8"))
    cards, problems, seen = [], [], set()

    def add(card_id, **fields):
        if card_id in seen:
            problems.append(f"{card_id}: duplicate id")
        seen.add(card_id)
        cards.append({"id": card_id, "deckID": DECK["id"], "tags": [], "order": len(cards) * 10, **fields})

    for entry in entries:
        name = entry.get("id", "?")
        if entry.get("kind") == "rule":
            for key in ("q", "a"):
                if not str(entry.get(key, "")).strip():
                    problems.append(f"{name}: missing {key}")
            add(f"eg-{name}", prompt=entry["q"], answer=entry["a"], instruction="Règle",
                note=entry.get("note"), tags=["rule"])
        elif entry.get("kind") == "verb":
            forms, sentences = entry.get("forms", []), entry.get("sentences", [])
            persons = entry.get("persons", PERSONS)
            if len(forms) != 6 or len(sentences) != 6 or len(persons) != 6:
                problems.append(f"{name}: needs six forms, six sentences and six persons")
                continue
            title = f"{entry['verb']} ({entry['meaning']})"
            add(f"eg-{name}:t", prompt=f"{entry['verb']}\n{entry['tense']}",
                answer=" · ".join(forms[:3]) + "\n" + " · ".join(forms[3:]),
                answerLang="es-ES", instruction="Récite la conjugaison",
                note=entry["meaning"] + " — " + ", ".join(persons), tags=["table"])
            for index, (sentence, french) in enumerate(sentences):
                gaps = GAP.findall(sentence)
                if len(gaps) != 1:
                    problems.append(f"{name} sentence {index + 1}: needs exactly one {{{{gap}}}}")
                    continue
                if gaps[0].lower() != forms[index].lower():
                    problems.append(f"{name} sentence {index + 1}: gap '{gaps[0]}' is not the form '{forms[index]}'")
                add(f"eg-{name}:{index + 1}",
                    prompt=GAP.sub("_____", sentence) + "\n(" + french + ")",
                    answer=GAP.sub(lambda match: match.group(1), sentence), answerLang="es-ES",
                    instruction=f"Complète : {entry['verb']}, {entry['tense']}, {persons[index]}",
                    note=title + " : " + ", ".join(forms), tags=["form"])
        else:
            problems.append(f"{name}: unknown kind {entry.get('kind')!r}")

    if problems:
        print("\n".join(problems))
        sys.exit(1)

    with open(OUTPUT, "w", encoding="utf-8") as out:
        json.dump({"deck": DECK, "targetLang": "es-ES", "cards": cards}, out, ensure_ascii=False, indent=1)
    rules = sum(1 for entry in entries if entry["kind"] == "rule")
    print(f"{rules} rules and {len(entries) - rules} verb blocks, {len(cards)} cards -> {os.path.relpath(OUTPUT, ROOT)}")


if __name__ == "__main__":
    main()
