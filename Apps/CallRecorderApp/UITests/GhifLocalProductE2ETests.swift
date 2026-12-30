import XCTest

private struct GhifLocalOTPBridgeConfiguration: Decodable, Sendable {
    let url: String
    let token: String
}

private struct GhifLocalAuthFixture: Decodable, Sendable {
    let challengeID: String
    let otp: String
    let phone: String

    private enum CodingKeys: String, CodingKey {
        case challengeID = "challenge_id"
        case otp
        case phone
    }
}

private struct GhifLocalAuthContext: Sendable {
    let fixture: GhifLocalAuthFixture
    let bridgeURL: URL
    let bridgeToken: String
}

final class GhifLocalProductE2ETests: XCTestCase {
    private func loadLocalAuthFixture() async throws -> GhifLocalAuthContext {
        guard let configURL = Bundle(for: Self.self).url(
            forResource: "ghif-local-otp-bridge",
            withExtension: "json"
        ) else {
            if ProcessInfo.processInfo.environment["GHIF_LOCAL_PRODUCT_E2E_REQUIRED"] == "1" {
                throw NSError(
                    domain: "GhifLocalProductE2E",
                    code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "The just-in-time local OTP bridge configuration is missing."]
                )
            }
            throw XCTSkip("The live Ghif OTP flow runs only in the dedicated Product E2E workflow.")
        }
        let config = try JSONDecoder().decode(
            GhifLocalOTPBridgeConfiguration.self,
            from: Data(contentsOf: configURL)
        )
        guard let endpoint = URL(string: config.url) else {
            throw NSError(
                domain: "GhifLocalProductE2E",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: "The local OTP bridge URL is invalid."]
            )
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 180
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(
                domain: "GhifLocalProductE2E",
                code: status,
                userInfo: [NSLocalizedDescriptionKey: "The just-in-time local OTP bridge returned HTTP \(status)."]
            )
        }
        let fixture = try JSONDecoder().decode(GhifLocalAuthFixture.self, from: data)
        guard UUID(uuidString: fixture.challengeID) != nil,
              fixture.otp.range(of: "^[0-9]{6}$", options: .regularExpression) != nil,
              !fixture.phone.isEmpty else {
            throw NSError(
                domain: "GhifLocalProductE2E",
                code: 3,
                userInfo: [NSLocalizedDescriptionKey: "The local OTP bridge returned an invalid fixture."]
            )
        }
        return GhifLocalAuthContext(fixture: fixture, bridgeURL: endpoint, bridgeToken: config.token)
    }

    private func startProcessingServices(using context: GhifLocalAuthContext) async throws {
        guard var components = URLComponents(url: context.bridgeURL, resolvingAgainstBaseURL: false) else {
            throw NSError(
                domain: "GhifLocalProductE2E",
                code: 4,
                userInfo: [NSLocalizedDescriptionKey: "The local processing-start bridge URL is invalid."]
            )
        }
        components.path = "/start-processing"
        guard let endpoint = components.url else {
            throw NSError(
                domain: "GhifLocalProductE2E",
                code: 5,
                userInfo: [NSLocalizedDescriptionKey: "The local processing-start bridge URL is invalid."]
            )
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.setValue("Bearer \(context.bridgeToken)", forHTTPHeaderField: "Authorization")
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 660
        let (_, response) = try await URLSession.shared.data(for: request)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw NSError(
                domain: "GhifLocalProductE2E",
                code: status,
                userInfo: [NSLocalizedDescriptionKey: "Deferred GHif/VoxPipe processing startup returned HTTP \(status)."]
            )
        }
    }

    @MainActor
    private func openGhifAccount(in app: XCUIApplication) {
        let settings = app.buttons["library.retentionSettingsButton"]
        XCTAssertTrue(settings.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertFalse(settings.frame.isEmpty, app.debugDescription)
        settings.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()

        let account = app.buttons["Ghif Account & Telemetry"]
        XCTAssertTrue(account.waitForExistence(timeout: 5), app.debugDescription)
        account.tap()
    }

    @MainActor
    func testNativeSimulatorUploadsRealVoxPipeAudioAndRestoresTranscriptAfterRestart() async throws {
        // Fetch the short-lived fixture off the UI actor; XCTest UI work is isolated below.
        let context = try await loadLocalAuthFixture()
        try await runProductFlow(with: context)
    }

    @MainActor
    private func runProductFlow(with context: GhifLocalAuthContext) async throws {
        let fixture = context.fixture
        // The real five-minute GHif OTP is created only after XCTest has started.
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

        // Keep the expensive VoxPipe/processing services stopped during Simulator boot and OTP.
        // Start them only after the native app has submitted its OTP verification.
        try await startProcessingServices(using: context)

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
