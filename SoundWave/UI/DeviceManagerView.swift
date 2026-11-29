import SwiftUI

/// 设备管理：自动扫描 + 手动添加（音箱 / 媒体服务器），支持 DLNA/Navidrome/Emby
struct DeviceManagerView: View {
    @ObservedObject private var store = DeviceStore.shared
    @State private var addTarget: AddTarget?
    @State private var addError: String?
    @State private var testResult: String?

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
        .alert("测试结果", isPresented: Binding(
            get: { testResult != nil }, set: { if !$0 { testResult = nil } })) {
            Button("好", role: .cancel) { }
        } message: {
            Text(testResult ?? "")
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
                serverRow(dev)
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
            Text("支持 DLNA、Navidrome、Emby；添加后自动读取曲库。Navidrome/Emby 需要用户名和密码。")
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
                    .opacity(dev.isOnline ? 1 : 0.4)
                VStack(alignment: .leading) {
                    HStack(spacing: 6) {
                        Text(dev.name)
                            .foregroundColor(selected ? .accentColor : .primary)
                        if dev.isOnline {
                            Label("在线", systemImage: "checkmark.circle.fill")
                                .font(.caption2)
                                .foregroundColor(.green)
                        } else {
                            Label("离线", systemImage: "circle.slash.fill")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }
                    }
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

    private func serverRow(_ dev: UPnPDevice) -> some View {
        let selected = store.selectedServerID == dev.id
        let kindName = dev.serverKind?.displayName ?? "DLNA/UPnP"
        return Button {
            store.selectedServerID = dev.id
        } label: {
            HStack {
                Image(systemName: "externaldrive.fill")
                    .foregroundColor(selected ? .accentColor : .secondary)
                    .opacity(dev.isOnline ? 1 : 0.4)
                VStack(alignment: .leading) {
                    HStack(spacing: 6) {
                        Text(dev.name)
                            .foregroundColor(selected ? .accentColor : .primary)
                        if dev.isOnline {
                            Label("在线", systemImage: "checkmark.circle.fill")
                                .font(.caption2)
                                .foregroundColor(.green)
                        } else {
                            Label("离线", systemImage: "circle.slash.fill")
                                .font(.caption2)
                                .foregroundColor(.orange)
                        }
                    }
                    Text("\(dev.host):\(dev.port) · \(kindName)")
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
    @State private var addKind: ServerKind = .dlna
    @State private var addUser = ""
    @State private var addPass = ""
    @State private var adding = false

    private func addSheet(_ target: AddTarget) -> some View {
        let isRenderer = target.kind == .renderer
        let isServer = !isRenderer
        return NavigationStack {
            Form {
                Section {
                    LabeledContent("类型", value: isRenderer ? "音箱（渲染器）" : "媒体服务器（曲库）")
                    TextField(isRenderer ? "IP 地址，如 192.168.50.209" : "IP 地址，如 192.168.50.20", text: $addHost)
                        .keyboardType(.decimalPad)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    TextField("端口", text: Binding(
                        get: { addPort.isEmpty ? (isRenderer ? "49494" : (addKind == .dlna ? "8200" : (addKind == .navidrome ? "4533" : "8096"))) : addPort },
                        set: { addPort = $0 }))
                        .keyboardType(.numberPad)
                    if isServer {
                        Picker("服务器类型", selection: $addKind) {
                            Text("DLNA/UPnP").tag(ServerKind.dlna)
                            Text("Navidrome").tag(ServerKind.navidrome)
                            Text("Emby").tag(ServerKind.emby)
                        }
                        if addKind == .navidrome || addKind == .emby {
                            TextField("用户名", text: $addUser)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                            SecureField("密码", text: $addPass)
                        }
                    }
                } footer: {
                    Text(isRenderer
                        ? "添加时会连接该地址验证设备信息；连不上会提示。"
                        : (addKind == .dlna
                            ? "DLNA 服务器无需凭据；添加时会探测 UPnP description.xml。"
                            : "将使用用户名密码连接验证，凭据仅存本机，用于拉取曲库和流地址。"))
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
                            let defaultPort = isRenderer ? "49494" : (addKind == .dlna ? "8200" : (addKind == .navidrome ? "4533" : "8096"))
                            guard !host.isEmpty, let port = Int(addPort.isEmpty ? defaultPort : addPort), port > 0 else { return }
                            if (addKind == .navidrome || addKind == .emby) && addUser.isEmpty {
                                addError = "\(addKind.displayName) 需要用户名。"
                                return
                            }
                            adding = true
                            let kind = target.kind
                            Task {
                                let ok = await store.addManual(kind: kind, host: host, port: port,
                                    serverKind: addKind, serverUser: addUser, serverPass: addPass)
                                adding = false
                                if ok {
                                    addTarget = nil
                                } else {
                                    addError = "无法连接到 \(host):\(port)，请确认地址端口正确、iPhone 与服务器在同一局域网、已允许 SoundWave 使用本地网络。"
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
