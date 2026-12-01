import SwiftUI
import BloomscrollCore

/// The main screen: one full-screen page per item, scrolled vertically, with an end.
struct FeedView: View {
    @Environment(AppStore.self) private var store
    @State private var position: Int?
    @State private var writingNote = false

    private var currentID: Int? { position ?? store.feed.first?.id }

    private var progress: Double {
        guard let currentID, let index = store.feed.firstIndex(where: { $0.id == currentID }),
              store.feed.count > 1 else { return 1 }
        return Double(index) / Double(store.feed.count - 1)
    }

    var body: some View {
        // Pages fill the whole screen, under the status bar and the tab bar; each page
        // keeps its own content inside the safe area.
        GeometryReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(store.feed) { entry in
                        FeedPage(entry: entry, isCurrent: entry.id == currentID) { advance(from: entry) }
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(entry.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $position)
            .scrollIndicators(.hidden)
            .environment(\.pageInsets, proxy.safeAreaInsets)
            .ignoresSafeArea()
        }
        .background(Theme.background)
        .overlay(alignment: .top) {
            GeometryReader { geometry in
                Capsule()
                    .fill(Color.primary.opacity(0.55))
                    .frame(width: max(6, geometry.size.width * progress), height: 3)
                    .animation(.easeOut(duration: 0.25), value: progress)
            }
            .frame(height: 3)
            .padding(.horizontal, 12)
            .padding(.top, 4)
        }
        .overlay(alignment: .topTrailing) {
            // Always there, whatever the page: write a journal note.
            Button {
                writingNote = true
            } label: {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 36, height: 36)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Write a journal note")
            .padding(.top, 12)
            .padding(.trailing, 14)
        }
        .sheet(isPresented: $writingNote) {
            JournalEditor(mode: .note(context: noteContext, contextID: noteContextID))
        }
        .onAppear {
            if let page = Debug.page, store.feed.indices.contains(page) { position = store.feed[page].id }
        }
        .onChange(of: store.feedDay) { _, _ in position = store.feed.first?.id }
        .onChange(of: store.feed.first?.id) { _, first in
            // A rebuilt feed starts again from the top.
            if let first, !store.feed.contains(where: { $0.id == position }) { position = first }
        }
    }

    /// Identifies the current card, so that its earlier notes open again.
    private var noteContextID: String? {
        guard noteContext != nil else { return nil }
        return store.feed.first(where: { $0.id == currentID })?.item.id
    }

    /// What the current page shows, kept with a note written from it.
    private var noteContext: String? {
        guard let entry = store.feed.first(where: { $0.id == currentID }) else { return nil }
        switch entry.item {
        case .flashcard(let card, _):
            let line = card.prompt.split(whereSeparator: \.isNewline).first.map(String.init) ?? card.prompt
            return "Flashcard: " + line
        case .news(let item): return "News: " + item.headline
        case .science(let fact): return "Science: " + fact.title
        case .saved(let link): return "Saved link: " + (link.title.isEmpty ? link.url : link.title)
        case .habits(let day): return HabitDay.noteContext(day, calendar: store.calendar)
        case .reflection, .memory, .end: return nil
        }
    }

    private func advance(from entry: FeedEntry) {
        guard let next = store.entry(after: entry.id) else { return }
        withAnimation(.easeInOut(duration: 0.35)) { position = next.id }
    }
}

struct FeedPage: View {
    var entry: FeedEntry
    var isCurrent: Bool
    var advance: () -> Void

    var body: some View {
        switch entry.item {
        case .flashcard(let card, let isNew):
            FlashcardPage(entry: entry, card: card, isNew: isNew, isCurrent: isCurrent, advance: advance)
        case .news(let item):
            NewsPage(item: item, isCurrent: isCurrent)
        case .science(let fact):
            SciencePage(fact: fact, isCurrent: isCurrent)
        case .reflection(let question):
            ReflectionPage(entry: entry, question: question, advance: advance)
        case .saved(let link):
            SavedPage(entry: entry, link: link, isCurrent: isCurrent, advance: advance)
        case .memory(let memory):
            MemoryPage(entry: memory)
        case .habits(let day):
            HabitsPage(entry: entry, day: day, advance: advance)
        case .end:
            EndPage()
        }
    }
}

/// Shared frame for a page: tinted background, a header line, centred content, a footer.
struct PageFrame<Content: View, Footer: View>: View {
    var tint: Color
    /// Colour of the glow at the top of the page; the tint when left out.
    var glow: Color?
    var label: String
    var badge: String?
    @ViewBuilder var content: () -> Content
    @ViewBuilder var footer: () -> Footer
    @Environment(\.pageInsets) private var insets

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(label.uppercased())
                    .font(.caption.weight(.bold))
                    .tracking(1.2)
                    .foregroundStyle(tint)
                Spacer()
                if let badge { Pill(text: badge, tint: tint) }
            }
            .padding(.top, 22)
            // Room for the journal button that floats over every page.
            .padding(.trailing, 40)
            Spacer(minLength: 12)
            content()
            Spacer(minLength: 12)
            footer()
                .padding(.bottom, 18)
        }
        .padding(.horizontal, 22)
        .padding(.top, insets.top)
        .padding(.bottom, insets.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.pageBackground(glow ?? tint))
    }
}

private struct PageInsetsKey: EnvironmentKey {
    static let defaultValue = EdgeInsets()
}

extension EnvironmentValues {
    /// The safe area of the feed, handed to pages that draw under the bars.
    var pageInsets: EdgeInsets {
        get { self[PageInsetsKey.self] }
        set { self[PageInsetsKey.self] = newValue }
    }
}
