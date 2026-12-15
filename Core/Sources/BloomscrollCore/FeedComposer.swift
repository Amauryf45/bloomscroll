import Foundation

/// Builds today's feed. The feed is finite on purpose: it ends with an "all done" card.
///
/// Each source proposes its items; the composer then weaves flashcards and the other
/// items together. Adding a new kind of content means adding a source here and a case
/// to `FeedItem`.
public struct FeedComposer: Sendable {
    public var calendar: Calendar
    /// One non-flashcard item is placed after this many flashcards. 1 means they alternate.
    public var flashcardsBetweenExtras = 1
    /// One new card is placed after this many review cards.
    public var reviewsBetweenNew = 3
    /// No new cards are added while more reviews than this are waiting.
    public var backlogLimit = 60

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// `scienceSeed` fixes the random choice of science cards; leave it out for a fresh draw.
    public func compose(catalog: Catalog, library: Library, now: Date, extraNewCards: Int = 0,
                        scienceSeed: UInt64? = nil) -> [FeedItem] {
        let disabled = library.settings.disabledSources

        let flashcards = disabled.contains(.flashcards)
            ? [] : flashcardItems(catalog: catalog, library: library, now: now, extraNewCards: extraNewCards)

        var extras: [FeedItem] = []
        let news = disabled.contains(.news) ? [] : newsItems(library: library, now: now)
        let reflection = disabled.contains(.reflection) ? nil : reflectionItem(catalog: catalog, library: library, now: now)
        let saved = disabled.contains(.saved) ? nil : savedItem(library: library, now: now)

        let science = disabled.contains(.science) ? [] : scienceItems(catalog: catalog, library: library, seed: scienceSeed)

        // The biggest news opens the feed; the reflection and the saved link come early. Then
        // the other news, with a science card after every two.
        var remainingNews = news
        if !remainingNews.isEmpty { extras.append(remainingNews.removeFirst()) }
        if let reflection { extras.append(reflection) }
        if !disabled.contains(.memories), let memory = memoryItem(library: library, now: now) { extras.append(memory) }
        if let saved { extras.append(saved) }
        var scienceIndex = 0
        for (index, item) in remainingNews.enumerated() {
            extras.append(item)
            if (index + 1) % 2 == 0, scienceIndex < science.count {
                extras.append(science[scienceIndex])
                scienceIndex += 1
            }
        }
        extras.append(contentsOf: science[scienceIndex...])

        var feed: [FeedItem] = []
        // The habits form always comes first.
        if !disabled.contains(.habits), let habits = habitsItem(library: library, now: now) { feed.append(habits) }
        var extraIndex = 0
        if extraIndex < extras.count {
            feed.append(extras[extraIndex])
            extraIndex += 1
        }
        for (index, card) in flashcards.enumerated() {
            feed.append(card)
            if (index + 1) % flashcardsBetweenExtras == 0, extraIndex < extras.count {
                feed.append(extras[extraIndex])
                extraIndex += 1
            }
        }
        feed.append(contentsOf: extras[extraIndex...])
        feed.append(.end)
        return feed
    }

    // MARK: Sources

    func flashcardItems(catalog: Catalog, library: Library, now: Date, extraNewCards: Int) -> [FeedItem] {
        let today = Day.key(for: now, calendar: calendar)
        var reviews: [(Card, CardProgress)] = []
        var fresh: [Card] = []

        for deck in catalog.decks where library.isDeckEnabled(deck.id) {
            let cards = catalog.cards(in: deck.id).filter { library.isCardEnabled($0.id) }
            var introducedToday = 0
            var unseen: [Card] = []
            for card in cards {
                if let progress = library.progress[card.id] {
                    if Day.key(for: progress.introducedAt, calendar: calendar) == today { introducedToday += 1 }
                    if progress.due <= now { reviews.append((card, progress)) }
                } else {
                    unseen.append(card)
                }
            }
            let quota = max(0, library.newPerDay(for: deck) - introducedToday) + extraNewCards
            fresh.append(contentsOf: unseen.prefix(quota))
        }

        if reviews.count > backlogLimit && extraNewCards == 0 { fresh = [] }
        reviews.sort { ($0.1.due, $0.0.id) < ($1.1.due, $1.0.id) }
        let reviewItems = reviews.prefix(library.settings.maxReviewsPerFeed).map { FeedItem.flashcard($0.0, isNew: false) }
        let newItems = interleaveByDeck(fresh).map { FeedItem.flashcard($0, isNew: true) }

        var result: [FeedItem] = []
        var newIndex = 0
        for (index, item) in reviewItems.enumerated() {
            result.append(item)
            if (index + 1) % reviewsBetweenNew == 0, newIndex < newItems.count {
                result.append(newItems[newIndex])
                newIndex += 1
            }
        }
        result.append(contentsOf: newItems[newIndex...])
        return result
    }

