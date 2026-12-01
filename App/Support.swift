import AVFoundation
import Security
import SwiftUI
import UIKit
import BloomscrollCore

/// The parts of the app whose colour can be chosen in Settings.
enum ThemeRole: String, CaseIterable {
    case flashcard, news, science, reflection, saved, habits, done

    var title: String {
        switch self {
        case .flashcard: return "Flashcards and buttons"
        case .news: return "Tech news"
        case .science: return "Science"
        case .reflection: return "Question and journal"
        case .saved: return "Saved links"
        case .habits: return "Habits"
        case .done: return "End of the feed"
        }
    }

    var defaultHex: String {
        switch self {
        case .flashcard: return "#FA7333"
        case .news: return "#408CFF"
        case .science: return "#F2C740"
        case .reflection: return "#A873FA"
        case .saved: return "#26BFAD"
        case .habits: return "#F2668C"
        case .done: return "#59CC66"
        }
    }
}

/// The colours in use. Views that read a colour are redrawn when it changes.
@Observable
final class Palette {
    static let shared = Palette()
    /// Colours chosen by the user, "#RRGGBB" by role name.
    var custom: [String: String] = [:]

    func hex(_ role: ThemeRole) -> String { custom[role.rawValue] ?? role.defaultHex }
    func color(_ role: ThemeRole) -> Color { Color(hex: hex(role)) ?? Color(hex: role.defaultHex) ?? .gray }
}

extension Color {
    static func components(hex: String) -> (Double, Double, Double)? {
        let digits = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        guard digits.count == 6, let value = UInt32(digits, radix: 16) else { return nil }
        return (Double((value >> 16) & 0xFF) / 255, Double((value >> 8) & 0xFF) / 255, Double(value & 0xFF) / 255)
    }

    init?(hex: String) {
        guard let (r, g, b) = Color.components(hex: hex) else { return nil }
        self.init(red: r, green: g, blue: b)
    }

    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ x: CGFloat) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }
}

enum Theme {
    /// Follows the phone: near-black in dark mode, warm off-white in light mode.
    static let background = Color(UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.05, green: 0.05, blue: 0.07, alpha: 1)
            : UIColor(red: 0.97, green: 0.96, blue: 0.94, alpha: 1)
    })
    static var surface: Color { Color.primary.opacity(0.07) }
    static var flashcard: Color { Palette.shared.color(.flashcard) }
    static var news: Color { Palette.shared.color(.news) }
    static var reflection: Color { Palette.shared.color(.reflection) }
    static var science: Color { Palette.shared.color(.science) }
    static var saved: Color { Palette.shared.color(.saved) }
    static var habits: Color { Palette.shared.color(.habits) }
    static var done: Color { Palette.shared.color(.done) }

    /// A stable colour for a deck, derived from its identifier.
    static func tint(forDeck id: String) -> Color {
        if id.hasPrefix("es-") { return flashcard }
        let sum = id.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return Color(hue: Double(sum) / 360, saturation: 0.65, brightness: 0.95)
    }

    static func pageBackground(_ tint: Color) -> some View {
        LinearGradient(colors: [tint.opacity(0.30), background, background],
                       startPoint: .top, endPoint: .bottom)
    }
}

/// Reads text aloud with the voices built into iOS.
@MainActor
final class Speaker {
    static let shared = Speaker()
    private let synthesizer = AVSpeechSynthesizer()

    func speak(_ text: String, language: String?) {
        guard let language, !text.contains("_____") else { return }
        // Only the first line is read: later lines hold translations or hints.
        let line = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: line)
        utterance.voice = Self.bestVoice(for: language)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.85
        synthesizer.speak(utterance)
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// Voice chosen in Settings for Spanish; nil picks the best one installed.
    var preferredSpanishVoiceID: String?

    /// Installed voices for a language, best first: same country before others, then by quality.
    static func voices(for language: String) -> [AVSpeechSynthesisVoice] {
        let prefix = String(language.prefix(2))
        return AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(prefix) }
            .sorted { a, b in
                let exactA = a.language == language, exactB = b.language == language
                if exactA != exactB { return exactA }
                if a.quality.rawValue != b.quality.rawValue { return a.quality.rawValue > b.quality.rawValue }
                return a.name < b.name
            }
    }

    static func bestVoice(for language: String) -> AVSpeechSynthesisVoice? {
        if language.hasPrefix("es"), let id = shared.preferredSpanishVoiceID,
           let chosen = AVSpeechSynthesisVoice(identifier: id) {
            return chosen
        }
        return voices(for: language).first ?? AVSpeechSynthesisVoice(language: language)
    }

    static func describe(_ voice: AVSpeechSynthesisVoice) -> String {
        let quality: String
        switch voice.quality {
        case .premium: quality = "Premium"
        case .enhanced: quality = "Enhanced"
        default: quality = "Basic"
        }
        let region = Locale.current.localizedString(forRegionCode: String(voice.language.suffix(2))) ?? voice.language
        return "\(voice.name) · \(region) · \(quality)"
    }
}

/// Stores the news access token in the iOS Keychain, never in the library file.
enum TokenStore {
    private static let service = "com.tourist-off.bloomscroll.news-token"

    static func read() -> String {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return "" }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func write(_ token: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(base as CFDictionary)
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var item = base
        item[kSecValueData as String] = Data(trimmed.utf8)
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(item as CFDictionary, nil)
    }
}

func intervalLabel(_ days: Double) -> String {
    if days <= 0 { return "10 min" }
    if days < 30 { return "\(Int(days)) d" }
    if days < 365 { return String(format: "%.1f mo", days / 30) }
    return String(format: "%.1f y", days / 365)
}

struct Pill: View {
    var text: String
    var tint: Color

    var body: some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(tint.opacity(0.22), in: Capsule())
            .foregroundStyle(tint)
    }
}

struct BigButton: View {
    var title: String
    var tint: Color
    var filled = true
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(filled ? tint : tint.opacity(0.16), in: RoundedRectangle(cornerRadius: 16))
                .foregroundStyle(filled ? Color.black : tint)
        }
        .buttonStyle(.plain)
    }
}

/// Launch options used only to drive the app from the command line while developing.
enum Debug {
    private static func value(_ name: String) -> String? {
        #if DEBUG
        return ProcessInfo.processInfo.environment[name]
        #else
        return nil
        #endif
    }

    static var page: Int? { value("BLOOMSCROLL_PAGE").flatMap(Int.init) }
    static var tab: Int { value("BLOOMSCROLL_TAB").flatMap(Int.init) ?? 0 }
    static var reveal: Bool { value("BLOOMSCROLL_REVEAL") == "1" }
    /// Opens one screen over the app at launch: "habits" or "habits-settings".
    static var screen: String? { value("BLOOMSCROLL_SCREEN") }
    static var skipIntro: Bool { value("BLOOMSCROLL_SKIP_INTRO") == "1" }
}
