import BandKit
import Combine
import CoreBluetooth
import Foundation
import UIKit

@MainActor
final class BandViewModel: ObservableObject {
    let bluetooth = CoreBluetoothManager()
    private let keychain = KeychainStore()
    private var session: XiaomiSession?
    private var cancellables = Set<AnyCancellable>()

    @Published var authKeyInput = ""
    @Published private(set) var hasSavedAuthKey = false
    @Published var companionType: CompanionDeviceType = .ios
    @Published var appDeviceIDInput = ""

    @Published private(set) var sessionPhase: SessionPhase = .idle
    @Published private(set) var deviceInfo: DeviceInfo?
    @Published private(set) var battery: DeviceBattery?
    @Published private(set) var isBusy = false
    @Published private(set) var statusBanner: String?
    @Published private(set) var logs: [SanitizedLogEntry] = []

    // Fase 2: gestione e upload watchface
    @Published private(set) var selectedWatchfaceName: String?
    @Published private(set) var selectedWatchfaceInfo: WatchfaceFileInfo?
    private var selectedWatchfaceData: Data?
    @Published private(set) var installedWatchfaces: [InstalledWatchface] = []
    @Published private(set) var uploadProgress: WatchfaceUploadProgress?

    init() {
        hasSavedAuthKey = keychain.hasAuthKey()
        bluetooth.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
        bluetooth.onLog = { [weak self] entry in
            self?.appendLog(entry)
        }
        bluetooth.onUnexpectedDisconnect = { [weak self] reason in
            self?.appendLog(SanitizedLogEntry(message: "Disconnessione: \(reason)"))
            self?.session?.reset()
            self?.sessionPhase = .idle
            self?.uploadProgress = nil
            self?.statusBanner = "Band disconnesso: \(reason)"
        }
        session = XiaomiSession(
            transport: bluetooth,
            onLog: { [weak self] entry in
                self?.appendLog(entry)
            }
        )
    }

    var systemConnectedDevices: [DiscoveredDevice] {
        bluetooth.discoveredDevices.filter(\.isSystemConnected)
    }

    var scannedDevices: [DiscoveredDevice] {
        bluetooth.discoveredDevices.filter { !$0.isSystemConnected }
    }

    var isAuthenticated: Bool {
        if case .authenticated = sessionPhase { return true }
        if case .preparingWatchface = sessionPhase { return true }
        if case .uploadingWatchface = sessionPhase { return true }
        if case .verifyingWatchface = sessionPhase { return true }
        if case .activatingWatchface = sessionPhase { return true }
        return false
    }

    func refreshDevices() {
        statusBanner = nil
        bluetooth.refreshDevices()
    }

    func saveAuthKey() {
        guard let parsed = XiaomiCrypto.parseAuthKey(hex: authKeyInput) else {
            statusBanner = SessionError.invalidAuthKey.localizedDescription
            return
        }
        do {
            try keychain.saveAuthKey(parsed)
            authKeyInput = ""
            hasSavedAuthKey = true
            statusBanner = "Auth Key salvata nel Keychain iOS."
            appendLog(SanitizedLogEntry(message: "Auth Key aggiornata nel Keychain (contenuto non registrato)"))
        } catch {
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Salvataggio Keychain fallito: \(error.localizedDescription)"))
        }
    }

