import XCTest

final class AudioVaultAcceptanceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(seedRecording: Bool = false, accessibilitySize: Bool = false) {
        app.launchArguments = ["--ui-testing"]
        if seedRecording { app.launchArguments.append("--ui-testing-seed-recording") }
        if accessibilitySize { app.launchArguments.append("--ui-testing-accessibility-size") }
        app.launch()
    }

    func testInitialLibraryExposesAccessibleImportAndStatus() {
        launch()
        let importButton = app.buttons["library.importButton"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        XCTAssertEqual(importButton.label, "Import Audio File")
        XCTAssertTrue(importButton.isHittable)

        let status = app.descendants(matching: .any)
            .matching(identifier: "library.status").firstMatch
        XCTAssertTrue(status.exists)
        XCTAssertTrue(status.label.contains("Import an audio file exported"))
        XCTAssertTrue(app.staticTexts["No recordings yet"].exists)
    }

    func testSearchAndSortControlsAreAvailableForImportedRecording() {
        launch(seedRecording: true)
        let rows = app.descendants(matching: .any)
            .matching(identifier: "library.recordingSummary")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(search.isHittable)
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        search.typeText("0:12")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(rows.firstMatch.label.contains("duration 0:12"))

        search.buttons["Clear text"].tap()
        search.typeText("0:01")
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(rows.firstMatch.label.contains("duration 0:01"))
        search.buttons["Clear text"].tap()
        let cancelSearch = app.buttons["Cancel"]
        XCTAssertTrue(cancelSearch.waitForExistence(timeout: 5))
        cancelSearch.tap()
        // Submit through the keyboard control when it remains visible; tapping the
        // search-bar Cancel button may already have dismissed keyboard focus.
        let submitSearch = app.keyboards.buttons["Search"]
        if submitSearch.waitForExistence(timeout: 2) {
            submitSearch.tap()
        } else {
            app.staticTexts["Call Recordings"].tap()
        }
        XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2))

        let retentionSettings = app.buttons["library.retentionSettingsButton"]
        XCTAssertTrue(retentionSettings.waitForExistence(timeout: 5))
        XCTAssertTrue(retentionSettings.isHittable)
        retentionSettings.tap()
        let sortPicker = app.buttons["Sort recordings"]
        XCTAssertTrue(sortPicker.waitForExistence(timeout: 5))
        sortPicker.tap()
        let oldest = app.buttons["Oldest first"]
        XCTAssertTrue(oldest.waitForExistence(timeout: 5))
        oldest.tap()
        XCTAssertTrue(rows.firstMatch.label.contains("duration 0:12"))

        retentionSettings.tap()
        sortPicker.tap()
        let longest = app.buttons["Longest first"]
        XCTAssertTrue(longest.waitForExistence(timeout: 5))
        longest.tap()
        XCTAssertTrue(rows.firstMatch.label.contains("duration 0:12"))

        retentionSettings.tap()
        let retentionPicker = app.buttons["Automatically delete recordings"]
        XCTAssertTrue(retentionPicker.waitForExistence(timeout: 5))
        retentionPicker.tap()
        let never = app.buttons["Never"]
        XCTAssertTrue(never.waitForExistence(timeout: 5))
        never.tap()
    }

    func testPlaybackCanStartPauseAndResumeForImportedRecording() {
        launch(seedRecording: true)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(search.isHittable)
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        search.typeText("0:12")

        let row = app.descendants(matching: .any)
            .matching(identifier: "library.recordingSummary").firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("duration 0:12"))

        let play = app.buttons["library.recordingPlaybackButton"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap()

        let playbackToggle = app.buttons["library.playbackToggleButton"]
        XCTAssertTrue(playbackToggle.waitForExistence(timeout: 5))
        XCTAssertEqual(playbackToggle.label, "Pause playback")
        let status = app.descendants(matching: .any)
            .matching(identifier: "library.status").firstMatch
        XCTAssertTrue(status.label.contains("Playing selected recording"))

        playbackToggle.tap()
        XCTAssertEqual(playbackToggle.label, "Resume playback")
        playbackToggle.tap()
        let pauseAgain = app.buttons.matching(
            NSPredicate(format: "identifier == %@ AND label == %@", "library.playbackToggleButton", "Pause playback")
        ).firstMatch
        XCTAssertTrue(pauseAgain.waitForExistence(timeout: 5))
    }

    func testOutgoingShareSheetCanBeOpenedAndDismissedWithoutDeletingRecording() {
        launch(seedRecording: true)
        let summary = app.descendants(matching: .any)
            .matching(identifier: "library.recordingSummary").firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        let share = app.buttons["library.shareButton"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        share.tap()
        let activityList = app.descendants(matching: .any)
            .matching(identifier: "ActivityListView").firstMatch
        XCTAssertTrue(activityList.waitForExistence(timeout: 10))
        activityList.swipeDown()
        XCTAssertTrue(summary.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["library.shareButton"].firstMatch.exists)
    }

    func testAccessibilityDynamicTypeKeepsPrimaryImportActionReachable() {
        launch(accessibilitySize: true)
        let importButton = app.buttons["library.importButton"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 10))
        XCTAssertTrue(importButton.isHittable)
        let status = app.descendants(matching: .any)
            .matching(identifier: "library.status").firstMatch
        XCTAssertTrue(status.waitForExistence(timeout: 5))
        XCTAssertFalse(importButton.frame.intersects(status.frame))
    }
}
