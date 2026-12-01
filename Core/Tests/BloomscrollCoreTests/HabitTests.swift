import XCTest
@testable import BloomscrollCore

final class HabitTests: XCTestCase {
    let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    func date(_ day: Int, hour: Int = 9, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    func compose(_ library: Library, now: Date) -> [FeedItem] {
        FeedComposer(calendar: calendar).compose(catalog: Catalog(), library: library, now: now, scienceSeed: 1)
    }

    func testDayShiftCrossesMonths() {
        XCTAssertEqual(Day.shift("2026-12-01", by: -1, calendar: calendar), "2026-11-30")
        XCTAssertEqual(Day.shift("2026-12-31", by: 1, calendar: calendar), "2027-01-01")
    }

    func testNoHabitsMeansNoForm() {
        XCTAssertFalse(compose(Library(), now: date(10)).contains { $0.id.hasPrefix("habits:") })
    }

    func testFormIsFirstAndAsksAboutYesterday() {
        var library = Library()
        library.addHabit(name: "Stretch", now: date(10))
        library.news = [NewsItem(id: "n", date: "2026-12-10", headline: "h", short: "s")]
        XCTAssertEqual(compose(library, now: date(10)).first, .habits(day: "2026-12-09"))
        // Before 4 in the morning it is still the day before.
        XCTAssertEqual(compose(library, now: date(11, hour: 2)).first, .habits(day: "2026-12-09"))
    }

    func testFormGoesAwayOnceSavedAndComesBackNextDay() {
        var library = Library()
        library.addHabit(name: "Stretch", now: date(10))
        library.habitDaysFilled.insert("2026-12-09")
        XCTAssertFalse(compose(library, now: date(10)).contains { $0.id.hasPrefix("habits:") })
        XCTAssertEqual(compose(library, now: date(11)).first, .habits(day: "2026-12-10"))
    }

    func testSwitchedOffOrArchivedMeansNoForm() {
        var library = Library()
        let habit = library.addHabit(name: "Stretch", now: date(5))!
        library.settings.disabledSources = [.habits]
        XCTAssertFalse(compose(library, now: date(10)).contains { $0.id.hasPrefix("habits:") })
        library.settings.disabledSources = []
        library.setHabitArchived(habit.id, true, now: date(8))
        XCTAssertFalse(compose(library, now: date(10)).contains { $0.id.hasPrefix("habits:") })
        // The days before it was archived still list it.
        XCTAssertEqual(library.habits(onDay: "2026-12-07", calendar: calendar).count, 1)
        XCTAssertEqual(library.habits(onDay: "2026-12-08", calendar: calendar).count, 0)
        library.setHabitArchived(habit.id, false, now: date(9))
        XCTAssertEqual(compose(library, now: date(10)).first, .habits(day: "2026-12-09"))
    }

    func testTickingAndScore() {
        var library = Library()
        let a = library.addHabit(name: "Stretch", now: date(5))!
        let b = library.addHabit(name: "Read", now: date(5))!
        library.setHabit(a.id, done: true, onDay: "2026-12-09")
        XCTAssertTrue(library.isHabitDone(a.id, onDay: "2026-12-09"))
        XCTAssertFalse(library.isHabitDone(b.id, onDay: "2026-12-09"))
        XCTAssertEqual(library.habitScore(onDay: "2026-12-09", calendar: calendar).done, 1)
        XCTAssertEqual(library.habitScore(onDay: "2026-12-09", calendar: calendar).total, 2)
        library.setHabit(a.id, done: false, onDay: "2026-12-09")
        XCTAssertNil(library.habitLog["2026-12-09"])
    }

    func testStats() {
        var library = Library()
        let habit = library.addHabit(name: "Stretch", now: date(1))!
        // Done on the 3rd, 4th, 5th, then the 8th and 9th. Today is the 10th.
        for day in [3, 4, 5, 8, 9] { library.setHabit(habit.id, done: true, onDay: String(format: "2026-12-%02d", day)) }
        let stats = library.habitStats(habit.id, now: date(10), calendar: calendar)
        XCTAssertEqual(stats.total, 5)
        XCTAssertEqual(stats.done7, 5)
        XCTAssertEqual(stats.tracked7, 7)
        XCTAssertEqual(stats.done30, 5)
        // Created on the 1st, so it counts from 30 November: ten days up to the 9th.
        XCTAssertEqual(stats.tracked30, 10)
        XCTAssertEqual(stats.currentStreak, 2)
        XCTAssertEqual(stats.bestStreak, 3)
        // Ticking today extends the run.
        library.setHabit(habit.id, done: true, onDay: "2026-12-10")
        XCTAssertEqual(library.habitStats(habit.id, now: date(10), calendar: calendar).currentStreak, 3)
    }

    func testEveryThreeDaysKeepsTheRun() throws {
        var library = Library()
        let habit = library.addHabit(name: "Run", everyDays: 3, now: date(1))!
        // Done on the 2nd, 5th, 7th: no gap longer than 3 days. Today is the 10th.
        for day in [2, 5, 7] { library.setHabit(habit.id, done: true, onDay: String(format: "2026-12-%02d", day)) }
        var stats = library.habitStats(habit.id, now: date(10), calendar: calendar)
        XCTAssertEqual(stats.bestStreak, 3)
        // Last done on the 7th: the 8th and 9th may be skipped, so the run is alive on the 10th.
        XCTAssertEqual(stats.currentStreak, 3)
        XCTAssertEqual(stats.expected7, 3)
        XCTAssertEqual(stats.done7, 2)
        // On the 12th, the 10th has passed without it: the run is over.
        stats = library.habitStats(habit.id, now: date(12), calendar: calendar)
        XCTAssertEqual(stats.currentStreak, 0)
        XCTAssertEqual(stats.bestStreak, 3)
        // On the 11th the form for the 10th can still be ticked, so it is not lost yet.
        XCTAssertEqual(library.habitStats(habit.id, now: date(11), calendar: calendar).currentStreak, 3)
        // A gap of 4 days starts a new run.
        library.setHabit(habit.id, done: true, onDay: "2026-12-11")
        XCTAssertEqual(library.habitStats(habit.id, now: date(12), calendar: calendar).currentStreak, 1)
        // A skipped free day is not a miss in the day's score.
        XCTAssertEqual(library.habitScore(onDay: "2026-12-08", calendar: calendar).total, 0)
        // Habits saved before the rhythm existed are daily.
        let old = try JSONDecoder().decode(Habit.self, from: Data(#"{"id":"a","name":"n","emoji":"","createdAt":0}"#.utf8))
        XCTAssertEqual(old.everyDays, 1)
    }

    func testDeleteRemovesTicksAndOldFilesLoad() throws {
        var library = Library()
        let habit = library.addHabit(name: "Stretch", now: date(1))!
        library.setHabit(habit.id, done: true, onDay: "2026-12-09")
        let copy = try JSONDecoder().decode(Library.self, from: JSONEncoder().encode(library))
        XCTAssertEqual(copy.habits, library.habits)
        XCTAssertEqual(copy.habitLog, library.habitLog)
        library.deleteHabit(habit.id)
        XCTAssertTrue(library.habits.isEmpty)
        XCTAssertTrue(library.habitLog.isEmpty)
        let old = try JSONDecoder().decode(Library.self, from: Data("{}".utf8))
        XCTAssertTrue(old.habits.isEmpty)
    }

    func testNotesAttachToADayOfHabits() {
        var library = Library()
        let id = FeedItem.habitsID(day: "2026-12-09")
        library.reflections.append(ReflectionEntry(answer: "Slept badly", date: date(10), context: "Habits", contextID: id))
        XCTAssertEqual(library.journalNotes(contextID: id, context: "Habits").count, 1)
        XCTAssertEqual(FeedItem.habits(day: "2026-12-09").id, id)
    }
}
