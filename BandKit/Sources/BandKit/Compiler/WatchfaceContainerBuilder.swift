import Foundation

/// Codici sorgente dati verificati esclusivamente su:
/// - Facet: `app/src/main/assets/web/js/maker/parts.js` (`SRC`, `hourToks`, `MIN`, `SEC`, `date`, `ampm`, `weather`, `status`)
public enum WatchfaceDataSource: String, CaseIterable, Sendable {
    // Ora
    case hourTens = "0A11"
    case hourOnes = "0911"
    case hourFull = "0811"
    case minuteTens = "1211"
    case minuteOnes = "1111"
    case minuteFull = "1011"
    case secondTens = "1A11"
    case secondOnes = "1911"
    case secondFull = "1811"
    case ampm = "0813"

    // Data
    case dayTens = "1A12"
    case dayOnes = "1912"
    case dayFull = "1812"
    case monthTens = "1212"
    case monthOnes = "1112"
    case monthFull = "1012"
    case year = "0812"
    case weekday = "2012"

    // Salute, attivita', sistema
    case steps = "0821"
    case stepsPercent = "1021"
    case heartRate = "0822"
    case calories = "0823"
    case caloriesPercent = "1023"
    case standing = "0824"
    case standingPercent = "1024"
    case spo2 = "0825"
    case stress = "0826"
    case sleepScore = "0828"
    case battery = "0841"
    case temperature = "2031"

    // Meteo e stato
    case weatherCondition = "3031"
    case bluetoothStatus = "2041"
    case dndStatus = "1841"
    case lockStatus = "3041"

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
    case animation(x: Int, y: Int, intervalMs: UInt16, repeatCount: UInt16, frames: [RawImage])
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
    case hand(
        x: Int,
        y: Int,
        source: WatchfaceDataSource,
        intervalMs: UInt16,
        min: Int32,
        max: Int32,
        pivotX: Int16,
        pivotY: Int16,
        fromAngleTenths: Int16,
        toAngleTenths: Int16,
        image: RawImage
    )
}

/// Specifiche di una schermata del container (`"norm"` principale oppure `"night"` Always-On).
public struct WatchfaceScreenSpec: Sendable {
    public let name: String
    public let background: UInt32
    public let parts: [WatchfacePart]

    public init(
        name: String,
        background: UInt32 = WatchfaceContainerBuilder.defaultScreenBackground,
        parts: [WatchfacePart]
    ) {
        self.name = name
        self.background = background
        self.parts = parts
    }
}

