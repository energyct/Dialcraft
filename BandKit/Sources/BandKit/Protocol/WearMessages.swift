import Foundation

/// Tipi pacchetto WearPacket usati in Fase 1.
/// Nota: nessun ID di firmware/OTA (es. PREPARE_OTA = 5) e' incluso intenzionalmente.
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear.proto
public enum WearPacketType: UInt64, Sendable {
    case account = 1
    case system = 2
}

/// ID comandi Account per la sola autenticazione con auth key gia' presente.
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear_account.proto
public enum AccountCommandID: UInt64, Sendable {
    case authVerify = 26
    case authConfirm = 27
}

/// ID comandi System di sola lettura usati in Fase 1.
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear_system.proto
public enum SystemCommandID: UInt64, Sendable {
    case getDeviceStatus = 1
    case getDeviceInfo = 2
}

/// Tipo dispositivo companion in `CompanionDevice.device_type`.
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear_account.proto (`CompanionDevice.DeviceType`).
public enum CompanionDeviceType: UInt64, CaseIterable, Identifiable, Sendable {
    case ios = 1
    case android = 0

    public var id: UInt64 { rawValue }

    public var displayName: String {
        switch self {
        case .ios: return "iOS"
        case .android: return "Android"
        }
    }
}

public enum ChargeStatus: UInt64, Equatable, Sendable {
    case unknown = 0
    case charging = 1
    case notCharging = 2
    case full = 3

    public var displayName: String {
        switch self {
        case .unknown: return "Sconosciuto"
        case .charging: return "In carica"
        case .notCharging: return "Non in carica"
        case .full: return "Carica completa"
        }
    }
}

public struct DeviceBattery: Equatable, Sendable {
    public let capacity: Int
    public let chargeStatus: ChargeStatus

    public init(capacity: Int, chargeStatus: ChargeStatus) {
        self.capacity = capacity
        self.chargeStatus = chargeStatus
    }
}

public struct DeviceInfo: Equatable, Sendable {
    public let model: String
    public let firmwareVersion: String
    public let serialNumber: String
    public let productDevice: String

    public init(model: String, firmwareVersion: String, serialNumber: String, productDevice: String) {
        self.model = model
        self.firmwareVersion = firmwareVersion
        self.serialNumber = serialNumber
        self.productDevice = productDevice
    }
}

public struct WearPacketEnvelope: Equatable, Sendable {
    public let type: UInt64
    public let id: UInt64
    public let account: Data?
    public let system: Data?
    public let errorCode: UInt64?

    public init(type: UInt64, id: UInt64, account: Data?, system: Data?, errorCode: UInt64?) {
        self.type = type
        self.id = id
        self.account = account
        self.system = system
        self.errorCode = errorCode
    }
}

public enum WearMessageError: Error, Equatable, Sendable {
    case missingRequiredField(String)
    case accountError(UInt64)
    case packetError(UInt64)
}

