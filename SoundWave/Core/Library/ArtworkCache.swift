import Foundation
import UIKit
import UniformTypeIdentifiers

/// 封面缓存：内存 NSCache + 磁盘缓存（Caches/soundwave-art），带降采样
enum ArtworkCache {
    static let dir: URL = {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("soundwave-art", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private static let mem = NSCache<NSString, UIImage>()
    private static let memLimit = 120
    static { mem.countLimit = memLimit }

    static func image(for urlString: String, maxSize: CGFloat = 300) async -> UIImage? {
        let key = key(urlString, maxSize)
        if let img = mem.object(forKey: key as NSString) { return img }
        guard let disk = diskPath(key), let data = FileManager.default.contents(at: disk) else {
            return loadRemote(urlString, maxSize: maxSize)
        }
        if let img = UIImage(data: data) {
            mem.setObject(img, forKey: key as NSString)
            return img
        }
        return loadRemote(urlString, maxSize: maxSize)
    }

    private static func loadRemote(_ urlString: String, maxSize: CGFloat) async -> UIImage? {
        guard let url = URL(string: urlString) else { return nil }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        let img = downsample(data, maxSize: maxSize)
        if let img {
            let key = key(urlString, maxSize)
            mem.setObject(img, forKey: key as NSString)
            if let disk = diskPath(key), let d = jpegData(img) {
                try? d.write(to: disk)
            }
        }
        return img
    }

    private static func key(_ url: String, _ size: CGFloat) -> String {
        url + "@\(Int(size))"
    }

    private static func diskPath(_ key: String) -> URL? {
        let safe = key.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "x"
        return dir.appendingPathComponent(safe + ".jpg")
    }

    private static func downsample(_ data: Data, maxSize: CGFloat) -> UIImage? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil) else { return UIImage(data: data) }
        let w = CGImageSourceGetWidth(src)
        let h = CGImageSourceGetHeight(src)
        let scale = min(maxSize / max(CGFloat(w), 1), maxSize / max(CGFloat(h), 1))
        let s = min(CGFloat(w) * scale, CGFloat(h) * scale)
        let rect = CGRect(x: 0, y: 0, width: s, height: s)
        let dest = CGImageDestinationCreateWithURL(NSMutableData() as CFTypeRef, kUTTypeJPEG, 1, nil)
        let opts: [String: Any] = [kCGImageSourceCreateOptionsFromData as String: data]
        CGImageDestinationAddImage(dest, CGImageSourceCreateThumbnailFromImage(src, rect, opts, nil) ?? CGImageSourceCreateImageAtIndex(src, 0, nil)!, nil)
        CGImageDestinationFinalize(dest)
        if let out = CGImageDestinationGetData(dest) as Data? {
            return UIImage(data: out)
        }
        return UIImage(data: data)
    }
}
