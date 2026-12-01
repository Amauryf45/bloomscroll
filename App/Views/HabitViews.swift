import SwiftUI
import BloomscrollCore

/// How a day of habits is named on screen and in the journal.
enum HabitDay {
    static func label(_ day: String, calendar: Calendar) -> String {
        guard let date = Day.date(forKey: day, calendar: calendar) else { return day }
        return date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func noteContext(_ day: String, calendar: Calendar) -> String {
        "Habits: " + label(day, calendar: calendar)
    }
}

/// One habit with a tick, used in the feed form and in the day screen.
struct HabitTickRow: View {
    @Environment(AppStore.self) private var store
    var habit: Habit
    var day: String

    private var done: Bool { store.library.isHabitDone(habit.id, onDay: day) }

    var body: some View {
        Button {
            store.setHabit(habit.id, done: !done, onDay: day)
        } label: {
            HStack(spacing: 12) {
                if !habit.emoji.isEmpty { Text(habit.emoji).font(.title3) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(habit.name)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color.primary)
                        .multilineTextAlignment(.leading)
                    if habit.everyDays > 1 {
                        Text(habit.rhythm).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(done ? Theme.habits : Color.secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(done ? "Done" : "Not done")
    }
}

// MARK: - Feed page

/// The first page of the day: tick what was done the day before.
struct HabitsPage: View {
    @Environment(AppStore.self) private var store
    var entry: FeedEntry
    var day: String
    var advance: () -> Void

    private var saved: Bool { store.finished.contains(entry.id) }
    private var habits: [Habit] { store.library.habits(onDay: day, calendar: store.calendar) }

    var body: some View {
        PageFrame(tint: Theme.habits, label: "Habits", badge: HabitDay.label(day, calendar: store.calendar)) {
            VStack(alignment: .leading, spacing: 16) {
                Text("What did you do yesterday?")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                if habits.count > 7 {
                    ScrollView { rows }.frame(maxHeight: 420)
                } else {
                    rows
                }
                Text(saved ? "Saved. You can change it in Library, Journal, Habits."
                           : "The pencil at the top adds a note about this day.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            if !saved {
                BigButton(title: "Save", tint: Theme.habits) {
                    store.confirmHabits(entry, day: day)
                    advance()
                }
            }
        }
    }

    private var rows: some View {
        VStack(spacing: 8) {
            ForEach(habits) { habit in
                HabitTickRow(habit: habit, day: day)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }
}

// MARK: - Journal: view and statistics

struct HabitsView: View {
    @Environment(AppStore.self) private var store

    private var calendar: Calendar { store.calendar }
    private var yesterday: String { Day.shift(store.today, by: -1, calendar: calendar) }
    /// The last seven days, oldest first, ending yesterday.
    private var week: [String] { (0..<7).reversed().map { Day.shift(yesterday, by: -$0, calendar: calendar) } }
    /// The last thirty days, newest first, starting today.
    private var recentDays: [String] { (0..<30).map { Day.shift(store.today, by: -$0, calendar: calendar) } }

    var body: some View {
        List {
            if store.library.habits.isEmpty {
                ContentUnavailableView("No habits yet", systemImage: "checklist",
                                       description: Text("Add your habits in Settings, Habits."))
            } else {
                if !store.library.activeHabits.isEmpty {
                    Section("Last 7 days") { weekGrid }
                    Section {
                        ForEach(store.library.activeHabits) { statsRow($0) }
                    } header: {
                        Text("Statistics")
                    } footer: {
                        Text("Counts stop at yesterday. A habit is only counted from the day before you created it. For a habit held every few days, a run continues as long as no gap is longer than that.")
                    }
                }
                Section("Days") {
                    ForEach(recentDays, id: \.self) { day in
                        if !store.library.habits(onDay: day, calendar: calendar).isEmpty {
                            NavigationLink { HabitDayView(day: day) } label: { dayRow(day) }
                        }
                    }
                }
                if !store.library.archivedHabits.isEmpty {
                    Section("Archived") {
                        ForEach(store.library.archivedHabits) { statsRow($0) }
                    }
                }
            }
        }
        .navigationTitle("Habits")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var weekGrid: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 10) {
            GridRow {
                Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(week, id: \.self) { day in
                    Text(weekdayLetter(day)).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
                }
            }
            ForEach(store.library.activeHabits) { habit in
                GridRow {
                    Text((habit.emoji.isEmpty ? "" : habit.emoji + " ") + habit.name)
                        .font(.subheadline)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(week, id: \.self) { day in
                        let done = store.library.isHabitDone(habit.id, onDay: day)
                        Button {
                            store.setHabit(habit.id, done: !done, onDay: day)
                        } label: {
                            Circle()
                                .fill(done ? Theme.habits : Theme.surface)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(habit.name), \(HabitDay.label(day, calendar: calendar))")
                        .accessibilityValue(done ? "Done" : "Not done")
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func weekdayLetter(_ day: String) -> String {
        guard let date = Day.date(forKey: day, calendar: calendar) else { return "" }
        return date.formatted(.dateTime.weekday(.narrow))
    }

    private func statsRow(_ habit: Habit) -> some View {
        let stats = store.library.habitStats(habit.id, now: Date(), calendar: calendar)
        let rate = stats.expected30 > 0 ? min(1, Double(stats.done30) / Double(stats.expected30)) : 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text((habit.emoji.isEmpty ? "" : habit.emoji + " ") + habit.name).font(.body.weight(.semibold))
                    if habit.everyDays > 1 { Text(habit.rhythm).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Text("\(Int((rate * 100).rounded()))%").font(.body.weight(.bold)).foregroundStyle(Theme.habits)
            }
            ProgressView(value: rate).tint(Theme.habits)
            HStack(spacing: 8) {
                stat("\(stats.done7)/\(stats.expected7)", "7 days")
                stat("\(stats.done30)/\(stats.expected30)", "30 days")
                stat("\(stats.currentStreak)", "in a row")
                stat("\(stats.bestStreak)", "best run")
                stat("\(stats.total)", "total")
            }
        }
        .padding(.vertical, 4)
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.subheadline.weight(.bold))
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func dayRow(_ day: String) -> some View {
        let score = store.library.habitScore(onDay: day, calendar: calendar)
        let notes = store.library.journalNotes(contextID: FeedItem.habitsID(day: day), context: nil).count
        return HStack {
            Text(day == store.today ? "Today" : HabitDay.label(day, calendar: calendar))
            Spacer()
            if notes > 0 {
                Label("\(notes)", systemImage: "square.and.pencil").font(.caption).foregroundStyle(.secondary)
            }
            Text("\(score.done)/\(score.total)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(score.done == score.total ? Theme.habits : Color.secondary)
        }
    }
}

/// One day: its ticks and the notes written about it.
struct HabitDayView: View {
    @Environment(AppStore.self) private var store
    var day: String
    @State private var writing = false
    @State private var editing: ReflectionEntry?

    private var contextID: String { FeedItem.habitsID(day: day) }
    private var notes: [ReflectionEntry] { store.library.journalNotes(contextID: contextID, context: nil) }

    var body: some View {
        List {
            Section("Habits") {
                ForEach(store.library.habits(onDay: day, calendar: store.calendar)) { habit in
                    HabitTickRow(habit: habit, day: day)
                }
            }
            Section("Notes") {
                ForEach(notes) { note in
                    Button {
                        editing = note
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(note.answer).foregroundStyle(Color.primary).multilineTextAlignment(.leading)
                            if !note.tags.isEmpty {
                                Text(note.tags.map { "#" + $0 }.joined(separator: " "))
                                    .font(.caption)
                                    .foregroundStyle(Theme.reflection)
                            }
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { store.deleteJournalEntry(note.id) }
                    }
                }
                Button("Write a note", systemImage: "square.and.pencil") { writing = true }
            }
        }
        .navigationTitle(HabitDay.label(day, calendar: store.calendar))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $writing) {
            JournalEditor(mode: .newNote(context: HabitDay.noteContext(day, calendar: store.calendar), contextID: contextID))
        }
        .sheet(item: $editing) { JournalEditor(mode: .edit($0)) }
    }
}

// MARK: - Settings

/// Add, rename, reorder, archive and delete habits.
struct HabitsSettingsView: View {
    @Environment(AppStore.self) private var store
    @State private var newName = ""
    @State private var newEmoji = ""
    @State private var newEvery = 1
    @State private var editing: Habit?
    @State private var deleting: Habit?

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("🙂", text: $newEmoji).frame(width: 44)
                    TextField("Name, for example: Stretch 10 minutes", text: $newName).onSubmit(add)
                }
                Stepper(newEvery <= 1 ? "Every day" : "Every \(newEvery) days", value: $newEvery, in: 1...30)
                Button("Add habit", action: add)
                    .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } header: {
                Text("New habit")
            } footer: {
                Text("The symbol is optional. \"Every 3 days\" means at least once every 3 days: the run holds as long as you do not leave a longer gap.")
            }

            Section {
                if store.library.activeHabits.isEmpty {
                    Text("No habits yet.").foregroundStyle(.secondary)
                }
                ForEach(store.library.activeHabits) { habit in
                    Button {
                        editing = habit
                    } label: {
                        HStack {
                            Text((habit.emoji.isEmpty ? "" : habit.emoji + " ") + habit.name).foregroundStyle(Color.primary)
                            Spacer()
                            if habit.everyDays > 1 { Text(habit.rhythm).font(.caption).foregroundStyle(.secondary) }
                            Image(systemName: "pencil").foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Delete", role: .destructive) { deleting = habit }
                        Button("Archive") {
                            store.update { $0.setHabitArchived(habit.id, true, now: Date()) }
                        }
                        .tint(.orange)
                    }
                }
                .onMove(perform: move)
            } header: {
                Text("Active")
            } footer: {
                Text("Swipe a habit to the left to archive or delete it. Archiving takes it out of the daily form and keeps its history. Deleting also erases its history.")
            }

            if !store.library.archivedHabits.isEmpty {
                Section("Archived") {
                    ForEach(store.library.archivedHabits) { habit in
                        Text((habit.emoji.isEmpty ? "" : habit.emoji + " ") + habit.name)
                            .foregroundStyle(.secondary)
                            .swipeActions {
                                Button("Delete", role: .destructive) { deleting = habit }
                                Button("Restore") {
                                    store.update { $0.setHabitArchived(habit.id, false, now: Date()) }
                                }
                                .tint(Theme.done)
                            }
                    }
                }
            }
        }
        .navigationTitle("Habits")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton() }
        .sheet(item: $editing) { HabitEditor(habit: $0) }
        .confirmationDialog("Delete \(deleting?.name ?? "this habit") and its history?",
                            isPresented: .constant(deleting != nil), titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                if let habit = deleting { store.update { $0.deleteHabit(habit.id) } }
                deleting = nil
            }
            Button("Cancel", role: .cancel) { deleting = nil }
        }
    }

    private func add() {
        guard !newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        store.update { _ = $0.addHabit(name: newName, emoji: newEmoji, everyDays: newEvery, now: Date()) }
        newName = ""
        newEmoji = ""
        newEvery = 1
    }

    /// Reorders the active habits; archived ones stay after them.
    private func move(from offsets: IndexSet, to destination: Int) {
        var active = store.library.activeHabits
        active.move(fromOffsets: offsets, toOffset: destination)
        let archived = store.library.archivedHabits
        store.update(affectsFeed: false) { $0.habits = active + archived }
    }
}

/// Changes one habit: its name, its symbol and how often it is meant to be done.
struct HabitEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var habit: Habit
    @State private var name = ""
    @State private var emoji = ""
    @State private var every = 1

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name", text: $name)
                    TextField("Symbol (optional)", text: $emoji)
                }
                Section {
                    Stepper(every <= 1 ? "Every day" : "Every \(every) days", value: $every, in: 1...30)
                } footer: {
                    Text("How often you want to hold it. The run continues as long as you do not leave a longer gap. Changing this recounts past runs with the new rhythm.")
                }
            }
            .navigationTitle("Edit habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        store.update(affectsFeed: false) { $0.editHabit(habit.id, name: name, emoji: emoji, everyDays: every) }
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                name = habit.name
                emoji = habit.emoji
                every = habit.everyDays
            }
        }
        .presentationDetents([.medium])
    }
}
