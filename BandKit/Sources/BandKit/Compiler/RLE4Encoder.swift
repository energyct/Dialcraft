import Foundation

/// Immagine grezza non premoltiplicata in ordine RGBA (4 byte per pixel).
public struct RawImage: Equatable, Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let rgba: [UInt8]

    public init(width: Int, height: Int, rgba: [UInt8]) throws {
        guard width > 0, height > 0, width <= 2048, height <= 2048 else {
            throw WatchfaceCompilerError.invalidImageDimensions(width: width, height: height)
        }
        guard rgba.count == width * height * 4 else {
            throw WatchfaceCompilerError.invalidPixelBufferSize(expected: width * height * 4, actual: rgba.count)
        }
        self.width = width
        self.height = height
        self.rgba = rgba
    }

    /// Costruisce un'immagine riempita con un unico colore RGBA (utile per test e sfondi solidi).
    public static func solid(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255) throws -> RawImage {
        let pixelCount = max(0, width) * max(0, height)
        var buffer = [UInt8](repeating: 0, count: pixelCount * 4)
        for idx in 0..<pixelCount {
            let off = idx * 4
            buffer[off] = r
            buffer[off + 1] = g
            buffer[off + 2] = b
            buffer[off + 3] = a
        }
        return try RawImage(width: width, height: height, rgba: buffer)
    }
}

public enum WatchfaceCompilerError: LocalizedError, Equatable, Sendable {
    case invalidID(String)
    case invalidImageDimensions(width: Int, height: Int)
    case invalidPixelBufferSize(expected: Int, actual: Int)
    case invalidPreviewSize(width: Int, height: Int)
    case emptyImageList
    case tooManyFrames(Int)
    case mismatchedFrameSizes
    case invalidListValues(frameCount: Int, valueCount: Int)
    case invalidCompressedStream(String)

    public var errorDescription: String? {
        switch self {
        case .invalidID(let id):
            return BandKitL10n.format("Invalid watchface ID (%@): expected 1–14 ASCII digits.", id)
        case .invalidImageDimensions(let w, let h):
            return BandKitL10n.format("Invalid image dimensions (%dx%d).", w, h)
        case .invalidPixelBufferSize(let expected, let actual):
            return BandKitL10n.format("Invalid pixel buffer size (expected %d bytes, got %d).", expected, actual)
        case .invalidPreviewSize(let w, let h):
            return BandKitL10n.format("Invalid watchface preview size (%dx%d): expected 212x520.", w, h)
        case .emptyImageList:
            return BandKitL10n.string("An image list cannot be empty.")
        case .tooManyFrames(let count):
            return BandKitL10n.format("Too many frames in list (%d; maximum 255).", count)
        case .mismatchedFrameSizes:
            return BandKitL10n.string("All frames in a list must have identical width and height.")
        case .invalidListValues(let frameCount, let valueCount):
            return BandKitL10n.format("Value count (%d) does not match frame count (%d).", valueCount, frameCount)
        case .invalidCompressedStream(let reason):
            return BandKitL10n.format("Invalid RLE4 stream: %@.", reason)
        }
    }
}

/// Codificatore/decodificatore BGRA 32-bit RLE4 (`0x5AA521E0`, `unit = 4`).
/// Formato verificato byte-per-byte su:
/// - Facet: `app/src/main/assets/web/js/maker/pack.js` (`rle4`, `bgra`, `packed`, `imageRecord`, `listRecord`)
/// - Facet: `app/src/main/assets/web/js/face.js` (`CMAGIC = 0x5AA521E0`, `unrle`)
public enum RLE4Encoder {
    public static let magic: UInt32 = 0x5AA5_21E0

    /// Converte RGBA -> BGRA azzerando RGB quando alpha == 0 (massima compressione).
    public static func rgbaToBGRA(_ rgba: [UInt8]) -> [UInt8] {
        var bgra = [UInt8](repeating: 0, count: rgba.count)
        var i = 0
        while i + 3 < rgba.count {
            let alpha = rgba[i + 3]
            if alpha != 0 {
                bgra[i] = rgba[i + 2]
                bgra[i + 1] = rgba[i + 1]
                bgra[i + 2] = rgba[i]
                bgra[i + 3] = alpha
            }
            i += 4
        }
        return bgra
    }

    /// Comprime pixel da 4 byte: `0x01..0x7F` ripete 1 pixel, `0x80 | n` copia `n` pixel letterali.
    public static func rle4(_ bgra: [UInt8]) -> Data {
        let pixelCount = bgra.count / 4
        guard pixelCount > 0 else { return Data() }

        var out = Data()
        out.reserveCapacity(bgra.count / 2 + 64)

        var i = 0
        while i < pixelCount {
            var run = 1
            while i + run < pixelCount, run < 127, pixelsEqual(bgra, i, i + run) {
                run += 1
            }
            if run > 1 || i + 1 == pixelCount {
                out.append(UInt8(run))
                let off = i * 4
                out.append(contentsOf: bgra[off..<(off + 4)])
                i += run
                continue
            }

            var literal = 1
            while i + literal < pixelCount, literal < 127 {
                if i + literal + 1 < pixelCount && pixelsEqual(bgra, i + literal, i + literal + 1) {
                    break
                }
                literal += 1
            }
            out.append(UInt8(0x80 | literal))
            let start = i * 4
            let end = (i + literal) * 4
            out.append(contentsOf: bgra[start..<end])
            i += literal
        }
        return out
    }

