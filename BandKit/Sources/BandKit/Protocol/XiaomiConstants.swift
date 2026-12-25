import Foundation

/// Costanti di protocollo Xiaomi Vela (BLE V2) verificate esclusivamente su sorgenti open source.
/// Nessun comando firmware/OTA e' presente intenzionalmente in questo modulo.
public enum XiaomiConstants {
    // Fonti:
    // - Gadgetbridge: app/src/main/java/nodomain/freeyourgadget/gadgetbridge/service/devices/xiaomi/XiaomiUuids.java
    // - AstroBox-NG-Module-Bluetooth: src/stdimp.rs (righe 33-35, 379, 505, 517-522, 920-942)
    public static let xiaomiServiceShortUUID = "FE95"
    public static let xiaomiServiceUUID = "0000FE95-0000-1000-8000-00805F9B34FB"

    public static let bleV2RxKeyword = "005E"
    public static let bleV2RxUUID = "0000005E-0000-1000-8000-00805F9B34FB"

    public static let bleV2TxKeyword = "005F"
    public static let bleV2TxUUID = "0000005F-0000-1000-8000-00805F9B34FB"

    /// Caratteristica letta una volta dopo aver abilitato le notifiche su 005E
    /// per far completare a iOS il popup di pairing BLE prima del traffico L1.
    /// Nota: i 128 bit completi di "0050" non sono hardcoded in AstroBox (match per sottostringa).
    /// Fonte: AstroBox-NG-Module-Bluetooth/src/stdimp.rs (righe 33, 521-522, 920-942).
    public static let bleV2ServiceProbeKeyword = "0050"

    // Framing L1 (SAR) V2:
    // - Gadgetbridge: XiaomiSppPacketV2.java
    // - Facet: app/src/main/java/com/facet/band/link/MiBand.java
    // - AstroBox-NG-Module-Core: src/device/xiaomi/packet/v2/layer1.rs
    public static let l1Magic: UInt16 = 0xA5A5
    public static let l1HeaderLength = 8
    public static let l1DefaultMPS: UInt16 = 64512
    public static let l1ProtocolVersion: (UInt8, UInt8, UInt8) = (1, 0, 0)

    // Parametri display Smart Band 11 standard (riferimento per fasi successive).
    // Fonti:
    // - Gadgetbridge: MiBand11Coordinator.java -> MiBand10Coordinator.java (getScreenSize = 212 x 520)
    // - vela-band-facekit: docs/FORMAT_5AA53412.md (212 x 520, R = 106 px)
    public static let band11Width = 212
    public static let band11Height = 520
    public static let band11CornerRadius = 106

    /// Verifica se un UUID (16 bit o 128 bit) contiene la parola chiave esadecimale indicata,
    /// ignorando i trattini e il maiuscolo/minuscolo (come `uuid_contains` in AstroBox stdimp.rs:286).
    public static func uuidMatchesKeyword(_ uuidString: String, keyword: String) -> Bool {
        let normalizedUUID = uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let normalizedKeyword = keyword.replacingOccurrences(of: "-", with: "").lowercased()
        return normalizedUUID.contains(normalizedKeyword)
    }
}
