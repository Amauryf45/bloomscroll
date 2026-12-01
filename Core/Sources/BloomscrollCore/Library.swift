import Foundation

public struct Settings: Codable, Hashable, Sendable {
    /// Sources switched off by the user.
    public var disabledSources: Set<SourceKind> = []
    /// Where the app downloads the news file from. Empty means no download.
    public var newsFeedURL: String = ""
    /// Chance of recalling a card that the scheduler aims for when it picks the next date.
    public var desiredRetention: Double = 0.9
    /// Upper bound on review cards placed in one feed.
    public var maxReviewsPerFeed: Int = 60
    /// News older than this many days is not offered in the feed.
    public var newsMaxAgeDays: Int = 4
    /// Language of the translations in the built-in Spanish deck: "fr" or "en".
    public var translationLanguage: String = "fr"
    public var speakAutomatically: Bool = true
    /// Identifier of the voice chosen for Spanish; nil picks the best one installed.
    public var spanishVoiceID: String?
    /// Science cards placed in each feed, drawn at random.
    public var sciencePerDay: Int = 3
    /// Colours chosen by the user, as "#RRGGBB" by role name. A missing role uses the default.
    public var themeColors: [String: String] = [:]
    /// A daily notification that invites to open the app.
    public var reminderEnabled = false
    public var reminderHour = 8
    public var reminderMinute = 0
    /// A journal entry must be at least this old to come back in the feed.
    public var memoryMinAgeDays = 7

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings()
        disabledSources = try c.decodeIfPresent(Set<SourceKind>.self, forKey: .disabledSources) ?? d.disabledSources
        newsFeedURL = try c.decodeIfPresent(String.self, forKey: .newsFeedURL) ?? d.newsFeedURL
        desiredRetention = try c.decodeIfPresent(Double.self, forKey: .desiredRetention) ?? d.desiredRetention
        maxReviewsPerFeed = try c.decodeIfPresent(Int.self, forKey: .maxReviewsPerFeed) ?? d.maxReviewsPerFeed
        newsMaxAgeDays = try c.decodeIfPresent(Int.self, forKey: .newsMaxAgeDays) ?? d.newsMaxAgeDays
        translationLanguage = try c.decodeIfPresent(String.self, forKey: .translationLanguage) ?? d.translationLanguage
        speakAutomatically = try c.decodeIfPresent(Bool.self, forKey: .speakAutomatically) ?? d.speakAutomatically
        spanishVoiceID = try c.decodeIfPresent(String.self, forKey: .spanishVoiceID)
        sciencePerDay = try c.decodeIfPresent(Int.self, forKey: .sciencePerDay) ?? d.sciencePerDay
        themeColors = try c.decodeIfPresent([String: String].self, forKey: .themeColors) ?? d.themeColors
        reminderEnabled = try c.decodeIfPresent(Bool.self, forKey: .reminderEnabled) ?? d.reminderEnabled
        reminderHour = try c.decodeIfPresent(Int.self, forKey: .reminderHour) ?? d.reminderHour
        reminderMinute = try c.decodeIfPresent(Int.self, forKey: .reminderMinute) ?? d.reminderMinute
        memoryMinAgeDays = try c.decodeIfPresent(Int.self, forKey: .memoryMinAgeDays) ?? d.memoryMinAgeDays
    }
}

public struct DeckSettings: Codable, Hashable, Sendable {
    public var enabled: Bool
    public var newPerDay: Int?
    /// The deck's two colours as "#RRGGBB": the main one (title, buttons) and the second one
    /// (answer, top of the page). nil uses the default.
    public var mainColor: String?
    public var secondColor: String?

    public init(enabled: Bool = true, newPerDay: Int? = nil, mainColor: String? = nil, secondColor: String? = nil) {
        self.enabled = enabled
        self.newPerDay = newPerDay
        self.mainColor = mainColor
        self.secondColor = secondColor
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        newPerDay = try c.decodeIfPresent(Int.self, forKey: .newPerDay)
        mainColor = try c.decodeIfPresent(String.self, forKey: .mainColor)
        secondColor = try c.decodeIfPresent(String.self, forKey: .secondColor)
    }
}

/// Everything the user owns: their decks, their progress, what they have read and written.
/// Built-in content is not stored here; only the state attached to it is.
public struct Library: Codable, Sendable {
    public var schemaVersion: Int = 1
    public var settings = Settings()

    public var userDecks: [Deck] = []
    public var userCards: [Card] = []
    public var deckSettings: [String: DeckSettings] = [:]
    public var disabledCards: Set<String> = []
    public var progress: [String: CardProgress] = [:]
    public var reviewLog: [ReviewLogEntry] = []

    public var news: [NewsItem] = []
    public var newsSeen: [String: Date] = [:]
    /// No longer used: science cards are drawn at random. Kept so that older saved files still load.
    public var scienceSeen: [String: Date] = [:]

    public var reflections: [ReflectionEntry] = []
    /// The main categories journal entries are filed under. Editable in the journal.
    public var journalCategories: [String] = Library.defaultJournalCategories
    public static let defaultJournalCategories = ["Personal", "People", "Work", "Ideas", "Learning"]
    /// Day keys on which the reflection card was skipped on purpose.
    public var reflectionSkippedDays: Set<String> = []

