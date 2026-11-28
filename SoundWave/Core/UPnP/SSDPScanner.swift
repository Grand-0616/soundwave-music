import Foundation

/// SSDP 设备发现：单播扫网段（绕开 iOS 组播权限），解析 LOCATION 再抓 description.xml
enum SSDPScanner {

    struct DeviceHit {
        let name: String
        let host: String
        let port: Int
        let isRenderer: Bool      // MediaRenderer / 其他
        let isServer: Bool        // MediaServer（ContentDirectory）
        let avTransportPath: String?
        let renderingControlPath: String?
        let contentDirPath: String?
    }

    /// 本机局域网 IP 列表（en0/en1 等，排除回环）
    static func localIPs() -> [String] {
        var results: [String] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let p = ptr {
            let sa = p.pointee.ifa_addr
            if sa != nil, (p.pointee.ifa_flags & UInt32(IFF_UP)) != 0,
               (p.pointee.ifa_flags & UInt32(IFF_LOOPBACK)) == 0,
               sa!.pointee.sa_family == UInt8(AF_INET) {
                var addr = sockaddr_in()
                memcpy(&addr, sa!, MemoryLayout<sockaddr_in>.size)
                var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                if inet_ntop(AF_INET, &addr.sin_addr, &buf, socklen_t(INET_ADDRSTRLEN)) != nil {
                    let ip = String(cString: buf)
                    if !ip.hasPrefix("169.254") { results.append(ip) }
                }
            }
            ptr = p.pointee.ifa_next
        }
        freeifaddrs(ifaddr)
        return results
    }

    /// 对本网段（/24）每个地址单播 M-SEARCH，收集 LOCATION
    static func discoverLocations(timeoutMs: Int = 3000) async -> [String: String] {   // [location: sourceIP]
        let ips = localIPs()
        guard !ips.isEmpty else { return [:] }
        let subnets = Set(ips.map { String($0.split(separator: ".").prefix(3).joined(separator: ".")) })

        let msearch = """
        M-SEARCH * HTTP/1.1\r
        HOST: 239.255.255.250:1900\r
        MAN: "ssdp:discover"\r
        MX: 2\r
        ST: ssdp:all\r
        \r
        """
        let payload = [UInt8](msearch.utf8)

        let sock = socket(AF_INET, SOCK_DGRAM, 0)
        guard sock >= 0 else { return [:] }
        defer { close(sock) }

        // 发送缓冲 + 非阻塞发送
        var yes: Int32 = 1
        setsockopt(sock, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        // 接收超时 200ms 一轮，循环直到总超时
        var tv = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var nb: Int32 = 1
        let FIONBIO_DARWIN: UInt = 0x8004667e
        ioctl(sock, FIONBIO_DARWIN, &nb)

        var targets: [sockaddr_in] = []
        for subnet in subnets {
            for i in 1...254 {
                var addr = sockaddr_in()
                addr.sin_family = sa_family_t(AF_INET)
                addr.sin_port = UInt16(1900).bigEndian
                let full = "\(subnet).\(i)"
                inet_pton(AF_INET, full, &addr.sin_addr)
                targets.append(addr)
            }
        }

        // 统统发出去（非阻塞，丢进内核）
        for t in targets {
            var sa = t
            _ = withUnsafePointer(to: &sa) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(sock, payload, payload.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }

        var found: [String: String] = [:]
        let deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000.0)
        var buf = [UInt8](repeating: 0, count: 4096)
        while Date() < deadline {
            var from = sockaddr_in()
            var fromLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(sock, &buf, buf.count, 0, $0, &fromLen)
                }
            }
            if n <= 0 {
                try? await Task.sleep(nanoseconds: 150_000_000)
                continue
            }
            var src = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var inaddr = from.sin_addr
            inet_ntop(AF_INET, &inaddr, &src, socklen_t(INET_ADDRSTRLEN))
            let sourceIP = String(cString: src)
            let resp = String(decoding: buf[0..<n], as: UTF8.self)
            if let loc = headerValue("LOCATION", in: resp), !loc.isEmpty {
                found[loc] = sourceIP
            }
        }
        return found
    }

    private static func headerValue(_ name: String, in resp: String) -> String? {
        for line in resp.split(separator: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2, parts[0].uppercased().trimmingCharacters(in: .whitespaces) == name.uppercased() {
                return String(parts[1].trimmingCharacters(in: .whitespaces))
            }
        }
        return nil
    }

    /// 抓 description.xml 并解析设备信息
    static func fetchDevice(at location: String) async -> DeviceHit? {
        guard let url = URL(string: location) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 4
        return await fetchDevice(request: req)
    }

    static func fetchDevice(request: URLRequest) async -> DeviceHit? {
        guard let url = request.url else { return nil }
        guard let (data, resp) = try? await URLSession.shared.data(for: request),
              (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return DescriptionParser.parse(data: data, baseURL: url)
    }


    /// 常见 DLNA 端口与描述文件路径（覆盖 MiniDLNA/gerbera/MinimServer/华为 Sound）
    static let commonPorts: [Int] = [8200, 49494, 49152, 9790]
    static let commonDescPaths: [String] = ["/description.xml", "/rootDesc.xml"]

    /// HTTP 直连探测：不依赖 SSDP，逐 IP 试常见端口/路径抓 description.xml（端口级并发，每 IP 命中即停）
    static func httpProbe(timeoutMs: Int = 3000) async -> [DeviceHit] {
        let ips = localIPs()
        guard !ips.isEmpty else { return [] }
        let subnets = Set(ips.map { String($0.split(separator: ".").prefix(3).joined(separator: ".")) })
        var candidates: [String] = []
        for sub in subnets {
            for i in 1...254 { candidates.append("\(sub).\(i)") }
        }

        var foundURLs: [String] = []
        // 每 IP 一个任务（IP 级全并发，URLSession 自带连接限制），IP 内 8 个候选 URL 再并发
        await withTaskGroup(of: String?.self) { group in
            for ip in candidates {
                group.addTask {
                    let urls: [String] = {
                        var u: [String] = []
                        for port in Self.commonPorts { for path in Self.commonDescPaths { u.append("http://\(ip):\(port)\(path)") } }
                        return u
                    }()
                    var hit: String? = nil
                    await withTaskGroup(of: String?.self) { sub in
                        for u in urls {
                            sub.addTask {
                                guard hit == nil else { return nil }
                                var req = URLRequest(url: URL(string: u)!)
                                req.timeoutInterval = Double(timeoutMs) / 1000.0
                                guard let (data, resp) = try? await URLSession.shared.data(for: req),
                                      (resp as? HTTPURLResponse)?.statusCode == 200,
                                      let body = String(data: data, encoding: .utf8),
                                      body.contains("<deviceType>") || body.contains("friendlyName") else { return nil }
                                return u
                            }
                        }
                        for await r in sub { if r != nil && hit == nil { hit = r } }
                    }
                    return hit
                }
            }
            for await r in group { if let r = r { foundURLs.append(r) } }
        }

        var hits: [DeviceHit] = []
        await withTaskGroup(of: DeviceHit?.self) { group in
            for u in foundURLs { group.addTask { await fetchDevice(at: u) } }
            for await h in group { if let h = h { hits.append(h) } }
        }
        return hits
    }

    /// 上次扫描诊断（供 UI 显示）
    static var lastDiagnostics: String = ""

    /// 全流程：SSDP 单播 + HTTP 直连探测双引擎
    static func scan(timeoutMs: Int = 3000) async -> [DeviceHit] {
        async let ssdpHits = discoverAndParse(timeoutMs: timeoutMs)
        async let httpHits = httpProbe()
        let all = await (ssdpHits, httpHits)
        let ips = localIPs()
        lastDiagnostics = "本机网段: \(Set(ips.map { String($0.split(separator: ".").prefix(3).joined(separator: ".")) }).joined(separator: ", ")) · 探测 \(ips.isEmpty ? 0 : 254) 个地址"
        // 去重（同 host:port）
        var seen = Set<String>()
        var merged: [DeviceHit] = []
        for h in all.0 + all.1 {
            let key = "\(h.host):\(h.port)"
            if !seen.contains(key) { seen.insert(key); merged.append(h) }
        }
        return merged
    }

    private static func discoverAndParse(timeoutMs: Int) async -> [DeviceHit] {
        let locations = await discoverLocations(timeoutMs: timeoutMs)
        var hits: [DeviceHit] = []
        await withTaskGroup(of: DeviceHit?.self) { group in
            for (loc, _) in locations {
                group.addTask { await fetchDevice(at: loc) }
            }
            for await h in group {
                if let h = h { hits.append(h) }
            }
        }
        return hits
    }
}

