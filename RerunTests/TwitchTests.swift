import AVFoundation
import XCTest
@testable import Rerun

/// Talks to the real Twitch, signed out, to check that nothing the app relies on has changed.
final class TwitchTests: XCTestCase {
    private let api = TwitchAPI(token: nil)

    /// Twitch checks field names before anything else, so this covers the signed-in queries too.
    func testTwitchStillUnderstandsEveryQuery() async throws {
        let queries: [(String, String, [String: Any])] = [
            ("viewer", Queries.viewer, [:]),
            ("subscriptions", Queries.subscriptions, [:]),
            ("following", Queries.following, [:]),
            ("liveFollows", Queries.liveFollows, [:]),
            ("followedVideos", Queries.followedVideos, [:]),
            ("recentlyWatched", Queries.recentlyWatched, [:]),
            ("latestVideos", Queries.latestVideos, ["ids": ["22510310"], "first": 2]),
            ("channel", Queries.channel, ["login": "gamesdonequick"]),
            ("channelVideos", Queries.channelVideos, ["login": "gamesdonequick", "types": ["ARCHIVE"], "sort": "TIME"]),
            ("videoExtras", Queries.videoExtras, ["id": "1"]),
            ("search", Queries.search, ["text": "games"]),
            ("popular", Queries.popular, [:]),
            ("channelsByLogin", Queries.channelsByLogin, ["logins": ["gamesdonequick"]]),
            ("liveToken", Queries.liveToken, ["login": "gamesdonequick", "platform": "ios", "player": "site"]),
            ("videoToken", Queries.videoToken, ["id": "1", "platform": "ios", "player": "site"]),
        ]
        for (name, query, variables) in queries {
            var request = URLRequest(url: URL(string: "https://gql.twitch.tv/gql")!)
            request.httpMethod = "POST"
            request.setValue(TwitchAPI.clientID, forHTTPHeaderField: "Client-ID")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
            let (data, _) = try await URLSession.shared.data(for: request)
            let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            let problems = (reply["errors"] as? [[String: Any]] ?? []).compactMap { $0["message"] as? String }
            print("QUERY \(name): \(problems.isEmpty ? "ok" : problems.joined(separator: " | "))")
            XCTAssertNotNil(reply["data"], "\(name): \(problems)")
            XCTAssertTrue(problems.isEmpty, "\(name): \(problems)")
        }
    }

    func testSignInCodes() async throws {
        let code = try await TwitchSignIn.requestCode()
        print("SIGN-IN code of \(code.user_code.count) letters, expires in \(code.expires_in)s, poll every \(code.interval)s")
        XCTAssertFalse(code.user_code.isEmpty)
        XCTAssertGreaterThan(code.expires_in, 60)
    }

    func testAChannelsLibraryGoesAllTheWayBack() async throws {
        var cursor: String?
        var videos: [Video] = []
        var pages = 0
        repeat {
            let page = try await api.videos(login: "gamesdonequick", kinds: [.highlight, .upload, .broadcast], sort: .newest, after: cursor)
            videos += page.videos
            cursor = page.nextCursor
            pages += 1
            if pages == 1 { print("LIBRARY total \(page.total.map(String.init) ?? "unknown")") }
        } while cursor != nil && pages < 6

        let oldest = try await api.videos(login: "gamesdonequick", kinds: [.highlight, .upload, .broadcast], sort: .oldest, after: nil)
        print("LIBRARY \(videos.count) videos in \(pages) pages, back to \(videos.last?.date?.description ?? "?"); oldest \(oldest.videos.first?.date?.description ?? "?")")
        XCTAssertGreaterThan(videos.count, 100)
        XCTAssertEqual(Set(videos.map(\.id)).count, videos.count, "Pages overlap")
    }

