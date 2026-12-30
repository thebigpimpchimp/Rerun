import SwiftUI

struct ChannelGrid: View {
    let channels: [Channel]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 48, alignment: .top), count: 7), spacing: 56) {
            ForEach(channels) { ChannelCard(channel: $0) }
        }
    }
}

struct LibraryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let library = model.library
        let others = library.following.filter { channel in
            !library.subscriptions.contains { $0.id == channel.id }
        }

        ScrollView {
            VStack(alignment: .leading, spacing: 64) {
                watchLater
                if !library.subscriptions.isEmpty {
                    section("Subscriptions", library.subscriptions)
                }
                if !others.isEmpty {
                    section("Following", others)
                }
                if library.subscriptions.isEmpty, others.isEmpty {
                    empty
                }
            }
            .padding(.vertical, 40)
        }
        .scrollClipDisabled()
    }

    @ViewBuilder
    private var watchLater: some View {
        if model.watchLater.videos.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Watch Later")
                    .font(.headline)
                Text("Hold the centre button on any video and choose Add to Watch Later.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        } else {
            Shelf(title: "Watch Later", items: model.watchLater.videos) { VideoCard(video: $0) }
        }
    }

    private func section(_ title: String, _ channels: [Channel]) -> some View {
        VStack(alignment: .leading, spacing: 32) {
            Text(title)
                .font(.title3)
                .bold()
            ChannelGrid(channels: channels)
        }
    }

    @ViewBuilder
    private var empty: some View {
        if !model.isSignedIn {
            Notice(
                title: "Your channels go here",
                message: "Sign in to see who you subscribe to and follow.",
                buttonTitle: "Sign In"
            ) { model.isSigningIn = true }
        } else if let problem = model.library.problem {
            Notice(title: "Couldn’t reach Twitch", message: problem, buttonTitle: "Try Again") {
                Task { await model.refresh() }
            }
        } else if model.library.hasLoaded {
            Notice(title: "No channels yet", message: "Channels you follow on Twitch show up here.")
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }
}
