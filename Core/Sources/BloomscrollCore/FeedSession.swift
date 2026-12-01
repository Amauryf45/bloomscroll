import Foundation

/// One page of the feed. The same card can appear more than once in a session
/// (first shown, then tested, then again if forgotten), so each page has its own number.
public struct FeedEntry: Identifiable, Hashable, Sendable {
    public enum Phase: Hashable, Sendable {
        /// A new card shown with its answer, to be read once before being tested.
        case intro
        case normal
    }

    public let id: Int
    public let item: FeedItem
    public var phase: Phase

    public init(id: Int, item: FeedItem, phase: Phase = .normal) {
        self.id = id
        self.item = item
        self.phase = phase
    }
}

/// What happens to the feed while it is being scrolled: new cards are shown and then
/// tested a few pages later, and forgotten cards come back before the end.
public struct FeedSession: Sendable {
    public private(set) var entries: [FeedEntry] = []
    /// Ratings given during this session, by page.
    public private(set) var answered: [Int: Rating] = [:]
    /// Pages that are finished: read, answered, skipped or done.
    public private(set) var finished: Set<Int> = []
    /// A new card is tested this many pages after it was shown.
    public var introTestDistance = 3
    /// A forgotten card comes back this many pages later.
    public var relearnDistance = 5
    private var nextID = 0

    public init() {}

    /// Replaces the pages. Page numbers keep growing, so pages of a new feed never reuse old numbers.
    public mutating func start(_ items: [FeedItem], skipIntro: Bool = false) {
        entries = items.map { item in
            if case .flashcard(_, let isNew) = item, isNew, !skipIntro { return makeEntry(item, phase: .intro) }
            return makeEntry(item)
        }
        answered = [:]
        finished = []
    }

    public func entry(after entryID: Int) -> FeedEntry? {
        guard let index = entries.firstIndex(where: { $0.id == entryID }), index + 1 < entries.count else { return nil }
        return entries[index + 1]
    }

    /// The user has read a new card: its test is placed a few pages later.
    public mutating func finishIntro(_ entryID: Int) {
        guard let entry = entries.first(where: { $0.id == entryID }), entry.phase == .intro,
              !finished.contains(entryID) else { return }
        finished.insert(entryID)
        insert(makeEntry(entry.item), after: entryID, distance: introTestDistance)
    }

    /// Records a rating. Returns the card to review, or nil when the page cannot be rated
    /// (not a flashcard, still an introduction, or already rated).
    public mutating func rate(_ entryID: Int, _ rating: Rating) -> Card? {
        guard let entry = entries.first(where: { $0.id == entryID }), entry.phase == .normal,
              case .flashcard(let card, let isNew) = entry.item, answered[entryID] == nil else { return nil }
        answered[entryID] = rating
        finished.insert(entryID)
        if rating == .again {
            insert(makeEntry(.flashcard(card, isNew: isNew)), after: entryID, distance: relearnDistance)
        }
        return card
    }

    public mutating func markFinished(_ entryID: Int) {
        finished.insert(entryID)
    }

    private mutating func makeEntry(_ item: FeedItem, phase: FeedEntry.Phase = .normal) -> FeedEntry {
        nextID += 1
        return FeedEntry(id: nextID, item: item, phase: phase)
    }

    /// Places a page a few pages after the given one, always before the final card.
    private mutating func insert(_ entry: FeedEntry, after entryID: Int, distance: Int) {
        guard let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        let lastSlot = entries.last?.item == .end ? entries.count - 1 : entries.count
        entries.insert(entry, at: min(index + distance, lastSlot))
    }
}
