import XCTest
@testable import Rerun

final class ParsingTests: XCTestCase {
    func testQualitiesFromCurrentPlaylists() {
        let text = """
            #EXTM3U
            #EXT-X-STREAM-INF:BANDWIDTH=2373000,CODECS="avc1.4D401F,mp4a.40.2",RESOLUTION=1280x720,FRAME-RATE=60.000,IVS-NAME="720p60",STABLE-VARIANT-ID="720p60"
            https://example.com/720.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=6373000,CODECS="avc1.64002A,mp4a.40.2",RESOLUTION=1920x1080,FRAME-RATE=60.000,IVS-NAME="1080p60",IVS-VARIANT-SOURCE="source"
            https://example.com/1080.m3u8
            #EXT-X-STREAM-INF:BANDWIDTH=160000,CODECS="mp4a.40.2",IVS-NAME="audio_only"
            https://example.com/audio.m3u8
            """
        let qualities = MasterPlaylist.qualities(in: text)
        XCTAssertEqual(qualities.map(\.name), ["1080p60", "720p60", "Audio Only"])
        XCTAssertEqual(qualities.first?.url.lastPathComponent, "1080.m3u8")
    }

    func testQualitiesFromOlderPlaylists() {
        let text = """
            #EXTM3U
            #EXT-X-MEDIA:TYPE=VIDEO,GROUP-ID="chunked",NAME="1080p60 (source)",AUTOSELECT=YES,DEFAULT=YES
            #EXT-X-STREAM-INF:BANDWIDTH=6373000,RESOLUTION=1920x1080,CODECS="avc1.64002A,mp4a.40.2",VIDEO="chunked",FRAME-RATE=60.000
            https://example.com/chunked/index-dvr.m3u8
            """
        XCTAssertEqual(MasterPlaylist.qualities(in: text).map(\.name), ["1080p60"])
    }

    func testStoryboardFramesLandOnTheRightSheet() throws {
        let json = """
            [{"count":120,"width":110,"rows":10,"images":["low-0.jpg","low-1.jpg"],"interval":30,"quality":"low","cols":10,"height":62},
             {"count":120,"width":220,"rows":10,"images":["high-0.jpg","high-1.jpg","high-2.jpg"],"interval":30,"quality":"high","cols":5,"height":124}]
            """
        let base = URL(string: "https://example.com/storyboards/")!
        let storyboard = try XCTUnwrap(Storyboard.parse(Data(json.utf8), base: base))
        XCTAssertEqual(storyboard.frames.count, 120)

        let frame = storyboard.frames[57] // Second sheet, row 1, column 2.
        XCTAssertEqual(frame.time, 1710)
        XCTAssertEqual(frame.sheetURL.absoluteString, "https://example.com/storyboards/high-1.jpg")
        XCTAssertEqual(frame.area, CGRect(x: 440, y: 124, width: 220, height: 124))
    }

    func testRefusalsExplainThemselves() {
        func refusal(_ code: String, status: Int = 403) -> TwitchError {
            TwitchAPI.refusal(Data(#"[{"error":"x","error_code":"\#(code)"}]"#.utf8), status: status, whenMissing: .notAvailable)
        }
        XCTAssertEqual(refusal("vod_manifest_restricted"), .subscribersOnly)
        XCTAssertEqual(refusal("no_cdm_specified"), .protected)
        XCTAssertEqual(refusal("something_new", status: 404), .notAvailable)
    }

    func testAdsAreSpottedOnlyWhileTheyAreThere() {
        let marker = "#EXT-X-DATERANGE:ID=\"stitched-ad-1\",CLASS=\"twitch-stitched-ad\"\n"
        XCTAssertTrue(AdBlocker.hasAds(in: marker + "#EXTINF:2.000,live\na.ts\n#EXTINF:2.000,Amazon|123\nb.ts"))
        XCTAssertFalse(AdBlocker.hasAds(in: marker + "#EXTINF:2.000,live\na.ts"), "The break is over")
        XCTAssertFalse(AdBlocker.hasAds(in: "#EXTINF:10.000,\n0.ts"), "An ordinary VOD")
    }

    func testQuickSkipsGetLongerUpToFiveMinutes() {
        var skips = SkipAccelerator()
        var position = 1000.0
        var jumps: [Double] = []
        for press in 0..<12 {
            let target = skips.target(from: position, to: position + 10, now: Double(press) * 0.4)!
            jumps.append(target - position)
            position = target
        }
        XCTAssertEqual(jumps, [10, 10, 10, 30, 30, 60, 60, 120, 180, 300, 300, 300])
        XCTAssertEqual(skips.target(from: position, to: position - 10, now: 4.9), position - 10, "Turning round starts again")
        XCTAssertEqual(skips.target(from: position, to: position + 10, now: 20), position + 10, "So does a pause")
        XCTAssertNil(skips.target(from: position, to: position + 900, now: 40), "Scrubbing and chapters are left alone")
    }

    func testQuickSkipsKeepUpWhenThePlayerLags() {
        var skips = SkipAccelerator()
        // The player still thinks it's at 100 for the second and third press.
        XCTAssertEqual(skips.target(from: 100, to: 110, now: 0), 110)
        XCTAssertEqual(skips.target(from: 100, to: 110, now: 0.3), 120)
        XCTAssertEqual(skips.target(from: 100, to: 110, now: 0.6), 130)
    }

    func testLengthsAndClocks() {
        XCTAssertEqual((13_327.0).asLength, "3h 42m")
        XCTAssertEqual((13_327.0).asClock, "3:42:07")
        XCTAssertEqual((65.0).asClock, "1:05")
    }

    @MainActor
    func testHistoryResumesFinishesAndForgets() {
        let history = WatchHistory()
        history.forgetAll()
        let video = Video(
            id: "1", title: "Test", kind: .broadcast, length: 10_000, date: .now, game: nil, views: nil,
            thumbnailTemplate: nil, channel: Channel(id: "2", login: "a", name: "A", avatarURL: nil), isRecording: false
        )
        history.record(video, position: 12, length: 10_000)
        XCTAssertNil(history.resumePosition(for: video), "A few seconds shouldn't count as watching")

        history.record(video, position: 4000, length: 10_000)
        XCTAssertEqual(history.resumePosition(for: video), 4000)
        XCTAssertEqual(WatchHistory().unfinished, [video], "Progress should survive a relaunch")

        history.record(video, position: 9950, length: 10_000)
        XCTAssertTrue(history.isFinished(video))
        XCTAssertTrue(history.unfinished.isEmpty)

        var newer = video
        newer.twitchPosition = 7000
        newer.twitchPositionDate = .now.addingTimeInterval(60)
        history.merge([newer])
        XCTAssertEqual(history.resumePosition(for: video), 7000, "Later viewing on another device wins")
        history.forgetAll()
    }
}
