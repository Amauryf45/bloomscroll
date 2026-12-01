import Foundation

/// What the app shares with its widget and its share extension, through a folder all three can reach.
public enum AppGroup {
    public static let id = "group.com.tourist-off.bloomscroll"

    public static var container: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}

/// A copy of what the widget and the share sheet need, written by the app each time it saves.
public struct SharedState: Codable, Hashable, Sendable {
    public struct HabitItem: Codable, Hashable, Identifiable, Sendable {
        public var id: String
        public var name: String
        public var emoji: String
        public var everyDays: Int
        /// The last day the habit was ticked, as a day key.
        public var lastDone: String?
        public var streak: Int

        public init(id: String, name: String, emoji: String, everyDays: Int, lastDone: String?, streak: Int) {
            self.id = id
            self.name = name
            self.emoji = emoji
            self.everyDays = everyDays
            self.lastDone = lastDone
            self.streak = streak
        }
    }

    public enum HabitStatus: Hashable, Sendable {
        /// Already ticked for the day.
        case done
        /// To do today to keep the rhythm.
        case due
        /// Not needed yet: due in this many days.
        case free(daysLeft: Int)
    }

    public var habits: [HabitItem] = []
    public var journalCategories: [String] = []
    /// "#RRGGBB" colour of the habits, so that the widget matches the app.
    public var habitsColor: String = "#F2668C"

    public init() {}

    /// Where a habit stands on a given day.
    public static func status(of habit: HabitItem, today: String, calendar: Calendar) -> HabitStatus {
        guard let last = habit.lastDone else { return .due }
        if last >= today { return .done }
        let deadline = Day.shift(last, by: max(1, habit.everyDays), calendar: calendar)
        if deadline <= today { return .due }
        var days = 0
        var cursor = today
        while cursor < deadline && days < 60 {
            cursor = Day.shift(cursor, by: 1, calendar: calendar)
            days += 1
        }
        return .free(daysLeft: days)
    }

    public static var fileURL: URL? { AppGroup.container?.appendingPathComponent("shared-state.json") }

    public static func load() -> SharedState {
        guard let url = fileURL, let data = try? Data(contentsOf: url),
              let state = try? JSONDecoder().decode(SharedState.self, from: data) else { return SharedState() }
        return state
    }

    /// Writes the state. Returns true when it differs from what was there.
    @discardableResult
    public func save() -> Bool {
        guard let url = Self.fileURL, let data = try? JSONEncoder().encode(self) else { return false }
        if let existing = try? Data(contentsOf: url), existing == data { return false }
        try? data.write(to: url, options: .atomic)
        return true
    }
}

extension Library {
    public func sharedState(now: Date, calendar: Calendar) -> SharedState {
        var state = SharedState()
        state.journalCategories = journalCategories
        if let colour = settings.themeColors["habits"] { state.habitsColor = colour }
        state.habits = activeHabits.map { habit in
            let last = habitLog.filter { $0.value.contains(habit.id) }.keys.max()
            let stats = habitStats(habit.id, now: now, calendar: calendar)
            return SharedState.HabitItem(id: habit.id, name: habit.name, emoji: habit.emoji,
                                         everyDays: habit.everyDays, lastDone: last, streak: stats.currentStreak)
        }
        return state
    }

    /// Turns what was shared from other apps into journal notes. Returns how many were added.
    @discardableResult
    public mutating func importShared(_ items: [SharedItem]) -> Int {
        var added = 0
        for item in items where !reflections.contains(where: { $0.id == item.id }) {
            let note = item.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let title = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let given = item.url.trimmingCharacters(in: .whitespacesAndNewlines)
            let address = WebAddress.isWeb(given) ? given : ""
            let text = !note.isEmpty ? note : (!title.isEmpty ? title : address)
            guard !text.isEmpty else { continue }
            let host = URL(string: address)?.host.map { $0.hasPrefix("www.") ? String($0.dropFirst(4)) : $0 }
            var context = "Shared link"
            if let host { context += ": " + host }
            if !note.isEmpty, !title.isEmpty, title != address { context += " · " + title }
            let category = item.category.flatMap { journalCategories.contains($0) ? $0 : nil }
            reflections.append(ReflectionEntry(id: item.id, answer: text, date: item.date, category: category,
                                               tags: item.tags, context: address.isEmpty ? nil : context,
                                               url: address.isEmpty ? nil : address))
            added += 1
        }
        return added
    }
}

/// Something shared to Bloomscroll from another app, waiting for the app to pick it up.
public struct SharedItem: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var url: String
    /// Text that came with the link, when the other app gave any.
    public var title: String
    /// What the user typed in the share sheet.
    public var note: String
    public var category: String?
    public var tags: [String]
    public var date: Date

    public init(id: String = UUID().uuidString, url: String, title: String = "", note: String = "",
                category: String? = nil, tags: [String] = [], date: Date) {
        self.id = id
        self.url = url
        self.title = title
        self.note = note
        self.category = category
        self.tags = tags
        self.date = date
    }

    /// The first web address found in a piece of text, for apps that share a sentence with a link in it.
    public static func firstURL(in text: String) -> String? {
        for word in text.split(whereSeparator: { $0.isWhitespace }) {
            let candidate = word.trimmingCharacters(in: CharacterSet(charactersIn: "<>()[]\"',"))
            if candidate.lowercased().hasPrefix("http://") || candidate.lowercased().hasPrefix("https://"),
               URL(string: candidate)?.host != nil {
                return candidate
            }
        }
        return nil
    }
}

/// The waiting line between the share sheet and the app: one small file per shared item.
public struct SharedInbox: Sendable {
    public var folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    public static var standard: SharedInbox? {
        AppGroup.container.map { SharedInbox(folder: $0.appendingPathComponent("inbox", isDirectory: true)) }
    }

    public func add(_ item: SharedItem) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(item).write(to: folder.appendingPathComponent(item.id + ".json"), options: .atomic)
    }

    public func items() -> [SharedItem] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }
            .compactMap { try? decoder.decode(SharedItem.self, from: Data(contentsOf: $0)) }
            .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
    }

    /// Removes the files of items that are now in the library.
    public func clear(_ items: [SharedItem]) {
        for item in items {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(item.id + ".json"))
        }
    }
}
