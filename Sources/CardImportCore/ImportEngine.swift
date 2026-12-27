import Foundation
import CryptoKit

public protocol FileCopying: Sendable { func copyItem(at source: URL, to destination: URL) throws }

public struct FileManagerCopier: FileCopying {
    public init() {}
    public func copyItem(at source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
    }
}

public struct ImportRequest: Sendable {
    public var items: [MediaItem]
    public var destinationRoot: URL
    public var eventName: String
    public var photoOffset: TimeInterval
    public var newUTCOffsetSeconds: Int?
    public var deleteAfterImport: Bool
    public var calendar: Calendar
    /// Rev 3: import into this existing event folder under `destinationRoot` (R49).
    public var existingFolderName: String?

    public init(items: [MediaItem], destinationRoot: URL, eventName: String, photoOffset: TimeInterval = 0,
                newUTCOffsetSeconds: Int? = nil, deleteAfterImport: Bool = false, calendar: Calendar = .current,
                existingFolderName: String? = nil) {
        self.items = items
        self.destinationRoot = destinationRoot
        self.eventName = eventName
        self.photoOffset = photoOffset
        self.newUTCOffsetSeconds = newUTCOffsetSeconds
        self.deleteAfterImport = deleteAfterImport
        self.calendar = calendar
        self.existingFolderName = existingFolderName
    }
}

public struct CopyProgress: Equatable, Sendable {
    public let filesDone: Int
    public let filesTotal: Int
    public let bytesDone: Int64
    public let bytesTotal: Int64
    public init(filesDone: Int, filesTotal: Int, bytesDone: Int64, bytesTotal: Int64) {
        self.filesDone = filesDone
        self.filesTotal = filesTotal
        self.bytesDone = bytesDone
        self.bytesTotal = bytesTotal
    }
    public var fraction: Double { bytesTotal == 0 ? 0 : Double(bytesDone) / Double(bytesTotal) }
}

public struct ImportResult: Equatable, Sendable {
    public let eventFolder: URL
    public let importedItemIDs: [String]
    public let copied: [URL]
    public let failed: [URL]
    public let timeShiftFailures: [URL]
    public let deletedFromCard: [URL]
    public let cancelled: Bool
    public let photoCount: Int
    public let videoCount: Int

    public init(eventFolder: URL, importedItemIDs: [String], copied: [URL], failed: [URL], timeShiftFailures: [URL],
                deletedFromCard: [URL], cancelled: Bool, photoCount: Int, videoCount: Int) {
        self.eventFolder = eventFolder
        self.importedItemIDs = importedItemIDs
        self.copied = copied
        self.failed = failed
        self.timeShiftFailures = timeShiftFailures
        self.deletedFromCard = deletedFromCard
        self.cancelled = cancelled
        self.photoCount = photoCount
        self.videoCount = videoCount
    }
}

public final class ImportEngine: @unchecked Sendable {
    private let copier: any FileCopying
    private let availableBytes: @Sendable (URL) throws -> Int64
    private let lock = NSLock()
    private var cancelRequested = false

    public init(copier: any FileCopying = FileManagerCopier(),
                availableBytes: @escaping @Sendable (URL) throws -> Int64 = { try SpaceChecker.availableBytes(at: $0) }) {
        self.copier = copier
        self.availableBytes = availableBytes
    }

    public func cancel() { lock.withLock { cancelRequested = true } }
    private var isCancelled: Bool { lock.withLock { cancelRequested } }

    public func run(_ request: ImportRequest, progress: @escaping @Sendable (CopyProgress) -> Void = { _ in }) async throws -> ImportResult {
        lock.withLock { cancelRequested = false }
        let fm = FileManager.default
        let items = request.items

        // 1. Validate and check space before touching the destination.
        let folder: String
        if let existing = request.existingFolderName {
            // R49: existing folder, used exactly; no date prefix, eventName ignored.
            guard !items.isEmpty else { throw ImportError.nothingSelected }
            guard !existing.isEmpty,
                  existing != ".",
                  existing != "..",
                  !existing.contains("/"),
                  !existing.contains("\\") else {
                throw ImportError.existingFolderMissing
            }
            var isDir: ObjCBool = false
            let url = request.destinationRoot.appendingPathComponent(existing, isDirectory: true)
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
                throw ImportError.existingFolderMissing
            }
            folder = existing
        } else {
            folder = try ImportPlanner.folderName(eventName: request.eventName, items: items,
                                                  photoOffset: request.photoOffset, calendar: request.calendar)
        }
        let total = ImportPlanner.requiredBytes(items)
        if case let .insufficient(short) = SpaceChecker.check(required: total, available: try availableBytes(request.destinationRoot)) {
            throw ImportError.insufficientSpace(shortBy: short)
        }