/// Builder e parser per i messaggi WearPacket di Fase 1.
/// Fonti:
/// - AstroBox-NG-Module-Pb/protos/xiaomi/wear.proto
/// - AstroBox-NG-Module-Pb/protos/xiaomi/wear_account.proto
/// - AstroBox-NG-Module-Pb/protos/xiaomi/wear_system.proto
/// - AstroBox-NG-Module-Core/src/device/xiaomi/components/auth.rs
public enum WearMessages {
    /// Costruisce `type=1 (ACCOUNT), id=26 (AUTH_VERIFY)` -> `account(3).auth_app_verify(30)`.
    public static func buildAuthAppVerify(appRandom: Data, appDeviceID: String?) -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.account.rawValue)
        encoder.addVarint(field: 2, value: AccountCommandID.authVerify.rawValue)
        encoder.addMessage(field: 3) { account in
            account.addMessage(field: 30) { verify in
                verify.addBytes(field: 1, value: appRandom)
                if let appDeviceID, !appDeviceID.isEmpty {
                    verify.addString(field: 2, value: appDeviceID)
                }
            }
        }
        return encoder.encodedData()
    }

    /// Costruisce `CompanionDevice` (field 1=device_type, 3=device_name, 4=app_capability).
    /// Fonte: AstroBox-NG-Module-Core/src/device/xiaomi/components/auth.rs (righe 390-402).
    public static func encodeCompanionDevice(
        type: CompanionDeviceType,
        deviceName: String,
        appCapability: UInt32 = 0xFFFF_FFFF
    ) -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: type.rawValue)
        encoder.addString(field: 3, value: deviceName)
        encoder.addVarint(field: 4, value: UInt64(appCapability))
        return encoder.encodedData()
    }

    /// Costruisce `type=1 (ACCOUNT), id=27 (AUTH_CONFIRM)` -> `account(3).auth_app_confirm(32)`.
    public static func buildAuthAppConfirm(appSign: Data, encryptedCompanionDevice: Data) -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.account.rawValue)
        encoder.addVarint(field: 2, value: AccountCommandID.authConfirm.rawValue)
        encoder.addMessage(field: 3) { account in
            account.addMessage(field: 32) { confirm in
                confirm.addBytes(field: 1, value: appSign)
                confirm.addBytes(field: 2, value: encryptedCompanionDevice)
            }
        }
        return encoder.encodedData()
    }

    /// Costruisce `type=2 (SYSTEM), id=1 (GET_DEVICE_STATUS)`.
    public static func buildGetDeviceStatus() -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.system.rawValue)
        encoder.addVarint(field: 2, value: SystemCommandID.getDeviceStatus.rawValue)
        return encoder.encodedData()
    }

    /// Costruisce `type=2 (SYSTEM), id=2 (GET_DEVICE_INFO)`.
    public static func buildGetDeviceInfo() -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.system.rawValue)
        encoder.addVarint(field: 2, value: SystemCommandID.getDeviceInfo.rawValue)
        return encoder.encodedData()
    }

    public static func parseWearPacket(_ data: Data) throws -> WearPacketEnvelope {
        let decoder = try ProtoDecoder(data)
        guard let type = decoder.varint(field: 1) else {
            throw WearMessageError.missingRequiredField("WearPacket.type")
        }
        guard let id = decoder.varint(field: 2) else {
            throw WearMessageError.missingRequiredField("WearPacket.id")
        }
        return WearPacketEnvelope(
            type: type,
            id: id,
            account: decoder.bytes(field: 3),
            system: decoder.bytes(field: 4),
            errorCode: decoder.varint(field: 100)
        )
    }

    /// Estrae `(deviceRandom, deviceSign)` da `Account.auth_device_verify` (field 31).
    public static func parseAuthDeviceVerify(accountData: Data) throws -> (deviceRandom: Data, deviceSign: Data) {
        let account = try ProtoDecoder(accountData)
        if let err = account.varint(field: 3) {
            throw WearMessageError.accountError(err)
        }
        guard let verify = try account.submessage(field: 31) else {
            throw WearMessageError.missingRequiredField("Account.auth_device_verify")
        }
        guard let random = verify.bytes(field: 1) else {
            throw WearMessageError.missingRequiredField("Auth.DeviceVerify.device_random")
        }
        guard let sign = verify.bytes(field: 2) else {
            throw WearMessageError.missingRequiredField("Auth.DeviceVerify.device_sign")
        }
        return (random, sign)
    }

    /// Estrae `confirm_result` da `Account.auth_device_confirm` (field 33).
    public static func parseAuthDeviceConfirm(accountData: Data) throws -> Bool {
        let account = try ProtoDecoder(accountData)
        if let err = account.varint(field: 3) {
            throw WearMessageError.accountError(err)
        }
        guard let confirm = try account.submessage(field: 33) else {
            throw WearMessageError.missingRequiredField("Account.auth_device_confirm")
        }
        guard let accepted = confirm.bool(field: 1) else {
            throw WearMessageError.missingRequiredField("Auth.DeviceConfirm.confirm_result")
        }
        return accepted
    }

    /// Estrae batteria da `System.device_status` (field 2 -> battery field 1).
    public static func parseDeviceStatus(systemData: Data) throws -> DeviceBattery {
        let system = try ProtoDecoder(systemData)
        guard let status = try system.submessage(field: 2),
              let battery = try status.submessage(field: 1),
              let capacity = battery.varint(field: 1) else {
            throw WearMessageError.missingRequiredField("DeviceStatus.battery.capacity")
        }
        let chargeRaw = battery.varint(field: 2) ?? 0
        let chargeStatus = ChargeStatus(rawValue: chargeRaw) ?? .unknown
        return DeviceBattery(capacity: Int(capacity), chargeStatus: chargeStatus)
    }

    /// Estrae info dispositivo da `System.device_info` (field 3).
    public static func parseDeviceInfo(systemData: Data) throws -> DeviceInfo {
        let system = try ProtoDecoder(systemData)
        guard let info = try system.submessage(field: 3) else {
            throw WearMessageError.missingRequiredField("System.device_info")
        }
        return DeviceInfo(
            model: (try info.string(field: 4)) ?? "",
            firmwareVersion: (try info.string(field: 2)) ?? "",
            serialNumber: (try info.string(field: 1)) ?? "",
            productDevice: (try info.string(field: 5)) ?? ""
        )
    }
}
