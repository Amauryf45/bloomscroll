import SwiftUI
import BloomscrollCore

/// Writes or edits one journal entry: text, one main category, any number of tags.
///
/// Opened from a card, it shows the last note written about that card. A row at the top
/// switches between the card's notes or starts a new one.
struct JournalEditor: View {
    enum Mode {
        case note(context: String?, contextID: String?)
        /// Like `note`, but starts on an empty note instead of the last one written.
        case newNote(context: String?, contextID: String?)
        case answer(FeedEntry, ReflectionQuestion)
        case edit(ReflectionEntry)
    }

    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var mode: Mode
    var onSaved: () -> Void = {}

    /// The entry being edited; nil while writing a new one.
    @State private var editingID: String?
    @State private var text = ""
    @State private var category: String?
    @State private var tags: [String] = []
    @State private var tagText = ""
    @State private var loaded = false
    @State private var confirmingDelete = false
    @FocusState private var textFocused: Bool

    private var context: (text: String?, id: String?) {
        switch mode {
        case .note(let context, let contextID), .newNote(let context, let contextID): return (context, contextID)
        case .answer: return (nil, nil)
        case .edit(let entry): return entry.isFreeNote ? (entry.context, entry.contextID) : (nil, nil)
        }
    }

    /// The other notes about the same card, newest first.
    private var siblings: [ReflectionEntry] {
        store.library.journalNotes(contextID: context.id, context: context.text)
    }

    private var title: String {
        if case .answer = mode { return "Your answer" }
        return editingID == nil ? "New note" : "Edit note"
    }

    private var heading: String? {
        switch mode {
        case .note(let context, _), .newNote(let context, _): return context
        case .answer(_, let question): return question.text
        case .edit(let entry): return entry.isFreeNote ? entry.context : entry.questionText
        }
    }

    /// The web address attached to the entry being edited, if any.
    private var linkAddress: String? {
        guard let editingID else { return nil }
        return store.library.reflections.first { $0.id == editingID }?.url
    }

