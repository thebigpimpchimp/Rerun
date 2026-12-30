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

    func testSidebarHasNoArrow() {
        let app = launchDemo("gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole")
        photograph("40 sidebar at launch")
        press(.menu)
        sleep(1)
        photograph("41 sidebar open")
        press(.right)
        sleep(1)
        photograph("42 sidebar closed")
        press(.menu)
        press(.down)
        press(.select)
        sleep(2)
        photograph("43 another page")
        app.terminate()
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

    func testProbeFocus() {
        for panel in ["glass", "plain", "card"] {
            let app = XCUIApplication()
            app.launchEnvironment = ["RERUN_DEMO": "gamesdonequick", "RERUN_PANEL": panel]
            app.launch()
            sleep(15)
            func focused() -> String {
                let element = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex.last
                return element.map { "\($0.elementType.rawValue) '\($0.label.prefix(40))' x\(Int($0.frame.minX)) y\(Int($0.frame.minY)) w\(Int($0.frame.width))" } ?? "nothing"
            }
            func step(_ name: String, _ button: XCUIRemote.Button) {
                remote.press(button)
                sleep(2)
                print("VIDEO focus \(panel), after \(name): \(focused())")
            }
            press(.select)
            sleep(30)
            press(.select)
            sleep(3)
            var tries = 0
            while !focused().contains("w117"), tries < 4 { step("down to the tabs", .down); tries += 1 }
            step("right", .right)
            step("right", .right)
            sleep(3)
            photograph("60 \(panel) timeline tab")
            step("down", .down)
            photograph("61 \(panel) went down")
            step("right", .right)
            step("right", .right)
            photograph("62 \(panel) moved right")
            step("select", .select)
            sleep(4)
            photograph("63 \(panel) after select")
            app.terminate()
        }
    }

    func testTimeline() {
        let app = launchDemo("gamesdonequick")
        press(.select) // Play
        sleep(35)      // Long enough for the chapters and stills to arrive
        press(.select)
        sleep(3)
        press(.down)
        sleep(3)
        photograph("50 info")
        press(.right)
        sleep(3)
        photograph("51 chapters")
        press(.right)
        sleep(6)
        photograph("52 timeline")
        press(.down)
        press(.right, times: 3)
        sleep(2)
        photograph("53 timeline moved")
        press(.select)
        sleep(5)
        photograph("54 jumped")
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
