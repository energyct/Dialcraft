import BandKit
import CoreBluetooth
import SwiftUI
import UniformTypeIdentifiers

struct BandDashboardView: View {
    @ObservedObject var viewModel: BandViewModel
    let onRequestSettingsTab: () -> Void
    @State private var isImportingWatchface = false

    var body: some View {
        List {
            statusHeroSection
            if !viewModel.hasSavedAuthKey {
                missingKeySection
            }
            devicesSection
            installedWatchfacesSection
            externalFileSection
        }
        .navigationTitle("Il mio Band")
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

    private var statusHeroSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "applewatch")
                        .font(.title2)
                        .foregroundColor(viewModel.bluetooth.isConnected ? .green : .secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(viewModel.bluetooth.connectedDeviceName ?? "Xiaomi Smart Band 11")
                            .font(.headline)
                        Text(viewModel.sessionPhase.displayName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if let battery = viewModel.battery {
                        Label("\(battery.capacity)%", systemImage: batteryIcon(level: battery.capacity, status: battery.chargeStatus))
                            .font(.subheadline.bold())
                            .foregroundColor(battery.capacity < 20 ? .red : .green)
                    }
                }

                if let info = viewModel.deviceInfo {
                    HStack {
                        Text("Modello: \(info.model)")
                        Spacer()
                        Text("FW \(info.firmwareVersion)")
                    }
                    .font(.caption.monospaced())
                    .foregroundColor(.secondary)
                }

                if viewModel.isAuthenticated {
                    Button("Aggiorna batteria") {
                        viewModel.refreshBattery()
                    }
                    .font(.caption)
                    .buttonStyle(.bordered)
                    .disabled(viewModel.isBusy)
                }

                if let banner = viewModel.statusBanner {
                    Text(banner)
                        .font(.footnote)
                        .foregroundColor(.primary)
                }
            }
            .padding(.vertical, 4)

            Label(
                "Chiudi forzatamente Mi Fitness prima di connetterti.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.footnote)
            .foregroundColor(.orange)
        }
    }

    private var missingKeySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("Auth Key non ancora configurata")
                    .font(.subheadline.bold())
                Text("Per connetterti al Band in sicurezza inserisci la tua chiave in Impostazioni. Viene salvata solo nel Keychain cifrato di iOS.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Button("Vai a Impostazioni") {
                    onRequestSettingsTab()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.vertical, 2)
        }
    }

    private var devicesSection: some View {
        Section("Connessione BLE") {
            Button {
                viewModel.refreshDevices()
            } label: {
                HStack {
                    Text(viewModel.bluetooth.isScanning ? "Ricerca in corso..." : "Cerca il Band")
                    Spacer()
                    if viewModel.bluetooth.isScanning || viewModel.isBusy {
                        ProgressView()
                    }
                }
            }
            .disabled(viewModel.bluetooth.bluetoothState != .poweredOn)

            if !viewModel.systemConnectedDevices.isEmpty {
                Text("Già connessi a iOS (FE95)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(viewModel.systemConnectedDevices) { device in
                    deviceRow(device)
                }
            }

            if !viewModel.scannedDevices.isEmpty {
                Text("Trovati nelle vicinanze")
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(viewModel.scannedDevices) { device in
                    deviceRow(device)
                }
            }

            if viewModel.systemConnectedDevices.isEmpty && viewModel.scannedDevices.isEmpty {
                Text("Premi \"Cerca il Band\" per iniziare.")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func deviceRow(_ device: DiscoveredDevice) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(device.name).font(.headline)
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
                    Text("\(rssi) dBm").font(.caption).foregroundColor(.secondary)
                }
            }
            Button("Connetti e Autentica") {
                viewModel.connectAndAuthenticate(device: device)
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isBusy || !viewModel.hasSavedAuthKey)
        }
        .padding(.vertical, 4)
    }

    private var installedWatchfacesSection: some View {
        Section("Quadranti sul Band") {
            Button("Aggiorna lista") {
                viewModel.refreshWatchfaceList()
            }
            .disabled(viewModel.isBusy || !viewModel.isAuthenticated)

            if viewModel.installedWatchfaces.isEmpty {
                Text(viewModel.isAuthenticated ? "Premi \"Aggiorna lista\" per vedere i quadranti installati." : "Disponibile dopo la connessione.")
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

    private var externalFileSection: some View {
        Section("Importa file .bin / .face") {
            Button {
                isImportingWatchface = true
            } label: {
                Label("Scegli file watchface", systemImage: "doc.badge.plus")
            }
            .disabled(viewModel.isBusy)

            if let info = viewModel.selectedWatchfaceInfo {
                VStack(alignment: .leading, spacing: 4) {
                    Text(viewModel.selectedWatchfaceName ?? info.title).font(.headline)
                    Text("ID: \(info.id) · \(String(format: "%.1f KB", Double(info.fileSize) / 1024.0))")
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                }
                if let progress = viewModel.uploadProgress {
                    ProgressView(value: Double(progress.percent), total: 100.0)
                }
                Button("Installa sul Band") {
                    viewModel.installSelectedWatchface()
                }
                .buttonStyle(.borderedProminent)
                .disabled(viewModel.isBusy || !viewModel.isAuthenticated)
            }
        }
    }

    private func batteryIcon(level: Int, status: ChargeStatus) -> String {
        if status == .charging { return "battery.100.bolt" }
        switch level {
        case 76...100: return "battery.100"
        case 51...75: return "battery.75"
        case 26...50: return "battery.50"
        default: return "battery.25"
        }
    }
}
