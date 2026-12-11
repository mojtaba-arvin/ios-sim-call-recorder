import Foundation
import XCTest
@testable import CallRecorder

final class ShareImportInboxTests: XCTestCase {
    private var temporaryRoot: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        temporaryRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShareImportInboxTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: temporaryRoot,
            withIntermediateDirectories: true
        )
    }

    override func tearDownWithError() throws {
        if let temporaryRoot {
            try? FileManager.default.removeItem(at: temporaryRoot)
        }
        try super.tearDownWithError()
    }

    func testEnqueuePublishesOnlyCompleteAudioAndRemoveClearsQueue() throws {
        let source = temporaryRoot.appendingPathComponent("fixture.wav")
        let payload = Data([0x52, 0x49, 0x46, 0x46, 0x01, 0x02, 0x03, 0x04])
        try payload.write(to: source)
        let inbox = ShareImportInbox(containerURL: temporaryRoot, protectFiles: false)

        let item = try inbox.enqueue(from: source)
        let pending = try inbox.pendingItems()

        XCTAssertEqual(pending, [item])
        XCTAssertEqual(try Data(contentsOf: inbox.fileURL(for: item)), payload)
        XCTAssertTrue(FileManager.default.fileExists(
            atPath: temporaryRoot.appendingPathComponent("IncomingShares")
                .appendingPathComponent(item.id.uuidString)
                .appendingPathExtension("json").path
        ))

        inbox.remove(item)
        XCTAssertTrue(try inbox.pendingItems().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testUnsupportedFileIsRejectedWithoutQueueArtifacts() throws {
        let source = temporaryRoot.appendingPathComponent("notes.txt")
        try Data("not audio".utf8).write(to: source)
        let inbox = ShareImportInbox(containerURL: temporaryRoot, protectFiles: false)

        XCTAssertThrowsError(try inbox.enqueue(from: source))
        XCTAssertTrue(try inbox.pendingItems().isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path))
    }

    func testOrphanedAudioFromInterruptedHandoffIsRemoved() throws {
        let inbox = ShareImportInbox(containerURL: temporaryRoot, protectFiles: false)
        let directory = temporaryRoot.appendingPathComponent("IncomingShares", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let orphan = directory.appendingPathComponent("orphan.wav")
        try Data([1, 2, 3]).write(to: orphan)

        XCTAssertTrue(try inbox.pendingItems().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphan.path))
    }

    func testEmptyAudioFileIsRejectedWithoutQueueArtifacts() throws {
        let source = temporaryRoot.appendingPathComponent("empty.m4a")
        try Data().write(to: source)
        let inbox = ShareImportInbox(containerURL: temporaryRoot, protectFiles: false)

        XCTAssertThrowsError(try inbox.enqueue(from: source))
        XCTAssertTrue(try inbox.pendingItems().isEmpty)
    }

    func testDirectoryNamedAsAudioFileIsRejected() throws {
        let source = temporaryRoot.appendingPathComponent("folder.wav", isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let inbox = ShareImportInbox(containerURL: temporaryRoot, protectFiles: false)

        XCTAssertThrowsError(try inbox.enqueue(from: source))
        XCTAssertTrue(try inbox.pendingItems().isEmpty)
    }

    func testAppGroupIdentifierComesFromProductConfiguration() {
        XCTAssertEqual(
            ShareImportInbox.appGroupIdentifier(
                infoDictionary: ["APP_GROUP_IDENTIFIER": "group.com.example.ghif"]
            ),
            "group.com.example.ghif"
        )
    }

    func testAppGroupIdentifierRejectsMissingOrUnresolvedConfiguration() {
        XCTAssertNil(ShareImportInbox.appGroupIdentifier(infoDictionary: [:]))
        XCTAssertNil(
            ShareImportInbox.appGroupIdentifier(
                infoDictionary: ["APP_GROUP_IDENTIFIER": "$(GHIF_APP_GROUP_IDENTIFIER)"]
            )
        )
        XCTAssertNil(
            ShareImportInbox.appGroupIdentifier(
                infoDictionary: ["APP_GROUP_IDENTIFIER": "com.example.not-an-app-group"]
            )
        )
        XCTAssertNil(
            ShareImportInbox.appGroupIdentifier(
                infoDictionary: ["APP_GROUP_IDENTIFIER": "group."]
            )
        )
    }
}
