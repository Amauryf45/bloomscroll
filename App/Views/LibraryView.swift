import SwiftUI
import BloomscrollCore

extension SourceKind {
    var title: String {
        switch self {
        case .habits: return "Habits"
        case .flashcards: return "Flashcards"
        case .news: return "Tech news"
        case .science: return "Science"
        case .reflection: return "Question of the day"
        case .memories: return "Old journal notes"
        case .saved: return "Saved for later"
        }
    }

    var icon: String {
        switch self {
        case .habits: return "checklist"
        case .flashcards: return "rectangle.on.rectangle.angled"
        case .news: return "newspaper"
        case .science: return "atom"
        case .reflection: return "sparkles"
        case .memories: return "clock.arrow.circlepath"
        case .saved: return "bookmark"
        }
    }
}

struct LibraryView: View {
    @Environment(AppStore.self) private var store
    @State private var creatingDeck = false

    var body: some View {
        NavigationStack {
            List {
                Section("What goes in the feed") {
                    ForEach(SourceKind.allCases, id: \.self) { kind in
                        Toggle(isOn: Binding(
                            get: { !store.library.settings.disabledSources.contains(kind) },
                            set: { enabled in
                                store.update { library in
                                    if enabled { library.settings.disabledSources.remove(kind) }
                                    else { library.settings.disabledSources.insert(kind) }
                                }
                            })) {
                            Label(kind.title, systemImage: kind.icon)
                        }
                    }
                }

                ReminderSection()

                Section("Flashcard groups") {
                    ForEach(store.catalog.decks) { deck in
                        NavigationLink(value: deck.id) { DeckRow(deck: deck) }
                    }
                    Button {
                        creatingDeck = true
                    } label: {
                        Label("New group", systemImage: "plus")
                    }
                }

                Section("Your things") {
                    NavigationLink { SavedLinksView() } label: {
                        Label("Saved links", systemImage: "bookmark")
                            .badge(store.library.saved.filter { $0.doneAt == nil }.count)
                    }
                    NavigationLink { JournalView() } label: {
                        Label("Journal", systemImage: "book.closed").badge(store.library.reflections.count)
                    }
                    NavigationLink { NewsArchiveView() } label: {
                        Label("News archive", systemImage: "newspaper").badge(store.library.news.count)
                    }
                }
            }
            .navigationTitle("Library")
            .navigationDestination(for: String.self) { DeckDetailView(deckID: $0) }
            .sheet(isPresented: $creatingDeck) { DeckEditor() }
        }
    }
}

struct DeckRow: View {
    @Environment(AppStore.self) private var store
    var deck: Deck

