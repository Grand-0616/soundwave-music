import Foundation

/// 精简 SOAP 客户端：POST SOAPAction 控制指令，解析裸响应 XML 值。
final class SoapClient {
    let baseURL: URL
    let session: URLSession = .shared

    /// 容错解码：先按 UTF-8 解，再按 GBK 解，取替换字符更少的结果。
    /// 解决 NAS 上 GBK 编码的脏 ID3 标签被 MiniDLNA 原样吐出导致的乱码。
    static func decodeTolerant(_ data: Data) -> String {
        let utf8 = String(decoding: data, as: UTF8.self)
        let gbk = NSString(data: data, encoding: NSStringEncodingGBK) as? String ?? utf8
        let utf8Bad = utf8.filter { $0 == "\u{FFFD}" }.count
        let gbkBad = gbk.filter { $0 == "\u{FFFD}" }.count
        return gbkBad < utf8Bad ? gbk : utf8
    }

    init(baseURL: URL) { self.baseURL = baseURL }

    /// 发送一条 UPnP 控制指令并返回完整响应 body。
    /// - Parameters:
    ///   - serviceType: 如 "urn:schemas-upnp-org:service:AVTransport:1"
    ///   - controlPath: 服务 controlURL 路径
    ///   - action: 如 "Play"
    ///   - args: 有序参数，如 [("InstanceID","0"),("Speed","1")]
    func call(serviceType: String, controlPath: String, action: String, args: [(String, String)] = []) async throws -> String {
        var argXML = ""
        for (k, v) in args {
            argXML += "<\(k)>\(escape(v))</\(k)>"
        }
        let soap = """
        <?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" s:encodingStyle="http://schemas.xmlsoap.org/soap/encoding/">
        <s:Body><u:\(action) xmlns:u="\(serviceType)">\(argXML)</u:\(action)></s:Body>
        </s:Envelope>
        """
        var req = URLRequest(url: baseURL.appendingPathComponent(controlPath))
        req.httpMethod = "POST"
        req.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        req.setValue("\(serviceType)#\(action)", forHTTPHeaderField: "SOAPAction")
        req.setValue("keep-alive", forHTTPHeaderField: "Connection")
        req.httpBody = soap.data(using: .utf8)
        req.timeoutInterval = 15
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw UPnPError.soapFault(SoapClient.decodeTolerant(data))
        }
        // 容错解码：GBK 脏标签会产生非法 UTF-8 字节，String(data:.utf8) 会整体失败
        return SoapClient.decodeTolerant(data)
    }

    /// GET 一个 URL（拉 description.xml 等）
    static func get(_ url: URL, timeout: TimeInterval = 10) async throws -> String {
        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else {
            throw UPnPError.httpError
        }
        return SoapClient.decodeTolerant(data)
    }

    private func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }
}

enum UPnPError: LocalizedError {
    case soapFault(String), httpError, parseError, notFound

    var errorDescription: String? {
        switch self {
        case .soapFault(let s): return "SOAP 错误: \(s.prefix(300))"
        case .httpError: return "HTTP 请求失败"
        case .parseError: return "解析失败"
        case .notFound: return "未找到"
        }
    }
}

/// 从 XML 文本中提取某标签内文本（浅层，够 UPnP 响应用）
enum XMLValue {
    static func first(_ tag: String, in xml: String, ns: Bool = true) -> String? {
        // 匹配带命名空间前缀的标签，如 <CurrentVolume>30</CurrentVolume>
        let pattern = ns ? "<\(tag)[^>]*>([\\s\\S]*?)</\(tag)>" : "<\(tag)>([\\s\\S]*?)</\(tag)>"
        guard let m = xml.range(of: pattern, options: .regularExpression) else { return nil }
        let s = String(xml[m])
        guard let inner = s.range(of: ">([\\s\\S]*?)<", options: .regularExpression) else { return nil }
        return String(s[inner]).dropFirst().dropLast().trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<")
         .replacingOccurrences(of: "&gt;", with: ">")
         .replacingOccurrences(of: "&quot;", with: "\"")
         .replacingOccurrences(of: "&apos;", with: "'")
         .replacingOccurrences(of: "&amp;", with: "&")
    }
}
