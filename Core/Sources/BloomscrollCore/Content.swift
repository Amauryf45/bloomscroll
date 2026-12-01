import Foundation

/// One entry of a built-in language deck. It becomes up to three cards:
/// understand it, say it, and fill the gap.
public struct LanguageItem: Codable, Hashable, Sendable {
    public var id: String
    /// The word or sentence in the language being learned.
    public var target: String
    public var fr: String
    public var en: String
    public var noteFr: String?
    public var noteEn: String?
    /// The target sentence with one part in double braces, for example "Yo {{soy}} de Francia".
    public var cloze: String?
    public var tags: [String]?
    /// False for items that should only be understood, never produced.
    public var produce: Bool?
}

/// A deck file shipped inside the app.
public struct BuiltinDeckFile: Codable, Sendable {
    public var deck: Deck
    /// Language code of `target`, for example "es-ES".
    public var targetLang: String?
    public var items: [LanguageItem]?
    public var cards: [Card]?

    /// How many items later the "say it" card of an item is introduced after its "understand it" card.
    /// Short on purpose: speaking needs recall, so the French-to-Spanish card comes the same day.
    public static let productionDelay = 2
    /// How many items later the "fill the gap" card is introduced.
    public static let clozeDelay = 8

    public func expandedCards(translation: String) -> [Card] {
        var result = cards ?? []
        let useFrench = translation != "en"
        for (index, item) in (items ?? []).enumerated() {
            let meaning = useFrench ? item.fr : item.en
            let note = useFrench ? (item.noteFr ?? item.noteEn) : (item.noteEn ?? item.noteFr)
            let base = index * 10
            result.append(Card(
                id: item.id + ":r", deckID: deck.id,
                prompt: item.target, answer: meaning,
                promptLang: targetLang, answerLang: nil,
                instruction: useFrench ? "Qu'est-ce que ça veut dire ?" : "What does it mean?",
                note: note, tags: item.tags ?? [], order: base))
            if item.produce ?? true {
                result.append(Card(
                    id: item.id + ":p", deckID: deck.id,
                    prompt: meaning, answer: item.target,
                    promptLang: nil, answerLang: targetLang,
                    instruction: useFrench ? "Dis-le en espagnol, à voix haute" : "Say it in Spanish, out loud",
                    note: note, tags: item.tags ?? [], order: base + Self.productionDelay * 10 + 5))
            }
            if let cloze = item.cloze, let parsed = Cloze.parse(cloze) {
                result.append(Card(
                    id: item.id + ":c", deckID: deck.id,
                    prompt: parsed.gapped + "\n(" + meaning + ")", answer: parsed.full,
                    promptLang: nil, answerLang: targetLang,
                    instruction: useFrench ? "Complète la phrase" : "Fill the gap",
                    note: note, tags: item.tags ?? [], order: base + Self.clozeDelay * 10 + 7))
            }
        }
        return result.sorted { ($0.order, $0.id) < ($1.order, $1.id) }
    }
}

public enum Cloze {
    public static func parse(_ text: String) -> (gapped: String, full: String)? {
        guard let open = text.range(of: "{{"), let close = text.range(of: "}}"),
              open.upperBound <= close.lowerBound else { return nil }
        let hidden = text[open.upperBound..<close.lowerBound]
        guard !hidden.isEmpty else { return nil }
        let gapped = text[..<open.lowerBound] + "_____" + text[close.upperBound...]
        let full = text[..<open.lowerBound] + hidden + text[close.upperBound...]
        return (String(gapped), String(full))
    }
}

/// Built-in content plus the user's own decks, ready to be queried.
public struct Catalog: Sendable {
    public private(set) var decks: [Deck] = []
    public private(set) var cardsByDeck: [String: [Card]] = [:]
    public private(set) var cardsByID: [String: Card] = [:]
    public var reflectionQuestions: [ReflectionQuestion] = []
    public var scienceFacts: [ScienceFact] = []

    public init() {}

    public init(builtin: [BuiltinDeckFile], reflectionQuestions: [ReflectionQuestion], library: Library) {
        self.reflectionQuestions = reflectionQuestions
        for file in builtin {
            var deck = file.deck
            deck.isBuiltin = true
            add(deck, file.expandedCards(translation: library.settings.translationLanguage))
        }
        for deck in library.userDecks {
            var deck = deck
            deck.isBuiltin = false
            let cards = library.userCards.filter { $0.deckID == deck.id }
                .sorted { ($0.order, $0.id) < ($1.order, $1.id) }
            add(deck, cards)
        }
    }

    private mutating func add(_ deck: Deck, _ cards: [Card]) {
        guard cardsByDeck[deck.id] == nil else { return }
        decks.append(deck)
        cardsByDeck[deck.id] = cards
        for card in cards { cardsByID[card.id] = card }
    }

    public func cards(in deckID: String) -> [Card] { cardsByDeck[deckID] ?? [] }
    public func deck(_ id: String) -> Deck? { decks.first { $0.id == id } }
}

public struct DeckStats: Hashable, Sendable {
    public var total = 0
    public var unseen = 0
    public var due = 0
    public var learned = 0
}

public extension Catalog {
    func stats(for deckID: String, library: Library, now: Date) -> DeckStats {
        var stats = DeckStats()
        for card in cards(in: deckID) where library.isCardEnabled(card.id) {
            stats.total += 1
            if let progress = library.progress[card.id] {
                stats.learned += 1
                if progress.due <= now { stats.due += 1 }
            } else {
                stats.unseen += 1
            }
        }
        return stats
    }
}

/// Turns pasted text into cards: one card per line, prompt and answer separated by a tab, ";" or " - ".
public enum CardImport {
    public static func parse(_ text: String) -> [(prompt: String, answer: String)] {
        var result: [(String, String)] = []
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            for separator in ["\t", ";", " - ", " = "] {
                if let range = line.range(of: separator) {
                    let prompt = line[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                    let answer = line[range.upperBound...].trimmingCharacters(in: .whitespaces)
                    if !prompt.isEmpty && !answer.isEmpty { result.append((prompt, answer)) }
                    break
                }
            }
        }
        return result
    }
}
