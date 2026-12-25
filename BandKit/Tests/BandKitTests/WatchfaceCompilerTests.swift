import Foundation
import XCTest
@testable import BandKit

final class WatchfaceCompilerTests: XCTestCase {
    private func readU16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private func readU32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }

    func testRLE4RoundtripMixedAndLongRuns() throws {
        // Arrange: 200x2 image mixing long solid run (>127), alternating literals, and transparent pixels
        let width = 200
        let height = 2
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for x in 0..<150 {
            let off = x * 4
            rgba[off] = 0x10
            rgba[off + 1] = 0x80
            rgba[off + 2] = 0xFF
            rgba[off + 3] = 0xFF
        }
        for x in 150..<190 {
            let off = x * 4
            rgba[off] = UInt8((x * 13) & 0xFF)
            rgba[off + 1] = UInt8((x * 29) & 0xFF)
            rgba[off + 2] = UInt8((x * 47) & 0xFF)
            rgba[off + 3] = 0xFF
        }
        for x in 190..<200 {
            // RGB != 0 con alpha == 0: devono essere azzerati per la compressione
            let off = x * 4
            rgba[off] = 0xAA
            rgba[off + 1] = 0xBB
            rgba[off + 2] = 0xCC
            rgba[off + 3] = 0x00
        }
        // Riga 2 con singolo pixel finale diverso
        let last = (width * height - 1) * 4
        rgba[last] = 0x55
        rgba[last + 1] = 0x66
        rgba[last + 2] = 0x77
        rgba[last + 3] = 0xFF

        let original = try RawImage(width: width, height: height, rgba: rgba)

        // Act
        let packed = RLE4Encoder.packedStream(for: original)
        let decoded = try RLE4Encoder.decodePackedStream(packed, width: width, height: height)

        // Assert
        var expectedRGBA = rgba
        for idx in 190..<200 {
            let off = idx * 4
            expectedRGBA[off] = 0
            expectedRGBA[off + 1] = 0
            expectedRGBA[off + 2] = 0
            expectedRGBA[off + 3] = 0
        }
        XCTAssertEqual(decoded.width, width)
        XCTAssertEqual(decoded.height, height)
        XCTAssertEqual(decoded.rgba, expectedRGBA)
    }

    func testListRecordHeaderAndValidation() throws {
        // Arrange
        let frameA = try RawImage.solid(width: 8, height: 10, r: 255, g: 0, b: 0)
        let frameB = try RawImage.solid(width: 8, height: 10, r: 0, g: 255, b: 0)
        let wrongSize = try RawImage.solid(width: 9, height: 10, r: 0, g: 0, b: 255)

        // Act
        let record = try RLE4Encoder.listRecord(for: [frameA, frameB])
        let bytes = Array(record)

        // Assert
        XCTAssertEqual(bytes[0], 0)
        XCTAssertEqual(bytes[1], 2)
        XCTAssertEqual(bytes[2], 4)
        XCTAssertEqual(readU16(bytes, 4), 8)
        XCTAssertEqual(readU16(bytes, 6), 10)
        // Table of 2 u32 lengths at 12..20, first stream magic 0x5AA521E0 at 20
        XCTAssertEqual(readU32(bytes, 12 + 8), RLE4Encoder.magic)

        XCTAssertThrowsError(try RLE4Encoder.listRecord(for: []))
        XCTAssertThrowsError(try RLE4Encoder.listRecord(for: [frameA, wrongSize]))
    }

    func testContainerBuilderFullRoundtripAndDeduplication() throws {
        // Arrange
        let bg = try RawImage.solid(width: 212, height: 520, r: 16, g: 26, b: 51)
        let preview = try RawImage.solid(width: 212, height: 520, r: 16, g: 26, b: 51)
        let digitFrames = try (0..<11).map { idx in
            try RawImage.solid(width: 10, height: 16, r: UInt8(idx * 20), g: 200, b: 255)
        }
        let weekdayFrames = try (0..<7).map { idx in
            try RawImage.solid(width: 30, height: 14, r: 255, g: UInt8(idx * 30), b: 100)
        }
        let unit = try RawImage.solid(width: 8, height: 16, r: 255, g: 200, b: 0)

        let parts: [WatchfacePart] = [
            .image(x: 0, y: 0, image: bg),
            .image(x: 0, y: 0, image: bg), // duplicato: deve essere deduplicato in table 2
            .number(x: 40, y: 120, source: .hourTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digitFrames, unit: nil),
            .number(x: 52, y: 120, source: .hourOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digitFrames, unit: nil),
            .number(x: 70, y: 120, source: .minuteTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digitFrames, unit: nil),
            .number(x: 82, y: 120, source: .minuteOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digitFrames, unit: nil),
            .list(x: 40, y: 200, source: .weekday, values: [0, 1, 2, 3, 4, 5, 6], frames: weekdayFrames),
            .number(x: 106, y: 310, source: .steps, digits: 5, align: .center, zeroPad: false, gap: 0, frames: digitFrames, unit: nil),
            .number(x: 106, y: 380, source: .battery, digits: 3, align: .center, zeroPad: false, gap: 0, frames: digitFrames, unit: unit),
        ]

        // Act
        let compiled = try WatchfaceContainerBuilder.build(
            id: "910000001234",
            title: "Test Band11",
            preview: preview,
            parts: parts
        )
        let bytes = Array(compiled)

        // Assert: header principale e parser Fase 2
        let info = try WatchfaceFileInfo.parse(compiled)
        XCTAssertEqual(info.id, "910000001234")
        XCTAssertEqual(info.title, "Test Band11")
        XCTAssertEqual(readU32(bytes, 0), 0x1234_A55A)
        XCTAssertEqual(readU16(bytes, 0x16), 1)
        XCTAssertEqual(readU16(bytes, 0x1C), 1)

        // Preview offset valido e 212x520
        let previewOff = Int(readU32(bytes, 0x20))
        XCTAssertGreaterThanOrEqual(previewOff, WatchfaceContainerBuilder.mainHeaderSize + WatchfaceContainerBuilder.screenHeaderSize)
        XCTAssertEqual(readU16(bytes, previewOff + 4), 212)
        XCTAssertEqual(readU16(bytes, previewOff + 6), 520)

        // Verifica tabelle in header schermo 0 (offset 0xA8)
        let screenBase = WatchfaceContainerBuilder.mainHeaderSize
        let elemCount = Int(readU32(bytes, screenBase + 8 + 0 * 8))
        let imgCount = Int(readU32(bytes, screenBase + 8 + 2 * 8))
        let listCount = Int(readU32(bytes, screenBase + 8 + 3 * 8))
        let widgetCount = Int(readU32(bytes, screenBase + 8 + 7 * 8))
        XCTAssertEqual(elemCount, parts.count)
        XCTAssertEqual(imgCount, 2) // bg (deduplicato!) + unit '%'
        XCTAssertEqual(listCount, 2) // digitFrames (riutilizzato 6 volte!) + weekdayFrames
        XCTAssertEqual(widgetCount, 7)

        // Verifica bounds e kind di ogni voce directory
        for table in 0..<WatchfaceContainerBuilder.tableCount {
            let count = Int(readU32(bytes, screenBase + 8 + table * 8))
            let rowStart = Int(readU32(bytes, screenBase + 12 + table * 8))
            for idx in 0..<count {
                let entry = rowStart + idx * 16
                let recID = readU32(bytes, entry)
                let recOff = Int(readU32(bytes, entry + 8))
                let recLen = Int(readU32(bytes, entry + 12))
                XCTAssertEqual(Int(recID >> 24), table)
                XCTAssertGreaterThan(recLen, 0)
                XCTAssertLessThanOrEqual(recOff + recLen, bytes.count)
            }
        }

        // Verifica che i codici sorgente nei widget siano esattamente quelli di Facet
        let widgetStart = Int(readU32(bytes, screenBase + 12 + 7 * 8))
        let expectedSources = ["0A11", "0911", "1211", "1111", "2012", "0821", "0841"]
        for (idx, expected) in expectedSources.enumerated() {
            let entry = widgetStart + idx * 16
            let recOff = Int(readU32(bytes, entry + 8))
            let srcHex = String(format: "%02X%02X", bytes[recOff], bytes[recOff + 1])
            XCTAssertEqual(srcHex, expected)
        }

        // Verifica compatibilita' con MASS framing della Fase 2
        let massPayload = try MassFraming.buildPayload(fileData: compiled, md5: info.md5)
        let massParts = try MassFraming.splitIntoParts(payload: massPayload, sliceLength: 6144)
        XCTAssertFalse(massParts.isEmpty)
    }

    func testContainerBuilderValidationAndDesignNormalization() throws {
        let preview = try RawImage.solid(width: 212, height: 520, r: 0, g: 0, b: 0)
        let wrongPreview = try RawImage.solid(width: 192, height: 490, r: 0, g: 0, b: 0)

        XCTAssertThrowsError(try WatchfaceContainerBuilder.build(id: "abc", title: "Bad", preview: preview, parts: []))
        XCTAssertThrowsError(try WatchfaceContainerBuilder.build(id: "123456789012345", title: "TooLong", preview: preview, parts: []))
        XCTAssertThrowsError(try WatchfaceContainerBuilder.build(id: "91001", title: "WrongSize", preview: wrongPreview, parts: []))

        let clamped = WatchfaceDesign(title: "   ", dimOpacity: 5.0, timeY: -20, timeSize: 200).normalized()
        XCTAssertEqual(clamped.title, "Band11 Custom")
        XCTAssertEqual(clamped.dimOpacity, 0.75)
        XCTAssertEqual(clamped.timeY, 48)
        XCTAssertEqual(clamped.timeSize, 78)
        XCTAssertEqual(WatchfaceDesign.italianWeekdaysShort.count, 7)

        let generated = WatchfaceContainerBuilder.generateUniqueID()
        XCTAssertTrue(generated.count <= 14)
        XCTAssertTrue(generated.allSatisfy { $0.isASCII && $0.isNumber })
    }
}
