import Foundation
import ImageIO

/// Ensures a copied destination file is owner-writable before in-place metadata patching.
/// In-camera protected shots often carry read-only POSIX permissions (`0444`) or the BSD
/// immutable flag preserved by `FileManager.copyItem`.
func ensureOwnerWritable(_ url: URL) {
    let fm = FileManager.default
    guard let attrs = try? fm.attributesOfItem(atPath: url.path) else { return }
    if (attrs[.immutable] as? Bool) == true {
        try? fm.setAttributes([.immutable: false], ofItemAtPath: url.path)
    }
    if let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue, (perms & 0o200) == 0 {
        try? fm.setAttributes([.posixPermissions: perms | 0o200], ofItemAtPath: url.path)
    }
}

public enum TimeShiftOutcome: Equatable, Sendable { case patchedInPlace, wroteXMPSidecar(URL) }
public enum TimeShiftError: Error, Equatable { case unreadable, noDateTags, sidecarExists }

public enum TimestampWriter {
    static let dateTags: Set<UInt16> = [0x0132, 0x9003, 0x9004]
    static let offsetTags: Set<UInt16> = [0x9010, 0x9011, 0x9012]

    public static func shift(fileAt url: URL, by offset: TimeInterval, newUTCOffsetSeconds: Int?) throws -> TimeShiftOutcome {
        guard let data = try? Data(contentsOf: url) else { throw TimeShiftError.unreadable }
        var bytes = [UInt8](data)

        if bytes.count >= 2 && bytes[0] == 0xFF && bytes[1] == 0xD8 {
            let found = try patchJPEG(&bytes, offset: offset, newUTC: newUTCOffsetSeconds)
            guard found > 0 else { throw TimeShiftError.noDateTags }
            try writeInPlace(bytes, original: data, to: url)
            return .patchedInPlace
        }
        if isTIFFHeader(bytes) {
            var patcher = TIFFPatcher(bytes: bytes, base: 0, offset: offset, newUTC: newUTCOffsetSeconds)
            try patcher.run()
            guard patcher.dateTagsFound > 0 else { throw TimeShiftError.noDateTags }
            try writeInPlace(patcher.bytes, original: data, to: url)
            return .patchedInPlace
        }
        return try writeXMPSidecar(for: url, offset: offset, newUTC: newUTCOffsetSeconds)
    }

    static func isTIFFHeader(_ b: [UInt8]) -> Bool {
        guard b.count >= 8 else { return false }
        let h = Array(b[0..<4])
        return h == [0x49, 0x49, 0x2A, 0x00]          // II*\0
            || h == [0x4D, 0x4D, 0x00, 0x2A]          // MM\0*
            || h == [0x49, 0x49, 0x52, 0x4F]          // IIRO (ORF)
            || h == [0x49, 0x49, 0x55, 0x00]          // IIU\0 (RW2)
    }

    /// Overwrites only the changed byte ranges so the file keeps its identity and size.
    private static func writeInPlace(_ bytes: [UInt8], original: Data, to url: URL) throws {
        guard bytes.count == original.count else { throw TimeShiftError.unreadable }
        ensureOwnerWritable(url)
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        let orig = [UInt8](original)
        var i = 0
        while i < bytes.count {
            if bytes[i] == orig[i] { i += 1; continue }
            var j = i
            while j < bytes.count && bytes[j] != orig[j] { j += 1 }
            try handle.seek(toOffset: UInt64(i))
            try handle.write(contentsOf: Data(bytes[i..<j]))
            i = j
        }
        try handle.synchronize()
    }