    private var suggestions: [String] {
        store.library.journalTags.filter { !tags.contains($0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                if !siblings.isEmpty {
                    Section("Notes on this card") {
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(siblings) { note in
                                    switchChip(note.date.formatted(date: .abbreviated, time: .shortened),
                                               selected: editingID == note.id) { open(note) }
                                }
                                switchChip("+ New note", selected: editingID == nil) { open(nil) }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                }
                Section {
                    if let heading {
                        Text(heading).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.reflection)
                    }
                    if let id = context.id, OriginalCard.exists(id, store: store) {
                        OriginalCard(contextID: id)
                    }
                    if let address = linkAddress, let url = URL(string: address) {
                        Link(destination: url) { Label(address, systemImage: "link").font(.footnote).lineLimit(1) }
                    }
                    TextEditor(text: $text)
                        .frame(minHeight: 170)
                        .focused($textFocused)
                } footer: {
                    Text("Saved as you type. Closing this screen loses nothing.")
                }
                Section("Category") {
                    Picker("Category", selection: $category) {
                        Text("None").tag(String?.none)
                        ForEach(store.library.journalCategories, id: \.self) { name in
                            Text(name).tag(String?.some(name))
                        }
                    }
                }
                Section {
                    if !tags.isEmpty {
                        TagRow(tags: tags, systemImage: "xmark") { tag in tags.removeAll { $0 == tag } }
                    }
                    TextField("Add tags, separated by commas", text: $tagText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(addTypedTags)
                    if !suggestions.isEmpty {
                        TagRow(tags: suggestions, systemImage: "plus", faded: true) { tags.append($0) }
                    }
                } header: {
                    Text("Tags")
                }
                if editingID != nil {
                    Section {
                        Button("Delete this entry", role: .destructive) { confirmingDelete = true }
                    }
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        commit()
                        dismiss()
                        if editingID != nil { onSaved() }
                    }
                }
            }
            // Everything is saved as it changes, so that closing by mistake loses nothing.
            .onChange(of: text) { _, _ in save() }
            .onChange(of: category) { _, _ in save() }
            .onChange(of: tags) { _, _ in save() }
            .confirmationDialog("Delete this entry?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let editingID { store.deleteJournalEntry(editingID) }
                    dismiss()
                }
                Button("Cancel", role: .cancel) {}
            }
            .onAppear(perform: load)
        }
    }

    private func switchChip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(selected ? Theme.reflection : Theme.surface, in: Capsule())
                .foregroundStyle(selected ? Color.black : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch mode {
        case .edit(let entry): show(entry)
        case .note: show(siblings.first)
        case .answer, .newNote: show(nil)
        }
    }

    /// Fills the fields from an entry, or empties them for a new one.
    private func show(_ entry: ReflectionEntry?) {
        editingID = entry?.id
        text = entry?.answer ?? ""
        category = entry?.category.flatMap { store.library.journalCategories.contains($0) ? $0 : nil }
        tags = entry?.tags ?? []
        tagText = ""
        if entry == nil { textFocused = true }
    }

    /// Switches to another note of the same card, keeping what was typed in the current one.
    private func open(_ entry: ReflectionEntry?) {
        guard entry?.id != editingID else { return }
        commit()
        show(entry)
    }

    private func addTypedTags() {
        for tag in ReflectionEntry.parseTags(tagText) where !tags.contains(tag) { tags.append(tag) }
        tagText = ""
    }

    /// Saves everything, including a tag still being typed.
    private func commit() {
        addTypedTags()
        save()
    }

    /// Saves the fields: into the entry being edited, or as a new entry. Empty text saves nothing,
    /// so emptying a note keeps its last text; the delete button removes it.
    private func save() {
        guard loaded else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let editingID {
            store.update(affectsFeed: false) { library in
                guard let index = library.reflections.firstIndex(where: { $0.id == editingID }) else { return }
                library.reflections[index].answer = trimmed
                library.reflections[index].category = category
                library.reflections[index].tags = tags
            }
        } else if case .answer(let entry, let question) = mode {
            editingID = store.answerReflection(entry, question: question, text: text, category: category, tags: tags)
        } else {
            editingID = store.addJournalNote(text: text, category: category, tags: tags,
                                             context: context.text, contextID: context.id)
        }
    }
}

/// The card a note was written from, shown again above the note: the flashcard with its
/// answer, the news story, the science card, the saved link or the habits of that day.
struct OriginalCard: View {
    enum Content {
        case flashcard(Card)
        case news(NewsItem)
        case science(ScienceFact)
        case saved(SavedLink)
        case habits(day: String, habits: [Habit])
    }

    @Environment(AppStore.self) private var store
    var contextID: String
    @State private var readingNews: NewsItem?

    /// Finds the card behind a note. Nil when it is gone, for example a news story too old
    /// to be in the archive.
    @MainActor static func content(_ contextID: String, store: AppStore) -> Content? {
        guard let colon = contextID.firstIndex(of: ":") else { return nil }
        let kind = contextID[..<colon]
        let id = String(contextID[contextID.index(after: colon)...])
        switch kind {
        case "card": return store.catalog.cardsByID[id].map { .flashcard($0) }
        case "news": return store.library.news.first { $0.id == id }.map { .news($0) }
        case "science": return store.catalog.scienceFacts.first { $0.id == id }.map { .science($0) }
        case "saved": return store.library.saved.first { $0.id == id }.map { .saved($0) }
        case "habits":
            let habits = store.library.habits(onDay: id, calendar: store.calendar)
            return habits.isEmpty ? nil : .habits(day: id, habits: habits)
        default: return nil
        }
    }

    @MainActor static func exists(_ contextID: String, store: AppStore) -> Bool {
        content(contextID, store: store) != nil
    }

