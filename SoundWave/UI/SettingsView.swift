import SwiftUI

/// 设置页：外观 / 强调色 / 亮度 / 设备管理入口 / 播放 / 诊断
struct SettingsView: View {
    @EnvironmentObject var theme: ThemeManager
    @ObservedObject private var devices = DeviceStore.shared
    @ObservedObject private var appLog = AppLog.shared
    @ObservedObject private var eq = EQEngine.shared
    @ObservedObject private var player = PlayerController.shared

    var body: some View {
        NavigationStack {
            Form {
                Section("设备管理") {
                    NavigationLink {
                        DeviceManagerView()
                    } label: {
                        LabeledContent("DLNA 音箱", value: DeviceStore.shared.selectedRenderer?.name ?? "未选择")
                        LabeledContent("曲库服务器", value: DeviceStore.shared.selectedServer?.name ?? "未选择")
                    }
                    Text("扫描局域网设备、手动添加音箱/服务器；点击进入管理并测试连接。")
                        .font(.caption).foregroundColor(.secondary)
                }

                Section("外观") {
                    Picker("外观模式", selection: $theme.appearance) {
                        ForEach(ThemeManager.Appearance.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("强调色", selection: $theme.accent) {
                        ForEach(ThemeManager.AccentChoice.allCases) { Text($0.rawValue).tag($0) }
                    }
                    Picker("背景取封面色", selection: $theme.tintLevel) {
                        ForEach(ThemeManager.TintLevel.allCases) { Text($0.rawValue).tag($0) }
                    }
                    HStack {
                        Text("背景亮度")
                        Spacer()
                        Text(String(format: "%.1f×", theme.brightnessBoost)).foregroundColor(.secondary).font(.caption)
                    }
                    Slider(value: $theme.brightnessBoost, in: 0.8...1.4, step: 0.1)
                }

                Section("播放") {
                    Picker("均衡器预设", selection: $eq.preset) {
                        ForEach(EQEngine.Preset.allCases) { Text($0.rawValue).tag($0) }
                    }
                    LabeledContent("静音", value: player.muted ? "开" : "关")
                    Toggle("静音", isOn: $player.muted)
                }

                Section("关于") {
                    LabeledContent("版本", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                    LabeledContent("协议", value: "UPnP / Subsonic / Emby")
                }

                Section("诊断") {
                    DisclosureGroup("最近日志（截图即可）") {
                        ScrollView {
                            Text(appLog.tail(40))
                                .font(.system(size: 10, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 320)
                    }
                    ShareLink(item: AppLog.shared.export()) {
                        Label("导出日志", systemImage: "doc.text")
                    }
                    Button(role: .destructive) {
                        AppLog.shared.clear()
                    } label: {
                        Label("清空日志", systemImage: "trash")
                    }
                }
            }
            .navigationTitle("设置")
        }
    }
}
