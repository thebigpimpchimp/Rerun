import SwiftUI

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var results: [Channel] = []
    @State private var problem: String?

    private var query: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Your own channels match as you type. Twitch fills in the rest.
    private var matches: [Channel] {
        guard !query.isEmpty else { return [] }
        let mine = (model.library.subscriptions + model.library.following).filter {
            $0.name.localizedCaseInsensitiveContains(query) || $0.login.localizedCaseInsensitiveContains(query)
        }
        var seen = Set<String>()
        return (mine + results).filter { seen.insert($0.id).inserted }
    }

    var body: some View {
        ScrollView {
            if let problem, matches.isEmpty {
                Notice(title: "Couldn’t search", message: problem)
            } else {
                ChannelGrid(channels: matches)
                    .padding(.vertical, 40)
            }
        }
        .scrollClipDisabled()
        .searchable(text: $text, prompt: "Channels")
        .task(id: query) {
            guard !query.isEmpty else {
                results = []
                return
            }
            // Wait for a pause in typing.
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            do {
                results = try await model.api.search(query)
                problem = nil
            } catch {
                if !Task.isCancelled { problem = error.localizedDescription }
            }
        }
    }
}
