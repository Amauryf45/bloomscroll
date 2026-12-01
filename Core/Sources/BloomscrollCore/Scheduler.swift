import Foundation

/// FSRS-6 with the default parameters, without learning steps.
///
/// The model tracks two numbers per card. Stability is the number of days after which the
/// chance of recalling the card falls to 90%. Difficulty runs from 1 to 10. After each
/// rating both are updated, and the next date is the day on which the predicted chance of
/// recall reaches the desired retention.
///
/// Formulas and defaults: https://github.com/open-spaced-repetition/fsrs4anki/wiki/The-Algorithm
public struct Scheduler: Sendable {
    public static let defaultWeights: [Double] = [
        0.212, 1.2931, 2.3065, 8.2956, 6.4133, 0.8334, 3.0194, 0.001, 1.8722, 0.1666, 0.796,
        1.4835, 0.0614, 0.2629, 1.6483, 0.6014, 1.8729, 0.5425, 0.0912, 0.0658, 0.1542,
    ]

    public var w: [Double]
    public var desiredRetention: Double
    public var maximumIntervalDays: Double = 36_500
    /// A forgotten card comes back after this delay, inside the same session.
    public var relearnDelay: TimeInterval = 10 * 60
    public var calendar: Calendar

    public init(desiredRetention: Double = 0.9, weights: [Double] = Scheduler.defaultWeights,
                calendar: Calendar = .current) {
        self.w = weights
        self.desiredRetention = min(0.97, max(0.7, desiredRetention))
        self.calendar = calendar
    }

    var decay: Double { -w[20] }
    var factor: Double { pow(0.9, 1 / decay) - 1 }

    // MARK: Formulas

    /// Chance of recalling a card `elapsedDays` after its last review.
    public func retrievability(elapsedDays: Double, stability: Double) -> Double {
        pow(1 + factor * max(0, elapsedDays) / stability, decay)
    }

    /// Days after which the chance of recall reaches the desired retention.
    public func interval(stability: Double) -> Double {
        let raw = stability / factor * (pow(desiredRetention, 1 / decay) - 1)
        return min(maximumIntervalDays, max(1, raw.rounded(.toNearestOrEven)))
    }

    public func initialStability(_ rating: Rating) -> Double {
        max(0.001, w[rating.rawValue - 1])
    }

    public func initialDifficulty(_ rating: Rating) -> Double {
        clampDifficulty(rawInitialDifficulty(rating))
    }

    func rawInitialDifficulty(_ rating: Rating) -> Double {
        w[4] - exp(w[5] * Double(rating.rawValue - 1)) + 1
    }

    public func nextDifficulty(_ difficulty: Double, rating: Rating) -> Double {
        let delta = -w[6] * Double(rating.rawValue - 3)
        let damped = difficulty + delta * (10 - difficulty) / 9
        let reverted = w[7] * rawInitialDifficulty(.easy) + (1 - w[7]) * damped
        return clampDifficulty(reverted)
    }

    /// New stability after a successful recall (hard, good or easy).
    public func stabilityAfterRecall(difficulty d: Double, stability s: Double, retrievability r: Double,
                                     rating: Rating) -> Double {
        let hardPenalty = rating == .hard ? w[15] : 1
        let easyBonus = rating == .easy ? w[16] : 1
        let growth = exp(w[8]) * (11 - d) * pow(s, -w[9]) * (exp(w[10] * (1 - r)) - 1) * hardPenalty * easyBonus
        return s * (1 + growth)
    }

    /// New stability after forgetting the card.
    public func stabilityAfterLapse(difficulty d: Double, stability s: Double, retrievability r: Double) -> Double {
        let lapsed = w[11] * pow(d, -w[12]) * (pow(s + 1, w[13]) - 1) * exp(w[14] * (1 - r))
        let ceiling = s / exp(w[17] * w[18])
        return max(0.001, min(lapsed, ceiling))
    }

    /// New stability when the card is reviewed again on the same day.
    public func stabilityAfterSameDayReview(stability s: Double, rating: Rating) -> Double {
        var increase = exp(w[17] * (Double(rating.rawValue) - 3 + w[18])) * pow(s, -w[19])
        if rating.rawValue >= 2 { increase = max(1, increase) }
        return max(0.001, s * increase)
    }

    func clampDifficulty(_ value: Double) -> Double { min(10, max(1, value)) }

    // MARK: Scheduling

    public func next(_ previous: CardProgress?, rating: Rating, now: Date) -> CardProgress {
        guard let previous else {
            let stability = initialStability(rating)
            return CardProgress(
                stability: stability, difficulty: initialDifficulty(rating),
                due: dueDate(stability: stability, rating: rating, now: now), lastReview: now,
                reps: 1, lapses: 0, introducedAt: now)
        }

        // Elapsed time is counted in whole days, by the 4 a.m. rule: a card studied in the
        // evening and reviewed the next morning counts as one day later, not as the same day.
        let elapsed = Double(max(0, Day.index(for: now, calendar: calendar)
            - Day.index(for: previous.lastReview, calendar: calendar)))
        let sameDay = elapsed == 0
        let stability: Double
        if sameDay {
            stability = stabilityAfterSameDayReview(stability: previous.stability, rating: rating)
        } else {
            let r = retrievability(elapsedDays: elapsed, stability: previous.stability)
            stability = rating == .again
                ? stabilityAfterLapse(difficulty: previous.difficulty, stability: previous.stability, retrievability: r)
                : stabilityAfterRecall(difficulty: previous.difficulty, stability: previous.stability,
                                       retrievability: r, rating: rating)
        }

        var result = previous
        result.stability = stability
        result.difficulty = nextDifficulty(previous.difficulty, rating: rating)
        result.lastReview = now
        result.reps += 1
        if rating == .again && !sameDay { result.lapses += 1 }
        result.due = dueDate(stability: stability, rating: rating, now: now)
        return result
    }

    /// A forgotten card is due again in a few minutes. Any other card is due at the start
    /// of its target day, so that it is available from the morning on.
    func dueDate(stability: Double, rating: Rating, now: Date) -> Date {
        if rating == .again { return now.addingTimeInterval(relearnDelay) }
        let days = interval(stability: stability)
        let startOfTomorrow = Day.endOfDay(for: now, calendar: calendar)
        return calendar.date(byAdding: .day, value: Int(days) - 1, to: startOfTomorrow)
            ?? startOfTomorrow.addingTimeInterval((days - 1) * 86_400)
    }

    /// Days until the next review for each rating, used to label the buttons.
    public func previewIntervals(_ previous: CardProgress?, now: Date) -> [Rating: Double] {
        var result: [Rating: Double] = [:]
        for rating in Rating.allCases {
            let next = self.next(previous, rating: rating, now: now)
            result[rating] = rating == .again ? 0 : interval(stability: next.stability)
        }
        return result
    }
}
