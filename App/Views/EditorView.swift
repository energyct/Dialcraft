import BandKit
import PhotosUI
import SwiftUI
import UIKit

struct EditorView: View {
    @ObservedObject var viewModel: BandViewModel
    let onRequestBandTab: () -> Void

    @State private var design = WatchfaceDesign.oceanDigital
    @State private var selectedCategory: EditorCategory = .background
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedPhotoImage: UIImage?
    @State private var previewAOD = false
    @State private var showSafeAreaGuide = true
    @State private var showLibrarySheet = false
    @State private var exportedURL: URL?
    @State private var lastCompileSummary: String?
    @State private var localError: String?

    var body: some View {
        Form {
            previewSection
            presetsAndTitleSection
            categoryPickerSection
            activeCategorySection
            actionsSection
        }
        .navigationTitle("Band11Face Studio")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showLibrarySheet = true
                } label: {
                    Label("Libreria", systemImage: "square.grid.2x2")
                }
            }
        }
        .onChange(of: selectedPhotoItem) { newItem in
            loadPhoto(from: newItem)
        }
        .sheet(isPresented: $showLibrarySheet) {
            SavedDesignsSheet(
                viewModel: viewModel,
                onSelect: { saved in
                    design = saved.design
                    selectedPhotoImage = viewModel.loadPhotoForDesign(saved)
                    showLibrarySheet = false
                }
            )
        }
    }

    private var previewSection: some View {
        Section {
            VStack(spacing: 10) {
                if design.enableAOD {
                    Picker("Anteprima", selection: $previewAOD) {
                        Text("Normale").tag(false)
                        Text("Always-On").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                }

                let img = WatchfaceRenderer.renderPreviewImage(
                    design: design,
                    photo: selectedPhotoImage,
                    isAOD: previewAOD && design.enableAOD
                )
                ZStack {
                    Image(uiImage: img)
                        .resizable()
                        .interpolation(.high)
                        .frame(width: CGFloat(WatchfaceDesign.width), height: CGFloat(WatchfaceDesign.height))
                        .clipShape(RoundedRectangle(cornerRadius: CGFloat(WatchfaceDesign.cornerRadius), style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: CGFloat(WatchfaceDesign.cornerRadius), style: .continuous)
                                .stroke(Color.secondary.opacity(0.6), lineWidth: 2.5)
                        )
                    if showSafeAreaGuide {
                        RoundedRectangle(cornerRadius: CGFloat(WatchfaceDesign.cornerRadius), style: .continuous)
                            .stroke(style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
                            .foregroundColor(.yellow.opacity(0.7))
                            .frame(width: CGFloat(WatchfaceDesign.width) - 8, height: CGFloat(WatchfaceDesign.height) - 8)
                    }
                }
                .scaleEffect(0.72)
                .frame(height: CGFloat(WatchfaceDesign.height) * 0.72)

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

    private var presetsAndTitleSection: some View {
        Section("Nome e Modelli Rapidi") {
            TextField(
                "Nome watchface",
                text: Binding(get: { design.title }, set: { design = design.updating(title: $0) })
            )
            .textInputAutocapitalization(.words)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(WatchfaceDesign.allPresets, id: \.title) { preset in
                        Button(preset.title) {
                            let keepPhoto = preset.backgroundMode == .photo || (design.backgroundMode == .photo && selectedPhotoImage != nil && preset.title == "Photo Clean")
                            design = keepPhoto ? preset : preset.updating(backgroundMode: preset.backgroundMode)
                            previewAOD = false
                        }
                        .buttonStyle(.bordered)
                        .font(.caption)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    private var categoryPickerSection: some View {
        Section {
            Picker("Categoria", selection: $selectedCategory) {
                ForEach(EditorCategory.allCases) { cat in
                    Text(cat.rawValue).tag(cat)
                }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private var activeCategorySection: some View {
        switch selectedCategory {
        case .background:
            EditorBackgroundSection(
                design: $design,
                selectedPhotoItem: $selectedPhotoItem,
                hasPhoto: selectedPhotoImage != nil
            )
        case .clock:
            EditorClockSection(design: $design)
        case .date:
            dateAndLabelSection
        case .widgets:
            EditorWidgetsSection(design: $design)
        case .aod:
            aodAndStatusSection
        }
    }

    private var dateAndLabelSection: some View {
        Section("Data e Testo Personalizzato") {
            Toggle("Mostra data", isOn: Binding(get: { design.showDate }, set: { design = design.updating(showDate: $0) }))
            if design.showDate {
                Picker("Formato", selection: Binding(get: { design.dateFormat }, set: { design = design.updating(dateFormat: $0) })) {
                    ForEach(WatchfaceDateFormat.allCases) { f in Text(f.displayName).tag(f) }
                }
                Picker("Lingua", selection: Binding(get: { design.dateLanguage }, set: { design = design.updating(dateLanguage: $0) })) {
                    ForEach(WatchfaceDateLanguage.allCases) { l in Text(l.displayName).tag(l) }
                }
                .pickerStyle(.segmented)
                EditorColorControl(title: "Colore data", swatches: WatchfaceRGBColor.accentPresets, selected: design.dateColor) {
                    design = design.updating(dateColor: $0)
                }
                EditorIntSlider(label: "Dimensione data", value: design.dateSize, range: 12...26, unit: "px") {
                    design = design.updating(dateSize: $0)
                }
                EditorIntSlider(label: "Posizione Y data", value: design.dateY, range: 44...460, unit: "px") {
                    design = design.updating(dateY: $0)
                }
            }
            TextField(
                "Etichetta / firma (opzionale, max 20 caratteri)",
                text: Binding(get: { design.customLabel }, set: { design = design.updating(customLabel: String($0.prefix(20))) })
            )
            if !design.customLabel.isEmpty {
                EditorColorControl(title: "Colore etichetta", swatches: WatchfaceRGBColor.accentPresets, selected: design.customLabelColor) {
                    design = design.updating(customLabelColor: $0)
                }
                EditorIntSlider(label: "Dimensione etichetta", value: design.customLabelSize, range: 10...22, unit: "px") {
                    design = design.updating(customLabelSize: $0)
                }
                EditorIntSlider(label: "Posizione Y etichetta", value: design.customLabelY, range: 36...474, unit: "px") {
                    design = design.updating(customLabelY: $0)
                }
            }
        }
    }

    private var aodAndStatusSection: some View {
        Group {
            Section("Always-On Display (OLED)") {
                Toggle("Genera schermata Always-On", isOn: Binding(get: { design.enableAOD }, set: { design = design.updating(enableAOD: $0); if !$0 { previewAOD = false } }))
                if design.enableAOD {
                    Toggle("Mostra data su AOD", isOn: Binding(get: { design.aodShowDate }, set: { design = design.updating(aodShowDate: $0) }))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Luminosità AOD: \(Int(design.aodBrightness * 100))%").font(.caption)
                        Slider(value: Binding(get: { design.aodBrightness }, set: { design = design.updating(aodBrightness: $0) }), in: 0.35...0.85)
                    }
                    Text("La schermata AOD usa sfondo nero puro per risparmiare batteria.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Section("Icone di Stato") {
                Toggle("Avviso Bluetooth scollegato", isOn: Binding(get: { design.showBluetoothOffIcon }, set: { design = design.updating(showBluetoothOffIcon: $0) }))
                Toggle("Modalità Non Disturbare", isOn: Binding(get: { design.showDndIcon }, set: { design = design.updating(showDndIcon: $0) }))
                Toggle("Blocco schermo", isOn: Binding(get: { design.showLockIcon }, set: { design = design.updating(showLockIcon: $0) }))
                EditorColorControl(title: "Colore icone", swatches: WatchfaceRGBColor.accentPresets, selected: design.statusColor) {
                    design = design.updating(statusColor: $0)
                }
                EditorIntSlider(label: "Posizione Y icone", value: design.statusY, range: 28...484, unit: "px") {
                    design = design.updating(statusY: $0)
                }
            }
        }
    }

    private var actionsSection: some View {
        Section("Salva e Installa") {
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
                Text(summary).font(.caption.monospaced()).foregroundColor(.secondary)
            }
            if let error = localError {
                Text(error).font(.footnote).foregroundColor(.red)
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
                Button("Connetti il tuo Band per installare →") {
                    onRequestBandTab()
                }
                .font(.caption)
            }

            Button {
                viewModel.saveDesignToLibrary(design: design, photo: selectedPhotoImage)
            } label: {
                Label("Salva nei miei design", systemImage: "bookmark.fill")
            }

            Button {
                exportBinary()
            } label: {
                Label("Esporta file .bin", systemImage: "hammer")
            }
            .disabled(viewModel.isBusy)

            if let url = exportedURL {
                ShareLink(item: url) {
                    Label("Condividi / Salva .bin", systemImage: "square.and.arrow.up")
                }
            }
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
            lastCompileSummary = String(format: "Generato ID %@ · %.1f KB%@", artifact.info.id, kb, artifact.aodPreview != nil ? " · +AOD" : "")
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
            lastCompileSummary = String(format: "Compilato ID %@ · %.1f KB%@", artifact.info.id, kb, artifact.aodPreview != nil ? " · +AOD" : "")
            viewModel.installCompiledWatchface(artifact)
        } catch {
            localError = error.localizedDescription
        }
    }
}

struct SavedDesignsSheet: View {
    @ObservedObject var viewModel: BandViewModel
    let onSelect: (SavedWatchfaceDesign) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if viewModel.savedDesigns.isEmpty {
                    Text("Nessun design salvato ancora. Premi \"Salva nei miei design\" nell'editor per ritrovarlo qui.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(viewModel.savedDesigns) { saved in
                        Button {
                            onSelect(saved)
                        } label: {
                            HStack(spacing: 12) {
                                Image(uiImage: WatchfaceRenderer.renderPreviewImage(design: saved.design, photo: viewModel.loadPhotoForDesign(saved)))
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(height: 68)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(saved.design.title)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    Text("\(saved.design.timeLayout.displayName)\(saved.design.enableAOD ? " · AOD" : "")")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                        .swipeActions {
                            Button("Elimina", role: .destructive) {
                                viewModel.deleteSavedDesign(id: saved.id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("I miei design")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Chiudi") { dismiss() }
                }
            }
        }
    }
}
