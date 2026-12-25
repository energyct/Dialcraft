import BandKit
import Foundation
import UIKit

struct SavedWatchfaceDesign: Identifiable, Codable, Equatable {
    let id: UUID
    let savedAt: Date
    let design: WatchfaceDesign
    let photoFilename: String?
}

/// Archivio locale esclusivamente per template grafici NON sensibili (mai Auth Key, seriali o credenziali).
/// I file sono esclusi da backup iCloud e salvati in `Application Support/Band11Face/`.
/// Le foto di sfondo vengono ridimensionate a `212 x 520` e risalvate come JPEG pulito (senza EXIF/GPS).
struct DesignLibraryStore {
    private let fileManager = FileManager.default
    private let indexFilename = "designs.json"

    private var directoryURL: URL {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return appSupport.appendingPathComponent("Band11Face", isDirectory: true)
    }

    private var indexURL: URL {
        directoryURL.appendingPathComponent(indexFilename)
    }

    func loadAll() -> [SavedWatchfaceDesign] {
        guard let data = try? Data(contentsOf: indexURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([SavedWatchfaceDesign].self, from: data)) ?? []
    }

    func save(design: WatchfaceDesign, photo: UIImage?) throws -> [SavedWatchfaceDesign] {
        try ensureDirectory()
        let entryID = UUID()
        var photoName: String?
        if design.backgroundMode == .photo, let photo, let jpegData = strippedWatchfaceJPEG(from: photo) {
            let name = "\(entryID.uuidString).jpg"
            let url = directoryURL.appendingPathComponent(name)
            try writeProtected(jpegData, to: url)
            photoName = name
        }

        let entry = SavedWatchfaceDesign(
            id: entryID,
            savedAt: Date(),
            design: design.normalized(),
            photoFilename: photoName
        )
        var list = loadAll()
        list.insert(entry, at: 0)
        try writeIndex(list)
        return list
    }

    func loadPhoto(filename: String?) -> UIImage? {
        guard let filename, !filename.contains("/"), !filename.contains("..") else { return nil }
        let url = directoryURL.appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return UIImage(data: data)
    }

    func delete(id: UUID) throws -> [SavedWatchfaceDesign] {
        var list = loadAll()
        if let target = list.first(where: { $0.id == id }), let photoName = target.photoFilename {
            let photoURL = directoryURL.appendingPathComponent(photoName)
            try? fileManager.removeItem(at: photoURL)
        }
        list.removeAll { $0.id == id }
        try writeIndex(list)
        return list
    }

    func deleteAll() throws {
        if fileManager.fileExists(atPath: directoryURL.path) {
            try fileManager.removeItem(at: directoryURL)
        }
    }

    private func ensureDirectory() throws {
        if !fileManager.fileExists(atPath: directoryURL.path) {
            try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
        }
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var url = directoryURL
        try? url.setResourceValues(resourceValues)
    }

    private func writeIndex(_ list: [SavedWatchfaceDesign]) throws {
        try ensureDirectory()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(list)
        try writeProtected(data, to: indexURL)
    }

    private func writeProtected(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        var target = url
        try? target.setResourceValues(resourceValues)
    }

    /// Ridimensiona e ricodifica l'immagine a `212 x 520` JPEG senza alcun metadato EXIF/GPS.
    private func strippedWatchfaceJPEG(from image: UIImage) -> Data? {
        let target = CGSize(width: WatchfaceDesign.width, height: WatchfaceDesign.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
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
