import AVFoundation
import XCTest
@testable import Rerun

/// Looks at the frames themselves, before anything draws them on screen.
@MainActor
final class PictureTests: XCTestCase {
    func testProbeRenditions() async throws {
        let api = TwitchAPI(token: nil)
        var candidates: [(String, PlaybackSource)] = []
        for login in ["gamesdonequick", "criticalrole", "monstercat", "esl_dota2", "nasa", "rtainjapan"] {
            guard let page = try? await api.videos(login: login, kinds: [.broadcast, .highlight], sort: .newest, after: nil),
                  let video = page.videos.first(where: { !$0.isRecording && $0.length > 600 }),
                  let source = try? await api.videoSource(id: video.id) else { continue }
            candidates.append(("vod-\(login)", source))
        }
        for channel in try await api.popular().prefix(3) {
            if let source = try? await api.liveSource(login: channel.login) { candidates.append(("live-\(channel.login)", source)) }
        }
        for (name, source) in candidates {
            let (master, _) = try await URLSession.shared.data(from: source.automatic)
            for line in String(decoding: master, as: UTF8.self).split(separator: "\n") where line.hasPrefix("#EXT-X-STREAM-INF") {
                print("VIDEO master \(name): \(line.prefix(230))")
            }
            for quality in source.qualities where !quality.isAudioOnly {
                try? await saveSegment(of: quality, as: "\(name)-\(quality.name)")
                let item = AVPlayerItem(url: quality.url)
                let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
                item.add(output)
                let player = AVPlayer(playerItem: item)
                player.isMuted = true
                player.play()
                var frames = 0
                for _ in 0..<70 {
                    try await Task.sleep(for: .milliseconds(100))
                    let now = item.currentTime()
                    if output.hasNewPixelBuffer(forItemTime: now), output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) != nil { frames += 1 }
                }
                var tracks: [String] = []
                for track in item.tracks {
                    guard let asset = track.assetTrack else { continue }
                    let formats = (try? await asset.load(.formatDescriptions)) ?? []
                    tracks.append("\(asset.mediaType.rawValue):\(formats.map { Self.code(CMFormatDescriptionGetMediaSubType($0)) }.joined(separator: "/")) \(track.currentVideoFrameRate)fps")
                }
                print("VIDEO rendition \(name) \(quality.name): \(frames) frames, status \(item.status.rawValue), at \(String(format: "%.1f", item.currentTime().seconds)), \(tracks)")
                player.pause()
            }
        }
    }

    private static func code(_ value: FourCharCode) -> String {
        String(bytes: [24, 16, 8, 0].map { UInt8((value >> $0) & 0xff) }, encoding: .ascii) ?? "?"
    }

    private func saveSegment(of quality: Quality, as name: String) async throws {
        let (data, _) = try await URLSession.shared.data(from: quality.url)
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init)
        guard let first = lines.first(where: { !$0.hasPrefix("#") }), let url = URL(string: first, relativeTo: quality.url) else { return }
        let map = lines.first { $0.hasPrefix("#EXT-X-MAP") } ?? "none"
        var body = Data()
        if let uri = map.split(separator: "\"").dropFirst().first, let mapURL = URL(string: String(uri), relativeTo: quality.url) {
            body = try await URLSession.shared.data(from: mapURL).0
        }
        body += try await URLSession.shared.data(from: url).0
        try body.write(to: URL(fileURLWithPath: "/tmp/rerun-seg-\(name).ts"))
        print("VIDEO segment \(name): \(url.lastPathComponent.prefix(40)) \(body.count) bytes, map \(map.prefix(60))")
    }

    private static func brightness(_ buffer: CVPixelBuffer) -> Int {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return -1 }
        let (width, height, row) = (CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), CVPixelBufferGetBytesPerRow(buffer))
        var total = 0, count = 0
        for y in stride(from: 0, to: height, by: max(1, height / 40)) {
            for x in stride(from: 0, to: width, by: max(1, width / 40)) {
                let pixel = base.advanced(by: y * row + x * 4).assumingMemoryBound(to: UInt8.self)
                total += (Int(pixel[0]) + Int(pixel[1]) + Int(pixel[2])) / 3
                count += 1
            }
        }
        return total / max(1, count)
    }
}
