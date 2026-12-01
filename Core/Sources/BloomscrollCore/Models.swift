import Foundation

// MARK: - Flashcards

/// A group of flashcards. Built-in decks ship with the app; user decks are created in the app.
public struct Deck: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var summary: String
    public var emoji: String
    public var isBuiltin: Bool
    /// How many never-seen cards this deck may add to the feed each day, unless overridden in settings.
    public var defaultNewPerDay: Int

    public init(id: String, name: String, summary: String = "", emoji: String = "🗂️",
                isBuiltin: Bool = false, defaultNewPerDay: Int = 5) {
        self.id = id
        self.name = name
        self.summary = summary
        self.emoji = emoji
        self.isBuiltin = isBuiltin
        self.defaultNewPerDay = defaultNewPerDay
    }
}

public struct Card: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var deckID: String
    /// Shown first.
    public var prompt: String
    /// Shown after the reveal.
    public var answer: String
    /// Language code used to read the prompt aloud (for example "es-ES"). Nil means silent.
    public var promptLang: String?
    public var answerLang: String?
    /// Small line above the prompt, such as "Say it in Spanish".
    public var instruction: String?
    /// Extra explanation shown after the reveal.
    public var note: String?
    public var tags: [String]
    /// Position in the deck. New cards are introduced in this order.
    public var order: Int

    public init(id: String, deckID: String, prompt: String, answer: String,
                promptLang: String? = nil, answerLang: String? = nil,
                instruction: String? = nil, note: String? = nil,
                tags: [String] = [], order: Int = 0) {
        self.id = id
        self.deckID = deckID
        self.prompt = prompt
        self.answer = answer
        self.promptLang = promptLang
        self.answerLang = answerLang
        self.instruction = instruction
        self.note = note
        self.tags = tags
        self.order = order
    }
}

public enum Rating: Int, Codable, CaseIterable, Sendable {
    case again = 1, hard = 2, good = 3, easy = 4
}

/// The memory state of one card. A card with no progress has never been studied.
public struct CardProgress: Codable, Hashable, Sendable {
    /// Days until the chance of recalling the card drops to 90%.
    public var stability: Double
    /// From 1 (easy) to 10 (hard).
    public var difficulty: Double
    public var due: Date
    public var lastReview: Date
    public var reps: Int
    public var lapses: Int
    public var introducedAt: Date

    public init(stability: Double, difficulty: Double, due: Date, lastReview: Date,
                reps: Int, lapses: Int, introducedAt: Date) {
        self.stability = stability
        self.difficulty = difficulty
        self.due = due
        self.lastReview = lastReview
        self.reps = reps
        self.lapses = lapses
        self.introducedAt = introducedAt
    }
}

public struct ReviewLogEntry: Codable, Hashable, Sendable {
    public var cardID: String
    public var date: Date
    public var rating: Rating
    /// Days since the previous review, 0 for a first review.
    public var elapsedDays: Double

    public init(cardID: String, date: Date, rating: Rating, elapsedDays: Double) {
        self.cardID = cardID
        self.date = date
        self.rating = rating
        self.elapsedDays = elapsedDays
    }
}

// MARK: - News

public struct NewsSource: Codable, Hashable, Sendable {
    public var title: String
    public var url: String

    public init(title: String, url: String) {
        self.title = title
        self.url = url
    }
}

