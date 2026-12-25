import BandKit
import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: BandViewModel
    @State private var showDeleteKeyConfirm = false
    @State private var showDeleteDesignsConfirm = false
    @State private var showDiagnostics = false

    var body: some View {
        Form {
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
                viewModel.deleteAuthKey()
            }
            Button("Annulla", role: .cancel) {}
        }
        .confirmationDialog("Eliminare tutti i design salvati?", isPresented: $showDeleteDesignsConfirm, titleVisibility: .visible) {
            Button("Elimina tutto", role: .destructive) {
                viewModel.clearAllLocalDesigns()
            }
            Button("Annulla", role: .cancel) {}
        }
    }

    private var authKeySection: some View {
        Section("Auth Key (solo Keychain iOS)") {
            HStack {
                Text("Stato chiave")
                Spacer()
                Label(
                    viewModel.hasSavedAuthKey ? "Configurata" : "Mancante",
                    systemImage: viewModel.hasSavedAuthKey ? "checkmark.shield.fill" : "exclamationmark.shield"
                )
                .font(.subheadline.weight(.medium))
                .foregroundColor(viewModel.hasSavedAuthKey ? .green : .orange)
            }

            SecureField("32 cifre esadecimali (con o senza 0x)", text: $viewModel.authKeyInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)

            HStack(spacing: 12) {
                Button("Salva nel Keychain") {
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
            HStack {
                Text("Versione")
                Spacer()
                Text("1.0.0")
                    .foregroundColor(.secondary)
            }
            Text("Riferimenti open source (clean-room): Gadgetbridge, Aem2512/Facet, AstroBox-NG, vela-band-facekit. Non affiliata con Xiaomi.")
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
