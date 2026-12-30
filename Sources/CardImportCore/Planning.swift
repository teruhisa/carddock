import Foundation

public enum ImportError: Error, Equatable {
    case emptyEventName, nothingSelected, noDestination, insufficientSpace(shortBy: Int64),
         insufficientBackupSpace(shortBy: Int64), existingFolderMissing
}

public enum FolderLayoutPreset: String, Codable, CaseIterable, Sendable {
    /// `<Destination>/YYYY-MM-DD Event/Photos` and `/Videos`
    case flatEvent
    /// `<Destination>/YYYY/YYYY-MM-DD Event/Photos` and `/Videos`
    case yearGrouped
    /// `<Destination>/YYYY-MM-DD Event/Photos/RAW`, `/Photos/JPG`, and `/Videos`
    case splitRawJpg
}

public enum ImportPlanner {
    public static func sanitize(_ eventName: String) -> String {
        var s = eventName.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        s = s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        while s.hasPrefix(".") { s.removeFirst() }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Earliest capture date with `photoOffset` applied to photos (and videos when `shiftVideos` is true).
    static func earliestDate(_ items: [MediaItem], photoOffset: TimeInterval, shiftVideos: Bool = false) -> Date? {
        items.map { item in
            let applies = item.kind == .photo || shiftVideos
            return applies ? item.captureDate.addingTimeInterval(photoOffset) : item.captureDate
        }.min()
    }

    static func dayString(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    public static func folderName(eventName: String, items: [MediaItem], photoOffset: TimeInterval,
                                  shiftVideos: Bool = false, calendar: Calendar) throws -> String {
        let name = sanitize(eventName)
        guard !name.isEmpty else { throw ImportError.emptyEventName }
        guard let first = earliestDate(items, photoOffset: photoOffset, shiftVideos: shiftVideos) else {
            throw ImportError.nothingSelected
        }
        return dayString(first, calendar: calendar) + " " + name
    }

    public static func relativeEventPath(eventName: String, items: [MediaItem], photoOffset: TimeInterval,
                                         shiftVideos: Bool = false, layout: FolderLayoutPreset = .flatEvent,
                                         calendar: Calendar) throws -> String {
        let base = try folderName(eventName: eventName, items: items, photoOffset: photoOffset,
                                  shiftVideos: shiftVideos, calendar: calendar)
        if layout == .yearGrouped {
            return String(base.prefix(4)) + "/" + base
        }
        return base
    }

    public static func subfolder(for kind: MediaKind) -> String {
        switch kind {
        case .photo: return "Photos"
        case .video: return "Videos"
        }
    }

    public static func subfolder(for item: MediaItem, layout: FolderLayoutPreset = .flatEvent) -> String {
        switch item.kind {
        case .video:
            return "Videos"
        case .photo:
            guard layout == .splitRawJpg else { return "Photos" }
            return MediaClassifier.isRAWExtension(item.url.pathExtension) ? "Photos/RAW" : "Photos/JPG"
        }
    }

    public static func requiredBytes(_ items: [MediaItem]) -> Int64 {
        items.reduce(0) { $0 + $1.totalBytes }
    }

    public static func treePreview(destinationPath: String?, folderName: String, items: [MediaItem],
                                   layout: FolderLayoutPreset = .flatEvent) -> String {
        let root = destinationPath ?? "(no destination)"
        let rootLine = root.hasSuffix("/") ? root : "\(root)/"
        let photoItems = items.filter { $0.kind == .photo }
        let videoItems = items.filter { $0.kind == .video }
        let videoSidecars = videoItems.reduce(0) { $0 + $1.sidecars.count }

        func countLabel(files: Int, sidecars: Int) -> String {
            let base = "\(files) \(files == 1 ? "file" : "files")"
            guard sidecars > 0 else { return base }
            return "\(base) + \(sidecars) \(sidecars == 1 ? "sidecar" : "sidecars")"
        }

        var lines = [
            rootLine,
            "└─ \(folderName)/",
        ]

        var branches: [String] = []
        if layout == .splitRawJpg {
            let rawItems = photoItems.filter { MediaClassifier.isRAWExtension($0.url.pathExtension) }
            let jpgItems = photoItems.filter { !MediaClassifier.isRAWExtension($0.url.pathExtension) }
            if !rawItems.isEmpty {
                let s = rawItems.reduce(0) { $0 + $1.sidecars.count }
                branches.append("Photos/RAW/  \(countLabel(files: rawItems.count, sidecars: s))")
            }
            if !jpgItems.isEmpty {
                let s = jpgItems.reduce(0) { $0 + $1.sidecars.count }
                branches.append("Photos/JPG/  \(countLabel(files: jpgItems.count, sidecars: s))")
            }
        } else if !photoItems.isEmpty {
            let photoSidecars = photoItems.reduce(0) { $0 + $1.sidecars.count }
            branches.append("Photos/  \(countLabel(files: photoItems.count, sidecars: photoSidecars))")
        }
        if !videoItems.isEmpty {
            branches.append("Videos/  \(countLabel(files: videoItems.count, sidecars: videoSidecars))")
        }

        if branches.isEmpty {
            lines.append("   └─ (no files selected)")
        } else {
            for (idx, branch) in branches.enumerated() {
                let prefix = idx == branches.count - 1 ? "   └─ " : "   ├─ "
                lines.append(prefix + branch)
            }
        }
        return lines.joined(separator: "\n")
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

    public static func sharesVolume(_ a: URL, _ b: URL) -> Bool {
        let ra = a.resolvingSymlinksInPath().standardizedFileURL
        let rb = b.resolvingSymlinksInPath().standardizedFileURL
        guard let va = try? ra.resourceValues(forKeys: [.volumeIdentifierKey, .isDirectoryKey]),
              let vb = try? rb.resourceValues(forKeys: [.volumeIdentifierKey, .isDirectoryKey]),
              va.isDirectory == true, vb.isDirectory == true,
              let idA = va.volumeIdentifier, let idB = vb.volumeIdentifier else {
            return false
        }
        return idA.isEqual(idB)
    }
}
