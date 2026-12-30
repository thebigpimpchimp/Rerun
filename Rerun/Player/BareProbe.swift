#if DEBUG
import AVKit
import SwiftUI

/// Apple's player with nothing added, as a control.
struct BareProbe: View {
    let kind: String
    @State private var player: AVPlayer?

    var body: some View {
        ZStack {
            Color.black
            if let player { Bare(player: player) }
        }
        .ignoresSafeArea()
        .task {
            var url = URL(string: "https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8")!
            if kind.hasPrefix("twitch") {
                let api = TwitchAPI(token: nil)
                guard let page = try? await api.videos(login: "gamesdonequick", kinds: [.broadcast], sort: .newest, after: nil),
                      let video = page.videos.first(where: { !$0.isRecording }),
                      let source = try? await api.videoSource(id: video.id) else { return }
                url = source.automatic
            }
            let player = AVPlayer(url: url)
            player.isMuted = kind.hasSuffix("muted")
            self.player = player
            player.play()
            StateLog.follow(player)
        }
    }

    private struct Bare: UIViewControllerRepresentable {
        let player: AVPlayer
        func makeUIViewController(context: Context) -> AVPlayerViewController {
            let controller = AVPlayerViewController()
            controller.player = player
            return controller
        }
        func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    }
}

/// Writes what the player is doing to a file the walkthrough can read.
@MainActor
enum StateLog {
    static func follow(_ player: AVPlayer) {
        guard let path = ProcessInfo.processInfo.environment["RERUN_STATE_FILE"] else { return }
        let start = Date.now
        Task { [weak player] in
            var lines = ""
            while let player {
                let item = player.currentItem
                lines += String(format: "%.0fs: at %.1f status %d control %d buffered %.0f | ", -start.timeIntervalSinceNow, player.currentTime().seconds, item?.status.rawValue ?? -1, player.timeControlStatus.rawValue, item?.loadedTimeRanges.first?.timeRangeValue.duration.seconds ?? 0)
                try? lines.write(toFile: path, atomically: true, encoding: .utf8)
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }
}
#endif
