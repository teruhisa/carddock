import Testing
import Foundation
import UniformTypeIdentifiers
@testable import CardImportCore

/// Tests for onboarding migration, local phone-photo anchoring, video timestamp shifting,
/// folder layout presets, and dual-destination verified backup offload.
struct GapFeaturesTests {

    // MARK: - Onboarding & Legacy Preferences Migration

    @Test("Legacy preferences.json without hasCompletedOnboarding infers onboarding state")
    func legacyPreferencesMigration() throws {
        let dir = try Fx.tempDir()
        let url = dir.appendingPathComponent("preferences.json")

        let legacyWithBrands = """
        { "enabledBrands": ["canon", "fujifilm"], "clusterGapHours": 24 }
        """
        try Data(legacyWithBrands.utf8).write(to: url)
        let loaded = PreferencesStore(fileURL: url).load()
        #expect(loaded.hasCompletedOnboarding == true)
        #expect(loaded.enabledBrands == [.canon, .fujifilm])
        #expect(loaded.folderLayout == .flatEvent)

        let emptyLegacy = "{}"
        try Data(emptyLegacy.utf8).write(to: url)
        let fresh = PreferencesStore(fileURL: url).load()
        #expect(fresh.hasCompletedOnboarding == false)
        #expect(fresh.enabledBrands.isEmpty)
    }

    // MARK: - Local Phone Photo Time Anchor

    @Test("PhonePhotoAnchorReader reads EXIF date with explicit UTC offset or fallback zone")
    func localPhonePhotoAnchor() throws {
        let dir = try Fx.tempDir()
        // Phone shot in Tokyo (+09:00): 2026-11-18 06:12:00 +09:00 == 2026-11-17 21:12:00 UTC
        let withOffset = dir.appendingPathComponent("IMG_PHONE_TZ.JPG")
        try Fx.image(at: withOffset, type: .jpeg, dateTimeOriginal: "2026:11:18 06:12:00", offsetTime: "+09:00")
        let d1 = try #require(PhonePhotoAnchorReader.captureDate(for: withOffset, fallbackTimeZone: Fx.losAngeles))
        #expect(d1 == Fx.date("2026-11-17 21:12:00"))

        // Phone shot without OffsetTimeOriginal falls back to targetTimeZone (Tokyo)
        let noOffset = dir.appendingPathComponent("IMG_PHONE_NO_TZ.JPG")
        try Fx.image(at: noOffset, type: .jpeg, dateTimeOriginal: "2026:11:18 06:12:00", offsetTime: nil)
        let d2 = try #require(PhonePhotoAnchorReader.captureDate(for: noOffset, fallbackTimeZone: Fx.tokyo))
        #expect(d2 == Fx.date("2026-11-17 21:12:00"))

        // Image with no EXIF dates returns nil instead of guessing
        let bare = dir.appendingPathComponent("SCREENSHOT.JPG")
        try Fx.image(at: bare, type: .jpeg, dateTimeOriginal: nil)
        #expect(PhonePhotoAnchorReader.captureDate(for: bare, fallbackTimeZone: Fx.tokyo) == nil)
    }

    // MARK: - Video Timestamp Shift (ISOBMFF / QuickTime + File Dates)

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

    private func be64(_ v: UInt64) -> Data {
        be32(UInt32((v >> 32) & 0xFFFF_FFFF)) + be32(UInt32(v & 0xFFFF_FFFF))
    }

    private func makeSyntheticMP4(qtSeconds: UInt32) -> Data {
        let ftyp = makeBox("ftyp", payload: Data("isom\0\0\0\0isom".utf8))
        // mvhd version 0: 4B version/flags + 4B creation + 4B modification + 16B trailing
        let mvhdPayload = Data([0, 0, 0, 0]) + be32(qtSeconds) + be32(qtSeconds) + Data(repeating: 0, count: 16)
        let mvhd = makeBox("mvhd", payload: mvhdPayload)
        // mdhd version 1 inside trak -> mdia: 4B version/flags + 8B creation + 8B modification + 8B trailing
        let mdhdPayload = Data([1, 0, 0, 0]) + be64(UInt64(qtSeconds)) + be64(UInt64(qtSeconds)) + Data(repeating: 0, count: 8)
        let mdia = makeBox("mdia", payload: makeBox("mdhd", payload: mdhdPayload))
        let trak = makeBox("trak", payload: mdia)
        let moov = makeBox("moov", payload: mvhd + trak)
        return ftyp + moov
    }

