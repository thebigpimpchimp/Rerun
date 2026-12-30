import Foundation

enum TwitchError: LocalizedError, Equatable {
    case signedOut
    case offline
    case subscribersOnly
    case protected
    case notAvailable
    case message(String)

    var errorDescription: String? {
        switch self {
        case .signedOut: "Twitch signed this Apple TV out. Sign in again from Account."
        case .offline: "This channel isn’t live right now."
        case .subscribersOnly: "This one is for subscribers of the channel."
        case .protected: "Twitch has copy protection on this one, so it only plays in the official app."
        case .notAvailable: "Twitch doesn’t have this video any more."
        case .message(let text): text
        }
    }
}

/// The API behind twitch.tv. The public developer API has no way to play video, so the app
/// uses the same one as the website and the TV apps. Without a token it sees what a
/// signed-out visitor sees.
struct TwitchAPI {
    enum ClientID {
        /// Twitch's own TV app. A code approved on a phone gives a token for this one.
        static let tv = "ue6666qo983tsx6so1t0vnawi233wa"
        /// The twitch.tv website, for browsing signed out.
        static let web = "kimne78kx3ncx6brgo4mv6wki5h1ko"
    }

    var token: String?

    private struct Reply<Payload: Decodable>: Decodable {
        struct Problem: Decodable {
            let message: String?
        }

        let data: Payload?
        let errors: [Problem]?
    }

