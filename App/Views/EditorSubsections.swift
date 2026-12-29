import BandKit
import PhotosUI
import SwiftUI
import UIKit

enum EditorCategory: String, CaseIterable, Identifiable {
    case background = "Background"
    case clock = "Clock"
    case date = "Date"
    case widgets = "Widgets"
    case aod = "AOD"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .background: return "photo.fill"
        case .clock: return "clock.fill"
        case .date: return "calendar"
        case .widgets: return "square.grid.2x2.fill"
        case .aod: return "moon.fill"
        }
    }
}

struct EditorColorControl: View {
    let title: LocalizedStringKey
    let swatches: [WatchfaceRGBColor]
    let selected: WatchfaceRGBColor
    let onSelect: (WatchfaceRGBColor) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Text(selected.hexString)
                    .font(.caption2.monospaced())
                    .foregroundColor(.secondary)
                ColorPicker(
                    selection: Binding(
                        get: { selected.swiftUIColor },
                        set: { onSelect(WatchfaceRGBColor.from($0)) }
                    ),
                    supportsOpacity: false
                ) {
                    Text(title)
                }
                .labelsHidden()
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityLabel(Text(title))
                .accessibilityValue(selected.hexString)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(swatches, id: \.hexString) { color in
                        Button {
                            Haptics.selection()
                            onSelect(color)
                        } label: {
                            Circle()
                                .fill(color.swiftUIColor)
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle()
                                        .stroke(
                                            selected == color ? Color.accentColor : Color.primary.opacity(0.28),
                                            lineWidth: selected == color ? 3 : 1
                                        )
                                )
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: color.hexString))
                        .accessibilityAddTraits(selected == color ? .isSelected : [])
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

struct EditorIntSlider: View {
    let label: LocalizedStringKey
    let value: Int
    let range: ClosedRange<Int>
    let unit: String
    let onChange: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.caption)
                Spacer()
                Text("\(value) \(unit)")
                    .font(.caption.monospaced().weight(.medium))
                    .foregroundColor(.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
            }
            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { onChange(Int(round($0))) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: 1
            )
            .accessibilityLabel(Text(label))
            .accessibilityValue("\(value) \(unit)")
        }
    }
}

struct EditorBackgroundSection: View {
    @Binding var design: WatchfaceDesign
    @Binding var selectedPhotoItem: PhotosPickerItem?
    let hasPhoto: Bool

    var body: some View {
        Section("Background") {
            Picker(
                "Background type",
                selection: Binding(
                    get: { design.backgroundMode },
                    set: { Haptics.selection(); design = design.updating(backgroundMode: $0) }
                )
            ) {
                ForEach(WatchfaceBackgroundMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if design.backgroundMode == .photo {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Label(hasPhoto ? LocalizedStringKey("Change background photo") : LocalizedStringKey("Choose photo from Library"), systemImage: "photo.on.rectangle")
                        .fontWeight(.medium)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Zoom").font(.caption)
                        Spacer()
                        Text(String(format: "%.2fx", design.photoZoom)).font(.caption.monospaced()).foregroundColor(.secondary)
                    }
                    Slider(value: Binding(get: { design.photoZoom }, set: { design = design.updating(photoZoom: $0) }), in: 1.0...2.5)
                        .accessibilityLabel("Zoom")
                        .accessibilityValue(String(format: "%.2fx", design.photoZoom))
                }
                EditorIntSlider(label: "Vertical offset", value: design.photoOffsetY, range: -120...120, unit: "px") {
                    design = design.updating(photoOffsetY: $0)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Blur").font(.caption)
                        Spacer()
                        Text("\(Int(design.photoBlur))").font(.caption.monospaced()).foregroundColor(.secondary)
                    }
                    Slider(value: Binding(get: { design.photoBlur }, set: { design = design.updating(photoBlur: $0) }), in: 0...12)
                        .accessibilityLabel("Blur")
                        .accessibilityValue("\(Int(design.photoBlur))")
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text("Dimming").font(.caption)
                        Spacer()
                        Text("\(Int(design.dimOpacity * 100))%").font(.caption.monospaced()).foregroundColor(.secondary)
                    }
                    Slider(value: Binding(get: { design.dimOpacity }, set: { design = design.updating(dimOpacity: $0) }), in: 0...0.8)
                        .accessibilityLabel("Dimming")
                        .accessibilityValue("\(Int(design.dimOpacity * 100))%")
                }
            } else {
                if design.backgroundMode == .gradient {
                    Picker(
                        "Gradient direction",
                        selection: Binding(
                            get: { design.gradientStyle },
                            set: { Haptics.selection(); design = design.updating(gradientStyle: $0) }
                        )
                    ) {
                        ForEach(WatchfaceBackgroundGradientStyle.allCases) { s in
                            Text(s.displayName).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                EditorColorControl(
                    title: design.backgroundMode == .gradient ? "Primary color" : "Background color",
                    swatches: WatchfaceRGBColor.backgroundPresets,
                    selected: design.backgroundColor
                ) { design = design.updating(backgroundColor: $0) }

                if design.backgroundMode == .gradient {
                    EditorColorControl(
                        title: "Secondary color",
                        swatches: WatchfaceRGBColor.backgroundPresets,
                        selected: design.backgroundBottomColor
                    ) { design = design.updating(backgroundBottomColor: $0) }
                }
            }
        }
    }
}

struct EditorClockSection: View {
    @Binding var design: WatchfaceDesign

