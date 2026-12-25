import Foundation

/// Codici sorgente dati verificati esclusivamente su:
/// - Facet: `app/src/main/assets/web/js/maker/parts.js` (`SRC`, `hourToks`, `MIN`, `date`)
public enum WatchfaceDataSource: String, Sendable {
    case hourTens = "0A11"
    case hourOnes = "0911"
    case minuteTens = "1211"
    case minuteOnes = "1111"
    case dayTens = "1A12"
    case dayOnes = "1912"
    case monthTens = "1212"
    case monthOnes = "1112"
    case weekday = "2012"
    case steps = "0821"
    case battery = "0841"

    var bytes: (UInt8, UInt8) {
        let chars = Array(rawValue)
        let hi = UInt8(String(chars[0..<2]), radix: 16) ?? 0
        let lo = UInt8(String(chars[2..<4]), radix: 16) ?? 0
        return (hi, lo)
    }
}

/// Allineamento widget `num` verificato su Facet `face.js:259`.
public enum WatchfaceDigitAlign: UInt8, Sendable {
    case right = 0
    case left = 1
    case center = 2
}

/// Elementi di livello alto accettati da `WatchfaceContainerBuilder`.
public enum WatchfacePart: Sendable {
    case image(x: Int, y: Int, image: RawImage)
    case number(
        x: Int,
        y: Int,
        source: WatchfaceDataSource,
        digits: UInt8,
        align: WatchfaceDigitAlign,
        zeroPad: Bool,
        gap: Int8,
        frames: [RawImage],
        unit: RawImage?
    )
    case list(
        x: Int,
        y: Int,
        source: WatchfaceDataSource,
        values: [Int32],
        frames: [RawImage]
    )
}

/// Costruttore clean-room del container Xiaomi `5A A5 34 12` per Smart Band 11 (`0x16 = 1`, header schermo 160 B).
/// Struttura verificata byte-per-byte su:
/// - Facet: `app/src/main/assets/web/js/maker/pack.js` (`layout`, `packFace`)
/// - Facet: `app/src/main/assets/web/js/face.js` (`KIND`, `parseFace`)
public enum WatchfaceContainerBuilder {
    public static let containerMagic: UInt32 = 0x1234_A55A
    public static let mainHeaderSize = WatchfaceFileInfo.mainHeaderSize
    public static let screenHeaderSize = 160
    public static let tableCount = 10
    public static let defaultScreenBackground: UInt32 = 0x8000_0000

    private static let kindImage = 2
    private static let kindList = 3
    private static let kindName = 6
    private static let kindWidget = 7

    private struct RecordEntry {
        let id: UInt32
        let data: Data
        let token: Int
    }

    /// Genera un ID numerico ASCII univoco (12 cifre, prefisso `91`) per evitare collisioni con quadranti stock.
    public static func generateUniqueID(now: Date = Date()) -> String {
        let secs = Int64(now.timeIntervalSince1970)
        let tail = abs(secs) % 1_000_000_000
        let jitter = Int64.random(in: 0...9)
        return String(format: "91%09lld%lld", tail, jitter)
    }

    public static func build(
        id: String,
        title: String,
        preview: RawImage,
        parts: [WatchfacePart],
        screenBackground: UInt32 = defaultScreenBackground
    ) throws -> Data {
        guard !id.isEmpty, id.count <= 14, id.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw WatchfaceCompilerError.invalidID(id)
        }
        guard preview.width == XiaomiConstants.band11Width,
              preview.height == XiaomiConstants.band11Height else {
            throw WatchfaceCompilerError.invalidPreviewSize(width: preview.width, height: preview.height)
        }

        var tables = Array(repeating: [RecordEntry](), count: tableCount)
        var counters = [0, 0, 0, 0, 0, 0, 1, 0, 0, 0]
        var tail: [RecordEntry] = []
        var nextToken = 1
        var imageCache: [RawImage: UInt32] = [:]
        var listCache: [[RawImage]: UInt32] = [:]

        func appendRecord(kind: Int, data: Data) -> UInt32 {
            let idValue = (UInt32(kind) << 24) | UInt32(counters[kind])
            counters[kind] += 1
            let entry = RecordEntry(id: idValue, data: data, token: nextToken)
            nextToken += 1
            tables[kind].append(entry)
            if kind >= 4 && kind != kindName {
                tail.append(entry)
            }
            return idValue
        }

