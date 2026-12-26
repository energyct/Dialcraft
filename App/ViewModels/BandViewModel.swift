import BandKit
import Combine
import CoreBluetooth
import Foundation
import UIKit

@MainActor
final class BandViewModel: ObservableObject {
    let bluetooth = CoreBluetoothManager()
    private let keychain = KeychainStore()
    private let designLibrary = DesignLibraryStore()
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

    // Gestione e upload watchface
    @Published private(set) var selectedWatchfaceName: String?
    @Published private(set) var selectedWatchfaceInfo: WatchfaceFileInfo?
    private var selectedWatchfaceData: Data?
    @Published private(set) var installedWatchfaces: [InstalledWatchface] = []
    @Published private(set) var uploadProgress: WatchfaceUploadProgress?

    // Libreria locale design (solo template grafici non sensibili)
    @Published private(set) var savedDesigns: [SavedWatchfaceDesign] = []
    @Published private(set) var libraryWarning: String?

    // Stato condiviso dell'editor (per aprire design e preset direttamente dalla Home)
    @Published var editorDesign: WatchfaceDesign = .oceanDigital
    @Published var editorPhoto: UIImage?

    init() {
        Self.cleanupTemporaryExports()
        hasSavedAuthKey = keychain.hasAuthKey()
        do {
            savedDesigns = try designLibrary.loadAll()
        } catch {
            savedDesigns = []
            libraryWarning = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Design library load failed: \(error.localizedDescription)"))
        }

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
        switch sessionPhase {
        case .authenticated, .preparingWatchface, .uploadingWatchface, .verifyingWatchface, .activatingWatchface:
            return true
        default:
            return false
        }
    }

    func refreshDevices() {
        statusBanner = nil
        bluetooth.refreshDevices()
    }

    func clearAuthKeyDraft() {
        authKeyInput = ""
    }

    func saveAuthKey() {
        let parsed: Data
        switch XiaomiCrypto.validateAuthKey(hex: authKeyInput) {
        case .success(let data):
            parsed = data
        case .failure(let validationError):
            statusBanner = validationError.localizedDescription
            return
        }
        do {
            try keychain.saveAuthKey(parsed)
            authKeyInput = ""
            hasSavedAuthKey = true
            statusBanner = String(localized: "Auth Key saved in iOS Keychain.")
            appendLog(SanitizedLogEntry(message: "Auth Key updated in Keychain (content not logged)"))
        } catch {
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Keychain save failed: \(error.localizedDescription)"))
        }
    }

