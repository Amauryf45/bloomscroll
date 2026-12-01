import SwiftUI
import WidgetKit
import BloomscrollCore

struct HabitsEntry: TimelineEntry {
    let date: Date
    let state: SharedState
}

struct HabitsProvider: TimelineProvider {
    private static var sample: SharedState {
        var state = SharedState()
        state.habits = [
            .init(id: "1", name: "Stretch", emoji: "🧘", everyDays: 1, lastDone: nil, streak: 4),
            .init(id: "2", name: "Read", emoji: "📚", everyDays: 1, lastDone: nil, streak: 2),
            .init(id: "3", name: "Run", emoji: "🏃", everyDays: 3, lastDone: nil, streak: 5),
        ]
        return state
    }

    func placeholder(in context: Context) -> HabitsEntry {
        HabitsEntry(date: Date(), state: Self.sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (HabitsEntry) -> Void) {
        completion(HabitsEntry(date: Date(), state: context.isPreview ? Self.sample : SharedState.load()))
    }

    /// One entry now and one at the start of each of the next days, so that what is due stays right
    /// even when the app is not opened.
    func getTimeline(in context: Context, completion: @escaping (Timeline<HabitsEntry>) -> Void) {
        let state = SharedState.load()
        let calendar = Calendar.current
        var dates = [Date()]
        for _ in 0..<4 { dates.append(Day.endOfDay(for: dates[dates.count - 1], calendar: calendar).addingTimeInterval(60)) }
        completion(Timeline(entries: dates.map { HabitsEntry(date: $0, state: state) }, policy: .atEnd))
    }
}

struct HabitsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: HabitsEntry

    private var tint: Color { Color(widgetHex: entry.state.habitsColor) ?? .pink }

    private struct Row: Identifiable {
        var habit: SharedState.HabitItem
        var status: SharedState.HabitStatus
        var id: String { habit.id }
        var rank: Int {
            switch status {
            case .due: return 0
            case .free: return 1
            case .done: return 2
            }
        }
    }

    /// Habits to do today first, then the ones that can wait, then the ones already ticked.
    private var rows: [Row] {
        let calendar = Calendar.current
        let today = Day.key(for: entry.date, calendar: calendar)
        return entry.state.habits.enumerated()
            .map { (offset: $0.offset, row: Row(habit: $0.element, status: SharedState.status(of: $0.element, today: today, calendar: calendar))) }
            .sorted { ($0.row.rank, $0.offset) < ($1.row.rank, $1.offset) }
            .map(\.row)
    }

    private var limit: Int {
        switch family {
        case .systemLarge: return 9
        case .systemMedium: return 4
        default: return 4
        }
    }

    var body: some View {
        let rows = self.rows
        let due = rows.filter { $0.status == .due }.count
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("HABITS").font(.caption2.weight(.bold)).tracking(1).foregroundStyle(tint)
                Spacer()
                if !rows.isEmpty {
                    Text(due == 0 ? "All good" : "\(due) today")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
            }
            if rows.isEmpty {
                Spacer()
                Text("Add habits in Bloomscroll, Settings.").font(.footnote).foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(rows.prefix(limit)) { row in line(row) }
                if rows.count > limit {
                    Text("+ \(rows.count - limit) more").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }

    private func line(_ row: Row) -> some View {
        HStack(spacing: 6) {
            Image(systemName: row.status == .done ? "checkmark.circle.fill" : (row.status == .due ? "circle" : "moon.zzz"))
                .font(.footnote)
                .foregroundStyle(row.status == .due ? tint : Color.secondary)
            Text((row.habit.emoji.isEmpty ? "" : row.habit.emoji + " ") + row.habit.name)
                .font(.footnote.weight(row.status == .due ? .semibold : .regular))
                .foregroundStyle(row.status == .due ? Color.primary : Color.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if family != .systemSmall {
                if case .free(let days) = row.status {
                    Text(days == 1 ? "tomorrow" : "in \(days) days").font(.caption2).foregroundStyle(.secondary)
                }
                if row.habit.streak > 0 {
                    Text("\(row.habit.streak) in a row").font(.caption2.weight(.semibold)).foregroundStyle(tint)
                }
            }
        }
    }
}

extension Color {
    init?(widgetHex hex: String) {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

struct HabitsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HabitsWidget", provider: HabitsProvider()) { entry in
            HabitsWidgetView(entry: entry)
        }
        .configurationDisplayName("Habits")
        .description("The habits to hold today, and your runs.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

@main
struct BloomscrollWidgets: WidgetBundle {
    var body: some Widget {
        HabitsWidget()
    }
}
