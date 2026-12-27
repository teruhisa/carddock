import Foundation

public enum ImportError: Error, Equatable {
    case emptyEventName, nothingSelected, noDestination, insufficientSpace(shortBy: Int64), existingFolderMissing
}

public enum ImportPlanner {
    public static func sanitize(_ eventName: String) -> String {
        var s = eventName.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        s = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        while s.hasPrefix(".") { s.removeFirst() }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Earliest capture date with `photoOffset` applied to photos only.
    static func earliestDate(_ items: [MediaItem], photoOffset: TimeInterval) -> Date? {
        items.map { $0.kind == .photo ? $0.captureDate.addingTimeInterval(photoOffset) : $0.captureDate }.min()
    }

    static func dayString(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func folderName(eventName: String, items: [MediaItem], photoOffset: TimeInterval,
                                  calendar: Calendar) throws -> String {
        let name = sanitize(eventName)
        guard !name.isEmpty else { throw ImportError.emptyEventName }
        guard let first = earliestDate(items, photoOffset: photoOffset) else { throw ImportError.nothingSelected }
        return dayString(first, calendar: calendar) + " " + name
    }

    public static func subfolder(for kind: MediaKind) -> String {
        switch kind {
        case .photo: return "Photos"
        case .video: return "Videos"
        }
    }

    public static func requiredBytes(_ items: [MediaItem]) -> Int64 {
        items.reduce(0) { $0 + $1.totalBytes }
    }

    public static func uniqueDestination(for url: URL, fileManager: FileManager = .default) -> URL {
        guard fileManager.fileExists(atPath: url.path) else { return url }
        let dir = url.deletingLastPathComponent()
        let ext = url.pathExtension
        let stem = url.deletingPathExtension().lastPathComponent
        var n = 1
        while true {
            let name = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            let candidate = dir.appendingPathComponent(name)
            if !fileManager.fileExists(atPath: candidate.path) { return candidate }
            n += 1
        }
    }
}

public enum SpaceResult: Equatable, Sendable { case ok, insufficient(shortBy: Int64) }

public enum SpaceChecker {
    public static let margin: Double = 0.02

    public static func needed(_ required: Int64) -> Int64 {
        required + Int64((Double(required) * margin).rounded(.up))
    }

    public static func check(required: Int64, available: Int64) -> SpaceResult {
        let need = needed(required)
        return available >= need ? .ok : .insufficient(shortBy: need - available)
    }

    public static func availableBytes(at url: URL) throws -> Int64 {
        let v = try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = v.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        if let plain = v.volumeAvailableCapacity { return Int64(plain) }
        throw CocoaError(.fileReadUnknown)
    }
}
