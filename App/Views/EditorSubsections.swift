import BandKit
import PhotosUI
import SwiftUI
import UIKit

enum EditorCategory: String, CaseIterable, Identifiable {
    case background = "Sfondo"
    case clock = "Orologio"
    case date = "Data"
    case widgets = "Widget"
    case aod = "AOD"
    var id: String { rawValue }
}

struct EditorColorControl: View {
    let title: String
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
                ColorPicker(
                    "",
                    selection: Binding(
                        get: { selected.swiftUIColor },
                        set: { onSelect(WatchfaceRGBColor.from($0)) }
                    ),
                    supportsOpacity: false
                )
                .labelsHidden()
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(swatches, id: \.hexString) { color in
                        Button {
                            onSelect(color)
                        } label: {
                            Circle()
                                .fill(color.swiftUIColor)
                                .frame(width: 26, height: 26)
                                .overlay(
                                    Circle()
                                        .stroke(
                                            selected == color ? Color.accentColor : Color.secondary.opacity(0.4),
                                            lineWidth: selected == color ? 3 : 1
                                        )
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }
}

struct EditorIntSlider: View {
    let label: String
    let value: Int
    let range: ClosedRange<Int>
    let unit: String
    let onChange: (Int) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.caption)
                Spacer()
                Text("\(value) \(unit)")
                    .font(.caption.monospaced())
                    .foregroundColor(.secondary)
            }
            Slider(
                value: Binding(
                    get: { Double(value) },
                    set: { onChange(Int(round($0))) }
                ),
                in: Double(range.lowerBound)...Double(range.upperBound),
                step: 1
            )
        }
    }
}

struct EditorBackgroundSection: View {
    @Binding var design: WatchfaceDesign
    @Binding var selectedPhotoItem: PhotosPickerItem?
    let hasPhoto: Bool

