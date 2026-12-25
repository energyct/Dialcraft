import Foundation

/// CRC-16/ARC (polinomio riflesso 0xA001, init 0x0000, xorout 0x0000).
/// Fonti:
/// - Gadgetbridge: XiaomiSppPacketV2.java (`calculatePayloadChecksum`)
/// - Facet: app/src/main/java/com/facet/band/link/MiBand.java (righe 76-80)
/// - AstroBox-NG-Module-Core: src/device/xiaomi/packet/v2/layer1.rs (righe 88-100)
public enum CRC16ARC {
    public static func compute(_ data: Data) -> UInt16 {
        var crc: UInt16 = 0x0000
        for byte in data {
            crc ^= UInt16(byte)
            for _ in 0..<8 {
                if (crc & 0x0001) != 0 {
                    crc = (crc >> 1) ^ 0xA001
                } else {
                    crc >>= 1
                }
            }
        }
        return crc
    }
}
