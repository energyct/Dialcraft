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

    private func readI32(_ bytes: [UInt8], _ offset: Int) -> Int32 {
        Int32(bitPattern: readU32(bytes, offset))
    }

    private func readI16(_ bytes: [UInt8], _ offset: Int) -> Int16 {
        Int16(bitPattern: readU16(bytes, offset))
    }

    private func readCString(_ bytes: [UInt8], _ offset: Int, maxLen: Int) -> String {
        var slice: [UInt8] = []
        for idx in offset..<min(bytes.count, offset + maxLen) {
            if bytes[idx] == 0 { break }
            slice.append(bytes[idx])
        }
        return String(bytes: slice, encoding: .utf8) ?? ""
    }

    func testRLE4RoundtripMixedAndLongRuns() throws {
        // Arrange
        let width = 200
        let height = 2
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for x in 0..<150 {
            let off = x * 4
            rgba[off] = 0x10; rgba[off + 1] = 0x80; rgba[off + 2] = 0xFF; rgba[off + 3] = 0xFF
        }
        for x in 150..<190 {
            let off = x * 4
            rgba[off] = UInt8((x * 13) & 0xFF)
            rgba[off + 1] = UInt8((x * 29) & 0xFF)
            rgba[off + 2] = UInt8((x * 47) & 0xFF)
            rgba[off + 3] = 0xFF
        }
        for x in 190..<200 {
            let off = x * 4
            rgba[off] = 0xAA; rgba[off + 1] = 0xBB; rgba[off + 2] = 0xCC; rgba[off + 3] = 0x00
        }
        let last = (width * height - 1) * 4
        rgba[last] = 0x55; rgba[last + 1] = 0x66; rgba[last + 2] = 0x77; rgba[last + 3] = 0xFF

        let original = try RawImage(width: width, height: height, rgba: rgba)

        // Act
        let packed = RLE4Encoder.packedStream(for: original)
        let decoded = try RLE4Encoder.decodePackedStream(packed, width: width, height: height)

        // Assert
        var expectedRGBA = rgba
        for idx in 190..<200 {
            let off = idx * 4
            expectedRGBA[off] = 0; expectedRGBA[off + 1] = 0; expectedRGBA[off + 2] = 0; expectedRGBA[off + 3] = 0
        }
        XCTAssertEqual(decoded.rgba, expectedRGBA)
    }

    func testListRecordHeaderAndValidation() throws {
        let frameA = try RawImage.solid(width: 8, height: 10, r: 255, g: 0, b: 0)
        let frameB = try RawImage.solid(width: 8, height: 10, r: 0, g: 255, b: 0)
        let wrongSize = try RawImage.solid(width: 9, height: 10, r: 0, g: 0, b: 255)

        let record = try RLE4Encoder.listRecord(for: [frameA, frameB])
        let bytes = Array(record)

        XCTAssertEqual(bytes[0], 0)
        XCTAssertEqual(bytes[1], 2)
        XCTAssertEqual(bytes[2], 4)
        XCTAssertEqual(readU16(bytes, 4), 8)
        XCTAssertEqual(readU16(bytes, 6), 10)
        XCTAssertEqual(readU32(bytes, 20), RLE4Encoder.magic)

        XCTAssertThrowsError(try RLE4Encoder.listRecord(for: []))
        XCTAssertThrowsError(try RLE4Encoder.listRecord(for: [frameA, wrongSize]))
    }

    func testMultiScreenAODHandAndAnimationContainer() throws {
        // Arrange
        let bg = try RawImage.solid(width: 212, height: 520, r: 16, g: 26, b: 51)
        let preview = try RawImage.solid(width: 212, height: 520, r: 16, g: 26, b: 51)
        let handImg = try RawImage.solid(width: 6, height: 60, r: 255, g: 255, b: 255)
        let blinkOn = try RawImage.solid(width: 8, height: 24, r: 255, g: 255, b: 255)
        let blinkOff = try RawImage.solid(width: 8, height: 24, r: 0, g: 0, b: 0, a: 0)
        let digits = try (0..<11).map { idx in
            try RawImage.solid(width: 10, height: 16, r: UInt8(idx * 20), g: 200, b: 255)
        }

        let normParts: [WatchfacePart] = [
            .image(x: 0, y: 0, image: bg),
            .image(x: 0, y: 0, image: bg), // duplicato: deduplicato su schermo 0
            .animation(x: 102, y: 140, intervalMs: 1000, repeatCount: 0, frames: [blinkOn, blinkOff]),
            .hand(
                x: 103, y: 100,
                source: .hourFull,
                intervalMs: 1000,
                min: 0, max: 24,
                pivotX: 3, pivotY: 50,
                fromAngleTenths: 0, toAngleTenths: 7200,
                image: handImg
            ),
            .number(x: 106, y: 310, source: .heartRate, digits: 3, align: .center, zeroPad: false, gap: 0, frames: digits, unit: nil),
        ]
        let aodParts: [WatchfacePart] = [
            .number(x: 60, y: 180, source: .hourTens, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digits, unit: nil),
            .number(x: 72, y: 180, source: .hourOnes, digits: 1, align: .left, zeroPad: true, gap: 0, frames: digits, unit: nil),
        ]

        // Act
        let compiled = try WatchfaceContainerBuilder.build(
            id: "910000009999",
            title: "Band11 v1 AOD",
            preview: preview,
            parts: normParts,
            aodParts: aodParts
        )
        let bytes = Array(compiled)

        // Assert: header principale multi-schermo (Facet pack.js:88)
        let info = try WatchfaceFileInfo.parse(compiled)
        XCTAssertEqual(info.id, "910000009999")
        XCTAssertEqual(info.title, "Band11 v1 AOD")
        XCTAssertEqual(readU32(bytes, 0), 0x1234_A55A)
        XCTAssertEqual(readU16(bytes, 0x16), 1)
        XCTAssertEqual(readU16(bytes, 0x1C), 2)
        XCTAssertEqual(readU16(bytes, 0x1E), 6)

        // Preview offset valido
        let previewOff = Int(readU32(bytes, 0x20))
        XCTAssertEqual(readU16(bytes, previewOff + 4), 212)
        XCTAssertEqual(readU16(bytes, previewOff + 6), 520)

        // Schermata 0 ("norm") e Schermata 1 ("night")
        let s0 = WatchfaceContainerBuilder.mainHeaderSize
        let s1 = s0 + WatchfaceContainerBuilder.screenHeaderSize
        XCTAssertEqual(readU32(bytes, s0 + 4), UInt32(previewOff))
        XCTAssertEqual(readU32(bytes, s1 + 4), 0)
        XCTAssertEqual(readCString(bytes, s0 + 88, maxLen: 68), "norm")
        XCTAssertEqual(readCString(bytes, s1 + 88, maxLen: 68), "night")
        XCTAssertEqual(readU32(bytes, s0 + 156), 0)
        XCTAssertEqual(readU32(bytes, s1 + 156), 1)

        // Verifica deduplicazione immagini su schermo 0 (bg duplicato + handImg => 2 immagini, non 3)
        let imageCount = Int(readU32(bytes, s0 + 8 + 2 * 8))
        XCTAssertEqual(imageCount, 2)

        // Verifica record animazione (kind=4, 12 B) su schermo 0
        let animCount = Int(readU32(bytes, s0 + 8 + 4 * 8))
        let animRow = Int(readU32(bytes, s0 + 12 + 4 * 8))
        XCTAssertEqual(animCount, 1)
        let animOff = Int(readU32(bytes, animRow + 8))
        let animLen = Int(readU32(bytes, animRow + 12))
        XCTAssertEqual(animLen, 12)
        XCTAssertEqual(readU16(bytes, animOff + 6), 1000)
        XCTAssertEqual(readU16(bytes, animOff + 8), 0)

        // Verifica record lancetta .hand (kind=7, type=0x30, 32 B) su schermo 0
        let widgetRow0 = Int(readU32(bytes, s0 + 12 + 7 * 8))
        let handOff = Int(readU32(bytes, widgetRow0 + 8))
        let handLen = Int(readU32(bytes, widgetRow0 + 12))
        XCTAssertEqual(handLen, 32)
        XCTAssertEqual(String(format: "%02X%02X", bytes[handOff], bytes[handOff + 1]), "0811")
        XCTAssertEqual(bytes[handOff + 3], 0x30)
        XCTAssertEqual(readU16(bytes, handOff + 6), 1000)
        XCTAssertEqual(readI32(bytes, handOff + 12), 0)
        XCTAssertEqual(readI32(bytes, handOff + 16), 24 * 256)
        XCTAssertEqual(readI16(bytes, handOff + 20), 3)
        XCTAssertEqual(readI16(bytes, handOff + 22), 50)
        XCTAssertEqual(readI16(bytes, handOff + 24), 0)
        XCTAssertEqual(readI16(bytes, handOff + 26), 7200)

        // Verifica bounds continui per tutte le tabelle di entrambe le schermate
        var expectedRow = WatchfaceContainerBuilder.mainHeaderSize + 2 * WatchfaceContainerBuilder.screenHeaderSize
        for screenBase in [s0, s1] {
            for table in 0..<WatchfaceContainerBuilder.tableCount {
                let count = Int(readU32(bytes, screenBase + 8 + table * 8))
                let rowStart = Int(readU32(bytes, screenBase + 12 + table * 8))
                XCTAssertEqual(rowStart, expectedRow)
                for idx in 0..<count {
                    let entry = rowStart + idx * 16
                    let recID = readU32(bytes, entry)
                    let recOff = Int(readU32(bytes, entry + 8))
                    let recLen = Int(readU32(bytes, entry + 12))
                    XCTAssertEqual(Int(recID >> 24), table)
                    XCTAssertLessThanOrEqual(recOff + recLen, bytes.count)
                }
                expectedRow += count * 16
            }
        }

        // Verifica compatibilita' MASS Fase 2
        let massPayload = try MassFraming.buildPayload(fileData: compiled, md5: info.md5)
        let massParts = try MassFraming.splitIntoParts(payload: massPayload, sliceLength: 6144)
        XCTAssertFalse(massParts.isEmpty)
    }

    func testAllVerifiedDataSourcesAndPresets() throws {
        // Verifica decodifica hex di tutti i source code
        for source in WatchfaceDataSource.allCases {
            let (hi, lo) = source.bytes
            XCTAssertEqual(String(format: "%02X%02X", hi, lo), source.rawValue)
        }

        // Verifica codifica JSON, normalizzazione e coordinate valide di tutti i 6 preset
        XCTAssertEqual(WatchfaceDesign.allPresets.count, 6)
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for preset in WatchfaceDesign.allPresets {
            let normalized = preset.normalized()
            let json = try encoder.encode(normalized)
            let roundtrip = try decoder.decode(WatchfaceDesign.self, from: json)
            XCTAssertEqual(roundtrip, normalized)
            XCTAssertEqual(roundtrip.slots.count, 4)
            for slot in roundtrip.slots {
                XCTAssertTrue((0...WatchfaceDesign.width).contains(slot.x))
                XCTAssertTrue((0...WatchfaceDesign.height).contains(slot.y))
            }
        }
    }

    func testContainerValidationAndColorDimming() throws {
        let preview = try RawImage.solid(width: 212, height: 520, r: 0, g: 0, b: 0)
        let wrongPreview = try RawImage.solid(width: 192, height: 490, r: 0, g: 0, b: 0)

        XCTAssertThrowsError(try WatchfaceContainerBuilder.build(id: "abc", title: "Bad", preview: preview, parts: []))
        XCTAssertThrowsError(try WatchfaceContainerBuilder.build(id: "123456789012345", title: "TooLong", preview: preview, parts: []))
        XCTAssertThrowsError(try WatchfaceContainerBuilder.build(id: "91001", title: "WrongSize", preview: wrongPreview, parts: []))
        XCTAssertThrowsError(try WatchfaceContainerBuilder.build(id: "91001", title: "NoScreens", preview: preview, screens: []))

        let dimmed = WatchfaceRGBColor.white.dimmed(by: 0.5)
        XCTAssertEqual(dimmed.red, 128)
        XCTAssertEqual(dimmed.green, 128)
        XCTAssertEqual(dimmed.blue, 128)

        // Verifica secondi (stili, movimento lancetta, colore dedicato e retrocompatibilita' JSON)
        XCTAssertEqual(WatchfaceSecondsMotion.ticking.intervalMs, 1000)
        XCTAssertEqual(WatchfaceSecondsMotion.smooth.intervalMs, 30)
        let customSec = WatchfaceDesign.oceanDigital.updating(
            showSeconds: true,
            secondsStyle: .inline,
            secondsMotion: .smooth,
            secondsColor: .some(.coral)
        )
        XCTAssertEqual(customSec.effectiveSecondsColor, .coral)
        XCTAssertEqual(WatchfaceDesign.oceanDigital.effectiveSecondsColor, WatchfaceDesign.oceanDigital.accentColor)

        let rawJSON = try JSONEncoder().encode(customSec)
        var dict = try XCTUnwrap(JSONSerialization.jsonObject(with: rawJSON) as? [String: Any])
        dict.removeValue(forKey: "secondsStyle")
        dict.removeValue(forKey: "secondsMotion")
        dict.removeValue(forKey: "secondsColor")
        let legacyJSON = try JSONSerialization.data(withJSONObject: dict)
        let decodedLegacy = try JSONDecoder().decode(WatchfaceDesign.self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.secondsStyle, .compact)
        XCTAssertEqual(decodedLegacy.secondsMotion, .ticking)
        XCTAssertNil(decodedLegacy.secondsColor)

        let generated = WatchfaceContainerBuilder.generateUniqueID()
        XCTAssertTrue(generated.count <= 14)
        XCTAssertTrue(generated.allSatisfy { $0.isASCII && $0.isNumber })
    }

    func testRLE4BoundaryRunsAndBGRAOrder() throws {
        // Single pixel RGB(0x11, 0x22, 0x33, 0xFF) -> BGRA(0x33, 0x22, 0x11, 0xFF)
        let single = try RawImage(width: 1, height: 1, rgba: [0x11, 0x22, 0x33, 0xFF])
        let packedSingle = Array(RLE4Encoder.packedStream(for: single))
        XCTAssertEqual(readU32(packedSingle, 0), RLE4Encoder.magic)
        XCTAssertEqual(Array(packedSingle[8...]), [0x01, 0x33, 0x22, 0x11, 0xFF])
        let decodedSingle = try RLE4Encoder.decodePackedStream(Data(packedSingle), width: 1, height: 1)
        XCTAssertEqual(decodedSingle.rgba, single.rgba)

        // Run length boundaries: 127 (single run token) and 128 (split into 127 + 1)
        for width in [127, 128] {
            let solid = try RawImage.solid(width: width, height: 1, r: 0x11, g: 0x22, b: 0x33)
            let packed = RLE4Encoder.packedStream(for: solid)
            let expectedTokens = width == 127 ? 5 : 10
            XCTAssertEqual(packed.count, 8 + expectedTokens)
            let decoded = try RLE4Encoder.decodePackedStream(packed, width: width, height: 1)
            XCTAssertEqual(decoded.rgba, solid.rgba)
        }
    }

    func testListWidgetAndInvalidListValues() throws {
        let preview = try RawImage.solid(width: 212, height: 520, r: 0, g: 0, b: 0)
        let frameA = try RawImage.solid(width: 12, height: 12, r: 255, g: 200, b: 0)
        let frameB = try RawImage.solid(width: 12, height: 12, r: 0, g: 200, b: 255)

        let compiled = try WatchfaceContainerBuilder.build(
            id: "910000001234",
            title: "List Test",
            preview: preview,
            parts: [.list(x: 90, y: 120, source: .weatherCondition, values: [0, 1], frames: [frameA, frameB])]
        )
        let bytes = Array(compiled)
        let s0 = WatchfaceContainerBuilder.mainHeaderSize
        let widgetCount = Int(readU32(bytes, s0 + 8 + 7 * 8))
        XCTAssertEqual(widgetCount, 1)

        do {
            _ = try WatchfaceContainerBuilder.build(
                id: "910000001235",
                title: "Bad List",
                preview: preview,
                parts: [.list(x: 90, y: 120, source: .weatherCondition, values: [0], frames: [frameA, frameB])]
            )
            XCTFail("Expected invalidListValues")
        } catch let error as WatchfaceCompilerError {
            XCTAssertEqual(error, .invalidListValues(frameCount: 2, valueCount: 1))
        }
    }
}