        func internImage(_ image: RawImage) -> UInt32 {
            if let existing = imageCache[image] { return existing }
            let recordID = appendRecord(kind: kindImage, data: RLE4Encoder.imageRecord(for: image))
            imageCache[image] = recordID
            return recordID
        }

        func internList(_ frames: [RawImage]) throws -> UInt32 {
            if let existing = listCache[frames] { return existing }
            let recordData = try RLE4Encoder.listRecord(for: frames)
            let recordID = appendRecord(kind: kindList, data: recordData)
            listCache[frames] = recordID
            return recordID
        }

        for (index, part) in parts.enumerated() {
            let refID: UInt32
            let posX: Int
            let posY: Int

            switch part {
            case .image(let x, let y, let image):
                posX = x
                posY = y
                refID = internImage(image)
            case .number(let x, let y, let source, let digits, let align, let zeroPad, let gap, let frames, let unit):
                posX = x
                posY = y
                let listID = try internList(frames)
                let unitID = unit.map(internImage) ?? 0
                let widgetData = encodeNumberWidget(
                    source: source,
                    digits: digits,
                    align: align,
                    zeroPad: zeroPad,
                    gap: gap,
                    listID: listID,
                    unitID: unitID
                )
                refID = appendRecord(kind: kindWidget, data: widgetData)
            case .list(let x, let y, let source, let values, let frames):
                guard values.count == frames.count else {
                    throw WatchfaceCompilerError.invalidListValues(frameCount: frames.count, valueCount: values.count)
                }
                posX = x
                posY = y
                let listID = try internList(frames)
                let widgetData = encodeListWidget(source: source, listID: listID, values: values)
                refID = appendRecord(kind: kindWidget, data: widgetData)
            }

            let elementData = encodeElement(refID: refID, x: posX, y: posY)
            tables[0].append(RecordEntry(id: UInt32(index), data: elementData, token: nextToken))
            nextToken += 1
        }

