# Bloomscroll

An iPhone app that replaces doomscrolling with a feed worth scrolling. It looks like a
short-video feed, one full-screen card per swipe, but every card is useful, and the feed
has an end.

<p>
  <img src="docs/habits-form.png" width="200" alt="The morning habits form">
  <img src="docs/flashcard.png" width="200" alt="A Spanish flashcard">
  <img src="docs/science.png" width="200" alt="A science card">
  <img src="docs/habits-stats.png" width="200" alt="Habit statistics">
</p>

I built it for myself and use it every day. It is not on the App Store.

## What is in the feed

- **Habits form.** The first card of the day: tick what you did yesterday. Habits can be
  daily or "every n days", with runs and statistics.
- **Flashcards.** A built-in Spanish deck of 300 items (understand it, say it, fill the
  gap), a conjugation and grammar deck of about 300 cards, and your own decks, scheduled with FSRS-6 spaced repetition.
- **Tech news.** The few big stories of the day, picked and summarised each morning by a
  pipeline on the Mac, then published as a JSON file the app downloads.
- **Science cards.** The opening of a Wikipedia article, with its picture.
- **Question of the day and journal.** Notes can be attached to any card, are saved as you
  type, and one old note comes back each day.
- **Saved links.** Shared from any app through the share sheet.

Around the feed: a home-screen widget with the habits to hold today, a daily reminder, and
dated backups of the data.

## How it is built

- **SwiftUI**, iOS 17 and later, no third-party dependency.
- **`Core/` is a Swift package with all the logic and no UI**: data model, scheduler, feed
  composer, habit statistics, saving. It has 47 unit tests and runs with `swift test`,
  without a simulator.
- **Three targets share one App Group**: the app, a WidgetKit extension and a share
  extension.
- **Data stays on the phone**, in one JSON file with tolerant decoding, so old files keep
  loading as the model grows.
- **The news pipeline** is a few Python scripts and a prompt (`pipeline/`), run daily by
  launchd.

