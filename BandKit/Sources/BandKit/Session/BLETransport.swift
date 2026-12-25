import Foundation

public enum SessionPhase: Equatable, Sendable {
    case idle
    case startingL1
    case authenticating
    case authenticated
    case readingStatus
    case failed(String)

    public var displayName: String {
        switch self {
        case .idle: return "Inattivo"
        case .startingL1: return "Avvio sessione L1..."
        case .authenticating: return "Autenticazione..."
        case .authenticated: return "Autenticato"
        case .readingStatus: return "Lettura info e batteria..."
        case .failed(let message): return "Errore: \(message)"
        }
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
