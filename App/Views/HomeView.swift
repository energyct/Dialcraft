import BandKit
import SwiftUI
import UniformTypeIdentifiers

struct HomeView: View {
    @ObservedObject var viewModel: BandViewModel
    let onOpenEditor: () -> Void
    let onOpenBand: () -> Void
    let onOpenSettings: () -> Void

    @State private var isImportingWatchface = false
    @State private var showLibrarySheet = false
    @State private var showAuthKeyGuide = false

    private let actionColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroSection
                if let warning = viewModel.libraryWarning {
                    libraryWarningBanner(warning)
                }
                if let banner = viewModel.statusBanner {
                    statusCallout(banner)
                }
                quickActionsSection
                binInstallerSection
                savedDesignsSection
                featuredPresetsSection
                overviewAndInfoSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Home")
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    Haptics.light()
                    onOpenBand()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: viewModel.isAuthenticated ? "checkmark.circle.fill" : (viewModel.bluetooth.isConnected ? "dot.radiowaves.left.and.right" : "circle.dotted"))
                            .font(.caption.weight(.bold))
                            .foregroundColor(viewModel.isAuthenticated ? SemanticTone.green.color : (viewModel.bluetooth.isConnected ? SemanticTone.blue.color : .secondary))
                            .accessibilityHidden(true)
                        Text(viewModel.isAuthenticated ? "Connected" : "Band")
                            .font(.subheadline.weight(.medium))
                    }
                }
                .accessibilityLabel("Band connection status")
                .accessibilityValue(viewModel.isAuthenticated ? Text("Connected") : (viewModel.bluetooth.isConnected ? Text("Linked") : Text("Disconnected")))
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showLibrarySheet = true
                } label: {
                    Image(systemName: "square.grid.2x2")
                }
                .accessibilityLabel("Open design library")
            }
        }
        .fileImporter(
            isPresented: $isImportingWatchface,
            allowedContentTypes: [.data],
            allowsMultipleSelection: false
        ) { result in
            viewModel.handleImportedWatchface(result: result)
        }
        .sheet(isPresented: $showLibrarySheet) {
            SavedDesignsSheet(
                viewModel: viewModel,
                onSelect: { saved in
                    Haptics.selection()
                    viewModel.openSavedDesignInEditor(saved)
                    showLibrarySheet = false
                    onOpenEditor()
                }
            )
        }
        .sheet(isPresented: $showAuthKeyGuide) {
            AuthKeyGuideSheet()
        }
    }

    private var heroSection: some View {
        let heroDesign = viewModel.savedDesigns.first?.design ?? .oceanDigital
        let heroPhoto = viewModel.savedDesigns.first.flatMap { viewModel.loadPhotoForDesign($0) }
        let preview = WatchfaceRenderer.renderPreviewImage(design: heroDesign, photo: heroPhoto, isAOD: false)

        let ctaTitle: String
        let ctaIcon: String
        let ctaAction: () -> Void
        if !viewModel.hasSavedAuthKey {
            ctaTitle = "Configure Auth Key"
            ctaIcon = "key.fill"
            ctaAction = onOpenSettings
        } else if !viewModel.isAuthenticated {
            ctaTitle = "Connect Band"
            ctaIcon = "dot.radiowaves.left.and.right"
            ctaAction = onOpenBand
        } else {
            ctaTitle = "New Watchface"
            ctaIcon = "plus.circle.fill"
            ctaAction = {
                viewModel.openInEditor(design: .oceanDigital)
                onOpenEditor()
            }
        }

        return HomeHeroCard(
            deviceName: viewModel.bluetooth.connectedDeviceName ?? "Xiaomi Smart Band 11",
            isAuthenticated: viewModel.isAuthenticated,
            isBluetoothConnected: viewModel.bluetooth.isConnected,
            hasSavedAuthKey: viewModel.hasSavedAuthKey,
            sessionStatus: viewModel.sessionPhase.displayName,
            battery: viewModel.battery,
            deviceInfo: viewModel.deviceInfo,
            previewImage: preview,
            ctaTitle: ctaTitle,
            ctaIcon: ctaIcon,
            onPrimaryAction: {
                Haptics.light()
                ctaAction()
            }
        )
    }

    private func libraryWarningBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(SemanticTone.orange.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Design library protected")
                    .font(.caption.weight(.bold))
                Text(message)
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.orange.opacity(0.12))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.orange.opacity(0.4), lineWidth: 1)
        )
    }

    private func statusCallout(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundColor(.accentColor)
                .accessibilityHidden(true)
            Text(message)
                .font(.footnote)
                .foregroundColor(.primary)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.accentColor.opacity(0.25), lineWidth: 1)
        )
    }

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Quick Actions")
            LazyVGrid(columns: actionColumns, spacing: 12) {
                HomeQuickActionTile(
                    icon: "paintbrush.pointed.fill",
                    tint: SemanticTone.cyan.color,
                    title: "Create watchface",
                    subtitle: "Full 212×520 studio"
                ) {
                    Haptics.light()
                    onOpenEditor()
                }
                HomeQuickActionTile(
                    icon: "doc.badge.plus",
                    tint: SemanticTone.blue.color,
                    title: "Import .bin",
                    subtitle: "Load existing file"
                ) {
                    Haptics.light()
                    isImportingWatchface = true
                }
                HomeQuickActionTile(
                    icon: "bookmark.fill",
                    tint: SemanticTone.indigo.color,
                    title: "My Designs",
                    subtitle: "Reopen & manage",
                    badgeText: "\(viewModel.savedDesigns.count)"
                ) {
                    Haptics.light()
                    showLibrarySheet = true
                }
                HomeQuickActionTile(
                    icon: viewModel.hasSavedAuthKey ? "applewatch" : "questionmark.circle.fill",
                    tint: viewModel.isAuthenticated ? SemanticTone.green.color : SemanticTone.orange.color,
                    title: viewModel.hasSavedAuthKey ? "My Band" : "Auth Key Guide",
                    subtitle: viewModel.hasSavedAuthKey ? (viewModel.isAuthenticated ? "Manage watchfaces" : "Connect via BLE") : "Step-by-step setup",
                    badgeText: viewModel.installedWatchfaces.isEmpty ? nil : "\(viewModel.installedWatchfaces.count)"
                ) {
                    Haptics.light()
                    if viewModel.hasSavedAuthKey { onOpenBand() } else { showAuthKeyGuide = true }
                }
            }
        }
    }

    private var binInstallerSection: some View {
        HomeBinInstallerCard(
            selectedFileName: viewModel.selectedWatchfaceName,
            selectedInfo: viewModel.selectedWatchfaceInfo,
            uploadProgress: viewModel.uploadProgress,
            sessionStatus: viewModel.sessionPhase.displayName,
            isAuthenticated: viewModel.isAuthenticated,
            isBusy: viewModel.isBusy,
            onPickFile: {
                Haptics.light()
                isImportingWatchface = true
            },
            onInstall: {
                Haptics.light()
                viewModel.installSelectedWatchface()
            },
            onConnectBand: {
                Haptics.light()
                onOpenBand()
            }
        )
    }

    private var savedDesignsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                sectionTitle("Your designs")
                StatusPill(text: "\(viewModel.savedDesigns.count)", color: SemanticTone.indigo.color, verbatim: true)
                Spacer()
                if !viewModel.savedDesigns.isEmpty {
                    Button("See all") {
                        showLibrarySheet = true
                    }
                    .font(.caption.weight(.semibold))
                    .frame(minHeight: 44)
                }
            }

            if viewModel.savedDesigns.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("No saved designs yet", systemImage: "sparkles.rectangle.stack")
                        .font(.subheadline.weight(.semibold))
                    Text("Create your first custom watchface with time, seconds, date, health rings, weather, and Always-On Display.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("Open Studio Editor") {
                        Haptics.light()
                        onOpenEditor()
                    }
                    .buttonStyle(.borderedProminent)
                    .font(.caption.weight(.semibold))
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(Color.primary.opacity(0.06), lineWidth: 1)
                )
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(viewModel.savedDesigns.prefix(10)) { saved in
                            let preview = WatchfaceRenderer.renderPreviewImage(
                                design: saved.design,
                                photo: viewModel.loadPhotoForDesign(saved),
                                isAOD: false
                            )
                            HomeSavedDesignCard(
                                saved: saved,
                                preview: preview,
                                canInstall: viewModel.isAuthenticated,
                                isBusy: viewModel.isBusy,
                                onEdit: {
                                    Haptics.selection()
                                    viewModel.openSavedDesignInEditor(saved)
                                    onOpenEditor()
                                },
                                onInstall: {
                                    Haptics.light()
                                    viewModel.compileAndInstallSavedDesign(saved)
                                }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private var featuredPresetsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Featured presets")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(WatchfaceDesign.allPresets, id: \.title) { preset in
                        PresetThumbnailCard(preset: preset, isSelected: false) {
                            Haptics.selection()
                            viewModel.openInEditor(design: preset)
                            onOpenEditor()
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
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

    private var overviewAndInfoSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionTitle("Overview & info")
            HStack(spacing: 10) {
                HomeStatPill(value: "\(viewModel.savedDesigns.count)", label: "Saved designs", icon: "square.grid.2x2.fill", color: SemanticTone.indigo.color)
                HomeStatPill(
                    value: viewModel.installedWatchfaces.isEmpty ? "—" : "\(viewModel.installedWatchfaces.count)",
                    label: "On band",
                    icon: "applewatch",
                    color: SemanticTone.green.color,
                    accessibilityValue: viewModel.installedWatchfaces.isEmpty ? Text("Not connected") : nil
                )
                HomeStatPill(value: "100%", label: "Local", icon: "lock.shield.fill", color: SemanticTone.cyan.color)
            }

            VStack(alignment: .leading, spacing: 12) {
                if let activeName = viewModel.activeBandWatchfaceName {
                    infoRow(icon: "checkmark.seal.fill", color: SemanticTone.green.color, title: "Active watchface on band", detailText: Text(verbatim: activeName))
                }
                infoRow(icon: "rectangle.portrait", color: SemanticTone.cyan.color, title: "Supported display", detailText: Text("Xiaomi Smart Band 11 · 212×520 px (R=106 OLED)"))
                infoRow(icon: "exclamationmark.triangle.fill", color: SemanticTone.orange.color, title: "Before connecting", detailText: Text("Force-close Mi Fitness: iOS does not allow two apps to share the BLE session."))
                infoRow(icon: "hand.raised.fill", color: SemanticTone.blue.color, title: "Privacy guarantee", detailText: Text("Zero external servers and no firmware/OTA commands. Your Auth Key stays strictly in the iOS Keychain."))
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

    private func sectionTitle(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.title3.weight(.bold))
            .foregroundColor(.primary)
            .accessibilityAddTraits(.isHeader)
    }

    private func infoRow(icon: String, color: Color, title: LocalizedStringKey, detailText: Text) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(color)
                .frame(width: 22)
                .padding(.top, 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                detailText
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}
