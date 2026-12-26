import CommonCrypto
import CryptoKit
import Foundation

public enum XiaomiCryptoError: Error, Equatable, Sendable {
    case invalidKeyLength(Int)
    case invalidNonceLength(Int)
    case invalidBlockLength(Int)
    case plaintextTooLarge(Int)
    case cipherFailure(Int32)
}

/// Chiavi di sessione derivate tramite HKDF-SHA256 con info `"miwear-auth"`.
/// Fonti:
/// - Gadgetbridge: XiaomiAuthService.java (righe 207-214, 271-303)
/// - Facet: app/src/main/java/com/facet/band/link/Keys.java (righe 31-35)
/// - AstroBox-NG-Module-Core: src/device/xiaomi/components/auth.rs (righe 363-372)
public struct SessionKeys: Equatable, Sendable {
    public let decKey: Data
    public let encKey: Data
    public let decNonce: Data
    public let encNonce: Data

    public init(decKey: Data, encKey: Data, decNonce: Data, encNonce: Data) {
        self.decKey = decKey
        self.encKey = encKey
        self.decNonce = decNonce
        self.encNonce = encNonce
    }
}

public enum AuthKeyValidationError: LocalizedError, Equatable, Sendable {
    case empty
    case invalidCharacters(String)
    case tooShort(actual: Int)
    case tooLong(actual: Int, looksLikeToken: Bool)

    public var errorDescription: String? {
        switch self {
        case .empty:
            return Bundle.module.localizedString(
                forKey: "Paste your 32-character hexadecimal Auth Key (16 bytes).",
                value: "Paste your 32-character hexadecimal Auth Key (16 bytes).",
                table: nil
            )
        case .invalidCharacters(let chars):
            return String(
                format: Bundle.module.localizedString(
                    forKey: "Invalid characters found (%@). Use only hexadecimal digits 0–9 and A–F.",
                    value: "Invalid characters found (%@). Use only hexadecimal digits 0–9 and A–F.",
                    table: nil
                ),
                chars
            )
        case .tooShort(let actual):
            return String(
                format: Bundle.module.localizedString(
                    forKey: "Key is too short (%d of 32 hex characters). Check that nothing was cut off when copying.",
                    value: "Key is too short (%d of 32 hex characters). Check that nothing was cut off when copying.",
                    table: nil
                ),
                actual
            )
        case .tooLong(let actual, let looksLikeToken):
            if looksLikeToken {
                return String(
                    format: Bundle.module.localizedString(
                        forKey: "Key is too long (%d hex characters). This looks like a Xiaomi account token instead of the 32-character BLE Auth Key.",
                        value: "Key is too long (%d hex characters). This looks like a Xiaomi account token instead of the 32-character BLE Auth Key.",
                        table: nil
                    ),
                    actual
                )
            }
            return String(
                format: Bundle.module.localizedString(
                    forKey: "Key is too long (%d of 32 hex characters). Remove any extra characters.",
                    value: "Key is too long (%d of 32 hex characters). Remove any extra characters.",
                    table: nil
                ),
                actual
            )
        }
    }
}

/// Primitive crittografiche del protocollo Xiaomi Vela V2 (solo Apple CryptoKit + CommonCrypto).
public enum XiaomiCrypto {
    private static let authInfo = Data("miwear-auth".utf8)
    private static let blockSize = 16
    private static let ccmTagLength = 4
    private static let ccmNonceLength = 12
    private static let ccmMaxPlaintextLength = 0x00FF_FFFF

    /// Normalizes user input by trimming whitespace and removing common separators (` `, `\t`, `:`, `-`) and leading `0x`.
    public static func normalizeAuthKeyInput(_ hex: String) -> String {
        let stripped = hex
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .filter { $0 != " " && $0 != "\t" && $0 != ":" && $0 != "-" }
        return stripped.hasPrefix("0x") ? String(stripped.dropFirst(2)) : stripped
    }

    /// Returns the number of characters remaining after stripping whitespace, separators, and leading `0x`.
    public static func normalizedAuthKeyHexCount(_ input: String) -> Int {
        normalizeAuthKeyInput(input).count
    }

    /// Validates a hexadecimal Auth Key and explains specifically why it cannot be accepted.
    public static func validateAuthKey(hex: String) -> Result<Data, AuthKeyValidationError> {
        let body = normalizeAuthKeyInput(hex)
        guard !body.isEmpty else {
            return .failure(.empty)
        }

        var invalidSeen: [Character] = []
        for ch in body {
            let isHex = ch.isASCII && (ch.isNumber || ("a"..."f").contains(ch))
            if !isHex && !invalidSeen.contains(ch) {
                invalidSeen.append(ch)
            }
        }
        if !invalidSeen.isEmpty {
            let preview = String(invalidSeen.prefix(6))
            return .failure(.invalidCharacters(preview))
        }

        if body.count < 32 {
            return .failure(.tooShort(actual: body.count))
        }
        if body.count > 32 {
            return .failure(.tooLong(actual: body.count, looksLikeToken: body.count >= 48))
        }

        var bytes = [UInt8]()
        bytes.reserveCapacity(16)
        let chars = Array(body.utf8)
        for index in stride(from: 0, to: 32, by: 2) {
            guard let high = hexValue(chars[index]),
                  let low = hexValue(chars[index + 1]) else {
                return .failure(.invalidCharacters("?"))
            }
            bytes.append((high << 4) | low)
        }
        return .success(Data(bytes))
    }