    @Test("VideoTimestampWriter patches MP4 mvhd/mdhd atoms in-place and updates file dates")
    func videoTimestampShiftMP4() throws {
        let dir = try Fx.tempDir()
        let baseDate = Fx.date("2026-11-17 13:10:00")
        let qtBase = UInt32(VideoTimestampWriter.quickTimeSeconds(for: baseDate))
        let mp4 = dir.appendingPathComponent("C0001.MP4")
        try makeSyntheticMP4(qtSeconds: qtBase).write(to: mp4)
        try Fx.setMTime(mp4, baseDate)
        let sizeBefore = try Data(contentsOf: mp4).count

        let shiftSeconds: TimeInterval = 17 * 3600
        let outcome = try VideoTimestampWriter.shift(fileAt: mp4, by: shiftSeconds)
        #expect(outcome == .patchedContainerAndFileDates)

        let afterData = try Data(contentsOf: mp4)
        #expect(afterData.count == sizeBefore)

        let expectedQT = qtBase + UInt32(shiftSeconds)
        #expect(afterData.range(of: be32(expectedQT)) != nil)
        #expect(afterData.range(of: be64(UInt64(expectedQT))) != nil)
        #expect(afterData.range(of: be32(qtBase)) == nil)

        let mtime = try FileManager.default.attributesOfItem(atPath: mp4.path)[.modificationDate] as? Date
        #expect(mtime == baseDate.addingTimeInterval(shiftSeconds))
    }

    @Test("VideoTimestampWriter falls back cleanly to file dates for non-ISOBMFF clips")
    func videoTimestampShiftFallback() throws {
        let dir = try Fx.tempDir()
        let baseDate = Fx.date("2026-11-17 15:00:00")
        let mts = try Fx.file(dir, "00001.MTS", bytes: 128, fill: 0x47, mtime: baseDate)
        let hashBefore = try Fx.sha256(mts)

        let outcome = try VideoTimestampWriter.shift(fileAt: mts, by: 3600)
        #expect(outcome == .updatedFileDatesOnly)
        #expect(try Fx.sha256(mts) == hashBefore)
        let mtime = try FileManager.default.attributesOfItem(atPath: mts.path)[.modificationDate] as? Date
        #expect(mtime == baseDate.addingTimeInterval(3600))
    }

    @Test("ImportEngine shifts copied video timestamps when shiftVideoTimestamps is enabled without modifying card")
    func engineShiftsVideoCopies() async throws {
        let card = try Fx.tempDir()
        let dest = try Fx.tempDir()
        let baseDate = Fx.date("2026-11-17 15:00:00")
        let qtBase = UInt32(VideoTimestampWriter.quickTimeSeconds(for: baseDate))
        let clipURL = card.appendingPathComponent("PRIVATE/M4ROOT/CLIP/C0001.MP4")
        try FileManager.default.createDirectory(at: clipURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try makeSyntheticMP4(qtSeconds: qtBase).write(to: clipURL)
        try Fx.setMTime(clipURL, baseDate)
        let cardHashBefore = try Fx.sha256(clipURL)

        let items = try CardScanner().scan(volumeRoot: card)
        let req = ImportRequest(items: items, destinationRoot: dest, eventName: "Tokyo",
                                photoOffset: 3600, shiftVideoTimestamps: true, calendar: Fx.utcCal)
        let res = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(req)
        #expect(res.timeShiftFailures.isEmpty)
        #expect(try Fx.sha256(clipURL) == cardHashBefore)

        let copiedMP4 = res.eventFolder.appendingPathComponent("Videos/C0001.MP4")
        let copiedData = try Data(contentsOf: copiedMP4)
        #expect(copiedData.range(of: be32(qtBase + 3600)) != nil)
    }

    // MARK: - Folder Layout Presets

    @Test("FolderLayoutPreset.yearGrouped creates YYYY/YYYY-MM-DD Event and works with EventFolders & DuplicateFinder")
    func yearGroupedLayout() async throws {
        let f = try EngineFixture.make()
        let req = ImportRequest(items: f.items, destinationRoot: f.dest, eventName: "Kyoto",
                                folderLayout: .yearGrouped, calendar: Fx.utcCal)
        let res = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(req)
        #expect(res.eventFolder.resolvingSymlinksInPath().path ==
                f.dest.appendingPathComponent("2026/2026-11-17 Kyoto").resolvingSymlinksInPath().path)

        let folders = EventFolders.list(under: f.dest)
        #expect(folders.map(\.name) == ["2026/2026-11-17 Kyoto"])

        let keys = DuplicateFinder.existingKeys(underDestination: f.dest)
        #expect(DuplicateFinder.alreadyImportedIDs(f.items, existing: keys) == Set(f.items.map(\.id)))

        // Merging into an existing year-grouped event folder succeeds safely.
        let mergeReq = ImportRequest(items: f.items, destinationRoot: f.dest, eventName: "",
                                     folderLayout: .yearGrouped, calendar: Fx.utcCal,
                                     existingFolderName: "2026/2026-11-17 Kyoto")
        let merged = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(mergeReq)
        #expect(merged.importedItemIDs.count == 3)
        #expect(Fx.exists(f.dest.appendingPathComponent("2026/2026-11-17 Kyoto/Photos/DSC00001 (1).JPG")))
    }