    func deleteAuthKey() {
        do {
            try keychain.deleteAuthKey()
            hasSavedAuthKey = false
            statusBanner = "Auth Key rimossa dal Keychain."
            appendLog(SanitizedLogEntry(message: "Auth Key eliminata dal Keychain"))
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func inspectGATT(device: DiscoveredDevice) {
        guard !isBusy else { return }
        isBusy = true
        statusBanner = nil
        deviceInfo = nil
        battery = nil
        installedWatchfaces = []
        session?.reset()
        sessionPhase = .idle

        Task {
            defer { isBusy = false }
            do {
                try await bluetooth.connectAndInspect(deviceID: device.id)
                if bluetooth.hasRequiredV2Characteristics {
                    statusBanner = "Trovate caratteristiche BLE V2 (005E/005F) sotto FE95."
                } else {
                    statusBanner = "Connesso: verifica gli UUID scoperti nella sezione Diagnostica."
                }
            } catch {
                statusBanner = error.localizedDescription
                appendLog(SanitizedLogEntry(message: "Errore ispezione GATT: \(error.localizedDescription)"))
            }
        }
    }

    func connectAndAuthenticate(device: DiscoveredDevice) {
        guard !isBusy else { return }
        isBusy = true
        statusBanner = nil
        deviceInfo = nil
        battery = nil
        installedWatchfaces = []
        uploadProgress = nil

        Task {
            defer { isBusy = false }
            do {
                guard let key = try keychain.loadAuthKey() else {
                    statusBanner = "Salva prima la Auth Key nel Keychain."
                    return
                }
                try await bluetooth.connectAndInspect(deviceID: device.id)
                try await bluetooth.prepareXiaomiV2Channel()

                sessionPhase = .authenticating
                let trimmedID = appDeviceIDInput.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let activeSession = session else { return }
                let result = try await activeSession.start(
                    authKey: key,
                    companionType: companionType,
                    appDeviceID: trimmedID.isEmpty ? nil : trimmedID
                )
                deviceInfo = result.0
                battery = result.1
                sessionPhase = activeSession.phase
                statusBanner = "Autenticazione riuscita e batteria letta."

                if let faces = try? await activeSession.listWatchfaces() {
                    installedWatchfaces = faces
                }
            } catch {
                sessionPhase = .failed(error.localizedDescription)
                statusBanner = error.localizedDescription
                appendLog(SanitizedLogEntry(message: "Connessione/Auth fallita: \(error.localizedDescription)"))
            }
        }
    }

    func refreshBattery() {
        guard !isBusy, let activeSession = session else { return }
        isBusy = true
        statusBanner = nil

        Task {
            defer { isBusy = false }
            do {
                battery = try await activeSession.refreshBattery()
                statusBanner = "Batteria aggiornata."
            } catch {
                statusBanner = error.localizedDescription
            }
        }
    }

    func handleImportedWatchface(result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            statusBanner = "Selezione file fallita: \(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let data = try Data(contentsOf: url)
                let info = try WatchfaceFileInfo.parse(data)
                selectedWatchfaceName = url.lastPathComponent
                selectedWatchfaceInfo = info
                selectedWatchfaceData = data
                uploadProgress = nil
                statusBanner = "Watchface pronta: \(info.title) (ID \(info.id))."
                appendLog(SanitizedLogEntry(message: "File selezionato: id=\(info.id), size=\(info.fileSize) B, ver=\(info.versionCode)"))
            } catch {
                selectedWatchfaceName = nil
                selectedWatchfaceInfo = nil
                selectedWatchfaceData = nil
                statusBanner = error.localizedDescription
                appendLog(SanitizedLogEntry(message: "File non valido: \(error.localizedDescription)"))
            }
        }
    }

    func recordCompiledWatchface(_ artifact: CompiledWatchfaceArtifact) {
        selectedWatchfaceName = "\(artifact.info.title) (Editor)"
        selectedWatchfaceInfo = artifact.info
        selectedWatchfaceData = artifact.data
        uploadProgress = nil
        let kb = Double(artifact.info.fileSize) / 1024.0
        statusBanner = String(format: "Watchface compilata: %@ (ID %@, %.1f KB).", artifact.info.title, artifact.info.id, kb)
        appendLog(SanitizedLogEntry(message: "Editor compilato: id=\(artifact.info.id), size=\(artifact.info.fileSize) B"))
    }

    func installCompiledWatchface(_ artifact: CompiledWatchfaceArtifact) {
        recordCompiledWatchface(artifact)
        installSelectedWatchface()
    }

