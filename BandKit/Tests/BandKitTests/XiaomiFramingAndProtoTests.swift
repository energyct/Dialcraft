import Foundation
import XCTest
@testable import BandKit

final class XiaomiFramingAndProtoTests: XCTestCase {
    func testSarLinkParamsBLEBoundaries() {
        XCTAssertEqual(SarLinkParams.ble(maxWriteLength: 0), SarLinkParams(txWin: 4, sendTimeoutMs: 6000))
        XCTAssertEqual(SarLinkParams.ble(maxWriteLength: 182), SarLinkParams(txWin: 4, sendTimeoutMs: 6000))
        XCTAssertEqual(SarLinkParams.ble(maxWriteLength: 244), SarLinkParams(txWin: 8, sendTimeoutMs: 9000))
        XCTAssertEqual(SarLinkParams.ble(maxWriteLength: 350), SarLinkParams(txWin: 12, sendTimeoutMs: 12000))
        XCTAssertEqual(SarLinkParams.ble(maxWriteLength: 512), SarLinkParams(txWin: 16, sendTimeoutMs: 15000))
        XCTAssertEqual(SarLinkParams.ble(maxWriteLength: 520), SarLinkParams(txWin: 4, sendTimeoutMs: 6000))
    }

    func testL1SessionConfigRoundtrip() {
        let original = L1SessionConfig(
            opcode: L1SessionConfig.opcodeStartRequest,
            version: (1, 0, 0),
            maxPacketSize: 64512,
            txWin: 8,
            sendTimeoutMs: 9000
        )
        let decoded = L1SessionConfig.decode(original.encode())
        XCTAssertEqual(decoded, original)
    }

    func testL1StreamParserHandlesFragmentationNoiseAndBadCRC() {
        let payload = Data("ciao-band-11".utf8)
        let validFrame = L1Frame(type: .data, frx: false, seq: 7, payload: payload)
        var corrupted = validFrame.encode()
        corrupted[corrupted.count - 1] ^= 0xFF

        var stream = Data([0x01, 0x02, 0xA5, 0x00])
        stream.append(corrupted)
        stream.append(Data([0xFF, 0xEE]))
        stream.append(validFrame.encode())

        var parser = L1StreamParser()
        var decoded: [L1Frame] = []
        var offset = 0
        while offset < stream.count {
            let end = min(offset + 5, stream.count)
            decoded.append(contentsOf: parser.append(Data(stream[offset..<end])))
            offset = end
        }

        XCTAssertEqual(decoded, [validFrame])
    }

    func testL2PlainAndEncryptedRoundtrip() throws {
        let key = Data(hex: "26e43f5e20fa70a5fd17e3f57a874d84")
        let body = Data([0x08, 0x02, 0x10, 0x01])

        let plainRaw = L2Packet.encodePlain(channel: .pb, payload: body)
        let plainDecoded = try L2Packet.decode(plainRaw, decryptKey: nil)
        XCTAssertEqual(plainDecoded.channel, .pb)
        XCTAssertEqual(plainDecoded.opcode, .write)
        XCTAssertEqual(plainDecoded.payload, body)

        let encRaw = try L2Packet.encodeEncrypted(channel: .pb, payload: body, key: key)
        XCTAssertNotEqual(encRaw.dropFirst(2), body)
        let encDecoded = try L2Packet.decode(encRaw, decryptKey: key)
        XCTAssertEqual(encDecoded.channel, .pb)
        XCTAssertEqual(encDecoded.opcode, .writeEnc)
        XCTAssertEqual(encDecoded.payload, body)
    }

    func testWearPacketAuthAndSystemRoundtrips() throws {
        let appRandom = Data(repeating: 0x11, count: 16)
        let verifyRaw = WearMessages.buildAuthAppVerify(appRandom: appRandom, appDeviceID: "dev-1")
        let verifyEnv = try WearMessages.parseWearPacket(verifyRaw)
        XCTAssertEqual(verifyEnv.type, 1)
        XCTAssertEqual(verifyEnv.id, 26)
        let verifyAccount = try ProtoDecoder(try XCTUnwrap(verifyEnv.account))
        let verifyBody = try XCTUnwrap(try verifyAccount.submessage(field: 30))
        XCTAssertEqual(verifyBody.bytes(field: 1), appRandom)
        XCTAssertEqual(try verifyBody.string(field: 2), "dev-1")

        // DeviceVerify mock
        var deviceVerifyEnc = ProtoEncoder()
        deviceVerifyEnc.addVarint(field: 1, value: 1)
        deviceVerifyEnc.addVarint(field: 2, value: 26)
        deviceVerifyEnc.addMessage(field: 3) { account in
            account.addMessage(field: 31) { dv in
                dv.addBytes(field: 1, value: Data(repeating: 0x22, count: 16))
                dv.addBytes(field: 2, value: Data(repeating: 0x33, count: 32))
            }
        }
        let dvEnv = try WearMessages.parseWearPacket(deviceVerifyEnc.encodedData())
        let (dvRandom, dvSign) = try WearMessages.parseAuthDeviceVerify(accountData: try XCTUnwrap(dvEnv.account))
        XCTAssertEqual(dvRandom, Data(repeating: 0x22, count: 16))
        XCTAssertEqual(dvSign, Data(repeating: 0x33, count: 32))

        // DeviceStatus (Battery) mock
        var statusEnc = ProtoEncoder()
        statusEnc.addVarint(field: 1, value: 2)
        statusEnc.addVarint(field: 2, value: 1)
        statusEnc.addMessage(field: 4) { system in
            system.addMessage(field: 2) { status in
                status.addMessage(field: 1) { bat in
                    bat.addVarint(field: 1, value: 84)
                    bat.addVarint(field: 2, value: 2)
                }
            }
        }
        let statusEnv = try WearMessages.parseWearPacket(statusEnc.encodedData())
        let battery = try WearMessages.parseDeviceStatus(systemData: try XCTUnwrap(statusEnv.system))
        XCTAssertEqual(battery, DeviceBattery(capacity: 84, chargeStatus: .notCharging))

        // DeviceInfo mock
        var infoEnc = ProtoEncoder()
        infoEnc.addVarint(field: 1, value: 2)
        infoEnc.addVarint(field: 2, value: 2)
        infoEnc.addMessage(field: 4) { system in
            system.addMessage(field: 3) { info in
                info.addString(field: 1, value: "SN123456")
                info.addString(field: 2, value: "2.3.4")
                info.addString(field: 4, value: "Xiaomi Smart Band 11")
                info.addString(field: 5, value: "m66")
            }
        }
        let infoEnv = try WearMessages.parseWearPacket(infoEnc.encodedData())
        let info = try WearMessages.parseDeviceInfo(systemData: try XCTUnwrap(infoEnv.system))
        XCTAssertEqual(
            info,
            DeviceInfo(
                model: "Xiaomi Smart Band 11",
                firmwareVersion: "2.3.4",
                serialNumber: "SN123456",
                productDevice: "m66"
            )
        )
    }

    func testUUIDKeywordMatching() {
        XCTAssertTrue(XiaomiConstants.uuidMatchesKeyword("0000FE95-0000-1000-8000-00805F9B34FB", keyword: "fe95"))
        XCTAssertTrue(XiaomiConstants.uuidMatchesKeyword("005E", keyword: "005e"))
        XCTAssertFalse(XiaomiConstants.uuidMatchesKeyword("0000180F-0000-1000-8000-00805F9B34FB", keyword: "FE95"))
    }
}
