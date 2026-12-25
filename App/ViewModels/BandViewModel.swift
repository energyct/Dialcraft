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
            // Svuota subito il campo di testo dopo il salvataggio nel Keychain.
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

    func disconnect() {
        session?.reset()
        bluetooth.disconnect()
        sessionPhase = .idle
        deviceInfo = nil
        battery = nil
        statusBanner = "Disconnesso."
    }

    func copyDiagnosticReport() {
        var lines: [String] = []
        lines.append("=== Band11Face Diagnostica Fase 1 ===")
        lines.append("Bluetooth state: \(bluetooth.bluetoothState.rawValue)")
        lines.append("Connesso: \(bluetooth.isConnected ? "si" : "no")")
        if let name = bluetooth.connectedDeviceName {
            lines.append("Dispositivo: \(name)")
        }
        lines.append("V2 005E/005F presenti: \(bluetooth.hasRequiredV2Characteristics ? "si" : "no")")
        lines.append("Auth Key in Keychain: \(hasSavedAuthKey ? "si" : "no")")
        lines.append("Companion type: \(companionType.displayName)")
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
        if logs.count > 200 {
            logs.removeFirst(logs.count - 200)
        }
    }
}
