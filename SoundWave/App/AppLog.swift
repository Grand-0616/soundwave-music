import Foundation

/// 全局运行日志：环形缓冲，Settings 可导出
final class AppLog: @unchecked Sendable {
    static let shared = AppLog()
    private var lines: [String] = []
    private let lock = NSLock()
    private let df: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    func log(_ tag: String, _ msg: String) {
        let line = "\(df.string(from: Date())) [\(tag)] \(msg)"
        lock.lock()
        lines.append(line)
        if lines.count > 3000 { lines.removeFirst(lines.count - 3000) }
        lock.unlock()
        print(line)
    }

    func export() -> String {
        lock.lock(); defer { lock.unlock() }
        return """
        SoundWave 诊断日志
        导出时间: \(Date())
        App 版本: \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] ?? "?") (\(Bundle.main.infoDictionary?["CFBundleVersion"] ?? "?"))
        --- 共 \(lines.count) 条 ---

        \(lines.joined(separator: "\n"))
        """
    }

    func tail(_ n: Int) -> String {
        lock.lock(); defer { lock.unlock() }
        return lines.suffix(n).joined(separator: "\n")
    }

    func clear() {
        lock.lock(); lines.removeAll(); lock.unlock()
    }
}

func logd(_ tag: String, _ msg: String) { AppLog.shared.log(tag, msg) }
