import Foundation

/// Non-sensitive device metadata paired with a validated 32-char BLE Auth Key
/// extracted locally from Mi Fitness's `VirtualDevice_registerList/manifest.sqlite`.
/// Never log or persist `authKeyHex` outside the iOS Keychain.
public struct MiFitnessDeviceRecord: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let model: String?
    public let authKeyHex: String

    public init(name: String, model: String?, authKeyHex: String) {
        self.name = name
        self.model = model
        self.authKeyHex = authKeyHex.lowercased()
        let modelPart = model ?? "unknown"
        self.id = "\(modelPart):\(name):\(authKeyHex.prefix(6))"
    }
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
    public static func parse(registerListData data: Data) throws -> [MiFitnessDeviceRecord] {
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
        if case .string(let s) = value { return s }
        return nil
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

private struct KeyedArchiveResolver {
    let objects: [BPlistValue]
    private let maxDepth = 32

    func resolveValue(_ value: BPlistValue, depth: Int = 0, visiting: Set<Int> = []) -> BPlistValue {
        guard depth <= maxDepth else { return .null }

        switch value {
        case .uid(let idx):
            guard idx >= 0, idx < objects.count, !visiting.contains(idx) else { return .null }
            let target = objects[idx]
            if case .string("$null") = target { return .null }
            var nextVisiting = visiting
            nextVisiting.insert(idx)
            return resolveValue(target, depth: depth + 1, visiting: nextVisiting)

        case .array(let items):
            return .array(items.map { resolveValue($0, depth: depth + 1, visiting: visiting) })

        case .dict(let dict):
            if let nsKeys = dict["NS.keys"], case .array(let keys) = nsKeys,
               let nsObjects = dict["NS.objects"], case .array(let vals) = nsObjects,
               keys.count == vals.count {
                var resolved: [String: BPlistValue] = [:]
                resolved.reserveCapacity(keys.count)
                for (k, v) in zip(keys, vals) {
                    if case .string(let keyStr) = resolveValue(k, depth: depth + 1, visiting: visiting) {
                        resolved[keyStr] = resolveValue(v, depth: depth + 1, visiting: visiting)
                    }
                }
                return .dict(resolved)
            }
            if let nsObjects = dict["NS.objects"], case .array(let list) = nsObjects {
                return .array(list.map { resolveValue($0, depth: depth + 1, visiting: visiting) })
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
    let bytes: [UInt8]
    private var offsetTable: [Int] = []
    private var objectRefSize = 0
    private var numObjects = 0
    private var topObject = 0
    private let maxObjects = 100_000
    private let maxDepth = 48

    init(data: Data) {
        self.bytes = Array(data)
    }

    mutating func parse() throws -> BPlistValue? {
        // Header (8 bytes "bplist00") + trailer (32 bytes)
        guard bytes.count >= 40 else { throw MiFitnessImportError.invalidBinaryPlist }
        guard Array(bytes[0..<6]) == Array("bplist".utf8) else {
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
              rawOffsetTableOffset <= UInt64(trailerStart) else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        numObjects = Int(rawNumObjects)
        topObject = Int(rawTopObject)
        let tableStart = Int(rawOffsetTableOffset)
        let tableLength = numObjects * offsetIntSize
        guard tableLength >= 0, tableStart + tableLength <= trailerStart else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        offsetTable = (0..<numObjects).map { idx in
            let off = readUInt(at: tableStart + idx * offsetIntSize, length: offsetIntSize)
            return Int(min(off, UInt64(Int.max)))
        }

        return try readObject(index: topObject, depth: 0)
    }

    private func readObject(index: Int, depth: Int) throws -> BPlistValue {
        guard depth <= maxDepth, index >= 0, index < numObjects else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        let pos = offsetTable[index]
        guard pos >= 8, pos < bytes.count - 32 else {
            throw MiFitnessImportError.invalidBinaryPlist
        }

        let marker = bytes[pos]
        let kind = marker & 0xF0
        let info = Int(marker & 0x0F)

        switch kind {
        case 0x00: // null / bool / fill
            if info == 0x08 { return .bool(false) }
            if info == 0x09 { return .bool(true) }
            return .null

        case 0x10: // int (2^info bytes)
            let len = 1 << info
            guard len <= 16, pos + 1 + len <= bytes.count else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            if len <= 8 {
                return .int(Int64(bitPattern: readUInt(at: pos + 1, length: len)))
            }
            return .int(Int64(bitPattern: readUInt(at: pos + 1 + (len - 8), length: 8)))

        case 0x20: // real (float/double)
            let len = 1 << info
            guard (len == 4 || len == 8), pos + 1 + len <= bytes.count else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            if len == 4 {
                return .real(Double(Float(bitPattern: UInt32(readUInt(at: pos + 1, length: 4)))))
            }
            return .real(Double(bitPattern: readUInt(at: pos + 1, length: 8)))

        case 0x30: // date (8-byte double)
            guard info == 3, pos + 9 <= bytes.count else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            return .real(Double(bitPattern: readUInt(at: pos + 1, length: 8)))

        case 0x40: // data
            let (len, start) = try readLength(at: pos, info: info)
            guard start + len <= bytes.count else { throw MiFitnessImportError.invalidBinaryPlist }
            return .data(Data(bytes[start..<(start + len)]))

        case 0x50: // ASCII string
            let (len, start) = try readLength(at: pos, info: info)
            guard start + len <= bytes.count else { throw MiFitnessImportError.invalidBinaryPlist }
            let str = String(bytes: bytes[start..<(start + len)], encoding: .isoLatin1) ?? ""
            return .string(str)

        case 0x60: // UTF-16BE string
            let (charCount, start) = try readLength(at: pos, info: info)
            let byteCount = charCount * 2
            guard start + byteCount <= bytes.count else { throw MiFitnessImportError.invalidBinaryPlist }
            let str = String(bytes: bytes[start..<(start + byteCount)], encoding: .utf16BigEndian) ?? ""
            return .string(str)

        case 0x80: // UID (info + 1 bytes)
            let len = info + 1
            guard len <= 8, pos + 1 + len <= bytes.count else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            return .uid(Int(readUInt(at: pos + 1, length: len)))

        case 0xA0, 0xC0: // array / set
            let (count, start) = try readLength(at: pos, info: info)
            guard count <= maxObjects, start + count * objectRefSize <= bytes.count else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            let items = try (0..<count).map { i -> BPlistValue in
                let ref = Int(readUInt(at: start + i * objectRefSize, length: objectRefSize))
                return try readObject(index: ref, depth: depth + 1)
            }
            return .array(items)

        case 0xD0: // dictionary
            let (count, start) = try readLength(at: pos, info: info)
            guard count <= maxObjects, start + count * 2 * objectRefSize <= bytes.count else {
                throw MiFitnessImportError.invalidBinaryPlist
            }
            var dict: [String: BPlistValue] = [:]
            dict.reserveCapacity(count)
            for i in 0..<count {
                let keyRef = Int(readUInt(at: start + i * objectRefSize, length: objectRefSize))
                let valRef = Int(readUInt(at: start + (count + i) * objectRefSize, length: objectRefSize))
                let keyObj = try readObject(index: keyRef, depth: depth + 1)
                let valObj = try readObject(index: valRef, depth: depth + 1)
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
        guard markerPos + 2 <= bytes.count else { throw MiFitnessImportError.invalidBinaryPlist }
        let intMarker = bytes[markerPos + 1]
        guard (intMarker & 0xF0) == 0x10 else { throw MiFitnessImportError.invalidBinaryPlist }
        let byteLen = 1 << Int(intMarker & 0x0F)
        guard byteLen <= 8, markerPos + 2 + byteLen <= bytes.count else {
            throw MiFitnessImportError.invalidBinaryPlist
        }
        let val = readUInt(at: markerPos + 2, length: byteLen)
        guard val <= UInt64(bytes.count) else { throw MiFitnessImportError.invalidBinaryPlist }
        return (Int(val), markerPos + 2 + byteLen)
    }

    private func readUInt(at start: Int, length: Int) -> UInt64 {
        var result: UInt64 = 0
        for i in 0..<length {
            result = (result << 8) | UInt64(bytes[start + i])
        }
        return result
    }
}
