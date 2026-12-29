import Foundation

/// Tipi pacchetto WearPacket usati in Fase 1 e Fase 2.
/// Nota: nessun ID di firmware/OTA (es. PREPARE_OTA = 5) e' incluso intenzionalmente.
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear.proto
public enum WearPacketType: UInt64, Sendable {
    case account = 1
    case system = 2
    case watchFace = 4
    case mass = 22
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

/// ID comandi WatchFace per lista, cambio, rimozione e installazione.
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear_watch_face.proto
public enum WatchFaceCommandID: UInt64, Sendable {
    case getInstalledList = 0
    case setWatchFace = 1
    case removeWatchFace = 2
    case prepareInstall = 4
    case reportInstallResult = 5
}

/// ID comandi MASS.
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear_mass.proto
public enum MassCommandID: UInt64, Sendable {
    case prepare = 0
}

/// Stati restituiti da `PREPARE_INSTALL_WATCH_FACE` e `MASS PREPARE`.
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear_common.proto (`PrepareStatus`).
public enum PrepareStatus: UInt64, Equatable, Sendable {
    case ready = 0
    case busy = 1
    case duplicated = 2
    case lowStorage = 3
    case lowBattery = 4
    case downgrade = 5
    case opNotSupport = 6
    case exceedQuantityLimit = 7
    case networkError = 8
    case failed = 255

    public var displayName: String {
        switch self {
        case .ready: return BandKitL10n.string("Ready")
        case .busy: return BandKitL10n.string("Band is busy")
        case .duplicated: return BandKitL10n.string("Watchface already installed")
        case .lowStorage: return BandKitL10n.string("Insufficient storage")
        case .lowBattery: return BandKitL10n.string("Battery too low")
        case .downgrade: return BandKitL10n.string("Version older than installed")
        case .opNotSupport: return BandKitL10n.string("Operation not supported")
        case .exceedQuantityLimit: return BandKitL10n.string("Maximum watchface count reached")
        case .networkError: return BandKitL10n.string("Device network error")
        case .failed: return BandKitL10n.string("Operation rejected")
        }
    }
}

/// Esito finale inviato dal Band su `REPORT_INSTALL_RESULT` (`type=4, id=5`).
/// Fonte: AstroBox-NG-Module-Pb/protos/xiaomi/wear_watch_face.proto (`InstallResult.Code`).
public enum InstallResultCode: UInt64, Equatable, Sendable {
    case verifyFailed = 0
    case installFailed = 1
    case installSuccess = 2
    case installUsed = 3

    public var displayName: String {
        switch self {
        case .verifyFailed: return BandKitL10n.string("Verification failed (signature/integrity)")
        case .installFailed: return BandKitL10n.string("Installation failed on the band")
        case .installSuccess: return BandKitL10n.string("Installed successfully")
        case .installUsed: return BandKitL10n.string("Installed and activated")
        }
    }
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
        case .unknown: return BandKitL10n.string("Unknown")
        case .charging: return BandKitL10n.string("Charging")
        case .notCharging: return BandKitL10n.string("Not charging")
        case .full: return BandKitL10n.string("Fully charged")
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

public struct InstalledWatchface: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let isCurrent: Bool
    public let canRemove: Bool
    public let versionCode: UInt64

    public init(id: String, name: String, isCurrent: Bool, canRemove: Bool, versionCode: UInt64) {
        self.id = id
        self.name = name
        self.isCurrent = isCurrent
        self.canRemove = canRemove
        self.versionCode = versionCode
    }
}

public struct WatchfacePrepareAck: Equatable, Sendable {
    public let status: PrepareStatus
    public let rawStatus: UInt64
    public let expectedSliceLength: UInt32?

    public init(status: PrepareStatus, rawStatus: UInt64, expectedSliceLength: UInt32?) {
        self.status = status
        self.rawStatus = rawStatus
        self.expectedSliceLength = expectedSliceLength
    }
}

public struct MassPrepareAck: Equatable, Sendable {
    public let status: PrepareStatus
    public let rawStatus: UInt64
    public let remainedDataLength: UInt32
    public let expectedSliceLength: UInt32?

