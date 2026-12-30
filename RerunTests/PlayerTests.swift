import AVKit
import SwiftUI
import XCTest
@testable import Rerun

/// Puts the app's own player on screen and checks that it plays.
@MainActor
final class PlayerTests: XCTestCase {
    private let api = TwitchAPI(token: nil)
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    private func show(_ controller: UIViewController) throws {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert
        window.rootViewController = controller
        window.makeKeyAndVisible()
        self.window = window
    }

    private func finishedVideo() async throws -> Video {
        let page = try await api.videos(login: "gamesdonequick", kinds: [.broadcast, .highlight], sort: .newest, after: nil)
        return try XCTUnwrap(page.videos.first { $0.length > 7200 && !$0.isRecording })
    }

    private func appPlayer(_ video: Video, startAt: Double?) async throws -> AVPlayer {
        let source = try await api.videoSource(id: video.id)
        let host = UIHostingController(rootView: PlayerView(
            item: .video(video, fromStart: false), source: source, startAt: startAt, api: api,
            onProgress: { _, _ in }, onFinish: {}, onFailure: { print("VIDEO failure: \($0)") }, onSwitch: { _ in }
        ).ignoresSafeArea())
        try show(host)
        try await Task.sleep(for: .seconds(1))
        func find(_ controller: UIViewController) -> AVPlayerViewController? {
            (controller as? AVPlayerViewController) ?? controller.children.lazy.compactMap(find).first
        }
        return try XCTUnwrap(find(host)?.player)
    }

    /// Sound over a black screen looks like playing to every other test, so count the frames.
    func testTheAppsPlayerShowsAPicture() async throws {
        let player = try await appPlayer(finishedVideo(), startAt: nil)
        let item = try XCTUnwrap(player.currentItem)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
        item.add(output)
        var frames = 0
        let start = Date.now
        while frames < 50, start.timeIntervalSinceNow > -60 {
            try await Task.sleep(for: .milliseconds(100))
            let now = item.currentTime()
            if output.hasNewPixelBuffer(forItemTime: now), output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) != nil { frames += 1 }
        }
        print("VIDEO the app's player showed \(frames) new frames by \(player.currentTime().seconds.asClock)")
        XCTAssertEqual(frames, 50, "Playing at \(player.currentTime().seconds.asClock) without a picture")
    }

    /// Starts the app's player on a copy with a real ad break in it.
    func testTheAppsPlayerLeavesAnAdBreak() async throws {
        for channel in try await api.popular() {
            guard let source = try? await api.liveSource(login: channel.login, copy: .website),
                  try await AdBlocker.hasAds(at: source.best) else { continue }
            let host = UIHostingController(rootView: PlayerView(
                item: .live(channel), source: source, startAt: nil, api: api,
                onProgress: { _, _ in }, onFinish: {}, onFailure: { print("VIDEO failure: \($0)") }, onSwitch: { _ in }
            ).ignoresSafeArea())
            try show(host)
            let start = Date.now
            var url = source.best
            while url == source.best, start.timeIntervalSinceNow > -25 {
                try await Task.sleep(for: .milliseconds(250))
                func find(_ controller: UIViewController) -> AVPlayerViewController? {
                    (controller as? AVPlayerViewController) ?? controller.children.lazy.compactMap(find).first
                }
                url = (find(host)?.player?.currentItem?.asset as? AVURLAsset)?.url ?? url
            }
            print("VIDEO left an ad break on \(channel.login) after \(-start.timeIntervalSinceNow)s")
            XCTAssertNotEqual(url, source.best, "Still on the copy with ads")
            let stillHasAds = try await AdBlocker.hasAds(at: url)
            XCTAssertFalse(stillHasAds)
            return
        }
        throw XCTSkip("No ads to dodge right now")
    }

    func testTheAppsPlayerResumesAndKeepsPlaying() async throws {
        let player = try await appPlayer(finishedVideo(), startAt: 3600)
        let start = Date.now
        while player.currentTime().seconds < 3605 {
            guard start.timeIntervalSinceNow > -60 else {
                return XCTFail("Stuck at \(player.currentTime().seconds.asClock), \(player.currentItem?.error?.localizedDescription ?? "no error")")
            }
            try await Task.sleep(for: .milliseconds(500))
        }
        XCTAssertEqual(player.currentTime().seconds, 3605, accuracy: 5, "It should resume where it was asked to")
        XCTAssertEqual(player.timeControlStatus, .playing)
        print("VIDEO the app's player resumed at 1:00:00 and reached \(player.currentTime().seconds.asClock)")
    }
}