    @MainActor
    func testAVideoPlaysAndJumpsWhereItsTold() async throws {
        let page = try await api.videos(login: "gamesdonequick", kinds: [.highlight, .upload, .broadcast], sort: .newest, after: nil)
        let video = try XCTUnwrap(page.videos.first { $0.length > 1800 && !$0.isRecording })
        let source = try await api.videoSource(id: video.id)
        print("VIDEO \(video.length.asLength), qualities \(source.qualities.map(\.name))")
        XCTAssertFalse(source.qualities.isEmpty)

        let extras = try await api.extras(videoID: video.id)
        print("VIDEO \(extras.chapters.count) chapters, \(extras.storyboard?.frames.count ?? 0) stills")
        if let frame = extras.storyboard?.frames.dropFirst(10).first {
            let still = await ImageStore.still(frame)
            XCTAssertNotNil(still, "Couldn't cut a still from its sheet")
        }

        let player = AVPlayer(url: source.automatic)
        player.isMuted = true
        player.play()
        try await waitUntil("playback starts") { player.currentTime().seconds > 3 }

        for target in [900.0, 910.0, 900.0, 1500.0] {
            await player.seek(
                to: CMTime(seconds: target, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600)
            )
            XCTAssertEqual(player.currentTime().seconds, target, accuracy: 1.5)
        }
        try await waitUntil("playback carries on") { player.currentTime().seconds > 1503 }
        print("VIDEO landed every jump and kept playing at \(player.currentTime().seconds.asClock)")

        let fixed = AVPlayer(url: try XCTUnwrap(source.qualities.first).url)
        fixed.isMuted = true
        fixed.play()
        try await waitUntil("a hand-picked quality plays") { fixed.currentTime().seconds > 2 }
    }

    @MainActor
    func testARecordingStillInProgressPlaysFromTheStart() async throws {
        for channel in try await api.popular() {
            let page = try await api.videos(login: channel.login, kinds: [.broadcast], sort: .newest, after: nil)
            guard let video = page.videos.first(where: \.isRecording), video.length > 1200 else { continue }
            // Some channels keep their recordings for subscribers.
            guard let source = try? await api.videoSource(id: video.id) else { continue }
            let player = AVPlayer(url: source.automatic)
            player.isMuted = true
            try await waitUntil("the recording is ready") { player.currentItem?.status == .readyToPlay }
            // Zero would jump to live, which is why the player asks for one second in.
            await player.seek(to: CMTime(seconds: 1, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .positiveInfinity)
            player.play()
            try await waitUntil("the recording plays") { player.timeControlStatus == .playing }
            print("VIDEO recording of \(video.length.asLength) started at \(player.currentTime().seconds.asClock)")
            XCTAssertLessThan(player.currentTime().seconds, 60)
            return
        }
        throw XCTSkip("Nobody popular is recording right now")
    }

    func testStreamsStartWithoutAds() async throws {
        for channel in try await api.popular().prefix(8) {
            guard let source = try? await api.liveSource(login: channel.login) else { continue }
            let hasAds = try await AdBlocker.hasAds(at: source.best)
            print("LIVE \(channel.login): \(hasAds ? "ads" : "no ads") at \(source.qualities.first?.name ?? "?")")
            XCTAssertFalse(hasAds, channel.login)
        }
    }

    @MainActor
    func testAStreamPlays() async throws {
        let channels = try await api.popular()
        for channel in channels.prefix(5) {
            guard let source = try? await api.liveSource(login: channel.login) else { continue }
            print("LIVE qualities \(source.qualities.map(\.name))")
            let player = AVPlayer(url: source.automatic)
            player.isMuted = true
            player.play()
            let start = Date.now
            while player.timeControlStatus != .playing, start.timeIntervalSinceNow > -30 {
                try await Task.sleep(for: .milliseconds(500))
            }
            XCTAssertEqual(player.timeControlStatus, .playing, player.currentItem?.error?.localizedDescription ?? "never started")
            return
        }
        XCTFail("None of the popular channels would play")
    }

    @MainActor
    private func waitUntil(_ what: String, timeout: Double = 60, _ condition: @MainActor () -> Bool) async throws {
        let start = Date.now
        while !condition() {
            if start.timeIntervalSinceNow < -timeout { return XCTFail("Timed out waiting until \(what)") }
            try await Task.sleep(for: .milliseconds(500))
        }
    }
}