    /// Takes one card from each deck in turn so that decks are mixed, while each deck keeps its own order.
    func interleaveByDeck(_ cards: [Card]) -> [Card] {
        var queues: [[Card]] = []
        var indexByDeck: [String: Int] = [:]
        for card in cards {
            if let index = indexByDeck[card.deckID] {
                queues[index].append(card)
            } else {
                indexByDeck[card.deckID] = queues.count
                queues.append([card])
            }
        }
        var result: [Card] = []
        var position = 0
        while result.count < cards.count {
            for queue in queues where position < queue.count { result.append(queue[position]) }
            position += 1
        }
        return result
    }

    func newsItems(library: Library, now: Date) -> [FeedItem] {
        let oldest = Day.key(for: now.addingTimeInterval(TimeInterval(-library.settings.newsMaxAgeDays * 86_400)),
                             calendar: calendar)
        return library.news
            .filter { library.newsSeen[$0.id] == nil && $0.date >= oldest }
            .sorted { ($0.importance, $0.date, $0.id) > ($1.importance, $1.date, $1.id) }
            .map { FeedItem.news($0) }
    }

    /// A few science cards drawn at random each time the feed is built. Cards already seen
    /// can come back.
    func scienceItems(catalog: Catalog, library: Library, seed: UInt64?) -> [FeedItem] {
        let count = max(0, library.settings.sciencePerDay)
        guard count > 0 else { return [] }
        var facts = catalog.scienceFacts
        if let seed {
            var generator = SeededGenerator(state: seed)
            facts.shuffle(using: &generator)
        } else {
            facts.shuffle()
        }
        return facts.prefix(count).map { FeedItem.science($0) }
    }

    /// The form for yesterday's habits, until it has been saved.
    func habitsItem(library: Library, now: Date) -> FeedItem? {
        let day = Day.shift(Day.key(for: now, calendar: calendar), by: -1, calendar: calendar)
        guard !library.habitDaysFilled.contains(day),
              !library.habits(onDay: day, calendar: calendar).isEmpty else { return nil }
        return .habits(day: day)
    }

    func reflectionItem(catalog: Catalog, library: Library, now: Date) -> FeedItem? {
        let today = Day.key(for: now, calendar: calendar)
        guard !catalog.reflectionQuestions.isEmpty,
              !library.reflectionSkippedDays.contains(today),
              !library.reflections.contains(where: { !$0.isFreeNote && Day.key(for: $0.date, calendar: calendar) == today })
        else { return nil }
        let index = Day.index(for: now, calendar: calendar)
        let count = catalog.reflectionQuestions.count
        return .reflection(catalog.reflectionQuestions[((index % count) + count) % count])
    }

    /// One older journal entry a day. The choice stays the same during a day, and every old
    /// entry is shown once before any of them comes back: the days are cut into rounds as
    /// long as the number of entries, and each round goes through them in a new mixed order.
    func memoryItem(library: Library, now: Date) -> FeedItem? {
        let limit = now.addingTimeInterval(TimeInterval(-max(1, library.settings.memoryMinAgeDays) * 86_400))
        let old = library.reflections.filter { $0.date <= limit }
        guard !old.isEmpty else { return nil }
        let index = max(0, Day.index(for: now, calendar: calendar))
        let round = index / old.count
        let order = old.sorted {
            (FeedComposer.mix($0.id, round), $0.id) < (FeedComposer.mix($1.id, round), $1.id)
        }
        return .memory(order[index % old.count])
    }

    /// A number that depends on the text and the round, the same on every launch
    /// (FNV-1a, then the SplitMix64 finishing step so that a new round reorders everything).
    static func mix(_ text: String, _ round: Int) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1_099_511_628_211
        }
        hash = hash &+ UInt64(truncatingIfNeeded: round) &* 0x9E37_79B9_7F4A_7C15
        hash = (hash ^ (hash >> 30)) &* 0xBF58_476D_1CE4_E5B9
        hash = (hash ^ (hash >> 27)) &* 0x94D0_49BB_1331_11EB
        return hash ^ (hash >> 31)
    }

    /// One saved link a day: the one shown longest ago, never the same one twice in a day.
    func savedItem(library: Library, now: Date) -> FeedItem? {
        let today = Day.key(for: now, calendar: calendar)
        let waiting = library.saved.filter { $0.doneAt == nil }
        if waiting.contains(where: { link in
            link.lastShownAt.map { Day.key(for: $0, calendar: calendar) == today } ?? false
        }) {
            return nil
        }
        let next = waiting.min { a, b in
            (a.lastShownAt ?? .distantPast, a.addedAt) < (b.lastShownAt ?? .distantPast, b.addedAt)
        }
        return next.map { .saved($0) }
    }
}

/// A small repeatable random source (SplitMix64), used so that tests get the same draw every time.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
