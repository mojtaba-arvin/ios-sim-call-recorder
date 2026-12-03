import XCTest

final class AudioVaultAcceptanceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(seedRecording: Bool = false, accessibilitySize: Bool = false) {
        app.launchArguments = ["--ui-testing"]
        if seedRecording {
            app.launchArguments.append("--ui-testing-seed-recording")
        }
        if accessibilitySize {
            app.launchArguments.append("--ui-testing-accessibility-size")
        }
        app.launch()
    }

    func testInitialLibraryExposesAccessibleImportAndStatus() {
        launch()

        let importButton = app.buttons["library.importButton"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        XCTAssertEqual(importButton.label, "Import Audio File")
        XCTAssertTrue(importButton.isHittable)
        XCTAssertTrue(app.staticTexts["library.status"].exists)
        XCTAssertTrue(app.staticTexts["No recordings yet"].exists)
    }

    func testSearchAndSortControlsAreAvailableForImportedRecording() {
        launch(seedRecording: true)

        let rows = app.descendants(matching: .any)
            .matching(identifier: "library.recordingSummary")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))
        XCTAssertEqual(rows.count, 2)
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("duration 0:01"))

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("0:02")
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.firstMatch.label.contains("duration 0:02"))
        search.buttons["Clear text"].tap()
        XCTAssertEqual(rows.count, 2)

        app.buttons["Recording retention settings"].tap()
        let sortPicker = app.buttons["Sort recordings"]
        XCTAssertTrue(sortPicker.waitForExistence(timeout: 5))
        sortPicker.tap()
        let oldest = app.buttons["Oldest first"]
        XCTAssertTrue(oldest.waitForExistence(timeout: 5))
        oldest.tap()
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("duration 0:02"))

        app.buttons["Recording retention settings"].tap()
        sortPicker.tap()
        let longest = app.buttons["Longest first"]
        XCTAssertTrue(longest.waitForExistence(timeout: 5))
        longest.tap()
        XCTAssertTrue(rows.element(boundBy: 0).label.contains("duration 0:02"))

        app.buttons["Recording retention settings"].tap()
        let retentionPicker = app.buttons["Automatically delete recordings"]
        XCTAssertTrue(retentionPicker.waitForExistence(timeout: 5))
        retentionPicker.tap()
        let never = app.buttons["Never"]
        XCTAssertTrue(never.waitForExistence(timeout: 5))
        never.tap()
        XCTAssertEqual(rows.count, 2)
    }

    func testOutgoingShareSheetCanBeOpenedAndDismissedWithoutDeletingRecording() {
        launch(seedRecording: true)

        let summary = app.descendants(matching: .any)
            .matching(identifier: "library.recordingSummary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10))

        let share = app.buttons["library.shareButton"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()

        let activityList = app.descendants(matching: .any).matching(identifier: "ActivityListView").firstMatch
        XCTAssertTrue(activityList.waitForExistence(timeout: 10))
        activityList.swipeDown()

        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["library.shareButton"].firstMatch.exists)
    }

    func testAccessibilityDynamicTypeKeepsPrimaryImportActionReachable() {
        launch(seedRecording: true, accessibilitySize: true)

        let importButton = app.buttons["library.importButton"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        XCTAssertTrue(importButton.isHittable)

        let summary = app.descendants(matching: .any)
            .matching(identifier: "library.recordingSummary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(summary.label.contains("duration"))
        XCTAssertTrue(summary.label.contains("size"))
    }
}
