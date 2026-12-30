import AVFoundation
import XCTest
@testable import Rerun

/// Looks at the frames themselves, before anything draws them on screen.
@MainActor
final class PictureTests: XCTestCase {
    func testProbeFrames() async throws {
        let api = TwitchAPI(token: nil)
        for login in ["gamesdonequick", "chess"] {
            let page = try await api.videos(login: login, kinds: [.broadcast], sort: .newest, after: nil)
            guard let video = page.videos.first(where: { !$0.isRecording && $0.length > 7200 }) else { continue }
            let source = try await api.videoSource(id: video.id)
            var choices: [(String, URL)] = [("auto", source.automatic)]
            choices += source.qualities.filter { ["1080p60", "720p60", "480p"].contains($0.name) }.map { ($0.name, $0.url) }
            for (name, url) in choices {
                for start in name == "auto" ? [0.0, 30, 60, 90, 120, 3600] : [0.0, 120] {
                    let item = AVPlayerItem(url: url)
                    let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
                    item.add(output)
                    let player = AVPlayer(playerItem: item)
                    player.isMuted = true
                    let began = Date.now
                    while item.status == .unknown, began.timeIntervalSinceNow > -25 { try await Task.sleep(for: .milliseconds(100)) }
                    if start > 0 { await player.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
                    player.play()
                    var frames = 0
                    var bright: [Int] = []
                    for _ in 0..<80 {
                        try await Task.sleep(for: .milliseconds(100))
                        let now = item.currentTime()
                        if output.hasNewPixelBuffer(forItemTime: now), let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) {
                            frames += 1
                            if frames % 15 == 1 { bright.append(Self.brightness(buffer)) }
                        }
                    }
                    let log = item.accessLog()?.events.last
                    print("VIDEO frames \(login) \(name) from \(Int(start))s: now \(String(format: "%.1f", player.currentTime().seconds)), \(frames) frames, brightness \(bright), size \(item.presentationSize), bitrate \(Int(log?.indicatedBitrate ?? 0)), control \(player.timeControlStatus.rawValue), errors \(item.errorLog()?.events.map { "\($0.errorStatusCode)" } ?? [])")
                    player.pause()
                }
            }
        }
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
