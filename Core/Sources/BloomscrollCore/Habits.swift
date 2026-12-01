import Foundation

extension Library {
    public var activeHabits: [Habit] { habits.filter { !$0.isArchived } }
    public var archivedHabits: [Habit] { habits.filter(\.isArchived) }

    /// The habits that count on a given day: created by the day after it at the latest (a habit
    /// made today can be ticked for yesterday), and not archived on or before it.
    public func habits(onDay day: String, calendar: Calendar) -> [Habit] {
        habits.filter { habit in
            if let archivedAt = habit.archivedAt, Day.key(for: archivedAt, calendar: calendar) <= day { return false }
            return day >= Day.shift(Day.key(for: habit.createdAt, calendar: calendar), by: -1, calendar: calendar)
        }
    }

    public func isHabitDone(_ habitID: String, onDay day: String) -> Bool {
        habitLog[day]?.contains(habitID) ?? false
    }

    @discardableResult
    public mutating func addHabit(name: String, emoji: String = "", everyDays: Int = 1, now: Date) -> Habit? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let habit = Habit(name: trimmed, emoji: emoji.trimmingCharacters(in: .whitespacesAndNewlines), createdAt: now,
                          everyDays: everyDays)
        habits.append(habit)
        return habit
    }

    public mutating func editHabit(_ habitID: String, name: String, emoji: String, everyDays: Int? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = habits.firstIndex(where: { $0.id == habitID }) else { return }
        if let everyDays { habits[index].everyDays = max(1, everyDays) }
        habits[index].name = trimmed
        habits[index].emoji = emoji.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Archiving keeps the history; restoring puts the habit back in the daily form.
    public mutating func setHabitArchived(_ habitID: String, _ archived: Bool, now: Date) {
        guard let index = habits.firstIndex(where: { $0.id == habitID }) else { return }
        habits[index].archivedAt = archived ? now : nil
    }

    /// Removes a habit and everything ticked for it.
    public mutating func deleteHabit(_ habitID: String) {
        habits.removeAll { $0.id == habitID }
        for day in Array(habitLog.keys) {
            habitLog[day]?.remove(habitID)
            if habitLog[day]?.isEmpty ?? false { habitLog[day] = nil }
        }
    }

    public mutating func setHabit(_ habitID: String, done: Bool, onDay day: String) {
        var ticked = habitLog[day] ?? []
        if done { ticked.insert(habitID) } else { ticked.remove(habitID) }
        habitLog[day] = ticked.isEmpty ? nil : ticked
    }

    /// How many of a day's habits were done, and out of how many. A habit that is not daily
    /// only counts on the days it was done, so that skipping it on a free day is not a miss.
    public func habitScore(onDay day: String, calendar: Calendar) -> (done: Int, total: Int) {
        let list = habits(onDay: day, calendar: calendar)
        let done = list.filter { isHabitDone($0.id, onDay: day) }.count
        return (done, done + list.filter { $0.everyDays <= 1 && !isHabitDone($0.id, onDay: day) }.count)
    }

    public func habitStats(_ habitID: String, now: Date, calendar: Calendar) -> HabitStats {
        var stats = HabitStats()
        guard let habit = habits.first(where: { $0.id == habitID }) else { return stats }
        let doneDays = Set(habitLog.filter { $0.value.contains(habitID) }.keys)
        stats.total = doneDays.count

        let today = Day.key(for: now, calendar: calendar)
        let yesterday = Day.shift(today, by: -1, calendar: calendar)
        let created = Day.shift(Day.key(for: habit.createdAt, calendar: calendar), by: -1, calendar: calendar)
        let first = min(created, doneDays.min() ?? created)
        let last = habit.archivedAt.map { Day.shift(Day.key(for: $0, calendar: calendar), by: -1, calendar: calendar) }

        var day = yesterday
        for offset in 0..<30 {
            let tracked = day >= first && (last.map { day <= $0 } ?? true)
            let done = doneDays.contains(day)
            if offset < 7 {
                if tracked { stats.tracked7 += 1 }
                if done { stats.done7 += 1 }
            }
            if tracked { stats.tracked30 += 1 }
            if done { stats.done30 += 1 }
            day = Day.shift(day, by: -1, calendar: calendar)
        }

        let every = max(1, habit.everyDays)
        stats.expected7 = (stats.tracked7 + every - 1) / every
        stats.expected30 = (stats.tracked30 + every - 1) / every

        // A run is a series of times done with no gap longer than the rhythm.
        var run = 0
        var previous: String?
        let sorted = doneDays.sorted()
        for key in sorted {
            if let previous, key <= Day.shift(previous, by: every, calendar: calendar) { run += 1 } else { run = 1 }
            stats.bestStreak = max(stats.bestStreak, run)
            previous = key
        }
        // The last run is alive until the last day it could continue on has passed and its form
        // could no longer be ticked: yesterday's form is the one still waiting today.
        if let last = sorted.last, yesterday <= Day.shift(last, by: every, calendar: calendar) {
            stats.currentStreak = run
        }
        return stats
    }
}