    public var saved: [SavedLink] = []

    public var habits: [Habit] = []
    /// The habits ticked on each day, by day key.
    public var habitLog: [String: Set<String>] = [:]
    /// Days whose habits form was saved in the feed; the form is not shown again for them.
    public var habitDaysFilled: Set<String> = []

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        settings = try c.decodeIfPresent(Settings.self, forKey: .settings) ?? Settings()
        userDecks = try c.decodeIfPresent([Deck].self, forKey: .userDecks) ?? []
        userCards = try c.decodeIfPresent([Card].self, forKey: .userCards) ?? []
        deckSettings = try c.decodeIfPresent([String: DeckSettings].self, forKey: .deckSettings) ?? [:]
        disabledCards = try c.decodeIfPresent(Set<String>.self, forKey: .disabledCards) ?? []
        progress = try c.decodeIfPresent([String: CardProgress].self, forKey: .progress) ?? [:]
        reviewLog = try c.decodeIfPresent([ReviewLogEntry].self, forKey: .reviewLog) ?? []
        news = try c.decodeIfPresent([NewsItem].self, forKey: .news) ?? []
        newsSeen = try c.decodeIfPresent([String: Date].self, forKey: .newsSeen) ?? [:]
        scienceSeen = try c.decodeIfPresent([String: Date].self, forKey: .scienceSeen) ?? [:]
        reflections = try c.decodeIfPresent([ReflectionEntry].self, forKey: .reflections) ?? []
        journalCategories = try c.decodeIfPresent([String].self, forKey: .journalCategories) ?? Library.defaultJournalCategories
        reflectionSkippedDays = try c.decodeIfPresent(Set<String>.self, forKey: .reflectionSkippedDays) ?? []
        saved = try c.decodeIfPresent([SavedLink].self, forKey: .saved) ?? []
        habits = try c.decodeIfPresent([Habit].self, forKey: .habits) ?? []
        habitLog = try c.decodeIfPresent([String: Set<String>].self, forKey: .habitLog) ?? [:]
        habitDaysFilled = try c.decodeIfPresent(Set<String>.self, forKey: .habitDaysFilled) ?? []
    }

    // MARK: Journal

    /// Every tag used in the journal, most used first.
    public var journalTags: [String] {
        var counts: [String: Int] = [:]
        for entry in reflections { for tag in entry.tags { counts[tag, default: 0] += 1 } }
        return counts.sorted { ($0.value, $1.key) > ($1.value, $0.key) }.map(\.key)
    }

    /// The notes written about one card, newest first. Notes from before cards had an
    /// identifier are matched on their description.
    public func journalNotes(contextID: String?, context: String?) -> [ReflectionEntry] {
        guard contextID != nil || context != nil else { return [] }
        return reflections
            .filter { entry in
                guard entry.isFreeNote else { return false }
                if let id = entry.contextID { return id == contextID }
                return entry.context != nil && entry.context == context
            }
            .sorted { $0.date > $1.date }
    }

    public mutating func renameJournalCategory(_ old: String, to new: String) {
        let name = new.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = journalCategories.firstIndex(of: old) else { return }
        if journalCategories.contains(name), name != old {
            journalCategories.remove(at: index)
        } else {
            journalCategories[index] = name
        }
        for i in reflections.indices where reflections[i].category == old { reflections[i].category = name }
    }

    /// Removes a category. Its entries are kept and become unfiled.
    public mutating func removeJournalCategory(_ name: String) {
        journalCategories.removeAll { $0 == name }
        for i in reflections.indices where reflections[i].category == name { reflections[i].category = nil }
    }

    // MARK: Decks

    public func isDeckEnabled(_ deckID: String) -> Bool {
        deckSettings[deckID]?.enabled ?? true
    }

    public func newPerDay(for deck: Deck) -> Int {
        deckSettings[deck.id]?.newPerDay ?? deck.defaultNewPerDay
    }

    public mutating func setDeckEnabled(_ deckID: String, _ enabled: Bool) {
        var s = deckSettings[deckID] ?? DeckSettings()
        s.enabled = enabled
        deckSettings[deckID] = s
    }

    public mutating func setNewPerDay(_ deckID: String, _ count: Int) {
        var s = deckSettings[deckID] ?? DeckSettings()
        s.newPerDay = max(0, count)
        deckSettings[deckID] = s
    }

    public mutating func setDeckColors(_ deckID: String, main: String?, second: String?) {
        var s = deckSettings[deckID] ?? DeckSettings()
        s.mainColor = main
        s.secondColor = second
        deckSettings[deckID] = s
    }

    public func isCardEnabled(_ cardID: String) -> Bool {
        !disabledCards.contains(cardID)
    }

    public mutating func setCardEnabled(_ cardID: String, _ enabled: Bool) {
        if enabled { disabledCards.remove(cardID) } else { disabledCards.insert(cardID) }
    }

    public mutating func deleteUserDeck(_ deckID: String) {
        let removed = Set(userCards.filter { $0.deckID == deckID }.map(\.id))
        userCards.removeAll { $0.deckID == deckID }
        userDecks.removeAll { $0.id == deckID }
        deckSettings[deckID] = nil
        for id in removed {
            progress[id] = nil
            disabledCards.remove(id)
        }
    }

    public mutating func deleteUserCard(_ cardID: String) {
        userCards.removeAll { $0.id == cardID }
        progress[cardID] = nil
        disabledCards.remove(cardID)
    }

    // MARK: Reviews

    /// Applies a rating to a card and records it.
    public mutating func review(cardID: String, rating: Rating, now: Date, scheduler: Scheduler? = nil) {
        let scheduler = scheduler ?? Scheduler(desiredRetention: settings.desiredRetention)
        let previous = progress[cardID]
        let elapsed = previous.map { max(0, now.timeIntervalSince($0.lastReview) / 86_400) } ?? 0
        progress[cardID] = scheduler.next(previous, rating: rating, now: now)
        reviewLog.append(ReviewLogEntry(cardID: cardID, date: now, rating: rating, elapsedDays: elapsed))
    }

    // MARK: News

    /// Adds downloaded items. An item already known is replaced by the newer copy.
    public mutating func mergeNews(_ items: [NewsItem], keepLast limit: Int = 300) {
        var byID = Dictionary(news.map { ($0.id, $0) }, uniquingKeysWith: { _, new in new })
        for item in items { byID[item.id] = item }
        news = byID.values.sorted { ($0.date, $0.importance, $0.id) > ($1.date, $1.importance, $1.id) }
        if news.count > limit {
            news = Array(news.prefix(limit))
            let kept = Set(news.map(\.id))
            newsSeen = newsSeen.filter { kept.contains($0.key) }
        }
    }

    // MARK: Saved links

    /// Adds a link unless the same address is already waiting. Returns false when nothing was added.
    @discardableResult
    public mutating func saveLink(url: String, title: String = "", note: String = "", now: Date) -> Bool {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard WebAddress.isWeb(trimmed) else { return false }
        if saved.contains(where: { $0.url == trimmed && $0.doneAt == nil }) { return false }
        saved.append(SavedLink(url: trimmed, title: title, note: note, addedAt: now))
        return true
    }

    // MARK: Stats

    public func reviewCount(onDay day: String, calendar: Calendar) -> Int {
        reviewLog.reduce(0) { $0 + (Day.key(for: $1.date, calendar: calendar) == day ? 1 : 0) }
    }

    /// Number of days in a row, ending today or yesterday, with at least one review or reflection.
    public func streak(now: Date, calendar: Calendar) -> Int {
        var active = Set(reviewLog.map { Day.key(for: $0.date, calendar: calendar) })
        for entry in reflections { active.insert(Day.key(for: entry.date, calendar: calendar)) }
        var cursor = now
        if !active.contains(Day.key(for: cursor, calendar: calendar)) {
            cursor = cursor.addingTimeInterval(-86_400)
        }
        var count = 0
        while active.contains(Day.key(for: cursor, calendar: calendar)) {
            count += 1
            cursor = cursor.addingTimeInterval(-86_400)
        }
        return count
    }
}