    var body: some View {
        let stats = store.catalog.stats(for: deck.id, library: store.library, now: Date())
        let enabled = store.library.isDeckEnabled(deck.id)
        HStack(spacing: 12) {
            Text(deck.emoji).font(.title2)
            VStack(alignment: .leading, spacing: 3) {
                Text(deck.name).font(.body.weight(.semibold))
                Text(enabled ? "\(stats.due) due · \(stats.learned) started · \(stats.unseen) new" : "Off")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .opacity(enabled ? 1 : 0.5)
    }
}

struct DeckEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var emoji = "🗂️"
    @State private var newPerDay = 5

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                TextField("Emoji", text: $emoji)
                Stepper("New cards a day: \(newPerDay)", value: $newPerDay, in: 0...50)
            }
            .navigationTitle("New group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Create") {
                        let deck = Deck(id: "user-" + UUID().uuidString, name: name.trimmingCharacters(in: .whitespaces),
                                        emoji: String(emoji.prefix(2)), defaultNewPerDay: newPerDay)
                        store.update(rebuildCatalog: true) { $0.userDecks.append(deck) }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

struct DeckDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var deckID: String
    @State private var search = ""
    @State private var editing: CardDraft?
    @State private var importing = false
    @State private var confirmDelete = false

    private var cards: [Card] {
        let all = store.catalog.cards(in: deckID)
        guard !search.isEmpty else { return all }
        return all.filter {
            $0.prompt.localizedCaseInsensitiveContains(search) || $0.answer.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        if let deck = store.catalog.deck(deckID) {
            List {
                Section {
                    if !deck.summary.isEmpty {
                        Text(deck.summary).font(.callout).foregroundStyle(.secondary)
                    }
                    Toggle("In my feed", isOn: Binding(
                        get: { store.library.isDeckEnabled(deckID) },
                        set: { value in store.update { $0.setDeckEnabled(deckID, value) } }))
                    Stepper("New cards a day: \(store.library.newPerDay(for: deck))", value: Binding(
                        get: { store.library.newPerDay(for: deck) },
                        set: { value in store.update { $0.setNewPerDay(deckID, value) } }), in: 0...50)
                }

                Section {
                    ColorPicker("Main colour", selection: Binding(
                        get: { store.deckColors(deckID).main },
                        set: { store.setDeckColors(deckID, main: $0, second: store.deckColors(deckID).second) }),
                                supportsOpacity: false)
                    ColorPicker("Second colour", selection: Binding(
                        get: { store.deckColors(deckID).second },
                        set: { store.setDeckColors(deckID, main: store.deckColors(deckID).main, second: $0) }),
                                supportsOpacity: false)
                    Button("Back to the default colours") { store.setDeckColors(deckID, main: nil, second: nil) }
                        .disabled(store.library.deckSettings[deckID]?.mainColor == nil
                                  && store.library.deckSettings[deckID]?.secondColor == nil)
                } header: {
                    Text("Colours")
                } footer: {
                    Text("The main colour is used for the title and the buttons. The second one is used for the answer and the top of the page.")
                }

                if !deck.isBuiltin {
                    Section {
                        Button {
                            editing = CardDraft(deckID: deckID)
                        } label: {
                            Label("Add a card", systemImage: "plus")
                        }
                        Button {
                            importing = true
                        } label: {
                            Label("Paste several cards", systemImage: "doc.on.clipboard")
                        }
                    }
                }

                Section("\(cards.count) cards") {
                    ForEach(cards) { card in
                        CardRow(card: card, editable: !deck.isBuiltin) { editing = CardDraft(card: card) }
                            .swipeActions {
                                if !deck.isBuiltin {
                                    Button("Delete", role: .destructive) {
                                        store.update(rebuildCatalog: true) { $0.deleteUserCard(card.id) }
                                    }
                                }
                            }
                    }
                }

                if !deck.isBuiltin {
                    Section {
                        Button("Delete this group", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .searchable(text: $search)
            .navigationTitle("\(deck.emoji) \(deck.name)")
            .navigationBarTitleDisplayMode(.inline)
            .sheet(item: $editing) { CardEditor(draft: $0) }
            .sheet(isPresented: $importing) { CardImportView(deckID: deckID) }
            .confirmationDialog("Delete this group and all its cards?", isPresented: $confirmDelete,
                                titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    dismiss()
                    store.update(rebuildCatalog: true) { $0.deleteUserDeck(deckID) }
                }
            }
        } else {
            ContentUnavailableView("Group not found", systemImage: "questionmark.folder")
        }
    }
}

struct CardRow: View {
    @Environment(AppStore.self) private var store
    var card: Card
    var editable: Bool
    var onEdit: () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(card.prompt).lineLimit(2)
                Text(card.answer).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                if let progress = store.library.progress[card.id] {
                    Text("Next: \(progress.due.formatted(date: .abbreviated, time: .omitted))")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { if editable { onEdit() } }
            Spacer()
            Toggle("", isOn: Binding(
                get: { store.library.isCardEnabled(card.id) },
                set: { value in store.update { $0.setCardEnabled(card.id, value) } }))
                .labelsHidden()
        }
    }
}

struct CardDraft: Identifiable {
    var id = UUID()
    var cardID: String?
    var deckID: String
    var prompt = ""
    var answer = ""
    var note = ""
    var addReverse = false

    init(deckID: String) {
        self.deckID = deckID
    }

    init(card: Card) {
        cardID = card.id
        deckID = card.deckID
        prompt = card.prompt
        answer = card.answer
        note = card.note ?? ""
    }
}

struct CardEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var draft: CardDraft

    private var valid: Bool {
        !draft.prompt.trimmingCharacters(in: .whitespaces).isEmpty
            && !draft.answer.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Front") { TextField("Question or word", text: $draft.prompt, axis: .vertical) }
                Section("Back") { TextField("Answer", text: $draft.answer, axis: .vertical) }
                Section("Note (shown with the answer)") { TextField("Optional", text: $draft.note, axis: .vertical) }
                if draft.cardID == nil {
                    Toggle("Also add the reverse card", isOn: $draft.addReverse)
                }
            }
            .navigationTitle(draft.cardID == nil ? "New card" : "Edit card")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) { Button("Save") { save() }.disabled(!valid) }
            }
        }
    }

    private func save() {
        let prompt = draft.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = draft.answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = draft.note.trimmingCharacters(in: .whitespacesAndNewlines)
        store.update(rebuildCatalog: true) { library in
            if let id = draft.cardID, let index = library.userCards.firstIndex(where: { $0.id == id }) {
                library.userCards[index].prompt = prompt
                library.userCards[index].answer = answer
                library.userCards[index].note = note.isEmpty ? nil : note
            } else {
                let order = (library.userCards.filter { $0.deckID == draft.deckID }.map(\.order).max() ?? 0) + 10
                library.userCards.append(Card(id: UUID().uuidString, deckID: draft.deckID, prompt: prompt,
                                              answer: answer, note: note.isEmpty ? nil : note, order: order))
                if draft.addReverse {
                    library.userCards.append(Card(id: UUID().uuidString, deckID: draft.deckID, prompt: answer,
                                                  answer: prompt, note: note.isEmpty ? nil : note, order: order + 5))
                }
            }
        }
        dismiss()
    }
}

struct CardImportView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var deckID: String
    @State private var text = ""

    private var parsed: [(prompt: String, answer: String)] { CardImport.parse(text) }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("One card per line. Separate front and back with a semicolon, a tab, or \" - \".")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                TextEditor(text: $text)
                    .font(.body.monospaced())
                    .scrollContentBackground(.hidden)
                    .padding(8)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                Text("\(parsed.count) cards found").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(20)
            .navigationTitle("Paste cards")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add") {
                        let pairs = parsed
                        store.update(rebuildCatalog: true) { library in
                            var order = (library.userCards.filter { $0.deckID == deckID }.map(\.order).max() ?? 0)
                            for pair in pairs {
                                order += 10
                                library.userCards.append(Card(id: UUID().uuidString, deckID: deckID,
                                                              prompt: pair.prompt, answer: pair.answer, order: order))
                            }
                        }
                        dismiss()
                    }
                    .disabled(parsed.isEmpty)
                }
            }
        }
    }
}
