import XCTest

/// Real touches on the body in the morning questionnaire. Runs on the build machine for ios-dev (project-ui.yml), it is
/// not a part of the app. The numbers are places on the picture of a body, 0 to 1 across and down.
final class BodyUITests: XCTestCase {
    private let app = XCUIApplication()
    private var failed = false

    override func setUp() {
        continueAfterFailure = false
        Self.dontWaitForStillness()
        app.launchArguments = ["-shot", "wellness", "-frame", "1"]
        app.launch()
        // the questionnaire slides in; a touch before it stands still is lost
        XCTAssertTrue(app.buttons["DA"].waitForExistence(timeout: 60), "nema upitnika")
        sleep(5)
    }

    /// What the phone shows when something fails.
    override func record(_ issue: XCTIssue) {
        if !failed {
            failed = true
            picture("greska")
        }
        super.record(issue)
    }

    /// XCTest waits for a still screen before every touch, up to a minute each time, and this body never stands still.
    private static func dontWaitForStillness() {
        guard let process: AnyClass = NSClassFromString("XCUIApplicationProcess") else { return print("COACH: nema XCUIApplicationProcess") }
        let one: @convention(block) (AnyObject, Bool) -> Void = { _, _ in }
        let two: @convention(block) (AnyObject, Bool, Bool) -> Void = { _, _, _ in }
        for (name, nothing) in [("waitForQuiescenceIncludingAnimationsIdle:", one as Any), ("waitForQuiescenceIncludingAnimationsIdle:isPreEvent:", two as Any)] {
            guard let m = class_getInstanceMethod(process, NSSelectorFromString(name)) else { continue }
            method_setImplementation(m, imp_implementationWithBlock(nothing))
            print("COACH: bez čekanja, " + name)
        }
    }

    func testBody() {
        let title = app.staticTexts["ŠTO JE UPALJENO?"]
        tap("DA")
        XCTAssertTrue(title.waitForExistence(timeout: 40), "DA ne otvara tijelo")
        XCTAssertTrue(app.buttons["ZATVORI"].exists)
        sleep(3)
        picture("1-otvoreno")
        print(app.debugDescription)
        XCTAssertTrue(darkAtTheBottom(), "ispod tijela se vidi upitnik")

        // the first tap lights both sides, the tapped healthy side goes off
        spot("straga", 0.357, 0.596).tap()
        marked("stražnja loža", 1)
        spot("straga", 0.65, 0.599).tap()
        marked("lijeva stražnja loža", 1)

        // hold on the thigh, slide to the shin, let go there
        spot("sprijeda", 0.297, 0.593).press(forDuration: 0.3, thenDragTo: spot("sprijeda", 0.27, 0.821))
        marked("cjevanice", 2)
        XCTAssertFalse(app.buttons["Makni prednja loža"].exists)
        // let go next to the muscles: nothing is chosen, and a pull over the bodies doesn't close anything
        spot("sprijeda", 0.503, 0.23).press(forDuration: 0.1, thenDragTo: spot("sprijeda", 0.5, 0.9))
        spot("straga", 0.303, 0.767).press(forDuration: 0.1, thenDragTo: spot("straga", 0.5, 0.03))
        marked("cjevanice", 2)
        XCTAssertTrue(title.exists)
        spot("sprijeda", 0.5, 0.03).tap()
        marked("lijeva stražnja loža", 2)
        sleep(3)
        picture("2-oznaceno")

        // ✕ on a name, the button, the card in the questionnaire
        tap("Makni cjevanice")
        tap("GOTOVO · 1")
        gone(title)
        XCTAssertTrue(app.staticTexts["Lijeva stražnja loža"].waitForExistence(timeout: 15))
        sleep(1)
        picture("3-kartica")

        // again: a short pull on the title lets it slide back, a longer one closes it (the limit is 90; slow, and still at
        // the end, so only the way counts)
        tap("Uredi")
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        marked("lijeva stražnja loža", 1)
        sleep(1)
        let high = title.frame.minY
        pull(title, 60)
        sleep(2)
        XCTAssertTrue(title.exists, "kratki povlak zatvara")
        XCTAssertEqual(title.frame.minY, high, accuracy: 1, "ne vraća se na mjesto")
        pull(title, 125)
        gone(title)

        // NE forgets it, DA starts from nothing
        tap("NE")
        XCTAssertFalse(app.buttons["Uredi"].exists)
        tap("DA")
        XCTAssertTrue(app.buttons["ZATVORI"].waitForExistence(timeout: 15))
        sleep(1)
        tap("ZATVORI")
        gone(title)
        XCTAssertTrue(app.staticTexts["Ništa nije označeno"].waitForExistence(timeout: 15))

        // the questionnaire is saved
        sleep(1)
        app.swipeUp()
        sleep(1)
        tap("GOTOVO")
        gone(app.staticTexts["DOBRO JUTRO"])
        sleep(1)
        picture("4-spremljeno")
    }

    private func spot(_ view: String, _ x: Double, _ y: Double) -> XCUICoordinate {
        let body = app.descendants(matching: .any).matching(identifier: "tijelo-" + view).firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 15), "nema tijela " + view)
        return body.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func tap(_ label: String) {
        let b = app.buttons[label].firstMatch
        XCTAssertTrue(b.waitForExistence(timeout: 15), "nema gumba " + label)
        b.tap()
    }

    private func pull(_ e: XCUIElement, _ way: CGFloat) {
        let from = e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: way)), withVelocity: .slow, thenHoldForDuration: 0.8)
    }

    /// The muscle has its name with a ✕, and the button says how many there are.
    private func marked(_ name: String, _ count: Int) {
        if !app.buttons["GOTOVO · \(count)"].waitForExistence(timeout: 15) || !app.buttons["Makni " + name].exists {
            XCTFail("nije označeno: \(name), \(count); gumbi: " + app.buttons.allElementsBoundByIndex.map { $0.label }.joined(separator: " | "))
        }
    }

    private func gone(_ e: XCUIElement) {
        let end = Date().addingTimeInterval(20)
        while e.exists && Date() < end { usleep(100_000) }
        if e.exists { XCTFail("još je tu: \(e)") }
    }

    /// The last lines of the screen: the popup covers them, nothing of the light questionnaire shows.
    private func darkAtTheBottom() -> Bool {
        guard let all = XCUIScreen.main.screenshot().image.cgImage,
              let end = all.cropping(to: CGRect(x: 0, y: all.height - 3, width: all.width, height: 3)) else { return false }
        var dot = [UInt8](repeating: 255, count: 4)
        let c = CGContext(data: &dot, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        c?.draw(end, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return dot[0] < 60 && dot[1] < 60 && dot[2] < 60
    }

    private func picture(_ name: String) {
        let phone = Int(app.windows.firstMatch.frame.width)
        let dir = URL(fileURLWithPath: "/tmp/coach-ui")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: dir.appendingPathComponent("\(phone)_\(name).png"))
    }
}
