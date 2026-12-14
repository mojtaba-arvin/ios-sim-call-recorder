import Foundation
import XCTest
@testable import GhifMobileClient

final class GhifSharedContractFixtureTests: XCTestCase {
    // GHif stable Mobile Client API v1.0.0, merged in commit
    // 615e84122ec9cdcd788097c3677f2c48e50204a5.
    func testSharedFixturePinsStableContractAndRecordingRoutes() throws {
        let fixtureURL = try XCTUnwrap(
            Bundle.module.url(forResource: "mobile-client-api-v1", withExtension: "json")
        )
        let root = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: fixtureURL)) as? [String: Any]
        )
        XCTAssertEqual(root["contract_version"] as? String, "1.0.0")
        let fixtures = try XCTUnwrap(root["fixtures"] as? [[String: Any]])
        let byName = Dictionary(
            uniqueKeysWithValues: try fixtures.map { fixture -> (String, [String: Any]) in
                (try XCTUnwrap(fixture["name"] as? String), fixture)
            }
        )

        let expected = [
            "recording-upload-create-request",
            "recording-upload-create-response",
            "recording-upload-part-request",
            "recording-upload-part-response",
            "recording-upload-status-response",
            "recording-upload-finalize-response",
            "recording-processing-pending-response",
            "recording-processing-completed-response",
            "recording-processing-result-pending-response",
            "recording-processing-result-completed-response"
        ]
        XCTAssertTrue(Set(expected).isSubset(of: Set(byName.keys)))

        let create = try XCTUnwrap(byName["recording-upload-create-request"])
        XCTAssertEqual(create["method"] as? String, "POST")
        XCTAssertEqual(create["path"] as? String, "/v1/recordings/uploads")
        let createBody = try XCTUnwrap(create["body"] as? [String: Any])
        XCTAssertEqual(createBody["content_type"] as? String, "audio/wav")
        XCTAssertGreaterThan(createBody["expected_size"] as? Int ?? 0, 0)

        let part = try XCTUnwrap(byName["recording-upload-part-request"])
        XCTAssertEqual(part["method"] as? String, "PUT")
        let partHeaders = try XCTUnwrap(part["headers"] as? [String: String])
        XCTAssertEqual(partHeaders["Content-Type"], "application/octet-stream")

        let completed = try XCTUnwrap(byName["recording-processing-result-completed-response"])
        let completedBody = try XCTUnwrap(completed["body"] as? [String: Any])
        XCTAssertEqual(completedBody["state"] as? String, "completed")
        let transcript = try XCTUnwrap(completedBody["result"] as? [String: Any])
        XCTAssertFalse((transcript["text"] as? String ?? "").isEmpty)
    }
}
