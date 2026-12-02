import SwiftUI
import BloomscrollCore

// MARK: - News

struct NewsImage: View {
    var item: NewsItem

    var body: some View {
        // The gradient sets the size. The picture sits in an overlay, so that a wide or tall
        // picture fills the holder and is cut at its edges without ever making it bigger.
        LinearGradient(colors: [Theme.news.opacity(0.55), Theme.reflection.opacity(0.35)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .frame(maxWidth: .infinity)
            .frame(height: 210)
            .overlay {
                Image(systemName: "newspaper.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(Color.primary.opacity(0.35))
            }
            .overlay {
                if let address = item.imageURL, let url = URL(string: address) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill()
                        }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

struct NewsPage: View {
    @Environment(AppStore.self) private var store
    var item: NewsItem
    var isCurrent: Bool
    @State private var showDetail = false

    var body: some View {
        PageFrame(tint: Theme.news, label: "Tech news", badge: item.importance >= 80 ? "Huge" : nil) {
            VStack(alignment: .leading, spacing: 16) {
                NewsImage(item: item)
                Text(item.headline)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Text(item.short)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Text(item.date).font(.caption).foregroundStyle(.tertiary)
                    ForEach(item.tags.prefix(2), id: \.self) { Pill(text: $0, tint: Theme.news) }
                }
            }
        } footer: {
            BigButton(title: "Read the summary", tint: Theme.news, filled: false) { showDetail = true }
        }
        .onChange(of: isCurrent, initial: true) { _, current in
            if current { store.markNewsSeen(item) }
        }
        .sheet(isPresented: $showDetail) { NewsDetailView(item: item) }
    }
}

struct NewsDetailView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var item: NewsItem
    @State private var savedMessage: String?
    @State private var writingNote = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(item.headline).font(.title2.bold())
                    Text(item.short).foregroundStyle(.secondary)

                    if !item.keyPoints.isEmpty {
                        Text("The main ideas").font(.headline)
                        ForEach(item.keyPoints, id: \.self) { point in
                            HStack(alignment: .top, spacing: 10) {
                                Circle().fill(Theme.news).frame(width: 6, height: 6).padding(.top, 8)
                                Text(point)
                            }
                        }
                    }

                    if let why = item.whyItMatters, !why.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Why it matters").font(.headline)
                            Text(why)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.news.opacity(0.14), in: RoundedRectangle(cornerRadius: 14))
                    }

                    if !item.sources.isEmpty {
                        Text("Sources").font(.headline)
                        ForEach(item.sources, id: \.url) { source in
                            if let url = URL(string: source.url) {
                                Link(destination: url) {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(source.title).multilineTextAlignment(.leading)
                                            Text(url.host ?? "").font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "arrow.up.right")
                                    }
                                    .padding(12)
                                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12))
                                }
                            }
                        }
                        if let first = item.sources.first {
                            Button {
                                let added = store.saveLink(url: first.url, title: item.headline)
                                savedMessage = added ? "Saved for later." : "Already in your saved links."
                            } label: {
                                Label("Save for later", systemImage: "bookmark")
                            }
                            .padding(.top, 4)
                            if let savedMessage {
                                Text(savedMessage).font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Write a note", systemImage: "square.and.pencil") { writingNote = true }
                }
                ToolbarItem(placement: .topBarTrailing) { Button("Close") { dismiss() } }
            }
            .sheet(isPresented: $writingNote) {
                JournalEditor(mode: .note(context: "News: " + item.headline, contextID: "news:" + item.id))
            }
        }
    }
}

// MARK: - Science

struct SciencePage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    var fact: ScienceFact
    var isCurrent: Bool
    @State private var savedMessage: String?

    var body: some View {
        PageFrame(tint: Theme.science, label: "Science", badge: fact.field) {
            VStack(alignment: .leading, spacing: 16) {
                if let address = fact.imageURL, let url = URL(string: address) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFit()
                        } else {
                            Theme.surface
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 200)
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 18))
                }
                Text(fact.title)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .fixedSize(horizontal: false, vertical: true)
                Text(fact.text)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .minimumScaleFactor(0.85)
                Text(savedMessage ?? "From Wikipedia")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } footer: {
            HStack(spacing: 10) {
                BigButton(title: "Read more", tint: Theme.science, filled: false) {
                    if let url = URL(string: fact.url) { openURL(url) }
                }
                BigButton(title: "Save for later", tint: Theme.science, filled: false) {
                    let added = store.saveLink(url: fact.url, title: fact.title)
                    savedMessage = added ? "Saved for later." : "Already in your saved links."
                }
            }
        }
    }
}

// MARK: - Reflection

