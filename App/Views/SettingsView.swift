import BandKit
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var viewModel: BandViewModel
    @State private var showDeleteKeyConfirm = false
    @State private var showDeleteDesignsConfirm = false
    @State private var showDiagnostics = false
    @State private var showLicensesSheet = false
    @State private var showAuthKeyGuide = false
    @State private var showMiFitnessImporter = false
    @State private var importedDevices: [MiFitnessDeviceRecord] = []
    @State private var showImportedPicker = false
    @State private var importFeedback: (isError: Bool, message: String)?
    @State private var isImportingMiFitness = false

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.4.1"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "9"
        return "\(short) (\(build))"
    }

    private var authKeyValidation: Result<Data, AuthKeyValidationError>? {
        let raw = viewModel.authKeyInput
        guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return XiaomiCrypto.validateAuthKey(hex: raw)
    }

    private var isAuthKeyReady: Bool {
        if case .success = authKeyValidation { return true }
        return false
    }

    var body: some View {
        Form {
            headerSection
            authKeySection
            privacySection
            localDataSection
            diagnosticsSection
            aboutSection
        }
        .navigationTitle("Settings")
        .onDisappear {
            viewModel.clearAuthKeyDraft()
        }
        .confirmationDialog("Remove Auth Key from Keychain?", isPresented: $showDeleteKeyConfirm, titleVisibility: .visible) {
            Button("Delete Auth Key", role: .destructive) {
                Haptics.warning()
                viewModel.deleteAuthKey()
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete all saved designs?", isPresented: $showDeleteDesignsConfirm, titleVisibility: .visible) {
            Button("Delete All", role: .destructive) {
                Haptics.warning()
                viewModel.clearAllLocalDesigns()
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(isPresented: $showLicensesSheet) {
            LicensesSheet()
        }
        .sheet(isPresented: $showAuthKeyGuide) {
            AuthKeyGuideSheet()
        }
        .sheet(isPresented: $showImportedPicker) {
            MiFitnessDevicePickerSheet(devices: importedDevices) { record in
                commitImportedDevice(record)
                importedDevices = []
                showImportedPicker = false
            }
        }
        .fileImporter(
            isPresented: $showMiFitnessImporter,
            allowedContentTypes: [.data, .item, .folder],
            allowsMultipleSelection: false
        ) { result in
            handleMiFitnessImport(result)
        }
    }

    private var headerSection: some View {
        Section {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Color(red: 0.03, green: 0.07, blue: 0.16), Color(red: 0.06, green: 0.15, blue: 0.29)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(width: 54, height: 54)
                    Capsule()
                        .stroke(Color.cyan.opacity(0.9), lineWidth: 2)
                        .frame(width: 22, height: 38)
                    Text("10")
                        .font(.system(size: 8, weight: .bold, design: .rounded))
                        .foregroundColor(.white)
                }
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dialcraft")
                        .font(.headline)
                    Text("Watchfaces for Band 11 · v\(appVersion)")
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                    StatusPill(text: "100% LOCAL · OFFLINE", color: SemanticTone.green.color, icon: "lock.fill")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var authKeySection: some View {
        Section("Auth Key (iOS Keychain only)") {
            HStack {
                Text("Key status")
                Spacer()
                StatusPill(
                    text: viewModel.hasSavedAuthKey ? "CONFIGURED" : "MISSING",
                    color: viewModel.hasSavedAuthKey ? SemanticTone.green.color : SemanticTone.orange.color,
                    icon: viewModel.hasSavedAuthKey ? "checkmark.shield.fill" : "exclamationmark.shield"
                )
            }

            SecureField("32 hex characters (with or without 0x)", text: $viewModel.authKeyInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)

            if let validation = authKeyValidation {
                let count = XiaomiCrypto.normalizedAuthKeyHexCount(viewModel.authKeyInput)
                HStack(alignment: .top, spacing: 6) {
                    switch validation {
                    case .success:
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(SemanticTone.green.color)
                            .accessibilityHidden(true)
                        Text("Valid 32-character Auth Key ready to save.")
                            .foregroundColor(SemanticTone.green.color)
                    case .failure(let err):
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(SemanticTone.red.color)
                            .accessibilityHidden(true)
                        Text(err.localizedDescription)
                            .foregroundColor(SemanticTone.red.color)
                    }
                    Spacer(minLength: 4)
                    Text("\(count)/32")
                        .font(.caption2.monospaced().bold())
                        .foregroundColor(count == 32 && isAuthKeyReady ? SemanticTone.green.color : .secondary)
                        .accessibilityLabel("\(count) of 32 hex characters")
                }
                .font(.caption)
            }

            HStack(spacing: 12) {
                Button("Save in Keychain") {
                    if viewModel.saveAuthKey() {
                        Haptics.success()
                        VoiceOverAnnouncer.announce(String(localized: "Auth Key saved in Keychain."))
                    } else {
                        Haptics.warning()
                        VoiceOverAnnouncer.announce(viewModel.statusBanner ?? String(localized: "Failed to save Auth Key in Keychain."))
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isAuthKeyReady)

                if viewModel.hasSavedAuthKey {
                    Button("Delete", role: .destructive) {
                        showDeleteKeyConfirm = true
                    }
                    .buttonStyle(.bordered)
                }
            }

            Button {
                importFeedback = nil
                showMiFitnessImporter = true
            } label: {
                HStack(spacing: 8) {
                    if isImportingMiFitness {
                        ProgressView()
                            .tint(.white)
                    }
                    Label("Import from Mi Fitness (no password)", systemImage: "square.and.arrow.down.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(isImportingMiFitness)

            if let feedback = importFeedback {
                Label(feedback.message, systemImage: feedback.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundColor(feedback.isError ? SemanticTone.red.color : SemanticTone.green.color)
            }

            Button {
                showAuthKeyGuide = true
            } label: {
                Label("How to get your Auth Key", systemImage: "questionmark.circle.fill")
                    .font(.subheadline.weight(.medium))
            }

            Text("The Auth Key identifies your Band 11 during local Bluetooth authentication. It is hardware-encrypted in the iOS Keychain (this device only, unlocked only) and never written to files, logs, or backups.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private func commitImportedDevice(_ record: MiFitnessDeviceRecord) {
        if viewModel.saveImportedAuthKey(record) {
            Haptics.success()
            let message = String(format: String(localized: "Auth Key imported for %@ and saved in iOS Keychain."), record.name)
            importFeedback = (isError: false, message: message)
            VoiceOverAnnouncer.announce(message)
        } else {
            Haptics.warning()
            let message = viewModel.statusBanner ?? String(localized: "Failed to save Auth Key in Keychain.")
            importFeedback = (isError: true, message: message)
            VoiceOverAnnouncer.announce(message)
        }
    }

    private func handleMiFitnessImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            Haptics.warning()
            importFeedback = (isError: true, message: error.localizedDescription)
            VoiceOverAnnouncer.announce(error.localizedDescription)
        case .success(let urls):
            guard let url = urls.first else { return }
            isImportingMiFitness = true
            Task { @MainActor in
                let importResult = await viewModel.importDevicesFromMiFitness(url: url)
                isImportingMiFitness = false
                switch importResult {
                case .failure(let error):
                    Haptics.warning()
                    importFeedback = (isError: true, message: error.localizedDescription)
                    VoiceOverAnnouncer.announce(error.localizedDescription)
                case .success(let records):
                    if records.count == 1, let single = records.first {
                        commitImportedDevice(single)
                    } else {
                        importedDevices = records
                        showImportedPicker = true
                        VoiceOverAnnouncer.announce(String(format: String(localized: "Found %lld devices to choose from."), Int64(records.count)))
                    }
                }
            }
        }
    }

    private var privacySection: some View {
        Section("Privacy & Security") {
            guaranteeRow(icon: "wifi.slash", color: SemanticTone.green.color, text: "Zero external servers, zero cloud, zero accounts")
            guaranteeRow(icon: "eye.slash", color: SemanticTone.green.color, text: "Zero analytics, tracking, or ads")
            guaranteeRow(icon: "key.fill", color: SemanticTone.blue.color, text: "Auth Key stored only in encrypted iOS Keychain")
            guaranteeRow(icon: "shield.lefthalf.filled", color: SemanticTone.blue.color, text: "No firmware or OTA commands included")
            guaranteeRow(icon: "photo", color: SemanticTone.mint.color, text: "Saved photos resized to 212×520 without EXIF/GPS")
        }
    }

    private var localDataSection: some View {
        Section("Local Data") {
            HStack {
                Text("Saved designs")
                Spacer()
                Text("\(viewModel.savedDesigns.count)")
                    .foregroundColor(.secondary)
            }
            if let warning = viewModel.libraryWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(SemanticTone.orange.color)
            }
            if !viewModel.savedDesigns.isEmpty {
                Button("Delete all local designs", role: .destructive) {
                    showDeleteDesignsConfirm = true
                }
            }
        }
    }

    private var diagnosticsSection: some View {
        Section {
            DisclosureGroup("Advanced Diagnostics", isExpanded: $showDiagnostics) {
                Picker("Companion type", selection: $viewModel.companionType) {
                    ForEach(CompanionDeviceType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                TextField("Optional app_device_id", text: $viewModel.appDeviceIDInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .font(.footnote.monospaced())

                Button("Copy sanitized report") {
                    Haptics.light()
                    viewModel.copyDiagnosticReport()
                }

                if !viewModel.bluetooth.gattServices.isEmpty {
                    ForEach(viewModel.bluetooth.gattServices) { service in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Service \(service.uuid)").font(.caption.monospaced().bold())
                            ForEach(service.characteristics) { char in
                                Text("  \(char.uuid) [\(char.properties.joined(separator: ", "))]")
                                    .font(.caption2.monospaced())
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                if !viewModel.logs.isEmpty {
                    ForEach(viewModel.logs.suffix(25).reversed()) { entry in
                        Text(entry.message)
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private var aboutSection: some View {
        Section("About") {
            Button {
                showLicensesSheet = true
            } label: {
                Label("Open-source licenses & legal notes", systemImage: "doc.text")
            }
            Text("Independent app compatible with Xiaomi Smart Band 11. Not affiliated with, endorsed by, or sponsored by Xiaomi.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private func guaranteeRow(icon: String, color: Color, text: LocalizedStringKey) -> some View {
        Label {
            Text(text).font(.footnote)
        } icon: {
            Image(systemName: icon).foregroundColor(color)
        }
    }
}

private struct LicensesSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Open-Source References (clean-room)") {
                    licenseRow(name: "Gadgetbridge", license: "AGPL-3.0-or-later", url: "codeberg.org/Freeyourgadget/Gadgetbridge")
                    licenseRow(name: "Aem2512/Facet", license: "GPL-3.0 / link AGPL-3.0-or-later", url: "github.com/Aem2512/Facet")
                    licenseRow(name: "AstroBox-NG", license: "AGPL-3.0 (with attribution)", url: "github.com/AstralSightStudios/AstroBox-NG")
                    licenseRow(name: "vela-band-facekit", license: "MIT", url: "github.com/aadct/vela-band-facekit")
                    licenseRow(name: "xiaomi-band-ios-export", license: "MIT", url: "github.com/artyomxx/xiaomi-band-ios-export")
                }
                Section("Notes & Trademarks") {
                    Text("No code or graphic assets from proprietary apps were decompiled or copied. All product names and trademarks belong to their respective owners and are used solely for compatibility identification.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Licenses & Notes")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private func licenseRow(name: String, license: String, url: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name).font(.subheadline.weight(.semibold))
                Spacer()
                StatusPill(text: license, color: SemanticTone.blue.color, verbatim: true)
            }
            if let destination = URL(string: "https://\(url)") {
                Link(url, destination: destination)
                    .font(.caption.monospaced())
            } else {
                Text(verbatim: url)
                    .font(.caption.monospaced())
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}

private struct MiFitnessDevicePickerSheet: View {
    let devices: [MiFitnessDeviceRecord]
    let onSelect: (MiFitnessDeviceRecord) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section("Select the device to import") {
                    ForEach(devices) { device in
                        Button {
                            onSelect(device)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(device.name)
                                    .font(.headline)
                                    .foregroundColor(.primary)
                                if let model = device.model {
                                    Text(model)
                                        .font(.caption.monospaced())
                                        .foregroundColor(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("Choose Device")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