    var body: some View {
        Group {
            Section("Clock Style") {
                Picker("Layout", selection: Binding(get: { design.timeLayout }, set: { Haptics.selection(); design = design.updating(timeLayout: $0) })) {
                    ForEach(WatchfaceTimeLayout.allCases) { l in Text(l.displayName).tag(l) }
                }
                .pickerStyle(.segmented)

                Picker("Font", selection: Binding(get: { design.fontStyle }, set: { design = design.updating(fontStyle: $0) })) {
                    ForEach(WatchfaceFontStyle.allCases) { f in Text(f.displayName).tag(f) }
                }

                Picker("Weight", selection: Binding(get: { design.fontWeight }, set: { design = design.updating(fontWeight: $0) })) {
                    ForEach(WatchfaceFontWeight.allCases) { w in Text(w.displayName).tag(w) }
                }

                if design.timeLayout == .horizontal || design.timeLayout == .stacked {
                    Toggle("12-hour format", isOn: Binding(get: { design.use12Hour }, set: { design = design.updating(use12Hour: $0) }))
                    if design.use12Hour && design.timeLayout == .horizontal {
                        Toggle("Show AM / PM", isOn: Binding(get: { design.showAmPm }, set: { design = design.updating(showAmPm: $0) }))
                    }
                }

                if design.timeLayout == .horizontal || design.timeLayout == .hybrid {
                    Picker("Separator", selection: Binding(get: { design.timeSeparator }, set: { design = design.updating(timeSeparator: $0) })) {
                        ForEach(WatchfaceTimeSeparator.allCases) { s in Text(s.displayName).tag(s) }
                    }
                    if design.timeSeparator != .space {
                        Toggle("Blinking separator", isOn: Binding(get: { design.blinkSeparator }, set: { design = design.updating(blinkSeparator: $0) }))
                    }
                }

                Toggle("Subtle shadow for readability", isOn: Binding(get: { design.textShadow }, set: { design = design.updating(textShadow: $0) }))

                EditorIntSlider(label: "Size", value: design.timeSize, range: 28...76, unit: "px") {
                    design = design.updating(timeSize: $0)
                }
                EditorIntSlider(label: "Y Position", value: design.timeY, range: 72...400, unit: "px") {
                    design = design.updating(timeY: $0)
                }
            }

            Section {
                Toggle(isOn: Binding(
                    get: { design.showSeconds },
                    set: { Haptics.selection(); design = design.updating(showSeconds: $0) }
                )) {
                    Label("Show seconds", systemImage: "stopwatch.fill")
                        .fontWeight(.semibold)
                }

                if design.showSeconds {
                    if design.timeLayout == .horizontal {
                        Picker("Seconds style", selection: Binding(
                            get: { design.secondsStyle },
                            set: { Haptics.selection(); design = design.updating(secondsStyle: $0) }
                        )) {
                            ForEach(WatchfaceSecondsStyle.allCases) { style in
                                Text(style.displayName).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    if design.timeLayout == .analog || design.timeLayout == .hybrid {
                        Picker("Second hand motion", selection: Binding(
                            get: { design.secondsMotion },
                            set: { Haptics.selection(); design = design.updating(secondsMotion: $0) }
                        )) {
                            ForEach(WatchfaceSecondsMotion.allCases) { motion in
                                Text(motion.displayName).tag(motion)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    EditorColorControl(
                        title: "Seconds color",
                        swatches: WatchfaceRGBColor.accentPresets,
                        selected: design.effectiveSecondsColor
                    ) { design = design.updating(secondsColor: .some($0)) }
                }
            } header: {
                Text("Seconds")
            } footer: {
                Text("Supported in all layouts (Row HH:MM:SS, 3-row Stacked, Analog/Hybrid second hand). Automatically hidden on Always-On Display to save battery.")
            }

            Section("Clock Colors") {
                EditorColorControl(title: "Hour color", swatches: WatchfaceRGBColor.accentPresets, selected: design.timeColor) {
                    design = design.updating(timeColor: $0)
                }
                Toggle(
                    "Separate color for minutes",
                    isOn: Binding(
                        get: { design.minuteColor != nil },
                        set: { enabled in design = design.updating(minuteColor: .some(enabled ? design.accentColor : nil)) }
                    )
                )
                if let minColor = design.minuteColor {
                    EditorColorControl(title: "Minutes color", swatches: WatchfaceRGBColor.accentPresets, selected: minColor) {
                        design = design.updating(minuteColor: .some($0))
                    }
                }
                EditorColorControl(title: "Accent color (ticks / AM-PM)", swatches: WatchfaceRGBColor.accentPresets, selected: design.accentColor) {
                    design = design.updating(accentColor: $0)
                }
            }
        }
    }
}

struct EditorWidgetsSection: View {
    @Binding var design: WatchfaceDesign
    @State private var selectedSlotIndex = 0

    private let gridColumns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        Section("Layout & Slots") {
            HStack(spacing: 8) {
                Button {
                    Haptics.light()
                    design = design.applyGrid2x2Layout()
                } label: {
                    Text("2×2 Grid").frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)

                Button {
                    Haptics.light()
                    design = design.applyCenteredLayout()
                } label: {
                    Text("Centered").frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)

                Button {
                    Haptics.light()
                    design = design.applyCompactBottomLayout()
                } label: {
                    Text("Compact").frame(minHeight: 30)
                }
                .buttonStyle(.bordered)
                .frame(minHeight: 44)
            }
            .font(.caption)

            LazyVGrid(columns: gridColumns, spacing: 8) {
                ForEach(design.slots) { slot in
                    MetricSlotBadge(slot: slot, isSelected: selectedSlotIndex == slot.id) {
                        Haptics.selection()
                        selectedSlotIndex = slot.id
                    }
                }
            }
            .padding(.vertical, 4)
        }

        if let slot = design.slots.first(where: { $0.id == selectedSlotIndex }) {
            Section("Configure Slot \(slot.id + 1)") {
                Picker("Metric", selection: Binding(
                    get: { slot.kind },
                    set: { Haptics.selection(); design = design.updatingSlot(slot.updating(kind: $0)) }
                )) {
                    ForEach(WatchfaceMetricKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }

                if slot.kind != .none {
                    if slot.kind.supportsProgressGraphic {
                        Picker("Display style", selection: Binding(
                            get: { slot.style },
                            set: { Haptics.selection(); design = design.updatingSlot(slot.updating(style: $0)) }
                        )) {
                            ForEach(WatchfaceMetricDisplayStyle.allCases) { style in
                                Text(style.displayName).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    EditorColorControl(title: "Widget color", swatches: WatchfaceRGBColor.accentPresets, selected: slot.color) {
                        design = design.updatingSlot(slot.updating(color: $0))
                    }
                    EditorIntSlider(label: "Size", value: slot.size, range: 14...72, unit: "px") {
                        design = design.updatingSlot(slot.updating(size: $0))
                    }
                    EditorIntSlider(label: "X Position", value: slot.x, range: 32...180, unit: "px") {
                        design = design.updatingSlot(slot.updating(x: $0))
                    }
                    EditorIntSlider(label: "Y Position", value: slot.y, range: 52...472, unit: "px") {
                        design = design.updatingSlot(slot.updating(y: $0))
                    }
                }
            }
        }
    }
}

extension WatchfaceRGBColor {
    var swiftUIColor: Color {
        Color(red: Double(red) / 255.0, green: Double(green) / 255.0, blue: Double(blue) / 255.0)
    }

    static func from(_ color: Color) -> WatchfaceRGBColor {
        let ui = UIColor(color)
        var r: CGFloat = 1, g: CGFloat = 1, b: CGFloat = 1, a: CGFloat = 1
        if !ui.getRed(&r, green: &g, blue: &b, alpha: &a),
           let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let converted = ui.cgColor.converted(to: srgb, intent: .defaultIntent, options: nil),
           let comps = converted.components,
           comps.count >= 3 {
            r = comps[0]
            g = comps[1]
            b = comps[2]
        }
        return WatchfaceRGBColor(
            red: UInt8(min(255, max(0, Int(round(r * 255))))),
            green: UInt8(min(255, max(0, Int(round(g * 255))))),
            blue: UInt8(min(255, max(0, Int(round(b * 255)))))
        )
    }
}
