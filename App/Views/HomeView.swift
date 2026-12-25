import BandKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct HomeView: View {
    @ObservedObject var viewModel: BandViewModel
    let onOpenEditor: () -> Void
    let onOpenBand: () -> Void
    let onOpenSettings: () -> Void

    @State private var isImportingWatchface = false
    @State private var showLibrarySheet = false

    private let actionColumns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroSection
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
                        Circle()
                            .fill(viewModel.isAuthenticated ? Color.green : (viewModel.bluetooth.isConnected ? Color.blue : Color.secondary.opacity(0.5)))
                            .frame(width: 8, height: 8)
                        Text(viewModel.isAuthenticated ? "Connesso" : "Band")
                            .font(.subheadline.weight(.medium))
                    }
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    showLibrarySheet = true
                } label: {
                    Image(systemName: "square.grid.2x2")
                }
                .accessibilityLabel("Apri libreria design")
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
    }

    private var heroSection: some View {
        let heroDesign = viewModel.savedDesigns.first?.design ?? .oceanDigital
        let heroPhoto = viewModel.savedDesigns.first.flatMap { viewModel.loadPhotoForDesign($0) }
        let preview = WatchfaceRenderer.renderPreviewImage(design: heroDesign, photo: heroPhoto, isAOD: false)

        let ctaTitle: String
        let ctaIcon: String
        let ctaAction: () -> Void
        if !viewModel.hasSavedAuthKey {
            ctaTitle = "Configura Auth Key"
            ctaIcon = "key.fill"
            ctaAction = onOpenSettings
        } else if !viewModel.isAuthenticated {
            ctaTitle = "Connetti il Band"
            ctaIcon = "dot.radiowaves.left.and.right"
            ctaAction = onOpenBand
        } else {
            ctaTitle = "Nuovo Quadrante"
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

    private func statusCallout(_ message: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "info.circle.fill")
                .foregroundColor(.accentColor)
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
            sectionTitle("Azioni rapide")
            LazyVGrid(columns: actionColumns, spacing: 12) {
                HomeQuickActionTile(
                    icon: "paintbrush.pointed.fill",
                    tint: .cyan,
                    title: "Crea quadrante",
                    subtitle: "Editor completo 212×520"
                ) {
                    Haptics.light()
                    onOpenEditor()
                }
                HomeQuickActionTile(
                    icon: "doc.badge.plus",
                    tint: .blue,
                    title: "Importa .bin",
                    subtitle: "Carica file già pronto"
                ) {
                    Haptics.light()
                    isImportingWatchface = true
                }
                HomeQuickActionTile(
                    icon: "bookmark.fill",
                    tint: .indigo,
                    title: "I miei design",
                    subtitle: "Riapri e gestisci",
                    badgeText: "\(viewModel.savedDesigns.count)"
                ) {
                    Haptics.light()
                    showLibrarySheet = true
                }
                HomeQuickActionTile(
                    icon: "applewatch",
                    tint: viewModel.isAuthenticated ? .green : .orange,
                    title: "Il mio Band",
                    subtitle: viewModel.isAuthenticated ? "Gestisci quadranti" : "Connetti via BLE",
                    badgeText: viewModel.installedWatchfaces.isEmpty ? nil : "\(viewModel.installedWatchfaces.count)"
                ) {
                    Haptics.light()
                    onOpenBand()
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
                sectionTitle("I tuoi design")
                StatusPill(text: "\(viewModel.savedDesigns.count)", color: .indigo)
                Spacer()
                if !viewModel.savedDesigns.isEmpty {
                    Button("Vedi tutti") {
                        showLibrarySheet = true
                    }
                    .font(.caption.weight(.semibold))
                }
            }

            if viewModel.savedDesigns.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Nessun design salvato", systemImage: "sparkles.rectangle.stack")
                        .font(.subheadline.weight(.semibold))
                    Text("Crea il tuo primo quadrante personalizzato con ora, secondi, data, salute, meteo e Always-On Display.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("Apri l'Editor") {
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
            sectionTitle("Modelli pronti all'uso")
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
            sectionTitle("Panoramica e informazioni")
            HStack(spacing: 10) {
                HomeStatPill(value: "\(viewModel.savedDesigns.count)", label: "Design salvati", icon: "square.grid.2x2.fill", color: .indigo)
                HomeStatPill(
                    value: viewModel.installedWatchfaces.isEmpty ? "—" : "\(viewModel.installedWatchfaces.count)",
                    label: "Sul Band",
                    icon: "applewatch",
                    color: .green
                )
                HomeStatPill(value: "100%", label: "Locale", icon: "lock.shield.fill", color: .cyan)
            }

            VStack(alignment: .leading, spacing: 12) {
                if let activeName = viewModel.activeBandWatchfaceName {
                    infoRow(icon: "checkmark.seal.fill", color: .green, title: "Quadrante attivo sul Band", detail: activeName)
                }
                infoRow(icon: "rectangle.portrait", color: .cyan, title: "Display supportato", detail: "Xiaomi Smart Band 11 · 212×520 px (R=106 OLED)")
                infoRow(icon: "exclamationmark.triangle.fill", color: .orange, title: "Prima di connetterti", detail: "Chiudi forzatamente Mi Fitness: su iOS due app non condividono la sessione BLE.")
                infoRow(icon: "hand.raised.fill", color: .blue, title: "Privacy garantita", detail: "Zero server esterni e nessun comando firmware/OTA. La Auth Key resta solo nel Keychain iOS.")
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

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.title3.weight(.bold))
            .foregroundColor(.primary)
    }

    private func infoRow(icon: String, color: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(color)
                .frame(width: 22)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }
}
