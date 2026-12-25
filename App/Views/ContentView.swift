import BandKit
import CoreBluetooth
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var viewModel: BandViewModel
    @State private var isImportingWatchface = false

    var body: some View {
        NavigationStack {
            List {
                reminderSection
                editorEntrySection
                statusSection
                watchfaceInstallSection
                installedWatchfacesSection
                devicesSection
                authKeySection
                diagnosticsSection
            }
            .navigationTitle("Band11Face · Fase 3")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if viewModel.bluetooth.isConnected {
                        Button("Disconnetti") {
                            viewModel.disconnect()
                        }
                    }
                }
            }
            .fileImporter(
                isPresented: $isImportingWatchface,
                allowedContentTypes: [.data],
                allowsMultipleSelection: false
            ) { result in
                viewModel.handleImportedWatchface(result: result)
            }
        }
    }

    private var reminderSection: some View {
        Section {
            Label(
                "Chiudi forzatamente Mi Fitness prima di connetterti: su iOS due app non possono condividere la sessione BLE col Band.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.footnote)
            .foregroundColor(.orange)

            if let banner = viewModel.statusBanner {
                Text(banner)
                    .font(.footnote)
                    .foregroundColor(.primary)
            }
        }
    }

    private var editorEntrySection: some View {
        Section("Editor Watchface (Fase 3)") {
            NavigationLink {
                EditorView(viewModel: viewModel)
            } label: {
                Label("Crea watchface personalizzata (212×520)", systemImage: "paintbrush.pointed.fill")
                    .font(.headline)
            }
            Text("Scegli sfondo, ora, data, passi e batteria con anteprima alla risoluzione esatta del Band 11.")
                .font(.caption)
                .foregroundColor(.secondary)
        }
    }

    private var statusSection: some View {
        Section("Stato Band") {
            HStack {
                Text("Connessione")
                Spacer()
                Text(viewModel.bluetooth.isConnected ? "Connesso" : "Non connesso")
                    .foregroundColor(viewModel.bluetooth.isConnected ? .green : .secondary)
            }
            HStack {
                Text("Sessione")
                Spacer()
                Text(viewModel.sessionPhase.displayName)
                    .foregroundColor(.secondary)
            }
            if let info = viewModel.deviceInfo {
                HStack {
                    Text("Modello")
                    Spacer()
                    Text(info.model.isEmpty ? "—" : info.model)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("Firmware")
                    Spacer()
                    Text(info.firmwareVersion.isEmpty ? "—" : info.firmwareVersion)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("Seriale")
                    Spacer()
                    Text(info.serialNumber.isEmpty ? "—" : info.serialNumber)
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                }
            }
            if let battery = viewModel.battery {
                HStack {
                    Text("Batteria")
                    Spacer()
                    Text("\(battery.capacity)% · \(battery.chargeStatus.displayName)")
                        .fontWeight(.semibold)
                }
                Button("Aggiorna batteria") {
                    viewModel.refreshBattery()
                }
                .disabled(viewModel.isBusy)
            }
        }
    }

    private var watchfaceInstallSection: some View {
        Section("Installa Watchface (.bin / .face)") {
            Button {
                isImportingWatchface = true
            } label: {
                Label("Scegli file watchface", systemImage: "doc.badge.plus")
            }
            .disabled(viewModel.isBusy)

            if let info = viewModel.selectedWatchfaceInfo {
                VStack(alignment: .leading, spacing: 4) {
                    Text(viewModel.selectedWatchfaceName ?? info.title)
                        .font(.headline)
                    Text("Titolo: \(info.title)")
                        .font(.caption)
                    Text("ID: \(info.id) · Versione: \(info.versionCode)")
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                    let kb = Double(info.fileSize) / 1024.0
                    Text(String(format: "Dimensione: %.1f KB", kb))
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("MD5: \(info.md5.prefix(8).map { String(format: "%02x", $0) }.joined())…")
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)

                if let progress = viewModel.uploadProgress {
                    VStack(alignment: .leading, spacing: 4) {
                        ProgressView(value: Double(progress.percent), total: 100.0)
                        if progress.totalParts > 0 {
                            Text("\(progress.ackedParts)/\(progress.totalParts) parti (\(progress.percent)%)")
                                .font(.caption2.monospaced())
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Button("Installa sul Band") {
                    viewModel.installSelectedWatchface()
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isBusy || !viewModel.isAuthenticated)

                if !viewModel.isAuthenticated {
                    Text("Connettiti e autenticati prima di installare.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            } else {
                Text("Seleziona un file .bin o .face compatibile con Xiaomi Smart Band 11 (212×520, magic 5A A5 34 12).")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private var installedWatchfacesSection: some View {
        Section("Quadranti sul Band") {
            Button("Aggiorna lista") {
                viewModel.refreshWatchfaceList()
            }
            .disabled(viewModel.isBusy || !viewModel.isAuthenticated)

            if viewModel.installedWatchfaces.isEmpty {
                Text(viewModel.isAuthenticated ? "Premi \"Aggiorna lista\" per leggere i quadranti installati." : "Disponibile dopo l'autenticazione.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            } else {
                ForEach(viewModel.installedWatchfaces) { face in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(face.name.isEmpty ? face.id : face.name)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            if face.isCurrent {
                                Text("ATTIVO")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.green.opacity(0.18))
                                    .foregroundColor(.green)
                                    .cornerRadius(4)
                            }
                        }
                        Text("ID: \(face.id) · v\(face.versionCode)\(face.canRemove ? "" : " · sistema")")
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)

                        if !face.isCurrent {
                            HStack(spacing: 12) {
                                Button("Usa") {
                                    viewModel.activateWatchface(id: face.id)
                                }
                                .buttonStyle(.bordered)
                                .disabled(viewModel.isBusy)

                                if face.canRemove {
                                    Button("Rimuovi", role: .destructive) {
                                        viewModel.deleteWatchface(id: face.id)
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(viewModel.isBusy)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var devicesSection: some View {
        Section("Dispositivi BLE") {
            Button {
                viewModel.refreshDevices()
            } label: {
                HStack {
                    Text(viewModel.bluetooth.isScanning ? "Scansione in corso..." : "Cerca dispositivi")
                    Spacer()
                    if viewModel.bluetooth.isScanning || viewModel.isBusy {
                        ProgressView()
                    }
                }
            }
            .disabled(viewModel.bluetooth.bluetoothState != .poweredOn)

            if !viewModel.systemConnectedDevices.isEmpty {
                Text("Gia' connessi a iOS (FE95)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(viewModel.systemConnectedDevices) { device in
                    deviceRow(device)
                }
            }

            if !viewModel.scannedDevices.isEmpty {
                Text("Scansione BLE")
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(viewModel.scannedDevices) { device in
                    deviceRow(device)
                }
            }

            if viewModel.systemConnectedDevices.isEmpty && viewModel.scannedDevices.isEmpty {
                Text("Nessun dispositivo trovato ancora. Premi \"Cerca dispositivi\".")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func deviceRow(_ device: DiscoveredDevice) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(device.name)
                    .font(.headline)
                Spacer()
                if device.advertisesFE95 {
                    Text("FE95")
                        .font(.caption2.bold())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.blue.opacity(0.15))
                        .cornerRadius(4)
                }
                if let rssi = device.rssi {
                    Text("\(rssi) dBm")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            HStack(spacing: 12) {
                Button("Ispeziona GATT") {
                    viewModel.inspectGATT(device: device)
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isBusy)

                Button("Connetti e Autentica") {
                    viewModel.connectAndAuthenticate(device: device)
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isBusy || !viewModel.hasSavedAuthKey)
            }
        }
        .padding(.vertical, 4)
    }

    private var authKeySection: some View {
        Section("Auth Key (solo Keychain iOS)") {
            HStack {
                Text("Stato")
                Spacer()
                Text(viewModel.hasSavedAuthKey ? "Salvata nel Keychain" : "Non configurata")
                    .foregroundColor(viewModel.hasSavedAuthKey ? .green : .orange)
            }
            SecureField("Incolla 32 cifre hex (con o senza 0x)", text: $viewModel.authKeyInput)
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
                        viewModel.deleteAuthKey()
                    }
                    .buttonStyle(.bordered)
                }
            }
            Text("La chiave non viene mai scritta nel codice, nei log, in git o in UserDefaults.")
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private var diagnosticsSection: some View {
        Section("Diagnostica GATT e Log") {
            Picker("Tipo companion", selection: $viewModel.companionType) {
                ForEach(CompanionDeviceType.allCases) { type in
                    Text(type.displayName).tag(type)
                }
            }
            TextField("app_device_id opzionale (debug)", text: $viewModel.appDeviceIDInput)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .font(.footnote.monospaced())

            Button("Copia report diagnostico") {
                viewModel.copyDiagnosticReport()
            }

            if !viewModel.bluetooth.gattServices.isEmpty {
                ForEach(viewModel.bluetooth.gattServices) { service in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Servizio \(service.uuid)")
                            .font(.caption.monospaced().bold())
                        ForEach(service.characteristics) { char in
                            Text("  \(char.uuid) [\(char.properties.joined(separator: ", "))]")
                                .font(.caption2.monospaced())
                                .foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            if !viewModel.logs.isEmpty {
                ForEach(viewModel.logs.suffix(30).reversed()) { entry in
                    Text(entry.message)
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                }
            }
        }
    }
}
