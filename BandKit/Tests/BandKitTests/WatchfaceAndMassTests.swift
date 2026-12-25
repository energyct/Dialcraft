import Foundation
import XCTest
@testable import BandKit

private func makeSyntheticWatchface(id: String, title: String, version: UInt32, extraBytes: Int = 5000) -> Data {
    var data = Data(repeating: 0, count: WatchfaceFileInfo.mainHeaderSize)
    data[0] = 0x5A
    data[1] = 0xA5
    data[2] = 0x34
    data[3] = 0x12
    data[4] = UInt8(version & 0xFF)
    data[5] = UInt8((version >> 8) & 0xFF)
    data[6] = UInt8((version >> 16) & 0xFF)
    data[7] = UInt8((version >> 24) & 0xFF)

    let idBytes = Array(id.utf8)
    for (i, b) in idBytes.enumerated() where i < 0x40 {
        data[0x28 + i] = b
    }
    let titleBytes = Array(title.utf8)
    for (i, b) in titleBytes.enumerated() where i < 0x40 {
        data[0x68 + i] = b
    }

    var body = Data(count: extraBytes)
    for i in 0..<extraBytes {
        body[i] = UInt8((i * 37 + 11) & 0xFF)
    }
    data.append(body)
    return data
}

@MainActor
private final class MockBand11WatchfaceTransport: BLETransport {
    let maxWriteLength = 512
    var onReceiveBLEData: ((Data) -> Void)?

    private let realAuthKey: Data
    private let deviceRandom = Data(repeating: 0xAB, count: 16)
    private let installResultCode: UInt64

    private var rxParser = L1StreamParser()
    private var txSeq: UInt8 = 0
    private var expectedClientSeq: UInt8 = 0
    private var sessionKeys: SessionKeys?
    private var receivedMassParts: [UInt16: Data] = [:]
    private var expectedMassTotal: UInt16 = 0
    private(set) var reassembledMassPayload: Data?
    private(set) var installedFaces: [InstalledWatchface] = [
        InstalledWatchface(id: "1001", name: "Stock", isCurrent: true, canRemove: false, versionCode: 1),
    ]
    private(set) var activeFaceID = "1001"
    private(set) var sawSetWatchface = false
    private(set) var preparingID = ""

    init(realAuthKey: Data, installResultCode: UInt64 = 2) {
        self.realAuthKey = realAuthKey
        self.installResultCode = installResultCode
    }

    func sendBLEChunks(_ chunks: [Data]) async throws {
        var joined = Data()
        for chunk in chunks { joined.append(chunk) }
        for frame in rxParser.append(joined) {
            handleFrame(frame)
        }
    }

    private func emit(_ data: Data) {
        Task { @MainActor [weak self] in
            self?.onReceiveBLEData?(data)
        }
    }

    private func handleFrame(_ frame: L1Frame) {
        switch frame.type {
        case .sessionConfig:
            if let cfg = L1SessionConfig.decode(frame.payload), cfg.opcode == 1 {
                let rsp = L1SessionConfig(opcode: 2, version: (1, 0, 0), maxPacketSize: 32768, txWin: 3, sendTimeoutMs: 15000)
                emit(L1Frame(type: .sessionConfig, seq: 0, payload: rsp.encode()).encode())
            }
        case .ack, .nak:
            break
        case .data:
            guard frame.seq == expectedClientSeq else {
                emit(L1Frame(type: .nak, seq: expectedClientSeq).encode())
                return
            }
            expectedClientSeq = expectedClientSeq &+ 1
            emit(L1Frame(type: .ack, seq: frame.seq).encode())
            handleL2(frame.payload)
        }
    }

