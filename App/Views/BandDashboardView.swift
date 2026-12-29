import BandKit
import CoreBluetooth
import SwiftUI
import UniformTypeIdentifiers

struct BandDashboardView: View {
    @ObservedObject var viewModel: BandViewModel
    let onRequestSettingsTab: () -> Void
    @State private var isImportingWatchface = false
    @State private var pendingDeleteID: String?
    @State private var showAuthKeyGuide = false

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
        .navigationTitle("My Band")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if viewModel.bluetooth.isConnected {
                    Button("Disconnect") {
                        Haptics.light()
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
        .confirmationDialog(
            "Remove this watchface from the band?",
            isPresented: Binding(get: { pendingDeleteID != nil }, set: { if !$0 { pendingDeleteID = nil } }),
            titleVisibility: .visible
        ) {
            Button("Remove", role: .destructive) {
                if let id = pendingDeleteID {
                    viewModel.deleteWatchface(id: id)
                }
                pendingDeleteID = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteID = nil }
        }
        .sheet(isPresented: $showAuthKeyGuide) {
            AuthKeyGuideSheet()
        }
    }

    private var statusHeroSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(viewModel.bluetooth.isConnected ? SemanticTone.green.color.opacity(0.16) : Color.secondary.opacity(0.12))
                            .frame(width: 52, height: 64)
                        Image(systemName: "applewatch")
                            .font(.title2.weight(.semibold))
                            .foregroundColor(viewModel.bluetooth.isConnected ? SemanticTone.green.color : .secondary)
                    }
                    .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: viewModel.bluetooth.connectedDeviceName ?? "Xiaomi Smart Band 11")
                            .font(.headline)
                        StatusPill(
                            text: viewModel.isAuthenticated ? "CONNECTED" : (viewModel.bluetooth.isConnected ? "LINKED" : "DISCONNECTED"),
                            color: viewModel.isAuthenticated ? SemanticTone.green.color : (viewModel.bluetooth.isConnected ? SemanticTone.blue.color : SemanticTone.secondary.color)
                        )
                        Text(viewModel.sessionPhase.displayName)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }

                if let battery = viewModel.battery {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Label("Battery", systemImage: batteryIcon(level: battery.capacity, status: battery.chargeStatus))
                                .font(.caption.weight(.semibold))
                                .foregroundColor(battery.capacity < 20 ? SemanticTone.red.color : SemanticTone.green.color)
                            Spacer()
                            Text("\(battery.capacity)% · \(battery.chargeStatus.displayName)")
                                .font(.caption.monospaced().weight(.semibold))
                        }
                        ProgressView(value: Double(battery.capacity), total: 100.0)
                            .tint(battery.capacity < 20 ? SemanticTone.red.color : SemanticTone.green.color)
                            .accessibilityLabel("Battery level")
                            .accessibilityValue("\(battery.capacity)%")
                    }
                }

                if let info = viewModel.deviceInfo {
                    HStack(spacing: 8) {
                        StatusPill(text: info.model, color: SemanticTone.blue.color, verbatim: true)
                        StatusPill(text: "FW \(info.firmwareVersion)", color: SemanticTone.indigo.color, verbatim: true)
                        Spacer()
                        Button {
                            Haptics.light()
                            viewModel.refreshBattery()
                        } label: {
                            Text("Refresh")
                                .frame(minHeight: 30)
                        }
                        .font(.caption)
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                        .disabled(viewModel.isBusy)
                        .accessibilityLabel("Refresh battery and device info")
                    }
                }

                if let banner = viewModel.statusBanner {
                    Text(banner)
                        .font(.footnote)
                        .foregroundColor(.primary)
                }
            }
            .padding(.vertical, 6)

            Label(
                "Force-close Mi Fitness before connecting: iOS does not allow two apps to share the Bluetooth session.",
                systemImage: "exclamationmark.triangle.fill"
            )
            .font(.caption)
            .foregroundColor(SemanticTone.orange.color)
        }
    }

    private var missingKeySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Label("Auth Key not configured yet", systemImage: "key.fill")
                    .font(.subheadline.bold())
                    .foregroundColor(SemanticTone.orange.color)
                Text("Enter your 32-character Auth Key in Settings to connect securely. It stays strictly inside your iPhone's encrypted Keychain.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                HStack(spacing: 10) {
                    Button("Configure Auth Key") {
                        onRequestSettingsTab()
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Guide") {
                        showAuthKeyGuide = true
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Open Auth Key guide")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var devicesSection: some View {
        Section("Bluetooth Connection") {
            Button {
                Haptics.light()
                viewModel.refreshDevices()
            } label: {
                HStack {
                    Label(viewModel.bluetooth.isScanning ? LocalizedStringKey("Scanning...") : LocalizedStringKey("Search for Band"), systemImage: "dot.radiowaves.left.and.right")
                        .fontWeight(.medium)
                    Spacer()
                    if viewModel.bluetooth.isScanning || viewModel.isBusy {
                        ProgressView()
                    }
                }
            }
            .disabled(viewModel.bluetooth.bluetoothState != .poweredOn)

            if !viewModel.systemConnectedDevices.isEmpty {
                Text("Already connected to iOS (FE95)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(viewModel.systemConnectedDevices) { device in
                    deviceRow(device)
                }
            }

            if !viewModel.scannedDevices.isEmpty {
                Text("Found nearby")
                    .font(.caption)
                    .foregroundColor(.secondary)
                ForEach(viewModel.scannedDevices) { device in
                    deviceRow(device)
                }
            }

            if viewModel.systemConnectedDevices.isEmpty && viewModel.scannedDevices.isEmpty {
                EmptyStateBlock(
                    icon: "antenna.radiowaves.left.and.right",
                    title: "No band detected",
                    message: "Keep your band near the iPhone and tap \"Search for Band\"."
                )
            }
        }
    }

    private func deviceRow(_ device: DiscoveredDevice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(device.name).font(.headline)
                Spacer()
                if device.advertisesFE95 {
                    StatusPill(text: "FE95", color: SemanticTone.blue.color, verbatim: true)
                }
                if let rssi = device.rssi {
                    Text("\(rssi) dBm").font(.caption.monospaced()).foregroundColor(.secondary)
                }
            }
            Button("Connect & Authenticate") {
                Haptics.light()
                viewModel.connectAndAuthenticate(device: device)
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isBusy || !viewModel.hasSavedAuthKey)
            .accessibilityLabel("Connect & Authenticate \(device.name)")
        }
        .padding(.vertical, 4)
    }

    private var installedWatchfacesSection: some View {
        Section("Watchfaces on Band") {
            Button {
                Haptics.light()
                viewModel.refreshWatchfaceList()
            } label: {
                Label("Refresh list", systemImage: "arrow.clockwise")
            }
            .disabled(viewModel.isBusy || !viewModel.isAuthenticated)

            if viewModel.installedWatchfaces.isEmpty {
                EmptyStateBlock(
                    icon: "square.stack.3d.up",
                    title: viewModel.isAuthenticated ? "Empty list" : "Connect to view watchfaces",
                    message: viewModel.isAuthenticated ? "Tap \"Refresh list\" to sync installed watchfaces from the band." : "After authentication you can activate or remove watchfaces directly here."
                )
            } else {
                ForEach(viewModel.installedWatchfaces) { face in
                    let faceLabel = face.name.isEmpty ? face.id : face.name
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(verbatim: faceLabel)
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if face.isCurrent {
                                StatusPill(text: "ACTIVE", color: SemanticTone.green.color, icon: "checkmark")
                            } else if !face.canRemove {
                                StatusPill(text: "SYSTEM", color: SemanticTone.secondary.color)
                            }
                        }
                        Text("ID: \(face.id) · v\(face.versionCode)")
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)

                        if !face.isCurrent {
                            HStack(spacing: 10) {
                                Button("Activate") {
                                    Haptics.light()
                                    viewModel.activateWatchface(id: face.id)
                                }
                                .buttonStyle(.bordered)
                                .disabled(viewModel.isBusy)
                                .accessibilityLabel("Activate \(faceLabel)")

                                if face.canRemove {
                                    Button("Remove", role: .destructive) {
                                        pendingDeleteID = face.id
                                    }
                                    .buttonStyle(.bordered)
                                    .disabled(viewModel.isBusy)
                                    .accessibilityLabel("Remove \(faceLabel)")
                                }
                            }
                        }
                    }
                    .padding(.vertical, 3)
                }
            }
        }
    }

    private var externalFileSection: some View {
        Section("Import .bin / .face file") {
            Button {
                isImportingWatchface = true
            } label: {
                Label("Choose watchface file", systemImage: "doc.badge.plus")
            }
            .disabled(viewModel.isBusy)

            if let info = viewModel.selectedWatchfaceInfo {
                VStack(alignment: .leading, spacing: 6) {
                    Text(viewModel.selectedWatchfaceName ?? info.title).font(.headline)
                    HStack(spacing: 6) {
                        StatusPill(text: "ID \(info.id)", color: SemanticTone.blue.color, verbatim: true)
                        StatusPill(text: String(format: "%.1f KB", Double(info.fileSize) / 1024.0), color: SemanticTone.secondary.color, verbatim: true)
                    }
                }
                if let progress = viewModel.uploadProgress {
                    ProgressView(value: Double(progress.percent), total: 100.0)
                        .accessibilityLabel("Upload progress")
                        .accessibilityValue("\(progress.percent)%")
                }
                Button("Install on Band") {
                    Haptics.light()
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
