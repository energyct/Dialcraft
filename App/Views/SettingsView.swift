import BandKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: BandViewModel
    @State private var showDeleteKeyConfirm = false
    @State private var showDeleteDesignsConfirm = false
    @State private var showDiagnostics = false
    @State private var showLicensesSheet = false

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.2.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "6"
        return "\(short) (\(build))"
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
        .navigationTitle("Impostazioni")
        .onDisappear {
            viewModel.clearAuthKeyDraft()
        }
        .confirmationDialog("Rimuovere la Auth Key dal Keychain?", isPresented: $showDeleteKeyConfirm, titleVisibility: .visible) {
            Button("Elimina Auth Key", role: .destructive) {
                Haptics.warning()
                viewModel.deleteAuthKey()
            }
            Button("Annulla", role: .cancel) {}
        }
        .confirmationDialog("Eliminare tutti i design salvati?", isPresented: $showDeleteDesignsConfirm, titleVisibility: .visible) {
            Button("Elimina tutto", role: .destructive) {
                Haptics.warning()
                viewModel.clearAllLocalDesigns()
            }
            Button("Annulla", role: .cancel) {}
        }
        .sheet(isPresented: $showLicensesSheet) {
            LicensesSheet()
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
                VStack(alignment: .leading, spacing: 3) {
                    Text("Dialcraft")
                        .font(.headline)
                    Text("Watchface per Band 11 · v\(appVersion)")
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                    StatusPill(text: "100% LOCALE · OFFLINE", color: .green, icon: "lock.fill")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var authKeySection: some View {
        Section("Auth Key (solo Keychain iOS)") {
            HStack {
                Text("Stato chiave")
                Spacer()
                StatusPill(
                    text: viewModel.hasSavedAuthKey ? "CONFIGURATA" : "MANCANTE",
                    color: viewModel.hasSavedAuthKey ? .green : .orange,
                    icon: viewModel.hasSavedAuthKey ? "checkmark.shield.fill" : "exclamationmark.shield"
                )
            }

            SecureField("32 cifre esadecimali (con o senza 0x)", text: $viewModel.authKeyInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)

            HStack(spacing: 12) {
                Button("Salva nel Keychain") {
                    Haptics.success()
                    viewModel.saveAuthKey()
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.authKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if viewModel.hasSavedAuthKey {
                    Button("Elimina", role: .destructive) {
                        showDeleteKeyConfirm = true
                    }
                    .buttonStyle(.bordered)
                }
            }

            Text("La Auth Key identifica il tuo Band 11 durante l'autenticazione Bluetooth locale. Viene protetta con crittografia hardware del Keychain iOS (solo questo dispositivo, accessibile solo a schermo sbloccato) e mai copiata in file, log o backup.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private var privacySection: some View {
        Section("Privacy e Sicurezza") {
            guaranteeRow(icon: "wifi.slash", color: .green, text: "Zero server esterni, zero cloud, zero account")
            guaranteeRow(icon: "eye.slash", color: .green, text: "Zero analytics, tracciamento o pubblicità")
            guaranteeRow(icon: "key.fill", color: .blue, text: "Auth Key solo nel Keychain cifrato di iOS")
            guaranteeRow(icon: "shield.lefthalf.filled", color: .blue, text: "Nessun comando firmware o OTA presente")
            guaranteeRow(icon: "photo", color: .teal, text: "Le foto salvate sono ridotte a 212×520 senza EXIF/GPS")
        }
    }

    private var localDataSection: some View {
        Section("Dati Locali") {
            HStack {
                Text("Design salvati")
                Spacer()
                Text("\(viewModel.savedDesigns.count)")
                    .foregroundColor(.secondary)
            }
            if !viewModel.savedDesigns.isEmpty {
                Button("Elimina tutti i design locali", role: .destructive) {
                    showDeleteDesignsConfirm = true
                }
            }
        }
    }

    private var diagnosticsSection: some View {
        Section {
            DisclosureGroup("Diagnostica avanzata", isExpanded: $showDiagnostics) {
                Picker("Tipo companion", selection: $viewModel.companionType) {
                    ForEach(CompanionDeviceType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
                TextField("app_device_id opzionale", text: $viewModel.appDeviceIDInput)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .font(.footnote.monospaced())

                Button("Copia report sanitizzato") {
                    Haptics.light()
                    viewModel.copyDiagnosticReport()
                }

                if !viewModel.bluetooth.gattServices.isEmpty {
                    ForEach(viewModel.bluetooth.gattServices) { service in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Servizio \(service.uuid)").font(.caption.monospaced().bold())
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
        Section("Informazioni") {
            Button {
                showLicensesSheet = true
            } label: {
                Label("Licenze open source e note legali", systemImage: "doc.text")
            }
            Text("App indipendente compatibile con Xiaomi Smart Band 11. Non affiliata, approvata o sponsorizzata da Xiaomi.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private func guaranteeRow(icon: String, color: Color, text: String) -> some View {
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
                Section("Riferimenti Open Source (studio clean-room)") {
                    licenseRow(name: "Gadgetbridge", license: "AGPL-3.0-or-later", url: "codeberg.org/Freeyourgadget/Gadgetbridge")
                    licenseRow(name: "Aem2512/Facet", license: "GPL-3.0 / link AGPL-3.0-or-later", url: "github.com/Aem2512/Facet")
                    licenseRow(name: "AstroBox-NG", license: "AGPL-3.0 (con attribuzione)", url: "github.com/AstralSightStudios/AstroBox-NG")
                    licenseRow(name: "vela-band-facekit", license: "MIT", url: "github.com/aadct/vela-band-facekit")
                }
                Section("Note e Marchi") {
                    Text("Nessun codice o grafica di applicazioni proprietarie è stato decompilato o copiato. Tutti i nomi di prodotti e marchi appartengono ai rispettivi proprietari e sono citati esclusivamente a scopo descrittivo di compatibilità.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Licenze e Note")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Chiudi") { dismiss() }
                }
            }
        }
    }

    private func licenseRow(name: String, license: String, url: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(name).font(.subheadline.weight(.semibold))
                Spacer()
                StatusPill(text: license, color: .blue)
            }
            Text(url)
                .font(.caption.monospaced())
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }
}
