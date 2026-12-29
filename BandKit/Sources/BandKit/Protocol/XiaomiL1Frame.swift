import Foundation

/// Tipi frame Layer 1 (SAR V2).
/// Fonti:
/// - Gadgetbridge: XiaomiSppPacketV2.java
/// - Facet: MiBand.java (riga 49)
/// - AstroBox-NG-Module-Core: src/device/xiaomi/packet/v2/layer1.rs
public enum L1PacketType: UInt8, Equatable, Sendable {
    case nak = 0
    case ack = 1
    case sessionConfig = 2
    case data = 3
}

/// Parametri finestra/timeout BLE allineati ad AstroBox (`sar/mod.rs` righe 68-88).
public struct SarLinkParams: Equatable, Sendable {
    public let txWin: Int
    public let sendTimeoutMs: UInt16

    public init(txWin: Int, sendTimeoutMs: UInt16) {
        self.txWin = txWin
        self.sendTimeoutMs = sendTimeoutMs
    }

    public static func ble(maxWriteLength: Int) -> SarLinkParams {
        let effectiveLen = (maxWriteLength == 0 || maxWriteLength >= 518) ? 182 : maxWriteLength
        let txWin: Int
        switch effectiveLen {
        case 0...200: txWin = 4
        case 201...300: txWin = 8
        case 301...400: txWin = 12
        default: txWin = 16
        }
        let secs = Int((Double(2 * txWin) / 3.0) * 1.2 + 3.0)
        return SarLinkParams(txWin: txWin, sendTimeoutMs: UInt16(secs * 1000))
    }
}

/// Messaggio di configurazione sessione L1 (`opcode` + coppie TLV key:u8, len:u16 LE, val).
/// Fonti:
/// - Gadgetbridge: XiaomiSppPacketV2.java (`SessionConfigPacket`)
/// - AstroBox-NG-Module-Core: src/device/xiaomi/packet/v2/layer1cmd.rs
public struct L1SessionConfig: Equatable, Sendable {
    public static let opcodeStartRequest: UInt8 = 1
    public static let opcodeStartResponse: UInt8 = 2
    public static let opcodeStopRequest: UInt8 = 3
    public static let opcodeStopResponse: UInt8 = 4

    private static let keyVersion: UInt8 = 1
    private static let keyMaxPacketSize: UInt8 = 2
    private static let keyTxWin: UInt8 = 3
    private static let keySendTimeout: UInt8 = 4

    public let opcode: UInt8
    public let version: (major: UInt8, minor: UInt8, patch: UInt8)?
    public let maxPacketSize: UInt16?
    public let txWin: UInt16?
    public let sendTimeoutMs: UInt16?

    public init(
        opcode: UInt8,
        version: (major: UInt8, minor: UInt8, patch: UInt8)? = nil,
        maxPacketSize: UInt16? = nil,
        txWin: UInt16? = nil,
        sendTimeoutMs: UInt16? = nil
    ) {
        self.opcode = opcode
        self.version = version
        self.maxPacketSize = maxPacketSize
        self.txWin = txWin
        self.sendTimeoutMs = sendTimeoutMs
    }

    public static func == (lhs: L1SessionConfig, rhs: L1SessionConfig) -> Bool {
        lhs.opcode == rhs.opcode
            && lhs.version?.major == rhs.version?.major
            && lhs.version?.minor == rhs.version?.minor
            && lhs.version?.patch == rhs.version?.patch
            && lhs.maxPacketSize == rhs.maxPacketSize
            && lhs.txWin == rhs.txWin
            && lhs.sendTimeoutMs == rhs.sendTimeoutMs
    }

    public func encode() -> Data {
        var data = Data()
        data.append(opcode)
        if let version {
            appendTLV(&data, key: Self.keyVersion, value: [version.major, version.minor, version.patch])
        }
        if let maxPacketSize {
            appendTLV(&data, key: Self.keyMaxPacketSize, value: u16LE(maxPacketSize))
        }
        if let txWin {
            appendTLV(&data, key: Self.keyTxWin, value: u16LE(txWin))
        }
        if let sendTimeoutMs {
            appendTLV(&data, key: Self.keySendTimeout, value: u16LE(sendTimeoutMs))
        }
        return data
    }

