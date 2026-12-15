import XCTest
@testable import BloomscrollCore

final class SharedTests: XCTestCase {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    func date(_ day: Int, hour: Int = 9) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    func testHabitStatusForTheWidget() {
        func item(_ every: Int, _ last: String?) -> SharedState.HabitItem {
            SharedState.HabitItem(id: "h", name: "n", emoji: "", everyDays: every, lastDone: last, streak: 0)
        }
        let today = "2026-12-10"
        XCTAssertEqual(SharedState.status(of: item(1, nil), today: today, calendar: calendar), .due)
        XCTAssertEqual(SharedState.status(of: item(1, "2026-12-10"), today: today, calendar: calendar), .done)
        XCTAssertEqual(SharedState.status(of: item(1, "2026-12-09"), today: today, calendar: calendar), .due)
        // Every 3 days, last done on the 8th: free on the 9th and 10th, due on the 11th.
        XCTAssertEqual(SharedState.status(of: item(3, "2026-12-08"), today: today, calendar: calendar), .free(daysLeft: 1))
        XCTAssertEqual(SharedState.status(of: item(3, "2026-12-07"), today: today, calendar: calendar), .due)
        XCTAssertEqual(SharedState.status(of: item(3, "2026-12-01"), today: today, calendar: calendar), .due)
    }

    func testSharedStateFromLibrary() {
        var library = Library()
        let habit = library.addHabit(name: "Run", emoji: "🏃", everyDays: 3, now: date(1))!
        let archived = library.addHabit(name: "Old", now: date(1))!
        library.setHabitArchived(archived.id, true, now: date(2))
        library.setHabit(habit.id, done: true, onDay: "2026-12-05")
        library.setHabit(habit.id, done: true, onDay: "2026-12-08")
        let state = library.sharedState(now: date(10), calendar: calendar)
        XCTAssertEqual(state.habits.map(\.name), ["Run"])
        XCTAssertEqual(state.habits[0].lastDone, "2026-12-08")
        XCTAssertEqual(state.habits[0].streak, 2)
        XCTAssertEqual(state.journalCategories, Library.defaultJournalCategories)
    }

    func testSharedLinksBecomeNotesOnce() {
        var library = Library()
        let withNote = SharedItem(id: "a", url: "https://www.instagram.com/reel/abc/", title: "A reel",
                                  note: "Try this recipe", category: "Ideas", tags: ["food"], date: date(3))
        let bare = SharedItem(id: "b", url: "https://example.org/article", date: date(4))
        XCTAssertEqual(library.importShared([withNote, bare]), 2)
        XCTAssertEqual(library.importShared([withNote, bare]), 0)
        XCTAssertEqual(library.reflections.count, 2)
        let first = library.reflections[0]
        XCTAssertEqual(first.answer, "Try this recipe")
        XCTAssertEqual(first.url, "https://www.instagram.com/reel/abc/")
        XCTAssertEqual(first.context, "Shared link: instagram.com · A reel")
        XCTAssertEqual(first.category, "Ideas")
        XCTAssertEqual(first.tags, ["food"])
        XCTAssertTrue(first.isFreeNote)
        XCTAssertEqual(library.reflections[1].answer, "https://example.org/article")
        // A category that no longer exists is dropped.
        library.importShared([SharedItem(id: "c", url: "https://x.org", category: "Gone", date: date(5))])
        XCTAssertNil(library.reflections[2].category)
    }

    func testFirstURLInText() {
        XCTAssertEqual(SharedItem.firstURL(in: "Look at this https://www.instagram.com/reel/abc/?x=1 now"),
                       "https://www.instagram.com/reel/abc/?x=1")
        XCTAssertNil(SharedItem.firstURL(in: "no link here"))
    }

    func testInboxKeepsItemsUntilCleared() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inbox-" + UUID().uuidString)
        let inbox = SharedInbox(folder: folder)
        XCTAssertTrue(inbox.items().isEmpty)
        let item = SharedItem(url: "https://example.org", note: "n", date: date(3))
        try inbox.add(item)
        XCTAssertEqual(inbox.items(), [item])
        inbox.clear([item])
        XCTAssertTrue(inbox.items().isEmpty)
    }

    func testAnOldNoteComesBack() {
        var library = Library()
        let composer = FeedComposer(calendar: calendar)
        func memories(_ now: Date) -> [ReflectionEntry] {
            composer.compose(catalog: Catalog(), library: library, now: now, scienceSeed: 1).compactMap {
                if case .memory(let entry) = $0 { return entry } else { return nil }
            }
        }
        library.reflections.append(ReflectionEntry(id: "recent", answer: "new", date: date(18)))
        XCTAssertTrue(memories(date(20)).isEmpty)
        library.reflections.append(ReflectionEntry(id: "old1", answer: "one", date: date(1)))
        library.reflections.append(ReflectionEntry(id: "old2", answer: "two", date: date(2)))
        library.reflections.append(ReflectionEntry(id: "old3", answer: "three", date: date(3)))
        XCTAssertEqual(memories(date(20)).count, 1)
        XCTAssertEqual(memories(date(20)), memories(date(20, hour: 22)))
        // Over a few days, more than one note is shown.
        let shown = Set((20...25).flatMap { memories(date($0)) }.map(\.id))
        XCTAssertGreaterThan(shown.count, 1)
        XCTAssertFalse(shown.contains("recent"))
        library.settings.disabledSources = [.memories]
        XCTAssertTrue(memories(date(20)).isEmpty)
    }

    func testEveryOldNoteIsShownBeforeAnyComesBack() {
        var library = Library()
        let composer = FeedComposer(calendar: calendar)
        for number in 1...5 {
            let written = calendar.date(from: DateComponents(year: 2026, month: 11, day: number, hour: 9))!
            library.reflections.append(ReflectionEntry(id: "old\(number)", answer: "text", date: written))
        }
        func shown(_ days: ClosedRange<Int>) -> [String] {
            days.compactMap { day in
                if case .memory(let entry)? = composer.memoryItem(library: library, now: date(day)) { return entry.id }
                return nil
            }
        }
        // 12 December 2026 starts a round of five days.
        XCTAssertEqual(Set(shown(12...16)).count, 5)
        XCTAssertEqual(Set(shown(17...21)).count, 5)
        XCTAssertNotEqual(shown(12...16), shown(17...21))
    }

    func testOnlyWebLinksAreKept() {
        var library = Library()
        XCTAssertTrue(library.saveLink(url: "https://example.com/a", now: Date()))
        XCTAssertFalse(library.saveLink(url: "tel:+33123456789", now: Date()))
        XCTAssertFalse(library.saveLink(url: "otherapp://do/something", now: Date()))
        XCTAssertFalse(library.saveLink(url: "javascript:alert(1)", now: Date()))
        XCTAssertFalse(library.saveLink(url: "https://", now: Date()))
        XCTAssertEqual(library.saved.count, 1)

        let item = SharedItem(id: "s-1", url: "tel:+33123456789", title: "", note: "Call me",
                              category: nil, tags: [], date: Date())
        XCTAssertEqual(library.importShared([item]), 1)
        XCTAssertNil(library.reflections.last?.url)
    }
}
