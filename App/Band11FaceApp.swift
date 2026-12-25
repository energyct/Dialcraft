import SwiftUI

@main
struct Band11FaceApp: App {
    @StateObject private var viewModel = BandViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(viewModel: viewModel)
        }
    }
}
