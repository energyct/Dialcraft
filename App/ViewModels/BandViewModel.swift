import BandKit
import Combine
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
            guard let self else { return }
            self.appendLog(SanitizedLogEntry(message: "Disconnected: \(reason)"))
            self.session?.reset()
            self.sessionPhase = .idle
            self.deviceInfo = nil
            self.battery = nil
            self.installedWatchfaces = []
            self.uploadProgress = nil
            self.statusBanner = String(format: String(localized: "Band disconnected: %@"), reason)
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

    @discardableResult
    func saveAuthKey() -> Bool {
        let parsed: Data
        switch XiaomiCrypto.validateAuthKey(hex: authKeyInput) {
        case .success(let data):
            parsed = data
        case .failure(let validationError):
            statusBanner = validationError.localizedDescription
            return false
        }
        do {
            try keychain.saveAuthKey(parsed)
            authKeyInput = ""
            hasSavedAuthKey = true
            statusBanner = String(localized: "Auth Key saved in iOS Keychain.")
            appendLog(SanitizedLogEntry(message: "Auth Key updated in Keychain (content not logged)"))
            return true
        } catch {
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Keychain save failed: \(error.localizedDescription)"))
            return false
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
            appendLog(SanitizedLogEntry(message: "Keychain delete failed: \(error.localizedDescription)"))
        }
    }

    func importDevicesFromMiFitness(url: URL) async -> Result<[MiFitnessDeviceRecord], Error> {
        let outcome = await Task.detached(priority: .userInitiated) {
            Result { try MiFitnessManifestReader.extractDevices(from: url) }
        }.value
        switch outcome {
        case .success(let records):
            statusBanner = nil
            appendLog(SanitizedLogEntry(message: "Mi Fitness import found \(records.count) device(s) (key not logged)"))
            return .success(records)
        case .failure(let error):
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Mi Fitness import failed: \(error.localizedDescription)"))
            return .failure(error)
        }
    }

    @discardableResult
    func saveImportedAuthKey(_ record: MiFitnessDeviceRecord) -> Bool {
        let parsed: Data
        switch XiaomiCrypto.validateAuthKey(hex: record.authKeyHex) {
        case .success(let data):
            parsed = data
        case .failure(let validationError):
            statusBanner = validationError.localizedDescription
            return false
        }
        do {
            try keychain.saveAuthKey(parsed)
            authKeyInput = ""
            hasSavedAuthKey = true
            statusBanner = String(format: String(localized: "Auth Key imported for %@ and saved in iOS Keychain."), record.name)
            appendLog(SanitizedLogEntry(message: "Auth Key imported from Mi Fitness into Keychain (content not logged)"))
            return true
        } catch {
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Keychain save failed: \(error.localizedDescription)"))
            return false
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
            appendLog(SanitizedLogEntry(message: "Design compile failed: \(error.localizedDescription)"))
        }
    }

    @discardableResult
    func saveDesignToLibrary(design: WatchfaceDesign, photo: UIImage?) -> Bool {
        do {
            savedDesigns = try designLibrary.save(design: design, photo: photo)
            libraryWarning = nil
            statusBanner = String(format: String(localized: "Design \"%@\" saved on device."), design.title)
            return true
        } catch {
            libraryWarning = error.localizedDescription
            statusBanner = error.localizedDescription
            appendLog(SanitizedLogEntry(message: "Design save failed: \(error.localizedDescription)"))
            return false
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
            appendLog(SanitizedLogEntry(message: "Design delete failed: \(error.localizedDescription)"))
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
            appendLog(SanitizedLogEntry(message: "Clear all designs failed: \(error.localizedDescription)"))
        }
    }

    // MARK: - BLE Connection & Session

    func connectAndAuthenticate(device: DiscoveredDevice) {
        guard !isBusy else { return }
        isBusy = true
        statusBanner = nil
        deviceInfo = nil
        battery = nil
        installedWatchfaces = []
        uploadProgress = nil
        session?.reset()
        sessionPhase = .idle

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
                guard let activeSession = session else {
                    appendLog(SanitizedLogEntry(message: "Session unavailable during connect"))
                    return
                }
                let result = try await activeSession.start(
                    authKey: key,
                    companionType: companionType,
                    appDeviceID: trimmedID.isEmpty ? nil : trimmedID
                )
                deviceInfo = result.0
                battery = result.1
                sessionPhase = activeSession.phase
                statusBanner = String(localized: "Connected and authenticated!")

                do {
                    installedWatchfaces = try await activeSession.listWatchfaces()
                } catch {
                    appendLog(SanitizedLogEntry(message: "Initial watchface list fetch failed: \(error.localizedDescription)"))
                }
            } catch {
                if bluetooth.isConnected {
                    bluetooth.disconnect()
                }
                let isDisconnectRace = (error as? SessionError) == .disconnected && sessionPhase == .idle
                if !isDisconnectRace {
                    sessionPhase = .failed(error.localizedDescription)
                    statusBanner = error.localizedDescription
                }
                appendLog(SanitizedLogEntry(message: "Connect/Auth failed: \(error.localizedDescription)"))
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
                sessionPhase = activeSession.phase
                statusBanner = String(localized: "Battery updated.")
            } catch {
                sessionPhase = activeSession.phase
                statusBanner = error.localizedDescription
                appendLog(SanitizedLogEntry(message: "Battery refresh failed: \(error.localizedDescription)"))
            }
        }
    }

    // MARK: - Watchface Import & Management

    private static let maxWatchfaceFileBytes = 16 * 1024 * 1024

    func handleImportedWatchface(result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            statusBanner = String(format: String(localized: "File selection failed: %@"), error.localizedDescription)
            appendLog(SanitizedLogEntry(message: "File selection failed: \(error.localizedDescription)"))
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            do {
                let values = try url.resourceValues(forKeys: [.fileSizeKey])
                if let size = values.fileSize, size > Self.maxWatchfaceFileBytes {
                    throw SessionError.watchfaceFileInvalid(String(localized: "Selected file exceeds the 16 MB limit."))
                }
                let data = try Data(contentsOf: url)
                guard data.count <= Self.maxWatchfaceFileBytes else {
                    throw SessionError.watchfaceFileInvalid(String(localized: "Selected file exceeds the 16 MB limit."))
                }
                let info = try WatchfaceFileInfo.parse(data)
                selectedWatchfaceName = url.lastPathComponent
                selectedWatchfaceInfo = info
                selectedWatchfaceData = data
                uploadProgress = nil
                statusBanner = String(format: String(localized: "Watchface ready: %@ (ID %@)."), info.title, info.id)
                appendLog(SanitizedLogEntry(message: "Selected watchface file: id=\(info.id), size=\(info.fileSize) B, ver=\(info.versionCode)"))
            } catch {
                selectedWatchfaceName = nil
                selectedWatchfaceInfo = nil
                selectedWatchfaceData = nil
                statusBanner = error.localizedDescription
                appendLog(SanitizedLogEntry(message: "Invalid watchface file: \(error.localizedDescription)"))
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
        appendLog(SanitizedLogEntry(message: "Compiled editor watchface: id=\(artifact.info.id), size=\(artifact.info.fileSize) B"))
    }

    func installCompiledWatchface(_ artifact: CompiledWatchfaceArtifact) {
        recordCompiledWatchface(artifact)
        installSelectedWatchface()
    }

    func installSelectedWatchface() {
        guard !isBusy, let data = selectedWatchfaceData, let activeSession = session else {
            appendLog(SanitizedLogEntry(message: "Install ignored: busy or missing watchface/session"))
            return
        }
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
                let isDisconnectRace = (error as? SessionError) == .disconnected && sessionPhase == .idle
                if !isDisconnectRace {
                    sessionPhase = activeSession.phase
                    statusBanner = error.localizedDescription
                }
                uploadProgress = nil
                appendLog(SanitizedLogEntry(message: "Watchface install failed: \(error.localizedDescription)"))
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
                sessionPhase = activeSession.phase
                statusBanner = String(format: String(localized: "Watchface list updated (%d)."), installedWatchfaces.count)
            } catch {
                sessionPhase = activeSession.phase
                statusBanner = error.localizedDescription
                appendLog(SanitizedLogEntry(message: "Watchface list refresh failed: \(error.localizedDescription)"))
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
                sessionPhase = activeSession.phase
                statusBanner = ok ? String(localized: "Watchface activated.") : String(localized: "The band did not confirm activation.")
            } catch {
                sessionPhase = activeSession.phase
                statusBanner = error.localizedDescription
                appendLog(SanitizedLogEntry(message: "Watchface activation failed: \(error.localizedDescription)"))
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
                sessionPhase = activeSession.phase
                statusBanner = ok ? String(localized: "Watchface removed.") : String(localized: "The band did not confirm removal.")
            } catch {
                sessionPhase = activeSession.phase
                statusBanner = error.localizedDescription
                appendLog(SanitizedLogEntry(message: "Watchface removal failed: \(error.localizedDescription)"))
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

    /// Sanitized report: NEVER includes Auth Key, serial number, or user-custom device name/UUID.
    func copyDiagnosticReport() {
        var lines: [String] = []
        lines.append("=== Dialcraft Diagnostics ===")
        lines.append("Bluetooth state: \(bluetooth.bluetoothState.rawValue)")
        lines.append("Connected: \(bluetooth.isConnected ? "yes" : "no")")
        if let info = deviceInfo {
            lines.append("Model: \(info.model) / Firmware: \(info.firmwareVersion)")
        }
        lines.append("V2 005E/005F present: \(bluetooth.hasRequiredV2Characteristics ? "yes" : "no")")
        lines.append("Auth Key in Keychain: \(hasSavedAuthKey ? "yes" : "no")")
        lines.append("Companion type: \(companionType.displayName)")
        lines.append("Installed watchfaces: \(installedWatchfaces.count)")
        lines.append("")
        lines.append("--- GATT Services ---")
        if bluetooth.gattServices.isEmpty {
            lines.append("(none)")
        } else {
            for service in bluetooth.gattServices {
                lines.append("Service \(service.uuid)")
                for char in service.characteristics {
                    lines.append("  Char \(char.uuid) [\(char.properties.joined(separator: ", "))]")
                }
            }
        }
        lines.append("")
        lines.append("--- Sanitized Log ---")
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
        for url in urls {
            let name = url.lastPathComponent
            let isStaleExport = name.hasPrefix("band11_") && url.pathExtension == "bin"
            let isStaleImportDir = name.hasPrefix("dialcraft-mf-")
            if isStaleExport || isStaleImportDir {
                try? fm.removeItem(at: url)
            }
        }
    }
}
