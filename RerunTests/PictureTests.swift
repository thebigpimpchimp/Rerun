import AVFoundation
import XCTest
@testable import Rerun

/// Looks at the frames themselves, before anything draws them on screen.
@MainActor
final class PictureTests: XCTestCase {
    func testProbeSave() async throws {
        let api = TwitchAPI(token: nil)
        for login in ["gamesdonequick", "monstercat", "nasa", "esl_dota2"] {
            guard let page = try? await api.videos(login: login, kinds: [.broadcast, .highlight], sort: .newest, after: nil),
                  let video = page.videos.first(where: { !$0.isRecording && $0.length > 600 }),
                  let source = try? await api.videoSource(id: video.id) else { continue }
            for quality in source.qualities where !quality.isAudioOnly {
                try? await saveSegment(of: quality, as: "\(login)-\(quality.name)")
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
