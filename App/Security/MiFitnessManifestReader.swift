import BandKit
import Foundation
import SQLite3

/// Reads `registerList_de` locally and read-only from Mi Fitness's `manifest.sqlite`
/// (`Files → On My iPhone → Mi Fitness → MHWCahe/*/VirtualDevice_registerList/manifest.sqlite`).
/// The selected file is briefly copied into an isolated temp folder (including `-wal`/`-shm` when
/// picking the folder) and deleted immediately in `defer`. Zero data leaves the device.
enum MiFitnessManifestReader {
    static func extractDevices(from selectedURL: URL) throws -> [MiFitnessDeviceRecord] {
        let accessed = selectedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { selectedURL.stopAccessingSecurityScopedResource() }
        }

        let manifestURL = try locateManifestFile(startingAt: selectedURL)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dialcraft-mf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let copiedDB = tempDir.appendingPathComponent("manifest.sqlite")
        try FileManager.default.copyItem(at: manifestURL, to: copiedDB)

        // Copy sidecar WAL/SHM files when accessible (e.g. when user selected the folder)
        for suffix in ["-wal", "-shm"] {
            let sidecar = URL(fileURLWithPath: manifestURL.path + suffix)
            if FileManager.default.fileExists(atPath: sidecar.path) {
                let dest = URL(fileURLWithPath: copiedDB.path + suffix)
                try? FileManager.default.copyItem(at: sidecar, to: dest)
            }
        }

        let blob = try readRegisterListBlob(from: copiedDB)
        return try MiFitnessRegisterListParser.parse(registerListData: blob)
    }

    private static func locateManifestFile(startingAt url: URL) throws -> URL {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw MiFitnessImportError.fileAccessDenied
        }
        if !isDirectory.boolValue {
            return url
        }

        let direct = url.appendingPathComponent("manifest.sqlite")
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }

        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw MiFitnessImportError.manifestNotFound
        }

        for case let candidate as URL in enumerator {
            if candidate.lastPathComponent == "manifest.sqlite",
               candidate.deletingLastPathComponent().lastPathComponent == "VirtualDevice_registerList" {
                return candidate
            }
        }
        throw MiFitnessImportError.manifestNotFound
    }

    private static func readRegisterListBlob(from dbURL: URL) throws -> Data {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX
        let openResult = sqlite3_open_v2(dbURL.path, &db, flags, nil)
        guard openResult == SQLITE_OK, let handle = db else {
            if let db { sqlite3_close(db) }
            throw MiFitnessImportError.databaseOpenFailed
        }
        defer { sqlite3_close(handle) }

        let sql = "SELECT inline_data FROM manifest WHERE key = 'registerList_de' LIMIT 1"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK, let stmt = statement else {
            throw MiFitnessImportError.missingRegisterList
        }
        defer { sqlite3_finalize(stmt) }

        guard sqlite3_step(stmt) == SQLITE_ROW else {
            throw MiFitnessImportError.missingRegisterList
        }
        guard let rawBytes = sqlite3_column_blob(stmt, 0) else {
            throw MiFitnessImportError.missingRegisterList
        }
        let byteCount = Int(sqlite3_column_bytes(stmt, 0))
        guard byteCount > 0 else {
            throw MiFitnessImportError.missingRegisterList
        }
        return Data(bytes: rawBytes, count: byteCount)
    }
}
