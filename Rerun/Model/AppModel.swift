import Foundation
import Observation

/// Something to put on the big screen.
enum Playable: Identifiable, Hashable {
    case video(Video, fromStart: Bool)
    case live(Channel)

    var id: String {
        switch self {
        case .video(let video, _): "video-\(video.id)"
        case .live(let channel): "live-\(channel.id)"
        }
    }

    var channel: Channel {
        switch self {
        case .video(let video, _): video.channel
        case .live(let channel): channel
        }
    }

    var title: String {
        switch self {
        case .video(let video, _): video.title
        case .live(let channel): channel.stream?.title ?? channel.name
        }
    }

    var artworkURL: URL? {
        switch self {
        case .video(let video, _): video.thumbnailURL(width: 1920, height: 1080)
        case .live(let channel): channel.stream?.previewURL(width: 1920, height: 1080)
        }
    }
}

@MainActor
@Observable
final class AppModel {
    private(set) var api: TwitchAPI
    private(set) var account: Channel?
    let library = Library()
    let history = WatchHistory()
    let watchLater = WatchLater()

    var nowPlaying: Playable?
    var isSigningIn = false

    private static let accountKey = "account"

    init() {
        let token = Keychain.read()
        api = TwitchAPI(token: token)
        if token != nil, let data = UserDefaults.standard.data(forKey: Self.accountKey) {
            account = try? JSONDecoder().decode(Channel.self, from: data)
        }
    }

    var isSignedIn: Bool { api.token != nil }

    func play(_ video: Video, fromStart: Bool = false) {
        nowPlaying = .video(video, fromStart: fromStart)
    }

    func watchLive(_ channel: Channel) {
        nowPlaying = .live(channel)
    }

    /// Marks a video watched, which also takes it off Watch Later.
    func markWatched(_ video: Video) {
        history.markFinished(video)
        watchLater.remove(video)
    }

    func refresh() async {
        do {
            try await library.refresh(using: api)
            history.merge(library.recentlyWatched)
        } catch {
            // Twitch ended the session, so the token is no use any more.
            forgetAccount()
        }
    }

    func refreshIfStale() async {
        if library.isStale { await refresh() }
    }

    func finishSignIn(token: String) async throws {
        let api = TwitchAPI(token: token)
        guard let viewer = try await api.viewer() else {
            throw TwitchError.message("Twitch approved the code but didn’t say who you are. Try once more.")
        }
        Keychain.save(token)
        UserDefaults.standard.set(try? JSONEncoder().encode(viewer), forKey: Self.accountKey)
        self.api = api
        account = viewer
        library.reset()
    }

    func signOut() {
        if let token = api.token {
            Task { await TwitchSignIn.revoke(token) }
        }
        forgetAccount()
    }

    private func forgetAccount() {
        Keychain.save(nil)
        UserDefaults.standard.removeObject(forKey: Self.accountKey)
        api = TwitchAPI(token: nil)
        account = nil
        library.reset()
    }
}
