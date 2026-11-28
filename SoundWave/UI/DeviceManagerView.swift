import SwiftUI

/// 设备管理：自动扫描 + 手动添加（音箱 / 媒体服务器），仿 mconnect 设备选择页
struct DeviceManagerView: View {
    @ObservedObject private var store = DeviceStore.shared
    @State private var addTarget: AddTarget?
    @State private var addError: String?

    struct AddTarget: Identifiable {
        let kind: UPnPDevice.Kind
        var id: String { kind.rawValue }
    }

    var body: some View {
        List {
            rendererSection
            serverSection
        }
        .navigationTitle("设备管理")
        .toolbar {
            Button {
                Task { await store.scan() }
            } label: {
                if store.scanning {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
        }
        .refreshable { await store.scan() }
        .sheet(item: $addTarget) { target in addSheet(target) }
        .alert("添加失败", isPresented: Binding(
            get: { addError != nil }, set: { if !$0 { addError = nil } })) {
            Button("好", role: .cancel) { }
        } message: {
            Text(addError ?? "")
        }
    }

    // MARK: - 播放设备

    private var rendererSection: some View {
        Section {
            ForEach(store.renderers) { dev in
                deviceRow(dev)
            }
            .onDelete { indexSet in
                indexSet.map { store.renderers[$0] }.forEach { store.remove($0) }
            }
            Button {
                addTarget = AddTarget(kind: .renderer)
            } label: {
                Label("手动添加音箱", systemImage: "plus.circle")
            }
        } header: {
            Text(store.scanning ? "扫描中（约 10 秒）…" : "播放设备（音箱）")
        } footer: {
            if let msg = store.lastScanSummary {
                Text(msg)
            } else {
                Text("扫描自动发现局域网内 DLNA 设备；扫描不到就手动输入 IP:端口。")
            }
        }
    }

    // MARK: - 媒体服务器

    private var serverSection: some View {
        Section {
            ForEach(store.servers) { dev in
                deviceRow(dev)
            }
            .onDelete { indexSet in
                indexSet.map { store.servers[$0] }.forEach { store.remove($0) }
            }
            Button {
                addTarget = AddTarget(kind: .server)
            } label: {
                Label("手动添加服务器", systemImage: "plus.circle")
            }
        } header: {
            Text("媒体服务器（曲库）")
        } footer: {
            Text("fnos 内置 DLNA 或 gerbera/MinimServer 等；添加后自动读取曲库。")
        }
    }

    private func deviceRow(_ dev: UPnPDevice) -> some View {
        let selected = (dev.kind == .renderer ? store.selectedRendererID : store.selectedServerID) == dev.id
        return Button {
            if dev.kind == .renderer { store.selectedRendererID = dev.id }
            else { store.selectedServerID = dev.id }
        } label: {
            HStack {
                Image(systemName: dev.kind == .renderer ? "hifispeaker.2.fill" : "externaldrive.fill")
                    .foregroundColor(selected ? .accentColor : .secondary)
                VStack(alignment: .leading) {
                    Text(dev.name)
                        .foregroundColor(selected ? .accentColor : .primary)
                    Text("\(dev.host):\(dev.port)")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                if selected {
                    Image(systemName: "checkmark.circle.fill").foregroundColor(.accentColor)
                }
            }
        }
    }

    // MARK: - 手动添加 Sheet

    @State private var addHost = ""
    @State private var addPort = ""
    @State private var adding = false

    private func addSheet(_ target: AddTarget) -> some View {
        let isRenderer = target.kind == .renderer
        return NavigationStack {
            Form {
                Section {
                    LabeledContent("类型", value: isRenderer ? "音箱（渲染器）" : "媒体服务器（曲库）")
                    TextField(isRenderer ? "IP 地址，如 192.168.50.209" : "IP 地址，如 192.168.50.20", text: $addHost)
                        .keyboardType(.decimalPad)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    TextField("端口", text: Binding(
                        get: { addPort.isEmpty ? (isRenderer ? "49494" : "8200") : addPort },
                        set: { addPort = $0 }))
                        .keyboardType(.numberPad)
                } footer: {
                    Text("添加时会连接该地址验证设备信息；连不上会提示，不会再静默保存错误配置。")
                }
            }
            .navigationTitle(isRenderer ? "添加音箱" : "添加服务器")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { addTarget = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if adding {
                        ProgressView()
                    } else {
                        Button("添加") {
                            let host = addHost.trimmingCharacters(in: .whitespaces)
                            guard !host.isEmpty, let port = Int(addPort.isEmpty ? (isRenderer ? "49494" : "8200") : addPort), port > 0 else { return }
                            adding = true
                            let kind = target.kind
                            Task {
                                let ok = await store.addManual(kind: kind, host: host, port: port)
                                adding = false
                                if ok {
                                    addTarget = nil
                                } else {
                                    addError = "无法连接 \(host):\(port)。请检查：①iPhone 与设备在同一 Wi-Fi；②系统设置 → 隐私 → 本地网络 已允许 SoundWave；③地址和端口无误。"
                                }
                            }
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium])
        .onDisappear { addHost = ""; addPort = ""; adding = false }
    }
}
