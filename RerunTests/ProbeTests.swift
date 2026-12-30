import AVFoundation
import XCTest
@testable import Rerun

final class ProbeTests: XCTestCase {
    func testPaging() async throws {
        for (label, client) in [("web", TwitchAPI.ClientID.web), ("tv", TwitchAPI.ClientID.tv)] {
            var cursor: String?
            for page in 1...3 {
                var request = URLRequest(url: URL(string: "https://gql.twitch.tv/gql")!)
                request.httpMethod = "POST"
                request.setValue(client, forHTTPHeaderField: "Client-ID")
                var variables: [String: Any] = ["login": "gamesdonequick", "types": ["ARCHIVE", "HIGHLIGHT"], "sort": "TIME"]
                if let cursor { variables["after"] = cursor }
                request.httpBody = try JSONSerialization.data(withJSONObject: ["query": Queries.channelVideos, "variables": variables])
                let (data, _) = try await URLSession.shared.data(for: request)
                let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
                let videos = ((reply["data"] as? [String: Any])?["user"] as? [String: Any])?["videos"] as? [String: Any]
                let edges = videos?["edges"] as? [[String: Any]] ?? []
                print("LIVE paging \(label) page \(page): \(edges.count) edges, errors \(reply["errors"] ?? "none")")
                cursor = edges.last?["cursor"] as? String
                if cursor == nil { break }
            }
        }
    }

    @MainActor
    func testRecording() async throws {
        let api = TwitchAPI(token: nil)
        var tried = 0
        for channel in try await api.popular() where tried < 2 {
            let page = try await api.videos(login: channel.login, kinds: [.broadcast], sort: .newest, after: nil)
            guard let video = page.videos.first(where: \.isRecording) else { continue }
            tried += 1
            let source = try await api.videoSource(id: video.id)
            print("LIVE recording \(video.length.asLength) \(source.qualities.map(\.name))")
            let (data, _) = try await URLSession.shared.data(from: try XCTUnwrap(source.qualities.first).url)
            let lines = String(decoding: data, as: UTF8.self).split(separator: "\n")
            print("LIVE playlist head \(lines.prefix(14).joined(separator: " ⏎ "))")
            print("LIVE playlist tail \(lines.suffix(6).joined(separator: " ⏎ ")), \(lines.count) lines")

            for (label, position) in [("no seek", nil), ("seek to 0", 0.0), ("seek to 60", 60.0), ("seek to 1800", 1800.0)] as [(String, Double?)] {
                let item = AVPlayerItem(url: source.automatic)
                let player = AVPlayer(playerItem: item)
                player.isMuted = true
                let start = Date.now
                while item.status == .unknown, start.timeIntervalSinceNow > -25 { try await Task.sleep(for: .milliseconds(200)) }
                let ready = -start.timeIntervalSinceNow
                if let position {
                    let landed = await player.seek(to: CMTime(seconds: position, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600))
                    print("LIVE \(label): seek finished \(landed) at \(player.currentTime().seconds)")
                }
                player.play()
                try await Task.sleep(for: .seconds(10))
                let ranges = item.seekableTimeRanges.map { "\($0.timeRangeValue.start.seconds)-\($0.timeRangeValue.end.seconds)" }
                let errors = item.errorLog()?.events.map { "\($0.errorStatusCode) \($0.errorComment ?? "")" } ?? []
                print("LIVE \(label): status \(item.status.rawValue) after \(ready)s, at \(player.currentTime().seconds), control \(player.timeControlStatus.rawValue) \(player.reasonForWaitingToPlay?.rawValue ?? ""), duration \(item.duration.seconds), seekable \(ranges), errors \(errors) \(item.error?.localizedDescription ?? "")")
            }
        }
    }
}
