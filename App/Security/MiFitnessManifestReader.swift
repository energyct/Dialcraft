import BandKit
import Foundation
import SQLite3

/// Reads `registerList_de` locally and read-only from Mi Fitness's `manifest.sqlite`
/// (`Files → On My iPhone → Mi Fitness → MHWCahe/*/VirtualDevice_registerList/manifest.sqlite`).
/// The selected file is briefly copied into an isolated temp folder (including `-wal`/`-shm` when
/// picking the folder) and deleted immediately in `defer`. Zero data leaves the device.
enum MiFitnessManifestReader {
    private static let maxDatabaseBytes: Int64 = 64 * 1024 * 1024
    private static let maxBlobBytes: Int32 = 8 * 1024 * 1024
    private static let maxEnumeratedEntries = 5_000

    static func extractDevices(from selectedURL: URL) throws -> [MiFitnessDeviceRecord] {
        let accessed = selectedURL.startAccessingSecurityScopedResource()
        defer {
            if accessed { selectedURL.stopAccessingSecurityScopedResource() }
        }

        let manifestURL = try locateManifestFile(startingAt: selectedURL)
        try validateRegularFile(at: manifestURL, maxBytes: maxDatabaseBytes)

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("dialcraft-mf-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(
            at: tempDir,
            withIntermediateDirectories: true,
            attributes: [
                .protectionKey: FileProtectionType.complete,
                .posixPermissions: NSNumber(value: 0o700),
            ]
        )
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }

        let copiedDB = tempDir.appendingPathComponent("manifest.sqlite")
        try FileManager.default.copyItem(at: manifestURL, to: copiedDB)

        // Copy sidecar WAL/SHM files when accessible (e.g. when user selected the folder).
        for suffix in ["-wal", "-shm"] {
            let sidecar = URL(fileURLWithPath: manifestURL.path + suffix)
            if FileManager.default.fileExists(atPath: sidecar.path) {
                try validateRegularFile(at: sidecar, maxBytes: maxDatabaseBytes)
                let dest = URL(fileURLWithPath: copiedDB.path + suffix)
                try FileManager.default.copyItem(at: sidecar, to: dest)
            }
        }

        let blob = try readRegisterListBlob(from: copiedDB)
        return try MiFitnessRegisterListParser.parse(registerListData: blob)
    }

    private static func validateRegularFile(at url: URL, maxBytes: Int64) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isSymbolicLink != true,
              values.isRegularFile == true,
              let size = values.fileSize,
              Int64(size) <= maxBytes else {
            throw MiFitnessImportError.fileAccessDenied
        }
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

        let rootPrefix = url.resolvingSymlinksInPath().path + "/"
        guard let enumerator = FileManager.default.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: [.skipsHiddenFiles]
        ) else {
            throw MiFitnessImportError.manifestNotFound
        }

        var inspected = 0
        for case let candidate as URL in enumerator {
            inspected += 1
            if inspected > maxEnumeratedEntries { break }
            guard candidate.lastPathComponent == "manifest.sqlite",
                  candidate.deletingLastPathComponent().lastPathComponent == "VirtualDevice_registerList" else {
                continue
            }
            let values = try? candidate.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            guard values?.isSymbolicLink != true,
                  values?.isRegularFile == true,
                  candidate.resolvingSymlinksInPath().path.hasPrefix(rootPrefix) else {
                continue
            }
            return candidate
        }
        throw MiFitnessImportError.manifestNotFound
    }

    private static func readRegisterListBlob(from dbURL: URL) throws -> Data {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_NOFOLLOW
        let openResult = sqlite3_open_v2(dbURL.path, &db, flags, nil)
        guard openResult == SQLITE_OK, let handle = db else {
            if let db { sqlite3_close(db) }
            throw MiFitnessImportError.databaseOpenFailed
        }
        defer { sqlite3_close(handle) }

        _ = sqlite3_limit(handle, SQLITE_LIMIT_LENGTH, maxBlobBytes)

        let sql = "SELECT inline_data FROM manifest WHERE key = 'registerList_de' LIMIT 1"
        var statement: OpaquePointer?
        let prepareResult = sqlite3_prepare_v2(handle, sql, -1, &statement, nil)
        guard prepareResult == SQLITE_OK, let stmt = statement else {
            throw MiFitnessImportError.databaseOpenFailed
        }
        defer { sqlite3_finalize(stmt) }

        let stepResult = sqlite3_step(stmt)
        if stepResult == SQLITE_DONE {
            throw MiFitnessImportError.missingRegisterList
        }
        guard stepResult == SQLITE_ROW else {
            throw MiFitnessImportError.databaseOpenFailed
        }
        guard sqlite3_column_type(stmt, 0) == SQLITE_BLOB,
              let rawBytes = sqlite3_column_blob(stmt, 0) else {
            throw MiFitnessImportError.missingRegisterList
        }
        let byteCount = Int(sqlite3_column_bytes(stmt, 0))
        guard byteCount > 0, byteCount <= Int(maxBlobBytes) else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        return Data(bytes: rawBytes, count: byteCount)
    }
}
