import Testing
import Foundation
@testable import CardImportCore

/// Same timeline as `Trip`, but t1 carries a camera offset of -08:00 (camera left on PST).
private let items: [MediaItem] = [
    Trip.o1, Trip.o2,
    Fx.item("t1", .photo, "2026-11-14 08:00:00", offset: -28800),
    Trip.t2, Trip.t3, Trip.t4,
]
private let now = Fx.date("2026-11-27 12:00:00")

@MainActor
private func model(record: CardRecord? = nil, prefs: Preferences = Fx.prefs(),
                   imported: Set<String> = [], free: Int64? = 1 << 40) -> ImportSessionModel {
    ImportSessionModel(card: Fx.card, items: items, record: record, preferences: prefs,
                       alreadyImported: imported, now: now, calendar: Fx.utcCal,
                       macTimeZone: Fx.tokyo, cameraReadTimeZone: Fx.utc,
                       availableBytes: { _ in free })
}

@MainActor
struct SessionModelTests {
    @Test("T71 [R22] initial mode comes from the card record")
    func initialMode() {
        let fresh = model()
        #expect(fresh.mode == .smartCluster)
        #expect(fresh.selectedIDs == ["t1", "t2", "t3", "t4"])

        var seen = CardRecord(volumeUUID: "U"); seen.lastImportedCaptureDate = Trip.t2.captureDate
        let since = model(record: seen)
        #expect(since.mode == .sinceLastImport)
        #expect(since.selectedIDs == ["t3", "t4"])

        var all = CardRecord(volumeUUID: "U"); all.lastMode = .all
        #expect(model(record: all).mode == .all)
        #expect(model(record: all).selectedIDs.count == 6)
    }

    @Test("T72 [R22 R15] changing mode or gap reapplies the selection")
    func reapply() {
        let m = model(prefs: Fx.prefs(gap: 72))
        #expect(m.gapHours == 72)
        m.mode = .all
        #expect(m.selectedIDs.count == 6)
        m.mode = .smartCluster
        #expect(m.selectedIDs == ["t1", "t2", "t3", "t4"])
        m.gapHours = 24
        #expect(m.selectedIDs == ["t4"])
    }

    @Test("T73 [R22] switching to date range defaults to the cluster's days")
    func defaultRange() {
        let m = model()
        m.mode = .dateRange
        #expect(m.dateRange == Fx.date("2026-11-14 00:00:00")...Fx.date("2026-11-19 23:59:59"))
        #expect(m.selectedIDs == ["t1", "t2", "t3", "t4"])
        m.dateRange = Fx.date("2026-11-15 00:00:00")...Fx.date("2026-11-17 23:59:59")
        #expect(m.selectedIDs == ["t2", "t3"])
    }

    @Test("T74 [R20] toggling single items and whole days")
    func toggles() {
        let m = model()
        m.toggle("t2")
        #expect(!m.selectedIDs.contains("t2"))
        m.toggle("t2")
        #expect(m.selectedIDs.contains("t2"))
        m.toggleDay(Fx.date("2026-11-14 00:00:00"))
        #expect(!m.selectedIDs.contains("t1"))
        m.toggleDay(Fx.date("2026-11-14 00:00:00"))
        #expect(m.selectedIDs.contains("t1"))
        m.toggleDay(Fx.date("2026-10-03 00:00:00"))
        #expect(m.selectedIDs.contains("o1"))
    }

    @Test("T75 [R21] filter limits importItems and the summary")
    func filter() {
        let m = model()
        #expect(m.importItems.map(\.id) == ["t1", "t2", "t3", "t4"])
        m.filter = .photos
        #expect(m.importItems.map(\.id) == ["t1", "t2", "t4"])
        #expect(m.summary.photos == 3 && m.summary.videos == 0)
        m.filter = .videos
        #expect(m.importItems.map(\.id) == ["t3"])
        #expect(m.summary.bytes == 1005)
    }

    @Test("T76 [R18] already-imported items start deselected")
    func importedDeselected() {
        #expect(model(imported: ["t4"]).selectedIDs == ["t1", "t2", "t3"])
    }

    @Test("T77 [R23 R24 R40] block reasons in order, and canImport")
    func blocks() {
        let m = model()
        #expect(m.block == .missingEventName)
        #expect(m.canImport == false)
        m.eventName = "Trip"
        #expect(m.block == nil)
        #expect(m.canImport == true)
        m.mode = .dateRange
        m.dateRange = Fx.date("2030-01-01 00:00:00")...Fx.date("2030-01-02 00:00:00")
        #expect(m.block == .nothingSelected)

        let noDest = model(prefs: Fx.prefs(destination: nil))
        noDest.eventName = "Trip"
        #expect(noDest.block == .noDestination)

        let small = model(free: 100)
        small.eventName = "Trip"
        let req = ImportPlanner.requiredBytes(small.importItems)
        let need = req + Int64((Double(req) * 0.02).rounded(.up))
        #expect(small.block == .insufficientSpace(shortBy: need - 100))

        let unknown = model(free: nil)
        unknown.eventName = "Trip"
        #expect(unknown.block == nil)
    }