    public init(
        status: PrepareStatus,
        rawStatus: UInt64,
        remainedDataLength: UInt32,
        expectedSliceLength: UInt32?
    ) {
        self.status = status
        self.rawStatus = rawStatus
        self.remainedDataLength = remainedDataLength
        self.expectedSliceLength = expectedSliceLength
    }
}

public struct WatchfaceInstallResult: Equatable, Sendable {
    public let id: String
    public let code: InstallResultCode
    public let rawCode: UInt64

    public init(id: String, code: InstallResultCode, rawCode: UInt64) {
        self.id = id
        self.code = code
        self.rawCode = rawCode
    }
}

public struct WearPacketEnvelope: Equatable, Sendable {
    public let type: UInt64
    public let id: UInt64
    public let account: Data?
    public let system: Data?
    public let watchFace: Data?
    public let mass: Data?
    public let errorCode: UInt64?

    public init(
        type: UInt64,
        id: UInt64,
        account: Data?,
        system: Data?,
        watchFace: Data? = nil,
        mass: Data? = nil,
        errorCode: UInt64?
    ) {
        self.type = type
        self.id = id
        self.account = account
        self.system = system
        self.watchFace = watchFace
        self.mass = mass
        self.errorCode = errorCode
    }
}

public enum WearMessageError: Error, Equatable, Sendable {
    case missingRequiredField(String)
    case accountError(UInt64)
    case packetError(UInt64)
}

/// Builder e parser per i messaggi WearPacket di Fase 1 e Fase 2.
/// Fonti:
/// - AstroBox-NG-Module-Pb/protos/xiaomi/wear.proto
/// - AstroBox-NG-Module-Pb/protos/xiaomi/wear_account.proto
/// - AstroBox-NG-Module-Pb/protos/xiaomi/wear_system.proto
/// - AstroBox-NG-Module-Pb/protos/xiaomi/wear_watch_face.proto
/// - AstroBox-NG-Module-Pb/protos/xiaomi/wear_mass.proto
public enum WearMessages {
    // MARK: - Auth Builders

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

    // MARK: - System Read-Only Builders

