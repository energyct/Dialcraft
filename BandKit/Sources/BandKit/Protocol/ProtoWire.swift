import Foundation

public enum ProtoError: Error, Equatable, Sendable {
    case truncated
    case invalidVarint
    case unsupportedWireType(UInt8)
    case invalidUTF8
    case invalidFieldNumber(UInt64)
}

/// Codificatore protobuf minimale (wire format proto2) senza dipendenze esterne.
/// Ispirato al formato documentato in `Facet/app/src/main/java/com/facet/band/link/Wire.java`.
public struct ProtoEncoder: Sendable {
    private var buffer = Data()

    public init() {}

    public mutating func addVarint(field: Int, value: UInt64) {
        writeVarint(UInt64(field) << 3)
        writeVarint(value)
    }

    public mutating func addBool(field: Int, value: Bool) {
        addVarint(field: field, value: value ? 1 : 0)
    }

    public mutating func addBytes(field: Int, value: Data) {
        writeVarint((UInt64(field) << 3) | 2)
        writeVarint(UInt64(value.count))
        buffer.append(value)
    }

    public mutating func addString(field: Int, value: String) {
        addBytes(field: field, value: Data(value.utf8))
    }

    public mutating func addMessage(field: Int, _ build: (inout ProtoEncoder) -> Void) {
        var nested = ProtoEncoder()
        build(&nested)
        addBytes(field: field, value: nested.encodedData())
    }

    public mutating func addFloat(field: Int, value: Float) {
        writeVarint((UInt64(field) << 3) | 5)
        let bits = value.bitPattern.littleEndian
        withUnsafeBytes(of: bits) { raw in
            buffer.append(contentsOf: raw)
        }
    }

    public func encodedData() -> Data {
        buffer
    }

    private mutating func writeVarint(_ initialValue: UInt64) {
        var value = initialValue
        while (value & ~0x7F) != 0 {
            buffer.append(UInt8((value & 0x7F) | 0x80))
            value >>= 7
        }
        buffer.append(UInt8(value))
    }
}

/// Decodificatore protobuf minimale (wire format proto2) con controlli rigorosi sui limiti.
public struct ProtoDecoder: Sendable {
    private enum FieldValue: Sendable {
        case varint(UInt64)
        case bytes(Data)
        case fixed32(Data)
        case fixed64(Data)
    }

    private let fields: [(number: Int, value: FieldValue)]

    public init(_ data: Data) throws {
        let bytes = Array(data)
        var offset = 0
        var parsed: [(number: Int, value: FieldValue)] = []

        while offset < bytes.count {
            let tag = try Self.readVarint(from: bytes, offset: &offset)
            let fieldNumber = tag >> 3
            guard fieldNumber > 0, fieldNumber <= UInt64(Int.max) else {
                throw ProtoError.invalidFieldNumber(fieldNumber)
            }
            let wireType = UInt8(tag & 0x07)
            switch wireType {
            case 0:
                let value = try Self.readVarint(from: bytes, offset: &offset)
                parsed.append((Int(fieldNumber), .varint(value)))
            case 1:
                guard offset + 8 <= bytes.count else { throw ProtoError.truncated }
                parsed.append((Int(fieldNumber), .fixed64(Data(bytes[offset..<(offset + 8)]))))
                offset += 8
            case 2:
                let length = try Self.readVarint(from: bytes, offset: &offset)
                guard length <= UInt64(bytes.count - offset) else { throw ProtoError.truncated }
                let end = offset + Int(length)
                parsed.append((Int(fieldNumber), .bytes(Data(bytes[offset..<end]))))
                offset = end
            case 5:
                guard offset + 4 <= bytes.count else { throw ProtoError.truncated }
                parsed.append((Int(fieldNumber), .fixed32(Data(bytes[offset..<(offset + 4)]))))
                offset += 4
            default:
                throw ProtoError.unsupportedWireType(wireType)
            }
        }
        self.fields = parsed
    }

    public func has(field: Int) -> Bool {
        fields.contains { $0.number == field }
    }

    public func varint(field: Int) -> UInt64? {
        for entry in fields where entry.number == field {
            if case .varint(let value) = entry.value {
                return value
            }
        }
        return nil
    }

    public func bool(field: Int) -> Bool? {
        varint(field: field).map { $0 != 0 }
    }

    public func bytes(field: Int) -> Data? {
        for entry in fields where entry.number == field {
            if case .bytes(let data) = entry.value {
                return data
            }
        }
        return nil
    }

    public func string(field: Int) throws -> String? {
        guard let raw = bytes(field: field) else { return nil }
        guard let text = String(data: raw, encoding: .utf8) else {
            throw ProtoError.invalidUTF8
        }
        return text
    }

    public func submessage(field: Int) throws -> ProtoDecoder? {
        guard let raw = bytes(field: field) else { return nil }
        return try ProtoDecoder(raw)
    }

    public func submessages(field: Int) throws -> [ProtoDecoder] {
        var result: [ProtoDecoder] = []
        for entry in fields where entry.number == field {
            if case .bytes(let data) = entry.value {
                result.append(try ProtoDecoder(data))
            }
        }
        return result
    }

    private static func readVarint(from bytes: [UInt8], offset: inout Int) throws -> UInt64 {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while shift < 64 {
            guard offset < bytes.count else { throw ProtoError.truncated }
            let byte = bytes[offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 {
                return result
            }
            shift += 7
        }
        throw ProtoError.invalidVarint
    }
}