    @Test("T78 [R26] folder preview follows the folder naming rule")
    func folderPreview() {
        let m = model()
        #expect(m.folderPreview == "2026-11-14 Event name")
        m.eventName = "Trip"
        #expect(m.folderPreview == "2026-11-14 Trip")
        m.setManualOffset(24 * 3600)
        #expect(m.folderPreview == "2026-11-15 Trip")
        m.mode = .dateRange
        m.dateRange = Fx.date("2030-01-01 00:00:00")...Fx.date("2030-01-02 00:00:00")
        #expect(m.folderPreview == "YYYY-MM-DD Trip")
    }

    @Test("T79 [R29] suggested offset uses the first photo with a camera offset and the target zone")
    func suggested() {
        let m = model()
        #expect(m.targetTimeZone == Fx.tokyo)
        #expect(m.suggestedOffset == 61200)
        m.targetTimeZone = Fx.losAngeles
        #expect(m.suggestedOffset == nil)
        m.targetTimeZone = Fx.tokyo
        m.filter = .videos
        #expect(m.suggestedOffset == nil)
    }

    @Test("T80 [R30 R31] phone anchor sets the offset; a manual change clears the anchor")
    func anchor() {
        let m = model()
        let phone = Fx.date("2026-11-14 16:02:00")   // 01:02 on Nov 15 in Tokyo
        m.setAnchor(cameraItemID: "t1", phoneDate: phone)
        #expect(m.anchor == TimeAnchor(cameraItemID: "t1", cameraDate: Fx.date("2026-11-14 08:00:00"), phoneDate: phone))
        #expect(m.photoOffset == 61320)
        m.setManualOffset(3600)
        #expect(m.anchor == nil)
        #expect(m.photoOffset == 3600)
    }

    @Test("T81 [R42 R43] delete starts off; eject follows preferences")
    func deleteAndEject() {
        #expect(model().deleteAfterImport == false)
        #expect(model().ejectWhenDone == true)
        #expect(model(prefs: Fx.prefs(eject: false)).ejectWhenDone == false)
    }

    @Test("T82 [R21 R34] makeRequest carries the selection, offset and options")
    func makeRequest() throws {
        let m = model()
        #expect(throws: ImportError.emptyEventName) { try m.makeRequest() }
        m.eventName = "Trip"
        m.filter = .photos
        let plain = try m.makeRequest()
        #expect(plain.items.map(\.id) == ["t1", "t2", "t4"])
        #expect(plain.destinationRoot.path == "/tmp/card-import-dest")
        #expect(plain.eventName == "Trip")
        #expect(plain.photoOffset == 0)
        #expect(plain.newUTCOffsetSeconds == nil)
        #expect(plain.deleteAfterImport == false)

        m.setManualOffset(17 * 3600)
        m.deleteAfterImport = true
        let shifted = try m.makeRequest()
        #expect(shifted.photoOffset == 61200)
        #expect(shifted.newUTCOffsetSeconds == 32400)
        #expect(shifted.deleteAfterImport == true)

        let noDest = model(prefs: Fx.prefs(destination: nil))
        noDest.eventName = "Trip"
        #expect(throws: ImportError.noDestination) { try noDest.makeRequest() }
    }

    @Test("T83 [R23 R24] event name prefill and destination from preferences")
    func prefillAndDestination() {
        var r = CardRecord(volumeUUID: "U")
        r.lastEventName = "Kyoto Day 3"
        r.lastImportAt = now.addingTimeInterval(-2 * 3600)
        let m = model(record: r)
        #expect(m.eventName == "Kyoto Day 3")
        #expect(m.destination?.path == "/tmp/card-import-dest")
        #expect(model().eventName == "")
        #expect(model(prefs: Fx.prefs(destination: nil)).destination == nil)
    }

    @Test("T84 [R21] day groups include unselected items, newest day first")
    func dayGroups() {
        let g = model().dayGroups
        #expect(g.flatMap(\.items).count == 6)
        #expect(g.first?.day == Fx.date("2026-11-19 00:00:00"))
        #expect(g.last?.day == Fx.date("2026-10-03 00:00:00"))
    }
}
