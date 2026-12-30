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

    func testTour() {
        let app = XCUIApplication()
        app.launchEnvironment["RERUN_DEMO"] = "gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole"
        app.launch()
        sleep(20)
        photograph("10 home")

        press(.down)
        sleep(2)
        photograph("11 shelves")
        press(.right, times: 2)
        sleep(1)
        photograph("12 shelf moved")
        press(.down)
        sleep(2)
        photograph("13 second shelf")

        // Into a video, then use the player the way a person would.
        press(.select)
        sleep(25)
        photograph("20 playing")
        press(.select)
        sleep(2)
        photograph("21 paused")
        press(.right, times: 2)
        sleep(4)
        photograph("22 skipped")
        press(.down)
        sleep(3)
        photograph("23 info")
        press(.right)
        sleep(4)
        photograph("24 info next tab")
        press(.menu)
        sleep(2)
        press(.menu)
        sleep(2)
        press(.menu)
        sleep(4)
        photograph("25 back home")
    }

    func testChannelPage() {
        let app = XCUIApplication()
        app.launchEnvironment["RERUN_DEMO"] = "gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole"
        app.launch()
        sleep(20)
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