    var body: some View {
        if let content = OriginalCard.content(contextID, store: store) {
            VStack(alignment: .leading, spacing: 6) {
                switch content {
                case .flashcard(let card):
                    Text(card.prompt).font(.body.weight(.semibold))
                    Text(card.answer)
                    if let note = card.note, !note.isEmpty {
                        Text(note).font(.footnote).foregroundStyle(.secondary)
                    }
                case .news(let item):
                    Text(item.short).font(.footnote).foregroundStyle(.secondary)
                    Button("Read the summary") { readingNews = item }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderless)
                case .science(let fact):
                    Text(fact.text).font(.footnote).foregroundStyle(.secondary).lineLimit(8)
                    if let url = URL(string: fact.url) {
                        Link("Read more on Wikipedia", destination: url).font(.footnote.weight(.semibold))
                    }
                case .saved(let link):
                    if let url = URL(string: link.url) {
                        Link(destination: url) {
                            Label(url.host ?? link.url, systemImage: "link").font(.footnote).lineLimit(1)
                        }
                    }
                    if !link.note.isEmpty {
                        Text(link.note).font(.footnote).foregroundStyle(.secondary)
                    }
                case .habits(let day, let habits):
                    ForEach(habits) { habit in
                        let done = store.library.isHabitDone(habit.id, onDay: day)
                        Label {
                            Text(habit.emoji + " " + habit.name).foregroundStyle(done ? .primary : .secondary)
                        } icon: {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(done ? Theme.habits : Color.secondary)
                        }
                        .font(.footnote)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
            .sheet(item: $readingNews) { NewsDetailView(item: $0) }
        }
    }
}

/// A row of tag chips that scrolls sideways. Tapping a chip calls `action`.
struct TagRow: View {
    var tags: [String]
    var systemImage: String?
    var faded = false
    var action: (String) -> Void

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 6) {
                ForEach(tags, id: \.self) { tag in
                    Button {
                        action(tag)
                    } label: {
                        HStack(spacing: 4) {
                            Text("#" + tag)
                            if let systemImage { Image(systemName: systemImage).font(.caption2) }
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(Theme.reflection.opacity(faded ? 0.10 : 0.22), in: Capsule())
                        .foregroundStyle(Theme.reflection.opacity(faded ? 0.8 : 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .scrollIndicators(.hidden)
    }
}

/// The journal: every entry, filtered by main category, tag or text.
struct JournalView: View {
    @Environment(AppStore.self) private var store
    /// nil shows everything; `unfiled` shows entries without a category.
    @State private var filter: String?
    @State private var tagFilter: String?
    @State private var search = ""
    @State private var editing: ReflectionEntry?
    @State private var writing = false
    @State private var editingCategories = false

    private static let unfiled = "\u{0}unfiled"

    private var entries: [ReflectionEntry] {
        let categories = store.library.journalCategories
        return store.library.reflections
            .filter { entry in
                let filed = entry.category.map(categories.contains) ?? false
                if let filter {
                    if filter == Self.unfiled { if filed { return false } } else if entry.category != filter { return false }
                }
                if let tagFilter, !entry.tags.contains(tagFilter) { return false }
                if !search.isEmpty {
                    let haystack = [entry.answer, entry.questionText, entry.context ?? "", entry.url ?? "",
                                    entry.tags.joined(separator: " ")]
                        .joined(separator: " ")
                    if !haystack.localizedCaseInsensitiveContains(search) { return false }
                }
                return true
            }
            .sorted { $0.date > $1.date }
    }

    private func count(_ category: String) -> Int {
        store.library.reflections.filter { $0.category == category }.count
    }

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        chip("All", selected: filter == nil) { filter = nil }
                        ForEach(store.library.journalCategories, id: \.self) { name in
                            chip("\(name) \(count(name))", selected: filter == name) { filter = name }
                        }
                        chip("Unfiled", selected: filter == Self.unfiled) { filter = Self.unfiled }
                    }
                }
                .scrollIndicators(.hidden)
                if let tagFilter {
                    TagRow(tags: [tagFilter], systemImage: "xmark") { _ in self.tagFilter = nil }
                }
            }
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

            Section {
                NavigationLink {
                    HabitsView()
                } label: {
                    Label("Habits and statistics", systemImage: "checklist")
                }
            }

            if entries.isEmpty {
                ContentUnavailableView("Nothing here", systemImage: "book.closed",
                                       description: Text("Answers to the question of the day and your notes are kept here."))
            }
            ForEach(entries) { entry in
                row(entry)
                    .contentShape(Rectangle())
                    .onTapGesture { editing = entry }
                    .swipeActions {
                        Button("Delete", role: .destructive) { store.deleteJournalEntry(entry.id) }
                    }
                    .contextMenu {
                        Button("Edit", systemImage: "pencil") { editing = entry }
                        Button("Delete", systemImage: "trash", role: .destructive) { store.deleteJournalEntry(entry.id) }
                    }
            }
        }
        .searchable(text: $search, prompt: "Search the journal")
        .navigationTitle("Journal")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Categories", systemImage: "folder") { editingCategories = true }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("New note", systemImage: "square.and.pencil") { writing = true }
            }
        }
        .sheet(isPresented: $writing) { JournalEditor(mode: .note(context: nil, contextID: nil)) }
        .sheet(item: $editing) { JournalEditor(mode: .edit($0)) }
        .sheet(isPresented: $editingCategories) { JournalCategoriesEditor() }
        .onChange(of: store.library.journalCategories) { _, categories in
            if let filter, filter != Self.unfiled, !categories.contains(filter) { self.filter = nil }
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(selected ? Theme.reflection : Theme.surface, in: Capsule())
                .foregroundStyle(selected ? Color.black : Color.primary)
        }
        .buttonStyle(.plain)
    }

    private func row(_ entry: ReflectionEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if let category = entry.category, store.library.journalCategories.contains(category) {
                    Pill(text: category, tint: Theme.reflection)
                }
            }
            if let heading = entry.isFreeNote ? entry.context : entry.questionText, !heading.isEmpty {
                Text(heading).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.reflection)
            }
            Text(entry.answer)
            if let address = entry.url, let url = URL(string: address) {
                Link(destination: url) {
                    Label(url.host ?? address, systemImage: "link").font(.footnote)
                }
                .buttonStyle(.borderless)
            }
            if !entry.tags.isEmpty {
                TagRow(tags: entry.tags, systemImage: nil, faded: true) { tagFilter = $0 }
            }
        }
        .padding(.vertical, 4)
    }
}

