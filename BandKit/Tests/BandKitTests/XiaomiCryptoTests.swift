import Foundation
import XCTest
@testable import BandKit

final class XiaomiCryptoTests: XCTestCase {
    func testCRC16ARCKnownVectors() {
        XCTAssertEqual(CRC16ARC.compute(Data()), 0x0000)
        XCTAssertEqual(CRC16ARC.compute(Data("123456789".utf8)), 0xBB3D)
    }

    func testParseAuthKeyAcceptsValidFormatsAndRejectsInvalid() {
        let expected = Data(hex: "00112233445566778899aabbccddeeff")
        XCTAssertEqual(XiaomiCrypto.parseAuthKey(hex: "00112233445566778899aabbccddeeff"), expected)
        XCTAssertEqual(XiaomiCrypto.parseAuthKey(hex: "0x00112233445566778899AABBCCDDEEFF"), expected)
        XCTAssertEqual(XiaomiCrypto.parseAuthKey(hex: "00:11:22:33 44-55-66-77 88:99:aa:bb cc-dd-ee-ff"), expected)

        XCTAssertNil(XiaomiCrypto.parseAuthKey(hex: ""))
        XCTAssertNil(XiaomiCrypto.parseAuthKey(hex: "00112233445566778899aabbccddee"))
        XCTAssertNil(XiaomiCrypto.parseAuthKey(hex: "00112233445566778899aabbccddeeff00"))
        XCTAssertNil(XiaomiCrypto.parseAuthKey(hex: "zz112233445566778899aabbccddeeff"))

        XCTAssertEqual(XiaomiCrypto.validateAuthKey(hex: "   "), .failure(.empty))
        XCTAssertEqual(XiaomiCrypto.validateAuthKey(hex: "00112233"), .failure(.tooShort(actual: 8)))
        XCTAssertEqual(
            XiaomiCrypto.validateAuthKey(hex: "00112233445566778899aabbccddeeff00"),
            .failure(.tooLong(actual: 34, looksLikeToken: false))
        )
        XCTAssertEqual(
            XiaomiCrypto.validateAuthKey(hex: String(repeating: "a", count: 64)),
            .failure(.tooLong(actual: 64, looksLikeToken: true))
        )
        XCTAssertEqual(
            XiaomiCrypto.validateAuthKey(hex: "zz112233445566778899aabbccddeeff"),
            .failure(.invalidCharacters("z"))
        )
        XCTAssertEqual(XiaomiCrypto.normalizedAuthKeyHexCount("0x00:11-22 33"), 8)
    }

    func testDeriveSessionKeysMatchesOpenSSLReferenceVector() throws {
        let authKey = Data(hex: "00112233445566778899aabbccddeeff")
        let appRandom = Data(hex: "0102030405060708090a0b0c0d0e0f10")
        let deviceRandom = Data(hex: "1112131415161718191a1b1c1d1e1f20")

        let keys = try XiaomiCrypto.deriveSessionKeys(
            authKey: authKey,
            appRandom: appRandom,
            deviceRandom: deviceRandom
        )

        XCTAssertEqual(keys.decKey, Data(hex: "a8d7d1565376df45c75154e1da8e905d"))
        XCTAssertEqual(keys.encKey, Data(hex: "26e43f5e20fa70a5fd17e3f57a874d84"))
        XCTAssertEqual(keys.decNonce, Data(hex: "2bf855c5"))
        XCTAssertEqual(keys.encNonce, Data(hex: "673f4e22"))
    }

    func testAES128CTRMatchesNISTSP80038AVector() throws {
        let key = Data(hex: "2b7e151628aed2a6abf7158809cf4f3c")
        let iv = Data(hex: "f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff")
        let plaintext = Data(
            hex: "6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e5130c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710"
        )
        let expectedCiphertext = Data(
            hex: "874d6191b620e3261bef6864990db6ce9806f66b7970fdff8617187bb9fffdff5ae4df3edbd5d35e5b4f09020db03eab1e031dda2fbe03d1792170a0f3009cee"
        )

        let encrypted = try XiaomiCrypto.aes128CTRCrypt(key: key, iv: iv, data: plaintext)
        XCTAssertEqual(encrypted, expectedCiphertext)

        let decrypted = try XiaomiCrypto.aes128CTRCrypt(key: key, iv: iv, data: encrypted)
        XCTAssertEqual(decrypted, plaintext)
    }

    func testAES128CCMMatchesOpenSSLVector() throws {
        let key = Data(hex: "000102030405060708090a0b0c0d0e0f")
        let nonce = Data(hex: "101112131415161718191a1b")
        let plaintext = Data("band11-test-payload-hello".utf8)
        let expected = Data(hex: "41d4d7c473c500c66fdf0bed0405a2ea14d6b69a5d2266479925086ef1")

        let output = try XiaomiCrypto.aes128CCMEncrypt(key: key, nonce: nonce, plaintext: plaintext)
        XCTAssertEqual(output, expected)
        XCTAssertEqual(output.count, plaintext.count + 4)

        var altered = plaintext
        altered[0] ^= 0x01
        let alteredOut = try XiaomiCrypto.aes128CCMEncrypt(key: key, nonce: nonce, plaintext: altered)
        XCTAssertNotEqual(alteredOut.suffix(4), output.suffix(4))
    }

    func testConstantTimeEqual() {
        XCTAssertTrue(XiaomiCrypto.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 3])))
        XCTAssertFalse(XiaomiCrypto.constantTimeEqual(Data([1, 2, 3]), Data([1, 2, 4])))
        XCTAssertFalse(XiaomiCrypto.constantTimeEqual(Data([1, 2]), Data([1, 2, 3])))
    }
}

extension Data {
    init(hex: String) {
        let clean = hex.filter { !$0.isWhitespace }
        var bytes = [UInt8]()
        bytes.reserveCapacity(clean.count / 2)
        var index = clean.startIndex
        while index < clean.endIndex {
            let next = clean.index(index, offsetBy: 2)
            let pair = clean[index..<next]
            bytes.append(UInt8(pair, radix: 16)!)
            index = next
        }
        self.init(bytes)
    }

    func hexString() -> String {
        map { String(format: "%02x", $0) }.joined()
    }
}
