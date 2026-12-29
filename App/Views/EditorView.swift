import BandKit
import PhotosUI
import SwiftUI
import UIKit

struct EditorView: View {
    @ObservedObject var viewModel: BandViewModel
    let onRequestBandTab: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedCategory: EditorCategory = .clock
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var previewAOD = false
    @State private var showSafeAreaGuide = false
    @State private var showLibrarySheet = false
    @State private var exportedURL: URL?
    @State private var lastCompileSummary: String?
    @State private var localError: String?
    @State private var toastText: String?
    @State private var toastTask: Task<Void, Never>?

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
                Section("Last generated file") {
                    HStack {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundColor(SemanticTone.green.color)
                            .accessibilityHidden(true)
                        Text(summary).font(.caption.monospaced())
                        Spacer()
                        if let url = exportedURL {
                            ShareLink(item: url) {
                                Image(systemName: "square.and.arrow.up")
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .accessibilityLabel("Share generated .bin file")
                        }
                    }
                }
            }
            if let error = localError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundColor(SemanticTone.red.color)
                }
            }
        }
        .navigationTitle("Dialcraft Studio")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showLibrarySheet = true
                } label: {
                    Label("Library", systemImage: "square.grid.2x2")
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
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .onChange(of: selectedPhotoItem) { newItem in
            loadPhoto(from: newItem)
        }
        .onDisappear {
            toastTask?.cancel()
            toastTask = nil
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
                        Picker("Preview", selection: $previewAOD) {
                            Text("Normal").tag(false)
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
                            .padding(8)
                            .background(Circle().fill(Color.secondary.opacity(0.18)))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Capsule border guide")
                    .accessibilityValue(showSafeAreaGuide ? Text("Shown") : Text("Hidden"))
                    .accessibilityAddTraits(showSafeAreaGuide ? .isSelected : [])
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
                        StatusPill(text: "Seconds ON", color: .mint, icon: "stopwatch.fill")
                    }
                    if design.enableAOD {
                        StatusPill(text: "AOD OLED", color: .indigo, icon: "moon.fill")
                    }
                }
            }
            .environment(\.colorScheme, .dark)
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
        Section("Presets & Name") {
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
                    "Watchface name",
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
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                selectedCategory = cat
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: cat.icon)
                                    .font(.caption.weight(.semibold))
                                    .accessibilityHidden(true)
                                Text(LocalizedStringKey(cat.rawValue))
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .frame(minHeight: 44)
                            .background(
                                Capsule().fill(active ? Color.accentColor : Color.secondary.opacity(0.14))
                            )
                            .foregroundColor(active ? .white : .primary)
                            .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(active ? .isSelected : [])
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
        Section("Date & Custom Label") {
            Toggle("Show date", isOn: Binding(get: { design.showDate }, set: { design = design.updating(showDate: $0) }))
            if design.showDate {
                Picker("Format", selection: Binding(get: { design.dateFormat }, set: { design = design.updating(dateFormat: $0) })) {
                    ForEach(WatchfaceDateFormat.allCases) { f in Text(f.displayName).tag(f) }
                }
                Picker("Language", selection: Binding(get: { design.dateLanguage }, set: { design = design.updating(dateLanguage: $0) })) {
                    ForEach(WatchfaceDateLanguage.allCases) { l in Text(l.displayName).tag(l) }
                }
                .pickerStyle(.segmented)
                EditorColorControl(title: "Date color", swatches: WatchfaceRGBColor.accentPresets, selected: design.dateColor) {
                    design = design.updating(dateColor: $0)
                }
                EditorIntSlider(label: "Date size", value: design.dateSize, range: 12...26, unit: "px") {
                    design = design.updating(dateSize: $0)
                }
                EditorIntSlider(label: "Date Y position", value: design.dateY, range: 44...460, unit: "px") {
                    design = design.updating(dateY: $0)
                }
            }
            TextField(
                "Label / signature (optional, max 20 chars)",
                text: Binding(get: { design.customLabel }, set: { design = design.updating(customLabel: String($0.prefix(20))) })
            )
            if !design.customLabel.isEmpty {
                EditorColorControl(title: "Label color", swatches: WatchfaceRGBColor.accentPresets, selected: design.customLabelColor) {
                    design = design.updating(customLabelColor: $0)
                }
                EditorIntSlider(label: "Label size", value: design.customLabelSize, range: 10...22, unit: "px") {
                    design = design.updating(customLabelSize: $0)
                }
                EditorIntSlider(label: "Label Y position", value: design.customLabelY, range: 36...474, unit: "px") {
                    design = design.updating(customLabelY: $0)
                }
            }
        }
    }

    private var aodAndStatusSection: some View {
        Group {
            Section("Always-On Display (OLED)") {
                Toggle("Generate Always-On screen", isOn: Binding(get: { design.enableAOD }, set: { design = design.updating(enableAOD: $0); if !$0 { previewAOD = false } }))
                if design.enableAOD {
                    Toggle("Show date on AOD", isOn: Binding(get: { design.aodShowDate }, set: { design = design.updating(aodShowDate: $0) }))
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("AOD brightness").font(.caption)
                            Spacer()
                            Text("\(Int(design.aodBrightness * 100))%").font(.caption.monospaced()).foregroundColor(.secondary)
                        }
                        Slider(value: Binding(get: { design.aodBrightness }, set: { design = design.updating(aodBrightness: $0) }), in: 0.35...0.85)
                            .accessibilityLabel("AOD brightness")
                            .accessibilityValue("\(Int(design.aodBrightness * 100))%")
                    }
                    Text("The AOD screen uses a pure black background and hides seconds to preserve battery life.")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            Section("Status Icons") {
                Toggle("Bluetooth disconnected alert", isOn: Binding(get: { design.showBluetoothOffIcon }, set: { design = design.updating(showBluetoothOffIcon: $0) }))
                Toggle("Do Not Disturb mode", isOn: Binding(get: { design.showDndIcon }, set: { design = design.updating(showDndIcon: $0) }))
                Toggle("Screen lock", isOn: Binding(get: { design.showLockIcon }, set: { design = design.updating(showLockIcon: $0) }))
                EditorColorControl(title: "Icon color", swatches: WatchfaceRGBColor.accentPresets, selected: design.statusColor) {
                    design = design.updating(statusColor: $0)
                }
                EditorIntSlider(label: "Icons Y position", value: design.statusY, range: 28...484, unit: "px") {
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
                        .accessibilityLabel("Upload progress")
                        .accessibilityValue("\(progress.percent)%")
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
                    if viewModel.saveDesignToLibrary(design: design, photo: selectedPhotoImage) {
                        localError = nil
                        Haptics.success()
                        showToast(String(localized: "Saved to local library"))
                    } else {
                        let message = viewModel.libraryWarning ?? String(localized: "Unable to save this design.")
                        localError = message
                        Haptics.warning()
                        VoiceOverAnnouncer.announce(message)
                    }
                } label: {
                    Image(systemName: "bookmark.fill")
                        .frame(minWidth: 30, minHeight: 30)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Save to my designs")

                Button {
                    exportBinary()
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .frame(minWidth: 30, minHeight: 30)
                }
                .buttonStyle(.bordered)
                .disabled(viewModel.isBusy)
                .accessibilityLabel("Export bin file")

                if viewModel.isAuthenticated {
                    Button {
                        generateAndInstall()
                    } label: {
                        Label(viewModel.isBusy ? "Sending..." : "Install on Band", systemImage: "arrow.up.circle.fill")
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
                        Label("Connect Band", systemImage: "applewatch")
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
        Task { @MainActor in
            do {
                guard let data = try await item.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else {
                    guard selectedPhotoItem == item else { return }
                    Haptics.warning()
                    let message = String(localized: "Unable to load the selected photo.")
                    localError = message
                    VoiceOverAnnouncer.announce(message)
                    return
                }
                guard selectedPhotoItem == item else { return }
                selectedPhotoImage = image
                design = design.updating(backgroundMode: .photo)
                localError = nil
                showToast(String(localized: "Photo loaded as background"))
            } catch {
                guard selectedPhotoItem == item else { return }
                Haptics.warning()
                let message = error.localizedDescription
                localError = message
                VoiceOverAnnouncer.announce(message)
            }
        }
    }

    private func exportBinary() {
        localError = nil
        do {
            let artifact = try WatchfaceRenderer.compile(design: design, photo: selectedPhotoImage)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("band11_\(artifact.info.id).bin")
            try artifact.data.write(to: url, options: [.atomic, .completeFileProtection])
            exportedURL = url
            lastCompileSummary = formatCompileSummary(artifact)
            viewModel.recordCompiledWatchface(artifact)
            Haptics.success()
            showToast(String(localized: ".bin file ready to share"))
        } catch {
            Haptics.warning()
            localError = error.localizedDescription
            VoiceOverAnnouncer.announce(error.localizedDescription)
        }
    }

    private func generateAndInstall() {
        localError = nil
        do {
            let artifact = try WatchfaceRenderer.compile(design: design, photo: selectedPhotoImage)
            lastCompileSummary = formatCompileSummary(artifact)
            Haptics.light()
            viewModel.installCompiledWatchface(artifact)
        } catch {
            Haptics.warning()
            localError = error.localizedDescription
            VoiceOverAnnouncer.announce(error.localizedDescription)
        }
    }

    private func formatCompileSummary(_ artifact: CompiledWatchfaceArtifact) -> String {
        let kb = Double(artifact.info.fileSize) / 1024.0
        return String(format: "ID %@ · %.1f KB%@", artifact.info.id, kb, artifact.aodPreview != nil ? " · +AOD" : "")
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            toastText = text
        }
        VoiceOverAnnouncer.announce(text)
        toastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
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
                        title: "No saved designs",
                        message: "Tap the bookmark icon in the editor to save your favorite watchfaces here."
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
                                    .accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(saved.design.title)
                                        .font(.headline)
                                        .foregroundColor(.primary)
                                    HStack(spacing: 6) {
                                        StatusPill(text: saved.design.timeLayout.displayName, color: SemanticTone.cyan.color)
                                        if saved.design.showSeconds {
                                            StatusPill(text: "SEC", color: SemanticTone.mint.color)
                                        }
                                        if saved.design.enableAOD {
                                            StatusPill(text: "AOD", color: SemanticTone.indigo.color)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                viewModel.deleteSavedDesign(id: saved.id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("My Designs")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}
