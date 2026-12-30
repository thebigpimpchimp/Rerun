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
