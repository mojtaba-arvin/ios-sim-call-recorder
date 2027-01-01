import XCTest

final class AudioVaultAcceptanceUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(seedRecording: Bool = false, longRecording: Bool = false, accessibilitySize: Bool = false) {
        app.launchArguments = ["--ui-testing"]
        if seedRecording { app.launchArguments.append("--ui-testing-seed-recording") }
        if longRecording { app.launchArguments.append("--ui-testing-seed-long-recording") }
        if accessibilitySize { app.launchArguments.append("--ui-testing-accessibility-size") }
        app.launch()
    }

    private var recordingRows: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "library.recordingSummary")
    }

    private func waitForAccessibilityLabel(
        _ label: String,
        on element: XCUIElement,
        timeout: TimeInterval = 5,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", label),
            object: element
        )
        let result = XCTWaiter.wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(
            result,
            .completed,
            "Expected accessibility label to become \\(label)",
            file: file,
            line: line
        )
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

    func testSearchFiltersImportedRecordingsByDuration() {
        launch(seedRecording: true)
        let rows = recordingRows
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
    }

    func testSortAndRetentionControlsWorkWithImportedRecordings() {
        launch(seedRecording: true)
        let rows = recordingRows
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 10))

        let retentionSettings = app.descendants(matching: .any)
            .matching(identifier: "library.retentionSettingsButton").firstMatch
        XCTAssertTrue(retentionSettings.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertTrue(retentionSettings.isHittable)
        retentionSettings.tap()

        let newest = app.buttons["Newest first"]
        XCTAssertTrue(newest.waitForExistence(timeout: 5), app.debugDescription)
        newest.tap()
        XCTAssertTrue(rows.firstMatch.label.contains("duration 0:01"))

        retentionSettings.tap()
        let oldest = app.buttons["Oldest first"]
        XCTAssertTrue(oldest.waitForExistence(timeout: 5), app.debugDescription)
        oldest.tap()
        XCTAssertTrue(rows.firstMatch.label.contains("duration 0:12"))

        retentionSettings.tap()
        let longest = app.buttons["Longest first"]
        XCTAssertTrue(longest.waitForExistence(timeout: 5), app.debugDescription)
        longest.tap()
        XCTAssertTrue(rows.firstMatch.label.contains("duration 0:12"))

        retentionSettings.tap()
        let thirtyDays = app.buttons["After 30 days"]
        XCTAssertTrue(thirtyDays.waitForExistence(timeout: 5), app.debugDescription)
        thirtyDays.tap()
        XCTAssertTrue(app.staticTexts["Retention: automatically delete recordings after 30 days."]
            .waitForExistence(timeout: 5))

        retentionSettings.tap()
        let never = app.buttons["Never"]
        XCTAssertTrue(never.waitForExistence(timeout: 5), app.debugDescription)
        never.tap()
        XCTAssertTrue(app.staticTexts["Retention: keep recordings until you delete them."]
            .waitForExistence(timeout: 5))
    }

    func testPlaybackCanStartPauseAndResumeForImportedRecording() {
        // XCTest accessibility snapshots can take longer than a short audio clip.
        // Use a dedicated long fixture so resume-state assertions test the control,
        // not whether the 12-second fixture finishes during automation overhead.
        launch(seedRecording: true, longRecording: true)
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        XCTAssertTrue(search.isHittable)
        search.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        search.typeText("2:00")

        let row = recordingRows.firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertTrue(row.label.contains("duration 2:00"))

        let play = app.buttons["library.recordingPlaybackButton"]
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap()

        let playbackToggle = app.buttons["library.playbackToggleButton"]
        XCTAssertTrue(playbackToggle.waitForExistence(timeout: 5))
        waitForAccessibilityLabel("Pause playback", on: playbackToggle)

        // Pause immediately: the seeded clip is intentionally short, and extra
        // accessibility-tree queries here can consume most of its playback time.
        playbackToggle.tap()
        waitForAccessibilityLabel("Resume playback", on: playbackToggle)

        playbackToggle.tap()
        waitForAccessibilityLabel("Pause playback", on: playbackToggle)

        let status = app.descendants(matching: .any)
            .matching(identifier: "library.status").firstMatch
        XCTAssertTrue(status.label.contains("Playing selected recording"))
    }

    func testOutgoingShareSheetCanBeOpenedAndDismissedWithoutDeletingRecording() {
        launch(seedRecording: true)
        let summary = recordingRows.firstMatch
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        let share = app.buttons["library.shareButton"].firstMatch
        XCTAssertTrue(share.waitForExistence(timeout: 5))
        XCTAssertTrue(share.isEnabled)
        share.tap()

        // ActivityListView is an internal UIKit implementation detail and is
        // not exposed consistently across simulator device families. Assert
        // the actual user-visible share actions instead.
        let copyAction = app.buttons["Copy"].firstMatch
        XCTAssertTrue(copyAction.waitForExistence(timeout: 10), app.debugDescription)
        let saveToFilesAction = app.buttons["Save to Files"].firstMatch
        XCTAssertTrue(saveToFilesAction.waitForExistence(timeout: 5), app.debugDescription)

        app.swipeDown()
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
