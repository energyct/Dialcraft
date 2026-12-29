import BandKit
import Foundation
import UIKit

/// Local store strictly for non-sensitive watchface templates (never Auth Keys, serials, or credentials).
/// Uses `Application Support/Dialcraft/` with one-time copy migration from legacy `Band11Face/`.
/// Background photos are resized to `212 x 520` and re-encoded as JPEG without EXIF/GPS metadata.
struct DesignLibraryStore {
    private let fileManager = FileManager.default

    private var appSupportURL: URL {
        fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
    }

    private var directoryURL: URL {
        appSupportURL.appendingPathComponent("Dialcraft", isDirectory: true)
    }

    private var legacyDirectoryURL: URL {
        appSupportURL.appendingPathComponent("Band11Face", isDirectory: true)
    }

    private var indexStore: DesignIndexStore {
        DesignIndexStore(directoryURL: directoryURL)
    }

    func loadAll() throws -> [SavedWatchfaceDesign] {
        migrateLegacyDirectoryIfNeeded()
        return try indexStore.loadAll()
    }

    func save(design: WatchfaceDesign, photo: UIImage?) throws -> [SavedWatchfaceDesign] {
        migrateLegacyDirectoryIfNeeded()
        // Validate existing index BEFORE writing any new photo or touching designs.json.
        _ = try indexStore.loadAll()
        try indexStore.ensureDirectory()

        let entryID = UUID()
        var photoName: String?
        var writtenPhotoURL: URL?
        if design.backgroundMode == .photo, let photo, let jpegData = strippedWatchfaceJPEG(from: photo) {
            let name = "\(entryID.uuidString).jpg"
            let url = directoryURL.appendingPathComponent(name)
            try indexStore.writeProtected(jpegData, to: url)
            photoName = name
            writtenPhotoURL = url
        }

        let entry = SavedWatchfaceDesign(
            id: entryID,
            savedAt: Date(),
            design: design.normalized(),
            photoFilename: photoName
        )
        do {
            return try indexStore.insert(entry)
        } catch {
            if let writtenPhotoURL {
                try? fileManager.removeItem(at: writtenPhotoURL)
            }
            throw error
        }
    }

    func loadPhoto(filename: String?) -> UIImage? {
        guard let url = safePhotoURL(for: filename) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func delete(id: UUID) throws -> [SavedWatchfaceDesign] {
        migrateLegacyDirectoryIfNeeded()
        let result = try indexStore.delete(id: id)
        if let photoURL = safePhotoURL(for: result.removed?.photoFilename) {
            try? fileManager.removeItem(at: photoURL)
        }
        return result.remaining
    }

    func deleteAll() throws {
        try indexStore.deleteAll()
        if fileManager.fileExists(atPath: legacyDirectoryURL.path) {
            try fileManager.removeItem(at: legacyDirectoryURL)
        }
    }

    private func safePhotoURL(for filename: String?) -> URL? {
        guard let filename,
              !filename.isEmpty,
              !filename.contains("/"),
              !filename.contains("\\"),
              !filename.contains("..") else {
            return nil
        }
        let candidate = directoryURL.appendingPathComponent(filename)
        guard candidate.standardizedFileURL.deletingLastPathComponent() == directoryURL.standardizedFileURL else {
            return nil
        }
        return candidate
    }

    private func migrateLegacyDirectoryIfNeeded() {
        let newIndex = directoryURL.appendingPathComponent("designs.json")
        let oldIndex = legacyDirectoryURL.appendingPathComponent("designs.json")
        guard !fileManager.fileExists(atPath: newIndex.path),
              fileManager.fileExists(atPath: oldIndex.path) else {
            return
        }
        do {
            try indexStore.ensureDirectory()
            let items = try fileManager.contentsOfDirectory(at: legacyDirectoryURL, includingPropertiesForKeys: nil)
            // Copy all non-index assets first; copy designs.json last only if every asset succeeds.
            for item in items where item.lastPathComponent != "designs.json" {
                let target = directoryURL.appendingPathComponent(item.lastPathComponent)
                if !fileManager.fileExists(atPath: target.path) {
                    let data = try Data(contentsOf: item)
                    try indexStore.writeProtected(data, to: target)
                }
            }
            let indexData = try Data(contentsOf: oldIndex)
            try indexStore.writeProtected(indexData, to: newIndex)
        } catch {
            // Keep legacy files untouched if migration copy cannot complete cleanly.
        }
    }

    private func strippedWatchfaceJPEG(from image: UIImage) -> Data? {
        let target = CGSize(width: WatchfaceDesign.width, height: WatchfaceDesign.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        format.preferredRange = .standard
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            let sz = image.size
            guard sz.width > 0, sz.height > 0 else { return }
            let scale = max(target.width / sz.width, target.height / sz.height)
            let drawSize = CGSize(width: sz.width * scale, height: sz.height * scale)
            let origin = CGPoint(x: (target.width - drawSize.width) / 2, y: (target.height - drawSize.height) / 2)
            image.draw(in: CGRect(origin: origin, size: drawSize))
        }
        return resized.jpegData(compressionQuality: 0.85)
    }
}