    @Test("FolderLayoutPreset.splitRawJpg separates Photos/RAW, Photos/JPG, and Videos")
    func splitRawJpgLayout() async throws {
        let card = try Fx.tempDir()
        let dest = try Fx.tempDir()
        try Fx.image(at: card.appendingPathComponent("DCIM/100MSDCF/DSC00001.JPG"), type: .jpeg,
                     dateTimeOriginal: "2026:11:17 13:10:00")
        try Fx.image(at: card.appendingPathComponent("DCIM/100MSDCF/DSC00001.ARW"), type: .tiff,
                     dateTimeOriginal: "2026:11:17 13:10:00")
        try Fx.file(card, "PRIVATE/M4ROOT/CLIP/C0001.MP4", bytes: 512, mtime: Fx.date("2026-11-17 13:15:00"))
        let items = try CardScanner(metadata: ImageIOMetadataReader(timeZone: Fx.utc)).scan(volumeRoot: card)

        let preview = ImportPlanner.treePreview(destinationPath: "/Volumes/SSD", folderName: "2026-11-17 Kyoto",
                                                items: items, layout: .splitRawJpg)
        #expect(preview.contains("Photos/RAW/  1 file"))
        #expect(preview.contains("Photos/JPG/  1 file"))
        #expect(preview.contains("Videos/  1 file"))

        let req = ImportRequest(items: items, destinationRoot: dest, eventName: "Kyoto",
                                folderLayout: .splitRawJpg, calendar: Fx.utcCal)
        let res = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(req)
        #expect(Fx.exists(res.eventFolder.appendingPathComponent("Photos/RAW/DSC00001.ARW")))
        #expect(Fx.exists(res.eventFolder.appendingPathComponent("Photos/JPG/DSC00001.JPG")))
        #expect(Fx.exists(res.eventFolder.appendingPathComponent("Videos/C0001.MP4")))

        // DuplicateFinder discovers files across Photos/RAW and Photos/JPG too.
        let keys = DuplicateFinder.existingKeys(underDestination: dest)
        #expect(DuplicateFinder.alreadyImportedIDs(items, existing: keys) == Set(items.map(\.id)))
    }

    // MARK: - Dual-Destination Backup Offload

    @Test("ImportEngine copies, verifies, and shifts timestamps to both primary and backup destinations")
    func dualDestinationBackup() async throws {
        let f = try EngineFixture.make()
        let backup = try Fx.tempDir()
        let req = ImportRequest(items: f.items, destinationRoot: f.dest, secondaryDestinationRoot: backup,
                                eventName: "Kyoto", photoOffset: 3600, newUTCOffsetSeconds: 9 * 3600,
                                calendar: Fx.utcCal)
        let res = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(req)
        let secFolder = try #require(res.secondaryEventFolder)
        #expect(secFolder.resolvingSymlinksInPath().path ==
                backup.appendingPathComponent("2026-11-17 Kyoto").resolvingSymlinksInPath().path)
        #expect(res.failed.isEmpty && res.timeShiftFailures.isEmpty)
        #expect(try Fx.exifDates(secFolder.appendingPathComponent("Photos/DSC00001.JPG"), hint: .jpeg).original == "2026:11:17 14:10:00")
        #expect(try Fx.sha256(secFolder.appendingPathComponent("Videos/C0001.MP4")) == Fx.sha256(f.src("PRIVATE/M4ROOT/CLIP/C0001.MP4")))
    }

    @Test("Dual-destination pre-flight rejects insufficient backup space before touching primary disk")
    func dualDestinationInsufficientBackupSpace() async throws {
        let f = try EngineFixture.make()
        let backup = try Fx.tempDir()
        let req = ImportRequest(items: f.items, destinationRoot: f.dest, secondaryDestinationRoot: backup,
                                eventName: "Kyoto", calendar: Fx.utcCal)
        let needed = SpaceChecker.needed(ImportPlanner.requiredBytes(f.items))
        await #expect(throws: ImportError.insufficientBackupSpace(shortBy: needed - 10)) {
            _ = try await ImportEngine(availableBytes: { url in
                url.path == backup.path ? 10 : (1 << 40)
            }).run(req)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.dest.path).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: backup.path).isEmpty)
    }

    @MainActor
    @Test("ImportSessionModel surfaces insufficientBackupSpace block and passes backup/layout/video options")
    func sessionModelGapOptions() throws {
        var prefs = Fx.prefs(destination: "/tmp/primary")
        prefs.secondaryDestinationPath = "/tmp/backup"
        prefs.folderLayout = .yearGrouped
        prefs.shiftVideoTimestamps = true

        let m = ImportSessionModel(card: Fx.card, items: Trip.all, record: nil, preferences: prefs,
                                   alreadyImported: [], now: Fx.date("2026-11-27 12:00:00"),
                                   calendar: Fx.utcCal, availableBytes: { url in
                                       url.path == "/tmp/backup" ? 10 : (1 << 40)
                                   }, listFolders: { _ in [] })
        m.eventName = "Trip"
        #expect(m.folderPreview == "2026/2026-11-14 Trip")
        let needed = SpaceChecker.needed(ImportPlanner.requiredBytes(m.importItems))
        #expect(m.block == .insufficientBackupSpace(shortBy: needed - 10))

        // Remove backup drive → unblocked and request carries layout & shiftVideoTimestamps.
        m.secondaryDestination = nil
        #expect(m.canImport)
        let req = try m.makeRequest()
        #expect(req.folderLayout == .yearGrouped)
        #expect(req.shiftVideoTimestamps == true)
        #expect(req.secondaryDestinationRoot == nil)
    }
}