    func deleteAuthKey() {
        do {
            try keychain.deleteAuthKey()
            authKeyInput = ""
            hasSavedAuthKey = false
            statusBanner = String(localized: "Auth Key removed from Keychain.")
            appendLog(SanitizedLogEntry(message: "Auth Key deleted from Keychain"))
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    func importDevicesFromMiFitness(url: URL) -> Result<[MiFitnessDeviceRecord], Error> {
        do {
            let records = try MiFitnessManifestReader.extractDevices(from: url)
            appendLog(SanitizedLogEntry(message: "Mi Fitness import found \(records.count) device(s) (key not logged)"))
            return .success(records)
        } catch {
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Mi Fitness import failed: \(error.localizedDescription)"))
            return .failure(error)
        }
    }

    func saveImportedAuthKey(_ record: MiFitnessDeviceRecord) {
        let parsed: Data
        switch XiaomiCrypto.validateAuthKey(hex: record.authKeyHex) {
        case .success(let data):
            parsed = data
        case .failure(let validationError):
            statusBanner = validationError.localizedDescription
            return
        }
        do {
            try keychain.saveAuthKey(parsed)
            authKeyInput = ""
            hasSavedAuthKey = true
            statusBanner = String(format: String(localized: "Auth Key imported for %@ and saved in iOS Keychain."), record.name)
            appendLog(SanitizedLogEntry(message: "Auth Key imported from Mi Fitness into Keychain (content not logged)"))
        } catch {
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Keychain save failed: \(error.localizedDescription)"))
        }
    }

    // MARK: - Libreria Design (solo grafica non sensibile)

    var activeBandWatchfaceName: String? {
        guard let active = installedWatchfaces.first(where: \.isCurrent) else { return nil }
        return active.name.isEmpty ? active.id : active.name
    }

    func openInEditor(design: WatchfaceDesign, photo: UIImage? = nil) {
        editorDesign = design
        editorPhoto = photo
    }

    func openSavedDesignInEditor(_ saved: SavedWatchfaceDesign) {
        editorDesign = saved.design
        editorPhoto = loadPhotoForDesign(saved)
    }

    func compileAndInstallSavedDesign(_ saved: SavedWatchfaceDesign) {
        guard !isBusy else { return }
        do {
            let photo = loadPhotoForDesign(saved)
            let artifact = try WatchfaceRenderer.compile(design: saved.design, photo: photo)
            installCompiledWatchface(artifact)
        } catch {
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Compilazione design fallita: \(error.localizedDescription)"))
        }
    }

    func saveDesignToLibrary(design: WatchfaceDesign, photo: UIImage?) {
        do {
            savedDesigns = try designLibrary.save(design: design, photo: photo)
            libraryWarning = nil
            statusBanner = String(format: String(localized: "Design \"%@\" saved on device."), design.title)
        } catch {
            libraryWarning = error.localizedDescription
            statusBanner = error.localizedDescription
        }
    }

    func loadPhotoForDesign(_ saved: SavedWatchfaceDesign) -> UIImage? {
        designLibrary.loadPhoto(filename: saved.photoFilename)
    }

    func deleteSavedDesign(id: UUID) {
        do {
            savedDesigns = try designLibrary.delete(id: id)
            libraryWarning = nil
            statusBanner = String(localized: "Design deleted.")
        } catch {
            libraryWarning = error.localizedDescription
            statusBanner = error.localizedDescription
        }
    }

    func clearAllLocalDesigns() {
        do {
            try designLibrary.deleteAll()
            savedDesigns = []
            libraryWarning = nil
            statusBanner = String(localized: "All local designs have been deleted.")
        } catch {
            statusBanner = error.localizedDescription
        }
    }

    // MARK: - Connessione & Sessione BLE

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
                    statusBanner = String(localized: "Found BLE V2 characteristics (005E/005F) under FE95.")
                } else {
                    statusBanner = String(localized: "Connected: check discovered UUIDs in Settings → Diagnostics.")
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
                    statusBanner = String(localized: "Configure your Auth Key in Settings first.")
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
                statusBanner = String(localized: "Connected and authenticated!")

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
                statusBanner = String(localized: "Battery updated.")
            } catch {
                statusBanner = error.localizedDescription
            }
        }
    }

    // MARK: - Gestione & Installazione Watchface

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
                statusBanner = String(format: String(localized: "Watchface ready: %@ (ID %@)."), info.title, info.id)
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
        statusBanner = String(format: String(localized: "Watchface compiled: %@ (ID %@, %.1f KB)."), artifact.info.title, artifact.info.id, kb)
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
                statusBanner = String(localized: "Watchface installed and active on band!")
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
                statusBanner = String(format: String(localized: "Watchface list updated (%d)."), installedWatchfaces.count)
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
                statusBanner = ok ? String(localized: "Watchface activated.") : String(localized: "The band did not confirm activation.")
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
                statusBanner = ok ? String(localized: "Watchface removed.") : String(localized: "The band did not confirm removal.")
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
        statusBanner = String(localized: "Disconnected.")
    }

    /// Report sanitizzato: NON include mai Auth Key, seriale del dispositivo o dati personali.
    func copyDiagnosticReport() {
        var lines: [String] = []
        lines.append("=== Dialcraft Diagnostica ===")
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
        statusBanner = String(localized: "Sanitized diagnostic report copied (no key or serial included).")
    }

    private func appendLog(_ entry: SanitizedLogEntry) {
        logs.append(entry)
        if logs.count > 250 {
            logs.removeFirst(logs.count - 250)
        }
    }

    private static func cleanupTemporaryExports() {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory
        guard let urls = try? fm.contentsOfDirectory(at: temp, includingPropertiesForKeys: nil) else { return }
        for url in urls where url.lastPathComponent.hasPrefix("band11_") && url.pathExtension == "bin" {
            try? fm.removeItem(at: url)
        }
    }
}
