import Foundation

/// Non-sensitive device metadata paired with a validated 32-char BLE Auth Key
/// extracted locally from Mi Fitness's `VirtualDevice_registerList/manifest.sqlite`.
/// Never log or persist `authKeyHex` outside the iOS Keychain.
public struct MiFitnessDeviceRecord: Identifiable, Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let id: String
    public let name: String
    public let model: String?
    public let authKeyHex: String

    public init(id: String = UUID().uuidString, name: String, model: String?, authKeyHex: String) {
        self.id = id
        self.name = name
        self.model = model
        self.authKeyHex = authKeyHex.lowercased()
    }

    public var description: String {
        "MiFitnessDeviceRecord(name: \(name), model: \(model ?? "nil"), authKeyHex: <redacted>)"
    }

    public var debugDescription: String { description }
}

public enum MiFitnessImportError: Error, LocalizedError, Equatable {
    case fileAccessDenied
    case manifestNotFound
    case databaseOpenFailed
    case missingRegisterList
    case invalidBinaryPlist
    case noValidAuthKeysFound

    public var errorDescription: String? {
        switch self {
        case .fileAccessDenied:
            return BandKitL10n.string("Could not access the selected Mi Fitness file or folder.")
        case .manifestNotFound:
            return BandKitL10n.string("No VirtualDevice_registerList/manifest.sqlite found in the selected folder.")
        case .databaseOpenFailed:
            return BandKitL10n.string("Could not open manifest.sqlite as a read-only SQLite database.")
        case .missingRegisterList:
            return BandKitL10n.string("The selected manifest.sqlite does not contain a registerList_de entry.")
        case .invalidBinaryPlist:
            return BandKitL10n.string("The registerList_de data is not a valid binary plist archive.")
        case .noValidAuthKeysFound:
            return BandKitL10n.string("No valid 32-character BLE Auth Keys were found in this Mi Fitness database.")
        }
    }
}

/// Pure-Swift, safe parser for Mi Fitness `registerList_de` (`NSKeyedArchiver` binary plist).
/// Schema reference: `artyomxx/xiaomi-band-ios-export` (MIT).
/// Uses a custom bounds-checked `bplist00` reader instead of `NSKeyedUnarchiver` so zero
/// Objective-C classes are ever instantiated.
public enum MiFitnessRegisterListParser {
    private static let maxPlistBytes = 8 * 1024 * 1024

