import SwiftUI
import BloomscrollCore

@main
struct BloomscrollApp: App {
    @State private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .tint(Theme.flashcard)
                .onOpenURL { store.handle($0) }
                .task { await store.refreshNews() }
                .onChange(of: scenePhase) { _, phase in
                    switch phase {
                    case .active:
                        store.importShared()
                        store.refreshFeedIfNeeded()
                        Task { await store.refreshNews() }
                    case .background, .inactive:
                        store.saveNow()
                    @unknown default:
                        break
                    }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppStore.self) private var store
    @State private var tab = Debug.tab
    @State private var debugScreen = Debug.screen

    var body: some View {
        TabView(selection: $tab) {
            FeedView()
                .tabItem { Label("Feed", systemImage: "rectangle.stack.fill") }
                .tag(0)
            LibraryView()
                .tabItem { Label("Library", systemImage: "books.vertical.fill") }
                .tag(1)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape.fill") }
                .tag(2)
        }
        .onChange(of: tab) { _, newTab in
            Speaker.shared.stop()
            if newTab == 0 { store.refreshFeedIfNeeded() }
        }
        .sheet(isPresented: .constant(debugScreen != nil)) {
            // "note-2" opens the third journal entry, to check how a note shows its card.
            if let screen = debugScreen, screen.hasPrefix("note-"),
               let index = Int(screen.dropFirst(5)), store.library.reflections.indices.contains(index) {
                JournalEditor(mode: .edit(store.library.reflections[index]))
            } else {
                NavigationStack {
                    if debugScreen == "habits-settings" { HabitsSettingsView() } else { HabitsView() }
                }
            }
        }
        .alert("Saved data", isPresented: .constant(store.loadError != nil)) {
            Button("OK") { store.loadError = nil }
        } message: {
            Text(store.loadError ?? "")
        }
    }
}
