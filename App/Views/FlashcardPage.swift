import SwiftUI
import UIKit
import BloomscrollCore

struct FlashcardPage: View {
    @Environment(AppStore.self) private var store
    var entry: FeedEntry
    var card: Card
    var isNew: Bool
    var isCurrent: Bool
    var advance: () -> Void

    @State private var revealed = Debug.reveal

    private var deck: Deck? { store.catalog.deck(card.deckID) }
    private var tint: Color { store.deckColors(card.deckID).main }
    private var second: Color { store.deckColors(card.deckID).second }
    private var isIntro: Bool { entry.phase == .intro }
    private var rating: Rating? { store.answered[entry.id] }
    private var showAnswer: Bool { isIntro || revealed || rating != nil }

    var body: some View {
        PageFrame(tint: tint,
                  glow: second,
                  label: "\(deck?.emoji ?? "") \(deck?.name ?? "Flashcard")",
                  badge: isIntro ? "New" : nil) {
            VStack(spacing: 22) {
                if isIntro {
                    Text("Read it, say it, then continue. You will be tested in a moment.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                } else if let instruction = card.instruction {
                    Text(instruction)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                side(card.prompt, language: card.promptLang, size: 34)

                if showAnswer {
                    Rectangle().fill(Color.primary.opacity(0.15)).frame(height: 1).padding(.horizontal, 30)
                    side(card.answer, language: card.answerLang, size: 28)
                        .foregroundStyle(second)
                    if let note = card.note, !note.isEmpty {
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(12)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                }
            }
            .frame(maxWidth: .infinity)
        } footer: {
            footer
        }
        .contentShape(Rectangle())
        .onTapGesture { reveal() }
        .onChange(of: isCurrent, initial: true) { _, current in
            guard current, store.library.settings.speakAutomatically, rating == nil else { return }
            if card.promptLang != nil {
                Speaker.shared.speak(card.prompt, language: card.promptLang)
            } else if isIntro {
                Speaker.shared.speak(card.answer, language: card.answerLang)
            }
        }
    }

    private func side(_ text: String, language: String?, size: CGFloat) -> some View {
        VStack(spacing: 10) {
            Text(text)
                .font(.system(size: size, weight: .bold, design: .rounded))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if language != nil {
                Button {
                    Speaker.shared.speak(text, language: language)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.title3)
                        .padding(10)
                        .background(Theme.surface, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Listen")
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if isIntro {
            if store.finished.contains(entry.id) {
                Text("Seen. The test comes a few cards later.").font(.footnote).foregroundStyle(.secondary)
            } else {
                BigButton(title: "Got it", tint: tint) {
                    store.finishIntro(entry)
                    advance()
                }
            }
        } else if let rating {
            Text("Answered: \(rating.title)").font(.footnote).foregroundStyle(.secondary)
        } else if revealed {
            RatingBar(intervals: store.previewIntervals(for: card)) { rating in
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                store.rate(entry, rating)
                advance()
            }
        } else {
            BigButton(title: "Show answer", tint: tint, filled: false) { reveal() }
        }
    }

    private func reveal() {
        guard !isIntro, !revealed, rating == nil else { return }
        withAnimation(.easeOut(duration: 0.2)) { revealed = true }
        if store.library.settings.speakAutomatically, card.answerLang != nil {
            Speaker.shared.speak(card.answer, language: card.answerLang)
        }
    }
}

extension Rating {
    var title: String {
        switch self {
        case .again: return "Forgot"
        case .hard: return "Hard"
        case .good: return "Good"
        case .easy: return "Easy"
        }
    }

    var color: Color {
        switch self {
        case .again: return Color(red: 0.95, green: 0.35, blue: 0.35)
        case .hard: return Color(red: 0.95, green: 0.70, blue: 0.25)
        case .good: return Theme.done
        case .easy: return Theme.news
        }
    }
}

struct RatingBar: View {
    var intervals: [Rating: Double]
    var onRate: (Rating) -> Void

    var body: some View {
        HStack(spacing: 8) {
            // "Hard" means remembered with effort. A forgotten card is always "Forgot".
            ForEach([Rating.again, .hard, .good, .easy], id: \.self) { rating in
                Button {
                    onRate(rating)
                } label: {
                    VStack(spacing: 3) {
                        Text(rating.title).font(.subheadline.weight(.semibold))
                        Text(intervalLabel(intervals[rating] ?? 0)).font(.caption2).opacity(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(rating.color.opacity(0.18), in: RoundedRectangle(cornerRadius: 14))
                    .foregroundStyle(rating.color)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
