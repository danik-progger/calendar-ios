import XCTest

final class CalendarFlowTests: XCTestCase {
    @MainActor private func launchAccountCalendar() throws -> XCUIApplication {
        guard let email = ProcessInfo.processInfo.environment["CALENDAR_UI_TEST_ACCOUNT_EMAIL"], !email.isEmpty else {
            throw XCTSkip("Set CALENDAR_UI_TEST_ACCOUNT_EMAIL to the disposable account signed in on this simulator.")
        }
        let app = XCUIApplication()
        app.launch()
        let account = app.buttons["Calendar account"]
        try XCTSkipUnless(account.waitForExistence(timeout: 10), "Sign in to the test account before running these tests.")
        XCTAssertTrue(account.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        account.tap()
        try XCTSkipUnless(app.staticTexts[email].waitForExistence(timeout: 5), "The signed-in account differs from the test account.")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.5)).tap()
        let today = app.buttons["Today"]
        XCTAssertTrue(today.waitForExistence(timeout: 5))
        today.tap()
        return app
    }

    @MainActor func testSignedOutCalendarRequiresAccount() throws {
        let app = XCUIApplication()
        app.launchArguments = ["--demo"]
        app.launch()
        let signIn = app.buttons["Continue with Google"]
        if !signIn.waitForExistence(timeout: 10) {
            try XCTSkipIf(app.buttons["Calendar account"].exists, "Run this test on a signed-out simulator.")
        }
        XCTAssertTrue(signIn.exists)
        XCTAssertFalse(app.buttons["Today"].exists)
    }

    @MainActor func testSwipeAndMoveWithoutBottomEdgeResize() throws {
        let app = try launchAccountCalendar()
        XCTAssertFalse(app.buttons["Day"].exists)
        let title = app.textFields["Event title"]
        if !app.buttons["3-day"].exists {
            let header = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Add all-day event on")).firstMatch
            let today = header.label
            let right = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.86))
            let left = app.coordinate(withNormalizedOffset: CGVector(dx: 0.22, dy: 0.86))
            right.press(forDuration: 0.05, thenDragTo: left)
            XCTAssertNotEqual(header.label, today)
            XCTAssertFalse(title.exists, "Swiping to the next day opened the event editor")
            left.press(forDuration: 0.05, thenDragTo: right)
            XCTAssertEqual(header.label, today)
            XCTAssertFalse(title.exists, "Swiping to the previous day opened the event editor")
        }

        app.buttons["Add event"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertTrue((title.value as? String ?? "").isEmpty || title.value as? String == "Event title")
        let event = "Drag " + String(UUID().uuidString.prefix(6))
        title.tap()
        title.typeText(event)
        app.buttons["Save"].tap()
        XCTAssertFalse(title.exists)
        let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", event + ",")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        let original = card.label
        let grip = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
        grip.press(forDuration: 0.45, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: 65)))
        XCTAssertFalse(app.textFields["Event title"].exists)
        XCTAssertTrue(card.waitForExistence(timeout: 3))
        XCTAssertNotEqual(card.label, original)
        let moved = card.label
        XCTAssertTrue(card.isHittable)
        let bottomEdge = app.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: card.frame.midX - app.frame.minX, dy: card.frame.maxY - app.frame.minY - 3)
        )
        bottomEdge.press(forDuration: 0.05, thenDragTo: bottomEdge.withOffset(CGVector(dx: 0, dy: 65)))
        app.terminate()
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        XCTAssertEqual(card.label, moved)
        card.tap()
        app.buttons["Delete event"].tap()
        XCTAssertTrue(app.buttons["Undo"].waitForExistence(timeout: 3))
    }

    @MainActor func testPhoneEditorStaysInPlaceWhenKeyboardOpens() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone)
        let app = try launchAccountCalendar()
        app.buttons["Add event"].tap()

        let title = app.textFields["Event title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let initialY = title.frame.minY
        XCTAssertLessThan(initialY, app.frame.height / 3)

        let description = app.descendants(matching: .any).matching(identifier: "Description").firstMatch
        description.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 5))
        XCTAssertEqual(title.frame.minY, initialY, accuracy: 1)
        let save = app.buttons["Save"]
        XCTAssertTrue(save.isHittable)
        XCTAssertLessThanOrEqual(save.frame.maxY, keyboard.frame.minY)
        app.buttons["Cancel"].tap()
        XCTAssertFalse(title.exists)
    }

    @MainActor func testEventDropdowns() throws {
        let app = try launchAccountCalendar()
        app.buttons["Add event"].tap()

        let calendar = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Calendar, ")).firstMatch
        XCTAssertTrue(calendar.waitForExistence(timeout: 5))
        calendar.tap()
        let personal = app.buttons["Personal"]
        XCTAssertTrue(personal.isHittable)
        let birthdays = app.buttons["Birthdays"]
        XCTAssertEqual(birthdays.frame.minX, calendar.frame.minX + 6, accuracy: 2)
        let gap = birthdays.frame.minY - calendar.frame.maxY
        XCTAssertTrue((5...20).contains(gap))
        personal.tap()
        XCTAssertTrue(app.buttons["Calendar, Personal"].exists)
        XCTAssertFalse(personal.exists)

        for label in ["Start time", "End time"] {
            let suggestions = app.buttons["\(label) suggestions"]
            suggestions.tap()
            let options = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{2}:[0-9]{2}"))
            let visible = options.allElementsBoundByIndex.filter(\.isHittable)
            XCTAssertGreaterThan(visible.count, 1)
            guard let option = visible.dropFirst().first else { return }
            let time = option.label
            option.tap()
            XCTAssertEqual(app.textFields[label].value as? String, time)
            XCTAssertFalse(option.exists)
        }
    }

    @MainActor func testDateDropdownAnchorsToEditorAndSelectsAnotherMonth() throws {
        let app = try launchAccountCalendar()
        app.buttons["Add event"].tap()

        let date = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Date, ")).firstMatch
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        date.tap()
        let next = app.buttons["Next month"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertEqual(next.frame.maxX - date.frame.minX, 240, accuracy: 4)
        XCTAssertGreaterThan(next.frame.minY, date.frame.maxY)

        let fifteenth = app.buttons.matching(NSPredicate(format: "label MATCHES %@", ".+, .+ 15, [0-9]{4}")).firstMatch
        XCTAssertTrue(fifteenth.isHittable)
        let originalDay = fifteenth.label
        next.tap()
        let chosenDay = fifteenth.label
        XCTAssertNotEqual(chosenDay, originalDay)
        fifteenth.tap()
        XCTAssertFalse(next.exists)
        XCTAssertEqual(date.label, "Date\(chosenDay.drop(while: { $0 != "," }))")

        date.tap()
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        app.textFields["Event title"].tap()
        XCTAssertFalse(next.exists)
        XCTAssertTrue(date.exists)
    }

    @MainActor func testCreateDeleteUndoAndReload() throws {
        let app = try launchAccountCalendar()
        app.buttons["Add event"].tap()
        let title = app.textFields["Event title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        let description = app.descendants(matching: .any).matching(identifier: "Description").firstMatch
        XCTAssertTrue(description.exists)
        XCTAssertGreaterThanOrEqual(app.buttons["Save"].frame.minY, description.frame.maxY)
        XCTAssertGreaterThanOrEqual(app.buttons["Cancel"].frame.minY, description.frame.maxY)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["Add a title to save this event."].exists)
        title.tap()
        let event = "Parity " + String(UUID().uuidString.prefix(6))
        title.typeText(event)
        app.buttons["All day"].tap()
        app.buttons["Save"].tap()
        let card = app.buttons["\(event), all day"]
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(card.waitForExistence(timeout: 5))
        card.tap()
        app.buttons["Delete event"].tap()
        let undo = app.buttons["Undo"]
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
        undo.tap()
        XCTAssertTrue(card.waitForExistence(timeout: 4))
        card.tap()
        app.buttons["Delete event"].tap()
        XCTAssertTrue(undo.waitForExistence(timeout: 3))
    }

    @MainActor func testTappingTimeTextOpensSuggestions() throws {
        let app = try launchAccountCalendar()
        app.buttons["Add event"].tap()

        let start = app.textFields["Start time"]
        let end = app.textFields["End time"]
        let options = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "[0-9]{2}:[0-9]{2}"))
        start.tap()
        XCTAssertTrue(options.firstMatch.waitForExistence(timeout: 5))
        end.tap()
        let later = app.buttons["10:30"]
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        later.tap()
        XCTAssertEqual(end.value as? String, "10:30")
        XCTAssertFalse(options.firstMatch.exists)

        end.tap()
        XCTAssertTrue(later.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.exists)
    }
}
