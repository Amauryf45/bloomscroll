import Foundation
import UserNotifications
import BloomscrollCore

/// Dated copies of the saved data, kept in the app's Documents folder. That folder shows in the
/// Files app under "On My iPhone, Bloomscroll", and is part of the iPhone's own backup.
enum Backups {
    static let keep = 14

    static var folder: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Backups", isDirectory: true)
    }

    static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        return formatter.string(from: Date())
    }

    /// One automatic copy a day; the oldest automatic copies beyond `keep` are removed.
    static func makeDailyCopy(of file: URL, day: String) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: file.path) else { return }
        let name = "daily-" + day
        guard !manager.fileExists(atPath: folder.appendingPathComponent(name + ".json").path) else { return }
        makeCopy(of: file, named: name)
        let daily = list().filter { $0.lastPathComponent.hasPrefix("daily-") }
        for old in daily.dropFirst(keep) { try? manager.removeItem(at: old) }
    }

    static func makeCopy(of file: URL, named name: String) {
        let manager = FileManager.default
        guard manager.fileExists(atPath: file.path) else { return }
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = folder.appendingPathComponent(name + ".json")
        try? manager.removeItem(at: target)
        try? manager.copyItem(at: file, to: target)
    }

    /// Every backup, newest first.
    static func list() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        func date(_ url: URL) -> Date {
            (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
        }
        return files.filter { $0.pathExtension == "json" }.sorted { date($0) > date($1) }
    }

    static func date(of url: URL) -> Date? {
        try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }
}

/// The daily notification.
enum Reminder {
    private static let identifier = "daily-reminder"

    /// Sets or removes the daily notification. Returns false when notifications are not allowed.
    static func apply(enabled: Bool, hour: Int, minute: Int) async -> Bool {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard enabled else { return true }
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Bloomscroll"
        content.body = "Tick yesterday's habits, then scroll something useful."
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(hour: hour, minute: minute), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
        return true
    }
}
