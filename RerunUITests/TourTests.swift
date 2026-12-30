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

    func testProbeArrow() {
        let file = "/tmp/rerun-dump"
        try? FileManager.default.removeItem(atPath: file)
        let app = XCUIApplication()
        app.launchEnvironment = ["RERUN_DEMO": "gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole", "RERUN_DUMP": file]
        app.launch()
        sleep(12)
        photograph("arrow 1 home")
        press(.right)
        sleep(2)
        photograph("arrow 2 focus moved")
        print((try? String(contentsOfFile: file, encoding: .utf8)) ?? "DUMP nothing")
        press(.menu)
        sleep(2)
        photograph("arrow 3 sidebar open")
        press(.right)
        sleep(2)
        photograph("arrow 4 sidebar closed again")
        press(.menu)
        press(.down)
        press(.select)
        sleep(3)
        photograph("arrow 5 channels")
        app.terminate()
    }

    func testProbePicture() {
        let file = "/tmp/rerun-state"
        for round in 1...2 {
            for kind in ["app sound", "twitch sound", "app muted", "twitch muted", "apple sound"] {
                try? FileManager.default.removeItem(atPath: file)
                let app = XCUIApplication()
                app.launchEnvironment = ["RERUN_DEMO": "gamesdonequick", "RERUN_STATE_FILE": file]
                if kind == "app muted" { app.launchEnvironment["RERUN_MUTED"] = "1" }
                if !kind.hasPrefix("app ") { app.launchEnvironment["RERUN_BARE"] = kind }
                app.launch()
                if kind.hasPrefix("app ") {
                    sleep(12)
                    press(.select)
                }
                for wait in [20, 20, 30] {
                    sleep(UInt32(wait))
                    let last = (try? String(contentsOfFile: file, encoding: .utf8))?.split(separator: "|").dropLast().last.map(String.init) ?? "no state"
                    let shot = XCUIScreen.main.screenshot()
                    print("VIDEO picture, round \(round), \(kind): brightness \(brightness(shot.image)), \(last)")
                    let attachment = XCTAttachment(screenshot: shot)
                    attachment.name = "picture \(round) \(kind) \(wait)"
                    attachment.lifetime = .keepAlways
                    add(attachment)
                }
                app.terminate()
            }
        }
    }

    /// Average brightness of the middle of the screen, from 0 (black) to 255.
    private func brightness(_ image: UIImage) -> Int {
        guard let whole = image.cgImage else { return -1 }
        let area = CGRect(x: whole.width / 10, y: whole.height / 10, width: whole.width * 8 / 10, height: whole.height * 4 / 10)
        guard let middle = whole.cropping(to: area) else { return -1 }
        var pixel = [UInt8](repeating: 0, count: 64 * 64)
        guard let context = CGContext(data: &pixel, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 64, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return -1 }
        context.draw(middle, in: CGRect(x: 0, y: 0, width: 64, height: 64))
        return pixel.reduce(0) { $0 + Int($1) } / pixel.count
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
