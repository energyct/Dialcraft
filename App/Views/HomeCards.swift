import BandKit
import SwiftUI
import UIKit

/// Card principale della Home con stato live del Band, batteria, CTA contestuale e miniatura del quadrante.
struct HomeHeroCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let deviceName: String
    let isAuthenticated: Bool
    let isBluetoothConnected: Bool
    let hasSavedAuthKey: Bool
    let sessionStatus: String
    let battery: DeviceBattery?
    let deviceInfo: DeviceInfo?
    let previewImage: UIImage
    let ctaTitle: String
    let ctaIcon: String
    let onPrimaryAction: () -> Void

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 16) {
                    heroDetails
                    HStack {
                        Spacer()
                        BandBezelPreview(image: previewImage, showSafeAreaGuide: false, scale: 0.34)
                        Spacer()
                    }
                }
            } else {
                HStack(spacing: 14) {
                    heroDetails
                    Spacer(minLength: 4)
                    BandBezelPreview(image: previewImage, showSafeAreaGuide: false, scale: 0.28)
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .padding(18)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.03, green: 0.06, blue: 0.13),
                            Color(red: 0.06, green: 0.13, blue: 0.23),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.cyan.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.22), radius: 14, y: 6)
    }

    private var heroDetails: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("DIALCRAFT · BAND 11")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.cyan.opacity(0.9))
                    .tracking(1.0)
                Text(verbatim: deviceName)
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
                    .lineLimit(2)
            }

            StatusPill(
                text: isAuthenticated ? "CONNECTED" : (isBluetoothConnected ? "LINKED" : "READY"),
                color: isAuthenticated ? .green : (isBluetoothConnected ? .cyan : .mint),
                icon: isAuthenticated ? "checkmark.circle.fill" : (isBluetoothConnected ? "dot.radiowaves.left.and.right" : "sparkles")
            )

            if let battery {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: batteryIcon(level: battery.capacity, status: battery.chargeStatus))
                            .font(.caption.weight(.semibold))
                            .foregroundColor(battery.capacity < 20 ? .red : .mint)
                            .accessibilityHidden(true)
                        Text("\(battery.capacity)% · \(battery.chargeStatus.displayName)")
                            .font(.caption.monospaced().weight(.semibold))
                            .foregroundColor(.white.opacity(0.92))
                    }
                    ProgressView(value: Double(battery.capacity), total: 100.0)
                        .tint(battery.capacity < 20 ? .red : .mint)
                        .accessibilityLabel("Battery level")
                        .accessibilityValue("\(battery.capacity)%")
                }
            } else {
                Text(hasSavedAuthKey ? LocalizedStringKey(sessionStatus) : LocalizedStringKey("Set up your Auth Key to get started"))
                    .font(.caption)
                    .foregroundColor(.white.opacity(0.72))
                    .lineLimit(2)
            }

            if let info = deviceInfo {
                Text(verbatim: "\(info.model) · FW \(info.firmwareVersion)")
                    .font(.caption2.monospaced())
                    .foregroundColor(.white.opacity(0.65))
            }

            Button(action: onPrimaryAction) {
                Label(LocalizedStringKey(ctaTitle), systemImage: ctaIcon)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .background(
                        Capsule().fill(
                            LinearGradient(
                                colors: [.cyan, Color(red: 0.16, green: 0.72, blue: 0.65)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    )
                    .foregroundColor(.black)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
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

/// Tile azione rapida per la griglia 2×2 della Home.
struct HomeQuickActionTile: View {
    let icon: String
    let tint: Color
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey
    var badgeText: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(tint.opacity(0.16))
                            .frame(width: 38, height: 38)
                        Image(systemName: icon)
                            .font(.body.weight(.semibold))
                            .foregroundColor(tint)
                            .accessibilityHidden(true)
                    }
                    Spacer()
                    if let badgeText {
                        StatusPill(text: badgeText, color: tint, verbatim: true)
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.primary.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// Card orizzontale per un design salvato con azioni rapide Modifica / Installa.
struct HomeSavedDesignCard: View {
    let saved: SavedWatchfaceDesign
    let preview: UIImage
    let canInstall: Bool
    let isBusy: Bool
    let onEdit: () -> Void
    let onInstall: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color(red: 0.05, green: 0.09, blue: 0.17), Color(red: 0.02, green: 0.04, blue: 0.09)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(height: 126)
                Image(uiImage: preview)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(Color.white.opacity(0.18), lineWidth: 1)
                    )
                    .accessibilityHidden(true)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(saved.design.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    StatusPill(text: saved.design.timeLayout.displayName, color: SemanticTone.cyan.color)
                    if saved.design.showSeconds {
                        StatusPill(text: "SEC", color: SemanticTone.mint.color)
                    }
                    if saved.design.enableAOD {
                        StatusPill(text: "AOD", color: SemanticTone.indigo.color)
                    }
                }
            }

            HStack(spacing: 6) {
                Button(action: onEdit) {
                    Text("Edit")
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
                .accessibilityLabel("Edit \(saved.design.title)")

                Button(action: onInstall) {
                    Text("Install")
                        .frame(maxWidth: .infinity, minHeight: 30)
                }
                .font(.caption.weight(.semibold))
                .buttonStyle(.borderedProminent)
                .frame(minHeight: 44)
                .disabled(!canInstall || isBusy)
                .accessibilityLabel("Install \(saved.design.title) on band")
            }
        }
        .padding(12)
        .frame(width: 168)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

/// Card dedicata all'importazione e installazione diretta di un file `.bin` / `.face` dalla Home.
struct HomeBinInstallerCard: View {
    let selectedFileName: String?
    let selectedInfo: WatchfaceFileInfo?
    let uploadProgress: WatchfaceUploadProgress?
    let sessionStatus: String
    let isAuthenticated: Bool
    let isBusy: Bool
    let onPickFile: () -> Void
    let onInstall: () -> Void
    let onConnectBand: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Install .bin / .face file", systemImage: "arrow.down.doc.fill")
                    .font(.headline)
                Spacer()
                StatusPill(text: "5A A5 34 12", color: SemanticTone.blue.color, verbatim: true)
            }

            if let info = selectedInfo {
                VStack(alignment: .leading, spacing: 8) {
                    Text(selectedFileName ?? info.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    if info.title != selectedFileName {
                        Text(info.title)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    HStack(spacing: 6) {
                        StatusPill(text: "ID \(info.id)", color: SemanticTone.indigo.color, verbatim: true)
                        StatusPill(text: String(format: "%.1f KB", Double(info.fileSize) / 1024.0), color: SemanticTone.cyan.color, verbatim: true)
                        StatusPill(text: "MD5 \(info.md5.prefix(4).map { String(format: "%02x", $0) }.joined())…", color: SemanticTone.secondary.color, verbatim: true)
                    }

                    if let progress = uploadProgress {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: Double(progress.percent), total: 100.0)
                                .accessibilityLabel("Upload progress")
                                .accessibilityValue("\(progress.percent)%")
                            HStack {
                                Text(sessionStatus)
                                Spacer()
                                if progress.totalParts > 0 {
                                    Text("\(progress.ackedParts)/\(progress.totalParts) (\(progress.percent)%)")
                                }
                            }
                            .font(.caption2.monospaced())
                            .foregroundColor(.secondary)
                        }
                    }

                    HStack(spacing: 10) {
                        Button("Change file", action: onPickFile)
                            .buttonStyle(.bordered)
                            .disabled(isBusy)

                        if isAuthenticated {
                            Button(action: onInstall) {
                                Label(isBusy ? LocalizedStringKey("Uploading...") : LocalizedStringKey("Install on Band"), systemImage: "arrow.up.circle.fill")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(isBusy)
                        } else {
                            Button(action: onConnectBand) {
                                Label("Connect Band", systemImage: "applewatch")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            } else {
                Text("Already have a Xiaomi Smart Band 11 watchface? Load it from Files or iCloud and send it straight to your band without opening the editor.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Button(action: onPickFile) {
                    Label("Choose .bin or .face file", systemImage: "folder.badge.plus")
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isBusy)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

/// Statistica compatta per la riga riepilogativa nella Home.
struct HomeStatPill: View {
    let value: String
    let label: LocalizedStringKey
    let icon: String
    let color: Color
    var accessibilityValue: Text? = nil

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(color)
                .accessibilityHidden(true)
            Text(verbatim: value)
                .font(.headline.monospacedDigit())
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(label)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.06), lineWidth: 1)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(accessibilityValue ?? Text(verbatim: value))
    }
}
