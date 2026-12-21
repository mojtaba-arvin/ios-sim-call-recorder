import XCTest

private struct GhifLocalAuthFixture: Decodable {
    let challengeID: String
    let otp: String
    let phone: String

    private enum CodingKeys: String, CodingKey {
        case challengeID = "challenge_id"
        case otp
        case phone
    }
}

final class GhifLocalProductE2ETests: XCTestCase {
    private func openGhifAccount(in app: XCUIApplication) {
        let settings = app.buttons["library.retentionSettingsButton"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(settings.frame.isEmpty, app.debugDescription)
        settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let account = app.buttons["Ghif Account & Telemetry"]
        XCTAssertTrue(account.waitForExistence(timeout: 5), app.debugDescription)
        account.tap()
    }

    func testNativeSimulatorUploadsRealVoxPipeAudioAndRestoresTranscriptAfterRestart() throws {
        guard let fixtureURL = Bundle(for: Self.self).url(
            forResource: "ghif-local-auth",
            withExtension: "json"
        ) else {
            throw XCTSkip("Live GHif product credentials are supplied only by the local product E2E workflow.")
        }
        let fixture = try JSONDecoder().decode(
            GhifLocalAuthFixture.self,
            from: Data(contentsOf: fixtureURL)
        )
        XCTAssertNotNil(UUID(uuidString: fixture.challengeID))
        XCTAssertTrue(fixture.otp.range(of: "^[0-9]{6}$", options: .regularExpression) != nil)

        let app = XCUIApplication()
        app.launchArguments = ["--ui-testing", "--ghif-live-product-e2e"]
        app.launchEnvironment["GHIF_LOCAL_CHALLENGE_ID"] = fixture.challengeID
        app.launchEnvironment["GHIF_LOCAL_PHONE"] = fixture.phone
        app.launch()

        let allowLocalNetwork = app.alerts.buttons["Allow"]
        if allowLocalNetwork.waitForExistence(timeout: 3) {
            allowLocalNetwork.tap()
        }

        openGhifAccount(in: app)
        let phone = app.textFields["ghif.phoneNumber"]
        XCTAssertTrue(phone.waitForExistence(timeout: 10), app.debugDescription)
        let phoneExpectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", fixture.phone),
            object: phone
        )
        XCTAssertEqual(XCTWaiter.wait(for: [phoneExpectation], timeout: 10), .completed)

        let requestCode = app.buttons["ghif.requestOTP"]
        let requestEnabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"),
            object: requestCode
        )
        XCTAssertEqual(XCTWaiter.wait(for: [requestEnabled], timeout: 10), .completed)
        XCTAssertTrue(requestCode.isHittable)
        requestCode.tap()

        let code = app.secureTextFields["ghif.otpCode"]
        XCTAssertTrue(code.waitForExistence(timeout: 10), app.debugDescription)
        code.tap()
        code.typeText(fixture.otp)
        let verifyCode = app.buttons["ghif.verifyOTP"]
        let verifyEnabled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "isEnabled == true"),
            object: verifyCode
        )
        XCTAssertEqual(XCTWaiter.wait(for: [verifyEnabled], timeout: 10), .completed)
        verifyCode.tap()

        let transcript = app.staticTexts["ghif.transcriptResult"]
        let refresh = app.buttons["ghif.refreshTranscript"]
        let transcriptDeadline = Date().addingTimeInterval(240)
        while Date() < transcriptDeadline && !transcript.exists {
            if refresh.exists && refresh.isHittable {
                refresh.tap()
            }
            _ = transcript.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(
            transcript.exists,
            "The native Ghif app did not render the real VoxPipe transcript.\n\(app.debugDescription)"
        )
        let firstTranscript = transcript.label.lowercased()
        XCTAssertTrue(firstTranscript.contains("local"), firstTranscript)
        XCTAssertTrue(firstTranscript.contains("speech"), firstTranscript)
        XCTAssertTrue(firstTranscript.contains("hello"), firstTranscript)
        XCTAssertTrue(firstTranscript.contains("world"), firstTranscript)
        XCTAssertTrue(firstTranscript.contains("test"), firstTranscript)

        let completed = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS %@", "Processing: completed")
        ).firstMatch
        XCTAssertTrue(completed.exists, app.debugDescription)

        app.terminate()
        let relaunched = XCUIApplication()
        relaunched.launchArguments = ["--ui-testing"]
        relaunched.launch()
        openGhifAccount(in: relaunched)

        let restoredTranscript = relaunched.staticTexts["ghif.transcriptResult"]
        XCTAssertTrue(
            restoredTranscript.waitForExistence(timeout: 90),
            "The Ghif transcript was not restored from the persisted session/recording after app restart.\n\(relaunched.debugDescription)"
        )
        XCTAssertEqual(restoredTranscript.label.lowercased(), firstTranscript)
        print("GHIF_IOS_PRODUCT_E2E_PASSED")
    }
}
