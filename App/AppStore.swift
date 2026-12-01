import Foundation
import SwiftUI
import Observation
import WidgetKit
import BloomscrollCore

@MainActor
@Observable
final class AppStore {
    private(set) var library: Library
    private(set) var catalog = Catalog()
    private(set) var session = FeedSession()
    var feed: [FeedEntry] { session.entries }
    var answered: [Int: Rating] { session.answered }
    var finished: Set<Int> { session.finished }
    private(set) var feedDay = ""
    var feedNeedsRebuild = false
    var newsStatus = ""
    var isRefreshingNews = false
    var loadError: String?
    var reminderStatus = ""
    var backupStatus = ""
    /// Changes when the list of backups changes, so that screens showing it are redrawn.
    private(set) var backupsVersion = 0

    private let file: LibraryFile
    private let builtin: [BuiltinDeckFile]
    private let questions: [ReflectionQuestion]
    private let scienceFacts: [ScienceFact]
    private var saveTask: Task<Void, Never>?
    let calendar = Calendar.current

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var url = support.appendingPathComponent("library.json")
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["BLOOMSCROLL_LIBRARY"] {
            url = URL(fileURLWithPath: override)
        }
        #endif
        file = LibraryFile(url: url)
        do {
            library = try file.load()
            // Copy the file as it was before this session touches it.
            Backups.makeDailyCopy(of: url, day: Day.key(for: Date(), calendar: calendar))
        } catch {
            // Keep the unreadable file aside rather than overwrite it with an empty library.
            let aside = url.deletingLastPathComponent()
                .appendingPathComponent("library-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            library = Library()
            loadError = "Your saved data could not be read. It was kept aside and the app started empty. (\(error.localizedDescription))"
        }
        builtin = Self.loadBuiltinDecks()
        questions = Self.loadQuestions()
        scienceFacts = Self.loadScienceFacts()
        Palette.shared.custom = library.settings.themeColors
        Speaker.shared.preferredSpanishVoiceID = library.settings.spanishVoiceID
        rebuildCatalog()
        importShared()
        composeFeed()
        writeSharedState()
    }

    // MARK: Shared with the widget and the share sheet

    /// Turns links shared from other apps into journal notes.
    func importShared() {
        guard let inbox = SharedInbox.standard else { return }
        let items = inbox.items()
        guard !items.isEmpty else { return }
        library.importShared(items)
        saveNow()
        inbox.clear(items)
    }

