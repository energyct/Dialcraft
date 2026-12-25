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
        case .idle: return "Inattivo"
        case .startingL1: return "Avvio sessione L1..."
        case .authenticating: return "Autenticazione..."
        case .authenticated: return "Autenticato"
        case .readingStatus: return "Lettura info e batteria..."
        case .preparingWatchface: return "Preparazione installazione..."
        case .uploadingWatchface(let percent): return "Trasferimento watchface (\(percent)%)..."
        case .verifyingWatchface: return "Verifica sul Band..."
        case .activatingWatchface: return "Attivazione quadrante..."
        case .failed(let message): return "Errore: \(message)"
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
            return "Auth Key non valida: servono esattamente 32 cifre esadecimali (16 byte)."
        case .disconnected:
            return "Connessione BLE interrotta."
        case .timeout(let step):
            return "Timeout durante: \(step). Chiudi forzatamente Mi Fitness e riprova."
        case .wrongAuthKey:
            return "Auth Key non accettata dal Band. Verifica di aver inserito la chiave corretta per questo dispositivo."
        case .authRejected(let reason):
            return "Autenticazione rifiutata dal Band: \(reason)."
        case .protocolError(let detail):
            return "Errore protocollo: \(detail)."
        case .notAuthenticated:
            return "Sessione non autenticata."
        case .alreadyInProgress:
            return "Operazione gia' in corso."
        case .prepareRejected(let status, let raw):
            return "Installazione rifiutata dal Band: \(status.displayName) (codice \(raw))."
        case .installFailed(let code, let raw):
            return "Esito installazione negativo: \(code.displayName) (codice \(raw))."
        case .watchfaceFileInvalid(let reason):
            return reason
        }
    }
}

public struct SanitizedLogEntry: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), message: String) {
        self.id = id
        self.timestamp = timestamp
        self.message = message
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
