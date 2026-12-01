import XCTest
@testable import BloomscrollCore

/// Expected values come from an independent implementation checked against the published
/// py-fsrs reference tests (see research/spanish-and-spaced-repetition.md in the notes).
final class SchedulerTests: XCTestCase {
    var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    lazy var scheduler = Scheduler(desiredRetention: 0.9, calendar: calendar)

    func date(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour))!
            .addingTimeInterval(Double(day - 1) * 86_400)
    }

    func progress(s: Double, d: Double, last: Date) -> CardProgress {
        CardProgress(stability: s, difficulty: d, due: last, lastReview: last, reps: 1, lapses: 0, introducedAt: last)
    }

    func testFirstReview() {
        let expected: [(Rating, Double, Double, Double)] = [
            (.again, 0.212, 6.4133, 1), (.hard, 1.2931, 5.112171, 1),
            (.good, 2.3065, 2.118104, 2), (.easy, 8.2956, 1.0, 8),
        ]
        for (rating, s, d, interval) in expected {
            let next = scheduler.next(nil, rating: rating, now: date(1))
            XCTAssertEqual(next.stability, s, accuracy: 1e-4)
            XCTAssertEqual(next.difficulty, d, accuracy: 1e-4)
            XCTAssertEqual(scheduler.interval(stability: next.stability), interval)
        }
    }

    func testReviewAfterTwoDays() {
        let before = progress(s: 2.3065, d: 2.118104, last: date(1))
        XCTAssertEqual(scheduler.retrievability(elapsedDays: 2, stability: 2.3065), 0.909493, accuracy: 1e-4)
        let expected: [(Rating, Double, Double, Double)] = [
            (.again, 0.607580, 7.394503, 1), (.hard, 7.513320, 4.752858, 8),
            (.good, 10.964332, 2.111214, 11), (.easy, 18.521754, 1.0, 19),
        ]
        for (rating, s, d, interval) in expected {
            let next = scheduler.next(before, rating: rating, now: date(3))
            XCTAssertEqual(next.stability, s, accuracy: 1e-4, "\(rating)")
            XCTAssertEqual(next.difficulty, d, accuracy: 1e-4, "\(rating)")
            XCTAssertEqual(scheduler.interval(stability: next.stability), interval, "\(rating)")
        }
    }

    func testOnTimeEarlyAndLateReviews() {
        let before = progress(s: 10, d: 5, last: date(1))
        let onTime = scheduler.next(before, rating: .good, now: date(11))
        XCTAssertEqual(onTime.stability, 32.026729, accuracy: 1e-3)
        XCTAssertEqual(onTime.difficulty, 4.990228, accuracy: 1e-4)
        let forgotten = scheduler.next(before, rating: .again, now: date(11))
        XCTAssertEqual(forgotten.stability, 1.391987, accuracy: 1e-4)
        XCTAssertEqual(forgotten.difficulty, 8.341762, accuracy: 1e-4)
        XCTAssertEqual(forgotten.lapses, 1)
        XCTAssertEqual(scheduler.next(before, rating: .good, now: date(6)).stability, 22.928696, accuracy: 1e-3)
        XCTAssertEqual(scheduler.next(before, rating: .good, now: date(21)).stability, 44.698234, accuracy: 1e-3)
        XCTAssertEqual(scheduler.next(before, rating: .again, now: date(21)).stability, 1.521856, accuracy: 1e-4)
    }

    func testSameDayReview() {
        let before = progress(s: 2.3065, d: 2.118104, last: date(1, hour: 9))
        let expected: [(Rating, Double, Double)] = [
            (.again, 0.775084, 7.394503), (.hard, 2.3065, 4.752858),
            (.good, 2.3065, 2.111214), (.easy, 3.946054, 1.0),
        ]
        for (rating, s, d) in expected {
            let next = scheduler.next(before, rating: rating, now: date(1, hour: 15))
            XCTAssertEqual(next.stability, s, accuracy: 1e-4, "\(rating)")
            XCTAssertEqual(next.difficulty, d, accuracy: 1e-4, "\(rating)")
            XCTAssertEqual(next.lapses, 0)
        }
    }

    func testIntervalFollowsDesiredRetention() {
        let expected: [(Double, Double)] = [(0.95, 4), (0.90, 10), (0.85, 19), (0.80, 33), (0.70, 93)]
        for (retention, interval) in expected {
            XCTAssertEqual(Scheduler(desiredRetention: retention).interval(stability: 10), interval)
        }
        XCTAssertEqual(scheduler.retrievability(elapsedDays: 30, stability: 10), 0.809388, accuracy: 1e-5)
    }

    /// Six reviews, each on the day the card is due, with one lapse in the middle.
    func testSequenceWithoutLearningSteps() {
        let ratings: [Rating] = [.good, .good, .good, .again, .good, .good]
        let expected: [(Double, Double, Int)] = [
            (2.3065, 2.118104, 2), (10.964332, 2.111214, 11), (46.280217, 2.104331, 46),
            (2.932580, 7.389976, 3), (7.778226, 7.377814, 8), (18.781634, 7.365665, 19),
        ]
        var state: CardProgress?
        var day = 1
        for (rating, (s, d, interval)) in zip(ratings, expected) {
            let next = scheduler.next(state, rating: rating, now: date(day))
            XCTAssertEqual(next.stability, s, accuracy: 2e-3)
            XCTAssertEqual(next.difficulty, d, accuracy: 1e-4)
            XCTAssertEqual(Int(scheduler.interval(stability: next.stability)), interval)
            state = next
            day += interval
        }
    }

    func testDueDates() {
        let now = date(1, hour: 22)
        let good = scheduler.next(nil, rating: .good, now: now)
        // Two days later, available from 4 in the morning.
        XCTAssertEqual(good.due, date(3, hour: 4))
        let again = scheduler.next(nil, rating: .again, now: now)
        XCTAssertEqual(again.due, now.addingTimeInterval(600))
    }

    func testEveningThenMorningCountsAsOneDay() {
        let evening = scheduler.next(nil, rating: .good, now: date(1, hour: 23))
        let morning = scheduler.next(evening, rating: .good, now: date(2, hour: 8))
        XCTAssertGreaterThan(morning.stability, evening.stability)
    }
}
