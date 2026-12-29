import BandKit
import SwiftUI
import UIKit

/// Feedback tattile nativo compatibile con iOS 16+ (nessuna dipendenza iOS 17+).
@MainActor
enum Haptics {
    static func selection() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    static func warning() {
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

/// Adaptive semantic palette providing >= 4.5:1 foreground contrast in Light Mode.
enum SemanticTone {
    case green, orange, red, cyan, mint, blue, indigo, secondary

    var color: Color {
        switch self {
        case .green: return Self.dynamic(light: (0x15, 0x80, 0x3D), dark: .systemGreen)
        case .orange: return Self.dynamic(light: (0xB4, 0x53, 0x09), dark: .systemOrange)
        case .red: return Self.dynamic(light: (0xB9, 0x1C, 0x1C), dark: .systemRed)
        case .cyan: return Self.dynamic(light: (0x0E, 0x74, 0x90), dark: .systemCyan)
        case .mint: return Self.dynamic(light: (0x0F, 0x76, 0x6E), dark: .systemMint)
        case .blue: return Self.dynamic(light: (0x1D, 0x4E, 0xD8), dark: .systemBlue)
        case .indigo: return Self.dynamic(light: (0x43, 0x38, 0xCA), dark: .systemIndigo)
        case .secondary: return Color(uiColor: .secondaryLabel)
        }
    }

    private static func dynamic(light: (UInt8, UInt8, UInt8), dark: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return dark
            }
            return UIColor(
                red: CGFloat(light.0) / 255.0,
                green: CGFloat(light.1) / 255.0,
                blue: CGFloat(light.2) / 255.0,
                alpha: 1.0
            )
        })
    }
}

/// Posts polite VoiceOver announcements for async actions and validation updates.
@MainActor
enum VoiceOverAnnouncer {
    static func announce(_ message: String) {
        guard !message.isEmpty else { return }
        UIAccessibility.post(notification: .announcement, argument: message)
    }
}

/// Compact iOS-style pill label for state, metadata, and tags.
struct StatusPill: View {
    let text: String
    let color: Color
    var icon: String? = nil
    var verbatim: Bool = false

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .font(.caption2.weight(.bold))
                    .accessibilityHidden(true)
            }
            Group {
                if verbatim {
                    Text(verbatim: text)
                } else {
                    Text(LocalizedStringKey(text))
                }
            }
            .font(.caption2.weight(.bold))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.16)))
        .foregroundColor(color)
    }
}

/// Cornice realistica in metallo satinato attorno allo schermo esatto `212 x 520` (`R = 106`).
struct BandBezelPreview: View {
    let image: UIImage
    let showSafeAreaGuide: Bool
    var scale: CGFloat = 0.68

    private var width: CGFloat { CGFloat(WatchfaceDesign.width) }
    private var height: CGFloat { CGFloat(WatchfaceDesign.height) }
    private var radius: CGFloat { CGFloat(WatchfaceDesign.cornerRadius) }

    var body: some View {
        ZStack {
            // Ombra morbida studio
            RoundedRectangle(cornerRadius: radius + 6, style: .continuous)
                .fill(Color.black.opacity(0.55))
                .frame(width: width + 14, height: height + 14)
                .blur(radius: 14)
                .offset(y: 6)

            // Ghiera metallica esterna
            RoundedRectangle(cornerRadius: radius + 6, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(white: 0.42),
                            Color(white: 0.16),
                            Color(white: 0.30),
                            Color(white: 0.12),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: width + 12, height: height + 12)

            // Cornice nera interna OLED
            RoundedRectangle(cornerRadius: radius + 2, style: .continuous)
                .fill(Color.black)
                .frame(width: width + 4, height: height + 4)

            // Display attivo 212x520 pixel esatti
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .frame(width: width, height: height)
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))

            if showSafeAreaGuide {
                RoundedRectangle(cornerRadius: radius - 2, style: .continuous)
                    .stroke(style: StrokeStyle(lineWidth: 1.2, dash: [5, 5]))
                    .foregroundColor(.yellow.opacity(0.75))
                    .frame(width: width - 6, height: height - 6)
            }
        }
        .scaleEffect(scale)
        .frame(width: (width + 18) * scale, height: (height + 18) * scale)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel("Xiaomi Smart Band 11 watchface preview")
    }
}

/// Card modello rapido con vera miniatura renderizzata.
struct PresetThumbnailCard: View {
    let preset: WatchfaceDesign
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 6) {
                Image(uiImage: WatchfaceRenderer.renderPreviewImage(design: preset, photo: nil, isAOD: false))
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 44, height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: isSelected ? 2.5 : 1)
                    )
                    .shadow(color: isSelected ? Color.accentColor.opacity(0.35) : .clear, radius: 6, y: 2)
                    .accessibilityHidden(true)

                Text(preset.title)
                    .font(.caption2.weight(isSelected ? .semibold : .regular))
                    .foregroundColor(isSelected ? .accentColor : .primary)
                    .lineLimit(1)
                    .frame(width: 68)
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .frame(minWidth: 44, minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.10) : Color.clear)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: preset.title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Tessera visuale per il selettore dei 4 slot widget.
struct MetricSlotBadge: View {
    let slot: WatchfaceMetricSlot
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 8) {
                Image(systemName: iconName(for: slot.kind))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(slot.kind == .none ? .secondary : slot.color.swiftUIColor)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(slot.kind.displayName)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(slot.kind == .none ? LocalizedStringKey("Empty") : (slot.kind.supportsProgressGraphic ? LocalizedStringKey(slot.style.displayName) : LocalizedStringKey("Icon")))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color(.secondarySystemGroupedBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(isSelected ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: isSelected ? 1.8 : 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Slot \(slot.id + 1), \(slot.kind.displayName)")
        .accessibilityValue(slotValueText)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var slotValueText: Text {
        if slot.kind == .none {
            return Text("Empty")
        }
        if slot.kind.supportsProgressGraphic {
            return Text(LocalizedStringKey(slot.style.displayName))
        }
        return Text("Icon")
    }

    private func iconName(for kind: WatchfaceMetricKind) -> String {
        switch kind {
        case .none: return "plus.circle.dashed"
        case .steps: return "figure.walk"
        case .heartRate: return "heart.fill"
        case .battery: return "battery.75"
        case .calories: return "flame.fill"
        case .spo2: return "drop.fill"
        case .stress: return "waveform.path.ecg"
        case .sleepScore: return "moon.stars.fill"
        case .standing: return "figure.stand"
        case .temperature: return "thermometer.medium"
        case .weather: return "cloud.sun.fill"
        }
    }
}

/// Blocco stato vuoto compatibile con iOS 16+.
struct EmptyStateBlock: View {
    let icon: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundColor(.secondary)
                .accessibilityHidden(true)
            Text(title)
                .font(.subheadline.weight(.semibold))
            Text(message)
                .font(.caption)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}

/// Banner toast temporaneo non invasivo.
struct ToastBanner: View {
    let message: String
    var icon: String = "checkmark.circle.fill"
    var color: Color = SemanticTone.green.color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundColor(color)
                .accessibilityHidden(true)
            Text(message)
                .font(.caption.weight(.medium))
                .lineLimit(2)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .combine)
    }
}
