import Testing
import Foundation
import UniformTypeIdentifiers
@testable import CardImportCore

struct QARegressionTests {
    private func sidecar(_ name: String) -> Sidecar {
        Sidecar(url: URL(fileURLWithPath: "/Volumes/CARD").appendingPathComponent(name), size: 32)
    }

    @Test("QA-001 treePreview renders actual sidecar counts with singular/plural grammar")
    func treePreviewCountsAndSidecars() {
        let p1 = Fx.item("p1.JPG", .photo, "2026-11-28 10:00:00")
        let p2 = Fx.item("p2.JPG", .photo, "2026-11-28 10:01:00", sidecars: [sidecar("p2.XMP")])
        let v1 = Fx.item("v1.MP4", .video, "2026-11-28 10:02:00")
        let v2 = Fx.item("v2.MP4", .video, "2026-11-28 10:03:00", sidecars: [sidecar("v2.XML"), sidecar("v2.SRT")])

        // Both photos and videos without sidecars, singular grammar.
        let singular = ImportPlanner.treePreview(
            destinationPath: "/Users/teruhisa/Desktop",
            folderName: "2026-11-28 Hokkaido Trip",
            items: [p1, v1]
        )
        #expect(singular == """
        /Users/teruhisa/Desktop/
        └─ 2026-11-28 Hokkaido Trip/
           ├─ Photos/  1 file
           └─ Videos/  1 file
        """)

        // Both photos and videos with sidecars, singular and plural sidecar grammar.
        let withSidecars = ImportPlanner.treePreview(
            destinationPath: "/Users/teruhisa/Desktop",
            folderName: "2026-11-28 Hokkaido Trip",
            items: [p1, p2, v1, v2]
        )
        #expect(withSidecars == """
        /Users/teruhisa/Desktop/
        └─ 2026-11-28 Hokkaido Trip/
           ├─ Photos/  2 files + 1 sidecar
           └─ Videos/  2 files + 2 sidecars
        """)
    }

    @Test("QA-001 treePreview omits empty subfolders and handles zero selection")
    func treePreviewSubfolderBranches() {
        let p1 = Fx.item("p1.JPG", .photo, "2026-11-28 10:00:00")
        let v1 = Fx.item("v1.MP4", .video, "2026-11-28 10:02:00", sidecars: [sidecar("v1.XML")])

        let photosOnly = ImportPlanner.treePreview(
            destinationPath: "/Users/teruhisa/Desktop",
            folderName: "2026-11-28 Trip",
            items: [p1]
        )
        #expect(photosOnly == """
        /Users/teruhisa/Desktop/
        └─ 2026-11-28 Trip/
           └─ Photos/  1 file
        """)

        let videosOnly = ImportPlanner.treePreview(
            destinationPath: "/Users/teruhisa/Desktop",
            folderName: "2026-11-28 Trip",
            items: [v1]
        )
        #expect(videosOnly == """
        /Users/teruhisa/Desktop/
        └─ 2026-11-28 Trip/
           └─ Videos/  1 file + 1 sidecar
        """)

        let empty = ImportPlanner.treePreview(
            destinationPath: "/Users/teruhisa/Desktop",
            folderName: "2026-11-28 Trip",
            items: []
        )
        #expect(empty == """
        /Users/teruhisa/Desktop/
        └─ 2026-11-28 Trip/
           └─ (no files selected)
        """)
    }

    @Test("QA-001 treePreview handles unchosen existing folder and nil or root destination")
    func treePreviewEdgeCases() {
        let p1 = Fx.item("p1.JPG", .photo, "2026-11-28 10:00:00")

        let unchosen = ImportPlanner.treePreview(
            destinationPath: "/Users/teruhisa/Desktop",
            folderName: "(choose an event folder)",
            items: [p1]
        )
        #expect(unchosen == """
        /Users/teruhisa/Desktop/
        └─ (choose an event folder)/
           └─ Photos/  1 file
        """)

        let noDest = ImportPlanner.treePreview(
            destinationPath: nil,
            folderName: "2026-11-28 Event name",
            items: [p1]
        )
        #expect(noDest == """
        (no destination)/
        └─ 2026-11-28 Event name/
           └─ Photos/  1 file
        """)

        let rootDest = ImportPlanner.treePreview(
            destinationPath: "/",
            folderName: "2026-11-28 Event name",
            items: [p1]
        )
        #expect(rootDest == """
        /
        └─ 2026-11-28 Event name/
           └─ Photos/  1 file
        """)
    }

    @MainActor
    @Test("QA-004 destinationAvailableBytes reflects injected availableBytes closure across destination changes and preserves T77")
    func destinationAvailableBytesReflectsClosureAndPreservesT77() {
        let items = [Fx.item("p1.JPG", .photo, "2026-11-28 10:00:00", size: 1000)]
        let smallDest = URL(fileURLWithPath: "/tmp/qa004-small", isDirectory: true)
        let largeDest = URL(fileURLWithPath: "/tmp/qa004-large", isDirectory: true)
        let missingDest = URL(fileURLWithPath: "/Volumes/UnpluggedSSD/Imports", isDirectory: true)

        let spaceByPath: [String: Int64] = [
            smallDest.path: 500,
            largeDest.path: 5_000_000,
        ]

        let model = ImportSessionModel(
            card: Fx.card,
            items: items,
            record: nil,
            preferences: Fx.prefs(destination: smallDest.path),
            alreadyImported: [],
            now: Fx.date("2026-11-28 12:00:00"),
            calendar: Fx.utcCal,
            availableBytes: { url in spaceByPath[url.path] },
            listFolders: { _ in [] }
        )
        model.eventName = "Trip"

        // Matches injected closure and agrees with insufficientSpace block.
        #expect(model.destinationAvailableBytes == 500)
        let needed = SpaceChecker.needed(ImportPlanner.requiredBytes(model.importItems))
        #expect(model.block == .insufficientSpace(shortBy: needed - 500))
        #expect(model.canImport == false)

        // Switching destination updates destinationAvailableBytes and clears the space block.
        model.destination = largeDest
        #expect(model.destinationAvailableBytes == 5_000_000)
        #expect(model.block == nil)
        #expect(model.canImport == true)

        // Unknown / unavailable destination returns nil for destinationAvailableBytes,
        // while preserving R40 / T77 (block remains nil when availableBytes returns nil).
        model.destination = missingDest
        #expect(model.destinationAvailableBytes == nil)
        #expect(model.block == nil)
        #expect(model.canImport == true)

        // Clearing destination returns nil for destinationAvailableBytes and .noDestination for block.
        model.destination = nil
        #expect(model.destinationAvailableBytes == nil)
        #expect(model.block == .noDestination)
        #expect(model.canImport == false)
    }

    @MainActor
    @Test("QA-005 updateAlreadyImported updates duplicate set and reapplies selection")
    func updateAlreadyImportedReappliesSelection() {
        let old = Fx.item("old.JPG", .photo, "2026-11-10 09:00:00")
        let p1 = Fx.item("p1.JPG", .photo, "2026-11-28 10:00:00")
        let p2 = Fx.item("p2.JPG", .photo, "2026-11-28 10:05:00")
        let p3 = Fx.item("p3.JPG", .photo, "2026-11-28 10:10:00")
        let dest = URL(fileURLWithPath: "/tmp/qa005-dest", isDirectory: true)

        let model = ImportSessionModel(
            card: Fx.card,
            items: [old, p1, p2, p3],
            record: nil,
            preferences: Fx.prefs(destination: dest.path),
            alreadyImported: [p1.id],
            now: Fx.date("2026-11-28 12:00:00"),
            calendar: Fx.utcCal,
            availableBytes: { _ in 10_000_000 },
            listFolders: { _ in [] }
        )
        model.eventName = "Trip"

        // Smart cluster covers p1, p2, p3 (not old); p1 starts deselected as already imported.
        #expect(model.mode == .smartCluster)
        #expect(model.alreadyImported == [p1.id])
        #expect(model.selectedIDs == [p2.id, p3.id])

        // Destination changes: p2 & p3 are already there, p1 is not.
        model.updateAlreadyImported([p2.id, p3.id])
        #expect(model.alreadyImported == [p2.id, p3.id])
        #expect(model.selectedIDs == [p1.id])

        // Destination changes to an empty folder: all cluster items become selected; out-of-cluster `old` stays unselected.
        model.updateAlreadyImported([])
        #expect(model.alreadyImported.isEmpty)
        #expect(model.selectedIDs == [p1.id, p2.id, p3.id])

        // All cluster items already imported: selection becomes empty and import is blocked.
        model.updateAlreadyImported([p1.id, p2.id, p3.id])
        #expect(model.selectedIDs.isEmpty)
        #expect(model.block == .nothingSelected)

        // Switching to .all mode and clearing duplicates selects every item including `old`.
        model.mode = .all
        model.updateAlreadyImported([])
        #expect(model.selectedIDs == [old.id, p1.id, p2.id, p3.id])
    }

    @MainActor
    @Test("QA-005 reloadExistingFolders refreshes folder list from injected provider")
    func reloadExistingFoldersRefreshesList() {
        let p1 = Fx.item("p1.JPG", .photo, "2026-11-28 10:00:00")
        let dest = URL(fileURLWithPath: "/tmp/qa005-folders", isDirectory: true)
        var folders: [EventFolder] = []

        let model = ImportSessionModel(
            card: Fx.card,
            items: [p1],
            record: nil,
            preferences: Fx.prefs(destination: dest.path),
            alreadyImported: [],
            now: Fx.date("2026-11-28 12:00:00"),
            calendar: Fx.utcCal,
            availableBytes: { _ in 10_000_000 },
            listFolders: { _ in folders }
        )

        #expect(model.existingFolders.isEmpty)

        let added = EventFolder(name: "2026-11-28 Trip",
                                modified: Fx.date("2026-11-28 11:00:00"))
        folders = [added]
        model.reloadExistingFolders()

        #expect(model.existingFolders == [added])
        #expect(model.selectedIDs == [p1.id])
    }

    private func replaceASCII(_ old: String, with new: String, in url: URL) throws -> Int {
        var data = try Data(contentsOf: url)
        let needle = Data(old.utf8)
        let replacement = Data(new.utf8)
        precondition(needle.count == replacement.count)
        var count = 0
        var searchStart = data.startIndex
        while let range = data.range(of: needle, in: searchStart..<data.endIndex) {
            data.replaceSubrange(range, with: replacement)
            count += 1
            searchStart = range.upperBound
        }
        try data.write(to: url)
        return count
    }

    @Test("QA-010 JPEG with zeroed EXIF date throws noDateTags and leaves file byte-identical")
    func jpegZeroedExifDateThrowsNoDateTags() throws {
        let u = try Fx.tempDir().appendingPathComponent("ZEROED.JPG")
        try Fx.image(at: u, type: .jpeg, dateTimeOriginal: "2026:11:17 13:10:00", offsetTime: "-08:00")
        let replaced = try replaceASCII("2026:11:17 13:10:00", with: "0000:00:00 00:00:00", in: u)
        #expect(replaced == 3)
        let before = try Data(contentsOf: u)

        #expect(throws: TimeShiftError.noDateTags) {
            try TimestampWriter.shift(fileAt: u, by: 3600, newUTCOffsetSeconds: 9 * 3600)
        }
        #expect(try Data(contentsOf: u) == before)
    }

    @Test("QA-010 TIFF/RAW with blank EXIF date throws noDateTags and leaves file byte-identical")
    func tiffBlankExifDateThrowsNoDateTags() throws {
        let u = try Fx.tempDir().appendingPathComponent("BLANK.ARW")
        try Fx.image(at: u, type: .tiff, dateTimeOriginal: "2026:11:17 13:10:00", offsetTime: "-08:00")
        let replaced = try replaceASCII("2026:11:17 13:10:00", with: "    :  :     :  :  ", in: u)
        #expect(replaced == 3)
        let before = try Data(contentsOf: u)

        #expect(throws: TimeShiftError.noDateTags) {
            try TimestampWriter.shift(fileAt: u, by: -3600, newUTCOffsetSeconds: 0)
        }
        #expect(try Data(contentsOf: u) == before)
    }

    @Test("QA-010 ExifDate rejects zeroed, blank, and out-of-range dates")
    func exifDateValidationAndMalformedTimestamp() throws {
        #expect(ExifDate.components("0000:00:00 00:00:00") == nil)
        #expect(ExifDate.components("    :  :     :  :  ") == nil)
        #expect(ExifDate.components("2026:13:01 00:00:00") == nil)
        #expect(ExifDate.components("2026:02:30 12:00:00") == nil)
        #expect(ExifDate.components("2026:11:17 24:00:00") == nil)
        #expect(ExifDate.components("2026:11:17 12:60:00") == nil)
        #expect(ExifDate.components("2026:11:17 12:00:60") == nil)
        #expect(ExifDate.components("2024:02:29 23:59:59") != nil)

        let u = try Fx.tempDir().appendingPathComponent("MALFORMED.JPG")
        try Fx.image(at: u, type: .jpeg, dateTimeOriginal: "2026:11:17 13:10:00")
        let replaced = try replaceASCII("2026:11:17 13:10:00", with: "2026:11:17 99:99:99", in: u)
        #expect(replaced == 3)
        let before = try Data(contentsOf: u)

        #expect(throws: TimeShiftError.noDateTags) {
            try TimestampWriter.shift(fileAt: u, by: 3600, newUTCOffsetSeconds: nil)
        }
        #expect(try Data(contentsOf: u) == before)
    }

    @Test("QA-011 ImportEngine rejects path traversal and nested paths in existingFolderName without touching disk")
    func existingFolderRejectsPathTraversal() async throws {
        let f = try EngineFixture.make()
        let parent = try Fx.tempDir()
        let dest = parent.appendingPathComponent("dest", isDirectory: true)
        let sibling = parent.appendingPathComponent("parent", isDirectory: true)
        let nested = dest.appendingPathComponent("nested/folder", isDirectory: true)
        let fm = FileManager.default
        try fm.createDirectory(at: dest, withIntermediateDirectories: true)
        try fm.createDirectory(at: sibling, withIntermediateDirectories: true)
        try fm.createDirectory(at: nested, withIntermediateDirectories: true)

        let invalidNames = ["..", ".", "../parent", "nested/folder", "nested\\folder", ""]
        for badName in invalidNames {
            let req = ImportRequest(
                items: f.items,
                destinationRoot: dest,
                eventName: "",
                calendar: Fx.utcCal,
                existingFolderName: badName
            )
            await #expect(throws: ImportError.existingFolderMissing, "Expected rejection for '\(badName)'") {
                _ = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(req)
            }
        }

        // Neither parent, sibling, dest, nor nested subdirectories should have been modified.
        #expect(Set(try fm.contentsOfDirectory(atPath: parent.path)) == ["dest", "parent"])
        #expect(try fm.contentsOfDirectory(atPath: sibling.path).isEmpty)
        #expect(try fm.contentsOfDirectory(atPath: dest.path) == ["nested"])
        #expect(try fm.contentsOfDirectory(atPath: nested.path).isEmpty)
    }

    @Test("QA-011 ProgressFormatter.remaining clamps negative durations to zero while preserving normal estimates")
    func progressFormatterClampsNegativeRemaining() {
        #expect(ProgressFormatter.remaining(bytesDone: 150, bytesTotal: 100, elapsed: 10) == 0)
        #expect(ProgressFormatter.remaining(bytesDone: 25, bytesTotal: 100, elapsed: -5) == 0)
        #expect(ProgressFormatter.remaining(bytesDone: 150, bytesTotal: 100, elapsed: -5) == 0)
        #expect(ProgressFormatter.remaining(bytesDone: 0, bytesTotal: 100, elapsed: 10) == nil)
        #expect(ProgressFormatter.remaining(bytesDone: -10, bytesTotal: 100, elapsed: 10) == nil)
        #expect(ProgressFormatter.remaining(bytesDone: 25, bytesTotal: 100, elapsed: 10) == 30)
        #expect(ProgressFormatter.remaining(bytesDone: 50, bytesTotal: 200, elapsed: 12) == 36)
        #expect(ProgressFormatter.remaining(bytesDone: 100, bytesTotal: 100, elapsed: 10) == 0)
    }

    @Test("QA-012 shared photo and video stem attaches sidecars only to video with no double-counting")
    func sharedPhotoVideoStemAttachesSidecarsOnlyToVideo() throws {
        let v = try Fx.tempDir()
        let t = Fx.date("2026-11-17 09:00:00")
        try Fx.file(v, "DCIM/DJI_001/DJI_0001.JPG", bytes: 100, mtime: t)
        try Fx.file(v, "DCIM/DJI_001/DJI_0001.MP4", bytes: 500, mtime: t.addingTimeInterval(1))
        try Fx.file(v, "DCIM/DJI_001/DJI_0001.SRT", bytes: 25, mtime: t.addingTimeInterval(1))
        try Fx.file(v, "DCIM/DJI_001/DJI_0001.LRF", bytes: 75, mtime: t.addingTimeInterval(1))

        let items = try CardScanner(metadata: FixedReader(map: [:]), includeProxies: true)
            .scan(volumeRoot: v)
        #expect(items.count == 2)

        let photo = try #require(items.first { $0.id == "DCIM/DJI_001/DJI_0001.JPG" })
        let video = try #require(items.first { $0.id == "DCIM/DJI_001/DJI_0001.MP4" })

        #expect(photo.sidecars.isEmpty)
        #expect(photo.totalBytes == 100)
        #expect(video.sidecars.map(\.url.lastPathComponent) == ["DJI_0001.LRF", "DJI_0001.SRT"])
        #expect(video.totalBytes == 600)
        #expect(items.reduce(Int64(0)) { $0 + $1.totalBytes } == 700)
        #expect(ImportPlanner.requiredBytes(items) == 700)

        // With includeProxies: false, .SRT still attaches only to the video and .LRF is excluded.
        let plainItems = try CardScanner(metadata: FixedReader(map: [:]), includeProxies: false)
            .scan(volumeRoot: v)
        let plainPhoto = try #require(plainItems.first { $0.id == "DCIM/DJI_001/DJI_0001.JPG" })
        let plainVideo = try #require(plainItems.first { $0.id == "DCIM/DJI_001/DJI_0001.MP4" })
        #expect(plainPhoto.sidecars.isEmpty)
        #expect(plainVideo.sidecars.map(\.url.lastPathComponent) == ["DJI_0001.SRT"])
        #expect(ImportPlanner.requiredBytes(plainItems) == 625)
    }

    @Test("QA-012 shared photo stems attach sidecar deterministically to exactly one item")
    func sharedPhotoStemAttachesSidecarOnce() throws {
        let v = try Fx.tempDir()
        let t = Fx.date("2026-11-17 10:00:00")
        try Fx.file(v, "DCIM/100MSDCF/DSC00001.ARW", bytes: 400, mtime: t)
        try Fx.file(v, "DCIM/100MSDCF/DSC00001.JPG", bytes: 150, mtime: t)
        try Fx.file(v, "DCIM/100MSDCF/DSC00001.XML", bytes: 30, mtime: t)

        let items = try CardScanner(metadata: FixedReader(map: [:])).scan(volumeRoot: v)
        #expect(items.count == 2)

        let arw = try #require(items.first { $0.id == "DCIM/100MSDCF/DSC00001.ARW" })
        let jpg = try #require(items.first { $0.id == "DCIM/100MSDCF/DSC00001.JPG" })

        #expect(arw.sidecars.map(\.url.lastPathComponent) == ["DSC00001.XML"])
        #expect(jpg.sidecars.isEmpty)
        let allAttachedSidecars = items.flatMap(\.sidecars).map(\.url.lastPathComponent)
        #expect(allAttachedSidecars == ["DSC00001.XML"])
        #expect(items.reduce(Int64(0)) { $0 + $1.totalBytes } == 580)
        #expect(ImportPlanner.requiredBytes(items) == 580)
    }

    @MainActor
    @Test("QA-015 reloadExistingFolders preserves valid existing target and resets stale existing target to newEvent")
    func reloadExistingFoldersResetsStaleExistingTarget() {
        let p1 = Fx.item("p1.JPG", .photo, "2026-11-28 10:00:00")
        let dest = URL(fileURLWithPath: "/tmp/qa015-folders", isDirectory: true)
        let trip = EventFolder(name: "2026-11-28 Hokkaido Trip",
                               modified: Fx.date("2026-11-28 11:00:00"))
        let other = EventFolder(name: "2026-11-20 Kyoto",
                                modified: Fx.date("2026-11-20 11:00:00"))
        var folders: [EventFolder] = [trip, other]

        let model = ImportSessionModel(
            card: Fx.card,
            items: [p1],
            record: nil,
            preferences: Fx.prefs(destination: dest.path),
            alreadyImported: [],
            now: Fx.date("2026-11-28 12:00:00"),
            calendar: Fx.utcCal,
            availableBytes: { _ in 10_000_000 },
            listFolders: { _ in folders }
        )

        model.target = .existing(trip.name)
        #expect(model.target == .existing(trip.name))

        // Reload with selected folder still present (another folder removed): preserves target.
        folders = [trip]
        model.reloadExistingFolders()
        #expect(model.existingFolders == [trip])
        #expect(model.target == .existing(trip.name))

        // Reload after selected folder disappears (deleted or volume unmounted): resets to .newEvent.
        folders = [other]
        model.reloadExistingFolders()
        #expect(model.existingFolders == [other])
        #expect(model.target == .newEvent)

        // Also resets to .newEvent when the reloaded list is completely empty.
        model.target = .existing(other.name)
        folders = []
        model.reloadExistingFolders()
        #expect(model.existingFolders.isEmpty)
        #expect(model.target == .newEvent)
    }

    private func makeBox(_ type: String, payload: Data) -> Data {
        let total = UInt32(8 + payload.count)
        var d = Data()
        d.append(contentsOf: [UInt8((total >> 24) & 0xFF), UInt8((total >> 16) & 0xFF),
                              UInt8((total >> 8) & 0xFF), UInt8(total & 0xFF)])
        d.append(Data(type.utf8))
        d.append(payload)
        return d
    }

    private func be32(_ v: UInt32) -> Data {
        Data([UInt8((v >> 24) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)])
    }

    @Test("QA-019 protected (0444) JPEG imported via ImportEngine shifts destination EXIF and leaves card untouched")
    func protectedJPEGImportsAndShiftsCleanly() async throws {
        let fm = FileManager.default
        let card = try Fx.tempDir()
        let dest = try Fx.tempDir()
        let cardPhoto = card.appendingPathComponent("DCIM/100MSDCF/DSC00001.JPG")
        try Fx.image(at: cardPhoto, type: .jpeg, dateTimeOriginal: "2026:11:17 13:10:00", offsetTime: "-08:00")
        let cardBytesBefore = try Data(contentsOf: cardPhoto)

        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: cardPhoto.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: cardPhoto.path)
            try? fm.removeItem(at: card)
            try? fm.removeItem(at: dest)
        }

        let items = try CardScanner(metadata: ImageIOMetadataReader(timeZone: Fx.utc)).scan(volumeRoot: card)
        #expect(items.count == 1)

        let req = ImportRequest(
            items: items,
            destinationRoot: dest,
            eventName: "Protected Shots",
            photoOffset: 3600,
            newUTCOffsetSeconds: 9 * 3600,
            calendar: Fx.utcCal
        )
        let res = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(req)

        #expect(res.failed.isEmpty)
        #expect(res.timeShiftFailures.isEmpty)
        #expect(res.importedItemIDs == ["DCIM/100MSDCF/DSC00001.JPG"])

        let copiedPhoto = res.eventFolder.appendingPathComponent("Photos/DSC00001.JPG")
        defer { try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: copiedPhoto.path) }

        let shifted = try Fx.exifDates(copiedPhoto, hint: .jpeg)
        #expect(shifted.original == "2026:11:17 14:10:00")
        #expect(shifted.digitized == "2026:11:17 14:10:00")
        #expect(shifted.offsetOriginal == "+09:00")

        // Card original must remain read-only (0444) and byte-identical (R46).
        let cardPerms = (try fm.attributesOfItem(atPath: cardPhoto.path)[.posixPermissions] as? NSNumber)?.intValue
        #expect(cardPerms.map { $0 & 0o777 } == 0o444)
        #expect(try Data(contentsOf: cardPhoto) == cardBytesBefore)
    }

    @Test("QA-019 protected (0444) MP4 shifted via VideoTimestampWriter patches mvhd atoms and file dates")
    func protectedMP4PatchesContainerAndFileDates() throws {
        let fm = FileManager.default
        let dir = try Fx.tempDir()
        let mp4 = dir.appendingPathComponent("C0001.MP4")
        let baseDate = Fx.date("2026-11-17 13:10:00")
        let qtBase = UInt32(VideoTimestampWriter.quickTimeSeconds(for: baseDate))

        let ftyp = makeBox("ftyp", payload: Data("isom\0\0\0\0isom".utf8))
        let mvhdPayload = Data([0, 0, 0, 0]) + be32(qtBase) + be32(qtBase) + Data(repeating: 0, count: 16)
        let moov = makeBox("moov", payload: makeBox("mvhd", payload: mvhdPayload))
        let content = ftyp + moov
        try content.write(to: mp4)
        try fm.setAttributes([.creationDate: baseDate, .modificationDate: baseDate], ofItemAtPath: mp4.path)
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: mp4.path)
        defer {
            try? fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: mp4.path)
            try? fm.removeItem(at: dir)
        }

        let shiftSeconds: TimeInterval = 3600
        let outcome = try VideoTimestampWriter.shift(fileAt: mp4, by: shiftSeconds)
        #expect(outcome == .patchedContainerAndFileDates)

        let afterData = try Data(contentsOf: mp4)
        #expect(afterData.count == content.count)
        let expectedQT = qtBase + UInt32(shiftSeconds)
        #expect(afterData.range(of: be32(expectedQT)) != nil)
        #expect(afterData.range(of: be32(qtBase)) == nil)

        let attrs = try fm.attributesOfItem(atPath: mp4.path)
        let expectedDate = baseDate.addingTimeInterval(shiftSeconds)
        #expect(attrs[.creationDate] as? Date == expectedDate)
        #expect(attrs[.modificationDate] as? Date == expectedDate)
    }

    @Test("QA-020 verifyDownloadedAsset succeeds on matching SHA-256 and fails closed on HTTP, missing entry, malformed/invalid UTF-8, or mismatch")
    func verifyDownloadedAssetFailsClosed() throws {
        let dir = try Fx.tempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileName = "CardDock-1.2.0-macos.dmg"
        let dmg = try Fx.file(dir, fileName, bytes: 4096, fill: 0x3C)
        let actualHash = try Fx.sha256(dmg)

        // Matching SHA-256 with 200 status succeeds.
        let validSums = Data("\(actualHash)  \(fileName)\n".utf8)
        try UpdateChecker.verifyDownloadedAsset(at: dmg, fileName: fileName,
                                                checksumsData: validSums, statusCode: 200)

        // Non-2xx checksums response fails closed with .http(statusCode).
        #expect(throws: UpdateCheckError.http(500)) {
            try UpdateChecker.verifyDownloadedAsset(at: dmg, fileName: fileName,
                                                    checksumsData: validSums, statusCode: 500)
        }
        #expect(throws: UpdateCheckError.http(404)) {
            try UpdateChecker.verifyDownloadedAsset(at: dmg, fileName: fileName,
                                                    checksumsData: Data(), statusCode: 404)
        }

        // SHA256SUMS.txt omitting the target filename fails closed with .checksumMismatch.
        let missingEntrySums = Data("\(actualHash)  CardDock-1.1.0-macos.dmg\n".utf8)
        #expect(throws: UpdateCheckError.checksumMismatch) {
            try UpdateChecker.verifyDownloadedAsset(at: dmg, fileName: fileName,
                                                    checksumsData: missingEntrySums, statusCode: 200)
        }

        // Invalid UTF-8 bytes fail closed with .checksumMismatch.
        let invalidUTF8 = Data([0xFF, 0xFE, 0xFD, 0x80])
        #expect(throws: UpdateCheckError.checksumMismatch) {
            try UpdateChecker.verifyDownloadedAsset(at: dmg, fileName: fileName,
                                                    checksumsData: invalidUTF8, statusCode: 200)
        }

        // Malformed sums text (short/non-hex hash) fails closed with .checksumMismatch.
        let malformedSums = Data("not-a-valid-sha256  \(fileName)\n".utf8)
        #expect(throws: UpdateCheckError.checksumMismatch) {
            try UpdateChecker.verifyDownloadedAsset(at: dmg, fileName: fileName,
                                                    checksumsData: malformedSums, statusCode: 200)
        }

        // Different file hash fails closed with .checksumMismatch.
        let wrongHash = String(repeating: actualHash.first == "a" ? "b" : "a", count: 64)
        let mismatchSums = Data("\(wrongHash)  \(fileName)\n".utf8)
        #expect(throws: UpdateCheckError.checksumMismatch) {
            try UpdateChecker.verifyDownloadedAsset(at: dmg, fileName: fileName,
                                                    checksumsData: mismatchSums, statusCode: 200)
        }
    }

    @MainActor
    @Test("QA-021 same-volume primary and backup require 2x space in ImportEngine and ImportSessionModel")
    func sameVolumeDualDestinationRequiresDoubleSpace() async throws {
        let fm = FileManager.default
        let card = try Fx.tempDir()
        let primary = try Fx.tempDir()
        let backup = try Fx.tempDir()
        defer {
            try? fm.removeItem(at: card)
            try? fm.removeItem(at: primary)
            try? fm.removeItem(at: backup)
        }

        #expect(SpaceChecker.sharesVolume(primary, backup) == true)
        #expect(SpaceChecker.sharesVolume(primary, URL(fileURLWithPath: "/nonexistent/qa021-\(UUID().uuidString)")) == false)

        let t = Fx.date("2026-11-17 13:10:00")
        try Fx.file(card, "DCIM/100MSDCF/DSC00001.JPG", bytes: 1000, mtime: t)
        let items = try CardScanner(metadata: FixedReader(map: [:])).scan(volumeRoot: card)
        #expect(items.count == 1)
        #expect(ImportPlanner.requiredBytes(items) == 1000)

        let expectedShort = SpaceChecker.needed(2000) - 1500
        let req = ImportRequest(
            items: items,
            destinationRoot: primary,
            secondaryDestinationRoot: backup,
            eventName: "Same Volume Backup",
            calendar: Fx.utcCal
        )
        await #expect(throws: ImportError.insufficientBackupSpace(shortBy: expectedShort)) {
            _ = try await ImportEngine(availableBytes: { _ in 1500 }).run(req)
        }
        #expect(try fm.contentsOfDirectory(atPath: primary.path).isEmpty)
        #expect(try fm.contentsOfDirectory(atPath: backup.path).isEmpty)

        var prefs = Fx.prefs(destination: primary.path)
        prefs.secondaryDestinationPath = backup.path
        let model = ImportSessionModel(
            card: Fx.card,
            items: items,
            record: nil,
            preferences: prefs,
            alreadyImported: [],
            now: Fx.date("2026-11-17 15:00:00"),
            calendar: Fx.utcCal,
            availableBytes: { _ in 1500 },
            listFolders: { _ in [] }
        )
        model.eventName = "Same Volume Backup"
        #expect(model.activeSecondaryDestination == backup)
        #expect(model.block == .insufficientBackupSpace(shortBy: expectedShort))
        #expect(model.canImport == false)
        #expect(throws: ImportError.insufficientBackupSpace(shortBy: expectedShort)) {
            _ = try model.makeRequest()
        }

        // Exact 2x needed space unblocks the same-volume dual-destination import.
        let modelEnough = ImportSessionModel(
            card: Fx.card,
            items: items,
            record: nil,
            preferences: prefs,
            alreadyImported: [],
            now: Fx.date("2026-11-17 15:00:00"),
            calendar: Fx.utcCal,
            availableBytes: { _ in SpaceChecker.needed(2000) },
            listFolders: { _ in [] }
        )
        modelEnough.eventName = "Same Volume Backup"
        #expect(modelEnough.block == nil)
        #expect(modelEnough.canImport == true)
    }

    @MainActor
    @Test("QA-021 symlink alias between primary and backup resolves to activeSecondaryDestination == nil")
    func symlinkAliasSecondaryDestinationIgnored() async throws {
        let fm = FileManager.default
        let card = try Fx.tempDir()
        let folderName = "qa021-symlink-\(UUID().uuidString)"
        let privateURL = URL(fileURLWithPath: "/private/tmp/\(folderName)", isDirectory: true)
        let tmpAliasURL = URL(fileURLWithPath: "/tmp/\(folderName)", isDirectory: true)
        try fm.createDirectory(at: privateURL, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: card)
            try? fm.removeItem(at: privateURL)
        }

        let t = Fx.date("2026-11-17 13:10:00")
        try Fx.file(card, "DCIM/100MSDCF/DSC00001.JPG", bytes: 1000, mtime: t)
        let items = try CardScanner(metadata: FixedReader(map: [:])).scan(volumeRoot: card)

        var prefs = Fx.prefs(destination: tmpAliasURL.path)
        prefs.secondaryDestinationPath = privateURL.path
        let model = ImportSessionModel(
            card: Fx.card,
            items: items,
            record: nil,
            preferences: prefs,
            alreadyImported: [],
            now: Fx.date("2026-11-17 15:00:00"),
            calendar: Fx.utcCal,
            availableBytes: { _ in 1500 },
            listFolders: { _ in [] }
        )
        model.eventName = "Symlink Check"
        #expect(model.activeSecondaryDestination == nil)
        #expect(model.secondaryDestinationAvailableBytes == nil)
        #expect(model.block == nil)

        // ImportEngine also normalizes symlinks and treats the alias as a single destination (1x space).
        let req = ImportRequest(
            items: items,
            destinationRoot: tmpAliasURL,
            secondaryDestinationRoot: privateURL,
            eventName: "Symlink Check",
            calendar: Fx.utcCal
        )
        let res = try await ImportEngine(availableBytes: { _ in 1500 }).run(req)
        #expect(res.secondaryEventFolder == nil)
        #expect(res.importedItemIDs.count == 1)
    }

    @MainActor
    @Test("QA-024 makeRequest bases newUTCOffsetSeconds on first photo across DST boundaries and falls back to first item for video-only selection")
    func makeRequestUTCOffsetUsesFirstPhotoAcrossDST() throws {
        // Earlier summer video in PDT (-07:00 = -25200) and later winter photo in PST (-08:00 = -28800),
        // with camera left on Tokyo (+09:00 = +32400).
        let summerVideo = Fx.item("v1.MP4", .video, "2026-07-15 18:00:00")
        let winterPhoto = Fx.item("p1.JPG", .photo, "2026-11-15 18:00:00", offset: 9 * 3600)

        let model = ImportSessionModel(
            card: Fx.card,
            items: [summerVideo, winterPhoto],
            record: nil,
            preferences: Fx.prefs(),
            alreadyImported: [],
            now: Fx.date("2026-11-16 12:00:00"),
            calendar: Fx.utcCal,
            macTimeZone: Fx.losAngeles,
            cameraReadTimeZone: Fx.utc,
            availableBytes: { _ in 1 << 40 },
            listFolders: { _ in [] }
        )
        model.mode = .all
        model.eventName = "Cross DST"

        let suggested = try #require(model.suggestedOffset)
        #expect(suggested == -28800 - 32400)
        model.setManualOffset(suggested)

        // Mixed selection: video is first in importItems, but newUTCOffsetSeconds uses the first photo (PST -08:00).
        let mixedReq = try model.makeRequest()
        #expect(mixedReq.items.map(\.id) == ["v1.MP4", "p1.JPG"])
        #expect(mixedReq.newUTCOffsetSeconds == -28800)

        // Video-only selection: falls back to list.first (summer video, PDT -07:00).
        model.filter = .videos
        let videoOnlyReq = try model.makeRequest()
        #expect(videoOnlyReq.items.map(\.id) == ["v1.MP4"])
        #expect(videoOnlyReq.newUTCOffsetSeconds == -25200)
    }
}
