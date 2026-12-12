import AVFoundation
import SwiftUI

/// Phase 1 test app: shows from the site's data, played through a hidden SoundCloud player.
@main
struct SoulectionNativeApp: App {
    init() {
        // Playback audio: keeps playing with the screen locked and the app in the background
        // (with UIBackgroundModes audio in the Info.plist), and ignores the silent switch.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .preferredColorScheme(.dark)
        }
    }
}