    /// Returns the number of date tags found across all Exif APP1 segments.
    private static func patchJPEG(_ b: inout [UInt8], offset: TimeInterval, newUTC: Int?) throws -> Int {
        var found = 0
        var i = 2
        while i + 4 <= b.count {
            guard b[i] == 0xFF else { break }
            let marker = b[i + 1]
            if marker == 0xFF { i += 1; continue }                       // fill byte
            if marker == 0xD8 || marker == 0x01 || (0xD0...0xD7).contains(marker) { i += 2; continue }
            if marker == 0xDA || marker == 0xD9 { break }                // start of scan / end of image
            let len = Int(b[i + 2]) << 8 | Int(b[i + 3])
            guard len >= 2, i + 2 + len <= b.count else { throw TimeShiftError.unreadable }
            let exifHeader: [UInt8] = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]   // "Exif\0\0"
            if marker == 0xE1, len >= 8 + 6, Array(b[(i + 4)..<(i + 10)]) == exifHeader {
                let segmentEnd = i + 2 + len
                var patcher = TIFFPatcher(bytes: b, base: i + 10, limit: segmentEnd, offset: offset, newUTC: newUTC)
                try patcher.run()
                b = patcher.bytes
                found += patcher.dateTagsFound
            }
            i += 2 + len
        }
        return found
    }

    // MARK: XMP sidecar

    private static func writeXMPSidecar(for url: URL, offset: TimeInterval, newUTC: Int?) throws -> TimeShiftOutcome {
        let xmp = url.deletingPathExtension().appendingPathExtension("xmp")
        if FileManager.default.fileExists(atPath: xmp.path) { throw TimeShiftError.sidecarExists }

        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              CGImageSourceGetCount(src) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else {
            throw TimeShiftError.unreadable
        }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let raw = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String)
            ?? (tiff[kCGImagePropertyTIFFDateTime] as? String)
        let cal = ExifDate.utcCalendar
        guard let raw, let date = ExifDate.parse(raw, calendar: cal) else { throw TimeShiftError.unreadable }

        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date.addingTimeInterval(offset))
        var stamp = String(format: "%04d-%02d-%02dT%02d:%02d:%02d",
                           c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        if let newUTC { stamp += ExifDate.formatOffset(newUTC) }

        let text = """
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>
        <x:xmpmeta xmlns:x="adobe:ns:meta/" x:xmptk="CardDock">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description rdf:about=""
            xmlns:exif="http://ns.adobe.com/exif/1.0/"
            xmlns:xmp="http://ns.adobe.com/xap/1.0/"
           exif:DateTimeOriginal="\(stamp)"
           xmp:CreateDate="\(stamp)"/>
         </rdf:RDF>
        </x:xmpmeta>
        <?xpacket end="w"?>

        """
        do {
            try Data(text.utf8).write(to: xmp, options: [.withoutOverwriting])
        } catch {
            if FileManager.default.fileExists(atPath: xmp.path) { throw TimeShiftError.sidecarExists }
            throw error
        }
        return .wroteXMPSidecar(xmp)
    }
}

/// Walks a TIFF structure (IFD chain plus Exif and SubIFDs) and rewrites date and offset tags in place.
struct TIFFPatcher {
    var bytes: [UInt8]
    let base: Int
    let limit: Int
    let offset: TimeInterval
    let newUTC: Int?
    private(set) var dateTagsFound = 0
    private var little = true
    private var visited: Set<Int> = []

    init(bytes: [UInt8], base: Int, limit: Int? = nil, offset: TimeInterval, newUTC: Int?) {
        self.bytes = bytes
        self.base = base
        self.limit = limit ?? bytes.count
        self.offset = offset
        self.newUTC = newUTC
    }

    mutating func run() throws {
        guard base + 8 <= limit else { throw TimeShiftError.unreadable }
        switch (bytes[base], bytes[base + 1]) {
        case (0x49, 0x49): little = true
        case (0x4D, 0x4D): little = false
        default: throw TimeShiftError.unreadable
        }
        let first = Int(u32(base + 4))
        try walkIFD(first)
    }

    private func u16(_ p: Int) -> UInt16 {
        little ? UInt16(bytes[p]) | UInt16(bytes[p + 1]) << 8
               : UInt16(bytes[p]) << 8 | UInt16(bytes[p + 1])
    }

    private func u32(_ p: Int) -> UInt32 {
        let b0 = UInt32(bytes[p]), b1 = UInt32(bytes[p + 1]), b2 = UInt32(bytes[p + 2]), b3 = UInt32(bytes[p + 3])
        return little ? b0 | b1 << 8 | b2 << 16 | b3 << 24 : b0 << 24 | b1 << 16 | b2 << 8 | b3
    }