public struct NewsItem: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    /// ISO day, for example "2026-11-30".
    public var date: String
    public var headline: String
    /// Two to four lines shown in the feed.
    public var short: String
    /// The longer summary, one main idea per entry.
    public var keyPoints: [String]
    public var whyItMatters: String?
    public var imageURL: String?
    public var sources: [NewsSource]
    public var tags: [String]
    /// 0 to 100. Higher is bigger news.
    public var importance: Int

    public init(id: String, date: String, headline: String, short: String, keyPoints: [String] = [],
                whyItMatters: String? = nil, imageURL: String? = nil, sources: [NewsSource] = [],
                tags: [String] = [], importance: Int = 50) {
        self.id = id
        self.date = date
        self.headline = headline
        self.short = short
        self.keyPoints = keyPoints
        self.whyItMatters = whyItMatters
        self.imageURL = imageURL
        self.sources = sources
        self.tags = tags
        self.importance = importance
    }

    enum CodingKeys: String, CodingKey {
        case id, date, headline, short, keyPoints, whyItMatters, imageURL, sources, tags, importance
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        date = try c.decode(String.self, forKey: .date)
        headline = try c.decode(String.self, forKey: .headline)
        short = try c.decode(String.self, forKey: .short)
        keyPoints = try c.decodeIfPresent([String].self, forKey: .keyPoints) ?? []
        whyItMatters = try c.decodeIfPresent(String.self, forKey: .whyItMatters)
        imageURL = try c.decodeIfPresent(String.self, forKey: .imageURL)
        sources = try c.decodeIfPresent([NewsSource].self, forKey: .sources) ?? []
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        importance = try c.decodeIfPresent(Int.self, forKey: .importance) ?? 50
    }
}

/// The file the news pipeline publishes and the app downloads.
public struct NewsFeedFile: Codable, Sendable {
    public var version: Int
    public var generatedAt: String?
    public var items: [NewsItem]

    public init(version: Int = 1, generatedAt: String? = nil, items: [NewsItem]) {
        self.version = version
        self.generatedAt = generatedAt
        self.items = items
    }
}

// MARK: - Reflection

public struct ReflectionQuestion: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var text: String
    public var theme: String?

    public init(id: String, text: String, theme: String? = nil) {
        self.id = id
        self.text = text
        self.theme = theme
    }
}

/// One journal entry: an answer to the question of the day, or a free note written from any page.
public struct ReflectionEntry: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    /// Empty for a free note.
    public var questionID: String
    public var questionText: String
    public var answer: String
    public var date: Date
    /// One of the journal's main categories, or nil when not filed.
    public var category: String?
    public var tags: [String]
    /// What was on screen when a free note was written, for example a news headline.
    public var context: String?
    /// Identifies the card the note is about, so that its notes can be found again.
    public var contextID: String?
    /// A web address attached to the note, for example a link shared from another app.
    public var url: String?

    public var isFreeNote: Bool { questionID.isEmpty }

    public init(id: String = UUID().uuidString, questionID: String = "", questionText: String = "",
                answer: String, date: Date, category: String? = nil, tags: [String] = [],
                context: String? = nil, contextID: String? = nil, url: String? = nil) {
        self.id = id
        self.url = url
        self.contextID = contextID
        self.questionID = questionID
        self.questionText = questionText
        self.answer = answer
        self.date = date
        self.category = category
        self.tags = tags
        self.context = context
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        questionID = try c.decodeIfPresent(String.self, forKey: .questionID) ?? ""
        questionText = try c.decodeIfPresent(String.self, forKey: .questionText) ?? ""
        answer = try c.decode(String.self, forKey: .answer)
        date = try c.decode(Date.self, forKey: .date)
        category = try c.decodeIfPresent(String.self, forKey: .category)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        context = try c.decodeIfPresent(String.self, forKey: .context)
        contextID = try c.decodeIfPresent(String.self, forKey: .contextID)
        url = try c.decodeIfPresent(String.self, forKey: .url)
    }

    /// Turns typed text such as "idea, #Spain  trip" into clean tags: lower case, no "#", no repeats.
    public static func parseTags(_ text: String) -> [String] {
        var seen = Set<String>()
        return text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline })
            .map { $0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#")).lowercased() }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}

// MARK: - Saved for later

public struct SavedLink: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var url: String
    public var title: String
    public var note: String
    public var addedAt: Date
    public var lastShownAt: Date?
    public var doneAt: Date?

    public init(id: String = UUID().uuidString, url: String, title: String = "", note: String = "",
                addedAt: Date, lastShownAt: Date? = nil, doneAt: Date? = nil) {
        self.id = id
        self.url = url
        self.title = title
        self.note = note
        self.addedAt = addedAt
        self.lastShownAt = lastShownAt
        self.doneAt = doneAt
    }

    public var displayTitle: String {
        if !title.isEmpty { return title }
        return URL(string: url)?.host ?? url
    }
}

