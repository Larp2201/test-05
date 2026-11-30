import SwiftUI
import AVFoundation

@main
struct DavinchiMotionApp: App {
    init() {
        // Lets video audio play even when the silent switch is on.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
    }
}

/// Follows the Look setting (light or dark).
struct RootView: View {
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        HomeView()
            .preferredColorScheme(settings.look == .light ? .light : .dark)
            .tint(settings.accent.color)
    }
}