/// Add, rename, reorder and remove the journal's main categories.
struct JournalCategoriesEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var renaming: String?
    @State private var renameText = ""

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.library.journalCategories, id: \.self) { name in
                        Button {
                            renameText = name
                            renaming = name
                        } label: {
                            HStack {
                                Text(name).foregroundStyle(Color.primary)
                                Spacer()
                                Image(systemName: "pencil").foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { offsets in
                        let names = offsets.map { store.library.journalCategories[$0] }
                        store.update(affectsFeed: false) { library in names.forEach { library.removeJournalCategory($0) } }
                    }
                    .onMove { from, to in
                        store.update(affectsFeed: false) { $0.journalCategories.move(fromOffsets: from, toOffset: to) }
                    }
                } footer: {
                    Text("Removing a category keeps its entries. They become unfiled.")
                }
                Section("New category") {
                    HStack {
                        TextField("Name", text: $newName).onSubmit(add)
                        Button("Add", action: add)
                            .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .navigationTitle("Categories")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
            .alert("Rename category", isPresented: .constant(renaming != nil)) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) { renaming = nil }
                Button("Save") {
                    if let old = renaming {
                        store.update(affectsFeed: false) { $0.renameJournalCategory(old, to: renameText) }
                    }
                    renaming = nil
                }
            }
        }
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        store.update(affectsFeed: false) { library in
            if !library.journalCategories.contains(name) { library.journalCategories.append(name) }
        }
        newName = ""
    }
}
