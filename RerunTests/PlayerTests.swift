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
        PlayerView.isMuted = false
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

    private func watch(_ label: String, _ player: AVPlayer, seconds: Int = 24) async throws {
        for _ in 0..<(seconds / 6) {
            try await Task.sleep(for: .seconds(6))
            let item = player.currentItem
            print("VIDEO \(label): at \(player.currentTime().seconds) rate \(player.rate) control \(player.timeControlStatus.rawValue) \(player.reasonForWaitingToPlay?.rawValue ?? "-") status \(item?.status.rawValue ?? -1) likely \(item?.isPlaybackLikelyToKeepUp ?? false) buffered \(item?.loadedTimeRanges.map { "\($0.timeRangeValue.start.seconds)+\($0.timeRangeValue.duration.seconds)" } ?? []) errors \(item?.errorLog()?.events.map { "\($0.errorStatusCode) \($0.errorComment ?? "")" } ?? [])")
        }
    }

    func testProbeAppMuted() async throws {
        PlayerView.isMuted = true
        let player = try await appPlayer(finishedVideo(), startAt: nil)
        try await watch("app muted", player)
    }

    func testProbeAppWithSound() async throws {
        let player = try await appPlayer(finishedVideo(), startAt: nil)
        try await watch("app sound", player)
    }

    func testProbePlain() async throws {
        let source = try await api.videoSource(id: finishedVideo().id)
        for muted in [true, false] {
            let player = AVPlayer(url: source.automatic)
            player.isMuted = muted
            let controller = AVPlayerViewController()
            controller.player = player
            try show(controller)
            player.play()
            try await watch("plain Apple player, \(muted ? "muted" : "sound")", player)
            player.pause()
        }
    }
}
