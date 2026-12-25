import CryptoKit
import Foundation

/// Funzioni di checksum usate dal protocollo MASS per verificare l'integrita' della watchface.
/// Fonti:
/// - Gadgetbridge: XiaomiDataUploadService.java (MD5 + CRC32)
/// - Facet: MiBand.java (righe 370-385)
/// - AstroBox-NG-Module-Core: src/device/xiaomi/packet/mass.rs (righe 74-109)
public enum Checksums {
    private static let crc32Table: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var c = UInt32(index)
            for _ in 0..<8 {
                if (c & 1) != 0 {
                    c = (c >> 1) ^ 0xEDB8_8320
                } else {
                    c >>= 1
                }
            }
            return c
        }
    }()

    /// MD5 (16 byte) richiesto da `MASS PREPARE` e dall'header MASS.
    public static func md5(_ data: Data) -> Data {
        Data(Insecure.MD5.hash(data: data))
    }

    /// CRC-32 IEEE 802.3 (polinomio riflesso `0xEDB88320`, init `0xFFFFFFFF`, xorout `0xFFFFFFFF`).
    public static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            let tableIndex = Int((crc ^ UInt32(byte)) & 0xFF)
            crc = (crc >> 8) ^ crc32Table[tableIndex]
        }
        return crc ^ 0xFFFF_FFFF
    }
}
