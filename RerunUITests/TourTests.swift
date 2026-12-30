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

    /// Picks a chapter and checks that the video jumps to it.
    func testChapters() {
        let app = launchDemo("gamesdonequick")
        press(.select) // Play
        sleep(35)      // Long enough for the stills to arrive
        press(.select)
        sleep(3)
        // The first press may only wake the controls. "Info" is the first tab, and 117 points wide.
        for _ in 0..<4 where Int(focused(in: app)?.frame.width ?? 0) != 117 {
            press(.down)
            sleep(2)
        }
        press(.right)
        sleep(3)
        photograph("50 chapters")
        press(.down)
        press(.right, times: 3)
        sleep(1)
        photograph("51 on a chapter")
        print("VIDEO chapter highlight is on: \(focused(in: app)?.label ?? "nothing") \(focused(in: app)?.frame ?? .zero)")
        press(.select)
        sleep(8)
        photograph("52 jumped")
        press(.select)
        sleep(2)
        photograph("53 where it landed")
        app.terminate()
    }

    private func focused(in app: XCUIApplication) -> XCUIElement? {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex.last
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