struct ReflectionPage: View {
    @Environment(AppStore.self) private var store
    var entry: FeedEntry
    var question: ReflectionQuestion
    var advance: () -> Void
    @State private var writing = false

    private var done: Bool { store.finished.contains(entry.id) }

    var body: some View {
        PageFrame(tint: Theme.reflection, label: "Question of the day", badge: question.theme) {
            VStack(spacing: 18) {
                Text(question.text)
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(done ? "Noted." : "Take ten seconds. Answer in your head, or write it down.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        } footer: {
            if !done {
                VStack(spacing: 10) {
                    BigButton(title: "Write an answer", tint: Theme.reflection) { writing = true }
                    Button("Not today") {
                        store.skipReflection(entry)
                        advance()
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .sheet(isPresented: $writing) {
            JournalEditor(mode: .answer(entry, question)) { advance() }
        }
    }
}

// MARK: - Old journal note

/// A journal entry written some time ago, shown again.
struct MemoryPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    var entry: ReflectionEntry
    @State private var editing = false

    /// The entry as it is now: it may have been edited since the feed was built.
    private var current: ReflectionEntry? { store.library.reflections.first { $0.id == entry.id } }

    private var age: String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        return formatter.localizedString(for: entry.date, relativeTo: Date())
    }

    var body: some View {
        let shown = current ?? entry
        PageFrame(tint: Theme.reflection, label: "From your journal", badge: shown.category) {
            VStack(alignment: .leading, spacing: 14) {
                Text("You wrote this \(age)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.reflection)
                if let heading = shown.isFreeNote ? shown.context : shown.questionText, !heading.isEmpty {
                    Text(heading).font(.footnote).foregroundStyle(.secondary)
                }
                ScrollView {
                    Text(current == nil ? "This note was deleted." : shown.answer)
                        .font(.system(size: 22, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 360)
                .scrollBounceBehavior(.basedOnSize)
                Text(shown.date.formatted(date: .long, time: .omitted))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } footer: {
            if current != nil {
                HStack(spacing: 10) {
                    BigButton(title: "Open the note", tint: Theme.reflection, filled: false) { editing = true }
                    if let address = shown.url, let url = URL(string: address) {
                        BigButton(title: "Open the link", tint: Theme.reflection, filled: false) { openURL(url) }
                    }
                }
            }
        }
        .sheet(isPresented: $editing) {
            if let current { JournalEditor(mode: .edit(current)) }
        }
    }
}

// MARK: - Saved link

struct SavedPage: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL
    var entry: FeedEntry
    var link: SavedLink
    var isCurrent: Bool
    var advance: () -> Void

    private var done: Bool { store.finished.contains(entry.id) }

    var body: some View {
        PageFrame(tint: Theme.saved, label: "Saved for later", badge: nil) {
            VStack(spacing: 14) {
                Image(systemName: "bookmark.fill").font(.system(size: 40)).foregroundStyle(Theme.saved)
                Text(link.displayTitle)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Text(URL(string: link.url)?.host ?? link.url)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if !link.note.isEmpty {
                    Text(link.note).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                Text("You saved this on \(link.addedAt.formatted(date: .abbreviated, time: .omitted)).")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        } footer: {
            if done {
                Text("Marked as read.").font(.footnote).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 10) {
                    BigButton(title: "Read it now", tint: Theme.saved) {
                        if let url = URL(string: link.url) { openURL(url) }
                    }
                    HStack(spacing: 10) {
                        BigButton(title: "Done with it", tint: Theme.saved, filled: false) {
                            store.markSavedDone(link, entry: entry)
                            advance()
                        }
                        BigButton(title: "Later", tint: Color.gray, filled: false) { advance() }
                    }
                }
            }
        }
        .onChange(of: isCurrent, initial: true) { _, current in
            if current { store.markSavedShown(link) }
        }
    }
}

// MARK: - End

struct EndPage: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        PageFrame(tint: Theme.done, label: "Bloomscroll", badge: nil) {
            VStack(spacing: 18) {
                Text("🎉").font(.system(size: 64))
                Text("That's it for now")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                Text("Nothing more to scroll. Put the phone down.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 12) {
                    stat("\(store.reviewsToday)", "cards today")
                    stat("\(store.streak)", store.streak == 1 ? "day streak" : "days streak")
                    stat("\(store.dueTomorrow)", "due tomorrow")
                }
                .padding(.top, 8)
            }
        } footer: {
            VStack(spacing: 10) {
                BigButton(title: "5 more new cards", tint: Theme.done, filled: false) {
                    store.composeFeed(extraNewCards: 5)
                }
                Button("Check again") { store.composeFeed() }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func stat(_ value: String, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.bold())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
    }
}
