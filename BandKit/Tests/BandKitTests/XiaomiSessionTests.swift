import Foundation
import XCTest
@testable import BandKit

@MainActor
private final class MockBand11Transport: BLETransport {
    let maxWriteLength: Int
    var onReceiveBLEData: ((Data) -> Void)?

    private let realAuthKey: Data
    private let deviceRandom: Data
    private let dropFirstVerifyFrame: Bool
    private var droppedVerifyOnce = false

    private var rxParser = L1StreamParser()
    private var txSeq: UInt8 = 0
    private var expectedClientSeq: UInt8 = 0
    private var sessionKeys: SessionKeys?
    private var appRandom: Data?

    init(
        realAuthKey: Data,
        deviceRandom: Data = Data(repeating: 0xAA, count: 16),
        maxWriteLength: Int = 182,
        dropFirstVerifyFrame: Bool = false
    ) {
        self.realAuthKey = realAuthKey
        self.deviceRandom = deviceRandom
        self.maxWriteLength = maxWriteLength
        self.dropFirstVerifyFrame = dropFirstVerifyFrame
    }

    func sendBLEChunks(_ chunks: [Data]) async throws {
        var joined = Data()
        for chunk in chunks {
            joined.append(chunk)
        }
        let frames = rxParser.append(joined)
        for frame in frames {
            handleFrameFromPhone(frame)
        }
    }

    private func emitToPhone(_ data: Data) {
        Task { @MainActor [weak self] in
            self?.onReceiveBLEData?(data)
        }
    }

    private func handleFrameFromPhone(_ frame: L1Frame) {
        switch frame.type {
        case .sessionConfig:
            if let cfg = L1SessionConfig.decode(frame.payload),
               cfg.opcode == L1SessionConfig.opcodeStartRequest {
                let rsp = L1SessionConfig(
                    opcode: L1SessionConfig.opcodeStartResponse,
                    version: (1, 0, 0),
                    maxPacketSize: 4096,
                    txWin: 4,
                    sendTimeoutMs: 6000
                )
                emitToPhone(L1Frame(type: .sessionConfig, seq: 0, payload: rsp.encode()).encode())
            }
        case .ack, .nak:
            break
        case .data:
            if dropFirstVerifyFrame && !droppedVerifyOnce && frame.seq == 0 {
                droppedVerifyOnce = true
                // Simula perdita di frame: risponde con NAK sul seq atteso.
                emitToPhone(L1Frame(type: .nak, seq: expectedClientSeq).encode())
                return
            }
            guard frame.seq == expectedClientSeq else {
                emitToPhone(L1Frame(type: .nak, seq: expectedClientSeq).encode())
                return
            }
            expectedClientSeq = expectedClientSeq &+ 1
            emitToPhone(L1Frame(type: .ack, seq: frame.seq).encode())
            handleL2FromPhone(frame.payload)
        }
    }

    private func handleL2FromPhone(_ rawL2: Data) {
        guard let l2 = try? L2Packet.decode(rawL2, decryptKey: sessionKeys?.encKey),
              let env = try? WearMessages.parseWearPacket(l2.payload) else {
            return
        }

        switch (env.type, env.id) {
        case (1, 26):
            guard let accountData = env.account,
                  let account = try? ProtoDecoder(accountData),
                  let verify = try? account.submessage(field: 30),
                  let phoneRandom = verify.bytes(field: 1) else {
                return
            }
            appRandom = phoneRandom
            guard let keys = try? XiaomiCrypto.deriveSessionKeys(
                authKey: realAuthKey,
                appRandom: phoneRandom,
                deviceRandom: deviceRandom
            ) else { return }
            sessionKeys = keys

            var signMsg = Data()
            signMsg.append(deviceRandom)
            signMsg.append(phoneRandom)
            let deviceSign = XiaomiCrypto.hmacSHA256(key: keys.decKey, message: signMsg)

            var reply = ProtoEncoder()
            reply.addVarint(field: 1, value: 1)
            reply.addVarint(field: 2, value: 26)
            reply.addMessage(field: 3) { acc in
                acc.addMessage(field: 31) { dv in
                    dv.addBytes(field: 1, value: deviceRandom)
                    dv.addBytes(field: 2, value: deviceSign)
                }
            }
            sendPB(reply.encodedData(), encrypted: false)

        case (1, 27):
            var reply = ProtoEncoder()
            reply.addVarint(field: 1, value: 1)
            reply.addVarint(field: 2, value: 27)
            reply.addMessage(field: 3) { acc in
                acc.addMessage(field: 33) { dc in
                    dc.addBool(field: 1, value: true)
                }
            }
            sendPB(reply.encodedData(), encrypted: false)

        case (2, 2):
            var reply = ProtoEncoder()
            reply.addVarint(field: 1, value: 2)
            reply.addVarint(field: 2, value: 2)
            reply.addMessage(field: 4) { sys in
                sys.addMessage(field: 3) { info in
                    info.addString(field: 1, value: "BAND11SN01")
                    info.addString(field: 2, value: "1.2.3.4")
                    info.addString(field: 4, value: "Xiaomi Smart Band 11")
                    info.addString(field: 5, value: "band11")
                }
            }
            sendPB(reply.encodedData(), encrypted: true)

        case (2, 1):
            var reply = ProtoEncoder()
            reply.addVarint(field: 1, value: 2)
            reply.addVarint(field: 2, value: 1)
            reply.addMessage(field: 4) { sys in
                sys.addMessage(field: 2) { status in
                    status.addMessage(field: 1) { bat in
                        bat.addVarint(field: 1, value: 73)
                        bat.addVarint(field: 2, value: 2)
                    }
                }
            }
            sendPB(reply.encodedData(), encrypted: true)

        default:
            break
        }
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
        emitToPhone(L1Frame(type: .data, seq: seq, payload: l2).encode())
    }
}

