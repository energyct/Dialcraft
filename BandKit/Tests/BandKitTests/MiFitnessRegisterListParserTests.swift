import Foundation
import XCTest
@testable import BandKit

final class MiFitnessRegisterListParserTests: XCTestCase {
    func testParsesSingleDeviceFromKeyedArchive() throws {
        let key = "0123456789abcdef0123456789abcdef"
        let bplist = makeRegisterListBPlist(devices: [
            ["name": "Xiaomi Smart Band 11", "model": "miwear.watch.m2616b1", "encryptKey": key]
        ])

        let result = try MiFitnessRegisterListParser.parse(registerListData: bplist)

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].name, "Xiaomi Smart Band 11")
        XCTAssertEqual(result[0].model, "miwear.watch.m2616b1")
        XCTAssertEqual(result[0].authKeyHex, key)
    }

    func testParsesMultipleDevicesDeduplicatesAndSkipsInvalidKeys() throws {
        let key1 = "AABBCCDDEEFF00112233445566778899"
        let key2 = "ffeeddccbbaa99887766554433221100"
        let bplist = makeRegisterListBPlist(devices: [
            ["name": "Band 11", "model": "M2616B1", "encryptKey": "0x\(key1)"],
            ["name": "Band 11 dup", "model": "M2616B1", "encryptKey": key1.lowercased()],
            ["name": "Broken Band", "model": "OLD", "encryptKey": "1234"],
            ["name": "Band 9", "model": "M2345B1", "encrypt_key": key2]
        ])

        let result = try MiFitnessRegisterListParser.parse(registerListData: bplist)

        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result[0].authKeyHex, key1.lowercased())
        XCTAssertEqual(result[1].authKeyHex, key2)
        XCTAssertEqual(result[1].name, "Band 9")
    }

    func testUsesFallbackNameWhenMissing() throws {
        let key = "11223344556677889900aabbccddeeff"
        let bplist = makeRegisterListBPlist(devices: [
            ["encryptKey": key]
        ])

        let result = try MiFitnessRegisterListParser.parse(registerListData: bplist)

        XCTAssertEqual(result.count, 1)
        XCTAssertFalse(result[0].name.isEmpty)
        XCTAssertNil(result[0].model)
    }

    func testRejectsInvalidOrTruncatedData() {
        XCTAssertThrowsError(try MiFitnessRegisterListParser.parse(registerListData: Data("not a plist".utf8))) { err in
            XCTAssertEqual(err as? MiFitnessImportError, .invalidBinaryPlist)
        }
        XCTAssertThrowsError(try MiFitnessRegisterListParser.parse(registerListData: Data())) { err in
            XCTAssertEqual(err as? MiFitnessImportError, .invalidBinaryPlist)
        }
    }

    func testThrowsWhenNoValidKeysPresent() throws {
        let bplist = makeRegisterListBPlist(devices: [
            ["name": "Empty", "encryptKey": "not-hex"]
        ])
        XCTAssertThrowsError(try MiFitnessRegisterListParser.parse(registerListData: bplist)) { err in
            XCTAssertEqual(err as? MiFitnessImportError, .noValidAuthKeysFound)
        }
    }

    func testHandlesNSObjectsExtendedLengthOver15Items() throws {
        let key = "abcdef0123456789abcdef0123456789"
        let bplist = makeRegisterListBPlist(
            devices: (0..<16).map { i in
                ["name": "Dev \(i)", "encryptKey": i == 15 ? key : "short"]
            }
        )
        let result = try MiFitnessRegisterListParser.parse(registerListData: bplist)
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].name, "Dev 15")
        XCTAssertEqual(result[0].authKeyHex, key)
    }

    // MARK: - Minimal Test bplist00 Builder for NSKeyedArchiver Fixtures

    private enum Obj {
        case null
        case ascii(String)
        case uid(UInt8)
        case array([Int])
        case dict([(Int, Int)])
    }

    private func makeRegisterListBPlist(devices: [[String: String]]) -> Data {
        var objects: [Obj] = []
        func add(_ obj: Obj) -> Int {
            let idx = objects.count
            objects.append(obj)
            return idx
        }

        // $objects array contents
        var archiveObjs: [Int] = []
        archiveObjs.append(add(.ascii("$null"))) // uid 0

        var deviceUIDs: [Int] = []
        for dev in devices {
            var pairs: [(Int, Int)] = []
            for (k, v) in dev.sorted(by: { $0.key < $1.key }) {
                let ki = add(.ascii(k))
                let vi = add(.ascii(v))
                pairs.append((ki, vi))
            }
            let devObjIdx = add(.dict(pairs))
            let uidIndex = archiveObjs.count
            archiveObjs.append(devObjIdx)
            deviceUIDs.append(add(.uid(UInt8(uidIndex))))
        }

        // NS.objects wrapper at uid = archiveObjs.count
        let nsObjectsKey = add(.ascii("NS.objects"))
        let nsObjectsVal = add(.array(deviceUIDs))
        let rootListObj = add(.dict([(nsObjectsKey, nsObjectsVal)]))
        let rootListUIDIndex = archiveObjs.count
        archiveObjs.append(rootListObj)

        // $top: {"root": UID(rootListUIDIndex)}
        let topRootKey = add(.ascii("root"))
        let topRootUID = add(.uid(UInt8(rootListUIDIndex)))
        let topDict = add(.dict([(topRootKey, topRootUID)]))

        let objectsKey = add(.ascii("$objects"))
        let objectsArr = add(.array(archiveObjs))
        let topKey = add(.ascii("$top"))
        let archiverKey = add(.ascii("$archiver"))
        let archiverVal = add(.ascii("NSKeyedArchiver"))

        let rootIdx = add(.dict([
            (archiverKey, archiverVal),
            (objectsKey, objectsArr),
            (topKey, topDict)
        ]))

        return encodeBPlist(objects: objects, topIndex: rootIdx)
    }

    private func encodeBPlist(objects: [Obj], topIndex: Int) -> Data {
        let refSize = objects.count > 255 ? 2 : 1
        func writeRef(_ ref: Int, into data: inout Data) {
            if refSize == 1 {
                data.append(UInt8(ref))
            } else {
                data.append(UInt8((ref >> 8) & 0xFF))
                data.append(UInt8(ref & 0xFF))
            }
        }
        func writeLenMarker(kind: UInt8, count: Int, into data: inout Data) {
            if count < 15 {
                data.append(kind | UInt8(count))
            } else if count <= 255 {
                data.append(kind | 0x0F)
                data.append(0x10)
                data.append(UInt8(count))
            } else {
                data.append(kind | 0x0F)
                data.append(0x11)
                data.append(UInt8((count >> 8) & 0xFF))
                data.append(UInt8(count & 0xFF))
            }
        }

        var out = Data("bplist00".utf8)
        var offsets: [UInt64] = []

        for obj in objects {
            offsets.append(UInt64(out.count))
            switch obj {
            case .null:
                out.append(0x00)
            case .ascii(let s):
                let bytes = Array(s.utf8)
                writeLenMarker(kind: 0x50, count: bytes.count, into: &out)
                out.append(contentsOf: bytes)
            case .uid(let v):
                out.append(0x80)
                out.append(v)
            case .array(let items):
                writeLenMarker(kind: 0xA0, count: items.count, into: &out)
                for ref in items { writeRef(ref, into: &out) }
            case .dict(let pairs):
                writeLenMarker(kind: 0xD0, count: pairs.count, into: &out)
                for (k, _) in pairs { writeRef(k, into: &out) }
                for (_, v) in pairs { writeRef(v, into: &out) }
            }
        }

        let offsetTableOffset = UInt64(out.count)
        let offsetSize: UInt8 = 4
        for off in offsets {
            var be = UInt32(off).bigEndian
            withUnsafeBytes(of: &be) { out.append(contentsOf: $0) }
        }

        // Trailer (32 bytes)
        out.append(contentsOf: [UInt8](repeating: 0, count: 6))
        out.append(offsetSize)
        out.append(UInt8(refSize))
        for val in [UInt64(objects.count), UInt64(topIndex), offsetTableOffset] {
            var be = val.bigEndian
            withUnsafeBytes(of: &be) { out.append(contentsOf: $0) }
        }
        return out
    }
}
