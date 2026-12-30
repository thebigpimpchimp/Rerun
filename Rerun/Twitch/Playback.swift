import Foundation

/// One quality of a stream, such as 1080p60.
struct Quality: Identifiable, Hashable {
    let name: String
    let url: URL
    let bandwidth: Int
    let isAudioOnly: Bool

    var id: String { name }
}

/// Everything the player needs to start.
struct PlaybackSource {
    /// Lists every quality. The player switches between them as your connection changes.
    let automatic: URL
    /// Best first, for picking one by hand.
    let qualities: [Quality]

    /// The streamer's original picture. Playback starts here rather than on automatic, which
    /// begins with one of Twitch's converted copies. Those can come out black.
    var best: URL { qualities.first { !$0.isAudioOnly }?.url ?? automatic }
}

struct VideoExtras {
    var chapters: [Chapter] = []
    var storyboard: Storyboard?
}

extension TwitchAPI {
    func liveSource(login: String) async throws -> PlaybackSource {
        try await AdBlocker.cleanSource(for: self) { try await $0.liveSource(login: login, copy: $1) }
    }

    func videoSource(id: String) async throws -> PlaybackSource {
        try await AdBlocker.cleanSource(for: self) { try await $0.videoSource(id: id, copy: $1) }
    }

    func liveSource(login: String, copy: StreamCopy) async throws -> PlaybackSource {
        struct Payload: Decodable { let streamPlaybackAccessToken: TokenNode? }
        let payload: Payload = try await fetch(Queries.liveToken, ["login": login, "platform": copy.platform, "player": copy.player])
        guard let token = payload.streamPlaybackAccessToken else { throw TwitchError.offline }
        return try await source(at: "api/v2/channel/hls/\(login.lowercased()).m3u8", token: token, copy: copy, whenMissing: .offline)
    }

    func videoSource(id: String, copy: StreamCopy) async throws -> PlaybackSource {
        struct Payload: Decodable { let videoPlaybackAccessToken: TokenNode? }
        let payload: Payload = try await fetch(Queries.videoToken, ["id": id, "platform": copy.platform, "player": copy.player])
        guard let token = payload.videoPlaybackAccessToken else { throw TwitchError.notAvailable }
        return try await source(at: "vod/v2/\(id).m3u8", token: token, copy: copy, whenMissing: .notAvailable)
    }

    private func source(at path: String, token: TokenNode, copy: StreamCopy, whenMissing: TwitchError) async throws -> PlaybackSource {
        var address = URLComponents(string: "https://usher.ttvnw.net/\(path)")!
        address.queryItems = [
            URLQueryItem(name: "platform", value: copy.platform),
            URLQueryItem(name: "p", value: String(Int.random(in: 0..<999_999))),
            URLQueryItem(name: "allow_source", value: "true"),
            URLQueryItem(name: "allow_audio_only", value: "true"),
            URLQueryItem(name: "playlist_include_framerate", value: "true"),
            URLQueryItem(name: "supported_codecs", value: "h264"),
            URLQueryItem(name: "sig", value: token.signature),
            URLQueryItem(name: "token", value: token.value),
        ]
        // URLComponents leaves "+" alone, but servers read it as a space.
        address.percentEncodedQuery = address.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = address.url else { throw whenMissing }

        let (data, response) = try await Self.urlSession.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Self.refusal(data, status: status, whenMissing: whenMissing) }
        return PlaybackSource(automatic: url, qualities: MasterPlaylist.qualities(in: String(decoding: data, as: UTF8.self)))
    }

    static func refusal(_ data: Data, status: Int, whenMissing: TwitchError) -> TwitchError {
        struct Reason: Decodable {
            let error_code: String?
            let error: String?
        }
        let reason = (try? JSONDecoder().decode([Reason].self, from: data))?.first
        switch reason?.error_code {
        case "no_cdm_specified":
            return .protected
        case "vod_manifest_restricted", "unauthorized_entitlements":
            return .subscribersOnly
        case "transcode_does_not_exist":
            return .offline
        default:
            if status == 404 { return whenMissing }
            return .message("Twitch wouldn’t start this one. \(reason?.error ?? "Error \(status)").")
        }
    }

    func extras(videoID: String) async throws -> VideoExtras {
        struct Details: Decodable { let game: GameNode? }
        struct Moment: Decodable {
            let positionMilliseconds: Double?
            let details: Details?
        }
        struct Node: Decodable {
            let seekPreviewsURL: String?
            let moments: Connection<Moment>?
        }
        struct Payload: Decodable { let video: Node? }

        var payload: Payload = try await fetch(Queries.videoExtras, ["id": videoID])
        if payload.video?.moments == nil {
            // Twitch now and then leaves the chapters out. Asking again usually brings them.
            payload = try await fetch(Queries.videoExtras, ["id": videoID])
        }
        guard let node = payload.video else { return VideoExtras() }

        var extras = VideoExtras()
        extras.chapters = (node.moments?.nodes ?? []).compactMap { moment in
            guard let title = moment.details?.game?.displayName else { return nil }
            return Chapter(title: title, start: (moment.positionMilliseconds ?? 0) / 1000)
        }
        if let address = node.seekPreviewsURL, let url = URL(string: address) {
            extras.storyboard = try? await Storyboard.load(from: url)
        }
        return extras
    }
}