    private mutating func walkIFD(_ relOffset: Int) throws {
        var next = relOffset
        var depth = 0
        while next != 0 && depth < 64 {
            depth += 1
            let p = base + next
            guard next > 0, p + 2 <= limit, !visited.contains(p) else { return }
            visited.insert(p)
            let count = Int(u16(p))
            guard p + 2 + count * 12 + 4 <= limit else { throw TimeShiftError.unreadable }
            var children: [Int] = []
            for k in 0..<count {
                let e = p + 2 + k * 12
                let tag = u16(e), type = u16(e + 2), n = Int(u32(e + 4))
                switch tag {
                case 0x8769:                                 // Exif IFD
                    children.append(Int(u32(e + 8)))
                case 0x014A:                                 // SubIFDs
                    if n == 1 { children.append(Int(u32(e + 8))) }
                    else if n > 1 {
                        let at = base + Int(u32(e + 8))
                        if at >= base, at + n * 4 <= limit {
                            for s in 0..<n { children.append(Int(u32(at + s * 4))) }
                        }
                    }
                default:
                    guard type == 2 else { break }
                    if TimestampWriter.dateTags.contains(tag) {
                        if patchDate(entry: e, count: n) {
                            dateTagsFound += 1
                        }
                    } else if TimestampWriter.offsetTags.contains(tag), let newUTC {
                        patchASCII(entry: e, count: n, value: ExifDate.formatOffset(newUTC))
                    }
                }
            }
            for c in children where c != 0 { try walkIFD(c) }
            next = Int(u32(p + 2 + count * 12))
        }
    }

    private func valueLocation(entry e: Int, count n: Int) -> Int? {
        let at = n <= 4 ? e + 8 : base + Int(u32(e + 8))
        guard at >= base, at + n <= limit else { return nil }
        return at
    }

    private mutating func patchDate(entry e: Int, count n: Int) -> Bool {
        guard n >= 19, let at = valueLocation(entry: e, count: n) else { return false }
        let old = String(decoding: bytes[at..<(at + 19)], as: UTF8.self)
        let cal = ExifDate.utcCalendar
        guard let date = ExifDate.parse(old, calendar: cal) else { return false }
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date.addingTimeInterval(offset))
        let s = String(format: "%04d:%02d:%02d %02d:%02d:%02d",
                       c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
        let new = Array(s.utf8)
        guard new.count == 19 else { return false }
        bytes.replaceSubrange(at..<(at + 19), with: new)
        return true
    }

    private mutating func patchASCII(entry e: Int, count n: Int, value: String) {
        let v = Array(value.utf8)
        guard n >= v.count, let at = valueLocation(entry: e, count: n) else { return }
        bytes.replaceSubrange(at..<(at + v.count), with: v)
        for k in (at + v.count)..<(at + n) { bytes[k] = 0 }
    }
}

public enum TimeOffsetAdvisor {
    public static func suggestedOffset(cameraUTCOffsetSeconds: Int?, targetTimeZone: TimeZone, at date: Date) -> TimeInterval? {
        guard let cam = cameraUTCOffsetSeconds else { return nil }
        let target = targetTimeZone.secondsFromGMT(for: date)
        guard target != cam else { return nil }
        return TimeInterval(target - cam)
    }

    public static func offset(phoneDate: Date, cameraDate: Date, targetTimeZone: TimeZone, cameraReadTimeZone: TimeZone) -> TimeInterval {
        let phoneWall = phoneDate.timeIntervalSince1970 + Double(targetTimeZone.secondsFromGMT(for: phoneDate))
        let cameraWall = cameraDate.timeIntervalSince1970 + Double(cameraReadTimeZone.secondsFromGMT(for: cameraDate))
        return ((phoneWall - cameraWall) / 60).rounded() * 60
    }

    public static func format(_ offset: TimeInterval) -> String {
        let total = Int((abs(offset) / 60).rounded())
        return String(format: "%@%02d:%02d", offset < 0 ? "-" : "+", total / 60, total % 60)
    }
}

