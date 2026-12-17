import XCTest

final class CustomPlayerUITests: XCTestCase {
    @MainActor private func openPlayer() -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchEnvironment["KOMECINE_PLAYER_PREVIEW"] = "1"
        app.launch()
        return app
    }
    @MainActor func testSpeedPanelLockAndMinimize() {
        let app = openPlayer()
        XCTAssertTrue(app.buttons["player.fullscreen"].waitForExistence(timeout:8))
        app.buttons["player.lock"].tap()
        XCTAssertFalse(app.buttons["Tập 2"].exists, "Portrait episode actions must not bypass the player lock")
        app.buttons["player.lock"].tap()
        app.buttons["player.fullscreen"].tap()
        let speed = app.buttons["player.speed"]
        XCTAssertTrue(speed.waitForExistence(timeout:5))
        speed.tap()
        let choice = app.buttons["speed.1.5"]
        XCTAssertTrue(choice.waitForExistence(timeout:5))
        choice.tap()
        XCTAssertTrue(app.buttons["player.speed"].label.contains("1.5"))
        app.buttons["player.lock"].tap()
        XCTAssertFalse(app.buttons["player.speed"].exists)
        app.buttons["player.lock"].tap()
        app.buttons["player.more"].tap()
        app.buttons["player.minimize"].tap()
        XCTAssertTrue(app.buttons["mini.expand"].waitForExistence(timeout:5))
        app.buttons["mini.expand"].tap()
        XCTAssertTrue(app.buttons["player.fullscreen"].waitForExistence(timeout:5))
    }
    @MainActor func testFullscreenReturnsToPortraitAndVideoStaysMounted() {
        let app = openPlayer()
        let fullscreen = app.buttons["player.fullscreen"]
        XCTAssertTrue(fullscreen.waitForExistence(timeout:8))
        fullscreen.tap()
        let window = app.windows.firstMatch
        let landscape = XCTNSPredicateExpectation(predicate:NSPredicate { _, _ in window.frame.width > window.frame.height }, object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[landscape], timeout:8), .completed)
        app.buttons["player.fullscreen"].tap()
        let portrait = XCTNSPredicateExpectation(predicate:NSPredicate { _, _ in window.frame.height > window.frame.width }, object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[portrait], timeout:8), .completed)
        XCTAssertTrue(app.otherElements["Video"].exists)
        let attachment = XCTAttachment(screenshot:app.screenshot())
        attachment.name = "Custom player portrait"; attachment.lifetime = .keepAlways; add(attachment)
    }
    @MainActor func testSleepTimerShowsCountdownAndCanBeCancelled() {
        let app = openPlayer()
        let window = app.windows.firstMatch
        func tapRightSide(of row: XCUIElement) {
            // The button's accessibility frame may cover only its visible label.
            let offset = CGVector(dx:window.frame.width - 44,dy:row.frame.midY - window.frame.minY)
            window.coordinate(withNormalizedOffset:.zero).withOffset(offset).tap()
        }

        let more = app.buttons["player.more"]
        XCTAssertTrue(more.waitForExistence(timeout:8))
        more.tap()
        let timer = app.buttons["player.sleepTimer"]
        XCTAssertTrue(timer.waitForExistence(timeout:5))
        tapRightSide(of:timer)

        let fifteenMinutes = app.buttons["sleepTimer.15"]
        XCTAssertTrue(fifteenMinutes.waitForExistence(timeout:5))
        tapRightSide(of:fifteenMinutes)
        let remaining = app.staticTexts["sleepTimer.remaining"]
        XCTAssertTrue(remaining.waitForExistence(timeout:5))
        XCTAssertTrue(remaining.label.hasPrefix("Còn lại "))
        let cancel = app.buttons["sleepTimer.cancel"]
        XCTAssertTrue(cancel.exists)
        tapRightSide(of:cancel)
        XCTAssertFalse(remaining.exists)
        XCTAssertFalse(cancel.exists)
    }
    @MainActor func testHoldingToFastForwardKeepsControlsHidden() {
        let app = openPlayer()
        let play = app.buttons["player.centerPlay"]
        XCTAssertTrue(play.waitForExistence(timeout:8))
        let fullscreen = app.buttons["player.fullscreen"]
        let video = app.otherElements["Video"]
        let surface = video.coordinate(withNormalizedOffset:CGVector(dx:0.75,dy:0.45))
        let scrubber = app.sliders["player.scrubber"]
        scrubber.adjust(toNormalizedSliderPosition:0)
        let initialProgress = scrubber.value as? String

        surface.tap()
        XCTAssertTrue(fullscreen.waitForNonExistence(timeout:3))
        surface.press(forDuration:2)
        XCTAssertFalse(fullscreen.exists)
        XCTAssertFalse(play.exists)
        surface.tap()
        XCTAssertTrue(play.waitForExistence(timeout:3))
        XCTAssertNotEqual(scrubber.value as? String,initialProgress)

        play.tap()
        fullscreen.tap()
        let window = app.windows.firstMatch
        let rotated = XCTNSPredicateExpectation(predicate:NSPredicate { _, _ in window.frame.width > window.frame.height },object:nil)
        XCTAssertEqual(XCTWaiter.wait(for:[rotated],timeout:5),.completed)
        surface.tap()
        XCTAssertTrue(fullscreen.waitForNonExistence(timeout:3))
        surface.press(forDuration:1)
        XCTAssertFalse(fullscreen.exists)
        XCTAssertFalse(app.buttons["player.centerPause"].exists)
        surface.tap()
        XCTAssertTrue(app.buttons["player.centerPause"].waitForExistence(timeout:3))
    }
    @MainActor func testDoubleTapSkipsWithoutRevealingControls() throws {
        let app = openPlayer()
        let play = app.buttons["player.centerPlay"]
        XCTAssertTrue(play.waitForExistence(timeout:8))
        play.tap()
        XCTAssertTrue(app.buttons["player.centerPause"].waitForExistence(timeout:5))
        let video = app.otherElements["Video"]
        let fullscreen = app.buttons["player.fullscreen"]

        for landscape in [false, true] {
            if landscape {
                video.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.25)).tap()
                XCTAssertTrue(fullscreen.waitForExistence(timeout:3))
                fullscreen.tap()
                let window = app.windows.firstMatch
                let rotated = XCTNSPredicateExpectation(predicate:NSPredicate { _, _ in window.frame.width > window.frame.height },object:nil)
                XCTAssertEqual(XCTWaiter.wait(for:[rotated],timeout:5),.completed)
            }
            video.coordinate(withNormalizedOffset:CGVector(dx:0.5,dy:0.25)).tap()
            let hidden = XCTNSPredicateExpectation(predicate:NSPredicate { _, _ in !fullscreen.exists },object:nil)
            XCTAssertEqual(XCTWaiter.wait(for:[hidden],timeout:3),.completed)

            for forward in [true, false] {
                video.coordinate(withNormalizedOffset:CGVector(dx:forward ? 0.75 : 0.25,dy:0.5)).doubleTap()
                let feedback = app.descendants(matching:.any)[forward ? "player.skipFeedback.forward" : "player.skipFeedback.backward"].firstMatch
                let snapshot = try feedback.snapshot()
                XCTAssertEqual(snapshot.label,forward ? "Tua tiến 10 giây" : "Tua lùi 10 giây")
                if forward { XCTAssertGreaterThan(snapshot.frame.midX,video.frame.midX) }
                else { XCTAssertLessThan(snapshot.frame.midX,video.frame.midX) }
                XCTAssertFalse(fullscreen.exists)
                XCTAssertFalse(app.buttons["player.centerPause"].exists)
                let dismissed = XCTNSPredicateExpectation(predicate:NSPredicate { _, _ in !feedback.exists },object:nil)
                XCTAssertEqual(XCTWaiter.wait(for:[dismissed],timeout:3),.completed)
                XCTAssertFalse(fullscreen.exists,"Controls must stay hidden after the seek feedback disappears")
            }
        }
    }
}