@MainActor
final class XiaomiSessionTests: XCTestCase {
    func testFullHandshakeReadsInfoBatteryAndNeverLogsAuthKey() async throws {
        let authKeyHex = "00112233445566778899aabbccddeeff"
        let authKey = try XCTUnwrap(XiaomiCrypto.parseAuthKey(hex: authKeyHex))
        let mock = MockBand11Transport(realAuthKey: authKey)
        var logs: [String] = []

        let session = XiaomiSession(
            transport: mock,
            patience: 1.0,
            randomProvider: { count in Data(repeating: 0x55, count: count) },
            onLog: { logs.append($0.message) }
        )

        let (info, battery) = try await session.start(authKey: authKey, companionType: .ios)

        XCTAssertEqual(info.model, "Xiaomi Smart Band 11")
        XCTAssertEqual(info.firmwareVersion, "1.2.3.4")
        XCTAssertEqual(info.serialNumber, "BAND11SN01")
        XCTAssertEqual(battery.capacity, 73)
        XCTAssertEqual(battery.chargeStatus, .notCharging)
        XCTAssertEqual(session.phase, .authenticated)

        // Verifica di sicurezza: la Auth Key non deve mai comparire nei log.
        for line in logs {
            XCTAssertFalse(line.lowercased().contains(authKeyHex.lowercased()))
        }
    }

    func testWrongAuthKeyFailsWithWrongAuthKeyError() async throws {
        let realKey = try XCTUnwrap(XiaomiCrypto.parseAuthKey(hex: "00112233445566778899aabbccddeeff"))
        let wrongKeyHex = "ffeeddccbbaa99887766554433221100"
        let wrongKey = try XCTUnwrap(XiaomiCrypto.parseAuthKey(hex: wrongKeyHex))
        let mock = MockBand11Transport(realAuthKey: realKey)
        var logs: [String] = []

        let session = XiaomiSession(
            transport: mock,
            patience: 1.0,
            randomProvider: { count in Data(repeating: 0x55, count: count) },
            onLog: { logs.append($0.message) }
        )

        do {
            _ = try await session.start(authKey: wrongKey)
            XCTFail("Expected wrongAuthKey error")
        } catch let error as SessionError {
            XCTAssertEqual(error, .wrongAuthKey)
        }

        for line in logs {
            XCTAssertFalse(line.lowercased().contains(wrongKeyHex))
        }
    }

    func testNakTriggersRetransmissionAndCompletesHandshake() async throws {
        let authKey = try XCTUnwrap(XiaomiCrypto.parseAuthKey(hex: "00112233445566778899aabbccddeeff"))
        let mock = MockBand11Transport(realAuthKey: authKey, dropFirstVerifyFrame: true)

        let session = XiaomiSession(
            transport: mock,
            patience: 1.0,
            randomProvider: { count in Data(repeating: 0x55, count: count) }
        )

        let (info, battery) = try await session.start(authKey: authKey)
        XCTAssertEqual(info.model, "Xiaomi Smart Band 11")
        XCTAssertEqual(battery.capacity, 73)
    }
}