// MARK: - Science

/// One science card: the opening of a Wikipedia article, with its picture and link.
public struct ScienceFact: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var title: String
    public var field: String
    public var text: String
    public var imageURL: String?
    public var url: String

    public init(id: String, title: String, field: String, text: String, imageURL: String? = nil, url: String) {
        self.id = id
        self.title = title
        self.field = field
        self.text = text
        self.imageURL = imageURL
        self.url = url
    }
}

// MARK: - Habits

/// Something the user wants to do every day and ticks off the day after.
public struct Habit: Codable, Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var emoji: String
    public var createdAt: Date
    /// Set when the habit is archived: it leaves the daily form but keeps its history.
    public var archivedAt: Date?
    /// How often the habit is meant to be done: 1 is every day, 3 is at least once every 3 days.
    /// A run of the habit holds as long as no gap is longer than this.
    public var everyDays: Int

    public init(id: String = UUID().uuidString, name: String, emoji: String = "", createdAt: Date,
                archivedAt: Date? = nil, everyDays: Int = 1) {
        self.id = id
        self.name = name
        self.emoji = emoji
        self.createdAt = createdAt
        self.archivedAt = archivedAt
        self.everyDays = max(1, everyDays)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        emoji = try c.decodeIfPresent(String.self, forKey: .emoji) ?? ""
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt)
        everyDays = max(1, try c.decodeIfPresent(Int.self, forKey: .everyDays) ?? 1)
    }

    /// "Every day", "Every 3 days".
    public var rhythm: String { everyDays <= 1 ? "Every day" : "Every \(everyDays) days" }

    public var isArchived: Bool { archivedAt != nil }
}

/// Numbers about one habit, for the journal.
public struct HabitStats: Hashable, Sendable {
    /// Days done among the last 7 and the last 30 days, ending yesterday.
    public var done7 = 0
    public var done30 = 0
    /// How many of those days the habit already existed, so that a new habit is not judged on 30 days.
    public var tracked7 = 0
    public var tracked30 = 0
    /// How many times the habit was meant to be done in those days, given its rhythm.
    public var expected7 = 0
    public var expected30 = 0
    /// The current run counts times done in a row without a gap longer than the rhythm.
    public var currentStreak = 0
    public var bestStreak = 0
    public var total = 0

    public init() {}
}

// MARK: - Feed

public enum SourceKind: String, Codable, CaseIterable, Sendable {
    case habits, flashcards, news, science, reflection, memories, saved
}

public enum FeedItem: Identifiable, Hashable, Sendable {
    case flashcard(Card, isNew: Bool)
    case news(NewsItem)
    case science(ScienceFact)
    case reflection(ReflectionQuestion)
    case saved(SavedLink)
    /// An older journal entry shown again.
    case memory(ReflectionEntry)
    /// The habits form for one day (a day key such as "2026-11-30").
    case habits(day: String)
    case end

    public var id: String {
        switch self {
        case .flashcard(let card, _): return "card:" + card.id
        case .news(let item): return "news:" + item.id
        case .science(let fact): return "science:" + fact.id
        case .reflection(let question): return "reflection:" + question.id
        case .saved(let link): return "saved:" + link.id
        case .memory(let entry): return "memory:" + entry.id
        case .habits(let day): return FeedItem.habitsID(day: day)
        case .end: return "end"
        }
    }

    /// Also used to attach journal notes to a day of habits.
    public static func habitsID(day: String) -> String { "habits:" + day }

    public var isFlashcard: Bool {
        if case .flashcard = self { return true }
        return false
    }
}
