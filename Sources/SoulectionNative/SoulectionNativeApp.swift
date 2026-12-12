import AVFoundation
import Observation
import SwiftUI

/// Everything the screens share.
@MainActor
@Observable
final class AppModel {
    let log = TestLog()
    let site: SiteBridge
    let catalog: Catalog
    let library: Library
    let player: Player

    init() {
        site = SiteBridge(log: log)
        catalog = Catalog(site: site, log: log)
        library = Library()
        player = Player(catalog: catalog, library: library, log: log)
        library.rebuildSearch(catalog: catalog)
    }
}

@main
struct SoulectionNativeApp: App {
    @State private var app = AppModel()

    init() {
        // Playback audio: keeps playing with the screen locked and the app in the background
        // (with UIBackgroundModes audio in the Info.plist), and ignores the silent switch.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(.white)
        }
    }
}
