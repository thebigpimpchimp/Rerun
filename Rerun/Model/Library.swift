import Foundation
import Observation

/// The channels and videos that belong to you.
@MainActor
@Observable
final class Library {
    private(set) var subscriptions: [Channel] = []
    /// Everyone you follow, including channels you subscribe to.
    private(set) var following: [Channel] = []
    private(set) var live: [Channel] = []
    /// The newest broadcasts from channels you subscribe to.
    private(set) var subscriptionVideos: [Video] = []
    /// The newest broadcasts from everyone else you follow.
    private(set) var followedVideos: [Video] = []
    private(set) var recentlyWatched: [Video] = []
    /// What's popular, for when nobody is signed in.
    private(set) var popular: [Channel] = []

    private(set) var hasLoaded = false
    private(set) var problem: String?
    private var lastRefresh = Date.distantPast

    var isStale: Bool { lastRefresh.timeIntervalSinceNow < -300 }

    func refresh(using api: TwitchAPI) async throws {
        lastRefresh = .now
        do {
            if let demo = Self.demoChannels {
                try await loadDemo(demo, using: api)
            } else if api.token == nil {
                popular = try await api.popular()
            } else {
                try await loadYours(using: api)
            }
            problem = nil
        } catch {
            if Task.isCancelled { return }
            lastRefresh = .distantPast
            problem = error.localizedDescription
            hasLoaded = true
            if error as? TwitchError == .signedOut { throw error }
        }
        hasLoaded = true
    }

    private func loadYours(using api: TwitchAPI) async throws {
        async let liveNow = api.liveFollows()
        async let watched = api.recentlyWatched()
        // Twitch sometimes refuses this list. The follows below also say who you subscribe to.
        async let listedSubscriptions = try? api.subscriptions()

        live = try await liveNow
        recentlyWatched = (try? await watched) ?? []
        merge(subscriptions: await listedSubscriptions ?? [])
        if !subscriptions.isEmpty {
            subscriptionVideos = try await api.latestVideos(from: subscriptions, each: 4)
            hasLoaded = true
        }

        let known = subscriptions
        following = try await api.following()
        merge(subscriptions: known + following.filter(\.isSubscribed))
        if subscriptions.count > known.count {
            subscriptionVideos = try await api.latestVideos(from: subscriptions, each: 4)
        }

        let subscribed = Set(subscriptions.map(\.id))
        followedVideos = try await api.followedVideos().filter { !subscribed.contains($0.channel.id) }
    }

    private func merge(subscriptions channels: [Channel]) {
        var seen = Set<String>()
        subscriptions = channels
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    func reset() {
        subscriptions = []
        following = []
        live = []
        subscriptionVideos = []
        followedVideos = []
        recentlyWatched = []
        hasLoaded = false
        problem = nil
        lastRefresh = .distantPast
    }

    // MARK: Demo

    static var isDemo: Bool { demoChannels != nil }

    /// The simulator tests set this to stand in for an account, using public channels.
    private static var demoChannels: [String]? {
        #if DEBUG
        ProcessInfo.processInfo.environment["RERUN_DEMO"]?.split(separator: ",").map(String.init)
        #else
        nil
        #endif
    }

    private func loadDemo(_ logins: [String], using api: TwitchAPI) async throws {
        let channels = try await api.channels(logins: logins).map { channel in
            var channel = channel
            channel.subscriptionTier = "1000"
            return channel
        }
        merge(subscriptions: channels)
        following = channels
        subscriptionVideos = try await api.latestVideos(from: channels, each: 4)
        live = try await api.popular()
    }
}
