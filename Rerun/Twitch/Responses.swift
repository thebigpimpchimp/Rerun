import Foundation

// The shapes Twitch sends back. Everything is optional, because Twitch nulls out
// whatever it can't load rather than failing the whole reply.

struct Connection<Node: Decodable>: Decodable {
    struct Edge: Decodable {
        let cursor: String?
        let node: Node?
    }

    struct PageInfo: Decodable {
        let hasNextPage: Bool?
    }

    let edges: [Edge?]?
    let pageInfo: PageInfo?
    let totalCount: Int?

    var nodes: [Node] { (edges ?? []).compactMap { $0?.node } }

    /// Where the next page starts, or nil on the last one.
    var nextCursor: String? {
        guard pageInfo?.hasNextPage == true,
              let cursor = (edges ?? []).compactMap({ $0?.cursor }).last,
              !cursor.isEmpty else { return nil }
        return cursor
    }
}

struct GameNode: Decodable {
    let displayName: String?
}

struct ChannelNode: Decodable {
    struct Stream: Decodable {
        let title: String?
        let viewersCount: Int?
        let createdAt: Date?
        let previewImageURL: String?
        let game: GameNode?
    }

    struct Benefit: Decodable {
        let tier: String?
    }

    struct Relationship: Decodable {
        let subscriptionBenefit: Benefit?
    }

    struct Followers: Decodable {
        let totalCount: Int?
    }

    let id: String?
    let login: String?
    let displayName: String?
    let profileImageURL: String?
    let description: String?
    let bannerImageURL: String?
    let followers: Followers?
    let stream: Stream?
    let relationship: Relationship?

    enum CodingKeys: String, CodingKey {
        case id, login, displayName, profileImageURL, description, bannerImageURL, followers, stream
        case relationship = "self"
    }

    func channel(tier: String? = nil) -> Channel? {
        guard let id, let login else { return nil }
        return Channel(
            id: id,
            login: login,
            name: displayName ?? login,
            avatarURL: profileImageURL.flatMap { URL(string: $0) },
            stream: stream.map {
                LiveStream(
                    title: $0.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                    game: $0.game?.displayName,
                    viewers: $0.viewersCount ?? 0,
                    startedAt: $0.createdAt,
                    previewTemplate: $0.previewImageURL
                )
            },
            subscriptionTier: tier ?? relationship?.subscriptionBenefit?.tier
        )
    }
}

struct VideoNode: Decodable {
    struct Owner: Decodable {
        let id: String?
        let login: String?
        let displayName: String?
        let profileImageURL: String?
    }

    struct History: Decodable {
        let position: Double?
        let updatedAt: Date?
    }

    struct Relationship: Decodable {
        let viewingHistory: History?
    }

    let id: String?
    let title: String?
    let lengthSeconds: Double?
    let createdAt: Date?
    let broadcastType: String?
    let viewCount: Int?
    let previewThumbnailURL: String?
    let status: String?
    let game: GameNode?
    let owner: Owner?
    let relationship: Relationship?

    enum CodingKeys: String, CodingKey {
        case id, title, lengthSeconds, createdAt, broadcastType, viewCount
        case previewThumbnailURL, status, game, owner
        case relationship = "self"
    }

    var video: Video? {
        guard let id, let owner, let ownerID = owner.id, let login = owner.login else { return nil }
        let title = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Video(
            id: id,
            title: title.isEmpty ? "Untitled" : title,
            kind: broadcastType.flatMap(Video.Kind.init(rawValue:)) ?? .broadcast,
            length: lengthSeconds ?? 0,
            date: createdAt,
            game: game?.displayName,
            views: viewCount,
            thumbnailTemplate: previewThumbnailURL,
            channel: Channel(
                id: ownerID,
                login: login,
                name: owner.displayName ?? login,
                avatarURL: owner.profileImageURL.flatMap { URL(string: $0) }
            ),
            isRecording: status == "RECORDING",
            twitchPosition: relationship?.viewingHistory?.position,
            twitchPositionDate: relationship?.viewingHistory?.updatedAt
        )
    }
}

struct TokenNode: Decodable {
    let value: String
    let signature: String
}