    private func handleL2(_ rawL2: Data) {
        guard let l2 = try? L2Packet.decode(rawL2, decryptKey: sessionKeys?.encKey) else { return }
        if l2.channel == .mass {
            handleMassPart(l2.payload)
            return
        }
        guard let env = try? WearMessages.parseWearPacket(l2.payload) else { return }
        switch (env.type, env.id) {
        case (1, 26):
            guard let acc = env.account,
                  let dec = try? ProtoDecoder(acc),
                  let verify = try? dec.submessage(field: 30),
                  let phoneRandom = verify.bytes(field: 1),
                  let keys = try? XiaomiCrypto.deriveSessionKeys(authKey: realAuthKey, appRandom: phoneRandom, deviceRandom: deviceRandom)
            else { return }
            sessionKeys = keys
            var msg = Data()
            msg.append(deviceRandom)
            msg.append(phoneRandom)
            let sign = XiaomiCrypto.hmacSHA256(key: keys.decKey, message: msg)
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 1)
            rep.addVarint(field: 2, value: 26)
            rep.addMessage(field: 3) { a in
                a.addMessage(field: 31) { dv in
                    dv.addBytes(field: 1, value: deviceRandom)
                    dv.addBytes(field: 2, value: sign)
                }
            }
            sendPB(rep.encodedData(), encrypted: false)
        case (1, 27):
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 1)
            rep.addVarint(field: 2, value: 27)
            rep.addMessage(field: 3) { a in a.addMessage(field: 33) { c in c.addBool(field: 1, value: true) } }
            sendPB(rep.encodedData(), encrypted: false)
        case (2, 2):
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 2)
            rep.addVarint(field: 2, value: 2)
            rep.addMessage(field: 4) { s in
                s.addMessage(field: 3) { i in
                    i.addString(field: 1, value: "SN1")
                    i.addString(field: 2, value: "4.200.086")
                    i.addString(field: 4, value: "M2616B1")
                }
            }
            sendPB(rep.encodedData(), encrypted: true)
        case (2, 1):
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 2)
            rep.addVarint(field: 2, value: 1)
            rep.addMessage(field: 4) { s in
                s.addMessage(field: 2) { st in st.addMessage(field: 1) { b in b.addVarint(field: 1, value: 91); b.addVarint(field: 2, value: 2) } }
            }
            sendPB(rep.encodedData(), encrypted: true)
        case (4, 0):
            sendFaceList()
        case (4, 1):
            if let wf = env.watchFace, let dec = try? ProtoDecoder(wf), let id = try? dec.string(field: 2) {
                activeFaceID = id
                sawSetWatchface = true
                installedFaces = installedFaces.map {
                    InstalledWatchface(id: $0.id, name: $0.name, isCurrent: $0.id == id, canRemove: $0.canRemove, versionCode: $0.versionCode)
                }
            }
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 4)
            rep.addVarint(field: 2, value: 1)
            rep.addMessage(field: 6) { w in w.addBool(field: 4, value: true) }
            sendPB(rep.encodedData(), encrypted: true)
        case (4, 2):
            if let wf = env.watchFace, let dec = try? ProtoDecoder(wf), let id = try? dec.string(field: 2) {
                installedFaces.removeAll { $0.id == id }
            }
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 4)
            rep.addVarint(field: 2, value: 2)
            rep.addMessage(field: 6) { w in w.addBool(field: 4, value: true) }
            sendPB(rep.encodedData(), encrypted: true)
        case (4, 4):
            if let wf = env.watchFace, let dec = try? ProtoDecoder(wf), let info = try? dec.submessage(field: 6) {
                preparingID = (try? info.string(field: 1)) ?? ""
            }
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 4)
            rep.addVarint(field: 2, value: 4)
            rep.addMessage(field: 6) { w in
                w.addMessage(field: 9) { r in
                    r.addString(field: 1, value: preparingID)
                    r.addVarint(field: 2, value: 0)
                    r.addVarint(field: 4, value: 1024)
                }
            }
            sendPB(rep.encodedData(), encrypted: true)
        case (22, 0):
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 22)
            rep.addVarint(field: 2, value: 0)
            rep.addMessage(field: 24) { m in
                m.addMessage(field: 2) { r in
                    r.addBytes(field: 1, value: Data(repeating: 0, count: 16))
                    r.addVarint(field: 2, value: 0)
                    r.addVarint(field: 4, value: 0)
                    r.addVarint(field: 5, value: 1024)
                }
            }
            sendPB(rep.encodedData(), encrypted: true)
        default:
            break
        }
    }

    private func handleMassPart(_ part: Data) {
        let bytes = Array(part)
        guard bytes.count >= 4 else { return }
        let total = UInt16(bytes[0]) | (UInt16(bytes[1]) << 8)
        let index = UInt16(bytes[2]) | (UInt16(bytes[3]) << 8)
        expectedMassTotal = total
        receivedMassParts[index] = Data(bytes[4...])

        if receivedMassParts.count == Int(expectedMassTotal) {
            var full = Data()
            for idx in 1...expectedMassTotal {
                if let chunk = receivedMassParts[idx] { full.append(chunk) }
            }
            reassembledMassPayload = full
            if installResultCode == 2 || installResultCode == 3 {
                installedFaces.removeAll { $0.id == preparingID }
                installedFaces.append(
                    InstalledWatchface(id: preparingID, name: "TestFace", isCurrent: installResultCode == 3, canRemove: true, versionCode: 1)
                )
            }
            var rep = ProtoEncoder()
            rep.addVarint(field: 1, value: 4)
            rep.addVarint(field: 2, value: 5)
            rep.addMessage(field: 6) { w in
                w.addMessage(field: 7) { r in
                    r.addString(field: 1, value: preparingID)
                    r.addVarint(field: 2, value: installResultCode)
                }
            }
            sendPB(rep.encodedData(), encrypted: true)
        }
    }

    private func sendFaceList() {
        var rep = ProtoEncoder()
        rep.addVarint(field: 1, value: 4)
        rep.addVarint(field: 2, value: 0)
        rep.addMessage(field: 6) { w in
            w.addMessage(field: 1) { list in
                for face in installedFaces {
                    list.addMessage(field: 1) { item in
                        item.addString(field: 1, value: face.id)
                        item.addString(field: 2, value: face.name)
                        item.addBool(field: 3, value: face.isCurrent)
                        item.addBool(field: 4, value: face.canRemove)
                        item.addVarint(field: 5, value: face.versionCode)
                    }
                }
            }
        }
        sendPB(rep.encodedData(), encrypted: true)
    }

    private func sendPB(_ payload: Data, encrypted: Bool) {
        let l2: Data
        if encrypted, let decKey = sessionKeys?.decKey {
            l2 = (try? L2Packet.encodeEncrypted(channel: .pb, payload: payload, key: decKey)) ?? Data()
        } else {
            l2 = L2Packet.encodePlain(channel: .pb, payload: payload)
        }
        let seq = txSeq
        txSeq = txSeq &+ 1
        emit(L1Frame(type: .data, seq: seq, payload: l2).encode())
    }
}

