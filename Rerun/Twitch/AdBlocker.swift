import Foundation

/// Which of its own players Twitch thinks is asking. It splices ads into some and not others.
struct StreamCopy: Hashable {
    let platform: String
    let player: String

    static let website = StreamCopy(platform: "web", player: "site")
    static let others = [
        StreamCopy(platform: "ios", player: "site"),
        StreamCopy(platform: "web", player: "embed"),
        StreamCopy(platform: "tv", player: "site"),
        StreamCopy(platform: "web", player: "popout"),
    ]
}

/// Finds a copy of a stream without ads in it. Everything happens on this device: nothing
/// goes through anyone else's servers.
enum AdBlocker {
    static let settingKey = "blocks-ads"

    static var isOn: Bool { UserDefaults.standard.object(forKey: settingKey) as? Bool ?? true }

    static func cleanSource(
        for api: TwitchAPI,
        _ load: (TwitchAPI, StreamCopy) async throws -> PlaybackSource
    ) async throws -> PlaybackSource {
        guard isOn else { return try await load(api, .website) }

        var fallback: PlaybackSource?
        var problem: Error?
        // Signed in first, so subscriber-only videos still work. Then as a visitor.
        for api in api.token == nil ? [api] : [api, TwitchAPI(token: nil)] {
            for copy in StreamCopy.others + [.website] {
                try Task.checkCancellation()
                do {
                    let source = try await load(api, copy)
                    if try await !hasAds(at: source.best) { return source }
                    fallback = fallback ?? source
                } catch {
                    problem = problem ?? error
                }
            }
            // Twitch refused every copy, so asking as a visitor won't help either.
            if fallback == nil, let problem { throw problem }
        }
        guard let fallback else { throw problem ?? TwitchError.notAvailable }
        return fallback
    }

    static func hasAds(at playlist: URL) async throws -> Bool {
        let (data, _) = try await TwitchAPI.urlSession.data(from: playlist)
        return hasAds(in: String(decoding: data, as: UTF8.self))
    }

    /// Twitch labels each piece of a live stream "live" and each piece of an ad with the
    /// advertiser. The break's own marker can linger after the ad itself has gone.
    static func hasAds(in playlist: String) -> Bool {
        guard playlist.contains("stitched-ad") else { return false }
        return playlist.split(whereSeparator: \.isNewline).contains {
            $0.hasPrefix("#EXTINF:") && !$0.hasSuffix(",live")
        }
    }
}
