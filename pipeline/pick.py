#!/usr/bin/env python3
"""Step 2 of the news pipeline: ask Claude to pick and summarise the big stories.

Runs the Claude Code command line in headless mode, which uses the logged-in subscription.
Reads out/candidates.json and out/state.json, writes out/selection.json.
"""
import json
import os
import re
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "out")


def extract_json(text):
    """Returns the JSON object found in the answer, whether or not it is inside a code block."""
    block = re.search(r"```json\s*(\{.*\})\s*```", text, re.S)
    raw = block.group(1) if block else text[text.find("{"): text.rfind("}") + 1]
    return json.loads(raw)


def main():
    candidates = json.load(open(os.path.join(OUT, "candidates.json"), encoding="utf-8"))
    state_path = os.path.join(OUT, "state.json")
    state = json.load(open(state_path, encoding="utf-8")) if os.path.exists(state_path) else {"published": []}
    prompt = open(os.path.join(HERE, "prompt.md"), encoding="utf-8").read()
    prompt += "\n\n## Today\n\n" + candidates["fetched_at"][:10]
    prompt += "\n\n## Already published\n\n" + json.dumps(state["published"][-40:], ensure_ascii=False, indent=1)
    prompt += "\n\n## Candidates\n\n" + json.dumps(candidates["candidates"], ensure_ascii=False, indent=1)

    command = [os.environ.get("CLAUDE_BIN", "claude"), "-p", "--output-format", "json",
               "--allowedTools", "WebFetch"]
    if os.environ.get("BLOOMSCROLL_MODEL"):
        command += ["--model", os.environ["BLOOMSCROLL_MODEL"]]
    # Run from this folder so that no project instructions from elsewhere are loaded.
    done = subprocess.run(command, input=prompt, capture_output=True, text=True, cwd=HERE, timeout=1500)
    if done.returncode != 0:
        sys.exit("claude failed (%d): %s" % (done.returncode, (done.stderr or done.stdout)[-800:]))
    envelope = json.loads(done.stdout)
    answer = envelope.get("result", "")
    try:
        selection = extract_json(answer)
    except Exception as error:
        with open(os.path.join(OUT, "selection-raw.txt"), "w", encoding="utf-8") as raw:
            raw.write(answer)
        sys.exit("Could not read Claude's answer as JSON (%s). Kept in out/selection-raw.txt." % error)

    with open(os.path.join(OUT, "selection.json"), "w", encoding="utf-8") as out:
        json.dump(selection, out, ensure_ascii=False, indent=1)
    print("%d stories selected" % len(selection.get("items", [])))
    for line in selection.get("considered", []):
        print("  %3s  %-9s %s (%s)" % (line.get("score"), line.get("decision"), line.get("story"), line.get("reason")))


if __name__ == "__main__":
    main()
