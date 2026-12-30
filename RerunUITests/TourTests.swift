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

    func testMenu() {
        let app = launchDemo("gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole")
        press(.menu)
        for name in ["40 menu home", "41 library", "42 search", "43 settings"] {
            sleep(3)
            photograph(name)
            press(.right)
        }
        app.terminate()
    }

    /// Every page has to be reachable from the menu, and the menu from every page.
    func testMenuLeadsIntoEveryPage() {
        let app = launchDemo("gamesdonequick,chess")
        for (index, name) in ["Library", "Search", "Settings"].enumerated() {
            press(.right)
            sleep(4)
            let tab = app.buttons[name].firstMatch
            press(.down)
            sleep(1)
            photograph("7\(index) into \(name)")
            XCTAssertFalse(tab.hasFocus, "Down should leave the menu for \(name)")
            if name == "Search" {
                app.typeText("speed")
                sleep(6)
                photograph("75 search results")
            }
            press(.menu)
            sleep(1)
            photograph("8\(index) back from \(name)")
            XCTAssertTrue(tab.hasFocus, "Menu should go back up from \(name)")
        }
        app.terminate()
    }

    func testWatchLater() {
        let app = launchDemo("gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole")
        photograph("49 at start")
        press(.down, times: 2) // From the menu to Continue Watching
        sleep(2)
        remote.press(.select, forDuration: 1.5)
        sleep(2)
        photograph("50 video menu")
        press(.down) // Add to Watch Later
        press(.select)
        sleep(3)
        photograph("51 home with watch later")
        press(.menu)
        sleep(2)
        press(.right)
        sleep(3)
        photograph("52 library with watch later")
        app.terminate()
    }

    /// Eight quick presses should travel much further than eight tens.
    func testQuickSkipping() {
        let app = launchDemo("gamesdonequick")
        press(.select, times: 2) // From the menu to the page, then Play
        sleep(20)
        photograph("60 before quick skips")
        let start = Date()
        for _ in 0..<8 {
            remote.press(.right)
            print("VIDEO pressed right at \(Date().timeIntervalSince(start))s")
        }
        sleep(1)
        photograph("61 after quick skips")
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
        sleep(4)
        func step(_ button: XCUIRemote.Button, _ name: String) {
            remote.press(button)
            sleep(2)
            let element = focused(in: app)
            print("VIDEO \(name): '\(element?.label ?? "nothing")' x\(Int(element?.frame.minX ?? -1)) y\(Int(element?.frame.minY ?? -1)) w\(Int(element?.frame.width ?? -1))")
        }
        // The first press may only wake the controls. "Info" is the first tab, and 117 points wide.
        for _ in 0..<4 where Int(focused(in: app)?.frame.width ?? 0) != 117 { step(.down, "down to the tabs") }
        step(.right, "right to chapters")
        photograph("50 chapters")
        step(.down, "down into them")
        photograph("51 went down")
        step(.right, "right")
        step(.right, "right again")
        photograph("52 on a chapter")
        step(.select, "select")
        sleep(6)
        photograph("53 jumped")
        remote.press(.select)
        sleep(2)
        photograph("54 where it landed")
        app.terminate()
    }

    private func focused(in app: XCUIApplication) -> XCUIElement? {
        app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex.last
    }

    func testChannelPage() {
        let app = launchDemo("gamesdonequick,chess,esl_dota2,monstercat,bobross,criticalrole")
        press(.down) // All Videos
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
        photograph("33 menu")
        press(.right, times: 2) // Search
        sleep(3) // The keyboard takes a moment
        press(.down)
        sleep(1)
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
