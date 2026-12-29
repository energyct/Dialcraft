import Foundation

public enum SessionPhase: Equatable, Sendable {
    case idle
    case startingL1
    case authenticating
    case authenticated
    case readingStatus
    case preparingWatchface
    case uploadingWatchface(Int)
    case verifyingWatchface
    case activatingWatchface
    case failed(String)

    public var displayName: String {
        switch self {
        case .idle: return BandKitL10n.string("Idle")
        case .startingL1: return BandKitL10n.string("Starting L1 session...")
        case .authenticating: return BandKitL10n.string("Authenticating...")
        case .authenticated: return BandKitL10n.string("Authenticated")
        case .readingStatus: return BandKitL10n.string("Reading info & battery...")
        case .preparingWatchface: return BandKitL10n.string("Preparing installation...")
        case .uploadingWatchface(let percent): return BandKitL10n.format("Uploading watchface (%d%%)...", percent)
        case .verifyingWatchface: return BandKitL10n.string("Verifying on band...")
        case .activatingWatchface: return BandKitL10n.string("Activating watchface...")
        case .failed(let message): return BandKitL10n.format("Error: %@", message)
        }
    }
}

public struct WatchfaceUploadProgress: Equatable, Sendable {
    public let sentParts: Int
    public let totalParts: Int
    public let ackedParts: Int
    public let percent: Int

    public init(sentParts: Int, totalParts: Int, ackedParts: Int, percent: Int) {
        self.sentParts = sentParts
        self.totalParts = totalParts
        self.ackedParts = ackedParts
        self.percent = percent
    }
}

public enum SessionError: LocalizedError, Equatable, Sendable {
    case invalidAuthKey
    case disconnected
    case timeout(String)
    case wrongAuthKey
    case authRejected(String)
    case protocolError(String)
    case notAuthenticated
    case alreadyInProgress
    case prepareRejected(PrepareStatus, UInt64)
    case installFailed(InstallResultCode, UInt64)
    case watchfaceFileInvalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalidAuthKey:
            return BandKitL10n.string("Invalid Auth Key: exactly 32 hexadecimal characters (16 bytes) are required.")
        case .disconnected:
            return BandKitL10n.string("BLE connection interrupted.")
        case .timeout(let step):
            return BandKitL10n.format("Timeout during: %@. Force-close Mi Fitness and try again.", step)
        case .wrongAuthKey:
            return BandKitL10n.string("Auth Key rejected by the band. Verify you entered the right key for this device.")
        case .authRejected(let reason):
            return BandKitL10n.format("Authentication rejected by the band: %@.", reason)
        case .protocolError(let detail):
            return BandKitL10n.format("Protocol error: %@.", detail)
        case .notAuthenticated:
            return BandKitL10n.string("Session is not authenticated.")
        case .alreadyInProgress:
            return BandKitL10n.string("Another operation is already in progress.")
        case .prepareRejected(let status, let raw):
            return BandKitL10n.format("Installation rejected by the band: %@ (code %llu).", status.displayName, raw)
        case .installFailed(let code, let raw):
            return BandKitL10n.format("Installation failed: %@ (code %llu).", code.displayName, raw)
        case .watchfaceFileInvalid(let reason):
            return reason
        }
    }
}

public struct SanitizedLogEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let message: String

    private static let hexSecretRegex = try? NSRegularExpression(pattern: #"\b[0-9a-fA-F]{32,}\b"#)

    public init(id: UUID = UUID(), timestamp: Date = Date(), message: String) {
        self.id = id
        self.timestamp = timestamp
        self.message = Self.scrub(message)
    }

    private static func scrub(_ raw: String) -> String {
        guard let regex = hexSecretRegex else { return raw }
        let range = NSRange(raw.startIndex..., in: raw)
        return regex.stringByReplacingMatches(in: raw, range: range, withTemplate: "<redacted-hex>")
    }
}

/// Astrazione del trasporto BLE usata da `XiaomiSession` (implementata da CoreBluetooth su iOS
/// e da un simulatore in memoria nei test unitari).
@MainActor
public protocol BLETransport: AnyObject {
    var maxWriteLength: Int { get }
    var onReceiveBLEData: ((Data) -> Void)? { get set }
    func sendBLEChunks(_ chunks: [Data]) async throws
}
