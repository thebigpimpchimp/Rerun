import AVKit
import Combine
import SwiftUI

/// Apple's own TV player, so the remote does what it does in every other app.
/// Added here: resume, a quality menu, skips that speed up, and chapters with a still every few minutes.
struct PlayerView: UIViewControllerRepresentable {
    let item: Playable
    let source: PlaybackSource
    let startAt: Double?
    let api: TwitchAPI
    let onProgress: (_ position: Double, _ length: Double) -> Void
    let onFinish: () -> Void
    let onFailure: (String) -> Void
    let onSwitch: (Playable) -> Void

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
    final class Coordinator: NSObject, AVPlayerViewControllerDelegate {
        private let settings: PlayerView
        private let player = AVPlayer()
        private weak var controller: AVPlayerViewController?

        private var details: [AVMetadataItem] = []
        private var chapterMarkers: [AVNavigationMarkersGroup] = []
        private var subscriptions = Set<AnyCancellable>()
        private var timeObserver: Any?
        private var extrasTask: Task<Void, Never>?

        private var source: PlaybackSource
        /// The name of the quality in use, or nil for automatic.
        private var qualityName: String?
        private var adTask: Task<Void, Never>?
        private var adNotice: UILabel?
        private var skips = SkipAccelerator()

        init(settings: PlayerView) {
            self.settings = settings
            source = settings.source
            qualityName = settings.source.qualities.first { $0.url == settings.source.best }?.name
            super.init()
        }

        private var video: Video? {
            if case .video(let video, _) = settings.item { video } else { nil }
        }

        func start(in controller: AVPlayerViewController) {
            self.controller = controller
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)

            details = Self.details(of: settings.item)
            controller.player = player
            controller.delegate = self
            controller.transportBarCustomMenuItems = [qualityMenu]
            open(currentURL, at: video == nil ? nil : settings.startAt ?? 0, playing: true)