final class WatchfaceAndMassTests: XCTestCase {
    func testChecksumsKnownVectors() {
        let input = Data("123456789".utf8)
        XCTAssertEqual(Checksums.md5(input).hexString(), "25f9e794323b453885f5181f1b624d0b")
        XCTAssertEqual(Checksums.crc32(input), 0xCBF4_3926)
    }

    func testWatchfaceHeaderParsingAndValidation() throws {
        let raw = makeSyntheticWatchface(id: "12345678", title: "Band11 Demo", version: 0x0001_0002, extraBytes: 64)
        let info = try WatchfaceFileInfo.parse(raw)
        XCTAssertEqual(info.id, "12345678")
        XCTAssertEqual(info.title, "Band11 Demo")
        XCTAssertEqual(info.versionCode, 0x0001_0002)
        XCTAssertEqual(info.fileSize, raw.count)
        XCTAssertEqual(info.md5, Checksums.md5(raw))

        XCTAssertThrowsError(try WatchfaceFileInfo.parse(Data(repeating: 0, count: 10)))
        var badMagic = raw
        badMagic[0] = 0x00
        XCTAssertThrowsError(try WatchfaceFileInfo.parse(badMagic))
    }

    func testMassFramingPayloadAndParts() throws {
        let file = makeSyntheticWatchface(id: "99887766", title: "MassTest", version: 3, extraBytes: 3000)
        let md5 = Checksums.md5(file)
        let payload = try MassFraming.buildPayload(fileData: file, md5: md5)
        XCTAssertEqual(payload.count, 2 + 16 + 4 + file.count + 4)
        XCTAssertEqual(payload[0], 0x00)
        XCTAssertEqual(payload[1], 16)
        XCTAssertEqual(Data(payload[2..<18]), md5)

        let bodyNoCRC = Data(payload.dropLast(4))
        let storedCRC = UInt32(payload[payload.count - 4])
            | (UInt32(payload[payload.count - 3]) << 8)
            | (UInt32(payload[payload.count - 2]) << 16)
            | (UInt32(payload[payload.count - 1]) << 24)
        XCTAssertEqual(storedCRC, Checksums.crc32(bodyNoCRC))

        let parts = try MassFraming.splitIntoParts(payload: payload, sliceLength: 1024)
        XCTAssertEqual(parts.count, (payload.count + 1017) / 1018)
        XCTAssertEqual(Int(parts[0][0]) | (Int(parts[0][1]) << 8), parts.count)
        XCTAssertEqual(Int(parts[0][2]) | (Int(parts[0][3]) << 8), 1)
    }

