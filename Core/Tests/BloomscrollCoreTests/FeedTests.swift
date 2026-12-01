import XCTest
@testable import BloomscrollCore

final class FeedTests: XCTestCase {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    var now: Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 9))! }

    func deckFile(items: Int = 30, newPerDay: Int = 5) -> BuiltinDeckFile {
        let list = (1...items).map { index in
            "{\"id\":\"es-\(index)\",\"target\":\"palabra \(index)\",\"fr\":\"mot \(index)\",\"en\":\"word \(index)\"\(index == 3 ? ",\"cloze\":\"{{palabra}} 3\"" : "")}"
        }.joined(separator: ",")
        let json = "{\"deck\":{\"id\":\"es-core\",\"name\":\"Español\",\"summary\":\"\",\"emoji\":\"🇪🇸\",\"isBuiltin\":true,\"defaultNewPerDay\":\(newPerDay)},\"targetLang\":\"es-ES\",\"items\":[\(list)]}"
        return try! JSONDecoder().decode(BuiltinDeckFile.self, from: Data(json.utf8))
    }

    func catalog(_ library: Library, questions: [ReflectionQuestion] = []) -> Catalog {
        Catalog(builtin: [deckFile()], reflectionQuestions: questions, library: library)
    }

    func cards(_ feed: [FeedItem]) -> [(Card, Bool)] {
        feed.compactMap { if case .flashcard(let card, let isNew) = $0 { return (card, isNew) } else { return nil } }
    }

    func testExpansionOrderAndLanguages() {
        let all = deckFile().expandedCards(translation: "fr")
        XCTAssertEqual(all.count, 61)
        XCTAssertEqual(all.first?.id, "es-1:r")
        XCTAssertEqual(all.first?.promptLang, "es-ES")
        // The "say it" card of item 1 comes after the "understand it" card of item 3.
        let ids = all.map(\.id)
        XCTAssertGreaterThan(ids.firstIndex(of: "es-1:p")!, ids.firstIndex(of: "es-3:r")!)
        XCTAssertLessThan(ids.firstIndex(of: "es-1:p")!, ids.firstIndex(of: "es-4:r")!)
        let cloze = all.first { $0.id == "es-3:c" }!
        XCTAssertEqual(cloze.answer, "palabra 3")
        XCTAssertTrue(cloze.prompt.hasPrefix("_____ 3"))
        XCTAssertEqual(deckFile().expandedCards(translation: "en").first?.answer, "word 1")
    }

    func testFirstDayOffersTheDailyQuotaAndEnds() {
        let library = Library()
        let feed = FeedComposer(calendar: calendar).compose(catalog: catalog(library), library: library, now: now)
        XCTAssertEqual(cards(feed).map(\.0.id), ["es-1:r", "es-2:r", "es-3:r", "es-1:p", "es-4:r"])
        XCTAssertTrue(cards(feed).allSatisfy(\.1))
        XCTAssertEqual(feed.last, .end)
    }

    func testQuotaCountsCardsAlreadyStartedToday() {
        var library = Library()
        library.review(cardID: "es-1:r", rating: .good, now: now, scheduler: Scheduler(calendar: calendar))
        library.review(cardID: "es-2:r", rating: .again, now: now, scheduler: Scheduler(calendar: calendar))
        let later = now.addingTimeInterval(3600)
        let feed = FeedComposer(calendar: calendar).compose(catalog: catalog(library), library: library, now: later)
        let list = cards(feed)
        // The forgotten card is due again; three new cards remain of the five.
        XCTAssertEqual(list.filter { !$0.1 }.map(\.0.id), ["es-2:r"])
        XCTAssertEqual(list.filter(\.1).count, 3)
        let extra = FeedComposer(calendar: calendar).compose(catalog: catalog(library), library: library, now: later, extraNewCards: 5)
        XCTAssertEqual(cards(extra).filter(\.1).count, 8)
    }

    func testDisabledDeckCardAndSource() {
        var library = Library()
        library.setCardEnabled("es-1:r", false)
        var feed = FeedComposer(calendar: calendar).compose(catalog: catalog(library), library: library, now: now)
        XCTAssertEqual(cards(feed).first?.0.id, "es-2:r")
        library.setDeckEnabled("es-core", false)
        feed = FeedComposer(calendar: calendar).compose(catalog: catalog(library), library: library, now: now)
        XCTAssertEqual(feed, [.end])
        library.setDeckEnabled("es-core", true)
        library.settings.disabledSources = [.flashcards]
        feed = FeedComposer(calendar: calendar).compose(catalog: catalog(library), library: library, now: now)
        XCTAssertEqual(feed, [.end])
    }

    func testNoNewCardsWhileTheBacklogIsLarge() {
        var library = Library()
        var composer = FeedComposer(calendar: calendar)
        composer.backlogLimit = 2
        let yesterday = now.addingTimeInterval(-86_400 * 3)
        for index in 1...4 {
            library.review(cardID: "es-\(index):r", rating: .hard, now: yesterday, scheduler: Scheduler(calendar: calendar))
        }
        let feed = composer.compose(catalog: catalog(library), library: library, now: now)
        XCTAssertEqual(cards(feed).count, 4)
        XCTAssertTrue(cards(feed).allSatisfy { !$0.1 })
    }

    func testNewsReflectionAndSavedAreWovenIn() {
        var library = Library()
        library.mergeNews([
            NewsItem(id: "a", date: "2026-12-01", headline: "Small", short: "", importance: 60),
            NewsItem(id: "b", date: "2026-11-30", headline: "Huge", short: "", importance: 95),
            NewsItem(id: "old", date: "2026-11-01", headline: "Old", short: "", importance: 99),
            NewsItem(id: "seen", date: "2026-12-01", headline: "Seen", short: "", importance: 99),
        ])
        library.newsSeen["seen"] = now
        library.saveLink(url: "https://example.com/a", now: now.addingTimeInterval(-500))
        library.saveLink(url: "https://example.com/b", now: now)
        XCTAssertFalse(library.saveLink(url: "https://example.com/a", now: now))
        let questions = [ReflectionQuestion(id: "q1", text: "One?"), ReflectionQuestion(id: "q2", text: "Two?")]
        let feed = FeedComposer(calendar: calendar).compose(catalog: catalog(library, questions: questions), library: library, now: now)

        XCTAssertEqual(feed.first?.id, "news:b")
        XCTAssertEqual(feed.filter { $0.id.hasPrefix("news:") }.map(\.id), ["news:b", "news:a"])
        XCTAssertEqual(feed.filter { $0.id.hasPrefix("reflection:") }.count, 1)
        let saved = feed.filter { $0.id.hasPrefix("saved:") }
        XCTAssertEqual(saved.count, 1)
        if case .saved(let link) = saved[0] { XCTAssertEqual(link.url, "https://example.com/a") }
        XCTAssertEqual(feed.last, .end)
        XCTAssertEqual(Set(feed.map(\.id)).count, feed.count)

        // Once answered, skipped or shown, they do not come back the same day.
        library.reflections.append(ReflectionEntry(questionID: "q1", questionText: "One?", answer: "x", date: now))
        library.saved[0].lastShownAt = now
        let second = FeedComposer(calendar: calendar).compose(catalog: catalog(library, questions: questions), library: library, now: now)
        XCTAssertTrue(second.allSatisfy { !$0.id.hasPrefix("reflection:") && !$0.id.hasPrefix("saved:") })
        // The next day the other link is offered.
        let tomorrow = FeedComposer(calendar: calendar).compose(catalog: catalog(library, questions: questions), library: library, now: now.addingTimeInterval(86_400))
        let next = tomorrow.first { $0.id.hasPrefix("saved:") }
        if case .saved(let link)? = next { XCTAssertEqual(link.url, "https://example.com/b") } else { XCTFail("no saved link") }
    }

    func testUserDecksAndImport() {
        var library = Library()
        library.setDeckEnabled("es-core", false)
        library.userDecks.append(Deck(id: "u1", name: "Go", defaultNewPerDay: 2))
        for (index, pair) in CardImport.parse("goroutine; lightweight thread\nchan\tchannel\n\nbad line\ndefer - runs at function exit").enumerated() {
            library.userCards.append(Card(id: "c\(index)", deckID: "u1", prompt: pair.prompt, answer: pair.answer, order: index))
        }
        XCTAssertEqual(library.userCards.count, 3)
        let feed = FeedComposer(calendar: calendar).compose(catalog: catalog(library), library: library, now: now)
        XCTAssertEqual(cards(feed).map(\.0.prompt), ["goroutine", "chan"])
        library.deleteUserDeck("u1")
        XCTAssertTrue(library.userCards.isEmpty)
    }

    func testDayRollsOverAtFour() {
        let lateNight = calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 2))!
        XCTAssertEqual(Day.key(for: lateNight, calendar: calendar), "2026-12-01")
        XCTAssertEqual(Day.key(for: lateNight.addingTimeInterval(3 * 3600), calendar: calendar), "2026-12-02")
    }

    func testStreak() {
        var library = Library()
        XCTAssertEqual(library.streak(now: now, calendar: calendar), 0)
        for offset in [1, 2, 3] {
            library.reviewLog.append(ReviewLogEntry(cardID: "x", date: now.addingTimeInterval(Double(-offset) * 86_400), rating: .good, elapsedDays: 0))
        }
        XCTAssertEqual(library.streak(now: now, calendar: calendar), 3)
        library.reviewLog.append(ReviewLogEntry(cardID: "x", date: now, rating: .good, elapsedDays: 0))
        XCTAssertEqual(library.streak(now: now, calendar: calendar), 4)
    }

    func testSaveLoadAndBackup() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let file = LibraryFile(url: folder.appendingPathComponent("library.json"))
        XCTAssertTrue(try file.load().progress.isEmpty)
        var library = Library()
        library.review(cardID: "es-1:r", rating: .good, now: now, scheduler: Scheduler(calendar: calendar))
        library.settings.newsFeedURL = "https://example.com/feed.json"
        try file.save(library)
        try file.save(library)
        let loaded = try file.load()
        XCTAssertEqual(loaded.progress["es-1:r"], library.progress["es-1:r"])
        XCTAssertEqual(loaded.settings.newsFeedURL, "https://example.com/feed.json")
        // A damaged main file falls back to the backup.
        try Data("{broken".utf8).write(to: file.url)
        XCTAssertEqual(try file.load().progress.count, 1)
        // A file written by an older version, with fields missing, still loads.
        try Data("{\"progress\":{}}".utf8).write(to: file.url)
        XCTAssertEqual(try file.load().settings.desiredRetention, 0.9)
    }

    func testNewsFileDecodesWithMissingOptionalFields() throws {
        let json = "{\"version\":1,\"items\":[{\"id\":\"x\",\"date\":\"2026-12-01\",\"headline\":\"H\",\"short\":\"S\"}]}"
        let file = try JSONDecoder().decode(NewsFeedFile.self, from: Data(json.utf8))
        XCTAssertEqual(file.items[0].importance, 50)
        XCTAssertTrue(file.items[0].sources.isEmpty)
    }

    func testFreeNoteDoesNotReplaceTheQuestionOfTheDay() {
        var library = Library()
        library.reflections.append(ReflectionEntry(answer: "a thought", date: now, category: "Ideas", tags: ["spain"]))
        let questions = [ReflectionQuestion(id: "q1", text: "One?")]
        let feed = FeedComposer(calendar: calendar).compose(catalog: catalog(library, questions: questions), library: library, now: now)
        XCTAssertEqual(feed.filter { $0.id.hasPrefix("reflection:") }.count, 1)
    }

    func testJournalEntriesFromBeforeCategoriesStillLoad() throws {
        let json = "{\"reflections\":[{\"id\":\"a\",\"questionID\":\"q1\",\"questionText\":\"One?\",\"answer\":\"x\",\"date\":0}]}"
        let library = try JSONDecoder().decode(Library.self, from: Data(json.utf8))
        XCTAssertEqual(library.reflections.first?.tags, [])
        XCTAssertNil(library.reflections.first?.category)
        XCTAssertEqual(library.journalCategories, Library.defaultJournalCategories)
    }

    func testTagsAndCategories() {
        XCTAssertEqual(ReflectionEntry.parseTags("idea, #Spain ; idea,, trip plan"), ["idea", "spain", "trip plan"])
        var library = Library()
        library.reflections = [
            ReflectionEntry(answer: "1", date: now, category: "Work", tags: ["a", "b"]),
            ReflectionEntry(answer: "2", date: now, category: "Ideas", tags: ["b"]),
        ]
        XCTAssertEqual(library.journalTags, ["b", "a"])
        library.renameJournalCategory("Work", to: "Job")
        XCTAssertEqual(library.reflections[0].category, "Job")
        XCTAssertTrue(library.journalCategories.contains("Job"))
        library.removeJournalCategory("Ideas")
        XCTAssertNil(library.reflections[1].category)
        XCTAssertEqual(library.reflections.count, 2)
    }

    func testFlashcardsAlternateWithOtherItems() {
        var library = Library()
        library.mergeNews((1...4).map { NewsItem(id: "n\($0)", date: "2026-12-01", headline: "N", short: "", importance: 50 + $0) })
        var catalog = catalog(library)
        catalog.scienceFacts = (1...5).map { ScienceFact(id: "s\($0)", title: "S", field: "Physics", text: "", url: "https://example.com") }
        let feed = FeedComposer(calendar: calendar).compose(catalog: catalog, library: library, now: now)
        // News, card, news, card... as long as there is something other than cards to show.
        XCTAssertEqual(feed.prefix(8).map(\.isFlashcard), [false, true, false, true, false, true, false, true])
        XCTAssertEqual(feed.filter { $0.id.hasPrefix("news:") }.count, 4)
        XCTAssertEqual(feed.filter { $0.id.hasPrefix("science:") }.count, 3)
    }

    func testScienceCardsAreDrawnAtRandomAndCanComeBack() {
        var library = Library()
        var catalog = catalog(library)
        catalog.scienceFacts = (1...40).map { ScienceFact(id: "s\($0)", title: "S", field: "Physics", text: "", url: "https://example.com") }
        let composer = FeedComposer(calendar: calendar)
        func science(_ seed: UInt64) -> [String] {
            composer.compose(catalog: catalog, library: library, now: now, scienceSeed: seed)
                .filter { $0.id.hasPrefix("science:") }.map(\.id)
        }
        XCTAssertEqual(science(1), science(1))
        XCTAssertNotEqual(science(1), science(2))
        XCTAssertEqual(Set(science(1)).count, 3)
        // Having been shown does not remove a card from the draw.
        let first = science(1)
        library.scienceSeen = Dictionary(uniqueKeysWithValues: first.map { (String($0.dropFirst(8)), now) })
        XCTAssertEqual(science(1), first)
        library.settings.sciencePerDay = 0
        XCTAssertEqual(science(1), [])
    }

    func testNotesAboutOneCardAreFoundNewestFirst() {
        var library = Library()
        library.reflections = [
            ReflectionEntry(id: "old", answer: "1", date: now.addingTimeInterval(-100), context: "News: A", contextID: "news:a"),
            ReflectionEntry(id: "new", answer: "2", date: now, context: "News: A", contextID: "news:a"),
            ReflectionEntry(id: "other", answer: "3", date: now, context: "News: B", contextID: "news:b"),
            ReflectionEntry(id: "legacy", answer: "4", date: now.addingTimeInterval(-200), context: "News: A"),
            ReflectionEntry(id: "free", answer: "5", date: now),
        ]
        XCTAssertEqual(library.journalNotes(contextID: "news:a", context: "News: A").map(\.id), ["new", "old", "legacy"])
        XCTAssertEqual(library.journalNotes(contextID: nil, context: nil).count, 0)
    }

    func testDeckColoursAreKeptWithTheOtherDeckSettings() throws {
        var library = Library()
        library.setNewPerDay("es-core", 7)
        library.setDeckColors("es-core", main: "#112233", second: "#445566")
        let copy = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(library))
        XCTAssertEqual(copy.deckSettings["es-core"]?.mainColor, "#112233")
        XCTAssertEqual(copy.deckSettings["es-core"]?.secondColor, "#445566")
        XCTAssertEqual(copy.deckSettings["es-core"]?.newPerDay, 7)
        // Settings saved before colours existed still load.
        let old = try JSONDecoder().decode(DeckSettings.self, from: Data("{\"enabled\":false}".utf8))
        XCTAssertFalse(old.enabled)
        XCTAssertNil(old.mainColor)
    }
}
