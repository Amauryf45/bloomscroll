import SwiftUI
import UIKit
import UniformTypeIdentifiers
import BloomscrollCore

/// What is being shared and what the user adds to it.
@MainActor
final class ShareModel: ObservableObject {
    @Published var url = ""
    @Published var title = ""
    @Published var note = ""
    @Published var category: String?
    @Published var tagText = ""
    @Published var error: String?
    let categories = SharedState.load().journalCategories
}

/// The screen shown when "Bloomscroll" is picked in another app's share sheet. It writes the
/// link and the note to a waiting line; the app turns it into a journal note the next time it opens.
final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        let form = ShareForm(model: model, cancel: { [weak self] in self?.cancel() }, save: { [weak self] in self?.save() })
        let host = UIHostingController(rootView: form)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        readInput()
    }

    private func readInput() {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        for item in items {
            if let text = item.attributedContentText?.string, !text.isEmpty { receive(text: text) }
            for provider in item.attachments ?? [] {
                if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { [weak self] value, _ in
                        let address = (value as? URL)?.absoluteString ?? (value as? String)
                        guard let address else { return }
                        Task { @MainActor in self?.model.url = address }
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                    provider.loadItem(forTypeIdentifier: UTType.plainText.identifier, options: nil) { [weak self] value, _ in
                        guard let text = value as? String else { return }
                        Task { @MainActor in self?.receive(text: text) }
                    }
                }
            }
        }
    }

    /// Some apps share a sentence with the link inside it.
    private func receive(text: String) {
        if model.url.isEmpty, let address = SharedItem.firstURL(in: text) { model.url = address }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if model.title.isEmpty, cleaned != model.url { model.title = String(cleaned.prefix(300)) }
    }

    private func save() {
        let tags = ReflectionEntry.parseTags(model.tagText)
        let item = SharedItem(url: model.url, title: model.title, note: model.note,
                              category: model.category, tags: tags, date: Date())
        guard let inbox = SharedInbox.standard else {
            model.error = "Bloomscroll could not be reached. Open the app once, then try again."
            return
        }
        do {
            try inbox.add(item)
            extensionContext?.completeRequest(returningItems: nil)
        } catch {
            model.error = "Could not save: \(error.localizedDescription)"
        }
    }

    private func cancel() {
        extensionContext?.cancelRequest(withError: CocoaError(.userCancelled))
    }
}

struct ShareForm: View {
    @ObservedObject var model: ShareModel
    var cancel: () -> Void
    var save: () -> Void
    @FocusState private var noteFocused: Bool

    private var canSave: Bool {
        !(model.url + model.title + model.note).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !model.url.isEmpty {
                        Label(URL(string: model.url)?.host ?? model.url, systemImage: "link")
                    }
                    if !model.title.isEmpty {
                        Text(model.title).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                    }
                    if model.url.isEmpty && model.title.isEmpty {
                        Text("Nothing to save was found.").foregroundStyle(.secondary)
                    }
                }
                Section {
                    TextEditor(text: $model.note)
                        .frame(minHeight: 110)
                        .focused($noteFocused)
                } header: {
                    Text("Your note")
                } footer: {
                    Text("Optional. Why you keep it, or what to do with it.")
                }
                Section {
                    Picker("Category", selection: $model.category) {
                        Text("None").tag(String?.none)
                        ForEach(model.categories, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    TextField("Tags, separated by commas", text: $model.tagText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text(model.error ?? "It becomes a note in your Bloomscroll journal the next time you open the app.")
                }
            }
            .navigationTitle("Save to Bloomscroll")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Cancel", action: cancel) }
                ToolbarItem(placement: .topBarTrailing) { Button("Save", action: save).disabled(!canSave) }
            }
            .onAppear { noteFocused = true }
        }
    }
}