    static let urlSession: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 15
        return URLSession(configuration: configuration)
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            // Some of Twitch's timestamps have fractions of a second and some don't.
            let raw = try decoder.singleValueContainer().decode(String.self)
            let whole = raw.replacingOccurrences(of: "\\.\\d+", with: "", options: .regularExpression)
            return try Date(whole, strategy: .iso8601)
        }
        return decoder
    }()

    func fetch<Payload: Decodable>(_ query: String, _ variables: [String: Any?] = [:]) async throws -> Payload {
        var request = URLRequest(url: URL(string: "https://gql.twitch.tv/gql")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(token == nil ? ClientID.web : ClientID.tv, forHTTPHeaderField: "Client-ID")
        if let token { request.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "query": query,
            "variables": variables.compactMapValues { $0 },
        ])

        let (data, response) = try await Self.urlSession.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401, token != nil { throw TwitchError.signedOut }

        let reply = try? Self.decoder.decode(Reply<Payload>.self, from: data)
        if let payload = reply?.data { return payload }
        if let problem = reply?.errors?.first?.message {
            throw TwitchError.message("Twitch said: \(problem)")
        }
        throw TwitchError.message("Twitch sent something unexpected (\(status)). Try again in a moment.")
    }

    // MARK: You

    func viewer() async throws -> Channel? {
        struct Payload: Decodable { let currentUser: ChannelNode? }
        let payload: Payload = try await fetch(Queries.viewer)
        return payload.currentUser?.channel()
    }

    func subscriptions() async throws -> [Channel] {
        struct Benefit: Decodable {
            let tier: String?
            let user: ChannelNode?
        }
        struct Viewer: Decodable { let subscriptionBenefits: Connection<Benefit>? }
        struct Payload: Decodable { let currentUser: Viewer? }

        var channels: [Channel] = []
        var cursor: String?
        repeat {
            let payload: Payload = try await fetch(Queries.subscriptions, ["after": cursor])
            let page = payload.currentUser?.subscriptionBenefits
            channels += page?.nodes.compactMap { $0.user?.channel(tier: $0.tier ?? "1000") } ?? []
            cursor = page?.nextCursor
        } while cursor != nil && channels.count < 1000
        return channels
    }

    func following() async throws -> [Channel] {
        struct Viewer: Decodable { let follows: Connection<ChannelNode>? }
        struct Payload: Decodable { let currentUser: Viewer? }

        var channels: [Channel] = []
        var cursor: String?
        repeat {
            let payload: Payload = try await fetch(Queries.following, ["after": cursor])
            let page = payload.currentUser?.follows
            channels += page?.nodes.compactMap { $0.channel() } ?? []
            cursor = page?.nextCursor
        } while cursor != nil && channels.count < 2000
        return channels
    }

    func liveFollows() async throws -> [Channel] {
        struct Viewer: Decodable { let followedLiveUsers: Connection<ChannelNode>? }
        struct Payload: Decodable { let currentUser: Viewer? }
        let payload: Payload = try await fetch(Queries.liveFollows)
        return payload.currentUser?.followedLiveUsers?.nodes.compactMap { $0.channel() } ?? []
    }

    func followedVideos() async throws -> [Video] {
        struct Viewer: Decodable { let followedVideos: Connection<VideoNode>? }
        struct Payload: Decodable { let currentUser: Viewer? }
        let payload: Payload = try await fetch(Queries.followedVideos)
        return payload.currentUser?.followedVideos?.nodes.compactMap(\.video) ?? []
    }

    func recentlyWatched() async throws -> [Video] {
        struct Viewer: Decodable { let viewedVideos: Connection<VideoNode>? }
        struct Payload: Decodable { let currentUser: Viewer? }
        let payload: Payload = try await fetch(Queries.recentlyWatched)
        return payload.currentUser?.viewedVideos?.nodes.compactMap(\.video) ?? []
    }

    // MARK: Channels

    /// The newest broadcasts across these channels, most recent first.
    func latestVideos(from channels: [Channel], each: Int) async throws -> [Video] {
        struct User: Decodable { let videos: Connection<VideoNode>? }
        struct Payload: Decodable { let users: [User?]? }

        var videos: [Video] = []
        for start in stride(from: 0, to: channels.count, by: 20) {
            let ids = channels[start..<min(start + 20, channels.count)].map(\.id)
            let payload: Payload = try await fetch(Queries.latestVideos, ["ids": ids, "first": each])
            videos += (payload.users ?? []).flatMap { $0?.videos?.nodes.compactMap(\.video) ?? [] }
        }
        return videos.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    struct ChannelPage {
        let channel: Channel
        let about: String?
        let bannerURL: URL?
        let followers: Int?
    }

    func channelPage(login: String) async throws -> ChannelPage {
        struct Payload: Decodable { let user: ChannelNode? }
        let payload: Payload = try await fetch(Queries.channel, ["login": login])
        guard let node = payload.user, let channel = node.channel() else {
            throw TwitchError.message("Twitch can’t find this channel.")
        }
        return ChannelPage(
            channel: channel,
            about: node.description,
            bannerURL: node.bannerImageURL.flatMap { URL(string: $0) },
            followers: node.followers?.totalCount
        )
    }

    struct VideoPage {
        let videos: [Video]
        let nextCursor: String?
        let total: Int?
    }

    enum Sort: String, CaseIterable, Identifiable {
        case newest = "TIME"
        case oldest = "TIME_ASC"
        case mostViewed = "VIEWS"

        var id: Self { self }

        var label: String {
            switch self {
            case .newest: "Newest First"
            case .oldest: "Oldest First"
            case .mostViewed: "Most Viewed"
            }
        }
    }

    /// One page of a channel's library. Following `nextCursor` reaches the very first video.
    func videos(login: String, kinds: [Video.Kind], sort: Sort, after cursor: String?) async throws -> VideoPage {
        struct User: Decodable { let videos: Connection<VideoNode>? }
        struct Payload: Decodable { let user: User? }
        let payload: Payload = try await fetch(Queries.channelVideos, [
            "login": login,
            "types": kinds.map(\.rawValue),
            "sort": sort.rawValue,
            "after": cursor,
        ])
        let page = payload.user?.videos
        return VideoPage(
            videos: page?.nodes.compactMap(\.video) ?? [],
            nextCursor: page?.nextCursor,
            total: page?.totalCount
        )
    }

    func search(_ text: String) async throws -> [Channel] {
        struct Payload: Decodable { let searchUsers: Connection<ChannelNode>? }
        let payload: Payload = try await fetch(Queries.search, ["text": text])
        return payload.searchUsers?.nodes.compactMap { $0.channel() } ?? []
    }

    func popular() async throws -> [Channel] {
        struct Stream: Decodable { let broadcaster: ChannelNode? }
        struct Payload: Decodable { let streams: Connection<Stream>? }
        let payload: Payload = try await fetch(Queries.popular)
        return payload.streams?.nodes.compactMap { $0.broadcaster?.channel() } ?? []
    }

    func channels(logins: [String]) async throws -> [Channel] {
        struct Payload: Decodable { let users: [ChannelNode?]? }
        let payload: Payload = try await fetch(Queries.channelsByLogin, ["logins": logins])
        return (payload.users ?? []).compactMap { $0?.channel() }
    }
}
