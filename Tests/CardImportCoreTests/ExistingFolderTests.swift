import Testing
import Foundation
@testable import CardImportCore

/// Rev 3: importing into an existing event folder, e.g. a Sony card then a DJI Osmo Pocket card for the same event.
private let now = Fx.date("2026-11-27 12:00:00")
private let kyoto = EventFolder(name: "2026-11-17 Kyoto", modified: now.addingTimeInterval(-2 * 3600))
private let old = EventFolder(name: "2026-11-01 Old", modified: now.addingTimeInterval(-30 * 86400))
private let other = EventFolder(name: "2026-11-20 Osaka", modified: now.addingTimeInterval(-3600))

@MainActor
private func model(prefs: Preferences = Fx.prefs(), folders: [EventFolder] = [kyoto, old],
                   calls: Box<String>? = nil) -> ImportSessionModel {
    ImportSessionModel(card: Fx.card, items: Trip.all, record: nil, preferences: prefs,
                       alreadyImported: [], now: now, calendar: Fx.utcCal,
                       macTimeZone: Fx.tokyo, cameraReadTimeZone: Fx.utc,
                       availableBytes: { _ in 1 << 40 },
                       listFolders: { url in
                           calls?.append(url.path)
                           return url.path == "/Volumes/Other" ? [other] : folders
                       })
}