        // 2. Folders.
        let eventFolder = request.destinationRoot.appendingPathComponent(folder, isDirectory: true)
        try fm.createDirectory(at: eventFolder, withIntermediateDirectories: true)
        for kind in Set(items.map(\.kind)) {
            try fm.createDirectory(at: eventFolder.appendingPathComponent(ImportPlanner.subfolder(for: kind), isDirectory: true),
                                   withIntermediateDirectories: true)
        }

        // 3. Copy and verify, item by item.
        var imported: [MediaItem] = []
        var copied: [URL] = []
        var failed: [URL] = []
        var shiftFailures: [URL] = []
        var cancelled = false
        var filesDone = 0
        var bytesDone: Int64 = 0

        for item in items {
            if isCancelled || Task.isCancelled { cancelled = true; break }
            let dir = eventFolder.appendingPathComponent(ImportPlanner.subfolder(for: item.kind), isDirectory: true)
            var made: [URL] = []
            var ok = true
            var mainDest: URL?
            for (index, source) in ([item.url] + item.sidecars.map(\.url)).enumerated() {
                let dest = ImportPlanner.uniqueDestination(for: dir.appendingPathComponent(source.lastPathComponent))
                do {
                    try copier.copyItem(at: source, to: dest)
                    made.append(dest)
                    guard try Self.verify(source: source, copy: dest) else { ok = false; break }
                    if index == 0 { mainDest = dest }
                } catch {
                    if fm.fileExists(atPath: dest.path), !made.contains(dest) { made.append(dest) }
                    ok = false
                    break
                }
            }
            if ok {
                imported.append(item)
                copied.append(contentsOf: made)
                if item.kind == .photo, request.photoOffset != 0, let mainDest {
                    do {
                        _ = try TimestampWriter.shift(fileAt: mainDest, by: request.photoOffset,
                                                      newUTCOffsetSeconds: request.newUTCOffsetSeconds)
                    } catch {
                        shiftFailures.append(mainDest)
                    }
                }
            } else {
                // Remove partial or corrupt copies made for this item so they are not mistaken for imports later.
                for u in made { try? fm.removeItem(at: u) }
                failed.append(item.url)
            }
            filesDone += 1
            bytesDone += item.totalBytes
            progress(CopyProgress(filesDone: filesDone, filesTotal: items.count, bytesDone: bytesDone, bytesTotal: total))
        }

        // 4. Opt-in deletes, only after every copy finished and never on cancel.
        var deleted: [URL] = []
        if request.deleteAfterImport && !cancelled {
            for item in imported {
                for source in [item.url] + item.sidecars.map(\.url) {
                    if (try? fm.removeItem(at: source)) != nil { deleted.append(source) }
                }
            }
        }

        return ImportResult(eventFolder: eventFolder, importedItemIDs: imported.map(\.id), copied: copied,
                            failed: failed, timeShiftFailures: shiftFailures, deletedFromCard: deleted,
                            cancelled: cancelled,
                            photoCount: imported.filter { $0.kind == .photo }.count,
                            videoCount: imported.filter { $0.kind == .video }.count)
    }

    /// Size and SHA-256 comparison.
    static func verify(source: URL, copy: URL) throws -> Bool {
        let fm = FileManager.default
        let a = (try fm.attributesOfItem(atPath: source.path)[.size] as? NSNumber)?.int64Value
        let b = (try fm.attributesOfItem(atPath: copy.path)[.size] as? NSNumber)?.int64Value
        guard let a, a == b else { return false }
        return try sha256(source) == sha256(copy)
    }

    static func sha256(_ url: URL) throws -> SHA256.Digest {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try autoreleasepool { try handle.read(upToCount: 4 << 20) }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize()
    }
}

public enum ProgressFormatter {
    public static func remaining(bytesDone: Int64, bytesTotal: Int64, elapsed: TimeInterval) -> TimeInterval? {
        guard bytesDone > 0 else { return nil }
        guard elapsed > 0, bytesTotal > bytesDone else { return 0 }
        return elapsed * Double(bytesTotal - bytesDone) / Double(bytesDone)
    }
}