/// Twitch's preview frames for a video: sheets of small stills, one every few seconds.
struct Storyboard {
    struct Frame {
        let time: Double
        let sheetURL: URL
        /// Where the still sits on its sheet, in pixels.
        let area: CGRect
    }

    let frames: [Frame]

    static func load(from url: URL) async throws -> Storyboard? {
        let (data, _) = try await TwitchAPI.urlSession.data(from: url)
        return try parse(data, base: url.deletingLastPathComponent())
    }

    static func parse(_ data: Data, base: URL) throws -> Storyboard? {
        struct Sheet: Decodable {
            let count: Int
            let width: Double
            let height: Double
            let rows: Int
            let cols: Int
            let interval: Double
            let images: [String]
        }
        guard let sheet = try JSONDecoder().decode([Sheet].self, from: data).max(by: { $0.width < $1.width }),
              sheet.rows > 0, sheet.cols > 0 else { return nil }

        let perImage = sheet.rows * sheet.cols
        let frames = (0..<sheet.count).compactMap { index -> Frame? in
            guard sheet.images.indices.contains(index / perImage) else { return nil }
            let slot = index % perImage
            return Frame(
                time: Double(index) * sheet.interval,
                sheetURL: base.appendingPathComponent(sheet.images[index / perImage]),
                area: CGRect(
                    x: Double(slot % sheet.cols) * sheet.width,
                    y: Double(slot / sheet.cols) * sheet.height,
                    width: sheet.width,
                    height: sheet.height
                )
            )
        }
        return frames.isEmpty ? nil : Storyboard(frames: frames)
    }
}

enum MasterPlaylist {
    /// Reads the list of qualities out of an HLS master playlist.
    static func qualities(in text: String) -> [Quality] {
        var groupNames: [String: String] = [:]
        var pending: [String: String]?
        var found: [Quality] = []

        for line in text.split(whereSeparator: \.isNewline).map(String.init) {
            if line.hasPrefix("#EXT-X-MEDIA:") {
                let tag = attributes(in: line)
                if tag["TYPE"] == "VIDEO", let group = tag["GROUP-ID"] { groupNames[group] = tag["NAME"] }
            } else if line.hasPrefix("#EXT-X-STREAM-INF:") {
                pending = attributes(in: line)
            } else if !line.hasPrefix("#"), let tag = pending, let url = URL(string: line) {
                pending = nil
                let isAudioOnly = tag["RESOLUTION"] == nil
                let name = tag["IVS-NAME"] ?? tag["VIDEO"].flatMap { groupNames[$0] } ?? size(from: tag)
                found.append(Quality(
                    name: isAudioOnly ? "Audio Only" : name.replacingOccurrences(of: " (source)", with: ""),
                    url: url,
                    bandwidth: Int(tag["BANDWIDTH"] ?? "") ?? 0,
                    isAudioOnly: isAudioOnly
                ))
            }
        }

        var seen = Set<String>()
        return found
            .sorted { ($0.isAudioOnly ? 0 : 1, $0.bandwidth) > ($1.isAudioOnly ? 0 : 1, $1.bandwidth) }
            .filter { seen.insert($0.name).inserted }
    }

    private static func size(from tag: [String: String]) -> String {
        let height = tag["RESOLUTION"]?.split(separator: "x").last.map(String.init) ?? "Video"
        let rate = Int((Double(tag["FRAME-RATE"] ?? "") ?? 30).rounded())
        return rate > 30 ? "\(height)p\(rate)" : "\(height)p"
    }

    /// Splits `KEY=value,KEY="quoted, value"` pairs.
    static func attributes(in line: String) -> [String: String] {
        var result: [String: String] = [:]
        var key = ""
        var value = ""
        var isReadingValue = false
        var isQuoted = false

        for character in line.drop(while: { $0 != ":" }).dropFirst() {
            switch character {
            case "\"":
                isQuoted.toggle()
            case "=" where !isReadingValue:
                isReadingValue = true
            case "," where !isQuoted:
                result[key] = value
                (key, value, isReadingValue) = ("", "", false)
            default:
                if isReadingValue { value.append(character) } else { key.append(character) }
            }
        }
        if !key.isEmpty { result[key] = value }
        return result
    }
}
