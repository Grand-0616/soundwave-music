import SwiftUI

/// 主题：深色默认，强调色/亮度/取封面色强度可配置（设置页入口）
@MainActor
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    enum Appearance: String, CaseIterable, Identifiable {
        case dark = "深色", light = "浅色", system = "跟随系统"
        var id: String { rawValue }
    }
    enum AccentChoice: String, CaseIterable, Identifiable {
        case white = "白", sky = "浅蓝", lilac = "浅紫", mint = "薄荷绿"
        var id: String { rawValue }
        var color: Color {
            switch self {
            case .white: return Color(white: 0.93)
            case .sky: return Color(red: 0.56, green: 0.85, blue: 0.99)
            case .lilac: return Color(red: 0.88, green: 0.74, blue: 0.98)
            case .mint: return Color(red: 0.55, green: 0.88, blue: 0.70)
            }
        }
    }
    /// 背景取封面色强度：off / weak / strong
    enum TintLevel: String, CaseIterable, Identifiable {
        case off = "关闭", weak = "弱", strong = "强"
        var id: String { rawValue }
        var opacity: Double {
            switch self { case .off: return 0; case .weak: return 0.10; case .strong: return 0.22 }
        }
    }

    @Published var appearance: Appearance { didSet { save("appearance", appearance.rawValue) } }
    @Published var accent: AccentChoice { didSet { save("accent", accent.rawValue) } }
    @Published var tintLevel: TintLevel { didSet { save("tintLevel", tintLevel.rawValue) } }
    /// 背景亮度倍率 0.8 ~ 1.4
    @Published var brightnessBoost: Double { didSet { save("brightnessBoost", brightnessBoost) } }
    /// 播放页氛围色（从当前封面提取）
    @Published var ambientColor: Color = Color(red: 0.16, green: 0.15, blue: 0.20)

    private let d = UserDefaults.standard

    init() {
        appearance = Appearance(rawValue: d.string(forKey: "appearance") ?? "") ?? .dark
        accent = AccentChoice(rawValue: d.string(forKey: "accent") ?? "") ?? .white
        tintLevel = TintLevel(rawValue: d.string(forKey: "tintLevel") ?? "") ?? .weak
        brightnessBoost = d.object(forKey: "brightnessBoost") as? Double ?? 1.0
    }

    var colorScheme: ColorScheme? {
        switch appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
    var accentColor: Color { accent.color }

    private func save(_ key: String, _ value: Any) {
        if let v = value as? String { d.set(v, forKey: key) }
        if let v = value as? Double { d.set(v, forKey: key) }
    }

    /// 从封面图片提取主色（简单缩小采样），更新 ambientColor
    func updateAmbient(from image: UIImage) {
        guard let cg = image.cgImage else { return }
        let w = 8, h = 8
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        guard let buf = ctx.data else { return }
        let px = buf.bindMemory(to: UInt8.self, capacity: w * h * 4)
        var r = 0.0, g = 0.0, b = 0.0
        for i in stride(from: 0, to: w * h * 4, by: 4) {
            r += Double(px[i]); g += Double(px[i + 1]); b += Double(px[i + 2])
        }
        let n = Double(w * h) * 255
        withAnimation(.easeInOut(duration: 0.8)) {
            ambientColor = Color(red: r / n, green: g / n, blue: b / n)
        }
    }
}
