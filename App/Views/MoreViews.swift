import AVFoundation
import SwiftUI
import UIKit
import BloomscrollCore

struct SavedLinksView: View {
    @Environment(AppStore.self) private var store
    @State private var address = ""
    @State private var title = ""

    private var waiting: [SavedLink] { store.library.saved.filter { $0.doneAt == nil } }
    private var done: [SavedLink] { store.library.saved.filter { $0.doneAt != nil } }

    var body: some View {
        List {
            Section("Add a link") {
                TextField("https://…", text: $address)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Title (optional)", text: $title)
                HStack {
                    Button("Paste") { address = UIPasteboard.general.string ?? address }
                    Spacer()
                    Button("Save") {
                        if store.saveLink(url: address, title: title) {
                            store.feedNeedsRebuild = true
                            address = ""
                            title = ""
                        }
                    }
                    .disabled(URL(string: address.trimmingCharacters(in: .whitespaces))?.scheme == nil)
                }
                .buttonStyle(.borderless)
            }

            Section("Waiting (\(waiting.count))") {
                ForEach(waiting) { link in
                    linkRow(link)
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                store.update { $0.saved.removeAll { $0.id == link.id } }
                            }
                            Button("Done") { store.markSavedDone(link) }.tint(Theme.done)
                        }
                }
            }

            if !done.isEmpty {
                Section("Read") {
                    ForEach(done) { link in
                        linkRow(link).opacity(0.6)
                            .swipeActions {
                                Button("Delete", role: .destructive) {
                                    store.update { $0.saved.removeAll { $0.id == link.id } }
                                }
                            }
                    }
                }
            }

            Section {
                Text("One saved link shows up in the feed each day, oldest first. To save from Safari's share sheet, make a Shortcut that opens bloomscroll://save?url=[the shared address].")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Saved links")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func linkRow(_ link: SavedLink) -> some View {
        if let url = URL(string: link.url) {
            Link(destination: url) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(link.displayTitle).foregroundStyle(.primary)
                    Text(url.host ?? link.url).font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            Text(link.url)
        }
    }
}

struct NewsArchiveView: View {
    @Environment(AppStore.self) private var store
    @State private var selected: NewsItem?

    var body: some View {
        List {
            if store.library.news.isEmpty {
                ContentUnavailableView("No news yet", systemImage: "newspaper",
                                       description: Text("Set the news address in Settings."))
            }
            ForEach(store.library.news) { item in
                Button {
                    selected = item
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.headline).font(.body.weight(.semibold)).foregroundStyle(.primary)
                        Text(item.date + (store.library.newsSeen[item.id] == nil ? " · not read yet" : ""))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("News archive")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selected) { NewsDetailView(item: $0) }
    }
}

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var newsURL = ""
    @State private var token = ""

    private var spanishVoices: [AVSpeechSynthesisVoice] { Speaker.voices(for: "es-ES") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Address of the news file", text: $newsURL, axis: .vertical)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Access token (only for a private address)", text: $token)
                    Button {
                        store.update { $0.settings.newsFeedURL = newsURL.trimmingCharacters(in: .whitespacesAndNewlines) }
                        TokenStore.write(token)
                        Task { await store.refreshNews() }
                    } label: {
                        HStack {
                            Text("Save and load now")
                            if store.isRefreshingNews { Spacer(); ProgressView() }
                        }
                    }
                    if !store.newsStatus.isEmpty {
                        Text(store.newsStatus).font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Tech news")
                } footer: {
                    Text("The news pipeline publishes a JSON file; the app downloads it when it opens. The token stays in the iPhone Keychain.")
                }

                Section("Spanish") {
                    Picker("Translations in", selection: Binding(
                        get: { store.library.settings.translationLanguage },
                        set: { value in store.update(rebuildCatalog: true) { $0.settings.translationLanguage = value } })) {
                        Text("French").tag("fr")
                        Text("English").tag("en")
                    }
                    Toggle("Read Spanish aloud automatically", isOn: Binding(
                        get: { store.library.settings.speakAutomatically },
                        set: { value in store.update(affectsFeed: false) { $0.settings.speakAutomatically = value } }))
                }

                Section {
                    Picker("Voice", selection: Binding(
                        get: { store.library.settings.spanishVoiceID },
                        set: { store.setSpanishVoice($0) })) {
                        Text("Automatic (best installed)").tag(String?.none)
                        ForEach(spanishVoices, id: \.identifier) { voice in
                            Text(Speaker.describe(voice)).tag(String?.some(voice.identifier))
                        }
                    }
                    .pickerStyle(.navigationLink)
                    Button("Test the voice") {
                        Speaker.shared.speak("Hola, ¿qué tal? Vamos a aprender español poco a poco.", language: "es-ES")
                    }
                    LabeledContent("Spanish voices installed", value: "\(spanishVoices.count)")
                } header: {
                    Text("Spanish voice")
                } footer: {
                    Text("To add a better voice: iPhone Settings, Accessibility, Spoken Content (or Read & Speak), Voices, Spanish. Download an Enhanced or Premium voice, then come back here and choose it.")
                }