/// Days roll over at 4 in the morning, so a late-night session still counts for the day before.
public enum Day {
    public static let rolloverHour = 4

    public static func key(for date: Date, calendar: Calendar) -> String {
        let shifted = date.addingTimeInterval(TimeInterval(-rolloverHour * 3600))
        let parts = calendar.dateComponents([.year, .month, .day], from: shifted)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Noon on the day a key names, or nil when the key is not a date.
    public static func date(forKey key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    /// The key of the day a number of days after (or, when negative, before) the given one.
    public static func shift(_ key: String, by days: Int, calendar: Calendar) -> String {
        guard let date = date(forKey: key, calendar: calendar),
              let moved = calendar.date(byAdding: .day, value: days, to: date) else { return key }
        let parts = calendar.dateComponents([.year, .month, .day], from: moved)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// Whole days from a fixed origin to the given date, used to rotate daily content.
    public static func index(for date: Date, calendar: Calendar) -> Int {
        let shifted = date.addingTimeInterval(TimeInterval(-rolloverHour * 3600))
        let origin = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)) ?? Date(timeIntervalSince1970: 0)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: origin),
                                           to: calendar.startOfDay(for: shifted)).day ?? 0
        return days
    }

    /// The first moment of the next day, by the 4 a.m. rule.
    public static func endOfDay(for date: Date, calendar: Calendar) -> Date {
        let shifted = date.addingTimeInterval(TimeInterval(-rolloverHour * 3600))
        let start = calendar.startOfDay(for: shifted)
        let next = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        return next.addingTimeInterval(TimeInterval(rolloverHour * 3600))
    }
}

/// Links can arrive from outside (the share sheet, a bloomscroll:// address), and the app
/// opens them later. Only web addresses are kept, so that nothing can plant a link that
/// would start a call or open another app.
public enum WebAddress {
    public static func isWeb(_ address: String) -> Bool {
        guard let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return false }
        return true
    }
}
