import BandKit
import PhotosUI
import SwiftUI
import UIKit

struct EditorView: View {
    @ObservedObject var viewModel: BandViewModel

    @State private var design = WatchfaceDesign.oceanGradient
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedPhotoImage: UIImage?
    @State private var showSafeAreaGuide = true
    @State private var exportedURL: URL?
    @State private var lastCompileSummary: String?
    @State private var localError: String?

    var body: some View {
        Form {
            previewSection
            presetsSection
            backgroundSection
            timeSection
            dateSection
            stepsSection
            batterySection
            actionsSection
        }
        .navigationTitle("Editor Watchface")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: selectedPhotoItem) { newItem in
            loadPhoto(from: newItem)
        }
    }

    private var previewSection: some View {
        Section {
            VStack(spacing: 10) {
                ZStack {
                    Image(uiImage: WatchfaceRenderer.renderPreviewImage(design: design, photo: selectedPhotoImage))
                        .resizable()
                        .interpolation(.high)
                        .frame(width: CGFloat(WatchfaceDesign.width), height: CGFloat(WatchfaceDesign.height))
                        .clipShape(RoundedRectangle(cornerRadius: CGFloat(WatchfaceDesign.cornerRadius), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: CGFloat(WatchfaceDesign.cornerRadius), style: .continuous)
                                .stroke(Color.secondary.opacity(0.6), lineWidth: 2)
                        )

                    if showSafeAreaGuide {
                        RoundedRectangle(cornerRadius: CGFloat(WatchfaceDesign.cornerRadius), style: .continuous)
                            .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                            .foregroundColor(.yellow.opacity(0.7))
                            .frame(width: CGFloat(WatchfaceDesign.width) - 8, height: CGFloat(WatchfaceDesign.height) - 8)
                    }
                }
                .scaleEffect(0.78)
                .frame(height: CGFloat(WatchfaceDesign.height) * 0.78)

                Text("Anteprima esatta 212×520 px · R=106 (valori di esempio)")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Toggle("Guida bordi capsule", isOn: $showSafeAreaGuide)
                    .font(.footnote)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
        }
    }

    private var presetsSection: some View {
        Section("Stile e Titolo") {
            TextField(
                "Titolo watchface",
                text: Binding(
                    get: { design.title },
                    set: { design = design.updating(title: $0) }
                )
            )
            .textInputAutocapitalization(.words)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    presetButton("Ocean", preset: .oceanGradient)
                    presetButton("Minimal Dark", preset: .minimalDark)
                    presetButton("Neon Sport", preset: .neonSport)
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var backgroundSection: some View {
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
                    Label(selectedPhotoImage == nil ? "Scegli foto da Libreria" : "Cambia foto", systemImage: "photo")
                }
                Slider(
                    value: Binding(
                        get: { design.dimOpacity },
                        set: { design = design.updating(dimOpacity: $0) }
                    ),
                    in: 0.0...0.75
                ) {
                    Text("Oscuramento")
                }
                Text("Oscuramento sfondo: \(Int(design.dimOpacity * 100))%")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                colorRow(
                    title: design.backgroundMode == .gradient ? "Colore superiore" : "Colore sfondo",
                    colors: WatchfaceRGBColor.backgroundPresets,
                    selected: design.backgroundColor
                ) { design = design.updating(backgroundColor: $0) }

                if design.backgroundMode == .gradient {
                    colorRow(
                        title: "Colore inferiore",
                        colors: WatchfaceRGBColor.backgroundPresets,
                        selected: design.backgroundBottomColor
                    ) { design = design.updating(backgroundBottomColor: $0) }
                }
            }
        }
    }

    private var timeSection: some View {
        Section("Ora (HH:MM)") {
            colorRow(
                title: "Colore ora",
                colors: WatchfaceRGBColor.accentPresets,
                selected: design.timeColor
            ) { design = design.updating(timeColor: $0) }

            intSliderRow(
                label: "Dimensione",
                value: design.timeSize,
                range: 36...74,
                unit: "px"
            ) { design = design.updating(timeSize: $0) }

            intSliderRow(
                label: "Posizione Y",
                value: design.timeY,
                range: 72...420,
                unit: "px"
            ) { design = design.updating(timeY: $0) }
        }
    }

    private var dateSection: some View {
        Section("Data") {
            Toggle(
                "Mostra data (GG/MM)",
                isOn: Binding(
                    get: { design.showDate },
                    set: { design = design.updating(showDate: $0) }
                )
            )
            if design.showDate {
                Toggle(
                    "Includi giorno settimana (DOM..SAB)",
                    isOn: Binding(
                        get: { design.showWeekday },
                        set: { design = design.updating(showWeekday: $0) }
                    )
                )
                colorRow(
                    title: "Colore data",
                    colors: WatchfaceRGBColor.accentPresets,
                    selected: design.dateColor
                ) { design = design.updating(dateColor: $0) }

                intSliderRow(
                    label: "Dimensione",
                    value: design.dateSize,
                    range: 14...28,
                    unit: "px"
                ) { design = design.updating(dateSize: $0) }

                intSliderRow(
                    label: "Posizione Y",
                    value: design.dateY,
                    range: 52...456,
                    unit: "px"
                ) { design = design.updating(dateY: $0) }
            }
        }
    }

    private var stepsSection: some View {
        Section("Passi") {
            Toggle(
                "Mostra passi",
                isOn: Binding(
                    get: { design.showSteps },
                    set: { design = design.updating(showSteps: $0) }
                )
            )
            if design.showSteps {
                colorRow(
                    title: "Colore passi",
                    colors: WatchfaceRGBColor.accentPresets,
                    selected: design.stepsColor
                ) { design = design.updating(stepsColor: $0) }

                intSliderRow(
                    label: "Dimensione",
                    value: design.stepsSize,
                    range: 16...32,
                    unit: "px"
                ) { design = design.updating(stepsSize: $0) }

                intSliderRow(
                    label: "Posizione Y",
                    value: design.stepsY,
                    range: 72...456,
                    unit: "px"
                ) { design = design.updating(stepsY: $0) }
            }
        }
    }

    private var batterySection: some View {
        Section("Batteria") {
            Toggle(
                "Mostra batteria (%)",
                isOn: Binding(
                    get: { design.showBattery },
                    set: { design = design.updating(showBattery: $0) }
                )
            )
            if design.showBattery {
                colorRow(
                    title: "Colore batteria",
                    colors: WatchfaceRGBColor.accentPresets,
                    selected: design.batteryColor
                ) { design = design.updating(batteryColor: $0) }

                intSliderRow(
                    label: "Dimensione",
                    value: design.batterySize,
                    range: 16...32,
                    unit: "px"
                ) { design = design.updating(batterySize: $0) }

                intSliderRow(
                    label: "Posizione Y",
                    value: design.batteryY,
                    range: 72...456,
                    unit: "px"
                ) { design = design.updating(batteryY: $0) }
            }
        }
    }

    private var actionsSection: some View {
        Section("Compila e Installa") {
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

            if let summary = lastCompileSummary {
                Text(summary)
                    .font(.caption.monospaced())
                    .foregroundColor(.secondary)
            }
            if let error = localError {
                Text(error)
                    .font(.footnote)
                    .foregroundColor(.red)
            }

            Button {
                generateAndInstall()
            } label: {
                Label("Genera e Installa sul Band", systemImage: "arrow.up.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(viewModel.isBusy || !viewModel.isAuthenticated)

            if !viewModel.isAuthenticated {
                Text("Connettiti e autenticati nella schermata principale per installare sul Band.")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            Button {
                exportBinary()
            } label: {
                Label("Prepara file .bin", systemImage: "hammer")
            }
            .disabled(viewModel.isBusy)

            if let url = exportedURL {
                ShareLink(item: url) {
                    Label("Condividi / Salva .bin", systemImage: "square.and.arrow.up")
                }
            }
        }
    }

    // MARK: - Subviews & Actions

    private func presetButton(_ label: String, preset: WatchfaceDesign) -> some View {
        Button(label) {
            design = preset.updating(backgroundMode: design.backgroundMode == .photo && selectedPhotoImage != nil ? .photo : preset.backgroundMode)
        }
        .buttonStyle(.bordered)
        .font(.caption)
    }

    private func colorRow(
        title: String,
        colors: [WatchfaceRGBColor],
        selected: WatchfaceRGBColor,
        onSelect: @escaping (WatchfaceRGBColor) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            HStack(spacing: 10) {
                ForEach(colors, id: \.hexString) { color in
                    Button {
                        onSelect(color)
                    } label: {
                        Circle()
                            .fill(Color(red: Double(color.red) / 255.0, green: Double(color.green) / 255.0, blue: Double(color.blue) / 255.0))
                            .frame(width: 26, height: 26)
                            .overlay(
                                Circle()
                                    .stroke(selected == color ? Color.accentColor : Color.secondary.opacity(0.4), lineWidth: selected == color ? 3 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.vertical, 2)
    }

    private func intSliderRow(
        label: String,
        value: Int,
        range: ClosedRange<Int>,
        unit: String,
        onChange: @escaping (Int) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label)
                    .font(.caption)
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

    private func loadPhoto(from item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                selectedPhotoImage = image
                design = design.updating(backgroundMode: .photo)
                localError = nil
            } else {
                localError = "Impossibile caricare la foto selezionata."
            }
        }
    }

    private func exportBinary() {
        localError = nil
        do {
            let artifact = try WatchfaceRenderer.compile(design: design, photo: selectedPhotoImage)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("band11_\(artifact.info.id).bin")
            try artifact.data.write(to: url, options: .atomic)
            exportedURL = url
            let kb = Double(artifact.info.fileSize) / 1024.0
            lastCompileSummary = String(format: "Generato ID %@ · %.1f KB", artifact.info.id, kb)
            viewModel.recordCompiledWatchface(artifact)
        } catch {
            localError = error.localizedDescription
        }
    }

    private func generateAndInstall() {
        localError = nil
        do {
            let artifact = try WatchfaceRenderer.compile(design: design, photo: selectedPhotoImage)
            let kb = Double(artifact.info.fileSize) / 1024.0
            lastCompileSummary = String(format: "Compilato ID %@ · %.1f KB", artifact.info.id, kb)
            viewModel.installCompiledWatchface(artifact)
        } catch {
            localError = error.localizedDescription
        }
    }
}
