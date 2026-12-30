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

    func testProbeOrder() async throws {
        PlayerView.isMuted = true
        let page = try await api.videos(login: "gamesdonequick", kinds: [.broadcast, .highlight], sort: .newest, after: nil)
        let videos = page.videos.filter { $0.length > 3600 && !$0.isRecording }
        for round in 0..<5 {
            for (playsAtOnce, waits) in [(false, false), (true, false), (false, true), (true, true)] {
                PlayerView.probePlaysAtOnce = playsAtOnce
                PlayerView.probeWaitsToDecorate = waits
                ImageStore.forgetAll()
                let player = try await appPlayer(videos[round % videos.count], startAt: nil)
                try await Task.sleep(for: .seconds(9))
                let item = player.currentItem
                print("VIDEO round \(round) \(playsAtOnce ? "play at once" : "play when ready"), \(waits ? "decorate when ready" : "decorate at once"): \(player.currentTime().seconds > 3 ? "OK" : "STUCK") at \(player.currentTime().seconds) status \(item?.status.rawValue ?? -1) control \(player.timeControlStatus.rawValue)")
                window?.isHidden = true
                window?.rootViewController = nil
                window = nil
                try await Task.sleep(for: .seconds(1))
            }
        }
    }
}
