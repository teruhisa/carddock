import Foundation
import ImageIO

public enum MediaClassifier {
    static let photoExtensions: Set<String> = [
        "jpg", "jpeg", "arw", "dng", "heic", "heif", "hif", "cr2", "cr3",
        "nef", "nrw", "raf", "orf", "rw2", "insp", "gpr",
    ]
    static let rawPhotoExtensions: Set<String> = [
        "arw", "dng", "cr2", "cr3", "nef", "nrw", "raf", "orf", "rw2", "gpr",
    ]
    static let videoExtensions: Set<String> = ["mp4", "mov", "mts", "m2ts", "insv", "avi"]
    static let sidecarExtensions: Set<String> = ["xml", "srt", "thm"]
    static let proxyExtensions: Set<String> = ["lrf", "lrv"]

    public static func kind(forExtension ext: String) -> MediaKind? {
        let e = ext.lowercased()
        if photoExtensions.contains(e) { return .photo }
        if videoExtensions.contains(e) { return .video }
        return nil
    }

    public static func isRAWExtension(_ ext: String) -> Bool {
        rawPhotoExtensions.contains(ext.lowercased())
    }

    public static func isSidecarExtension(_ ext: String, includeProxies: Bool) -> Bool {
        let e = ext.lowercased()
        if sidecarExtensions.contains(e) { return true }
        return includeProxies && proxyExtensions.contains(e)
    }
}

public struct CaptureInfo: Equatable, Sendable {
    public let date: Date
    public let utcOffsetSeconds: Int?
    public init(date: Date, utcOffsetSeconds: Int?) {
        self.date = date
        self.utcOffsetSeconds = utcOffsetSeconds
    }
}

public protocol MetadataReading: Sendable {
    func captureInfo(for url: URL, kind: MediaKind) -> CaptureInfo?
}

public struct ImageIOMetadataReader: MetadataReading {
    private let calendar: Calendar

    public init(timeZone: TimeZone = .current) {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        calendar = c
    }

    public func captureInfo(for url: URL, kind: MediaKind) -> CaptureInfo? {
        guard kind == .photo else { return nil }
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, opts),
              CGImageSourceGetCount(src) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, opts) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let original = exif[kCGImagePropertyExifDateTimeOriginal] as? String,
              let date = ExifDate.parse(original, calendar: calendar) else { return nil }
        let offset = (exif[kCGImagePropertyExifOffsetTimeOriginal] as? String).flatMap(ExifDate.parseOffset)
        return CaptureInfo(date: date, utcOffsetSeconds: offset)
    }
}

/// EXIF "yyyy:MM:dd HH:mm:ss" helpers.
enum ExifDate {
    static func components(_ s: String) -> DateComponents? {
        let digits = s.unicodeScalars.split { !CharacterSet.decimalDigits.contains($0) }.map { String($0) }
        guard digits.count >= 6, let y = Int(digits[0]), let mo = Int(digits[1]), let d = Int(digits[2]),
              let h = Int(digits[3]), let mi = Int(digits[4]), let se = Int(digits[5]),
              (1...9999).contains(y), (1...12).contains(mo), (1...31).contains(d),
              (0...23).contains(h), (0...59).contains(mi), (0...59).contains(se) else { return nil }
        let c = DateComponents(year: y, month: mo, day: d, hour: h, minute: mi, second: se)
        guard c.isValidDate(in: utcCalendar) else { return nil }
        return c
    }

    static func parse(_ s: String, calendar: Calendar) -> Date? {
        guard let c = components(s) else { return nil }
        return calendar.date(from: c)
    }

    /// Parses "±HH:MM" (or "±HHMM") into seconds east of UTC.
    static func parseOffset(_ s: String) -> Int? {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\0")))
        guard let first = t.first, first == "+" || first == "-" else { return nil }
        let digits = t.dropFirst().filter(\.isNumber)
        guard digits.count == 4, let h = Int(digits.prefix(2)), let m = Int(digits.suffix(2)) else { return nil }
        let secs = h * 3600 + m * 60
        return first == "-" ? -secs : secs
    }

    static func formatOffset(_ seconds: Int) -> String {
        let sign = seconds < 0 ? "-" : "+"
        let a = abs(seconds)
        return String(format: "%@%02d:%02d", sign, a / 3600, (a % 3600) / 60)
    }

    static let utcCalendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
}

public struct CardScanner: Sendable {
    public let metadata: any MetadataReading
    public let includeProxies: Bool

    public init(metadata: any MetadataReading = ImageIOMetadataReader(), includeProxies: Bool = false) {
        self.metadata = metadata
        self.includeProxies = includeProxies
    }

    // MARK: Brand detection

