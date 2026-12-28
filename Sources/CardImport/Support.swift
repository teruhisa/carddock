import AppKit
import Security
import ImageIO
import AVFoundation
import CardImportCore

/// True when running from an .app bundle (notifications, login items and Keychain need one).
let isBundled = Bundle.main.bundleURL.pathExtension == "app"

enum Storage {
    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("CardImport", isDirectory: true)
    }
    static var preferencesURL: URL { directory.appendingPathComponent("preferences.json") }
    static var cardsURL: URL { directory.appendingPathComponent("cards.json") }
}

enum Keychain {
    static let service = "dev.cardimport.google"
    static let account = "refresh_token"

    static func read() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String) {
        delete()
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account,
                                kSecValueData as String: Data(value.utf8)]
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

enum Fmt {
    private final class DateFormatterCache: @unchecked Sendable {
        private let lock = NSLock()
        private var formatters: [String: DateFormatter] = [:]

        func format(_ date: Date, template: String, timeZone: TimeZone) -> String {
            let key = "\(template)|\(timeZone.identifier)"
            return lock.withLock {
                let formatter: DateFormatter
                if let cached = formatters[key] {
                    formatter = cached
                } else {
                    let created = DateFormatter()
                    created.locale = Locale(identifier: "en_US")
                    created.timeZone = timeZone
                    created.setLocalizedDateFormatFromTemplate(template)
                    formatters[key] = created
                    formatter = created
                }
                return formatter.string(from: date)
            }
        }
    }

    private static let dateFormatters = DateFormatterCache()

    static func plural(_ n: Int, _ singular: String, _ pluralForm: String? = nil) -> String {
        "\(n) \(n == 1 ? singular : (pluralForm ?? singular + "s"))"
    }

    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }

    static func monthDay(_ d: Date) -> String { dateFormatters.format(d, template: "MMMd", timeZone: .current) }
    static func dayHeader(_ d: Date) -> String { dateFormatters.format(d, template: "EEEMMMd", timeZone: .current) }
    static func dateTime(_ d: Date, _ tz: TimeZone = .current) -> String { dateFormatters.format(d, template: "MMMdjmm", timeZone: tz) }

    static func zoneLabel(_ tz: TimeZone, at date: Date = Date()) -> String {
        let off = TimeOffsetAdvisor.format(TimeInterval(tz.secondsFromGMT(for: date)))
        let city = tz.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? tz.identifier
        return "UTC\(off) (\(city))"
    }

    /// Relative age for existing event folders, e.g. "2 h ago" (rev 3).
    static func ago(_ d: Date, now: Date = Date()) -> String {
        let s = max(0, Int(now.timeIntervalSince(d)))
        if s < 60 { return "just now" }
        if s < 3600 { return "\(s / 60) min ago" }
        if s < 86400 { return "\(s / 3600) h ago" }
        let days = s / 86400
        return days == 1 ? "1 day ago" : "\(days) days ago"
    }

    static func duration(_ t: TimeInterval) -> String {
        let s = Int(t.rounded())
        return s >= 60 ? "\(s / 60)m \(s % 60)s" : "\(s)s"
    }

    static func brand(_ b: CameraBrand) -> String {
        switch b {
        case .sony: return "Sony"
        case .dji: return "DJI"
        case .gopro: return "GoPro"
        case .insta360: return "Insta360"
        case .canon: return "Canon"
        case .nikon: return "Nikon"
        case .fujifilm: return "Fujifilm"
        case .generic: return "Other (DCIM)"
        }
    }

    static func brandHint(_ b: CameraBrand) -> String {
        switch b {
        case .sony: return "PRIVATE/M4ROOT"
        case .dji: return "DCIM/DJI_001"
        case .gopro: return "DCIM/100GOPRO"
        case .insta360: return "DCIM/Camera01"
        case .canon: return "DCIM/100CANON"
        case .nikon: return "DCIM/100NIKON"
        case .fujifilm: return "DCIM/100_FUJI"
        case .generic: return "DCIM/*"
        }
    }

    static func folderLayout(_ layout: FolderLayoutPreset) -> String {
        switch layout {
        case .flatEvent: return "YYYY-MM-DD Event / Photos, Videos"
        case .yearGrouped: return "YYYY / YYYY-MM-DD Event / Photos, Videos"
        case .splitRawJpg: return "YYYY-MM-DD Event / Photos/RAW, JPG, Videos"
        }
    }
}

/// Small thumbnail cache backed by CGImageSourceCreateThumbnailAtIndex.
final class Thumbnails: @unchecked Sendable {
    static let shared = Thumbnails()
    private let cache = NSCache<NSString, NSImage>()

    init() {
        cache.countLimit = 400
    }

    private func cacheKey(_ url: URL, maxPixel: Int) -> NSString {
        "\(url.path)#\(maxPixel)" as NSString
    }

    func cached(_ url: URL, maxPixel: Int) -> NSImage? {
        cache.object(forKey: cacheKey(url, maxPixel: maxPixel))
    }

    func clear() {
        cache.removeAllObjects()
    }

    func load(_ url: URL, maxPixel: Int) async -> NSImage? {
        if let hit = cached(url, maxPixel: maxPixel) { return hit }
        let image: NSImage? = await Task.detached(priority: .utility) {
            let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageIfAbsent: true,
                                         kCGImageSourceCreateThumbnailWithTransform: true,
                                         kCGImageSourceShouldCacheImmediately: true,
                                         kCGImageSourceThumbnailMaxPixelSize: maxPixel]
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }.value
        if let image { cache.setObject(image, forKey: cacheKey(url, maxPixel: maxPixel)) }
        return image
    }

    /// Thumbnail for a video, taken from its low-res proxy (DJI `.LRF`, which is an MP4).
    /// Returns nil when the clip has no proxy, so the caller keeps its film icon.
    func loadVideo(_ item: MediaItem, maxPixel: Int) async -> NSImage? {
        guard let proxy = Self.proxyURL(for: item) else { return nil }
        if let hit = cached(proxy, maxPixel: maxPixel) { return hit }
        // .LRF has an unknown extension, so tell AVFoundation it is MP4.
        let asset = AVURLAsset(url: proxy, options: [AVURLAssetOverrideMIMETypeKey: "video/mp4"])
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        generator.requestedTimeToleranceBefore = .positiveInfinity
        generator.requestedTimeToleranceAfter = .positiveInfinity
        var cg: CGImage?
        for seconds in [1.0, 0.0] {   // 1 s in avoids black first frames; fall back to 0 for very short clips
            if let frame = try? await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image {
                cg = frame
                break
            }
        }
        guard let cg else { return nil }
        let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        cache.setObject(image, forKey: cacheKey(proxy, maxPixel: maxPixel))
        return image
    }

    /// The clip's `.LRF` proxy: an attached sidecar if proxies are included, otherwise a same-stem file next to it.
    static func proxyURL(for item: MediaItem) -> URL? {
        if let sidecar = item.sidecars.first(where: { $0.url.pathExtension.lowercased() == "lrf" }) {
            return sidecar.url
        }
        let dir = item.url.deletingLastPathComponent()
        let stem = item.url.deletingPathExtension().lastPathComponent.lowercased()
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return nil }
        let match = names.first {
            let n = $0 as NSString
            return n.pathExtension.lowercased() == "lrf" && n.deletingPathExtension.lowercased() == stem
        }
        return match.map { dir.appendingPathComponent($0) }
    }
}
