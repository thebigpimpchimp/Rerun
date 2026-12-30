import SwiftUI

/// Gets a video or stream ready, then hands over to the player.
struct PlayerScreen: View {
    private enum Phase {
        case loading
        case ready(PlaybackSource, startAt: Double?)
        case failed(String)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase

    @State private var item: Playable
    @State private var phase = Phase.loading
    @State private var attempt = 0
    @State private var lastRetry = Date.distantPast
    @State private var leftApp: Date?

    init(opening item: Playable) {
        _item = State(initialValue: item)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            switch phase {
            case .loading:
                loading
            case .ready(let source, let startAt):
                PlayerView(
                    item: item,
                    source: source,
                    startAt: startAt,
                    api: model.api,
                    onProgress: record,
                    onFinish: finish,
                    onFailure: retryOrFail,
                    onSwitch: open
                )
                .id("\(item.id)-\(attempt)")
                .ignoresSafeArea()
            case .failed(let message):
                failure(message)
            }
        }
        .task(id: "\(item.id)-\(attempt)") { await load() }
        .onChange(of: scenePhase) { _, phase in returnToLive(phase) }
    }

    private var loading: some View {
        ZStack {
            Backdrop(url: item.artworkURL, isCovered: true)
            VStack(spacing: 40) {
                ProgressView()
                Text(item.title)
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 1100)
            }
        }
    }

    private func failure(_ message: String) -> some View {
        VStack(spacing: 32) {
            Text(item.title)
                .font(.title3)
                .bold()
                .lineLimit(2)
                .multilineTextAlignment(.center)
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 28) {
                Button("Try Again") {
                    phase = .loading
                    attempt += 1
                }
                Button("Close") { dismiss() }
            }
            .padding(.top, 20)
        }
        .frame(maxWidth: 1000, maxHeight: .infinity)
    }

    private func load() async {
        do {
            let source = switch item {
            case .video(let video, _): try await model.api.videoSource(id: video.id)
            case .live(let channel): try await model.api.liveSource(login: channel.login)
            }
            if !Task.isCancelled { phase = .ready(source, startAt: startPosition()) }
        } catch {
            if !Task.isCancelled { phase = .failed(error.localizedDescription) }
        }
    }

    private func startPosition() -> Double? {
        guard case .video(let video, let fromStart) = item, !fromStart else { return nil }
        model.history.merge([video])
        // A few seconds of overlap helps you pick up the thread.
        return model.history.resumePosition(for: video).map { max(0, $0 - 5) }
    }

    private func record(position: Double, length: Double) {
        guard case .video(let video, _) = item else { return }
        model.history.record(video, position: position, length: length)
        if model.history.isFinished(video) { model.watchLater.remove(video) }
    }

    private func finish() {
        if case .video(let video, _) = item { model.markWatched(video) }
        dismiss()
    }

    private func open(_ other: Playable) {
        phase = .loading
        item = other
    }

    /// Links to a stream expire, so one failure usually only needs a fresh link.
    private func retryOrFail(_ message: String) {
        guard lastRetry.timeIntervalSinceNow < -60 else {
            phase = .failed("Playback stopped. \(message)")
            return
        }
        lastRetry = .now
        if case .video(let video, true) = item { item = .video(video, fromStart: false) }
        phase = .loading
        attempt += 1
    }

    /// Coming back to a live stream after a while should show what's happening now.
    private func returnToLive(_ scene: ScenePhase) {
        guard case .live = item else { return }
        if scene == .background {
            leftApp = .now
        } else if scene == .active, let left = leftApp {
            leftApp = nil
            if left.timeIntervalSinceNow < -30 {
                phase = .loading
                attempt += 1
            }
        }
    }
}
