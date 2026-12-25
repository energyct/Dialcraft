import SwiftUI

enum AppTab: Hashable {
    case home
    case editor
    case band
    case settings
}

struct MainTabView: View {
    @ObservedObject var viewModel: BandViewModel
    @State private var selectedTab: AppTab = .home
    @State private var showOnboarding = false
    @State private var hasCheckedOnboarding = false

    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack {
                HomeView(
                    viewModel: viewModel,
                    onOpenEditor: { selectedTab = .editor },
                    onOpenBand: { selectedTab = .band },
                    onOpenSettings: { selectedTab = .settings }
                )
            }
            .tabItem {
                Label("Home", systemImage: "house.fill")
            }
            .tag(AppTab.home)

            NavigationStack {
                EditorView(viewModel: viewModel, onRequestBandTab: { selectedTab = .band })
            }
            .tabItem {
                Label("Crea", systemImage: "paintbrush.pointed.fill")
            }
            .tag(AppTab.editor)

            NavigationStack {
                BandDashboardView(viewModel: viewModel, onRequestSettingsTab: { selectedTab = .settings })
            }
            .tabItem {
                Label("Il mio Band", systemImage: "applewatch")
            }
            .tag(AppTab.band)

            NavigationStack {
                SettingsView(viewModel: viewModel)
            }
            .tabItem {
                Label("Impostazioni", systemImage: "gearshape.fill")
            }
            .tag(AppTab.settings)
        }
        .onAppear {
            guard !hasCheckedOnboarding else { return }
            hasCheckedOnboarding = true
            if !viewModel.hasSavedAuthKey {
                showOnboarding = true
            }
        }
        .sheet(isPresented: $showOnboarding) {
            OnboardingView(
                onConfigureKey: {
                    showOnboarding = false
                    selectedTab = .settings
                },
                onStartCreating: {
                    showOnboarding = false
                    selectedTab = .home
                }
            )
        }
    }
}
