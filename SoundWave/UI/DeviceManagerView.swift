import SwiftUI

/// 设备管理：自动扫描 + 手动添加（音箱 / 媒体服务器），仿 mconnect 设备选择页
struct DeviceManagerView: View {
    @ObservedObject private var store = DeviceStore.shared
    @State private var showAddSheet = false
    @State private var addKind: UPnPDevice.Kind = .renderer
    @State private var addHost = ""
    @State private var addPort = ""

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
        .sheet(isPresented: $showAddSheet) { addSheet }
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
                addKind = .renderer
                addPort = "49494"
                addHost = ""
                showAddSheet = true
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
                addKind = .server
                addPort = "8200"
                addHost = ""
                showAddSheet = true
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

    private var addSheet: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("类型", value: addKind == .renderer ? "音箱（渲染器）" : "媒体服务器（曲库）")
                    TextField("IP 地址，如 192.168.50.209", text: $addHost)
                        .keyboardType(.decimalPad)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    TextField("端口", text: $addPort)
                        .keyboardType(.numberPad)
                } footer: {
                    Text("会尝试抓取设备的 description.xml 自动补全信息，失败也可保存。")
                }
            }
            .navigationTitle(addKind == .renderer ? "添加音箱" : "添加服务器")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { showAddSheet = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("添加") {
                        let host = addHost.trimmingCharacters(in: .whitespaces)
                        guard !host.isEmpty, let port = Int(addPort), port > 0 else { return }
                        showAddSheet = false
                        Task { await store.addManual(kind: addKind, host: host, port: port) }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }
}