        let previewEntry = RecordEntry(id: 0, data: RLE4Encoder.imageRecord(for: preview), token: nextToken)
        return assembleLayout(
            id: id,
            title: title,
            screenBackground: screenBackground,
            tables: tables,
            tail: tail,
            previewEntry: previewEntry
        )
    }

    private static func encodeElement(refID: UInt32, x: Int, y: Int) -> Data {
        var data = Data(capacity: 16)
        RLE4Encoder.appendUInt32LE(&data, refID)
        appendInt16LE(&data, Int16(clamping: x))
        appendInt16LE(&data, Int16(clamping: y))
        RLE4Encoder.appendUInt32LE(&data, 0)
        RLE4Encoder.appendUInt32LE(&data, 0)
        return data
    }

    private static func encodeNumberWidget(
        source: WatchfaceDataSource,
        digits: UInt8,
        align: WatchfaceDigitAlign,
        zeroPad: Bool,
        gap: Int8,
        listID: UInt32,
        unitID: UInt32
    ) -> Data {
        let (hi, lo) = source.bytes
        var data = Data(capacity: 20)
        data.append(hi)
        data.append(lo)
        data.append(digits)
        let flags: UInt8 = 0x10 | (zeroPad ? 4 : 0) | (align.rawValue & 0x03)
        data.append(flags)
        RLE4Encoder.appendUInt16LE(&data, 0)
        RLE4Encoder.appendUInt16LE(&data, 1000)
        RLE4Encoder.appendUInt32LE(&data, listID)
        data.append(0)
        data.append(UInt8(bitPattern: gap))
        RLE4Encoder.appendUInt16LE(&data, 0)
        RLE4Encoder.appendUInt32LE(&data, unitID)
        return data
    }

    private static func encodeListWidget(
        source: WatchfaceDataSource,
        listID: UInt32,
        values: [Int32]
    ) -> Data {
        let (hi, lo) = source.bytes
        var data = Data(capacity: 16 + values.count * 4)
        data.append(hi)
        data.append(lo)
        data.append(0)
        data.append(0x20)
        RLE4Encoder.appendUInt16LE(&data, 0)
        RLE4Encoder.appendUInt16LE(&data, 1000)
        RLE4Encoder.appendUInt32LE(&data, listID)
        RLE4Encoder.appendUInt32LE(&data, 0x200)
        for value in values {
            RLE4Encoder.appendUInt32LE(&data, UInt32(bitPattern: value))
        }
        return data
    }

    private static func assembleLayout(
        id: String,
        title: String,
        screenBackground: UInt32,
        tables: [[RecordEntry]],
        tail: [RecordEntry],
        previewEntry: RecordEntry
    ) -> Data {
        let headEnd = mainHeaderSize + screenHeaderSize
        let totalRows = tables.reduce(0) { $0 + $1.count }
        var cursor = headEnd + totalRows * 16
        var offsets: [Int: Int] = [:]
        var ordered: [RecordEntry] = []

        func place(_ entry: RecordEntry) {
            guard offsets[entry.token] == nil else { return }
            offsets[entry.token] = cursor
            ordered.append(entry)
            cursor += entry.data.count
        }

        // Ordine esatto di Facet `pack.js:layout`: elements -> names -> preview -> images -> lists -> tail -> resto
        for entry in tables[0] { place(entry) }
        for entry in tables[kindName] { place(entry) }
        place(previewEntry)
        for tableIndex in [kindImage, kindList] {
            for entry in tables[tableIndex] { place(entry) }
        }
        for entry in tail { place(entry) }
        for table in tables {
            for entry in table { place(entry) }
        }

        let previewOffset = UInt32(offsets[previewEntry.token] ?? 0)
        var out = Data(capacity: cursor)

        // Header principale (0x00..0xA8, 168 B)
        RLE4Encoder.appendUInt32LE(&out, containerMagic)
        RLE4Encoder.appendUInt16LE(&out, 0)
        RLE4Encoder.appendUInt16LE(&out, 1)
        out.append(Data(repeating: 0, count: 8))
        RLE4Encoder.appendUInt32LE(&out, 0x800)
        RLE4Encoder.appendUInt16LE(&out, 0)
        RLE4Encoder.appendUInt16LE(&out, 1) // Header schermo esteso da 160 B (Band 11)
        RLE4Encoder.appendUInt32LE(&out, 0)
        RLE4Encoder.appendUInt16LE(&out, 1) // 1 schermata ("norm")
        RLE4Encoder.appendUInt16LE(&out, 1)
        RLE4Encoder.appendUInt32LE(&out, previewOffset)
        RLE4Encoder.appendUInt32LE(&out, 0)
        appendFixedUTF8(&out, string: id, maxLength: 14)
        out.append(Data(repeating: 0, count: 0x68 - out.count))
        appendFixedUTF8(&out, string: title, maxLength: 56)
        out.append(Data(repeating: 0, count: mainHeaderSize - out.count))

        // Header schermata 0 (160 B)
        RLE4Encoder.appendUInt32LE(&out, screenBackground)
        RLE4Encoder.appendUInt32LE(&out, previewOffset)
        var rowOffset = headEnd
        for table in tables {
            RLE4Encoder.appendUInt32LE(&out, UInt32(table.count))
            RLE4Encoder.appendUInt32LE(&out, UInt32(rowOffset))
            rowOffset += table.count * 16
        }
        appendFixedUTF8(&out, string: "norm", maxLength: 68)
        RLE4Encoder.appendUInt32LE(&out, 0)

        // Tabella directory dei record (16 B per voce)
        for table in tables {
            for entry in table {
                RLE4Encoder.appendUInt32LE(&out, entry.id)
                RLE4Encoder.appendUInt32LE(&out, 0)
                RLE4Encoder.appendUInt32LE(&out, UInt32(offsets[entry.token] ?? 0))
                RLE4Encoder.appendUInt32LE(&out, UInt32(entry.data.count))
            }
        }

        // Payload dei record nell'ordine calcolato
        for entry in ordered {
            out.append(entry.data)
        }

        return out
    }

    private static func appendFixedUTF8(_ data: inout Data, string: String, maxLength: Int) {
        var bytes: [UInt8] = []
        for scalar in string.unicodeScalars {
            let encoded = Array(String(scalar).utf8)
            if bytes.count + encoded.count > maxLength { break }
            bytes.append(contentsOf: encoded)
        }
        data.append(contentsOf: bytes)
        if bytes.count < maxLength {
            data.append(Data(repeating: 0, count: maxLength - bytes.count))
        }
    }

    private static func appendInt16LE(_ data: inout Data, _ value: Int16) {
        RLE4Encoder.appendUInt16LE(&data, UInt16(bitPattern: value))
    }
}
