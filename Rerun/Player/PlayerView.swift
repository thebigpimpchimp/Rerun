import AVKit
import Combine
import SwiftUI

/// Apple's own TV player, so the remote does what it does in every other app.
/// Added here: resume, a quality menu, chapters, and a strip of stills to jump through.
struct PlayerView: UIViewControllerRepresentable {
    let item: Playable
    let source: PlaybackSource
    let startAt: Double?
    let api: TwitchAPI
    let onProgress: (_ position: Double, _ length: Double) -> Void
    let onFinish: () -> Void
    let onFailure: (String) -> Void
    let onSwitch: (Playable) -> Void

    #if DEBUG
    /// Test machines have no sound output, so the tests can ask for silence.
    @MainActor static var isMuted = ProcessInfo.processInfo.environment["RERUN_MUTED"] != nil
    @MainActor static let probe = ProcessInfo.processInfo.environment["RERUN_PROBE"] ?? ""
    #endif

    func makeCoordinator() -> Coordinator { Coordinator(settings: self) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        context.coordinator.start(in: controller)
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}

    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator {
        private let settings: PlayerView
        private let player = AVPlayer()
        private weak var controller: AVPlayerViewController?

        private var details: [AVMetadataItem] = []
        private var chapterMarkers: [AVNavigationMarkersGroup] = []
        private var subscriptions = Set<AnyCancellable>()
        private var timeObserver: Any?
        private var extrasTask: Task<Void, Never>?

        init(settings: PlayerView) {
            self.settings = settings
        }

        private var video: Video? {
            if case .video(let video, _) = settings.item { video } else { nil }
        }

        func start(in controller: AVPlayerViewController) {
            self.controller = controller
            #if DEBUG
            if !PlayerView.probe.contains("a") {
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            }
            #else
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
            #endif

            details = Self.details(of: settings.item)
            #if DEBUG
            player.isMuted = PlayerView.isMuted
            #endif
            #if DEBUG
            if !PlayerView.probe.contains("c") { controller.player = player }
            #else
            controller.player = player
            #endif
            controller.transportBarCustomMenuItems = [qualityMenu]
            open(settings.source.automatic, at: video == nil ? nil : settings.startAt ?? 0, playing: true)
            #if DEBUG
            if PlayerView.probe.contains("c") { controller.player = player }
            reportState()
            #endif

            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 10, preferredTimescale: 1),
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportProgress() }
            }
            extrasTask = Task { [weak self] in await self?.addExtras() }
        }

        func stop() {
            extrasTask?.cancel()
            subscriptions.removeAll()
            if let timeObserver { player.removeTimeObserver(timeObserver) }
            timeObserver = nil
            player.pause()
            if let progress {
                // SwiftUI is mid-update here, so save on the next turn.
                let save = settings.onProgress
                Task { @MainActor in save(progress.position, progress.length) }
            }
            player.replaceCurrentItem(with: nil)
        }

        #if DEBUG
        /// Lets the walkthrough see whether the video is really moving.
        private func reportState() {
            guard let path = ProcessInfo.processInfo.environment["RERUN_STATE_FILE"] else { return }
            Task { [weak self] in
                while let self, !Task.isCancelled {
                    let state = "\(player.currentTime().seconds) status \(player.currentItem?.status.rawValue ?? -1) control \(player.timeControlStatus.rawValue)"
                    try? state.write(toFile: path, atomically: true, encoding: .utf8)
                    try? await Task.sleep(for: .milliseconds(500))
                }
            }
        }
        #endif

        // MARK: Playing

        private func open(_ url: URL, at position: Double?, playing: Bool) {
            subscriptions.removeAll()

            let item = AVPlayerItem(url: url)
            item.externalMetadata = details
            item.navigationMarkerGroups = chapterMarkers

            var isReady = false
            item.publisher(for: \.status)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] status in
                    guard let self else { return }
                    if status == .failed {
                        settings.onFailure(player.currentItem?.error?.localizedDescription ?? "")
                    } else if status == .readyToPlay, !isReady {
                        isReady = true
                        if let position, abs(player.currentTime().seconds - position) > 2 { seek(to: position) }
                        if playing { player.play() }
                    }
                }
                .store(in: &subscriptions)

            NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime, object: item)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.settings.onFinish() }
                .store(in: &subscriptions)

            NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime, object: item)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] note in
                    self?.reportProgress()
                    let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error
                    self?.settings.onFailure(error?.localizedDescription ?? "")
                }
                .store(in: &subscriptions)

            player.replaceCurrentItem(with: item)
            #if DEBUG
            if PlayerView.probe.contains("p"), playing { player.play() }
            #endif
        }

        private func seek(to position: Double) {
            // In a recording that's still growing, AVPlayer takes zero to mean "live".
            let position = video?.isRecording == true ? max(position, 1) : position
            player.seek(
                to: CMTime(seconds: position, preferredTimescale: 600),
                toleranceBefore: .zero,
                toleranceAfter: CMTime(seconds: 1, preferredTimescale: 600)
            )
        }

        private var progress: (position: Double, length: Double)? {
            guard let video, let item = player.currentItem, item.status == .readyToPlay else { return nil }
            let position = item.currentTime().seconds
            guard position.isFinite else { return nil }
            return (position, item.duration.isNumeric ? item.duration.seconds : max(video.length, position))
        }

        private func reportProgress() {
            guard let progress else { return }
            settings.onProgress(progress.position, progress.length)
        }

        // MARK: Quality

        private var qualityMenu: UIMenu {
            let automatic = UIAction(title: "Automatic", state: .on) { [weak self] _ in self?.choose(nil) }
            let choices = settings.source.qualities.map { quality in
                UIAction(title: quality.name) { [weak self] _ in self?.choose(quality) }
            }
            return UIMenu(
                title: "Quality",
                image: UIImage(systemName: "slider.horizontal.3"),
                options: .singleSelection,
                children: [automatic] + choices
            )
        }

        private func choose(_ quality: Quality?) {
            let position = video == nil ? nil : player.currentTime().seconds
            open(quality?.url ?? settings.source.automatic, at: position, playing: player.timeControlStatus != .paused)
        }

        // MARK: Extras

        /// Chapters and stills arrive after playback starts, so they never hold it up.
        private func addExtras() async {
            #if DEBUG
            if PlayerView.probe.contains("d") {
                while player.currentItem?.status != .readyToPlay {
                    try? await Task.sleep(for: .milliseconds(200))
                    if Task.isCancelled { return }
                }
            }
            #endif
            await addArtwork()
            await addSwitch()
            guard let video, let extras = try? await settings.api.extras(videoID: video.id), !Task.isCancelled else { return }

            if let storyboard = extras.storyboard, let controller {
                let panel = UIHostingController(rootView: TimelinePanel(
                    frames: storyboard.overview(limit: 90),
                    chapters: extras.chapters,
                    currentTime: { [weak player] in player?.currentTime().seconds ?? 0 },
                    onSelect: { [weak self] in
                        self?.seek(to: $0)
                        self?.player.play()
                    }
                ))
                panel.title = "Timeline"
                panel.view.backgroundColor = .clear
                panel.preferredContentSize = CGSize(width: 0, height: 270)
                controller.customInfoViewControllers = [panel]
            }

            if extras.chapters.count > 1 {
                let markers = await Self.markers(for: extras, length: video.length)
                if Task.isCancelled { return }
                chapterMarkers = [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: markers)]
                player.currentItem?.navigationMarkerGroups = chapterMarkers
            }
        }

        private func addArtwork() async {
            guard let url = settings.item.artworkURL,
                  let image = await ImageStore.image(at: url, maxPixels: 1280)?.jpegData(compressionQuality: 0.8),
                  !Task.isCancelled else { return }
            details.append(Self.artwork(image))
            player.currentItem?.externalMetadata = details
        }

        /// While a channel is live, its recording has the whole stream so far.
        /// This adds a button to hop between the two.
        private func addSwitch() async {
            switch settings.item {
            case .live(let channel):
                let page = try? await settings.api.videos(login: channel.login, kinds: [.broadcast], sort: .newest, after: nil)
                guard let recording = page?.videos.first(where: \.isRecording), !Task.isCancelled else { return }
                controller?.transportBarCustomMenuItems.append(UIAction(
                    title: "Watch From the Start",
                    image: UIImage(systemName: "backward.end")
                ) { [weak self] _ in
                    self?.settings.onSwitch(.video(recording, fromStart: true))
                })
            case .video(let video, _) where video.isRecording:
                controller?.transportBarCustomMenuItems.append(UIAction(
                    title: "Go Live",
                    image: UIImage(systemName: "dot.radiowaves.left.and.right")
                ) { [weak self] _ in
                    self?.settings.onSwitch(.live(video.channel))
                })
            case .video:
                break
            }
        }

        private static func markers(for extras: VideoExtras, length: Double) async -> [AVTimedMetadataGroup] {
            var markers: [AVTimedMetadataGroup] = []
            for (index, chapter) in extras.chapters.enumerated() {
                let end = index + 1 < extras.chapters.count ? extras.chapters[index + 1].start : max(length, chapter.start + 1)
                var items = [metadata(.commonIdentifierTitle, chapter.title)]
                // A minute in, the still shows the game rather than the changeover.
                if let frame = extras.storyboard?.frames.first(where: { $0.time >= min(chapter.start + 60, end) }),
                   let still = await ImageStore.still(frame)?.jpegData(compressionQuality: 0.8) {
                    items.append(artwork(still))
                }
                markers.append(AVTimedMetadataGroup(items: items, timeRange: CMTimeRange(
                    start: CMTime(seconds: chapter.start, preferredTimescale: 600),
                    end: CMTime(seconds: end, preferredTimescale: 600)
                )))
            }
            return markers
        }

        // MARK: Descriptions for the Info panel

        private static func details(of item: Playable) -> [AVMetadataItem] {
            let subtitle: String
            let description: String
            switch item {
            case .video(let video, _):
                subtitle = [video.channel.name, video.date?.asAge].compactMap { $0 }.joined(separator: " · ")
                description = [video.game, video.views.map { "\($0.asCount) views" }].compactMap { $0 }.joined(separator: " · ")
            case .live(let channel):
                subtitle = channel.name
                description = channel.stream?.game ?? ""
            }
            return [
                metadata(.commonIdentifierTitle, item.title),
                metadata(.iTunesMetadataTrackSubTitle, subtitle),
                metadata(.commonIdentifierDescription, description),
            ]
        }

        private static func metadata(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.extendedLanguageTag = "und"
            return item
        }

        private static func artwork(_ jpeg: Data) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = .commonIdentifierArtwork
            item.value = jpeg as NSData
            item.dataType = kCMMetadataBaseDataType_JPEG as String
            item.extendedLanguageTag = "und"
            return item
        }
    }
}
