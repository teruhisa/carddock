import Testing
import Foundation
@testable import CardImportCore

struct PersistenceTests {
    @Test("T10 [R2 R6 R7 R39 R43] preference defaults have no hardcoded camera brands")
    func defaults() {
        let p = Preferences()
        #expect(p.destinationPath == nil)
        #expect(p.secondaryDestinationPath == nil)
        #expect(p.enabledBrands.isEmpty)
        #expect(p.hasCompletedOnboarding == false)
        #expect(p.folderLayout == .flatEvent)
        #expect(p.shiftVideoTimestamps == false)
        #expect(p.clusterGapHours == 48)
        #expect(p.autoOpenPanel == true)
        #expect(p.launchAtLogin == true)
        #expect(p.ejectWhenDone == true)
        #expect(p.includeProxies == false)
        #expect(p.automaticallyCheckForUpdates == true)
        #expect(p.lastUpdateCheckAt == nil)
        #expect(p.skippedUpdateVersion == nil)
        #expect(p.googleAccountEmail == nil)
    }

    @Test("T11 [R7 R39] PreferencesStore round trip; missing or corrupt file gives defaults")
    func preferencesStore() throws {
        let dir = try Fx.tempDir()
        let url = dir.appendingPathComponent("preferences.json")
        #expect(PreferencesStore(fileURL: url).load() == Preferences())

        var p = Preferences()
        p.enabledBrands = [.sony, .gopro, .generic]
        p.hasCompletedOnboarding = true
        p.secondaryDestinationPath = "/Volumes/BackupSSD"
        p.folderLayout = .splitRawJpg
        p.shiftVideoTimestamps = true
        p.clusterGapHours = 24
        p.autoOpenPanel = false
        p.launchAtLogin = false
        p.ejectWhenDone = false
        p.includeProxies = true
        p.automaticallyCheckForUpdates = false
        p.lastUpdateCheckAt = Fx.date("2026-12-27 12:00:00")
        p.skippedUpdateVersion = "v1.2.0"
        p.googleAccountEmail = "you@example.com"
        try PreferencesStore(fileURL: url).save(p)
        #expect(PreferencesStore(fileURL: url).load() == p)

        p.googleAccountEmail = nil
        try PreferencesStore(fileURL: url).save(p)
        #expect(PreferencesStore(fileURL: url).load().googleAccountEmail == nil)

        try Data("{not json".utf8).write(to: url)
        #expect(PreferencesStore(fileURL: url).load() == Preferences())
    }

    @Test("T12 [R8] CardLedger stores one record per volume UUID")
    func ledgerPersistence() throws {
        let url = try Fx.tempDir().appendingPathComponent("cards.json")
        let ledger = CardLedger(fileURL: url)
        #expect(ledger.record(for: "A") == nil)
        var a = CardRecord(volumeUUID: "A"); a.lastEventName = "Kyoto"; a.lastMode = .smartCluster
        var b = CardRecord(volumeUUID: "B"); b.lastImportedCaptureDate = Fx.date("2026-11-01 10:00:00")
        try ledger.save(a)
        try ledger.save(b)
        let again = CardLedger(fileURL: url)
        #expect(again.record(for: "A") == a)
        #expect(again.record(for: "B") == b)
        a.lastEventName = "Osaka"
        try again.save(a)
        #expect(CardLedger(fileURL: url).record(for: "A")?.lastEventName == "Osaka")
    }

    @Test("T13 [R8] CardLedger.updated uses newest imported date and never goes backwards")
    func ledgerUpdated() {
        let items = [Fx.item("a", .photo, "2026-11-17 10:00:00"),
                     Fx.item("b", .video, "2026-11-18 10:00:00"),
                     Fx.item("c", .photo, "2026-11-19 10:00:00")]
        let now = Fx.date("2026-11-27 09:00:00")
        let result = ImportResult(eventFolder: URL(fileURLWithPath: "/x"), importedItemIDs: ["a", "b"], copied: [],
                                  failed: [items[2].url], timeShiftFailures: [], deletedFromCard: [],
                                  cancelled: false, photoCount: 1, videoCount: 1)
        let r = CardLedger.updated(CardRecord(volumeUUID: "A"), after: result, items: items,
                                   mode: .smartCluster, eventName: "Trip", at: now)
        #expect(r.lastImportedCaptureDate == Fx.date("2026-11-18 10:00:00"))
        #expect(r.lastMode == .smartCluster)
        #expect(r.lastEventName == "Trip")
        #expect(r.lastImportAt == now)

        var newer = CardRecord(volumeUUID: "A"); newer.lastImportedCaptureDate = Fx.date("2026-12-01 00:00:00")
        let kept = CardLedger.updated(newer, after: result, items: items, mode: .all, eventName: "X", at: now)
        #expect(kept.lastImportedCaptureDate == Fx.date("2026-12-01 00:00:00"))
    }

    @Test("T14 [R24] event name prefill only within 24 hours")
    func prefill() {
        let now = Fx.date("2026-11-27 12:00:00")
        var r = CardRecord(volumeUUID: "A"); r.lastEventName = "Kyoto Day 3"
        r.lastImportAt = now.addingTimeInterval(-23 * 3600)
        #expect(CardLedger.prefillEventName(r, now: now) == "Kyoto Day 3")
        r.lastImportAt = now.addingTimeInterval(-25 * 3600)
        #expect(CardLedger.prefillEventName(r, now: now) == "")
        r.lastImportAt = nil
        #expect(CardLedger.prefillEventName(r, now: now) == "")
        #expect(CardLedger.prefillEventName(nil, now: now) == "")
    }

    @Test("T15 [R7 R23] default destination is remembered")
    func destinationRemembered() throws {
        let url = try Fx.tempDir().appendingPathComponent("preferences.json")
        var p = Preferences(); p.destinationPath = "/Volumes/Photos SSD/Imports"
        try PreferencesStore(fileURL: url).save(p)
        #expect(PreferencesStore(fileURL: url).load().destinationPath == "/Volumes/Photos SSD/Imports")
    }
}
