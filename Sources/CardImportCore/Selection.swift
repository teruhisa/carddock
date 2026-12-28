import Foundation

public enum SelectionMode: String, Codable, CaseIterable, Sendable { case sinceLastImport, smartCluster, dateRange, all }
public enum MediaFilter: String, CaseIterable, Sendable { case all, photos, videos }

public struct SelectionSummary: Equatable, Sendable {
    public let photos: Int
    public let videos: Int
    public let bytes: Int64
    public let first: Date?
    public let last: Date?
    public let dayCount: Int
    public init(photos: Int, videos: Int, bytes: Int64, first: Date?, last: Date?, dayCount: Int) {
        self.photos = photos
        self.videos = videos
        self.bytes = bytes
        self.first = first
        self.last = last
        self.dayCount = dayCount
    }
}

public struct DayGroup: Equatable, Sendable {
    public let day: Date
    public let items: [MediaItem]
    public init(day: Date, items: [MediaItem]) {
        self.day = day
        self.items = items
    }
}

public enum Selector {
    public static func clusterStart(of items: [MediaItem], gap: TimeInterval) -> Date? {
        let dates = items.map(\.captureDate).sorted()
        guard var i = dates.indices.last else { return nil }
        while i > 0 && dates[i].timeIntervalSince(dates[i - 1]) <= gap { i -= 1 }
        return dates[i]
    }

    public static func select(_ items: [MediaItem], mode: SelectionMode, lastImport: Date?, gap: TimeInterval,
                              range: ClosedRange<Date>?, alreadyImported: Set<String>) -> Set<String> {
        let chosen: [MediaItem]
        switch mode {
        case .sinceLastImport:
            if let lastImport {
                chosen = items.filter { $0.captureDate > lastImport }
            } else {
                return select(items, mode: .smartCluster, lastImport: nil, gap: gap, range: range,
                              alreadyImported: alreadyImported)
            }
        case .smartCluster:
            guard let start = clusterStart(of: items, gap: gap) else { return [] }
            chosen = items.filter { $0.captureDate >= start }
        case .dateRange:
            guard let range else { return [] }
            chosen = items.filter { range.contains($0.captureDate) }
        case .all:
            chosen = items
        }
        return Set(chosen.map(\.id)).subtracting(alreadyImported)
    }

    public static func summarize(_ items: [MediaItem], calendar: Calendar) -> SelectionSummary {
        let photos = items.filter { $0.kind == .photo }.count
        let bytes = items.reduce(Int64(0)) { $0 + $1.totalBytes }
        let dates = items.map(\.captureDate)
        guard let first = dates.min(), let last = dates.max() else {
            return SelectionSummary(photos: 0, videos: 0, bytes: 0, first: nil, last: nil, dayCount: 0)
        }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: first),
                                           to: calendar.startOfDay(for: last)).day ?? 0
        return SelectionSummary(photos: photos, videos: items.count - photos, bytes: bytes,
                                first: first, last: last, dayCount: days + 1)
    }

    public static func groupByDay(_ items: [MediaItem], calendar: Calendar) -> [DayGroup] {
        let grouped = Dictionary(grouping: items) { calendar.startOfDay(for: $0.captureDate) }
        return grouped.keys.sorted(by: >).map { DayGroup(day: $0, items: grouped[$0]!.sortedByCapture()) }
    }
}

public struct FileKey: Hashable, Sendable {
    public let name: String
    public let size: Int64
    public init(name: String, size: Int64) {
        self.name = name.lowercased()
        self.size = size
    }
}

public enum DuplicateFinder {
    public static func existingKeys(underDestination root: URL) -> Set<FileKey> {
        let fm = FileManager.default
        var keys: Set<FileKey> = []
        let keySet: [URLResourceKey] = [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]
        guard let topEntries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: keySet,
                                                           options: [.skipsHiddenFiles]) else { return [] }

        func scanEvent(_ event: URL) {
            for sub in ["Photos", "Photos/RAW", "Photos/JPG", "Videos"] {
                let dir = event.appendingPathComponent(sub, isDirectory: true)
                guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keySet,
                                                              options: [.skipsHiddenFiles]) else { continue }
                for f in files {
                    guard let v = try? f.resourceValues(forKeys: Set(keySet)), v.isRegularFile == true else { continue }
                    keys.insert(FileKey(name: f.lastPathComponent, size: Int64(v.fileSize ?? 0)))
                }
            }
        }

        for entry in topEntries where (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            scanEvent(entry)
            if EventFolders.isYearFolder(entry.lastPathComponent),
               let nested = try? fm.contentsOfDirectory(at: entry, includingPropertiesForKeys: keySet,
                                                        options: [.skipsHiddenFiles]) {
                for event in nested where (try? event.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                    scanEvent(event)
                }
            }
        }
        return keys
    }

    public static func alreadyImportedIDs(_ items: [MediaItem], existing: Set<FileKey>) -> Set<String> {
        Set(items.filter { existing.contains(FileKey(name: $0.url.lastPathComponent, size: $0.size)) }.map(\.id))
    }
}
