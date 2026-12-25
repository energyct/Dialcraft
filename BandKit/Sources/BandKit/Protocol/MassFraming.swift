import Foundation

/// Tipi dato MASS supportati da questa app.
/// Per sicurezza intenzionalmente presente SOLO `watchface = 16` (nessun tipo firmware/OTA).
/// Fonti:
/// - AstroBox-NG-Module-Core: src/device/xiaomi/packet/mass.rs (`MassDataType::Watchface = 16`)
/// - Gadgetbridge: XiaomiDataUploadService.java (`TYPE_WATCHFACE = 16`)
public enum MassDataType: UInt8, Sendable {
    case watchface = 16
}

public enum MassFramingError: Error, Equatable, Sendable {
    case invalidResumeOffset(Int, fileSize: Int)
    case sliceTooSmall(Int)
    case tooManyParts(Int)
}

/// Costruisce il blocco MASS e i relativi frammenti pronti per L2 `channel=2, opcode=1`.
/// Formato verificato su:
/// - AstroBox-NG-Module-Core: src/device/xiaomi/packet/mass.rs (righe 85-110) e components/mass.rs (righe 585-620)
/// - Gadgetbridge: XiaomiDataUploadService.java (righe 138-167)
/// - Facet: app/src/main/java/com/facet/band/link/MiBand.java (righe 380-395)
public enum MassFraming {
    public static let fallbackSliceLength = 2048

    /// Costruisce il payload MASS:
    /// `0x00 (1B) || dataType (1B) || MD5(fullFile, 16B) || remainingLen (u32 LE) || fullFile[resume...] || CRC32 (u32 LE)`
    public static func buildPayload(
        fileData: Data,
        dataType: MassDataType = .watchface,
        md5: Data,
        resumeOffset: Int = 0
    ) throws -> Data {
        guard resumeOffset >= 0, resumeOffset <= fileData.count else {
            throw MassFramingError.invalidResumeOffset(resumeOffset, fileSize: fileData.count)
        }
        let remaining = resumeOffset == 0 ? fileData : Data(fileData.dropFirst(resumeOffset))
        let remainingLength = UInt32(remaining.count)

        var body = Data(capacity: 2 + 16 + 4 + remaining.count + 4)
        body.append(0x00)
        body.append(dataType.rawValue)
        body.append(md5)
        appendUInt32LE(&body, remainingLength)
        body.append(remaining)

        let crc = Checksums.crc32(body)
        appendUInt32LE(&body, crc)
        return body
    }

    /// Risolve la dimensione dello slice negoziato con fallback sicuro cappato ad `mps`.
    public static func resolveSliceLength(
        massPrepareSlice: UInt32?,
        installPrepareSlice: UInt32?,
        negotiatedMPS: Int
    ) -> Int {
        let raw: Int
        if let massPrepareSlice, massPrepareSlice > 0 {
            raw = Int(massPrepareSlice)
        } else if let installPrepareSlice, installPrepareSlice > 0 {
            raw = Int(installPrepareSlice)
        } else {
            raw = fallbackSliceLength
        }
        return max(22, min(raw, max(22, negotiatedMPS)))
    }

    /// Spezza il payload MASS in parti per L2 `channel=2, opcode=1`:
    /// `totalParts (u16 LE) || partIndex 1-based (u16 LE) || fragment`.
    /// Sottrae 6 byte dallo slice (`1B ch + 1B op + 2B total + 2B index`).
    public static func splitIntoParts(payload: Data, sliceLength: Int) throws -> [Data] {
        let partBodySize = max(16, sliceLength - 6)
        guard sliceLength >= 22 else {
            throw MassFramingError.sliceTooSmall(sliceLength)
        }
        let totalParts = (payload.count + partBodySize - 1) / partBodySize
        guard totalParts <= Int(UInt16.max) else {
            throw MassFramingError.tooManyParts(totalParts)
        }

        let bytes = Array(payload)
        let totalU16 = UInt16(totalParts)
        var parts: [Data] = []
        parts.reserveCapacity(totalParts)

        for index in 0..<totalParts {
            let start = index * partBodySize
            let end = min(start + partBodySize, bytes.count)
            let partNumber = UInt16(index + 1)

            var part = Data(capacity: 4 + (end - start))
            appendUInt16LE(&part, totalU16)
            appendUInt16LE(&part, partNumber)
            part.append(contentsOf: bytes[start..<end])
            parts.append(part)
        }
        return parts
    }

    private static func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }
}
