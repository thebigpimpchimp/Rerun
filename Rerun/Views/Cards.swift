import SwiftUI

/// A titled row of cards that scrolls sideways.
struct Shelf<Item: Identifiable, Card: View>: View {
    let title: String
    let items: [Item]
    var columns = 4
    @ViewBuilder let card: (Item) -> Card

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(title)
                .font(.headline)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: 40) {
                    ForEach(items) { item in
                        card(item)
                            .containerRelativeFrame(.horizontal, count: columns, spacing: 40)
                    }
                }
            }
            .scrollClipDisabled()
            .scrollIndicators(.hidden)
        }
        .focusSection()
    }
}

struct VideoCard: View {
    let video: Video
    var showsChannel = true

    @Environment(AppModel.self) private var model
    @Environment(\.openChannel) private var openChannel

    var body: some View {
        Button {
            model.play(video)
        } label: {
            VStack(alignment: .leading, spacing: 22) {
                artwork
                    .hoverEffect(.highlight)
                CardText(caption: caption, title: video.title)
            }
        }
        .buttonStyle(.borderless)
        .contextMenu {
            Button("Play From the Beginning", systemImage: "arrow.counterclockwise") {
                model.play(video, fromStart: true)
            }
            if model.watchLater.contains(video) {
                Button("Remove From Watch Later", systemImage: "bookmark.slash") { model.watchLater.remove(video) }
            } else {
                Button("Add to Watch Later", systemImage: "bookmark") { model.watchLater.add(video) }
            }
            if showsChannel {
                Button("Go to \(video.channel.name)", systemImage: "person.crop.circle") {
                    openChannel(video.channel)
                }
            }
            if model.history.isFinished(video) {
                Button("Mark as Unwatched", systemImage: "eye.slash") { model.history.forget(video) }
            } else {
                Button("Mark as Watched", systemImage: "checkmark") { model.markWatched(video) }
            }
            if model.history.resumePosition(for: video) != nil {
                Button("Remove From Continue Watching", systemImage: "xmark") { model.history.forget(video) }
            }
        }
    }

    private var caption: String {
        let when = video.isRecording ? "Live now, from the start" : video.date?.asAge
        return [showsChannel ? video.channel.name : video.game, when]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var artwork: some View {
        RemoteImage(url: video.thumbnailURL(width: 640, height: 360), maxPixels: 640)
            .aspectRatio(16 / 9, contentMode: .fit)
            .overlay(alignment: .bottom) {
                HStack(spacing: 14) {
                    let progress = model.history.progress(of: video)
                    if let progress, progress < 1 {
                        ProgressLine(value: progress)
                    } else {
                        Spacer()
                    }
                    Badge(text: badge(progress: progress), symbol: progress == 1 ? "checkmark" : nil)
                }
                .padding(14)
            }
            .clipShape(.rect(cornerRadius: 18))
    }

    private func badge(progress: Double?) -> String {
        guard let progress, progress < 1 else { return video.length.asLength }
        return "\((video.length * (1 - progress)).asLength) left"
    }
}

struct LiveCard: View {
    let channel: Channel

    @Environment(AppModel.self) private var model
    @Environment(\.openChannel) private var openChannel

    var body: some View {
        Button {
            model.watchLive(channel)
        } label: {
            VStack(alignment: .leading, spacing: 22) {
                RemoteImage(url: channel.stream?.previewURL(width: 640, height: 360), maxPixels: 640)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .overlay(alignment: .bottom) {
                        HStack {
                            LiveBadge()
                            Spacer()
                            if let viewers = channel.stream?.viewers {
                                Badge(text: viewers.asCount, symbol: "eye")
                            }
                        }
                        .padding(14)
                    }
                    .clipShape(.rect(cornerRadius: 18))
                    .hoverEffect(.highlight)
                CardText(
                    caption: [channel.name, channel.stream?.game].compactMap { $0 }.joined(separator: " · "),
                    title: channel.stream?.title ?? ""
                )
            }
        }
        .buttonStyle(.borderless)
        .contextMenu {
            Button("Go to \(channel.name)", systemImage: "person.crop.circle") { openChannel(channel) }
        }
    }
}

struct ChannelCard: View {
    let channel: Channel

    @Environment(\.openChannel) private var openChannel

    var body: some View {
        Button {
            openChannel(channel)
        } label: {
            VStack(spacing: 22) {
                RemoteImage(url: channel.avatarURL, maxPixels: 300)
                    .aspectRatio(1, contentMode: .fit)
                    .clipShape(Circle())
                    .hoverEffect(.highlight)
                    .overlay(alignment: .bottom) {
                        if channel.stream != nil { LiveBadge().offset(y: 10) }
                    }
                Text(channel.name)
                    .font(.caption)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.borderless)
    }
}

private struct CardText: View {
    let caption: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(title)
                .font(.caption)
                .lineLimit(2, reservesSpace: true)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct Badge: View {
    let text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 8) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(.system(size: 20, weight: .semibold))
        .monospacedDigit()
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .background(.black.opacity(0.62), in: Capsule())
        .foregroundStyle(.white)
    }
}

struct LiveBadge: View {
    var body: some View {
        Text("LIVE")
            .font(.system(size: 20, weight: .bold))
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color.live, in: Capsule())
            .foregroundStyle(.white)
    }
}

struct ProgressLine: View {
    let value: Double

    var body: some View {
        GeometryReader { space in
            Capsule()
                .fill(.white.opacity(0.35))
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(.white)
                        .frame(width: max(8, space.size.width * value))
                }
        }
        .frame(height: 8)
        .accessibilityLabel("\(Int(value * 100)) percent watched")
    }
}

extension Color {
    static let live = Color(red: 0.91, green: 0.15, blue: 0.2)
}

/// What a page shows when there's nothing to put on it.
struct Notice: View {
    let title: String
    let message: String
    var buttonTitle: String?
    var action: () -> Void = {}

    var body: some View {
        VStack(spacing: 24) {
            Text(title)
                .font(.title3)
                .bold()
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 900)
            if let buttonTitle {
                Button(buttonTitle, action: action)
                    .otherButtonStyle()
                    .padding(.top, 16)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 80)
    }
}
