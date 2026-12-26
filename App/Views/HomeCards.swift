import BandKit
import SwiftUI
import UIKit

/// Card principale della Home con stato live del Band, batteria, CTA contestuale e miniatura del quadrante.
struct HomeHeroCard: View {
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
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("DIALCRAFT · BAND 11")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(.cyan.opacity(0.9))
                        .tracking(1.0)
                    Text(deviceName)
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
                            Image(systemName: battery.chargeStatus == .charging ? "battery.100.bolt" : "battery.75")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(battery.capacity < 20 ? .red : .mint)
                            Text("\(battery.capacity)% · \(battery.chargeStatus.displayName)")
                                .font(.caption.monospaced().weight(.semibold))
                                .foregroundColor(.white.opacity(0.92))
                        }
                        ProgressView(value: Double(battery.capacity), total: 100.0)
                            .tint(battery.capacity < 20 ? .red : .mint)
                    }
                } else {
                    Text(hasSavedAuthKey ? LocalizedStringKey(sessionStatus) : LocalizedStringKey("Set up your Auth Key to get started"))
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.72))
                        .lineLimit(2)
                }

                if let info = deviceInfo {
                    Text("\(info.model) · FW \(info.firmwareVersion)")
                        .font(.caption2.monospaced())
                        .foregroundColor(.white.opacity(0.65))
                }

                Button(action: onPrimaryAction) {
                    Label(LocalizedStringKey(ctaTitle), systemImage: ctaIcon)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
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
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }

            Spacer(minLength: 4)

            BandBezelPreview(image: previewImage, showSafeAreaGuide: false, scale: 0.28)
        }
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
                    }
                    Spacer()
                    if let badgeText {
                        StatusPill(text: badgeText, color: tint)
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
            .frame(maxWidth: .infinity, alignment: .leading)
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
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(saved.design.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    StatusPill(text: saved.design.timeLayout.displayName, color: .cyan)
                    if saved.design.showSeconds {
                        StatusPill(text: "SEC", color: .mint)
                    }
                    if saved.design.enableAOD {
                        StatusPill(text: "AOD", color: .indigo)
                    }
                }
            }

            HStack(spacing: 6) {
                Button("Edit", action: onEdit)
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.bordered)
                Button("Install", action: onInstall)
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.borderedProminent)
                    .disabled(!canInstall || isBusy)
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
                StatusPill(text: "5A A5 34 12", color: .blue)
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
                        StatusPill(text: "ID \(info.id)", color: .indigo)
                        StatusPill(text: String(format: "%.1f KB", Double(info.fileSize) / 1024.0), color: .cyan)
                        StatusPill(text: "MD5 \(info.md5.prefix(4).map { String(format: "%02x", $0) }.joined())…", color: .secondary)
                    }

                    if let progress = uploadProgress {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: Double(progress.percent), total: 100.0)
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

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(color)
            Text(value)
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
    }
}
