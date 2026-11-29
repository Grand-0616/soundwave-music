import SwiftUI

/// 设置页：外观 / 强调色 / 亮度 / 设备连接
struct SettingsView: View {
    @EnvironmentObject var theme: ThemeManager
    @ObservedObject private var devices = DeviceStore.shared
    @ObservedObject private var appLog = AppLog.shared
    @ObservedObject private var eq = EQEngine.shared
    @ObservedObject private var player = PlayerController.shared
    @State private var rendererHost = AppConfig.rendererHost
    @State private var rendererPort = String(AppConfig.rendererPort)
    @State private var nasBase = AppConfig.mediaServerBase
    @State private var nasPath = AppConfig.contentDirControlPath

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
                    Text("支持自动扫描局域网设备与手动添加；点击进入管理。")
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

                Section("音箱 (DLNA 渲染器)") {
                    LabeledContent("名称", value: "立体声组合")
                    TextField("IP 或主机名", text: $rendererHost)
                        .autocorrectionDisabled()
                    TextField("端口", text: $rendererPort)
                        .keyboardType(.numberPad)
                    Button("测试连接") {
                        Task { await MediaRenderer.shared.refreshOnce() }
                    }
                    Text("提示：DLNA（音频投放）需在华为智慧生活 App 中开启；DLNA 与蓝牙互斥。")
                        .font(.caption).foregroundColor(.secondary)
                }

                Section("NAS 曲库 (DLNA 服务器)") {
                    TextField("http://192.168.50.20:8200", text: $nasBase)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    TextField("ContentDirectory 路径", text: $nasPath)
                    Button("保存并刷新曲库") {
                        AppConfig.rendererHost = rendererHost
                        AppConfig.rendererPort = Int(rendererPort) ?? 49494
                        AppConfig.mediaServerBase = nasBase
                        AppConfig.contentDirControlPath = nasPath
                        Task { await LibraryStore.shared.loadLibrary() }
                    }
                }

                Section("关于") {
                    LabeledContent("版本", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"))")
                    LabeledContent("协议", value: "UPnP AVTransport / RenderingControl")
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
