import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import CryptoKit
@testable import CardImportCore

/// Shared test helpers. Not a test file.
enum Fx {
    static let utc = TimeZone(identifier: "UTC")!
    static let tokyo = TimeZone(identifier: "Asia/Tokyo")!
    static let losAngeles = TimeZone(identifier: "America/Los_Angeles")!

    static var utcCal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = utc
        return c
    }

    static func tempDir() throws -> URL {
        let u = FileManager.default.temporaryDirectory
            .appendingPathComponent("cardimport-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// Parses "yyyy-MM-dd HH:mm:ss" in `tz` (UTC by default).
    static func date(_ s: String, tz: TimeZone = utc) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        guard let d = f.date(from: s) else { fatalError("bad test date \(s)") }
        return d
    }

    /// Creates a file of `bytes` bytes filled with `fill` at `root/rel`, creating folders.
    @discardableResult
    static func file(_ root: URL, _ rel: String, bytes: Int = 16, fill: UInt8 = 0xAB, mtime: Date? = nil) throws -> URL {
        let url = root.appendingPathComponent(rel)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: fill, count: bytes).write(to: url)
        if let mtime { try setMTime(url, mtime) }
        return url
    }

    static func setMTime(_ url: URL, _ date: Date) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    static func dir(_ root: URL, _ rel: String) throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(rel), withIntermediateDirectories: true)
    }

    /// In-memory MediaItem for pure logic tests. `date` is "yyyy-MM-dd HH:mm:ss" UTC.
    static func item(_ id: String, _ kind: MediaKind = .photo, _ date: String,
                     size: Int64 = 100, offset: Int? = nil, sidecars: [Sidecar] = []) -> MediaItem {
        MediaItem(id: id,
                  url: URL(fileURLWithPath: "/Volumes/CARD").appendingPathComponent(id),
                  kind: kind, captureDate: Fx.date(date), size: size,
                  sidecars: sidecars, cameraUTCOffsetSeconds: offset)
    }

    /// Writes an 8x8 image of `type` with EXIF and TIFF date tags. Pass nil `dateTimeOriginal` for no date tags.
    static func image(at url: URL, type: UTType, dateTimeOriginal: String?, offsetTime: String? = nil, mtime: Date? = nil) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let ctx = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let img = ctx.makeImage()!
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        var props: [CFString: Any] = [:]
        if let d = dateTimeOriginal {
            var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: d,
                                         kCGImagePropertyExifDateTimeDigitized: d]
            if let o = offsetTime {
                exif[kCGImagePropertyExifOffsetTime] = o
                exif[kCGImagePropertyExifOffsetTimeOriginal] = o
                exif[kCGImagePropertyExifOffsetTimeDigitized] = o
            }
            props[kCGImagePropertyExifDictionary] = exif
            props[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFDateTime: d]
        }
        CGImageDestinationAddImage(dest, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
        if let mtime { try setMTime(url, mtime) }
    }

    struct ExifDates: Equatable {
        var original: String?
        var digitized: String?
        var tiffDateTime: String?
        var offsetOriginal: String?
    }

    /// Reads date tags back with ImageIO, using `hint` so RAW extensions are parsed as TIFF.
    static func exifDates(_ url: URL, hint: UTType) throws -> ExifDates {
        let data = try Data(contentsOf: url)
        let opts = [kCGImageSourceTypeIdentifierHint: hint.identifier] as CFDictionary
        guard let src = CGImageSourceCreateWithData(data as CFData, opts),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        return ExifDates(original: exif[kCGImagePropertyExifDateTimeOriginal] as? String,
                         digitized: exif[kCGImagePropertyExifDateTimeDigitized] as? String,
                         tiffDateTime: tiff[kCGImagePropertyTIFFDateTime] as? String,
                         offsetOriginal: exif[kCGImagePropertyExifOffsetTimeOriginal] as? String)
    }

    static func sha256(_ url: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
    }

    /// Relative path → SHA-256 for every regular file under `root`.
    static func tree(_ root: URL) throws -> [String: String] {
        var out: [String: String] = [:]
        let base = root.standardizedFileURL.path
        let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey])!
        for case let u as URL in e {
            guard (try u.resourceValues(forKeys: [.isRegularFileKey])).isRegularFile == true else { continue }
            let rel = String(u.standardizedFileURL.path.dropFirst(base.count + 1))
            out[rel] = try sha256(u)
        }
        return out
    }

    /// Number of times the ASCII string `s` appears in the file's bytes.
    static func occurrences(of s: String, in url: URL) throws -> Int {
        let data = try Data(contentsOf: url), needle = Data(s.utf8)
        var count = 0, range = data.startIndex..<data.endIndex
        while let found = data.range(of: needle, in: range) {
            count += 1
            range = found.upperBound..<data.endIndex
        }
        return count
    }

    static func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }

    /// Default preferences with a destination, for model tests.
    static func prefs(destination: String? = "/tmp/card-import-dest", eject: Bool = true, gap: Double = 48) -> Preferences {
        var p = Preferences()
        p.destinationPath = destination
        p.ejectWhenDone = eject
        p.clusterGapHours = gap
        return p
    }

    static let card = MountedCard(volumeURL: URL(fileURLWithPath: "/Volumes/Untitled"),
                                  volumeUUID: "UUID-SONY-1", name: "Untitled", brand: .sony)
}

/// Metadata reader returning fixed answers by file name; nil for anything else.
struct FixedReader: MetadataReading {
    let map: [String: CaptureInfo]
    func captureInfo(for url: URL, kind: MediaKind) -> CaptureInfo? { map[url.lastPathComponent] }
}
