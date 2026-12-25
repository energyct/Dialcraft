import Foundation

/// Canali Layer 2 (primi 2 byte di un frame L1 DATA: `channel | opcode | payload`).
/// Fonti:
/// - AstroBox-NG-Module-Core: src/device/xiaomi/packet/v2/layer2.rs
/// - Facet: MiBand.java (riga 49)
public enum L2Channel: UInt8, Equatable, Sendable {
    case pb = 1
    case mass = 2
}

public enum L2OpCode: UInt8, Equatable, Sendable {
    case write = 1
    case writeEnc = 2
    case read = 3
}

public enum L2PacketError: Error, Equatable, Sendable {
    case tooShort
    case invalidChannel(UInt8)
    case invalidOpCode(UInt8)
    case missingDecryptionKey
}

public struct L2Packet: Equatable, Sendable {
    public let channel: L2Channel
    public let opcode: L2OpCode
    public let payload: Data

    public init(channel: L2Channel, opcode: L2OpCode, payload: Data) {
        self.channel = channel
        self.opcode = opcode
        self.payload = payload
    }

    public func encodePlain() -> Data {
        var out = Data(capacity: 2 + payload.count)
        out.append(channel.rawValue)
        out.append(opcode.rawValue)
        out.append(payload)
        return out
    }

    public static func encodePlain(channel: L2Channel, payload: Data) -> Data {
        L2Packet(channel: channel, opcode: .write, payload: payload).encodePlain()
    }

    public static func encodeEncrypted(channel: L2Channel, payload: Data, key: Data) throws -> Data {
        let ciphertext = try XiaomiCrypto.cryptV2(key: key, data: payload)
        return L2Packet(channel: channel, opcode: .writeEnc, payload: ciphertext).encodePlain()
    }

    public static func decode(_ data: Data, decryptKey: Data?) throws -> L2Packet {
        guard data.count >= 2 else { throw L2PacketError.tooShort }
        let bytes = Array(data)
        guard let channel = L2Channel(rawValue: bytes[0]) else {
            throw L2PacketError.invalidChannel(bytes[0])
        }
        guard let opcode = L2OpCode(rawValue: bytes[1]) else {
            throw L2PacketError.invalidOpCode(bytes[1])
        }
        let rawBody = Data(bytes[2...])
        if opcode == .writeEnc {
            guard let decryptKey else {
                throw L2PacketError.missingDecryptionKey
            }
            let plaintext = try XiaomiCrypto.cryptV2(key: decryptKey, data: rawBody)
            return L2Packet(channel: channel, opcode: opcode, payload: plaintext)
        }
        return L2Packet(channel: channel, opcode: opcode, payload: rawBody)
    }
}