    var body: some View {
        Section("Sfondo") {
            Picker(
                "Tipo sfondo",
                selection: Binding(
                    get: { design.backgroundMode },
                    set: { design = design.updating(backgroundMode: $0) }
                )
            ) {
                ForEach(WatchfaceBackgroundMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)

            if design.backgroundMode == .photo {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Label(hasPhoto ? "Cambia foto" : "Scegli foto da Libreria", systemImage: "photo.on.rectangle")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Zoom: \(String(format: "%.2fx", design.photoZoom))").font(.caption)
                    Slider(value: Binding(get: { design.photoZoom }, set: { design = design.updating(photoZoom: $0) }), in: 1.0...2.5)
                }
                EditorIntSlider(label: "Spostamento verticale", value: design.photoOffsetY, range: -120...120, unit: "px") {
                    design = design.updating(photoOffsetY: $0)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sfocatura: \(Int(design.photoBlur))").font(.caption)
                    Slider(value: Binding(get: { design.photoBlur }, set: { design = design.updating(photoBlur: $0) }), in: 0...12)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Oscuramento: \(Int(design.dimOpacity * 100))%").font(.caption)
                    Slider(value: Binding(get: { design.dimOpacity }, set: { design = design.updating(dimOpacity: $0) }), in: 0...0.8)
                }
            } else {
                if design.backgroundMode == .gradient {
                    Picker(
                        "Direzione gradiente",
                        selection: Binding(
                            get: { design.gradientStyle },
                            set: { design = design.updating(gradientStyle: $0) }
                        )
                    ) {
                        ForEach(WatchfaceBackgroundGradientStyle.allCases) { s in
                            Text(s.displayName).tag(s)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                EditorColorControl(
                    title: design.backgroundMode == .gradient ? "Colore principale" : "Colore sfondo",
                    swatches: WatchfaceRGBColor.backgroundPresets,
                    selected: design.backgroundColor
                ) { design = design.updating(backgroundColor: $0) }

                if design.backgroundMode == .gradient {
                    EditorColorControl(
                        title: "Colore secondario",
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
        Section("Stile Orologio") {
            Picker("Layout", selection: Binding(get: { design.timeLayout }, set: { design = design.updating(timeLayout: $0) })) {
                ForEach(WatchfaceTimeLayout.allCases) { l in Text(l.displayName).tag(l) }
            }
            .pickerStyle(.segmented)

            Picker("Carattere", selection: Binding(get: { design.fontStyle }, set: { design = design.updating(fontStyle: $0) })) {
                ForEach(WatchfaceFontStyle.allCases) { f in Text(f.displayName).tag(f) }
            }

            Picker("Spessore", selection: Binding(get: { design.fontWeight }, set: { design = design.updating(fontWeight: $0) })) {
                ForEach(WatchfaceFontWeight.allCases) { w in Text(w.displayName).tag(w) }
            }

            if design.timeLayout == .horizontal || design.timeLayout == .stacked {
                Toggle("Formato 12 ore", isOn: Binding(get: { design.use12Hour }, set: { design = design.updating(use12Hour: $0) }))
                if design.use12Hour && design.timeLayout == .horizontal {
                    Toggle("Mostra AM / PM", isOn: Binding(get: { design.showAmPm }, set: { design = design.updating(showAmPm: $0) }))
                }
            }

            if design.timeLayout != .stacked {
                Toggle("Mostra secondi", isOn: Binding(get: { design.showSeconds }, set: { design = design.updating(showSeconds: $0) }))
            }

            if design.timeLayout == .horizontal || design.timeLayout == .hybrid {
                Picker("Separatore", selection: Binding(get: { design.timeSeparator }, set: { design = design.updating(timeSeparator: $0) })) {
                    ForEach(WatchfaceTimeSeparator.allCases) { s in Text(s.displayName).tag(s) }
                }
                if design.timeSeparator != .space {
                    Toggle("Separatore lampeggiante", isOn: Binding(get: { design.blinkSeparator }, set: { design = design.updating(blinkSeparator: $0) }))
                }
            }

            Toggle("Ombra leggera per leggibilità", isOn: Binding(get: { design.textShadow }, set: { design = design.updating(textShadow: $0) }))

            EditorColorControl(title: "Colore ora", swatches: WatchfaceRGBColor.accentPresets, selected: design.timeColor) {
                design = design.updating(timeColor: $0)
            }

            Toggle(
                "Colore diverso per i minuti",
                isOn: Binding(
                    get: { design.minuteColor != nil },
                    set: { enabled in design = design.updating(minuteColor: .some(enabled ? design.accentColor : nil)) }
                )
            )
            if let minColor = design.minuteColor {
                EditorColorControl(title: "Colore minuti", swatches: WatchfaceRGBColor.accentPresets, selected: minColor) {
                    design = design.updating(minuteColor: .some($0))
                }
            }

            EditorColorControl(title: "Colore accento (secondi / tacche)", swatches: WatchfaceRGBColor.accentPresets, selected: design.accentColor) {
                design = design.updating(accentColor: $0)
            }

            EditorIntSlider(label: "Dimensione", value: design.timeSize, range: 28...76, unit: "px") {
                design = design.updating(timeSize: $0)
            }
            EditorIntSlider(label: "Posizione Y", value: design.timeY, range: 72...400, unit: "px") {
                design = design.updating(timeY: $0)
            }
        }
    }
}

struct EditorWidgetsSection: View {
    @Binding var design: WatchfaceDesign
    @State private var selectedSlotIndex = 0

    var body: some View {
        Section("Widget e Metriche") {
            HStack(spacing: 8) {
                Button("Griglia 2×2") { design = design.applyGrid2x2Layout() }
                    .buttonStyle(.bordered)
                Button("Centrato") { design = design.applyCenteredLayout() }
                    .buttonStyle(.bordered)
                Button("Compatto") { design = design.applyCompactBottomLayout() }
                    .buttonStyle(.bordered)
            }
            .font(.caption)

            Picker("Slot", selection: $selectedSlotIndex) {
                ForEach(0..<4, id: \.self) { idx in
                    Text("Slot \(idx + 1)").tag(idx)
                }
            }
            .pickerStyle(.segmented)

            if selectedSlotIndex < design.slots.count {
                let slot = design.slots[selectedSlotIndex]
                Picker("Metrica", selection: Binding(
                    get: { slot.kind },
                    set: { design = design.updatingSlot(slot.updating(kind: $0)) }
                )) {
                    ForEach(WatchfaceMetricKind.allCases) { kind in
                        Text(kind.displayName).tag(kind)
                    }
                }

                if slot.kind != .none {
                    if slot.kind.supportsProgressGraphic {
                        Picker("Stile visualizzazione", selection: Binding(
                            get: { slot.style },
                            set: { design = design.updatingSlot(slot.updating(style: $0)) }
                        )) {
                            ForEach(WatchfaceMetricDisplayStyle.allCases) { style in
                                Text(style.displayName).tag(style)
                            }
                        }
                        .pickerStyle(.segmented)
                    }

                    EditorColorControl(title: "Colore widget", swatches: WatchfaceRGBColor.accentPresets, selected: slot.color) {
                        design = design.updatingSlot(slot.updating(color: $0))
                    }
                    EditorIntSlider(label: "Dimensione", value: slot.size, range: 14...72, unit: "px") {
                        design = design.updatingSlot(slot.updating(size: $0))
                    }
                    EditorIntSlider(label: "Posizione X", value: slot.x, range: 32...180, unit: "px") {
                        design = design.updatingSlot(slot.updating(x: $0))
                    }
                    EditorIntSlider(label: "Posizione Y", value: slot.y, range: 52...472, unit: "px") {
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
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return WatchfaceRGBColor(
            red: UInt8(min(255, max(0, Int(round(r * 255))))),
            green: UInt8(min(255, max(0, Int(round(g * 255))))),
            blue: UInt8(min(255, max(0, Int(round(b * 255)))))
        )
    }
}
