import Foundation
import Observation

/// Videos you've put aside, most recently added first. Kept on this Apple TV.
@MainActor
@Observable
final class WatchLater {
    private(set) var videos: [Video]
    private let storageKey = "watch-later"
    /// tvOS gives each app very little permanent storage, so the oldest drop off.
    private let limit = 100

    init() {
        let data = UserDefaults.standard.data(forKey: storageKey) ?? Data()
        videos = (try? JSONDecoder().decode([Video].self, from: data)) ?? []
    }

    func contains(_ video: Video) -> Bool {
        videos.contains { $0.id == video.id }
    }

    func add(_ video: Video) {
        guard !contains(video) else { return }
        videos = Array(([video] + videos).prefix(limit))
        save()
    }

    func remove(_ video: Video) {
        guard contains(video) else { return }
        videos.removeAll { $0.id == video.id }
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(videos), forKey: storageKey)
    }
}