    public static func parse(registerListData data: Data) throws -> [MiFitnessDeviceRecord] {
        guard data.count >= 40, data.count <= maxPlistBytes else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        var reader = BinaryPlistReader(data: data)
        guard let rootValue = try reader.parse() else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        guard case .dict(let rootDict) = rootValue,
              let objectsValue = rootDict["$objects"], case .array(let objects) = objectsValue,
              let topValue = rootDict["$top"], case .dict(let topDict) = topValue else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        let resolver = KeyedArchiveResolver(objects: objects)
        guard let unwrappedTop = resolver.unwrapContainer(resolver.resolveValue(.dict(topDict))),
              case .array(let entries) = unwrappedTop else {
            throw MiFitnessImportError.noValidAuthKeysFound
        }

        var records: [MiFitnessDeviceRecord] = []
        var seenKeys = Set<String>()

        for entry in entries {
            guard case .dict(let deviceDict) = entry else { continue }
            guard let rawKey = stringValue(deviceDict["encryptKey"]) ?? stringValue(deviceDict["encrypt_key"]) else {
                continue
            }
            guard case .success = XiaomiCrypto.validateAuthKey(hex: rawKey) else {
                continue
            }
            let normalizedKey = XiaomiCrypto.normalizeAuthKeyInput(rawKey).lowercased()
            guard normalizedKey.count == 32, !seenKeys.contains(normalizedKey) else {
                continue
            }
            seenKeys.insert(normalizedKey)

            let rawName = stringValue(deviceDict["name"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let name = rawName.isEmpty ? BandKitL10n.string("Xiaomi wearable") : rawName
            let rawModel = stringValue(deviceDict["model"])?.trimmingCharacters(in: .whitespacesAndNewlines)
            let model = (rawModel?.isEmpty == false) ? rawModel : nil

            records.append(MiFitnessDeviceRecord(name: name, model: model, authKeyHex: normalizedKey))
        }

        guard !records.isEmpty else {
            throw MiFitnessImportError.noValidAuthKeysFound
        }
        return records
    }

    private static func stringValue(_ value: BPlistValue?) -> String? {
        guard let value else { return nil }
        switch value {
        case .string(let s):
            return s
        case .dict(let dict):
            if case .string(let nsString)? = dict["NS.string"] {
                return nsString
            }
            return nil
        default:
            return nil
        }
    }
}

// MARK: - Safe NSKeyedArchiver Graph Resolver

private enum BPlistValue: Hashable {
    case null
    case bool(Bool)
    case int(Int64)
    case real(Double)
    case data(Data)
    case string(String)
    case uid(Int)
    case array([BPlistValue])
    case dict([String: BPlistValue])
}

private final class KeyedArchiveResolver {
    private let objects: [BPlistValue]
    private let maxDepth = 32
    private var remainingSteps = 100_000
    private var memo: [Int: BPlistValue] = [:]

    init(objects: [BPlistValue]) {
        self.objects = objects
    }

    func resolveValue(_ value: BPlistValue, depth: Int = 0, visiting: Set<Int> = []) -> BPlistValue {
        guard depth <= maxDepth, remainingSteps > 0 else { return .null }
        remainingSteps -= 1

        switch value {
        case .uid(let idx):
            guard idx >= 0, idx < objects.count, !visiting.contains(idx) else { return .null }
            if let cached = memo[idx] { return cached }
            let target = objects[idx]
            if case .string("$null") = target {
                memo[idx] = .null
                return .null
            }
            var nextVisiting = visiting
            nextVisiting.insert(idx)
            let resolved = resolveValue(target, depth: depth + 1, visiting: nextVisiting)
            memo[idx] = resolved
            return resolved

        case .array(let items):
            return .array(items.map { resolveValue($0, depth: depth + 1, visiting: visiting) })

        case .dict(let dict):
            if let rawKeys = dict["NS.keys"] {
                let resolvedKeys = resolveValue(rawKeys, depth: depth + 1, visiting: visiting)
                let resolvedVals = dict["NS.objects"].map { resolveValue($0, depth: depth + 1, visiting: visiting) }
                guard case .array(let keys) = resolvedKeys,
                      case .array(let vals)? = resolvedVals,
                      keys.count == vals.count else {
                    return .dict([:])
                }
                var mapped: [String: BPlistValue] = [:]
                mapped.reserveCapacity(keys.count)
                for (k, v) in zip(keys, vals) {
                    if case .string(let keyStr) = k {
                        mapped[keyStr] = v
                    }
                }
                return .dict(mapped)
            }
            if let rawObjects = dict["NS.objects"] {
                let resolvedObjects = resolveValue(rawObjects, depth: depth + 1, visiting: visiting)
                if case .array(let list) = resolvedObjects {
                    return .array(list)
                }
                return .array([])
            }
            var resolved: [String: BPlistValue] = [:]
            resolved.reserveCapacity(dict.count)
            for (k, v) in dict where k != "$class" {
                resolved[k] = resolveValue(v, depth: depth + 1, visiting: visiting)
            }
            return .dict(resolved)

        default:
            return value
        }
    }

    func unwrapContainer(_ value: BPlistValue) -> BPlistValue? {
        var current = value
        var steps = 0
        while steps < 16 {
            steps += 1
            guard case .dict(let dict) = current else { return current }
            if let nsObjects = dict["NS.objects"] {
                return nsObjects
            }
            if dict.count == 1, let list = dict["list"] {
                current = list
                continue
            }
            if dict.count == 1, let root = dict["root"] {
                current = root
                continue
            }
            return current
        }
        return nil
    }
}

// MARK: - Minimal Bounds-Checked Binary Plist (`bplist00`) Reader

private struct BinaryPlistReader {
    private let bytes: [UInt8]
    private var offsetTable: [Int] = []
    private var tableStart = 0
    private var objectRefSize = 0
    private var numObjects = 0
    private var topObject = 0
    private var memo: [Int: BPlistValue] = [:]
    private var remainingReads = 100_000
    private let maxObjects = 100_000
    private let maxDepth = 48

    init(data: Data) {
        self.bytes = Array(data)
    }

    mutating func parse() throws -> BPlistValue? {
        // Header (8 bytes "bplist00") + trailer (32 bytes)
        guard bytes.count >= 40 else { throw MiFitnessImportError.invalidBinaryPlist }
        guard Array(bytes[0..<8]) == Array("bplist00".utf8) else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        let trailerStart = bytes.count - 32
        let offsetIntSize = Int(bytes[trailerStart + 6])
        objectRefSize = Int(bytes[trailerStart + 7])
        guard (1...8).contains(offsetIntSize), (1...8).contains(objectRefSize) else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        let rawNumObjects = readUInt(at: trailerStart + 8, length: 8)
        let rawTopObject = readUInt(at: trailerStart + 16, length: 8)
        let rawOffsetTableOffset = readUInt(at: trailerStart + 24, length: 8)

        guard rawNumObjects > 0, rawNumObjects <= UInt64(maxObjects),
              rawTopObject < rawNumObjects,
              rawOffsetTableOffset >= 8,
              rawOffsetTableOffset <= UInt64(trailerStart),
              let parsedTableStart = Int(exactly: rawOffsetTableOffset) else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        numObjects = Int(rawNumObjects)
        topObject = Int(rawTopObject)
        tableStart = parsedTableStart
        let (tableLength, overflow) = numObjects.multipliedReportingOverflow(by: offsetIntSize)
        guard !overflow, tableLength >= 0, tableStart + tableLength <= trailerStart else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        offsetTable = try (0..<numObjects).map { idx in
            let off = readUInt(at: tableStart + idx * offsetIntSize, length: offsetIntSize)
            guard let intOff = Int(exactly: off), intOff >= 8, intOff < tableStart else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            return intOff
        }

        var visiting = Set<Int>()
        return try readObject(index: topObject, depth: 0, visiting: &visiting)
    }

    private mutating func readObject(index: Int, depth: Int, visiting: inout Set<Int>) throws -> BPlistValue {
        guard depth <= maxDepth, remainingReads > 0, index >= 0, index < numObjects else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        remainingReads -= 1
        if let cached = memo[index] { return cached }
        guard !visiting.contains(index) else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        visiting.insert(index)
        defer { visiting.remove(index) }

        let pos = offsetTable[index]
        guard pos >= 8, pos < tableStart else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        let marker = bytes[pos]
        let kind = marker & 0xF0
        let info = Int(marker & 0x0F)
        let value = try readValue(kind: kind, info: info, pos: pos, depth: depth, visiting: &visiting)
        memo[index] = value
        return value
    }

    private mutating func readValue(
        kind: UInt8,
        info: Int,
        pos: Int,
        depth: Int,
        visiting: inout Set<Int>
    ) throws -> BPlistValue {
        switch kind {
        case 0x00:
            if info == 0x08 { return .bool(false) }
            if info == 0x09 { return .bool(true) }
            return .null

        case 0x10:
            let len = 1 << info
            guard len <= 16, pos + 1 + len <= tableStart else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            if len <= 8 {
                return .int(Int64(bitPattern: readUInt(at: pos + 1, length: len)))
            }
            let high = readUInt(at: pos + 1, length: 8)
            let low = readUInt(at: pos + 9, length: 8)
            let signBitSet = (low & (1 << 63)) != 0
            let validSignExt = (!signBitSet && high == 0) || (signBitSet && high == UInt64.max)
            guard validSignExt else { throw MiFitnessImportError.invalidBinaryPlist }
            return .int(Int64(bitPattern: low))

        case 0x20:
            let len = 1 << info
            guard (len == 4 || len == 8), pos + 1 + len <= tableStart else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            if len == 4 {
                return .real(Double(Float(bitPattern: UInt32(readUInt(at: pos + 1, length: 4)))))
            }
            return .real(Double(bitPattern: readUInt(at: pos + 1, length: 8)))

        case 0x30:
            guard info == 3, pos + 9 <= tableStart else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            return .real(Double(bitPattern: readUInt(at: pos + 1, length: 8)))

        case 0x40:
            let (len, start) = try readLength(at: pos, info: info)
            guard len <= tableStart - start else { throw MiFitnessImportError.invalidBinaryPlist }
            return .data(Data(bytes[start..<(start + len)]))

        case 0x50:
            let (len, start) = try readLength(at: pos, info: info)
            guard len <= tableStart - start else { throw MiFitnessImportError.invalidBinaryPlist }
            guard let str = String(bytes: bytes[start..<(start + len)], encoding: .ascii) else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            return .string(str)

        case 0x60:
            let (charCount, start) = try readLength(at: pos, info: info)
            guard charCount <= (tableStart - start) / 2 else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            let byteCount = charCount * 2
            guard let str = String(bytes: bytes[start..<(start + byteCount)], encoding: .utf16BigEndian) else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            return .string(str)

        case 0x80:
            let len = info + 1
            guard len <= 8, pos + 1 + len <= tableStart else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            let rawUID = readUInt(at: pos + 1, length: len)
            guard let uid = Int(exactly: rawUID), uid >= 0 else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            return .uid(uid)

        case 0xA0, 0xC0:
            let (count, start) = try readLength(at: pos, info: info)
            guard count <= maxObjects, count <= (tableStart - start) / objectRefSize else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            let items = try (0..<count).map { i -> BPlistValue in
                let rawRef = readUInt(at: start + i * objectRefSize, length: objectRefSize)
                guard let ref = Int(exactly: rawRef), ref < numObjects else {
                    throw MiFitnessImportError.invalidBinaryPlist
                }
                return try readObject(index: ref, depth: depth + 1, visiting: &visiting)
            }
            return .array(items)

        case 0xD0:
            let (count, start) = try readLength(at: pos, info: info)
            guard count <= maxObjects, count <= (tableStart - start) / (2 * objectRefSize) else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            var dict: [String: BPlistValue] = [:]
            dict.reserveCapacity(count)
            for i in 0..<count {
                let rawKeyRef = readUInt(at: start + i * objectRefSize, length: objectRefSize)
                let rawValRef = readUInt(at: start + (count + i) * objectRefSize, length: objectRefSize)
                guard let keyRef = Int(exactly: rawKeyRef), keyRef < numObjects,
                      let valRef = Int(exactly: rawValRef), valRef < numObjects else {
                    throw MiFitnessImportError.invalidBinaryPlist
                }
                let keyObj = try readObject(index: keyRef, depth: depth + 1, visiting: &visiting)
                let valObj = try readObject(index: valRef, depth: depth + 1, visiting: &visiting)
                if case .string(let k) = keyObj {
                    dict[k] = valObj
                }
            }
            return .dict(dict)

        default:
            throw MiFitnessImportError.invalidBinaryPlist
        }
    }

    private func readLength(at markerPos: Int, info: Int) throws -> (length: Int, dataStart: Int) {
        if info < 0x0F {
            return (info, markerPos + 1)
        }
        guard markerPos + 2 <= tableStart else { throw MiFitnessImportError.invalidBinaryPlist }
        let intMarker = bytes[markerPos + 1]
        guard (intMarker & 0xF0) == 0x10 else { throw MiFitnessImportError.invalidBinaryPlist }
        let byteLen = 1 << Int(intMarker & 0x0F)
        guard byteLen <= 8, markerPos + 2 + byteLen <= tableStart else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        let val = readUInt(at: markerPos + 2, length: byteLen)
        guard let length = Int(exactly: val), length <= tableStart else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        return (length, markerPos + 2 + byteLen)
    }

    private func readUInt(at start: Int, length: Int) -> UInt64 {
        var result: UInt64 = 0
        for i in 0..<length {
            result = (result << 8) | UInt64(bytes[start + i])
        }
        return result
    }
}