    public func detectBrand(volumeRoot: URL) -> CameraBrand? {
        let fm = FileManager.default
        let m4root = child(of: volumeRoot, named: "PRIVATE").flatMap { child(of: $0, named: "M4ROOT") }
        let dcim = child(of: volumeRoot, named: "DCIM")
        let subs: [String] = dcim.map { d in
            ((try? fm.contentsOfDirectory(at: d, includingPropertiesForKeys: [.isDirectoryKey])) ?? [])
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
                .map { $0.lastPathComponent.lowercased() }
        } ?? []

        if m4root != nil || subs.contains(where: { $0.hasSuffix("msdcf") }) { return .sony }
        if subs.contains(where: { $0.hasPrefix("dji_") || $0.hasSuffix("media") }) { return .dji }
        if subs.contains(where: { $0.hasSuffix("gopro") }) { return .gopro }
        if subs.contains(where: { $0.hasPrefix("camera0") }) { return .insta360 }
        if subs.contains(where: { $0.hasSuffix("canon") }) { return .canon }
        if subs.contains(where: { $0.hasSuffix("nikon") }) { return .nikon }
        if subs.contains(where: { $0.hasSuffix("_fuji") }) { return .fujifilm }
        if dcim != nil { return .generic }
        return nil
    }

    /// Finds a directory directly inside `dir` whose name matches `name` case-insensitively.
    private func child(of dir: URL, named name: String) -> URL? {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.isDirectoryKey]) else { return nil }
        return entries.first {
            $0.lastPathComponent.caseInsensitiveCompare(name) == .orderedSame
                && (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        }
    }

    // MARK: Scanning

    private struct Pending {
        let id: String
        let url: URL
        let kind: MediaKind
        let size: Int64
        let mtime: Date
        let sidecars: [Sidecar]
    }

    public func scan(volumeRoot: URL) throws -> [MediaItem] {
        var pending: [Pending] = []
        if let dcim = child(of: volumeRoot, named: "DCIM") {
            try walk(dcim, relative: dcim.lastPathComponent, recursive: true, into: &pending)
        }
        if let priv = child(of: volumeRoot, named: "PRIVATE"),
           let m4 = child(of: priv, named: "M4ROOT"),
           let clip = child(of: m4, named: "CLIP") {
            let rel = [priv.lastPathComponent, m4.lastPathComponent, clip.lastPathComponent].joined(separator: "/")
            try walk(clip, relative: rel, recursive: false, into: &pending)
        }

        let reader = metadata
        var infos = [CaptureInfo?](repeating: nil, count: pending.count)
        infos.withUnsafeMutableBufferPointer { buf in
            let base = buf.baseAddress!
            nonisolated(unsafe) let out = base
            let work = pending
            DispatchQueue.concurrentPerform(iterations: work.count) { i in
                out[i] = reader.captureInfo(for: work[i].url, kind: work[i].kind)
            }
        }

        let items = pending.enumerated().map { i, p -> MediaItem in
            let info = infos[i]
            return MediaItem(id: p.id, url: p.url, kind: p.kind, captureDate: info?.date ?? p.mtime,
                             size: p.size, sidecars: p.sidecars, cameraUTCOffsetSeconds: info?.utcOffsetSeconds)
        }
        return items.sortedByCapture()
    }

    private func walk(_ dir: URL, relative: String, recursive: Bool, into out: inout [Pending]) throws {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        let entries = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys)

        struct Entry { let url: URL; let name: String; let size: Int64; let mtime: Date }
        var files: [Entry] = []
        var subdirs: [URL] = []
        for u in entries {
            let name = u.lastPathComponent
            if name.hasPrefix(".") { continue }
            let v = try? u.resourceValues(forKeys: Set(keys))
            if v?.isDirectory == true {
                if recursive { subdirs.append(u) }
            } else if v?.isRegularFile == true {
                files.append(Entry(url: u, name: name, size: Int64(v?.fileSize ?? 0),
                                   mtime: v?.contentModificationDate ?? Date(timeIntervalSince1970: 0)))
            }
        }

        // Candidate sidecars by lowercased stem.
        var sidecarsByStem: [String: [Entry]] = [:]
        for f in files {
            let ext = (f.name as NSString).pathExtension
            guard MediaClassifier.kind(forExtension: ext) == nil,
                  MediaClassifier.isSidecarExtension(ext, includeProxies: includeProxies) else { continue }
            let stem = (f.name as NSString).deletingPathExtension.lowercased()
            sidecarsByStem[stem, default: []].append(f)
        }

        let mediaFiles: [(entry: Entry, kind: MediaKind)] = files.compactMap { f in
            guard let kind = MediaClassifier.kind(forExtension: (f.name as NSString).pathExtension) else {
                return nil
            }
            return (f, kind)
        }.sorted { lhs, rhs in
            if lhs.kind != rhs.kind {
                return lhs.kind == .video
            }
            let cmp = lhs.entry.name.caseInsensitiveCompare(rhs.entry.name)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return lhs.entry.name < rhs.entry.name
        }

        var claimedSidecarURLs: Set<URL> = []
        for (f, kind) in mediaFiles {
            let stem = (f.name as NSString).deletingPathExtension.lowercased()
            let candidates = (sidecarsByStem[stem] ?? []) + (sidecarsByStem[stem + "m01"] ?? [])
            let matches = candidates.filter { claimedSidecarURLs.insert($0.url).inserted }
            let sidecars = matches.sorted { $0.name < $1.name }.map { Sidecar(url: $0.url, size: $0.size) }
            out.append(Pending(id: relative + "/" + f.name, url: f.url, kind: kind, size: f.size,
                               mtime: f.mtime, sidecars: sidecars))
        }

        for d in subdirs {
            try walk(d, relative: relative + "/" + d.lastPathComponent, recursive: true, into: &out)
        }
    }
}