/// description.xml 解析：friendlyName + 设备类型 + 各服务 controlURL
final class DescriptionParser: NSObject, XMLParserDelegate {
    private var friendlyName = ""
    private var deviceType = ""
    private var currentText = ""
    private var currentServiceType = ""
    private var inService = false
    private var controlURL = ""
    private var services: [(type: String, control: String)] = []

    static func parse(data: Data, baseURL: URL) -> SSDPScanner.DeviceHit? {
        let p = DescriptionParser()
        let parser = XMLParser(data: data)
        parser.delegate = p
        guard parser.parse() else { return nil }

        let comp = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        let host = comp?.host ?? ""
        let port = comp?.port ?? 80

        func absPath(_ raw: String?) -> String? {
            guard let raw = raw, !raw.isEmpty else { return nil }
            if raw.hasPrefix("http") { return URL(string: raw)?.path }
            return raw
        }

        func find(_ keyword: String) -> String? {
            p.services.first { $0.type.localizedCaseInsensitiveContains(keyword) }?.control
        }

        let isRenderer = p.deviceType.localizedCaseInsensitiveContains("MediaRenderer")
        let isServer = p.deviceType.localizedCaseInsensitiveContains("MediaServer")
        guard isRenderer || isServer else { return nil }

        return SSDPScanner.DeviceHit(
            name: p.friendlyName.isEmpty ? "\(host):\(port)" : p.friendlyName,
            host: host,
            port: port,
            isRenderer: isRenderer,
            isServer: isServer,
            avTransportPath: absPath(find("AVTransport")),
            renderingControlPath: absPath(find("RenderingControl")),
            contentDirPath: absPath(find("ContentDirectory"))
        )
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
        currentText = ""
        if name == "service" { inService = true; currentServiceType = ""; controlURL = "" }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        switch name {
        case "friendlyName": if friendlyName.isEmpty { friendlyName = currentText }
        case "deviceType": if deviceType.isEmpty { deviceType = currentText }
        case "serviceType": currentServiceType = currentText
        case "controlURL": controlURL = currentText
        case "service":
            inService = false
            services.append((currentServiceType, controlURL))
        default: break
        }
        currentText = ""
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        currentText += string
    }
}
