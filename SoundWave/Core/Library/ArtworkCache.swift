import Foundation
import UIKit
import CoreGraphics
import CoreFoundation
import ImageIO
import UniformTypeIdentifiers

/// 封面缓存：内存 NSCache + 磁盘缓存（Caches/soundwave-art），带降采样
enum ArtworkCache {
    static let dir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("soundwave-art", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static let mem: NSCache<NSURL, UIImage> = {
        let c = NSCache<NSURL, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = 48 * 1024 * 1024
        return c
    }()

    static func image(for urlString: String, maxSize: CGFloat = 400) async -> UIImage? {
        let key = "\(urlString)_\(Int(maxSize))"
        if let cached = mem.object(forKey: NSURL(string: key)! as NSURL) {
            return cached
        }
        let disk = diskPath(key)
        if let data = try? Data(contentsOf: disk), let img = UIImage(data: data) {
            mem.setObject(img, forKey: NSURL(string: key)! as NSURL)
            return img
        }
        guard let data = try? Data(contentsOf: URL(string: urlString)!),
              let img = downsample(data, maxSize: maxSize) else { return nil }
        if let jpeg = img.jpegData(compressionQuality: 0.85) {
            try? jpeg.write(to: disk)
        }
        mem.setObject(img, forKey: NSURL(string: key)! as NSURL)
        return img
    }

    private static func diskPath(_ key: String) -> URL {
        let safe = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "x"
        return dir.appendingPathComponent(safe + ".jpg")
    }

    /// 用 UIGraphicsImageRenderer 降采样，避开 CG 底层 C 函数
    private static func downsample(_ data: Data, maxSize: CGFloat) -> UIImage? {
        guard let src = UIImage(data: data) else { return nil }
        let scale = min(maxSize / max(src.size.width, 1), maxSize / max(src.size.height, 1))
        let target = CGSize(width: src.size.width * scale, height: src.size.height * scale)
        guard target.width > 0, target.height > 0 else { return src }
        let renderer = UIGraphicsImageRenderer(size: target)
        return renderer.image { ctx in
            ctx.cgContext.interpolationQuality = .high
            src.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