    @MainActor
    func testFullWatchfaceUploadOverWindow3() async throws {
        let key = try XCTUnwrap(XiaomiCrypto.parseAuthKey(hex: "00112233445566778899aabbccddeeff"))
        let mock = MockBand11WatchfaceTransport(realAuthKey: key, installResultCode: 2)
        let session = XiaomiSession(
            transport: mock,
            patience: 1.0,
            randomProvider: { Data(repeating: 0x33, count: $0) }
        )

        _ = try await session.start(authKey: key)
        let file = makeSyntheticWatchface(id: "44556677", title: "RealBandTest", version: 5, extraBytes: 4200)
        var lastPercent = -1
        let list = try await session.installWatchface(fileData: file) { progress in
            XCTAssertGreaterThanOrEqual(progress.percent, lastPercent)
            lastPercent = progress.percent
        }

        let mass = try XCTUnwrap(mock.reassembledMassPayload)
        XCTAssertEqual(Data(mass[22..<(mass.count - 4)]), file)
        XCTAssertTrue(mock.sawSetWatchface)
        XCTAssertEqual(mock.activeFaceID, "44556677")
        XCTAssertTrue(list.contains { $0.id == "44556677" && $0.isCurrent })
    }

    @MainActor
    func testWatchfaceVerifyFailedReportsInstallError() async throws {
        let key = try XCTUnwrap(XiaomiCrypto.parseAuthKey(hex: "00112233445566778899aabbccddeeff"))
        let mock = MockBand11WatchfaceTransport(realAuthKey: key, installResultCode: 0)
        let session = XiaomiSession(
            transport: mock,
            patience: 1.0,
            randomProvider: { Data(repeating: 0x33, count: $0) }
        )

        _ = try await session.start(authKey: key)
        let file = makeSyntheticWatchface(id: "44556678", title: "BadSig", version: 1, extraBytes: 1200)
        do {
            _ = try await session.installWatchface(fileData: file)
            XCTFail("Expected installFailed error")
        } catch let error as SessionError {
            XCTAssertEqual(error, .installFailed(.verifyFailed, 0))
        }
    }
}