struct ExistingFolderTests {
    @Test("T85 [R47] event folders: dated names only, modified includes Photos/Videos, newest first")
    func listFolders() throws {
        let root = try Fx.tempDir()
        try Fx.file(root, "2026-11-17 Kyoto/Photos/a.JPG")
        try Fx.dir(root, "2026-11-20 Osaka")
        try Fx.file(root, "2026-11-10 Old/Videos/c.MP4")
        try Fx.dir(root, "Misc")
        try Fx.dir(root, ".2026-11-01 Hidden")
        try Fx.dir(root, "2026-11-18")
        try Fx.file(root, "2026-11-19 notes.txt")

        try Fx.setMTime(root.appendingPathComponent("2026-11-17 Kyoto/Photos"), Fx.date("2026-11-27 10:00:00"))
        try Fx.setMTime(root.appendingPathComponent("2026-11-17 Kyoto"), Fx.date("2026-11-01 00:00:00"))
        try Fx.setMTime(root.appendingPathComponent("2026-11-20 Osaka"), Fx.date("2026-11-26 09:00:00"))
        try Fx.setMTime(root.appendingPathComponent("2026-11-10 Old/Videos"), Fx.date("2026-11-11 00:00:00"))
        try Fx.setMTime(root.appendingPathComponent("2026-11-10 Old"), Fx.date("2026-11-10 00:00:00"))

        #expect(EventFolders.list(under: root) == [
            EventFolder(name: "2026-11-17 Kyoto", modified: Fx.date("2026-11-27 10:00:00")),
            EventFolder(name: "2026-11-20 Osaka", modified: Fx.date("2026-11-26 09:00:00")),
            EventFolder(name: "2026-11-10 Old", modified: Fx.date("2026-11-11 00:00:00")),
        ])
        #expect(EventFolders.list(under: root.appendingPathComponent("missing")).isEmpty)
    }

    @Test("T86 [R48] most recent folder within 24 hours")
    func mostRecent() {
        #expect(EventFolders.mostRecent([kyoto, old], now: now) == kyoto)
        let stale = EventFolder(name: "2026-11-25 Nara", modified: now.addingTimeInterval(-25 * 3600))
        #expect(EventFolders.mostRecent([stale, old], now: now) == nil)
        #expect(EventFolders.mostRecent([stale, old], now: now, within: 48 * 3600) == stale)
        #expect(EventFolders.mostRecent([], now: now) == nil)
    }

    @Test("T87 [R49 R27 R28] engine imports into an existing folder without creating a dated one")
    func importIntoExisting() async throws {
        let f = try EngineFixture.make()
        let existing = try Fx.file(f.dest, "2026-11-15 Trip/Photos/DSC00001.JPG", bytes: 5, fill: 0x77)
        let req = ImportRequest(items: f.items, destinationRoot: f.dest, eventName: "", calendar: Fx.utcCal,
                                existingFolderName: "2026-11-15 Trip")
        let r = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(req)
        let folder = f.dest.appendingPathComponent("2026-11-15 Trip")
        #expect(r.eventFolder.resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.dest.path) == ["2026-11-15 Trip"])
        #expect(try Data(contentsOf: existing) == Data(repeating: 0x77, count: 5))
        #expect(try Fx.sha256(folder.appendingPathComponent("Photos/DSC00001 (1).JPG")) == Fx.sha256(f.src("DCIM/100MSDCF/DSC00001.JPG")))
        #expect(try Fx.sha256(folder.appendingPathComponent("Photos/DSC00002.JPG")) == Fx.sha256(f.src("DCIM/100MSDCF/DSC00002.JPG")))
        #expect(try Fx.sha256(folder.appendingPathComponent("Videos/C0001.MP4")) == Fx.sha256(f.src("PRIVATE/M4ROOT/CLIP/C0001.MP4")))
        #expect(Fx.exists(folder.appendingPathComponent("Videos/C0001M01.XML")))
        #expect(r.importedItemIDs.count == 3)
    }

    @Test("T88 [R49] a missing existing folder fails before anything is written")
    func missingExisting() async throws {
        let f = try EngineFixture.make()
        let missing = ImportRequest(items: f.items, destinationRoot: f.dest, eventName: "", calendar: Fx.utcCal,
                                    existingFolderName: "2026-11-15 Nope")
        await #expect(throws: ImportError.existingFolderMissing) {
            _ = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(missing)
        }
        await #expect(throws: ImportError.existingFolderMissing) {
            _ = try await ImportEngine(availableBytes: { _ in 10 }).run(missing)
        }
        let empty = ImportRequest(items: [], destinationRoot: f.dest, eventName: "", calendar: Fx.utcCal,
                                  existingFolderName: "2026-11-15 Nope")
        await #expect(throws: ImportError.nothingSelected) {
            _ = try await ImportEngine(availableBytes: { _ in 1 << 40 }).run(empty)
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.dest.path).isEmpty)
    }

    @Test("T89 [R50] targeting an existing folder: preview, no event name needed, request")
    @MainActor
    func modelExisting() throws {
        let calls = Box<String>()
        let m = model(calls: calls)
        #expect(!calls.all.isEmpty && calls.all.allSatisfy { $0 == "/tmp/card-import-dest" })
        #expect(m.existingFolders == [kyoto, old])
        #expect(m.target == .newEvent)
        #expect(m.block == .missingEventName)
        m.target = .existing("2026-11-17 Kyoto")
        #expect(m.block == nil)
        #expect(m.canImport)
        #expect(m.folderPreview == "2026-11-17 Kyoto")
        let r = try m.makeRequest()
        #expect(r.existingFolderName == "2026-11-17 Kyoto")
        #expect(r.eventName == "2026-11-17 Kyoto")
        #expect(r.items.map(\.id) == m.importItems.map(\.id))
    }

    @Test("T90 [R50] changing destination reloads folders and resets the target")
    @MainActor
    func destinationChange() {
        let calls = Box<String>()
        let m = model(calls: calls)
        m.target = .existing("2026-11-17 Kyoto")
        m.destination = URL(fileURLWithPath: "/Volumes/Other")
        #expect(calls.all.last == "/Volumes/Other")
        #expect(m.existingFolders == [other])
        #expect(m.target == .newEvent)
        m.destination = nil
        #expect(m.existingFolders.isEmpty)
        #expect(model(prefs: Fx.prefs(destination: nil)).existingFolders.isEmpty)
    }

    @Test("T91 [R50 R48] suggestion and new-event requests")
    @MainActor
    func suggestionAndNewEvent() throws {
        let m = model()
        #expect(m.suggestedExisting == kyoto)
        #expect(model(folders: [old]).suggestedExisting == nil)
        m.eventName = "Trip"
        let r = try m.makeRequest()
        #expect(r.existingFolderName == nil)
        #expect(r.eventName == "Trip")
    }
}