                Section {
                    Stepper("Target recall: \(Int((store.library.settings.desiredRetention * 100).rounded()))%",
                            value: Binding(
                                get: { store.library.settings.desiredRetention },
                                set: { value in store.update(affectsFeed: false) { $0.settings.desiredRetention = value } }),
                            in: 0.80...0.95, step: 0.01)
                    Stepper("Reviews per feed, at most: \(store.library.settings.maxReviewsPerFeed)",
                            value: Binding(
                                get: { store.library.settings.maxReviewsPerFeed },
                                set: { value in store.update { $0.settings.maxReviewsPerFeed = value } }),
                            in: 10...200, step: 10)
                } header: {
                    Text("Flashcard scheduling")
                } footer: {
                    Text("A higher target means you forget less but review more often. 90% is the usual balance.")
                }

                Section {
                    Stepper("Science cards per feed: \(store.library.settings.sciencePerDay)",
                            value: Binding(
                                get: { store.library.settings.sciencePerDay },
                                set: { value in store.update { $0.settings.sciencePerDay = value } }),
                            in: 0...20)
                } header: {
                    Text("Science")
                } footer: {
                    Text("Drawn at random each time the feed is built. A card you have seen can come back. 0 switches science off.")
                }

                Section {
                    NavigationLink {
                        HabitsSettingsView()
                    } label: {
                        LabeledContent("Habits", value: "\(store.library.activeHabits.count)")
                    }
                } header: {
                    Text("Habits")
                } footer: {
                    Text("Each day the feed opens with a form to tick what you did the day before.")
                }

                Section {
                    ForEach(ThemeRole.allCases, id: \.self) { role in
                        ColorPicker(role.title, selection: Binding(
                            get: { Palette.shared.color(role) },
                            set: { store.setThemeColor(role, $0.hex) }), supportsOpacity: false)
                    }
                    Button("Back to the default colours") { store.resetTheme() }
                        .disabled(store.library.settings.themeColors.isEmpty)
                } header: {
                    Text("Colours")
                } footer: {
                    Text("The background follows the phone: dark in dark mode, light in light mode.")
                }

                Section("Your data") {
                    LabeledContent("Reviews so far", value: "\(store.library.reviewLog.count)")
                    LabeledContent("Cards started", value: "\(store.library.progress.count)")
                    ShareLink(item: store.libraryURL) {
                        Label("Export a backup", systemImage: "square.and.arrow.up")
                    }
                    NavigationLink("Backups") { BackupsView() }
                }
            }
            .navigationTitle("Settings")
            .onAppear {
                newsURL = store.library.settings.newsFeedURL
                token = TokenStore.read()
            }
        }
    }
}

/// The dated copies of the saved data, with a way to go back to one.
struct BackupsView: View {
    @Environment(AppStore.self) private var store
    @State private var restoring: URL?

    private var backups: [URL] {
        _ = store.backupsVersion
        return Backups.list()
    }

    var body: some View {
        List {
            Section {
                Button("Back up now") { store.backUpNow() }
                if !store.backupStatus.isEmpty {
                    Text(store.backupStatus).font(.footnote).foregroundStyle(.secondary)
                }
            } footer: {
                Text("A copy is made each day the app is opened, and the last \(Backups.keep) days are kept. They are in the Files app, under On My iPhone, Bloomscroll, Backups. They leave the phone only through the iPhone's own iCloud backup, or when you copy them yourself.")
            }
            Section("Copies (\(backups.count))") {
                ForEach(backups, id: \.self) { url in
                    Button {
                        restoring = url
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.deletingPathExtension().lastPathComponent).foregroundStyle(Color.primary)
                            if let date = Backups.date(of: url) {
                                Text(date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Backups")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Replace everything with this copy?", isPresented: .constant(restoring != nil),
                            titleVisibility: .visible) {
            Button("Restore", role: .destructive) {
                if let restoring { store.restore(from: restoring) }
                restoring = nil
            }
            Button("Cancel", role: .cancel) { restoring = nil }
        } message: {
            Text("Your current data is copied first, so you can come back to it.")
        }
    }
}

/// The daily notification: on or off, and at what time.
struct ReminderSection: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        Section {
            Toggle(isOn: Binding(
                get: { store.library.settings.reminderEnabled },
                set: { store.setReminder(enabled: $0, hour: store.library.settings.reminderHour,
                                         minute: store.library.settings.reminderMinute) })) {
                Label("Daily reminder", systemImage: "bell")
            }
            if store.library.settings.reminderEnabled {
                DatePicker("Time", selection: Binding(
                    get: {
                        Calendar.current.date(from: DateComponents(hour: store.library.settings.reminderHour,
                                                                   minute: store.library.settings.reminderMinute)) ?? Date()
                    },
                    set: { date in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                        store.setReminder(enabled: true, hour: parts.hour ?? 8, minute: parts.minute ?? 0)
                    }), displayedComponents: .hourAndMinute)
            }
            if !store.reminderStatus.isEmpty {
                Text(store.reminderStatus).font(.footnote).foregroundStyle(.secondary)
            }
        } header: {
            Text("Reminder")
        } footer: {
            Text("One notification a day, to tick yesterday's habits and open the feed.")
        }
    }
}
