import SwiftUI

@main
struct SoundWaveApp: App {
    @StateObject private var theme = ThemeManager.shared
    @StateObject private var library = LibraryStore.shared
    @StateObject private var player = PlayerController.shared
    @StateObject private var renderer = MediaRenderer.shared
    @StateObject private var favorites = FavoritesStore.shared
    @StateObject private var lyrics = LyricsStore.shared

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(theme)
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(renderer)
                .environmentObject(favorites)
                .environmentObject(lyrics)
                .preferredColorScheme(theme.colorScheme)
                .tint(theme.accentColor)
                .task { await renderer.refreshOnce() }
        }
    }
}
