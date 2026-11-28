import SwiftUI

@main
struct SoundWaveApp: App {
    @StateObject private var theme = ThemeManager.shared
    @StateObject private var library = LibraryStore.shared
    @StateObject private var player = PlayerController.shared
    @StateObject private var renderer = MediaRenderer.shared

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(theme)
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(renderer)
                .preferredColorScheme(theme.colorScheme)
                .tint(theme.accentColor)
                .task { await renderer.refreshOnce() }
        }
    }
}
