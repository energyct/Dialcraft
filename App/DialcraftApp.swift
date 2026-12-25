import SwiftUI

@main
struct DialcraftApp: App {
    @StateObject private var viewModel = BandViewModel()

    var body: some Scene {
        WindowGroup {
            MainTabView(viewModel: viewModel)
        }
    }
}
