import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var isBelowFold = false
    @State private var heroHeight: CGFloat = 700

    private var library: Library { model.library }

    /// The video you're part-way through, or else the newest one from a channel you pay for.
    private var featured: Playable? {
        if let video = model.history.unfinished.first
            ?? library.subscriptionVideos.first
            ?? library.followedVideos.first {
            return .video(video, fromStart: false)
        }
        return library.popular.first.map(Playable.live)
    }

    var body: some View {
        Group {
            if !library.hasLoaded, featured == nil {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let problem = library.problem, featured == nil {
                Notice(title: "Couldn’t reach Twitch", message: problem, buttonTitle: "Try Again") {
                    Task { await model.refresh() }
                }
                .frame(maxHeight: .infinity)
            } else {
                page
            }
        }
        .background {
            Backdrop(url: featured?.artworkURL, isCovered: isBelowFold)
        }
    }

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 52) {
                Group {
                    if let featured { Hero(item: featured, isCovered: isBelowFold) } else { Color.clear }
                }
                .containerRelativeFrame(.vertical, alignment: .bottomLeading) { length, _ in length * 0.7 }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heroHeight = $0 }
                .onScrollVisibilityChange(threshold: 0.4) { isVisible in
                    withAnimation(.easeInOut(duration: 0.35)) { isBelowFold = !isVisible }
                }
                .focusSection()

                shelves
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(FoldSnapping(isAboveFold: !isBelowFold, foldHeight: heroHeight))
        .scrollClipDisabled()
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var shelves: some View {
        let unfinished = model.history.unfinished
        if !unfinished.isEmpty {
            Shelf(title: "Continue Watching", items: Array(unfinished.prefix(20))) { VideoCard(video: $0) }
        }
        if !model.watchLater.videos.isEmpty {
            Shelf(title: "Watch Later", items: model.watchLater.videos) { VideoCard(video: $0) }
        }
        if !library.live.isEmpty {
            Shelf(title: "Live Now", items: library.live) { LiveCard(channel: $0) }
        }
        if !library.subscriptionVideos.isEmpty {
            Shelf(title: "New From Your Subscriptions", items: Array(library.subscriptionVideos.prefix(40))) {
                VideoCard(video: $0)
            }
        }
        if !library.subscriptions.isEmpty {
            Shelf(title: "Your Subscriptions", items: library.subscriptions, columns: 8) { ChannelCard(channel: $0) }
        }
        if !library.followedVideos.isEmpty {
            Shelf(title: "New From Channels You Follow", items: library.followedVideos) { VideoCard(video: $0) }
        }
        if !model.isSignedIn, !library.popular.isEmpty {
            Shelf(title: "Popular Right Now", items: library.popular) { LiveCard(channel: $0) }
        }
    }
}

/// The big item at the top of Home.
private struct Hero: View {
    let item: Playable
    /// Hides the words once the page has scrolled past them. The buttons stay, to go back up to.
    let isCovered: Bool

    @Environment(AppModel.self) private var model
    @Environment(\.openChannel) private var openChannel

    var body: some View {
        VStack(alignment: .leading, spacing: 32) {
            words
                .shadow(color: .black.opacity(0.35), radius: 12)
                .opacity(isCovered ? 0 : 1)
            buttons
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 18) {
                Avatar(channel: item.channel, size: 56)
                Text(item.channel.name)
                    .font(.headline)
                if case .live = item { LiveBadge() }
            }
            Text(item.title)
                .font(.title2)
                .bold()
                .lineLimit(2)
                .frame(maxWidth: 1150, alignment: .leading)
            Text(details)
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }

    private var details: String {
        let parts: [String?] = switch item {
        case .video(let video, _):
            [video.date?.asAge, timeLeft(in: video) ?? video.length.asLength, video.game]
        case .live(let channel):
            [channel.stream?.game, channel.stream.map { "\($0.viewers.asCount) watching" }]
        }
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    private func timeLeft(in video: Video) -> String? {
        guard let position = model.history.resumePosition(for: video), video.length > position else { return nil }
        return "\((video.length - position).asLength) left"
    }

    private var buttons: some View {
        HStack(spacing: 28) {
            switch item {
            case .video(let video, _):
                let isStarted = model.history.resumePosition(for: video) != nil
                Button(isStarted ? "Resume" : "Play", systemImage: "play.fill") { model.play(video) }
                    .mainButtonStyle()
                if isStarted {
                    Button("Start Over", systemImage: "arrow.counterclockwise") { model.play(video, fromStart: true) }
                        .otherButtonStyle()
                }
            case .live(let channel):
                Button("Watch Live", systemImage: "play.fill") { model.watchLive(channel) }
                    .mainButtonStyle()
            }
            if model.isSignedIn || Library.isDemo {
                Button("All Videos", systemImage: "square.grid.2x2") { openChannel(item.channel) }
                    .otherButtonStyle()
            } else {
                Button("Sign In", systemImage: "person.crop.circle") { model.isSigningIn = true }
                    .otherButtonStyle()
            }
        }
    }
}

/// Rests the page either on the hero or on the shelves, never half-way between.
private struct FoldSnapping: ScrollTargetBehavior {
    let isAboveFold: Bool
    let foldHeight: CGFloat

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        let top = target.rect.minY
        if isAboveFold, top < foldHeight * 0.3 { return }
        if !isAboveFold, top > foldHeight { return }
        if isAboveFold || top > foldHeight * 0.7 {
            target.rect.origin.y = foldHeight
        } else {
            target.rect.origin.y = 0
        }
    }
}
