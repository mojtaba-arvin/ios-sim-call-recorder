import CryptoKit
import Foundation
import XCTest
@testable import GhifMobileClient

final class GhifTelemetryStableContractTests: XCTestCase {
    func testImmutableGhifTelemetryV1SourcesAndFixtureMatchTheClientModel() throws {
        let pin = try jsonResource("mobile-telemetry-v1-contract-pin")
        XCTAssertEqual(pin["contract_version"] as? String, "1.0.0")
        XCTAssertEqual(pin["source_repository"] as? String, "mojtaba-arvin/ghif")
        XCTAssertEqual(pin["source_commit"] as? String, "80f78050beb83106b81dbf93b3643e326742db3c")
        XCTAssertEqual(pin["endpoint_path"] as? String, "/v1/telemetry/events")
        XCTAssertEqual(pin["max_events_per_batch"] as? Int, 50)
        XCTAssertEqual(pin["max_body_bytes"] as? Int, 65_536)
        XCTAssertEqual(pin["enabled_by_default"] as? Bool, false)

        let openAPI = try resourceData("MOBILE_TELEMETRY_V1")
        let schema = try resourceData("MOBILE_TELEMETRY_EVENT_V1.schema")
        let fixture = try resourceData("mobile-telemetry-v1-valid-batch")
        XCTAssertEqual(gitBlobSHA(openAPI), pin["openapi_blob_sha"] as? String)
        XCTAssertEqual(gitBlobSHA(schema), pin["event_schema_blob_sha"] as? String)
        XCTAssertEqual(gitBlobSHA(fixture), pin["valid_batch_fixture_blob_sha"] as? String)

        let openAPIText = try XCTUnwrap(String(data: openAPI, encoding: .utf8))
        XCTAssertTrue(openAPIText.contains("version: 1.0.0"))
        XCTAssertTrue(openAPIText.contains("/v1/telemetry/events:"))

        let schemaRoot = try XCTUnwrap(
            JSONSerialization.jsonObject(with: schema) as? [String: Any]
        )
        let definitions = try XCTUnwrap(schemaRoot["$defs"] as? [String: Any])
        let expected = [
            "AppOpenedEvent": GhifTelemetryEventType.appOpened,
            "RecordingStartedEvent": GhifTelemetryEventType.recordingStarted,
            "RecordingSavedEvent": GhifTelemetryEventType.recordingSaved,
            "RecordingFailedEvent": GhifTelemetryEventType.recordingFailed,
            "PushPermissionChangedEvent": GhifTelemetryEventType.pushPermissionChanged
        ]
        let actualEventDefinitions = Set(definitions.keys.filter { $0.hasSuffix("Event") })
        XCTAssertEqual(actualEventDefinitions, Set(expected.keys))

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let batch = try decoder.decode(GhifTelemetryBatch.self, from: fixture)
        XCTAssertEqual(batch.schemaVersion, 1)
        XCTAssertEqual(batch.events.count, 2)

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let encoded = try encoder.encode(batch)
        let encodedRoot = try XCTUnwrap(
            JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        )
        XCTAssertEqual(encodedRoot["schema_version"] as? Int, 1)
        let encodedEvents = try XCTUnwrap(encodedRoot["events"] as? [[String: Any]])
        for event in encodedEvents {
            let eventType = try XCTUnwrap(event["event_type"] as? String)
            let definitionName = try XCTUnwrap(expected.first { $0.value.rawValue == eventType }?.key)
            let definition = try XCTUnwrap(definitions[definitionName] as? [String: Any])
            let required = try XCTUnwrap(definition["required"] as? [String])
            XCTAssertEqual(Set(event.keys), Set(required))
            let properties = try XCTUnwrap(event["properties"] as? [String: Any])
            let eventProperties = try XCTUnwrap(
                definition["properties"] as? [String: Any]
            )
            let propertySchema = try XCTUnwrap(eventProperties["properties"] as? [String: Any])
            let propertyDefinitions = try XCTUnwrap(propertySchema["properties"] as? [String: Any])
            XCTAssertEqual(Set(properties.keys), Set(propertyDefinitions.keys))
            XCTAssertFalse(event.keys.contains("user_id"))
            XCTAssertFalse(event.keys.contains("device_id"))
            XCTAssertFalse(event.keys.contains("phone_number"))
        }
    }

    private func resourceData(_ name: String) throws -> Data {
        let url = try XCTUnwrap(
            Bundle.module.url(forResource: name, withExtension: name == "MOBILE_TELEMETRY_V1" ? "yaml" : (name == "MOBILE_TELEMETRY_EVENT_V1.schema" ? "json" : "json"))
        )
        return try Data(contentsOf: url)
    }

    private func jsonResource(_ name: String) throws -> [String: Any] {
        try XCTUnwrap(
            JSONSerialization.jsonObject(with: resourceData(name)) as? [String: Any]
        )
    }

    private func gitBlobSHA(_ data: Data) -> String {
        var payload = Data("blob \(data.count)\0".utf8)
        payload.append(data)
        return Insecure.SHA1.hash(data: payload).map { String(format: "%02x", $0) }.joined()
    }
}