    func installSelectedWatchface() {
        guard !isBusy, let data = selectedWatchfaceData, let activeSession = session else { return }
        isBusy = true
        statusBanner = nil
        uploadProgress = WatchfaceUploadProgress(sentParts: 0, totalParts: 0, ackedParts: 0, percent: 0)
        sessionPhase = .preparingWatchface

        Task {
            defer { isBusy = false }
            do {
                let updated = try await activeSession.installWatchface(fileData: data) { [weak self] progress in
                    self?.uploadProgress = progress
                    self?.sessionPhase = activeSession.phase
                }
                installedWatchfaces = updated
                sessionPhase = activeSession.phase
                uploadProgress = nil
                statusBanner = "Watchface installata e verificata sul Band!"
            } catch {
                sessionPhase = activeSession.phase
                uploadProgress = nil
                statusBanner = error.localizedDescription
            }
        }
    }

    func refreshWatchfaceList() {
        guard !isBusy, let activeSession = session else { return }
        isBusy = true
        statusBanner = nil
        Task {
            defer { isBusy = false }
            do {
                installedWatchfaces = try await activeSession.listWatchfaces()
                statusBanner = "Lista quadranti aggiornata (\(installedWatchfaces.count))."
            } catch {
                statusBanner = error.localizedDescription
            }
        }
    }

    func activateWatchface(id: String) {
        guard !isBusy, let activeSession = session else { return }
        isBusy = true
        statusBanner = nil
        Task {
            defer { isBusy = false }
            do {
                let ok = try await activeSession.setWatchface(id: id)
                installedWatchfaces = activeSession.lastInstalledWatchfaces
                statusBanner = ok ? "Quadrante attivato." : "Il Band non ha confermato l'attivazione."
            } catch {
                statusBanner = error.localizedDescription
            }
        }
    }

    func deleteWatchface(id: String) {
        guard !isBusy, let activeSession = session else { return }
        isBusy = true
        statusBanner = nil
        Task {
            defer { isBusy = false }
            do {
                let ok = try await activeSession.removeWatchface(id: id)
                installedWatchfaces = activeSession.lastInstalledWatchfaces
                statusBanner = ok ? "Quadrante rimosso." : "Il Band non ha confermato la rimozione."
            } catch {
                statusBanner = error.localizedDescription
            }
        }
    }

    func disconnect() {
        session?.reset()
        bluetooth.disconnect()
        sessionPhase = .idle
        deviceInfo = nil
        battery = nil
        installedWatchfaces = []
        uploadProgress = nil
        statusBanner = "Disconnesso."
    }

    func copyDiagnosticReport() {
        var lines: [String] = []
        lines.append("=== Band11Face Diagnostica ===")
        lines.append("Bluetooth state: \(bluetooth.bluetoothState.rawValue)")
        lines.append("Connesso: \(bluetooth.isConnected ? "si" : "no")")
        if let name = bluetooth.connectedDeviceName {
            lines.append("Dispositivo: \(name)")
        }
        if let info = deviceInfo {
            lines.append("Modello: \(info.model) / Firmware: \(info.firmwareVersion)")
        }
        lines.append("V2 005E/005F presenti: \(bluetooth.hasRequiredV2Characteristics ? "si" : "no")")
        lines.append("Auth Key in Keychain: \(hasSavedAuthKey ? "si" : "no")")
        lines.append("Companion type: \(companionType.displayName)")
        lines.append("Quadranti letti: \(installedWatchfaces.count)")
        lines.append("")
        lines.append("--- Servizi GATT ---")
        if bluetooth.gattServices.isEmpty {
            lines.append("(nessuno)")
        } else {
            for service in bluetooth.gattServices {
                lines.append("Service \(service.uuid)")
                for char in service.characteristics {
                    lines.append("  Char \(char.uuid) [\(char.properties.joined(separator: ", "))]")
                }
            }
        }
        lines.append("")
        lines.append("--- Log sanitizzato ---")
        let formatter = ISO8601DateFormatter()
        for entry in logs {
            lines.append("\(formatter.string(from: entry.timestamp)) \(entry.message)")
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        statusBanner = "Report diagnostico copiato negli appunti (nessuna chiave inclusa)."
    }

    private func appendLog(_ entry: SanitizedLogEntry) {
        logs.append(entry)
        if logs.count > 250 {
            logs.removeFirst(logs.count - 250)
        }
    }
}
