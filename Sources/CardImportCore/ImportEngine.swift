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
    public var secondaryDestinationRoot: URL?
    public var eventName: String
    public var photoOffset: TimeInterval
    public var shiftVideoTimestamps: Bool
    public var newUTCOffsetSeconds: Int?
    public var deleteAfterImport: Bool
    public var folderLayout: FolderLayoutPreset
    public var calendar: Calendar
    /// Rev 3: import into this existing event folder under `destinationRoot` (R49).
    public var existingFolderName: String?

    public init(items: [MediaItem], destinationRoot: URL, secondaryDestinationRoot: URL? = nil,
                eventName: String, photoOffset: TimeInterval = 0, shiftVideoTimestamps: Bool = false,
                newUTCOffsetSeconds: Int? = nil, deleteAfterImport: Bool = false,
                folderLayout: FolderLayoutPreset = .flatEvent, calendar: Calendar = .current,
                existingFolderName: String? = nil) {
        self.items = items
        self.destinationRoot = destinationRoot
        self.secondaryDestinationRoot = secondaryDestinationRoot
        self.eventName = eventName
        self.photoOffset = photoOffset
        self.shiftVideoTimestamps = shiftVideoTimestamps
        self.newUTCOffsetSeconds = newUTCOffsetSeconds
        self.deleteAfterImport = deleteAfterImport
        self.folderLayout = folderLayout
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
    public let secondaryEventFolder: URL?
    public let importedItemIDs: [String]
    public let copied: [URL]
    public let failed: [URL]
    public let timeShiftFailures: [URL]
    public let deletedFromCard: [URL]
    public let cancelled: Bool
    public let photoCount: Int
    public let videoCount: Int

    public init(eventFolder: URL, secondaryEventFolder: URL? = nil, importedItemIDs: [String], copied: [URL],
                failed: [URL], timeShiftFailures: [URL], deletedFromCard: [URL], cancelled: Bool,
                photoCount: Int, videoCount: Int) {
        self.eventFolder = eventFolder
        self.secondaryEventFolder = secondaryEventFolder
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

        // 1. Validate and check space on all destinations before touching disk.
        let folder: String
        if let existing = request.existingFolderName {
            // R49: existing folder, used exactly; no date prefix, eventName ignored.
            guard !items.isEmpty else { throw ImportError.nothingSelected }
            guard EventFolders.isSafeExistingRelativePath(existing) else {
                throw ImportError.existingFolderMissing
            }
            var isDir: ObjCBool = false
            let url = request.destinationRoot.appendingPathComponent(existing, isDirectory: true)
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
                throw ImportError.existingFolderMissing
            }
            folder = existing
        } else {
            folder = try ImportPlanner.relativeEventPath(eventName: request.eventName, items: items,
                                                         photoOffset: request.photoOffset,
                                                         shiftVideos: request.shiftVideoTimestamps,
                                                         layout: request.folderLayout,
                                                         calendar: request.calendar)
        }
        let total = ImportPlanner.requiredBytes(items)
        let primaryAvail = try availableBytes(request.destinationRoot)
        if case let .insufficient(short) = SpaceChecker.check(required: total, available: primaryAvail) {
            throw ImportError.insufficientSpace(shortBy: short)
        }

        let activeSecondary: URL? = {
            guard let sec = request.secondaryDestinationRoot,
                  sec.resolvingSymlinksInPath().standardizedFileURL.path != request.destinationRoot.resolvingSymlinksInPath().standardizedFileURL.path else {
                return nil
            }
            return sec
        }()
        if let sec = activeSecondary {
            let secAvail = try availableBytes(sec)
            if case let .insufficient(short) = SpaceChecker.check(required: total, available: secAvail) {
                throw ImportError.insufficientBackupSpace(shortBy: short)
            }
            if SpaceChecker.sharesVolume(request.destinationRoot, sec),
               abs(primaryAvail - secAvail) <= (1 << 20),
               case let .insufficient(short) = SpaceChecker.check(required: total * 2, available: min(primaryAvail, secAvail)) {
                throw ImportError.insufficientBackupSpace(shortBy: short)
            }
        }

        // 2. Folders (primary + optional backup).
        let eventFolder = request.destinationRoot.appendingPathComponent(folder, isDirectory: true)
        let secondaryEventFolder = activeSecondary?.appendingPathComponent(folder, isDirectory: true)
        let targetEventFolders = [eventFolder] + (secondaryEventFolder.map { [$0] } ?? [])
        let neededSubfolders = Set(items.map { ImportPlanner.subfolder(for: $0, layout: request.folderLayout) })
        for rootFolder in targetEventFolders {
            try fm.createDirectory(at: rootFolder, withIntermediateDirectories: true)
            for sub in neededSubfolders {
                try fm.createDirectory(at: rootFolder.appendingPathComponent(sub, isDirectory: true),
                                       withIntermediateDirectories: true)
            }
        }

        // 3. Copy and verify, item by item (across primary + optional secondary backup).
        var imported: [MediaItem] = []
        var copied: [URL] = []
        var failed: [URL] = []
        var shiftFailures: [URL] = []
        var cancelled = false
        var filesDone = 0
        var bytesDone: Int64 = 0

        for item in items {
            if isCancelled || Task.isCancelled { cancelled = true; break }
            let sub = ImportPlanner.subfolder(for: item, layout: request.folderLayout)
            var made: [URL] = []
            var mainDests: [URL] = []
            var ok = true

            destinationLoop: for rootFolder in targetEventFolders {
                let dir = rootFolder.appendingPathComponent(sub, isDirectory: true)
                for (index, source) in ([item.url] + item.sidecars.map(\.url)).enumerated() {
                    let dest = ImportPlanner.uniqueDestination(for: dir.appendingPathComponent(source.lastPathComponent))
                    do {
                        try copier.copyItem(at: source, to: dest)
                        made.append(dest)
                        guard try Self.verify(source: source, copy: dest) else { ok = false; break destinationLoop }
                        if index == 0 { mainDests.append(dest) }
                    } catch {
                        if fm.fileExists(atPath: dest.path), !made.contains(dest) { made.append(dest) }
                        ok = false
                        break destinationLoop
                    }
                }
            }

            if ok {
                imported.append(item)
                copied.append(contentsOf: made)
                if request.photoOffset != 0 {
                    for mainDest in mainDests {
                        if item.kind == .photo {
                            do {
                                _ = try TimestampWriter.shift(fileAt: mainDest, by: request.photoOffset,
                                                              newUTCOffsetSeconds: request.newUTCOffsetSeconds)
                            } catch {
                                shiftFailures.append(mainDest)
                            }
                        } else if item.kind == .video && request.shiftVideoTimestamps {
                            do {
                                _ = try VideoTimestampWriter.shift(fileAt: mainDest, by: request.photoOffset)
                            } catch {
                                shiftFailures.append(mainDest)
                            }
                        }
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

        // 4. Opt-in deletes, only after every copy finished and verified on all destinations, never on cancel.
        var deleted: [URL] = []
        if request.deleteAfterImport && !cancelled {
            for item in imported {
                for source in [item.url] + item.sidecars.map(\.url) {
                    if (try? fm.removeItem(at: source)) != nil { deleted.append(source) }
                }
            }
        }

        return ImportResult(eventFolder: eventFolder, secondaryEventFolder: secondaryEventFolder,
                            importedItemIDs: imported.map(\.id), copied: copied,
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
