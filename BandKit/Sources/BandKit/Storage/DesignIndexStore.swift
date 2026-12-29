import Foundation

public struct SavedWatchfaceDesign: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let savedAt: Date
    public let design: WatchfaceDesign
    public let photoFilename: String?

    public init(id: UUID, savedAt: Date, design: WatchfaceDesign, photoFilename: String?) {
        self.id = id
        self.savedAt = savedAt
        self.design = design
        self.photoFilename = photoFilename
    }
}

public enum DesignLibraryError: LocalizedError, Equatable, Sendable {
    case corruptedIndex(backupFilename: String, detail: String)
    case unreadableIndex(detail: String)

    public var errorDescription: String? {
        switch self {
        case .corruptedIndex(let backupFilename, let detail):
            return BandKitL10n.format(
                "Could not read your saved designs (%@). To avoid losing them, nothing was overwritten and a backup copy was saved as %@.",
                detail,
                backupFilename
            )
        case .unreadableIndex(let detail):
            return BandKitL10n.format(
                "Could not access the saved designs index (%@). No existing data was overwritten.",
                detail
            )
        }
    }
}

/// Safe JSON index store for non-sensitive watchface templates (`designs.json`).
/// If reading or decoding fails, preserves a timestamped backup copy and throws instead of returning `[]`,
/// preventing subsequent saves from silently wiping existing user designs.
public struct DesignIndexStore: Sendable {
    public let directoryURL: URL
    public let indexFilename: String

    public init(directoryURL: URL, indexFilename: String = "designs.json") {
        self.directoryURL = directoryURL
        let valid = !indexFilename.isEmpty
            && !indexFilename.contains("/")
            && !indexFilename.contains("\\")
            && !indexFilename.contains("..")
        self.indexFilename = valid ? indexFilename : "designs.json"
    }

    public var indexURL: URL {
        directoryURL.appendingPathComponent(indexFilename)
    }

    public func loadAll() throws -> [SavedWatchfaceDesign] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: indexURL.path) else {
            return []
        }

        let data: Data
        do {
            data = try Data(contentsOf: indexURL)
        } catch {
            let backupName = preserveBackupIfPossible(existingURL: indexURL)
            if let backupName {
                throw DesignLibraryError.corruptedIndex(
                    backupFilename: backupName,
                    detail: error.localizedDescription
                )
            }
            throw DesignLibraryError.unreadableIndex(detail: error.localizedDescription)
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode([SavedWatchfaceDesign].self, from: data)
        } catch {
            if let backupName = preserveBackupIfPossible(existingURL: indexURL, rawData: data) {
                throw DesignLibraryError.corruptedIndex(
                    backupFilename: backupName,
                    detail: error.localizedDescription
                )
            }
            throw DesignLibraryError.unreadableIndex(detail: error.localizedDescription)
        }
    }

    public func insert(_ entry: SavedWatchfaceDesign) throws -> [SavedWatchfaceDesign] {
        var list = try loadAll()
        list.insert(entry, at: 0)
        try writeIndex(list)
        return list
    }

    public func delete(id: UUID) throws -> (removed: SavedWatchfaceDesign?, remaining: [SavedWatchfaceDesign]) {
        var list = try loadAll()
        let removed = list.first(where: { $0.id == id })
        list.removeAll { $0.id == id }
        try writeIndex(list)
        return (removed, list)
    }

    public func deleteAll() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: directoryURL.path) {
            try fm.removeItem(at: directoryURL)
        }
    }

    public func ensureDirectory() throws {
        let fm = FileManager.default
        if !fm.fileExists(atPath: directoryURL.path) {
            try fm.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var url = directoryURL
        try? url.setResourceValues(resourceValues)
    }

    public func writeProtected(_ data: Data, to url: URL) throws {
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var target = url
        try? target.setResourceValues(resourceValues)
    }

    private func writeIndex(_ list: [SavedWatchfaceDesign]) throws {
        try ensureDirectory()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(list)
        try writeProtected(data, to: indexURL)
    }

    private func preserveBackupIfPossible(existingURL: URL, rawData: Data? = nil) -> String? {
        let fm = FileManager.default
        if let rawData,
           let existing = try? fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) {
            let priorBackups = existing
                .filter { $0.lastPathComponent.hasPrefix("designs.backup-") && $0.pathExtension == "json" }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }
            if let latest = priorBackups.first,
               let latestData = try? Data(contentsOf: latest),
               latestData == rawData {
                return latest.lastPathComponent
            }
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let stamp = formatter.string(from: Date())
        var candidate = "designs.backup-\(stamp).json"
        var backupURL = directoryURL.appendingPathComponent(candidate)
        var suffix = 1
        while fm.fileExists(atPath: backupURL.path) {
            candidate = "designs.backup-\(stamp)-\(suffix).json"
            backupURL = directoryURL.appendingPathComponent(candidate)
            suffix += 1
        }
        do {
            try fm.copyItem(at: existingURL, to: backupURL)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? backupURL.setResourceValues(values)
            return candidate
        } catch {
            return nil
        }
    }
}
