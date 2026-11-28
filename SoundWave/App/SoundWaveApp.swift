import SwiftUI

@main
struct SoundWaveApp: App {
    @StateObject private var theme = ThemeManager.shared
    @StateObject private var library = LibraryStore.shared
    @StateObject private var player = PlayerController.shared
    @StateObject private var renderer = MediaRenderer.shared

    init() {
        // 启动时预热：拉音量 + 状态
        Task { await renderer.refreshOnce() }
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(theme)
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(renderer)
                .preferredColorScheme(theme.colorScheme)
                .tint(theme.accentColor)
        }
    }
}
