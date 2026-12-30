import Foundation
import Observation

/// Remembers where you stopped in each video.
@MainActor
@Observable
final class WatchHistory {
    struct Entry: Codable {
        var video: Video
        var position: Double
        var updated: Date
        var isFinished: Bool
    }

    private var entries: [String: Entry]
    private let storageKey = "watch-history"
    /// tvOS gives each app very little permanent storage, so older entries drop off.
    private let limit = 150

    init() {
        let data = UserDefaults.standard.data(forKey: storageKey) ?? Data()
        entries = (try? JSONDecoder().decode([String: Entry].self, from: data)) ?? [:]
    }

    /// Videos you started and didn't finish, most recent first.
    var unfinished: [Video] {
        entries.values
            .filter { !$0.isFinished }
            .sorted { $0.updated > $1.updated }
            .map(\.video)
    }

    /// How far through a video you are, from 0 to 1, or nil if you haven't started it.
    func progress(of video: Video) -> Double? {
        guard let entry = entries[video.id] else { return nil }
        if entry.isFinished { return 1 }
        let length = max(video.length, entry.video.length)
        return length > 0 ? min(1, entry.position / length) : nil
    }

    func isFinished(_ video: Video) -> Bool {
        entries[video.id]?.isFinished ?? false
    }

    func resumePosition(for video: Video) -> Double? {
        guard let entry = entries[video.id], !entry.isFinished else { return nil }
        return entry.position
    }

    func record(_ video: Video, position: Double, length: Double) {
        // Opening something by accident shouldn't put it in Continue Watching.
        guard position > 30 || entries[video.id] != nil else { return }
        var video = video
        if length > video.length { video = video.withLength(length) }
        let isFinished = !video.isRecording && length > 0 && length - position < min(120, length * 0.05)
        entries[video.id] = Entry(video: video, position: position, updated: .now, isFinished: isFinished)
        save()
    }

    func markFinished(_ video: Video) {
        entries[video.id] = Entry(video: video, position: video.length, updated: .now, isFinished: true)
        save()
    }

    func forget(_ video: Video) {
        entries[video.id] = nil
        save()
    }

    func forgetAll() {
        entries = [:]
        save()
    }

    /// Brings in positions from Twitch when they're newer than what's stored here.
    func merge(_ videos: [Video]) {
        for video in videos {
            guard let position = video.twitchPosition, position > 30 else { continue }
            let date = video.twitchPositionDate ?? .distantPast
            if let entry = entries[video.id], entry.updated >= date { continue }
            let isFinished = video.length > 0 && video.length - position < min(120, video.length * 0.05)
            entries[video.id] = Entry(video: video, position: position, updated: date, isFinished: isFinished)
        }
        save()
    }

    private func save() {
        if entries.count > limit {
            let kept = entries.sorted { $0.value.updated > $1.value.updated }.prefix(limit)
            entries = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: storageKey)
    }
}

private extension Video {
    func withLength(_ length: Double) -> Video {
        Video(
            id: id, title: title, kind: kind, length: length, date: date, game: game, views: views,
            thumbnailTemplate: thumbnailTemplate, channel: channel, isRecording: isRecording
        )
    }
}
