import Observation
import SwiftUI

/// Loads a channel's library a page at a time, all the way back to its first video.
@MainActor
@Observable
final class VideoList {
    enum Filter: String, CaseIterable, Identifiable {
        case broadcasts = "Past Broadcasts"
        case highlights = "Highlights"
        case uploads = "Uploads"

        var id: Self { self }

        var kinds: [Video.Kind] {
            switch self {
            case .broadcasts: [.broadcast]
            case .highlights: [.highlight]
            case .uploads: [.upload, .pastPremiere]
            }
        }
    }

    struct Request: Hashable {
        var filter = Filter.broadcasts
        var sort = TwitchAPI.Sort.newest
    }

    private(set) var videos: [Video] = []
    private(set) var total: Int?
    private(set) var isLoading = true
    private(set) var problem: String?

    private var request = Request()
    private var cursor: String?

    func start(_ request: Request, login: String, api: TwitchAPI) async {
        self.request = request
        videos = []
        total = nil
        cursor = nil
        await load(login: login, api: api)
    }

    /// Fetches the next page once you're within a couple of rows of the end.
    func loadMore(near video: Video, login: String, api: TwitchAPI) async {
        guard cursor != nil, !isLoading, videos.suffix(12).contains(video) else { return }
        await load(login: login, api: api)
    }

    /// Picks up from the page that failed.
    func retry(login: String, api: TwitchAPI) async {
        await load(login: login, api: api)
    }

    private func load(login: String, api: TwitchAPI) async {
        let request = request
        isLoading = true
        problem = nil
        do {
            let page = try await api.videos(login: login, kinds: request.filter.kinds, sort: request.sort, after: cursor)
            guard request == self.request, !Task.isCancelled else { return }
            let known = Set(videos.map(\.id))
            videos += page.videos.filter { !known.contains($0.id) }
            cursor = page.nextCursor
            total = page.total ?? total
        } catch {
            guard request == self.request, !Task.isCancelled else { return }
            problem = error.localizedDescription
        }
        isLoading = false
    }
}

struct ChannelView: View {
    let channel: Channel

    @Environment(AppModel.self) private var model
    @State private var page: TwitchAPI.ChannelPage?
    @State private var list = VideoList()
    @State private var request = VideoList.Request()

    private var current: Channel { page?.channel ?? channel }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 48) {
                header
                    .focusSection()
                controls
                    .focusSection()
                videos
            }
            .padding(.top, 90) // Clears the sidebar's label in the corner.
            .padding(.bottom, 40)
        }
        .scrollClipDisabled()
        .background {
            Backdrop(url: page?.bannerURL ?? channel.avatarURL, isCovered: true)
        }
        .task {
            page = try? await model.api.channelPage(login: channel.login)
        }
        .task(id: request) {
            await list.start(request, login: channel.login, api: model.api)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 40) {
            Avatar(channel: current, size: 170)
            VStack(alignment: .leading, spacing: 10) {
                Text(current.name)
                    .font(.title2)
                    .bold()
                Text(facts)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if let about = page?.about, !about.isEmpty {
                    Text(about)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: 900, alignment: .leading)
                }
            }
            Spacer(minLength: 0)
            if let stream = current.stream {
                Button {
                    model.watchLive(current)
                } label: {
                    HStack(spacing: 18) {
                        LiveBadge()
                        Text("Watch Live")
                        Text(stream.viewers.asCount)
                            .foregroundStyle(.secondary)
                    }
                }
                .otherButtonStyle()
            }
        }
    }

    private var facts: String {
        let tier = channel.tierLabel ?? current.tierLabel
        return [tier, page?.followers.map { "\($0.asCount) followers" }]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var controls: some View {
        HStack(spacing: 32) {
            Picker("Show", selection: $request.filter) {
                ForEach(VideoList.Filter.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 900)

            Spacer(minLength: 0)

            if let total = list.total {
                Text("\(total) videos")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Menu {
                Picker("Sort", selection: $request.sort) {
                    ForEach(TwitchAPI.Sort.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                Label(request.sort.label, systemImage: "arrow.up.arrow.down")
            }
        }
    }

    @ViewBuilder
    private var videos: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 40, alignment: .top), count: 4), spacing: 48) {
            ForEach(list.videos) { video in
                VideoCard(video: video, showsChannel: false)
                    .onAppear {
                        Task { await list.loadMore(near: video, login: channel.login, api: model.api) }
                    }
            }
        }
        if list.isLoading {
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, 60)
        } else if let problem = list.problem {
            Notice(title: "Couldn’t load these videos", message: problem, buttonTitle: "Try Again") {
                Task { await list.retry(login: channel.login, api: model.api) }
            }
        } else if list.videos.isEmpty {
            Notice(title: "Nothing here", message: emptyMessage)
        }
    }

    private var emptyMessage: String {
        switch request.filter {
        case .broadcasts: "\(current.name) doesn’t have any past broadcasts on Twitch right now. Highlights and uploads may have more."
        case .highlights: "\(current.name) hasn’t made any highlights."
        case .uploads: "\(current.name) hasn’t uploaded any videos."
        }
    }
}