/// Reads the capture timestamp from a local phone photo (drag-and-drop or file picker) for zero-setup clock anchoring.
public enum PhonePhotoAnchorReader {
    public static func captureDate(for url: URL, fallbackTimeZone: TimeZone = .current) -> Date? {
        let opts = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let src = CGImageSourceCreateWithURL(url as CFURL, opts),
              CGImageSourceGetCount(src) > 0,
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, opts) as? [CFString: Any] else {
            return nil
        }
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
        let raw = (exif[kCGImagePropertyExifDateTimeOriginal] as? String)
            ?? (exif[kCGImagePropertyExifDateTimeDigitized] as? String)
            ?? (tiff[kCGImagePropertyTIFFDateTime] as? String)
        guard let raw else { return nil }

        let offsetStr = (exif[kCGImagePropertyExifOffsetTimeOriginal] as? String)
            ?? (exif[kCGImagePropertyExifOffsetTimeDigitized] as? String)
            ?? (exif[kCGImagePropertyExifOffsetTime] as? String)
        let tz: TimeZone
        if let offsetSecs = offsetStr.flatMap(ExifDate.parseOffset),
           let explicit = TimeZone(secondsFromGMT: offsetSecs) {
            tz = explicit
        } else {
            tz = fallbackTimeZone
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return ExifDate.parse(raw, calendar: cal)
    }
}

public enum VideoTimeShiftOutcome: Equatable, Sendable {
    case patchedContainerAndFileDates
    case updatedFileDatesOnly
}

/// Lossless, constant-memory in-place video timestamp shifter.
/// Patches ISOBMFF / QuickTime container header atoms (`mvhd`, `tkhd`, `mdhd`) when present and updates file dates.
public enum VideoTimestampWriter {
    private static let quickTimeEpochOffset: TimeInterval = 2_082_844_800 // 1904-01-01 to 1970-01-01

    public static func shift(fileAt url: URL, by offset: TimeInterval) throws -> VideoTimeShiftOutcome {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { throw TimeShiftError.unreadable }

        // Snapshot original filesystem dates BEFORE patching container bytes (writing bumps mtime to now).
        let attrs = try fm.attributesOfItem(atPath: url.path)
        var updates: [FileAttributeKey: Any] = [:]
        if let created = attrs[.creationDate] as? Date {
            updates[.creationDate] = created.addingTimeInterval(offset)
        }
        if let modified = attrs[.modificationDate] as? Date {
            updates[.modificationDate] = modified.addingTimeInterval(offset)
        }

        ensureOwnerWritable(url)
        let patchedAtoms = (try? patchISOBMFF(fileAt: url, by: offset)) ?? 0

        // Apply shifted creation & modification dates so Finder and editors stay consistent.
        if !updates.isEmpty {
            try fm.setAttributes(updates, ofItemAtPath: url.path)
        }

        return patchedAtoms > 0 ? .patchedContainerAndFileDates : .updatedFileDatesOnly
    }

    private static func patchISOBMFF(fileAt url: URL, by offset: TimeInterval) throws -> Int {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let fileEnd = try handle.seekToEnd()
        guard fileEnd >= 16 else { return 0 }

        var patched = 0
        try walkBoxes(handle: handle, start: 0, end: fileEnd, depth: 0, offset: offset, patched: &patched)
        if patched > 0 { try handle.synchronize() }
        return patched
    }

    private static func walkBoxes(handle: FileHandle, start: UInt64, end: UInt64, depth: Int,
                                  offset: TimeInterval, patched: inout Int) throws {
        guard depth < 6 else { return }
        var pos = start
        var steps = 0
        while pos + 8 <= end && steps < 4096 {
            steps += 1
            try handle.seek(toOffset: pos)
            guard let header = try handle.read(upToCount: 8), header.count == 8 else { break }
            let size32 = readBE32(header, at: 0)
            let type = String(decoding: header[4..<8], as: UTF8.self)
            var headerSize: UInt64 = 8
            var boxSize: UInt64
            if size32 == 0 {
                boxSize = end - pos
            } else if size32 == 1 {
                guard pos + 16 <= end, let ext = try handle.read(upToCount: 8), ext.count == 8 else { break }
                boxSize = readBE64(ext, at: 0)
                headerSize = 16
            } else {
                boxSize = UInt64(size32)
            }
            guard boxSize >= headerSize, pos + boxSize <= end else { break }
            let payloadStart = pos + headerSize
            let boxEnd = pos + boxSize

            switch type {
            case "moov", "trak", "mdia":
                try walkBoxes(handle: handle, start: payloadStart, end: boxEnd, depth: depth + 1,
                              offset: offset, patched: &patched)
            case "mvhd", "tkhd", "mdhd":
                if try patchFullBoxTimestamps(handle: handle, payloadStart: payloadStart, boxEnd: boxEnd, offset: offset) {
                    patched += 1
                }
            default:
                break
            }
            pos = boxEnd
        }
    }

