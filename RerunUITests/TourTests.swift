import XCTest

/// Walks through the app with the remote and photographs each screen.
final class TourTests: XCTestCase {
    private let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = true
    }

    func testSignInScreen() {
        let app = XCUIApplication()
        app.launch()
        let code = app.staticTexts["sign-in-code"]
        XCTAssertTrue(code.waitForExistence(timeout: 30), "No sign-in code appeared")
        photograph("01 sign in")
        remote.press(.select) // Not Now
        sleep(8)
        photograph("02 signed out home")
    }

    func testProbeSkips() {
        let file = "/tmp/rerun-state"
        func state() -> String { (try? String(contentsOfFile: file, encoding: .utf8)) ?? "0" }
        func position() -> Double { Double(state().split(separator: " ").first ?? "0") ?? 0 }
        for exact in [false, true] {
            try? FileManager.default.removeItem(atPath: file)
            let app = XCUIApplication()
            app.launchEnvironment = ["RERUN_DEMO": "gamesdonequick", "RERUN_STATE_FILE": file]
            if exact { app.launchEnvironment["RERUN_EXACT"] = "1" }
            app.launch()
            sleep(12)
            press(.select)
            for _ in 0..<60 where position() < 4 { sleep(1) }
            photograph("a exact \(exact) at start")
            sleep(20)
            photograph("b exact \(exact) later")
            remote.press(.select)
            sleep(2)
            photograph("c exact \(exact) paused")
            var log: [String] = []
            for button in [XCUIRemote.Button.right, .right, .right, .right, .left, .left] {
                let before = position()
                remote.press(button)
                sleep(4)
                log.append(String(format: "%@ %.2f>%.2f (%+.2f)", button == .right ? "right" : "left", before, position(), position() - before))
            }
            remote.press(.select)
            sleep(4)
            let before = position()
            remote.press(.right)
            sleep(3)
            log.append(String(format: "while playing, right then 3s: %+.2f", position() - before))
            photograph("d exact \(exact) after skips")
            print("VIDEO exact \(exact): \(log.joined(separator: "; "))")
            print("VIDEO exact \(exact) seeks: \(state().prefix(1500))")
            app.terminate()
        }
        let app = launchDemo("gamesdonequick")
        press(.menu)
        press(.down, times: 2)
        press(.select)
        sleep(3)
        app.typeText("speed")
        sleep(5)
        photograph("e search")
    }

    func testHome() {
        let app = launchDemo("gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole")
        photograph("10 home")
        press(.down)
        sleep(2)
        photograph("11 shelves")
        press(.right, times: 2)
        press(.down)
        sleep(2)
        photograph("12 second shelf")
        app.terminate()
    }

    /// Uses the player the way a person would, on a video that's finished recording.
    func testPlayer() {
        let app = launchDemo("gamesdonequick")
        press(.select) // Play
        sleep(20)
        photograph("20 playing")
        press(.select)
        sleep(2)
        photograph("21 paused")
        press(.right, times: 3)
        sleep(3)
        photograph("22 skipped forward")
        press(.up)
        sleep(2)
        photograph("23 buttons")
        press(.down, times: 2)
        sleep(4)
        photograph("24 info")
        press(.right)
        sleep(5)
        photograph("25 info next tab")
        press(.right)
        sleep(4)
        photograph("26 info last tab")
        press(.menu, times: 3)
        sleep(4)
        photograph("27 after leaving")
        app.terminate()
    }

    func testPlayingARecordingInProgress() {
        let app = launchDemo("esl_dota2")
        press(.select)
        sleep(20)
        photograph("28 recording")
        press(.select)
        sleep(2)
        photograph("29 recording paused")
        app.terminate()
    }

    func testChannelPage() {
        let app = launchDemo("gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole")
        press(.right) // All Videos
        press(.select)
        sleep(8)
        photograph("30 channel")
        press(.down, times: 2)
        sleep(2)
        photograph("31 channel videos")
        press(.down, times: 12)
        sleep(4)
        photograph("32 channel far down")
        press(.menu)
        sleep(3)
        press(.menu)
        sleep(3)
        photograph("33 sidebar")
        press(.down, times: 2) // Search
        press(.select)
        sleep(3)
        app.typeText("speed")
        sleep(6)
        photograph("34 search")
    }

    private func launchDemo(_ channels: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["RERUN_DEMO"] = channels
        app.launch()
        sleep(15)
        return app
    }

    private func press(_ button: XCUIRemote.Button, times: Int = 1) {
        for _ in 0..<times {
            remote.press(button)
            usleep(700_000)
        }
    }

    private func photograph(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