Written with [Claude Code](https://claude.com/claude-code): I set the product, the design
choices and the reviews; most of the code was typed by the model.

## Layout

| Path | What it is |
|------|------------|
| `Core/` | Swift package with all the logic and its unit tests: data model, scheduler (FSRS-6), feed composer, session, saving |
| `App/` | The SwiftUI app. `App/Resources/` holds the built-in deck and the reflection questions |
| `content/spanish/` | The Spanish deck source, six unit files of 50 items |
| `scripts/build-deck.py` | Checks the unit files and writes `App/Resources/deck-es-core.json` |
| `content/science/topics.txt`, `scripts/build-science.py` | The science topics and the script that pulls them from Wikipedia |
| `pipeline/` | The news pipeline, run on the Mac |
| `Bloomscroll.xcodeproj` | Written by hand. Folders are synchronised, so new files appear in Xcode by themselves |

## Run it on your iPhone

1. Open `Bloomscroll.xcodeproj` in Xcode.
2. Plug in the iPhone and pick it as the destination.
3. Press Run. Set your own signing team and bundle identifiers first (app, widget, share
   extension and the App Group); Xcode creates the profile on first run.

With a free Apple account the app stops opening after 7 days and has to be run again from
Xcode. With the paid account you can archive and upload to TestFlight instead, where a
build lasts 90 days. Your progress stays on the phone in both cases, as long as the app is
not deleted. Settings has "Export a backup".

For a nicer Spanish voice: iPhone Settings, Accessibility, Spoken Content, Voices, Spanish
(Spain), and download an enhanced voice. The app picks the best one installed.

## Tests

```bash
cd Core && swift test
```

## Change the Spanish deck

Edit the files in `content/spanish/`, then:

```bash
python3 scripts/build-deck.py
```

Never change the `id` of an existing item: progress is stored by id. Each item gives a card
to understand it (`id:r`), a card to say it (`id:p`, introduced 2 items later), and a
fill-the-gap card when it has a `cloze` (`id:c`).

## Change the conjugation and grammar deck

A second built-in deck teaches the common verbs tense by tense and the basic grammar rules,
with explanations in French. Its source is `content/spanish-grammar/grammar.json`: a list of
rules (one card each) and of verbs in one tense (seven cards each: the conjugation to recite,
then one sentence to complete per person). After editing it:

```bash
python3 scripts/build-grammar.py
```

The script checks that each sentence uses the form of its person, then writes
`App/Resources/deck-es-grammar.json`. As for the other deck, never change an existing `id`.

To ship another built-in deck, add a `deck-<name>.json` file to `App/Resources/` with the
same shape. Plain decks can use `"cards": [...]` instead of `"items"`.

## Science cards

256 cards, each the opening of a Wikipedia article with its picture and a link. The list of
topics is `content/science/topics.txt`, one line per card (`Field | Article title`). After
editing it:

```bash
python3 scripts/build-science.py
```

This writes `App/Resources/science.json`. The text is Wikipedia's (CC BY-SA). Each feed
shows a few cards drawn at random; the number is in Settings.

## Icon

The icon is drawn by a script. Change the script, then:

```bash
swift scripts/make-icon.swift
```

## News pipeline

```bash
pipeline/run.sh
```

Three steps, all free:

1. `fetch.py` collects candidates from Hacker News, Techmeme, Kagi News and a few blogs.
2. `pick.py` asks Claude Code in headless mode (your subscription) to group them, score
   them, keep the big and the notable ones (4 to 8 on a normal day), read the sources and write the summaries. The rules
   and your interest profile are in `prompt.md`: edit that file to tune what you get.
3. `finish.py` checks the result, finds a picture for each story, and merges it into
   `pipeline/out/feed.json`.

Each run prints the ten best candidates with the decision for each, which is what to look
at when a story was missed or should not have been kept.

### Getting the file to the phone (not set up yet)

The app downloads the news file from the address typed in Settings. The pipeline only
writes the file on the Mac; nothing publishes it. The recommended setup is a private GitHub
repository that holds `feed.json`:

- Address: `https://api.github.com/repos/<owner>/<repo>/contents/feed.json`
- Token: a fine-grained token with read-only access to that one repository, typed in
  Settings. It is stored in the iPhone Keychain.

A public address (a gist, for example) also works, without a token. The publishing step and
the schedule (twice a day is the recommendation) are left to set up; see the project notes.

## Save a link from the share sheet

The app answers to `bloomscroll://save?url=<address>&title=<title>`. In the Shortcuts app,
create a shortcut that receives URLs from the share sheet and opens that address with the
shared URL (URL-encoded) in place of `<address>`.

## Add a new kind of content

1. Add a case to `FeedItem` and, if it can be switched off, to `SourceKind` (`Core/Models.swift`).
2. Store its state in `Library` (`Core/Library.swift`).
3. Add a function that proposes its items in `FeedComposer` and place it in `compose`.
4. Add its page in `App/Views/` and its case in `FeedPage`.

## Publishing the news

The iPhone downloads the news file from the public GitHub repository `bloomscroll-feed`
(personal account). `pipeline/run.sh` alone only writes `pipeline/out/feed.json`.

The repository has one branch, `feed`, cloned in `pipeline/feed-repo` (git-ignored). It holds
`feed.json` and a README, nothing else. Commits there use the GitHub no-reply address, set in
that folder only, so that no personal email is public.

In the app (Settings, Tech news), the address of the news file is
`https://raw.githubusercontent.com/Amauryf45/bloomscroll-feed/feed/feed.json`, and the access
token stays empty. The repository is public: anyone can read the news selection.

Then `pipeline/daily.sh` builds the file and publishes it (`publish.sh` commits `feed.json` to
the `feed` branch and pushes it). The schedule calls it six times a day, from 7:15 to 21:30:
the first call that finds a network connection does the work, and the later ones of that day
stop at once. To install the schedule:

```bash
cp pipeline/com.bloomscroll.news.plist ~/Library/LaunchAgents/
launchctl load ~/Library/LaunchAgents/com.bloomscroll.news.plist
```

The log is `pipeline/out/daily.log`.

## Widget, share sheet and backups

- `Widget/` is the home screen widget (habits to hold today). `ShareExtension/` is the
  "Bloomscroll" entry in other apps' share sheets; what is shared becomes a journal note.
- The app, the widget and the share sheet exchange data through the app group
  `group.com.tourist-off.bloomscroll` (`Core/Sources/BloomscrollCore/Shared.swift`).
- A copy of the saved data is made each day the app is opened, in the app's Documents folder
  (`Backups/`, visible in the Files app). The last 14 daily copies are kept.

## Credits and licence

- Science cards: text and pictures from [Wikipedia](https://www.wikipedia.org), under
  [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) or the licence given on
  each article's page. Every card links to its article.
- Flashcard scheduling: the [FSRS-6](https://github.com/open-spaced-repetition/fsrs4anki/wiki/The-Algorithm)
  algorithm, implemented from its public description.
- The code is under the MIT licence, see [LICENSE](LICENSE). The Wikipedia content in
  `App/Resources/science.json` keeps its own licence.