    public static func decode(_ payload: Data) -> L1SessionConfig? {
        let bytes = Array(payload)
        guard !bytes.isEmpty else { return nil }
        let opcode = bytes[0]
        var version: (UInt8, UInt8, UInt8)?
        var maxPacketSize: UInt16?
        var txWin: UInt16?
        var sendTimeoutMs: UInt16?

        var offset = 1
        while offset + 3 <= bytes.count {
            let key = bytes[offset]
            let length = Int(bytes[offset + 1]) | (Int(bytes[offset + 2]) << 8)
            offset += 3
            guard offset + length <= bytes.count else { break }

            let slice = Array(bytes[offset..<(offset + length)])
            switch key {
            case keyVersion where length == 3:
                version = (slice[0], slice[1], slice[2])
            case keyMaxPacketSize where length == 2:
                maxPacketSize = UInt16(slice[0]) | (UInt16(slice[1]) << 8)
            case keyTxWin where length == 2:
                txWin = UInt16(slice[0]) | (UInt16(slice[1]) << 8)
            case keySendTimeout where length == 2:
                sendTimeoutMs = UInt16(slice[0]) | (UInt16(slice[1]) << 8)
            default:
                break
            }
            offset += length
        }

        return L1SessionConfig(
            opcode: opcode,
            version: version,
            maxPacketSize: maxPacketSize,
            txWin: txWin,
            sendTimeoutMs: sendTimeoutMs
        )
    }

    private func appendTLV(_ data: inout Data, key: UInt8, value: [UInt8]) {
        data.append(key)
        data.append(contentsOf: u16LE(UInt16(value.count)))
        data.append(contentsOf: value)
    }

    private func u16LE(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)]
    }
}

/// Frame Layer 1 (`0xA5 0xA5 | type|frx | seq | len u16 LE | crc16 u16 LE | payload`).
public struct L1Frame: Equatable, Sendable {
    public let type: L1PacketType
    public let frx: Bool
    public let seq: UInt8
    public let payload: Data

    public init(type: L1PacketType, frx: Bool = false, seq: UInt8, payload: Data = Data()) {
        self.type = type
        self.frx = frx
        self.seq = seq
        self.payload = payload
    }

    public func encode() -> Data {
        precondition(payload.count <= Int(UInt16.max), "L1 payload exceeds UInt16 max length")
        let len = UInt16(payload.count)
        let crc = CRC16ARC.compute(payload)
        var out = Data(capacity: XiaomiConstants.l1HeaderLength + payload.count)
        out.append(0xA5)
        out.append(0xA5)
        out.append((type.rawValue & 0x0F) | (frx ? 0x10 : 0x00))
        out.append(seq)
        out.append(UInt8(len & 0xFF))
        out.append(UInt8((len >> 8) & 0xFF))
        out.append(UInt8(crc & 0xFF))
        out.append(UInt8((crc >> 8) & 0xFF))
        out.append(payload)
        return out
    }
}

/// Riassembla chunk BLE frammentati in frame L1 completi e validati via CRC-16/ARC.
public struct L1StreamParser: Sendable {
    public static let maxBufferBytes = 70_000
    public static let maxPayloadLength = 40_960

    private var buffer: [UInt8] = []
    public private(set) var droppedBytes = 0
    public private(set) var crcErrorCount = 0

    public init() {}

    public mutating func reset() {
        buffer.removeAll(keepingCapacity: false)
    }

    public mutating func append(_ chunk: Data) -> [L1Frame] {
        if buffer.count + chunk.count > Self.maxBufferBytes {
            droppedBytes += buffer.count
            buffer.removeAll(keepingCapacity: false)
            if chunk.count > Self.maxBufferBytes {
                droppedBytes += chunk.count
                return []
            }
        }
        buffer.append(contentsOf: chunk)
        var frames: [L1Frame] = []
        var offset = 0

        while buffer.count - offset >= XiaomiConstants.l1HeaderLength {
            guard buffer[offset] == 0xA5, buffer[offset + 1] == 0xA5 else {
                offset += 1
                droppedBytes += 1
                continue
            }

            let flagsAndType = buffer[offset + 2]
            guard let type = L1PacketType(rawValue: flagsAndType & 0x0F) else {
                offset += 1
                droppedBytes += 1
                continue
            }
            let frx = (flagsAndType & 0x10) != 0
            let seq = buffer[offset + 3]
            let payloadLength = Int(buffer[offset + 4]) | (Int(buffer[offset + 5]) << 8)
            guard payloadLength <= Self.maxPayloadLength else {
                // False preamble with impossible length; skip 1 byte to resync.
                offset += 1
                droppedBytes += 1
                continue
            }
            let expectedCRC = UInt16(buffer[offset + 6]) | (UInt16(buffer[offset + 7]) << 8)
            let totalLength = XiaomiConstants.l1HeaderLength + payloadLength

            guard buffer.count - offset >= totalLength else {
                break
            }

            let payloadStart = offset + XiaomiConstants.l1HeaderLength
            let payloadEnd = offset + totalLength
            let payload = Data(buffer[payloadStart..<payloadEnd])
            let computedCRC = CRC16ARC.compute(payload)
            guard computedCRC == expectedCRC else {
                // Discard 1 byte and resync on the next 0xA5 0xA5 preamble.
                crcErrorCount += 1
                offset += 1
                droppedBytes += 1
                continue
            }

            frames.append(L1Frame(type: type, frx: frx, seq: seq, payload: payload))
            offset = payloadEnd
        }

        if offset > 0 {
            buffer.removeFirst(offset)
        }
        return frames
    }
}