            timeObserver = player.addPeriodicTimeObserver(
                forInterval: CMTime(seconds: 10, preferredTimescale: 1),
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportProgress() }
            }
            extrasTask = Task { [weak self] in await self?.addExtras() }
            if case .live(let channel) = settings.item, AdBlocker.isOn {
                adTask = Task { [weak self] in
                    while !Task.isCancelled {
                        await self?.dodgeAds(on: channel)
                        try? await Task.sleep(for: .seconds(3))
                    }
                }
            }
        }

        func stop() {
            extrasTask?.cancel()
            adTask?.cancel()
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

        // MARK: Skipping

        /// The player asks this before every skip and scrub.
        func playerViewController(
            _ playerViewController: AVPlayerViewController,
            timeToSeekAfterUserNavigatedFrom oldTime: CMTime,
            to targetTime: CMTime
        ) -> CMTime {
            guard let video, oldTime.isNumeric, targetTime.isNumeric,
                  let target = skips.target(from: oldTime.seconds, to: targetTime.seconds, now: ProcessInfo.processInfo.systemUptime)
            else { return targetTime }
            // Stop just short of the end, so a long skip doesn't finish the video for you.
            let length = progress?.length ?? video.length
            let end = max(targetTime.seconds, length - 5)
            // In a recording that's still growing, zero means "live".
            return CMTime(seconds: min(max(target, video.isRecording ? 1 : 0), end), preferredTimescale: 600)
        }

        // MARK: Ads

        /// Twitch adds a break to the playlist a few seconds before it plays, which is time
        /// to move to a copy without it. If every copy has the break, sit it out quietly.
        private func dodgeAds(on channel: Channel) async {
            guard let hasAds = try? await AdBlocker.hasAds(at: source.best), !Task.isCancelled else { return }
            guard hasAds else { return hideAd(false) }
            guard let other = try? await settings.api.liveSource(login: channel.login), !Task.isCancelled else { return hideAd(true) }
            let isClean = (try? await AdBlocker.hasAds(at: other.best)) == false
            guard !Task.isCancelled else { return }
            if isClean {
                source = other
                open(currentURL, at: nil, playing: player.timeControlStatus != .paused)
            }
            hideAd(!isClean)
        }

        private func hideAd(_ isHidden: Bool) {
            guard isHidden != (adNotice != nil) else { return }
            player.isMuted = isHidden
            adNotice?.removeFromSuperview()
            adNotice = nil
            guard isHidden, let overlay = controller?.contentOverlayView else { return }
            let label = UILabel(frame: overlay.bounds)
            label.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            label.backgroundColor = .black
            label.textColor = .lightGray
            label.textAlignment = .center
            label.font = .preferredFont(forTextStyle: .headline)
            label.text = "Ad break. Back in a moment."
            overlay.addSubview(label)
            adNotice = label
        }

        // MARK: Quality

        private var currentURL: URL {
            guard let qualityName else { return source.automatic }
            return source.qualities.first { $0.name == qualityName }?.url ?? source.best
        }

        private var qualityMenu: UIMenu {
            let choices = source.qualities.map { quality in
                UIAction(title: quality.name, state: quality.name == qualityName ? .on : .off) { [weak self] _ in self?.choose(quality) }
            }
            let automatic = UIAction(title: "Automatic", state: qualityName == nil ? .on : .off) { [weak self] _ in
                self?.choose(nil)
            }
            return UIMenu(
                title: "Quality",
                image: UIImage(systemName: "slider.horizontal.3"),
                options: .singleSelection,
                children: choices + [automatic]
            )
        }

        private func choose(_ quality: Quality?) {
            let position = video == nil ? nil : player.currentTime().seconds
            qualityName = quality?.name
            open(currentURL, at: position, playing: player.timeControlStatus != .paused)
        }

        // MARK: Extras

        /// Chapters and stills arrive after playback starts, so they never hold it up.
        private func addExtras() async {
            await addArtwork()
            await addSwitch()
            guard let video, let extras = try? await settings.api.extras(videoID: video.id), !Task.isCancelled else { return }

            let markers = await Self.markers(for: extras, length: video.length)
            guard markers.count > 1, !Task.isCancelled else { return }
            chapterMarkers = [AVNavigationMarkersGroup(title: nil, timedNavigationMarkers: markers)]
            player.currentItem?.navigationMarkerGroups = chapterMarkers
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

        /// A marker wherever the game changes, and regular ones in between to jump through.
        private static func markers(for extras: VideoExtras, length: Double) async -> [AVTimedMetadataGroup] {
            var marks = extras.chapters.count > 1 ? extras.chapters : []
            // Every ten minutes, or further apart if that would make more than about 60.
            let step = max(600, (length / 60 / 300).rounded(.up) * 300)
            for time in stride(from: 0, to: length - step / 2, by: step)
            where !marks.contains(where: { abs($0.start - time) < step / 2 }) {
                marks.append(Chapter(title: time.asClock, start: time))
            }
            marks.sort { $0.start < $1.start }

            var groups: [AVTimedMetadataGroup] = []
            for (index, mark) in marks.enumerated() {
                let end = index + 1 < marks.count ? marks[index + 1].start : max(length, mark.start + 1)
                var items = [metadata(.commonIdentifierTitle, mark.title)]
                // Just after the mark, so a game change shows the new game.
                if let frame = extras.storyboard?.frames.first(where: { $0.time >= min(mark.start + 60, end) }),
                   let still = await ImageStore.still(frame)?.jpegData(compressionQuality: 0.8) {
                    items.append(artwork(still))
                }
                if Task.isCancelled { return [] }
                groups.append(AVTimedMetadataGroup(items: items, timeRange: CMTimeRange(
                    start: CMTime(seconds: mark.start, preferredTimescale: 600),
                    end: CMTime(seconds: end, preferredTimescale: 600)
                )))
            }
            return groups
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