    /// Patches creation_time and modification_time at the start of a FullBox (`mvhd`, `tkhd`, `mdhd`).
    private static func patchFullBoxTimestamps(handle: FileHandle, payloadStart: UInt64,
                                               boxEnd: UInt64, offset: TimeInterval) throws -> Bool {
        guard payloadStart + 12 <= boxEnd else { return false }
        try handle.seek(toOffset: payloadStart)
        guard let versionHeader = try handle.read(upToCount: 4), versionHeader.count == 4 else { return false }
        let version = versionHeader[0]
        let delta = Int64(offset.rounded())

        if version == 0 {
            guard payloadStart + 12 <= boxEnd, let buf = try handle.read(upToCount: 8), buf.count == 8 else { return false }
            let c = readBE32(buf, at: 0)
            let m = readBE32(buf, at: 4)
            guard c > 0 || m > 0 else { return false }
            let newC = c > 0 ? UInt32(clamping: Int64(c) + delta) : 0
            let newM = m > 0 ? UInt32(clamping: Int64(m) + delta) : 0
            try handle.seek(toOffset: payloadStart + 4)
            try handle.write(contentsOf: writeBE32(newC) + writeBE32(newM))
            return true
        } else if version == 1 {
            guard payloadStart + 20 <= boxEnd, let buf = try handle.read(upToCount: 16), buf.count == 16 else { return false }
            let c = readBE64(buf, at: 0)
            let m = readBE64(buf, at: 8)
            guard c > 0 || m > 0 else { return false }
            let newC = c > 0 ? shiftU64(c, by: delta) : 0
            let newM = m > 0 ? shiftU64(m, by: delta) : 0
            try handle.seek(toOffset: payloadStart + 4)
            try handle.write(contentsOf: writeBE64(newC) + writeBE64(newM))
            return true
        }
        return false
    }

    private static func shiftU64(_ value: UInt64, by delta: Int64) -> UInt64 {
        if delta >= 0 {
            let add = UInt64(delta)
            return value > UInt64.max - add ? UInt64.max : value + add
        } else {
            let sub = UInt64(delta == Int64.min ? UInt64(Int64.max) + 1 : UInt64(-delta))
            return value > sub ? value - sub : 0
        }
    }

    private static func readBE32(_ data: Data, at i: Int) -> UInt32 {
        let s = data.startIndex + i
        return UInt32(data[s]) << 24 | UInt32(data[s + 1]) << 16 | UInt32(data[s + 2]) << 8 | UInt32(data[s + 3])
    }

    private static func readBE64(_ data: Data, at i: Int) -> UInt64 {
        UInt64(readBE32(data, at: i)) << 32 | UInt64(readBE32(data, at: i + 4))
    }

    private static func writeBE32(_ v: UInt32) -> Data {
        Data([UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)])
    }

    private static func writeBE64(_ v: UInt64) -> Data {
        writeBE32(UInt32((v >> 32) & 0xFFFF_FFFF)) + writeBE32(UInt32(v & 0xFFFF_FFFF))
    }

    /// Converts a Date to QuickTime 1904-epoch seconds (useful for tests & inspection).
    public static func quickTimeSeconds(for date: Date) -> UInt64 {
        let s = date.timeIntervalSince1970 + quickTimeEpochOffset
        return s > 0 ? UInt64(s.rounded()) : 0
    }
}
