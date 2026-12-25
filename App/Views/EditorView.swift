import BandKit
import PhotosUI
import SwiftUI
import UIKit

struct EditorView: View {
    @ObservedObject var viewModel: BandViewModel
    let onRequestBandTab: () -> Void

    @State private var selectedCategory: EditorCategory = .clock
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var previewAOD = false
    @State private var showSafeAreaGuide = false
    @State private var showLibrarySheet = false
    @State private var exportedURL: URL?
    @State private var lastCompileSummary: String?
    @State private var localError: String?
    @State private var toastText: String?

    private var design: WatchfaceDesign {
        get { viewModel.editorDesign }
        nonmutating set { viewModel.editorDesign = newValue }
    }

    private var selectedPhotoImage: UIImage? {
        get { viewModel.editorPhoto }
        nonmutating set { viewModel.editorPhoto = newValue }
    }

    var body: some View {
        Form {
            previewSection
            presetsAndTitleSection
            categoryPickerSection
            activeCategorySection
            if let summary = lastCompileSummary {
                Section("Ultimo file generato") {
                    HStack {
                        Image(systemName: "checkmark.seal.fill").foregroundColor(.green)
                        Text(summary).font(.caption.monospaced())
                        Spacer()
                        if let url = exportedURL {
                            ShareLink(item: url) {
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                    }
                }
            }
            if let error = localError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(.red)
                }
            }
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
        .safeAreaInset(edge: .bottom) {
            bottomActionBar
        }
        .overlay(alignment: .top) {
            if let toastText {
                ToastBanner(message: toastText)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: selectedPhotoItem) { newItem in
            loadPhoto(from: newItem)
        }
        .sheet(isPresented: $showLibrarySheet) {
            SavedDesignsSheet(
                viewModel: viewModel,
                onSelect: { saved in
                    Haptics.selection()
                    design = saved.design
                    selectedPhotoImage = viewModel.loadPhotoForDesign(saved)
                    showLibrarySheet = false
                }
            )
        }
    }

    private var previewSection: some View {
        Section {
            VStack(spacing: 12) {
                HStack {
                    if design.enableAOD {
                        Picker("Anteprima", selection: $previewAOD) {
                            Text("Normale").tag(false)
                            Text("Always-On").tag(true)
                        }
                        .pickerStyle(.segmented)
                    } else {
                        StatusPill(text: "212 × 520 · R106", color: .accentColor, icon: "viewfinder")
                        Spacer()
                    }
                    Button {
                        Haptics.light()
                        showSafeAreaGuide.toggle()
                    } label: {
                        Image(systemName: showSafeAreaGuide ? "square.dashed.inset.filled" : "square.dashed")
                            .font(.subheadline)
                            .foregroundColor(showSafeAreaGuide ? .yellow : .secondary)
                            .padding(7)
                            .background(Circle().fill(Color.secondary.opacity(0.14)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mostra o nascondi guida bordi capsule")
                }

                let img = WatchfaceRenderer.renderPreviewImage(
                    design: design,
                    photo: selectedPhotoImage,
                    isAOD: previewAOD && design.enableAOD
                )
                BandBezelPreview(
                    image: img,
                    showSafeAreaGuide: showSafeAreaGuide,
                    scale: 0.66
                )

                HStack(spacing: 8) {
                    StatusPill(text: design.timeLayout.displayName, color: .cyan)
                    if design.showSeconds {
                        StatusPill(text: "Secondi ON", color: .mint, icon: "stopwatch.fill")
                    }
                    if design.enableAOD {
                        StatusPill(text: "AOD OLED", color: .indigo, icon: "moon.fill")
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .listRowBackground(
                LinearGradient(
                    colors: [Color(red: 0.05, green: 0.09, blue: 0.17), Color(red: 0.02, green: 0.04, blue: 0.09)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        }
    }

    private var presetsAndTitleSection: some View {
        Section("Modelli e Nome") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(WatchfaceDesign.allPresets, id: \.title) { preset in
                        PresetThumbnailCard(
                            preset: preset,
                            isSelected: design.title == preset.title
                        ) {
                            Haptics.selection()
                            design = preset
                            previewAOD = false
                        }
                    }
                }
                .padding(.vertical, 4)
            }

            HStack {
                Image(systemName: "textformat")
                    .foregroundColor(.secondary)
                TextField(
                    "Nome del quadrante",
                    text: Binding(get: { design.title }, set: { design = design.updating(title: $0) })
                )
                .textInputAutocapitalization(.words)
            }
        }
    }

    private var categoryPickerSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(EditorCategory.allCases) { cat in
                        let active = selectedCategory == cat
                        Button {
                            Haptics.selection()
                            withAnimation(.easeInOut(duration: 0.18)) {
                                selectedCategory = cat
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: cat.icon)
                                    .font(.caption.weight(.semibold))
                                Text(cat.rawValue)
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(
                                Capsule().fill(active ? Color.accentColor : Color.secondary.opacity(0.14))
                            )
                            .foregroundColor(active ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    @ViewBuilder
    private var activeCategorySection: some View {
        switch selectedCategory {
        case .background:
            EditorBackgroundSection(
                design: $viewModel.editorDesign,
                selectedPhotoItem: $selectedPhotoItem,
                hasPhoto: selectedPhotoImage != nil
            )
        case .clock:
            EditorClockSection(design: $viewModel.editorDesign)
        case .date:
            dateAndLabelSection
        case .widgets:
            EditorWidgetsSection(design: $viewModel.editorDesign)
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
                        HStack {
                            Text("Luminosità AOD").font(.caption)
                            Spacer()
                            Text("\(Int(design.aodBrightness * 100))%").font(.caption.monospaced()).foregroundColor(.secondary)
                        }
                        Slider(value: Binding(get: { design.aodBrightness }, set: { design = design.updating(aodBrightness: $0) }), in: 0.35...0.85)
                    }
                    Text("La schermata AOD usa sfondo nero puro e disattiva i secondi per ridurre il consumo della batteria.")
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

    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            if let progress = viewModel.uploadProgress {
                VStack(alignment: .leading, spacing: 3) {
                    ProgressView(value: Double(progress.percent), total: 100.0)
                    HStack {
                        Text(viewModel.sessionPhase.displayName)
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
                Button {
                    Haptics.success()
                    viewModel.saveDesignToLibrary(design: design, photo: selectedPhotoImage)
                    showToast("Salvato nella libreria locale")
                } label: {
                    Image(systemName: "bookmark.fill")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Salva nei miei design")

                Button {
                    exportBinary()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isBusy)
                .accessibilityLabel("Esporta file bin")

                if viewModel.isAuthenticated {
                    Button {
                        generateAndInstall()
                    } label: {
                        Label(viewModel.isBusy ? "Invio..." : "Installa sul Band", systemImage: "arrow.up.circle.fill")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.isBusy)
                } else {
                    Button {
                        Haptics.light()
                        onRequestBandTab()
                    } label: {
                        Label("Connetti Band", systemImage: "applewatch")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
        .overlay(alignment: .top) { Divider() }
    }

    private func loadPhoto(from item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let image = UIImage(data: data) {
                selectedPhotoImage = image
                design = design.updating(backgroundMode: .photo)
                localError = nil
                showToast("Foto caricata sullo sfondo")
            } else {
                Haptics.warning()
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
            lastCompileSummary = String(format: "ID %@ · %.1f KB%@", artifact.info.id, kb, artifact.aodPreview != nil ? " · +AOD" : "")
            viewModel.recordCompiledWatchface(artifact)
            Haptics.success()
            showToast("File .bin pronto per la condivisione")
        } catch {
            Haptics.warning()
            localError = error.localizedDescription
        }
    }

    private func generateAndInstall() {
        localError = nil
        do {
            let artifact = try WatchfaceRenderer.compile(design: design, photo: selectedPhotoImage)
            let kb = Double(artifact.info.fileSize) / 1024.0
            lastCompileSummary = String(format: "ID %@ · %.1f KB%@", artifact.info.id, kb, artifact.aodPreview != nil ? " · +AOD" : "")
            Haptics.light()
            viewModel.installCompiledWatchface(artifact)
        } catch {
            Haptics.warning()
            localError = error.localizedDescription
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toastText = text }
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            withAnimation {
                if toastText == text { toastText = nil }
            }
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
                    EmptyStateBlock(
                        icon: "square.grid.2x2",
                        title: "Nessun design salvato",
                        message: "Tocca l'icona segnalibro nell'editor per salvare qui i tuoi quadranti preferiti."
                    )
                } else {
                    ForEach(viewModel.savedDesigns) { saved in
                        Button {
                            onSelect(saved)
                        } label: {
                            HStack(spacing: 14) {
                                Image(uiImage: WatchfaceRenderer.renderPreviewImage(design: saved.design, photo: viewModel.loadPhotoForDesign(saved)))
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(height: 76)
                                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                                            .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                                    )
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(saved.design.title)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    HStack(spacing: 6) {
                                        StatusPill(text: saved.design.timeLayout.displayName, color: .cyan)
                                        if saved.design.showSeconds {
                                            StatusPill(text: "SEC", color: .mint)
                                        }
                                        if saved.design.enableAOD {
                                            StatusPill(text: "AOD", color: .indigo)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 2)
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