    public static func buildGetDeviceStatus() -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.system.rawValue)
        encoder.addVarint(field: 2, value: SystemCommandID.getDeviceStatus.rawValue)
        return encoder.encodedData()
    }

    public static func buildGetDeviceInfo() -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.system.rawValue)
        encoder.addVarint(field: 2, value: SystemCommandID.getDeviceInfo.rawValue)
        return encoder.encodedData()
    }

    // MARK: - Watchface & MASS Builders

    public static func buildGetWatchfaceList() -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.watchFace.rawValue)
        encoder.addVarint(field: 2, value: WatchFaceCommandID.getInstalledList.rawValue)
        return encoder.encodedData()
    }

    public static func buildSetWatchface(id: String) -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.watchFace.rawValue)
        encoder.addVarint(field: 2, value: WatchFaceCommandID.setWatchFace.rawValue)
        encoder.addMessage(field: 6) { watchface in
            watchface.addString(field: 2, value: id)
        }
        return encoder.encodedData()
    }

    public static func buildRemoveWatchface(id: String) -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.watchFace.rawValue)
        encoder.addVarint(field: 2, value: WatchFaceCommandID.removeWatchFace.rawValue)
        encoder.addMessage(field: 6) { watchface in
            watchface.addString(field: 2, value: id)
        }
        return encoder.encodedData()
    }

    public static func buildPrepareInstallWatchface(id: String, size: Int, versionCode: UInt64) -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.watchFace.rawValue)
        encoder.addVarint(field: 2, value: WatchFaceCommandID.prepareInstall.rawValue)
        encoder.addMessage(field: 6) { watchface in
            watchface.addMessage(field: 6) { info in
                info.addString(field: 1, value: id)
                info.addVarint(field: 2, value: UInt64(size))
                info.addVarint(field: 3, value: versionCode)
            }
        }
        return encoder.encodedData()
    }

    /// Costruisce `MASS PREPARE` (`type=22, id=0`) esclusivamente per `data_type = 16 (Watchface)`.
    public static func buildMassPrepareWatchface(md5: Data, fileLength: Int) -> Data {
        var encoder = ProtoEncoder()
        encoder.addVarint(field: 1, value: WearPacketType.mass.rawValue)
        encoder.addVarint(field: 2, value: MassCommandID.prepare.rawValue)
        encoder.addMessage(field: 24) { mass in
            mass.addMessage(field: 1) { req in
                req.addVarint(field: 1, value: UInt64(MassDataType.watchface.rawValue))
                req.addBytes(field: 2, value: md5)
                req.addVarint(field: 3, value: UInt64(fileLength))
            }
        }
        return encoder.encodedData()
    }

    // MARK: - Parsers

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
            watchFace: decoder.bytes(field: 6),
            mass: decoder.bytes(field: 24),
            errorCode: decoder.varint(field: 100)
        )
    }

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

    public static func parseDeviceStatus(systemData: Data) throws -> DeviceBattery {
        let system = try ProtoDecoder(systemData)
        guard let status = try system.submessage(field: 2),
              let battery = try status.submessage(field: 1),
              let capacity = battery.varint(field: 1) else {
            throw WearMessageError.missingRequiredField("DeviceStatus.battery.capacity")
        }
        let chargeRaw = battery.varint(field: 2) ?? 0
        let chargeStatus = ChargeStatus(rawValue: chargeRaw) ?? .unknown
        return DeviceBattery(capacity: Int(clamping: capacity), chargeStatus: chargeStatus)
    }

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

    public static func parseWatchfaceList(watchFaceData: Data) throws -> [InstalledWatchface] {
        let watchface = try ProtoDecoder(watchFaceData)
        guard let listContainer = try watchface.submessage(field: 1) else {
            return []
        }
        let items = try listContainer.submessages(field: 1)
        return try items.compactMap { item -> InstalledWatchface? in
            guard let id = try item.string(field: 1), !id.isEmpty else { return nil }
            let name = (try item.string(field: 2)) ?? id
            let isCurrent = item.bool(field: 3) ?? false
            let canRemove = item.bool(field: 4) ?? false
            let versionCode = item.varint(field: 5) ?? 0
            return InstalledWatchface(
                id: id,
                name: name,
                isCurrent: isCurrent,
                canRemove: canRemove,
                versionCode: versionCode
            )
        }
    }

    public static func parseWatchfaceSuccess(watchFaceData: Data) throws -> Bool {
        let watchface = try ProtoDecoder(watchFaceData)
        return watchface.bool(field: 4) ?? false
    }

    public static func parseWatchfacePrepareAck(watchFaceData: Data) throws -> WatchfacePrepareAck {
        let watchface = try ProtoDecoder(watchFaceData)
        if let reply = try watchface.submessage(field: 9) {
            let raw = reply.varint(field: 2) ?? 255
            let slice = reply.varint(field: 4).map { UInt32(clamping: $0) }
            return WatchfacePrepareAck(
                status: PrepareStatus(rawValue: raw) ?? .failed,
                rawStatus: raw,
                expectedSliceLength: slice
            )
        }
        if let raw = watchface.varint(field: 5) {
            return WatchfacePrepareAck(
                status: PrepareStatus(rawValue: raw) ?? .failed,
                rawStatus: raw,
                expectedSliceLength: nil
            )
        }
        throw WearMessageError.missingRequiredField("WatchFace.prepare_reply/prepare_status")
    }

    public static func parseWatchfaceInstallResult(watchFaceData: Data) throws -> WatchfaceInstallResult {
        let watchface = try ProtoDecoder(watchFaceData)
        guard let result = try watchface.submessage(field: 7) else {
            throw WearMessageError.missingRequiredField("WatchFace.install_result")
        }
        let id = (try result.string(field: 1)) ?? ""
        let raw = result.varint(field: 2) ?? 1
        let code = InstallResultCode(rawValue: raw) ?? .installFailed
        return WatchfaceInstallResult(id: id, code: code, rawCode: raw)
    }

    public static func parseMassPrepareAck(massData: Data) throws -> MassPrepareAck {
        let mass = try ProtoDecoder(massData)
        guard let response = try mass.submessage(field: 2) else {
            throw WearMessageError.missingRequiredField("Mass.prepare_response")
        }
        let raw = response.varint(field: 2) ?? 255
        let remained = response.varint(field: 4).map { UInt32(clamping: $0) } ?? 0
        let slice = response.varint(field: 5).map { UInt32(clamping: $0) }
        return MassPrepareAck(
            status: PrepareStatus(rawValue: raw) ?? .failed,
            rawStatus: raw,
            remainedDataLength: remained,
            expectedSliceLength: slice
        )
    }
}