    public static func packedStream(for image: RawImage) -> Data {
        let bgra = rgbaToBGRA(image.rgba)
        let compressed = rle4(bgra)
        var out = Data(capacity: 8 + compressed.count)
        appendUInt32LE(&out, magic)
        let meta = (UInt32(bgra.count) << 4) | 4
        appendUInt32LE(&out, meta)
        out.append(compressed)
        return out
    }

    public static func imageRecord(for image: RawImage) -> Data {
        let stream = packedStream(for: image)
        var out = Data(capacity: 12 + stream.count)
        out.append(0)
        out.append(4)
        appendUInt16LE(&out, 0)
        appendUInt16LE(&out, UInt16(image.width))
        appendUInt16LE(&out, UInt16(image.height))
        appendUInt32LE(&out, UInt32(stream.count))
        out.append(stream)
        return out
    }

    public static func listRecord(for images: [RawImage]) throws -> Data {
        guard let first = images.first else {
            throw WatchfaceCompilerError.emptyImageList
        }
        guard images.count <= 255 else {
            throw WatchfaceCompilerError.tooManyFrames(images.count)
        }
        var streams: [Data] = []
        streams.reserveCapacity(images.count)
        var totalPayload = 0
        for image in images {
            guard image.width == first.width, image.height == first.height else {
                throw WatchfaceCompilerError.mismatchedFrameSizes
            }
            let stream = packedStream(for: image)
            streams.append(stream)
            totalPayload += 4 + stream.count
        }

        var out = Data(capacity: 12 + totalPayload)
        out.append(0)
        out.append(UInt8(images.count))
        out.append(4)
        out.append(0)
        appendUInt16LE(&out, UInt16(first.width))
        appendUInt16LE(&out, UInt16(first.height))
        appendUInt32LE(&out, UInt32(totalPayload))
        for stream in streams {
            appendUInt32LE(&out, UInt32(stream.count))
        }
        for stream in streams {
            out.append(stream)
        }
        return out
    }

    /// Decodifica uno stream `0x5AA521E0` (unit = 4) verso `RawImage` RGBA per test di roundtrip.
    public static func decodePackedStream(_ data: Data, width: Int, height: Int) throws -> RawImage {
        let bytes = Array(data)
        guard bytes.count >= 8 else {
            throw WatchfaceCompilerError.invalidCompressedStream(BandKitL10n.string("missing header"))
        }
        let headerMagic = readUInt32LE(bytes, offset: 0)
        guard headerMagic == magic else {
            throw WatchfaceCompilerError.invalidCompressedStream(BandKitL10n.string("magic does not match 0x5AA521E0"))
        }
        let meta = readUInt32LE(bytes, offset: 4)
        let unit = Int(meta & 0x0F)
        let total = Int(meta >> 4)
        guard unit == 4 else {
            throw WatchfaceCompilerError.invalidCompressedStream(BandKitL10n.format("unsupported unit (%d)", unit))
        }
        let expected = width * height * 4
        guard total == expected else {
            throw WatchfaceCompilerError.invalidCompressedStream(BandKitL10n.format("expected length %d, found %d", expected, total))
        }

        var bgra = [UInt8](repeating: 0, count: total)
        var src = 8
        var dst = 0
        while dst < total, src < bytes.count {
            let flag = bytes[src]
            src += 1
            if (flag & 0x80) != 0 {
                let count = max(1, Int(flag & 0x7F))
                let byteLen = min(count * 4, total - dst, bytes.count - src)
                bgra.replaceSubrange(dst..<(dst + byteLen), with: bytes[src..<(src + byteLen)])
                src += byteLen
                dst += byteLen
            } else {
                let repeatCount = max(1, Int(flag))
                guard src + 4 <= bytes.count else {
                    throw WatchfaceCompilerError.invalidCompressedStream(BandKitL10n.string("truncated run"))
                }
                let p0 = bytes[src]
                let p1 = bytes[src + 1]
                let p2 = bytes[src + 2]
                let p3 = bytes[src + 3]
                src += 4
                for _ in 0..<repeatCount where dst + 4 <= total {
                    bgra[dst] = p0
                    bgra[dst + 1] = p1
                    bgra[dst + 2] = p2
                    bgra[dst + 3] = p3
                    dst += 4
                }
            }
        }
        guard dst == total else {
            throw WatchfaceCompilerError.invalidCompressedStream(BandKitL10n.format("incomplete stream (%d/%d)", dst, total))
        }

        var rgba = [UInt8](repeating: 0, count: total)
        var idx = 0
        while idx + 3 < total {
            rgba[idx] = bgra[idx + 2]
            rgba[idx + 1] = bgra[idx + 1]
            rgba[idx + 2] = bgra[idx]
            rgba[idx + 3] = bgra[idx + 3]
            idx += 4
        }
        return try RawImage(width: width, height: height, rgba: rgba)
    }

    private static func pixelsEqual(_ buffer: [UInt8], _ aIndex: Int, _ bIndex: Int) -> Bool {
        let a = aIndex * 4
        let b = bIndex * 4
        return buffer[a] == buffer[b]
            && buffer[a + 1] == buffer[b + 1]
            && buffer[a + 2] == buffer[b + 2]
            && buffer[a + 3] == buffer[b + 3]
    }

    static func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    static func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    static func readUInt32LE(_ bytes: [UInt8], offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
