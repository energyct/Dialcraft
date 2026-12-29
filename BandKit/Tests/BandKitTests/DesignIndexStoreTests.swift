import Foundation
import XCTest
@testable import BandKit

final class DesignIndexStoreTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dialcraft-index-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func testInsertLoadDeleteRoundtrip() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = DesignIndexStore(directoryURL: dir)
        XCTAssertEqual(try store.loadAll(), [])

        let first = SavedWatchfaceDesign(id: UUID(), savedAt: Date(), design: .oceanDigital, photoFilename: nil)
        let second = SavedWatchfaceDesign(id: UUID(), savedAt: Date(), design: .minimalOLED, photoFilename: "pic.jpg")

        _ = try store.insert(first)
        let afterSecond = try store.insert(second)
        XCTAssertEqual(afterSecond.count, 2)
        XCTAssertEqual(afterSecond.first?.id, second.id)

        let loaded = try store.loadAll()
        XCTAssertEqual(loaded.count, 2)

        let deleted = try store.delete(id: second.id)
        XCTAssertEqual(deleted.removed?.photoFilename, "pic.jpg")
        XCTAssertEqual(deleted.remaining.count, 1)
        XCTAssertEqual(deleted.remaining.first?.id, first.id)
    }

    func testCorruptedIndexPreservesBackupAndBlocksOverwrite() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = DesignIndexStore(directoryURL: dir)
        let corruptPayload = Data("{not-valid-json-old-schema".utf8)
        try corruptPayload.write(to: store.indexURL)

        // loadAll must throw and create a backup copy preserving original bytes
        var backupFilename: String?
        do {
            _ = try store.loadAll()
            XCTFail("Expected corruptedIndex error")
        } catch let error as DesignLibraryError {
            if case .corruptedIndex(let backup, _) = error {
                backupFilename = backup
            } else {
                XCTFail("Unexpected error variant: \(error)")
            }
        }

        let backupName = try XCTUnwrap(backupFilename)
        let backupURL = dir.appendingPathComponent(backupName)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
        XCTAssertEqual(try Data(contentsOf: backupURL), corruptPayload)

        // Subsequent insert must FAIL and NEVER overwrite designs.json
        let newEntry = SavedWatchfaceDesign(id: UUID(), savedAt: Date(), design: .oceanDigital, photoFilename: nil)
        XCTAssertThrowsError(try store.insert(newEntry))
        XCTAssertEqual(try Data(contentsOf: store.indexURL), corruptPayload)

        // Subsequent delete must also FAIL and NEVER overwrite designs.json
        XCTAssertThrowsError(try store.delete(id: newEntry.id))
        XCTAssertEqual(try Data(contentsOf: store.indexURL), corruptPayload)

        // Repeated corrupt loadAll() must reuse the identical backup instead of creating duplicates
        XCTAssertThrowsError(try store.loadAll())
        let backups = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix("designs.backup-") && $0.hasSuffix(".json") }
        XCTAssertEqual(backups.count, 1)
    }

    func testCorruptedIndexThrowsUnreadableWhenBackupFails() throws {
        guard geteuid() != 0 else { return }
        let dir = try makeTempDir()
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
            try? FileManager.default.removeItem(at: dir)
        }

        let store = DesignIndexStore(directoryURL: dir)
        let corruptPayload = Data("{broken".utf8)
        try corruptPayload.write(to: store.indexURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: dir.path)

        do {
            _ = try store.loadAll()
            XCTFail("Expected unreadableIndex when backup directory is read-only")
        } catch let error as DesignLibraryError {
            if case .unreadableIndex = error {
                XCTAssertTrue(true)
            } else {
                XCTFail("Expected unreadableIndex, got \(error)")
            }
        }
    }
}
