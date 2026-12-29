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

    func testParsesNSDictionaryAndIndirectUIDReferencesAndMutableString() throws {
        let key = "00112233445566778899aabbccddeeff"
        var objects: [Obj] = []
        func add(_ obj: Obj) -> Int {
            let idx = objects.count
            objects.append(obj)
            return idx
        }

        var archiveObjs: [Int] = []
        archiveObjs.append(add(.ascii("$null"))) // uid 0

        let nameKey = add(.ascii("name"))
        let nsStringKey = add(.ascii("NS.string"))
        let nsStringVal = add(.utf16("Band 11 Pro ⌚"))
        let mutableNameDict = add(.dict([(nsStringKey, nsStringVal)]))
        let mutableNameUIDIdx = archiveObjs.count
        archiveObjs.append(mutableNameDict)

        let modelKey = add(.ascii("model"))
        let modelVal = add(.ascii("M2616B1"))
        let encKey = add(.ascii("encryptKey"))
        let encVal = add(.ascii(key))

        // Build NSDictionary using indirect UIDs for both NS.keys and NS.objects arrays
        let keysArr = add(.array([nameKey, modelKey, encKey]))
        let keysArrUIDIdx = archiveObjs.count
        archiveObjs.append(keysArr)

        let mutableNameRef = add(.uid(UInt8(mutableNameUIDIdx)))
        let valsArr = add(.array([mutableNameRef, modelVal, encVal]))
        let valsArrUIDIdx = archiveObjs.count
        archiveObjs.append(valsArr)

        let nsKeysKey = add(.ascii("NS.keys"))
        let nsObjsKey = add(.ascii("NS.objects"))
        let keysRef = add(.uid(UInt8(keysArrUIDIdx)))
        let valsRef = add(.uid(UInt8(valsArrUIDIdx)))
        let devNSDict = add(.dict([(nsKeysKey, keysRef), (nsObjsKey, valsRef)]))
        let devUIDIdx = archiveObjs.count
        archiveObjs.append(devNSDict)

        let devList = add(.array([add(.uid(UInt8(devUIDIdx)))]))
        let rootList = add(.dict([(nsObjsKey, devList)]))
        let rootUIDIdx = archiveObjs.count
        archiveObjs.append(rootList)

        let topDict = add(.dict([(add(.ascii("root")), add(.uid(UInt8(rootUIDIdx))))]))
        let rootIdx = add(.dict([
            (add(.ascii("$archiver")), add(.ascii("NSKeyedArchiver"))),
            (add(.ascii("$objects")), add(.array(archiveObjs))),
            (add(.ascii("$top")), topDict)
        ]))

        let result = try MiFitnessRegisterListParser.parse(registerListData: encodeBPlist(objects: objects, topIndex: rootIdx))
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].name, "Band 11 Pro ⌚")
        XCTAssertEqual(result[0].model, "M2616B1")
        XCTAssertEqual(result[0].authKeyHex, key)
    }

    func testRejectsTruncatedUTF16AndHighBitUIDAndBadHeaderAndCyclicUIDs() {
        // Wrong magic header
        XCTAssertThrowsError(try MiFitnessRegisterListParser.parse(registerListData: Data("bplist99".utf8) + Data(repeating: 0, count: 40))) { err in
            XCTAssertEqual(err as? MiFitnessImportError, .invalidBinaryPlist)
        }

        // Truncated UTF-16BE string (claims 3 code units = 6 bytes, only 3 bytes before offset table)
        let truncObjects: [Obj] = [.raw([0x63, 0x00, 0x41, 0x00])]
        XCTAssertThrowsError(try MiFitnessRegisterListParser.parse(registerListData: encodeBPlist(objects: truncObjects, topIndex: 0))) { err in
            XCTAssertEqual(err as? MiFitnessImportError, .invalidBinaryPlist)
        }

        // 8-byte high-bit UID (must throw invalidBinaryPlist, never trap on Int conversion)
        let highBitUID: [Obj] = [.raw([0x87, 0x80, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x01])]
        XCTAssertThrowsError(try MiFitnessRegisterListParser.parse(registerListData: encodeBPlist(objects: highBitUID, topIndex: 0))) { err in
            XCTAssertEqual(err as? MiFitnessImportError, .invalidBinaryPlist)
        }

        // Out-of-bounds offset table / topIndex
        var badTrailer = encodeBPlist(objects: [.null], topIndex: 0)
        badTrailer[badTrailer.count - 9] = 0xFF
        XCTAssertThrowsError(try MiFitnessRegisterListParser.parse(registerListData: badTrailer)) { err in
            XCTAssertEqual(err as? MiFitnessImportError, .invalidBinaryPlist)
        }

        // Cyclic $objects UIDs (uid 1 <-> uid 2)
        var cycObjects: [Obj] = []
        func add(_ obj: Obj) -> Int {
            let i = cycObjects.count
            cycObjects.append(obj)
            return i
        }
        let nsObjsKey = add(.ascii("NS.objects"))
        let nodeA = add(.dict([(nsObjsKey, add(.array([add(.uid(2))])))]))
        let nodeB = add(.dict([(nsObjsKey, add(.array([add(.uid(1))])))]))
        let archObjs = add(.array([add(.ascii("$null")), nodeA, nodeB]))
        let top = add(.dict([(add(.ascii("root")), add(.uid(1)))]))
        let rootIdx = add(.dict([
            (add(.ascii("$archiver")), add(.ascii("NSKeyedArchiver"))),
            (add(.ascii("$objects")), archObjs),
            (add(.ascii("$top")), top)
        ]))
        XCTAssertThrowsError(try MiFitnessRegisterListParser.parse(registerListData: encodeBPlist(objects: cycObjects, topIndex: rootIdx))) { err in
            guard let imp = err as? MiFitnessImportError else {
                return XCTFail("Unexpected error type: \(err)")
            }
            XCTAssertTrue(imp == .invalidBinaryPlist || imp == .noValidAuthKeysFound)
        }
    }

    func testSupportsDiamondDAGAndRedactsDeviceRecordDescriptions() throws {
        let key = "fedcba9876543210fedcba9876543210"
        var objects: [Obj] = []
        func add(_ obj: Obj) -> Int {
            let i = objects.count
            objects.append(obj)
            return i
        }

        var archiveObjs: [Int] = []
        archiveObjs.append(add(.ascii("$null")))
        let sharedDev = add(.dict([
            (add(.ascii("name")), add(.ascii("Shared Band"))),
            (add(.ascii("encryptKey")), add(.ascii(key)))
        ]))
        let sharedUIDIdx = archiveObjs.count
        archiveObjs.append(sharedDev)

        let devRefA = add(.uid(UInt8(sharedUIDIdx)))
        let devRefB = add(.uid(UInt8(sharedUIDIdx)))
        let rootList = add(.dict([(add(.ascii("NS.objects")), add(.array([devRefA, devRefB])))]))
        let rootUIDIdx = archiveObjs.count
        archiveObjs.append(rootList)

        let rootIdx = add(.dict([
            (add(.ascii("$archiver")), add(.ascii("NSKeyedArchiver"))),
            (add(.ascii("$objects")), add(.array(archiveObjs))),
            (add(.ascii("$top")), add(.dict([(add(.ascii("root")), add(.uid(UInt8(rootUIDIdx))))])))
        ]))

        let result = try MiFitnessRegisterListParser.parse(registerListData: encodeBPlist(objects: objects, topIndex: rootIdx))
        XCTAssertEqual(result.count, 1)
        let record = result[0]
        let prefix = String(key.prefix(6))
        XCTAssertFalse(record.id.lowercased().contains(prefix))
        XCTAssertFalse(record.description.lowercased().contains(prefix))
        XCTAssertFalse(record.debugDescription.lowercased().contains(prefix))
        XCTAssertTrue(record.description.contains("<redacted>"))
        XCTAssertTrue(record.debugDescription.contains("<redacted>"))
    }

    // MARK: - Minimal Test bplist00 Builder for NSKeyedArchiver Fixtures

    private enum Obj {
        case null
        case ascii(String)
        case utf16(String)
        case uid(UInt8)
        case raw([UInt8])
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
            case .utf16(let s):
                let units = Array(s.utf16)
                writeLenMarker(kind: 0x60, count: units.count, into: &out)
                for u in units {
                    var be = u.bigEndian
                    withUnsafeBytes(of: &be) { out.append(contentsOf: $0) }
                }
            case .uid(let v):
                out.append(0x80)
                out.append(v)
            case .raw(let bytes):
                out.append(contentsOf: bytes)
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