    private func writeSharedState() {
        if library.sharedState(now: Date(), calendar: calendar).save() {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    // MARK: Reminder

    func setReminder(enabled: Bool, hour: Int, minute: Int) {
        library.settings.reminderEnabled = enabled
        library.settings.reminderHour = hour
        library.settings.reminderMinute = minute
        scheduleSave()
        Task {
            let allowed = await Reminder.apply(enabled: enabled, hour: hour, minute: minute)
            if enabled && !allowed {
                library.settings.reminderEnabled = false
                reminderStatus = "Notifications are off for Bloomscroll. Allow them in iPhone Settings, Notifications."
                scheduleSave()
            } else {
                reminderStatus = ""
            }
        }
    }

    // MARK: Backups

    func backUpNow() {
        saveNow()
        Backups.makeCopy(of: file.url, named: "manual-" + Backups.stamp())
        backupsVersion += 1
    }

    /// Replaces everything with a backup. The current data is copied first, so this can be undone.
    func restore(from backup: URL) {
        do {
            let restored = try LibraryFile.decoder().decode(Library.self, from: Data(contentsOf: backup))
            saveNow()
            Backups.makeCopy(of: file.url, named: "before-restore-" + Backups.stamp())
            library = restored
            Palette.shared.custom = library.settings.themeColors
            Speaker.shared.preferredSpanishVoiceID = library.settings.spanishVoiceID
            rebuildCatalog()
            composeFeed()
            saveNow()
            backupStatus = "Restored \(backup.lastPathComponent)."
        } catch {
            backupStatus = "This backup could not be read: \(error.localizedDescription)"
        }
        backupsVersion += 1
    }

    // MARK: Voice

    func setSpanishVoice(_ id: String?) {
        library.settings.spanishVoiceID = id
        Speaker.shared.preferredSpanishVoiceID = id
        scheduleSave()
    }

    // MARK: Theme

    func setThemeColor(_ role: ThemeRole, _ hex: String?) {
        library.settings.themeColors[role.rawValue] = hex
        Palette.shared.custom = library.settings.themeColors
        scheduleSave()
    }

    /// A deck's two colours: the main one and the second one. Without a choice, the second
    /// follows the main one.
    func deckColors(_ deckID: String) -> (main: Color, second: Color) {
        let settings = library.deckSettings[deckID]
        let main = settings?.mainColor.flatMap { Color(hex: $0) } ?? Theme.tint(forDeck: deckID)
        let second = settings?.secondColor.flatMap { Color(hex: $0) } ?? main
        return (main, second)
    }

    func setDeckColors(_ deckID: String, main: Color?, second: Color?) {
        library.setDeckColors(deckID, main: main?.hex, second: second?.hex)
        scheduleSave()
    }

    func resetTheme() {
        library.settings.themeColors = [:]
        Palette.shared.custom = [:]
        scheduleSave()
    }

    // MARK: Built-in content

    private static func loadBuiltinDecks() -> [BuiltinDeckFile] {
        let urls = (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: nil) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("deck-") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        return urls.compactMap { url in
            guard let data = try? Data(contentsOf: url) else { return nil }
            do {
                return try JSONDecoder().decode(BuiltinDeckFile.self, from: data)
            } catch {
                print("Could not read \(url.lastPathComponent): \(error)")
                return nil
            }
        }
    }

    private static func loadQuestions() -> [ReflectionQuestion] {
        guard let url = Bundle.main.url(forResource: "reflection-questions", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let questions = try? JSONDecoder().decode([ReflectionQuestion].self, from: data)
        else { return [] }
        return questions
    }

    private static func loadScienceFacts() -> [ScienceFact] {
        guard let url = Bundle.main.url(forResource: "science", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let facts = try? JSONDecoder().decode([ScienceFact].self, from: data)
        else { return [] }
        return facts
    }

    private func rebuildCatalog() {
        catalog = Catalog(builtin: builtin, reflectionQuestions: questions, library: library)
        catalog.scienceFacts = scienceFacts
    }

    // MARK: Saving

    /// Changes the library, saves it, and refreshes what depends on it.
    func update(rebuildCatalog needsCatalog: Bool = false, affectsFeed: Bool = true, _ change: (inout Library) -> Void) {
        change(&library)
        if needsCatalog { rebuildCatalog() }
        if affectsFeed { feedNeedsRebuild = true }
        scheduleSave()
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// The saved file, written first so that an export is up to date.
    var libraryURL: URL {
        saveNow()
        return file.url
    }

    func saveNow() {
        saveTask?.cancel()
        do {
            try file.save(library)
        } catch {
            print("Save failed: \(error)")
        }
        writeSharedState()
    }

    // MARK: Feed

    var today: String { Day.key(for: Date(), calendar: calendar) }

    func composeFeed(extraNewCards: Int = 0) {
        let items = FeedComposer(calendar: calendar)
            .compose(catalog: catalog, library: library, now: Date(), extraNewCards: extraNewCards)
        session.start(items, skipIntro: Debug.skipIntro)
        feedDay = today
        feedNeedsRebuild = false
    }

    /// Rebuilds the feed when the day changed or when decks and settings were edited.
    func refreshFeedIfNeeded() {
        if feedNeedsRebuild || feedDay != today { composeFeed() }
    }

    func entry(after entryID: Int) -> FeedEntry? {
        session.entry(after: entryID)
    }

    // MARK: Flashcards

    /// The user has read a new card: it is tested a few pages later.
    func finishIntro(_ entry: FeedEntry) {
        session.finishIntro(entry.id)
    }

    func rate(_ entry: FeedEntry, _ rating: Rating) {
        guard let card = session.rate(entry.id, rating) else { return }
        library.review(cardID: card.id, rating: rating, now: Date(),
                       scheduler: Scheduler(desiredRetention: library.settings.desiredRetention, calendar: calendar))
        scheduleSave()
    }

    func previewIntervals(for card: Card) -> [Rating: Double] {
        Scheduler(desiredRetention: library.settings.desiredRetention, calendar: calendar)
            .previewIntervals(library.progress[card.id], now: Date())
    }

    // MARK: News

    func markNewsSeen(_ item: NewsItem) {
        guard library.newsSeen[item.id] == nil else { return }
        library.newsSeen[item.id] = Date()
        scheduleSave()
    }

    func refreshNews() async {
        let address = library.settings.newsFeedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: address), !address.isEmpty else {
            newsStatus = "No news address set."
            return
        }
        isRefreshingNews = true
        defer { isRefreshingNews = false }
        do {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            let token = TokenStore.read()
            if !token.isEmpty {
                request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            }
            if url.host == "api.github.com" {
                // Asks GitHub for the file itself rather than a description of it.
                request.setValue("application/vnd.github.raw+json", forHTTPHeaderField: "Accept")
            }
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                newsStatus = "The server answered \(http.statusCode)."
                return
            }
            let feedFile = try JSONDecoder().decode(NewsFeedFile.self, from: data)
            let known = Set(library.news.map(\.id))
            let added = feedFile.items.filter { !known.contains($0.id) }.count
            library.mergeNews(feedFile.items)
            scheduleSave()
            if added > 0 { feedNeedsRebuild = true }
            newsStatus = "Updated \(Date().formatted(date: .omitted, time: .shortened)): \(added) new."
        } catch {
            newsStatus = "Could not load the news: \(error.localizedDescription)"
        }
    }

    // MARK: Reflection

    /// Returns the identifier of the new journal entry.
    @discardableResult
    func answerReflection(_ entry: FeedEntry, question: ReflectionQuestion, text: String,
                          category: String? = nil, tags: [String] = []) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let answer = ReflectionEntry(questionID: question.id, questionText: question.text,
                                     answer: trimmed, date: Date(), category: category, tags: tags)
        library.reflections.append(answer)
        session.markFinished(entry.id)
        scheduleSave()
        return answer.id
    }

    /// A free journal note, written from any page. Returns its identifier.
    @discardableResult
    func addJournalNote(text: String, category: String?, tags: [String], context: String?, contextID: String?) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let entry = ReflectionEntry(answer: trimmed, date: Date(), category: category, tags: tags,
                                    context: context, contextID: contextID)
        library.reflections.append(entry)
        scheduleSave()
        return entry.id
    }

    func deleteJournalEntry(_ id: String) {
        library.reflections.removeAll { $0.id == id }
        scheduleSave()
    }

    func skipReflection(_ entry: FeedEntry) {
        library.reflectionSkippedDays.insert(today)
        session.markFinished(entry.id)
        scheduleSave()
    }

    // MARK: Habits

    func setHabit(_ habitID: String, done: Bool, onDay day: String) {
        library.setHabit(habitID, done: done, onDay: day)
        scheduleSave()
    }

    /// The day's form is saved: it is not shown again for that day.
    func confirmHabits(_ entry: FeedEntry, day: String) {
        library.habitDaysFilled.insert(day)
        session.markFinished(entry.id)
        scheduleSave()
    }

    // MARK: Saved links

    func markSavedShown(_ link: SavedLink) {
        guard let index = library.saved.firstIndex(where: { $0.id == link.id }) else { return }
        library.saved[index].lastShownAt = Date()
        scheduleSave()
    }

    func markSavedDone(_ link: SavedLink, entry: FeedEntry? = nil) {
        guard let index = library.saved.firstIndex(where: { $0.id == link.id }) else { return }
        library.saved[index].doneAt = Date()
        if let entry { session.markFinished(entry.id) }
        scheduleSave()
    }

    @discardableResult
    func saveLink(url: String, title: String = "", note: String = "") -> Bool {
        let added = library.saveLink(url: url, title: title, note: note, now: Date())
        if added { scheduleSave() }
        return added
    }

    /// Handles bloomscroll://save?url=...&title=... so that a Shortcut can add links from the share sheet.
    func handle(_ url: URL) {
        guard url.scheme == "bloomscroll", url.host == "save",
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        let value = { (name: String) in parts.queryItems?.first { $0.name == name }?.value ?? "" }
        saveLink(url: value("url"), title: value("title"))
    }

    // MARK: Stats

    var reviewsToday: Int { library.reviewCount(onDay: today, calendar: calendar) }
    var streak: Int { library.streak(now: Date(), calendar: calendar) }

    var dueTomorrow: Int {
        let end = Day.endOfDay(for: Date(), calendar: calendar).addingTimeInterval(86_400)
        return catalog.decks.filter { library.isDeckEnabled($0.id) }.reduce(0) { total, deck in
            total + catalog.cards(in: deck.id).filter { card in
                library.isCardEnabled(card.id) && (library.progress[card.id].map { $0.due < end } ?? false)
            }.count
        }
    }
}
