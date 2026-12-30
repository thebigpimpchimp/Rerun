import Foundation

/// A Twitch channel, plus whatever it's streaming right now.
struct Channel: Identifiable, Hashable, Codable {
    let id: String
    let login: String
    let name: String
    let avatarURL: URL?
    var stream: LiveStream?
    /// "1000", "2000" or "3000" while you're subscribed.
    var subscriptionTier: String?

    var isSubscribed: Bool { subscriptionTier != nil }

    var tierLabel: String? {
        switch subscriptionTier {
        case "2000": "Tier 2"
        case "3000": "Tier 3"
        case .some: "Subscribed"
        case nil: nil
        }
    }

    // A channel stays the same place in the app when its stream changes.
    static func == (lhs: Channel, rhs: Channel) -> Bool {
        lhs.id == rhs.id && lhs.stream == rhs.stream && lhs.subscriptionTier == rhs.subscriptionTier
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

struct LiveStream: Hashable, Codable {
    let title: String
    let game: String?
    let viewers: Int
    let startedAt: Date?
    let previewTemplate: String?

    func previewURL(width: Int, height: Int) -> URL? {
        Thumbnail.url(previewTemplate, width: width, height: height)
    }
}

struct Video: Identifiable, Hashable, Codable {
    enum Kind: String, Codable {
        case broadcast = "ARCHIVE"
        case highlight = "HIGHLIGHT"
        case upload = "UPLOAD"
        case premiere = "PREMIERE_UPLOAD"
        case pastPremiere = "PAST_PREMIERE"
    }

    let id: String
    let title: String
    let kind: Kind
    let length: Double
    let date: Date?
    let game: String?
    let views: Int?
    let thumbnailTemplate: String?
    let channel: Channel
    /// The stream is still going, so this recording is still growing.
    let isRecording: Bool
    /// Where you stopped on another device, according to Twitch.
    var twitchPosition: Double?
    var twitchPositionDate: Date?

    func thumbnailURL(width: Int, height: Int) -> URL? {
        // Twitch only makes a thumbnail once the stream ends. Until then, show the live picture.
        let template = isRecording
            ? "https://static-cdn.jtvnw.net/previews-ttv/live_user_\(channel.login)-{width}x{height}.jpg"
            : thumbnailTemplate
        return Thumbnail.url(template, width: width, height: height)
    }

    static func == (lhs: Video, rhs: Video) -> Bool {
        lhs.id == rhs.id && lhs.length == rhs.length && lhs.title == rhs.title
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Where the streamer switched to another game or category.
struct Chapter: Hashable {
    let title: String
    let start: Double
}

enum Thumbnail {
    /// Twitch image addresses carry size placeholders, written one of two ways.
    static func url(_ template: String?, width: Int, height: Int) -> URL? {
        guard let template, !template.isEmpty, !template.contains("404_") else { return nil }
        let address = template
            .replacingOccurrences(of: "%{width}", with: "\(width)")
            .replacingOccurrences(of: "%{height}", with: "\(height)")
            .replacingOccurrences(of: "{width}", with: "\(width)")
            .replacingOccurrences(of: "{height}", with: "\(height)")
        return URL(string: address)
    }
}

// MARK: - Display text

extension Double {
    /// "3h 42m", for cards and headers.
    var asLength: String {
        let minutes = Int(self) / 60
        if minutes < 1 { return "\(Int(self))s" }
        return minutes >= 60 ? "\(minutes / 60)h \(minutes % 60)m" : "\(minutes)m"
    }

    /// "3:42:07", for positions on a timeline.
    var asClock: String {
        let total = max(0, Int(self))
        let (hours, minutes, seconds) = (total / 3600, total / 60 % 60, total % 60)
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }
}

extension Int {
    var asCount: String { formatted(.number.notation(.compactName)) }
}

extension Date {
    /// "yesterday" or "3 days ago" while it's recent, then the date.
    var asAge: String {
        if timeIntervalSinceNow > -14 * 86_400 {
            return formatted(.relative(presentation: .named))
        }
        let isThisYear = Calendar.current.isDate(self, equalTo: .now, toGranularity: .year)
        return isThisYear
            ? formatted(.dateTime.day().month(.wide))
            : formatted(.dateTime.day().month(.abbreviated).year())
    }
}