/// Costruttore clean-room del container Xiaomi `5A A5 34 12` per Smart Band 11 (`0x16 = 1`, header schermo 160 B).
/// Supporta schermata singola (`"norm"`) o doppia con Always-On Display (`"norm"` + `"night"`).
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
    private static let kindAnim = 4
    private static let kindName = 6
    private static let kindWidget = 7

    private struct RecordEntry {
        let id: UInt32
        let data: Data
        let token: Int
    }

    private struct BuiltScreen {
        let name: String
        let background: UInt32
        let tables: [[RecordEntry]]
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
        aodParts: [WatchfacePart]? = nil,
        screenBackground: UInt32 = defaultScreenBackground
    ) throws -> Data {
        var screens = [WatchfaceScreenSpec(name: "norm", background: screenBackground, parts: parts)]
        if let aodParts, !aodParts.isEmpty {
            screens.append(WatchfaceScreenSpec(name: "night", background: defaultScreenBackground, parts: aodParts))
        }
        return try build(id: id, title: title, preview: preview, screens: screens)
    }

    public static func build(
        id: String,
        title: String,
        preview: RawImage,
        screens: [WatchfaceScreenSpec]
    ) throws -> Data {
        guard !id.isEmpty, id.count <= 14, id.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            throw WatchfaceCompilerError.invalidID(id)
        }
        guard preview.width == XiaomiConstants.band11Width,
              preview.height == XiaomiConstants.band11Height else {
            throw WatchfaceCompilerError.invalidPreviewSize(width: preview.width, height: preview.height)
        }
        guard !screens.isEmpty, screens.count <= 2 else {
            throw WatchfaceCompilerError.invalidCompressedStream(BandKitL10n.format("invalid screen count (%d)", screens.count))
        }

        // Contatori globali e tail condivisi tra tutte le schermate (Facet pack.js:103-107).
        var counters = [0, 0, 0, 0, 0, 0, 1, 0, 0, 0]
        var tail: [RecordEntry] = []
        var nextToken = 1
        var builtScreens: [BuiltScreen] = []

        for (screenIndex, spec) in screens.enumerated() {
            var tables = Array(repeating: [RecordEntry](), count: tableCount)
            var imageCache: [RawImage: UInt32] = [:]
            var listCache: [[RawImage]: UInt32] = [:]

            func appendRecord(kind: Int, data: Data) -> UInt32 {
                let idValue = (UInt32(kind) << 24) | UInt32(counters[kind])
                counters[kind] += 1
                let entry = RecordEntry(id: idValue, data: data, token: nextToken)
                nextToken += 1
                tables[kind].append(entry)
                if kind >= kindAnim && kind != kindName {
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

            for (index, part) in spec.parts.enumerated() {
                let (refID, posX, posY) = try encodePart(
                    part,
                    internImage: internImage,
                    internList: internList,
                    appendRecord: appendRecord
                )
                let elementData = encodeElement(refID: refID, x: posX, y: posY)
                tables[0].append(RecordEntry(id: UInt32(index), data: elementData, token: nextToken))
                nextToken += 1
            }

            let resolvedName = spec.name.isEmpty ? (screenIndex == 0 ? "norm" : "night") : spec.name
            builtScreens.append(BuiltScreen(name: resolvedName, background: spec.background, tables: tables))
        }

        let previewEntry = RecordEntry(id: 0, data: RLE4Encoder.imageRecord(for: preview), token: nextToken)
        return assembleLayout(
            id: id,
            title: title,
            screens: builtScreens,
            tail: tail,
            previewEntry: previewEntry
        )
    }

    private static func encodePart(
        _ part: WatchfacePart,
        internImage: (RawImage) -> UInt32,
        internList: ([RawImage]) throws -> UInt32,
        appendRecord: (Int, Data) -> UInt32
    ) throws -> (UInt32, Int, Int) {
        switch part {
        case .image(let x, let y, let image):
            return (internImage(image), x, y)
        case .animation(let x, let y, let intervalMs, let repeatCount, let frames):
            let listID = try internList(frames)
            let animData = encodeAnimation(listID: listID, intervalMs: intervalMs, repeatCount: repeatCount)
            return (appendRecord(kindAnim, animData), x, y)
        case .number(let x, let y, let source, let digits, let align, let zeroPad, let gap, let frames, let unit):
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
            return (appendRecord(kindWidget, widgetData), x, y)
        case .list(let x, let y, let source, let values, let frames):
            guard values.count == frames.count else {
                throw WatchfaceCompilerError.invalidListValues(frameCount: frames.count, valueCount: values.count)
            }
            let listID = try internList(frames)
            let widgetData = encodeListWidget(source: source, listID: listID, values: values)
            return (appendRecord(kindWidget, widgetData), x, y)
        case .hand(let x, let y, let source, let intervalMs, let minVal, let maxVal, let pivotX, let pivotY, let fromAngleTenths, let toAngleTenths, let image):
            let imageID = internImage(image)
            let widgetData = encodeHandWidget(
                source: source,
                intervalMs: intervalMs,
                imageID: imageID,
                minVal: minVal,
                maxVal: maxVal,
                pivotX: pivotX,
                pivotY: pivotY,
                fromAngleTenths: fromAngleTenths,
                toAngleTenths: toAngleTenths
            )
            return (appendRecord(kindWidget, widgetData), x, y)
        }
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

    private static func encodeAnimation(listID: UInt32, intervalMs: UInt16, repeatCount: UInt16) -> Data {
        // Facet pack.js:119: u32(listID) + u16(0) + u16(ms) + u16(repeat) + u16(0)
        var data = Data(capacity: 12)
        RLE4Encoder.appendUInt32LE(&data, listID)
        RLE4Encoder.appendUInt16LE(&data, 0)
        RLE4Encoder.appendUInt16LE(&data, intervalMs)
        RLE4Encoder.appendUInt16LE(&data, repeatCount)
        RLE4Encoder.appendUInt16LE(&data, 0)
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
        data.append(0x10 | (zeroPad ? 4 : 0) | (align.rawValue & 0x03))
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

    private static func encodeHandWidget(
        source: WatchfaceDataSource,
        intervalMs: UInt16,
        imageID: UInt32,
        minVal: Int32,
        maxVal: Int32,
        pivotX: Int16,
        pivotY: Int16,
        fromAngleTenths: Int16,
        toAngleTenths: Int16
    ) -> Data {
        // Facet pack.js:129:
        // src(2) + 0 + 0x30 + u16(0) + u16(ms) + u32(img) + i32(min*256) + i32(max*256) + i16(px) + i16(py) + i16(from) + i16(to) + u32(0)
        let (hi, lo) = source.bytes
        var data = Data(capacity: 32)
        data.append(hi)
        data.append(lo)
        data.append(0)
        data.append(0x30)
        RLE4Encoder.appendUInt16LE(&data, 0)
        RLE4Encoder.appendUInt16LE(&data, intervalMs)
        RLE4Encoder.appendUInt32LE(&data, imageID)
        RLE4Encoder.appendUInt32LE(&data, UInt32(bitPattern: minVal &* 256))
        RLE4Encoder.appendUInt32LE(&data, UInt32(bitPattern: maxVal &* 256))
        appendInt16LE(&data, pivotX)
        appendInt16LE(&data, pivotY)
        appendInt16LE(&data, fromAngleTenths)
        appendInt16LE(&data, toAngleTenths)
        RLE4Encoder.appendUInt32LE(&data, 0)
        return data
    }

    private static func assembleLayout(
        id: String,
        title: String,
        screens: [BuiltScreen],
        tail: [RecordEntry],
        previewEntry: RecordEntry
    ) -> Data {
        let headEnd = mainHeaderSize + screens.count * screenHeaderSize
        let totalRows = screens.reduce(0) { acc, screen in
            acc + screen.tables.reduce(0) { $0 + $1.count }
        }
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
        for screen in screens { for entry in screen.tables[0] { place(entry) } }
        for screen in screens { for entry in screen.tables[kindName] { place(entry) } }
        place(previewEntry)
        for tableIndex in [kindImage, kindList] {
            for screen in screens { for entry in screen.tables[tableIndex] { place(entry) } }
        }
        for entry in tail { place(entry) }
        for screen in screens {
            for table in screen.tables {
                for entry in table { place(entry) }
            }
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
        RLE4Encoder.appendUInt16LE(&out, UInt16(screens.count))
        RLE4Encoder.appendUInt16LE(&out, screens.count > 1 ? 6 : 1)
        RLE4Encoder.appendUInt32LE(&out, previewOffset)
        RLE4Encoder.appendUInt32LE(&out, 0)
        appendFixedUTF8(&out, string: id, maxLength: 14)
        out.append(Data(repeating: 0, count: 0x68 - out.count))
        appendFixedUTF8(&out, string: title, maxLength: 56)
        out.append(Data(repeating: 0, count: mainHeaderSize - out.count))

        // Header per ogni schermata (160 B ciascuno)
        var rowOffset = headEnd
        for (screenIndex, screen) in screens.enumerated() {
            RLE4Encoder.appendUInt32LE(&out, screen.background)
            RLE4Encoder.appendUInt32LE(&out, screenIndex == 0 ? previewOffset : 0)
            for table in screen.tables {
                RLE4Encoder.appendUInt32LE(&out, UInt32(table.count))
                RLE4Encoder.appendUInt32LE(&out, UInt32(rowOffset))
                rowOffset += table.count * 16
            }
            appendFixedUTF8(&out, string: screen.name, maxLength: 68)
            RLE4Encoder.appendUInt32LE(&out, UInt32(screenIndex))
        }

        // Tabella directory dei record (16 B per voce)
        for screen in screens {
            for table in screen.tables {
                for entry in table {
                    RLE4Encoder.appendUInt32LE(&out, entry.id)
                    RLE4Encoder.appendUInt32LE(&out, 0)
                    RLE4Encoder.appendUInt32LE(&out, UInt32(offsets[entry.token] ?? 0))
                    RLE4Encoder.appendUInt32LE(&out, UInt32(entry.data.count))
                }
            }
        }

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
