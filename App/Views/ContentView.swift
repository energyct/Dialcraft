import BandKit
import CoreBluetooth
import SwiftUI

struct ContentView: View {
    @ObservedObject var viewModel: BandViewModel

    var body: some View {
        NavigationStack {
            List {
                reminderSection
                statusSection
                devicesSection
                authKeySection
                diagnosticsSection
            }
            .navigationTitle("Band11Face · Fase 1")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if viewModel.bluetooth.isConnected {
                        Button("Disconnetti") {
                            viewModel.disconnect()
                        }
                    }
                }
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
                ForEach(viewModel.logs.suffix(25).reversed()) { entry in
                    Text(entry.message)
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                }
            }
        }
    }
}