    /// Converte una auth key esadecimale (32 cifre hex, con o senza `0x`, spazi, `:` o `-`)
    /// in esattamente 16 byte. Ritorna `nil` se non e' valida.
    public static func parseAuthKey(hex: String) -> Data? {
        if case .success(let data) = validateAuthKey(hex: hex) {
            return data
        }
        return nil
    }

    public static func hmacSHA256(key: Data, message: Data) -> Data {
        let symKey = SymmetricKey(data: key)
        let mac = HMAC<SHA256>.authenticationCode(for: message, using: symKey)
        return Data(mac)
    }

    public static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var diff: UInt8 = 0
        for (a, b) in zip(lhs, rhs) {
            diff |= (a ^ b)
        }
        return diff == 0
    }

    /// Deriva `decKey` (0..16), `encKey` (16..32), `decNonce` (32..36), `encNonce` (36..40)
    /// da auth key (16B) + `appRandom` (16B) + `deviceRandom` (16B).
    public static func deriveSessionKeys(
        authKey: Data,
        appRandom: Data,
        deviceRandom: Data
    ) throws -> SessionKeys {
        guard authKey.count == 16 else { throw XiaomiCryptoError.invalidKeyLength(authKey.count) }
        guard appRandom.count == 16 else { throw XiaomiCryptoError.invalidNonceLength(appRandom.count) }
        guard deviceRandom.count == 16 else { throw XiaomiCryptoError.invalidNonceLength(deviceRandom.count) }

        var salt = Data()
        salt.reserveCapacity(32)
        salt.append(appRandom)
        salt.append(deviceRandom)

        let prk = hmacSHA256(key: salt, message: authKey)

        var expand1 = Data()
        expand1.append(authInfo)
        expand1.append(1)
        let t1 = hmacSHA256(key: prk, message: expand1)

        var expand2 = Data()
        expand2.append(t1)
        expand2.append(authInfo)
        expand2.append(2)
        let t2 = hmacSHA256(key: prk, message: expand2)

        var output = Data()
        output.reserveCapacity(64)
        output.append(t1)
        output.append(t2)

        return SessionKeys(
            decKey: Data(output[0..<16]),
            encKey: Data(output[16..<32]),
            decNonce: Data(output[32..<36]),
            encNonce: Data(output[36..<40])
        )
    }

    /// Cifratura di un singolo blocco AES-128-ECB (16 byte) tramite CommonCrypto.
    public static func aes128EncryptBlock(key: Data, block: Data) throws -> Data {
        guard key.count == blockSize else { throw XiaomiCryptoError.invalidKeyLength(key.count) }
        guard block.count == blockSize else { throw XiaomiCryptoError.invalidBlockLength(block.count) }

        var output = [UInt8](repeating: 0, count: blockSize)
        var bytesMoved = 0

        let status = key.withUnsafeBytes { keyBytes in
            block.withUnsafeBytes { blockBytes in
                CCCrypt(
                    CCOperation(kCCEncrypt),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCOptions(kCCOptionECBMode),
                    keyBytes.baseAddress,
                    blockSize,
                    nil,
                    blockBytes.baseAddress,
                    blockSize,
                    &output,
                    blockSize,
                    &bytesMoved
                )
            }
        }

        guard status == kCCSuccess, bytesMoved == blockSize else {
            throw XiaomiCryptoError.cipherFailure(status)
        }
        return Data(output)
    }

    /// AES-128-CTR (NoPadding) con contatore big-endian a 128 bit.
    /// Compatibile con `AES/CTR/NoPadding` (Java) e `ctr::Ctr128BE<Aes128>` (AstroBox `aesctr.rs`).
    public static func aes128CTRCrypt(key: Data, iv: Data, data: Data) throws -> Data {
        guard key.count == blockSize else { throw XiaomiCryptoError.invalidKeyLength(key.count) }
        guard iv.count == blockSize else { throw XiaomiCryptoError.invalidNonceLength(iv.count) }

        var counter = Array(iv)
        let input = Array(data)
        var output = [UInt8](repeating: 0, count: input.count)

        var offset = 0
        while offset < input.count {
            let keystream = Array(try aes128EncryptBlock(key: key, block: Data(counter)))
            let chunkCount = min(blockSize, input.count - offset)
            for i in 0..<chunkCount {
                output[offset + i] = input[offset + i] ^ keystream[i]
            }
            incrementCounterBE(&counter)
            offset += chunkCount
        }
        return Data(output)
    }

    /// Cifratura/decifratura L2 V2 post-auth: nel protocollo Xiaomi V2 l'IV e' uguale alla chiave.
    /// Fonti:
    /// - Gadgetbridge: XiaomiAuthService.java (righe 378-404)
    /// - Facet: app/src/main/java/com/facet/band/link/Keys.java (righe 37-39)
    public static func cryptV2(key: Data, data: Data) throws -> Data {
        try aes128CTRCrypt(key: key, iv: key, data: data)
    }

    /// Nonce da 12 byte per `AUTH_CONFIRM` (`encNonce[4B] || 0x00 * 8`).
    /// Fonti:
    /// - Facet: MiBand.java (riga 262)
    /// - AstroBox-NG-Module-Core: src/device/xiaomi/components/auth.rs (righe 407-410)
    public static func buildAuthConfirmNonce(encNonce4: Data) throws -> Data {
        guard encNonce4.count == 4 else { throw XiaomiCryptoError.invalidNonceLength(encNonce4.count) }
        var nonce = Data(capacity: ccmNonceLength)
        nonce.append(encNonce4)
        nonce.append(Data(repeating: 0, count: 8))
        return nonce
    }

    /// RFC 3610 AES-128-CCM con tag da 4 byte (M=4), nonce da 12 byte (L=3) e AAD vuoto.
    /// Ritorna `ciphertext || tag(4B)`.
    /// Fonti:
    /// - Facet: app/src/main/java/com/facet/band/link/Keys.java (righe 41-61)
    /// - AstroBox-NG-Module-Core: src/crypto/aesccm.rs
    public static func aes128CCMEncrypt(key: Data, nonce: Data, plaintext: Data) throws -> Data {
        guard key.count == blockSize else { throw XiaomiCryptoError.invalidKeyLength(key.count) }
        guard nonce.count == ccmNonceLength else { throw XiaomiCryptoError.invalidNonceLength(nonce.count) }
        guard plaintext.count <= ccmMaxPlaintextLength else {
            throw XiaomiCryptoError.plaintextTooLarge(plaintext.count)
        }

        let plainBytes = Array(plaintext)
        let mac = try computeCCMTagBlock(key: key, nonce: nonce, plaintext: plainBytes)

        var counterBlock = [UInt8](repeating: 0, count: blockSize)
        counterBlock[0] = 0x02 // L' = L - 1 = 2
        for i in 0..<ccmNonceLength {
            counterBlock[1 + i] = nonce[nonce.startIndex + i]
        }

        let s0 = Array(try aes128EncryptBlock(key: key, block: Data(counterBlock)))
        var tag = [UInt8](repeating: 0, count: ccmTagLength)
        for i in 0..<ccmTagLength {
            tag[i] = mac[i] ^ s0[i]
        }

        var output = [UInt8](repeating: 0, count: plainBytes.count + ccmTagLength)
        var blockIndex = 1
        var offset = 0
        while offset < plainBytes.count {
            counterBlock[13] = UInt8((blockIndex >> 16) & 0xFF)
            counterBlock[14] = UInt8((blockIndex >> 8) & 0xFF)
            counterBlock[15] = UInt8(blockIndex & 0xFF)
            let stream = Array(try aes128EncryptBlock(key: key, block: Data(counterBlock)))
            let chunkCount = min(blockSize, plainBytes.count - offset)
            for i in 0..<chunkCount {
                output[offset + i] = plainBytes[offset + i] ^ stream[i]
            }
            offset += chunkCount
            blockIndex += 1
        }
        for i in 0..<ccmTagLength {
            output[plainBytes.count + i] = tag[i]
        }
        return Data(output)
    }

    private static func computeCCMTagBlock(
        key: Data,
        nonce: Data,
        plaintext: [UInt8]
    ) throws -> [UInt8] {
        var b0 = [UInt8](repeating: 0, count: blockSize)
        b0[0] = 0x0A // Adata=0, M'=(4-2)/2=1 (0x08), L'=3-1=2 (0x02)
        for i in 0..<ccmNonceLength {
            b0[1 + i] = nonce[nonce.startIndex + i]
        }
        let len = plaintext.count
        b0[13] = UInt8((len >> 16) & 0xFF)
        b0[14] = UInt8((len >> 8) & 0xFF)
        b0[15] = UInt8(len & 0xFF)

        var x = Array(try aes128EncryptBlock(key: key, block: Data(b0)))
        var offset = 0
        while offset < plaintext.count {
            let chunkCount = min(blockSize, plaintext.count - offset)
            for i in 0..<chunkCount {
                x[i] ^= plaintext[offset + i]
            }
            x = Array(try aes128EncryptBlock(key: key, block: Data(x)))
            offset += blockSize
        }
        return x
    }

    private static func incrementCounterBE(_ counter: inout [UInt8]) {
        for index in stride(from: counter.count - 1, through: 0, by: -1) {
            counter[index] &+= 1
            if counter[index] != 0 {
                break
            }
        }
    }

    private static func hexValue(_ byte: UInt8) -> UInt8? {
        switch byte {
        case 48...57: return byte - 48       // '0'...'9'
        case 97...102: return byte - 87      // 'a'...'f'
        default: return nil
        }
    }
}
