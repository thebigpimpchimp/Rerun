import XCTest
@testable import Rerun

final class AdProbeTests: XCTestCase {
    private struct Token: Decodable { let value: String; let signature: String }
    private struct Payload: Decodable { let streamPlaybackAccessToken: Token? }

    func testProbeAds() async throws {
        let api = TwitchAPI(token: nil)
        let channels = try await api.popular().prefix(8).map(\.login)
        let kinds: [(String, String)] = [
            ("web", "site"), ("web", "embed"), ("web", "popout"), ("web", "autoplay"), ("web", "picture-by-picture"),
            ("web", "frontpage"), ("web", "thunderdome"), ("ios", "site"), ("ios", "mobile_player"), ("android", "autoplay"),
            ("tv", "site"), ("tvos", "pulsar"), ("web", "pulsar"),
        ]
        for login in channels {
            await withTaskGroup(of: String.self) { group in
                for (platform, player) in kinds {
                    group.addTask { await Self.look(api, login, platform, player) }
                }
                for await line in group { print("LIVE \(line)") }
            }
        }
    }

    private static func look(_ api: TwitchAPI, _ login: String, _ platform: String, _ player: String) async -> String {
        let name = "\(login) \(platform)/\(player):"
        let query = """
            query T($login: String!, $platform: String!, $player: String!) {
              streamPlaybackAccessToken(channelName: $login, params: {platform: $platform, playerBackend: "mediaplayer", playerType: $player}) { value signature }
            }
            """
        do {
            let payload: Payload = try await api.fetch(query, ["login": login, "platform": platform, "player": player])
            guard let token = payload.streamPlaybackAccessToken else { return "\(name) no token" }
            let facts = (try? JSONSerialization.jsonObject(with: Data(token.value.utf8)) as? [String: Any]) ?? [:]
            let flags = ["hide_ads", "server_ads", "show_ads", "turbo"].map { "\($0)=\(facts[$0] ?? "-")" }.joined(separator: " ")
            var address = URLComponents(string: "https://usher.ttvnw.net/api/v2/channel/hls/\(login).m3u8")!
            address.queryItems = [
                .init(name: "platform", value: platform), .init(name: "p", value: "\(Int.random(in: 0..<999_999))"),
                .init(name: "allow_source", value: "true"), .init(name: "allow_audio_only", value: "true"),
                .init(name: "playlist_include_framerate", value: "true"), .init(name: "supported_codecs", value: "h264"),
                .init(name: "sig", value: token.signature), .init(name: "token", value: token.value),
            ]
            address.percentEncodedQuery = address.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            let (data, response) = try await URLSession.shared.data(from: address.url!)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return "\(name) refused \(String(decoding: data.prefix(120), as: UTF8.self)) \(flags)" }
            let qualities = MasterPlaylist.qualities(in: String(decoding: data, as: UTF8.self))
            guard let best = qualities.first else { return "\(name) empty" }
            let (body, _) = try await URLSession.shared.data(from: best.url)
            let text = String(decoding: body, as: UTF8.self)
            let ads = text.components(separatedBy: "stitched-ad").count - 1
            let titles = Set(text.split(separator: "\n").filter { $0.hasPrefix("#EXTINF") }.map { $0.split(separator: ",").dropFirst().joined().prefix(14) })
            let range = text.split(separator: "\n").first { $0.contains("stitched-ad") }.map { String($0.prefix(260)) } ?? ""
            return "\(name) \(ads > 0 ? "ADS" : "CLEAN") best \(best.name) of \(qualities.count), titles \(titles), \(flags) \(player == "site" && platform == "web" ? range : "")"
        } catch { return "\(name) \(error)" }
    }
}
