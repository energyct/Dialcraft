import Foundation

public enum WatchfaceParseError: LocalizedError, Equatable, Sendable {
    case tooSmall(Int)
    case invalidMagic
    case invalidID
    case missingTitle

    public var errorDescription: String? {
        switch self {
        case .tooSmall(let size):
            return BandKitL10n.format("Watchface file is too small (%d bytes; minimum 168).", size)
        case .invalidMagic:
            return BandKitL10n.string("Not a valid Xiaomi watchface (missing 5A A5 34 12 magic header).")
        case .invalidID:
            return BandKitL10n.string("Missing or invalid watchface ID in header (expected ASCII digits at 0x28).")
        case .missingTitle:
            return BandKitL10n.string("Unreadable watchface title in header.")
        }
    }
}

/// Metadati estratti dall'header principale (`0x000..0x0A8`) di una watchface `.bin` / `.face`.
/// Fonti:
/// - vela-band-facekit: docs/FORMAT_5AA53412.md (Sezione 2)
/// - Facet: app/src/main/java/com/facet/band/link/MiBand.java (righe 308-314, 345)
/// - Gadgetbridge: XiaomiFWHelper.java (`parseAsWatchface`)
/// - AstroBox-NG-Module-Core: src/device/xiaomi/resutils.rs (righe 212-239)
public struct WatchfaceFileInfo: Equatable, Sendable {
    public static let magicBytes: [UInt8] = [0x5A, 0xA5, 0x34, 0x12]
    public static let mainHeaderSize = 0xA8
    private static let versionOffset = 0x04
    private static let idOffset = 0x28
    private static let idMaxLength = 0x40
    private static let titleOffset = 0x68
    private static let titleMaxLength = 0x40

    public let id: String
    public let title: String
    public let versionCode: UInt32
    public let fileSize: Int
    public let md5: Data

    public init(id: String, title: String, versionCode: UInt32, fileSize: Int, md5: Data) {
        self.id = id
        self.title = title
        self.versionCode = versionCode
        self.fileSize = fileSize
        self.md5 = md5
    }

    public static func parse(_ data: Data) throws -> WatchfaceFileInfo {
        guard data.count >= mainHeaderSize else {
            throw WatchfaceParseError.tooSmall(data.count)
        }
        let header = Array(data.prefix(mainHeaderSize))
        guard Array(header[0..<4]) == magicBytes else {
            throw WatchfaceParseError.invalidMagic
        }

        let versionCode = UInt32(header[versionOffset])
            | (UInt32(header[versionOffset + 1]) << 8)
            | (UInt32(header[versionOffset + 2]) << 16)
            | (UInt32(header[versionOffset + 3]) << 24)

        let id = readNullTerminatedASCII(header, offset: idOffset, maxLength: idMaxLength)
        guard !id.isEmpty, id.count <= 31, id.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw WatchfaceParseError.invalidID
        }

        let title: String
        if header[titleOffset] == 0xFF && header[titleOffset + 1] == 0xFF
            && header[titleOffset + 2] == 0xFF && header[titleOffset + 3] == 0xFF {
            // Marker titolo localizzato (Gadgetbridge XiaomiFWHelper.java)
            title = "Watchface \(id)"
        } else {
            let parsedTitle = readNullTerminatedUTF8(header, offset: titleOffset, maxLength: titleMaxLength)
            title = parsedTitle.isEmpty ? "Watchface \(id)" : parsedTitle
        }

        return WatchfaceFileInfo(
            id: id,
            title: title,
            versionCode: versionCode,
            fileSize: data.count,
            md5: Checksums.md5(data)
        )
    }

    private static func readNullTerminatedASCII(_ bytes: [UInt8], offset: Int, maxLength: Int) -> String {
        let end = min(bytes.count, offset + maxLength)
        var slice: [UInt8] = []
        for idx in offset..<end {
            let b = bytes[idx]
            if b == 0 { break }
            slice.append(b)
        }
        return String(bytes: slice, encoding: .ascii) ?? ""
    }

    private static func readNullTerminatedUTF8(_ bytes: [UInt8], offset: Int, maxLength: Int) -> String {
        let end = min(bytes.count, offset + maxLength)
        var slice: [UInt8] = []
        for idx in offset..<end {
            let b = bytes[idx]
            if b == 0 { break }
            slice.append(b)
        }
        return (String(bytes: slice, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
