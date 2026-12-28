import Testing
import Foundation
@testable import CardImportCore

@MainActor
final class SpyPresenter: PanelPresenting {
    var badges: [Bool] = []
    var presented: [(MountedCard, Bool)] = []
    var removed: [URL] = []
    func setBadge(_ on: Bool) { badges.append(on) }
    func presentCard(_ card: MountedCard, openPanel: Bool) { presented.append((card, openPanel)) }
    func cardRemoved(volumeURL: URL) { removed.append(volumeURL) }
}

@MainActor
struct AppFlowTests {
    private func sonyVolume() throws -> URL {
        let v = try Fx.tempDir()
        try Fx.file(v, "DCIM/100MSDCF/DSC00001.ARW")
        return v
    }

    @Test("T1 [R1] Info.plist declares a menu-bar-only app")
    func infoPlist() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appendingPathComponent("App/Info.plist"))
        let plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
        #expect(plist["LSUIElement"] as? Bool == true)
        #expect(plist["LSMinimumSystemVersion"] as? String == "14.0")
        #expect(((plist["CFBundleIdentifier"] as? String) ?? "").isEmpty == false)
        #expect(plist.keys.contains("GooglePhotosClientID"))
    }

    private func configuredPrefs(brands: Set<CameraBrand> = [.sony, .dji], autoOpen: Bool = true) -> Preferences {
        var p = Preferences()
        p.enabledBrands = brands
        p.hasCompletedOnboarding = true
        p.autoOpenPanel = autoOpen
        return p
    }

    @Test("T2 [R3 R4] accepted mount sets badge, current card and opens the panel")
    func acceptedMount() throws {
        let v = try sonyVolume()
        let spy = SpyPresenter()
        let c = MountCoordinator(preferences: { configuredPrefs() }, scanner: CardScanner(), presenter: spy)
        c.volumeDidMount(url: v, uuid: "U1", name: "Untitled", isRemovable: true)
        let expected = MountedCard(volumeURL: v, volumeUUID: "U1", name: "Untitled", brand: .sony)
        #expect(c.currentCard == expected)
        #expect(spy.badges == [true])
        #expect(spy.presented.count == 1)
        #expect(spy.presented.first?.0 == expected)
        #expect(spy.presented.first?.1 == true)
    }

    @Test("T3 [R4 R2] autoOpen off shows the badge without opening the panel")
    func autoOpenOff() throws {
        let v = try sonyVolume()
        let spy = SpyPresenter()
        let p = configuredPrefs(autoOpen: false)
        let c = MountCoordinator(preferences: { p }, scanner: CardScanner(), presenter: spy)
        c.volumeDidMount(url: v, uuid: "U1", name: "Untitled", isRemovable: true)
        #expect(spy.badges == [true])
        #expect(spy.presented.first?.1 == false)
    }

    @Test("T4 [R3 R6] non-removable, non-camera and disabled-brand volumes are ignored")
    func ignoredMounts() throws {
        let spy = SpyPresenter()
        let c = MountCoordinator(preferences: { configuredPrefs() }, scanner: CardScanner(), presenter: spy)

        c.volumeDidMount(url: try sonyVolume(), uuid: "A", name: "SSD", isRemovable: false)

        let docs = try Fx.tempDir(); try Fx.file(docs, "Documents/notes.txt")
        c.volumeDidMount(url: docs, uuid: "B", name: "USB", isRemovable: true)

        let gopro = try Fx.tempDir(); try Fx.file(gopro, "DCIM/100GOPRO/GX010001.MP4")
        c.volumeDidMount(url: gopro, uuid: "C", name: "GOPRO", isRemovable: true)

        #expect(c.currentCard == nil)
        #expect(spy.badges.isEmpty)
        #expect(spy.presented.isEmpty)

        // Fresh unconfigured defaults (pre-onboarding) have no hardcoded brands enabled.
        let unconfigured = MountCoordinator(preferences: { Preferences() }, scanner: CardScanner(), presenter: spy)
        unconfigured.volumeDidMount(url: try sonyVolume(), uuid: "D", name: "SONY", isRemovable: true)
        #expect(unconfigured.currentCard == nil)

        let p = configuredPrefs(brands: [.sony, .dji, .generic])
        let c2 = MountCoordinator(preferences: { p }, scanner: CardScanner(), presenter: spy)
        c2.volumeDidMount(url: gopro, uuid: "C", name: "GOPRO", isRemovable: true)
        #expect(c2.currentCard?.brand == .gopro)
    }

    @Test("T5 [R4] unmounting the current card clears it; other volumes are ignored")
    func unmount() throws {
        let v = try sonyVolume()
        let spy = SpyPresenter()
        let c = MountCoordinator(preferences: { configuredPrefs() }, scanner: CardScanner(), presenter: spy)
        c.volumeDidMount(url: v, uuid: "U1", name: "Untitled", isRemovable: true)
        c.volumeDidUnmount(url: URL(fileURLWithPath: "/Volumes/Other"))
        #expect(c.currentCard != nil)
        #expect(spy.removed.isEmpty)
        c.volumeDidUnmount(url: v)
        #expect(c.currentCard == nil)
        #expect(spy.removed == [v])
        #expect(spy.badges == [true, false])
    }

    @Test("T6 [R6] CardGate rules")
    func cardGate() {
        #expect(CardGate.accept(brand: nil, enabled: Set(CameraBrand.allCases)) == false)
        #expect(CardGate.accept(brand: .sony, enabled: [.sony, .dji]) == true)
        #expect(CardGate.accept(brand: .gopro, enabled: [.sony, .dji]) == false)
        #expect(CardGate.accept(brand: .gopro, enabled: [.generic]) == true)
        #expect(CardGate.accept(brand: .generic, enabled: [.sony]) == false)
        #expect(CardGate.accept(brand: .generic, enabled: [.generic]) == true)
    }

    private func result(photos: Int, videos: Int, failed: Int = 0, cancelled: Bool = false) -> ImportResult {
        let folder = URL(fileURLWithPath: "/Volumes/SSD/Imports/2026-11-17 Kyoto")
        let ids = (0..<(photos + videos)).map { "id\($0)" }
        return ImportResult(eventFolder: folder, importedItemIDs: ids, copied: [],
                            failed: (0..<failed).map { URL(fileURLWithPath: "/Volumes/CARD/f\($0)") },
                            timeShiftFailures: [], deletedFromCard: [], cancelled: cancelled,
                            photoCount: photos, videoCount: videos)
    }

    @Test("T7 [R43 R45] success: one notify first, eject only when enabled")
    func postImportSuccess() {
        let r = result(photos: 2, videos: 1)
        let folder = r.eventFolder
        #expect(PostImportPlanner.actions(for: r, ejectWhenDone: true) ==
                [.notify(title: "Imported 3 files", body: "2 photos, 1 video → 2026-11-17 Kyoto", folder: folder), .eject])
        #expect(PostImportPlanner.actions(for: r, ejectWhenDone: false) ==
                [.notify(title: "Imported 3 files", body: "2 photos, 1 video → 2026-11-17 Kyoto", folder: folder)])
        let one = result(photos: 1, videos: 0)
        #expect(PostImportPlanner.actions(for: one, ejectWhenDone: false) ==
                [.notify(title: "Imported 1 file", body: "1 photo, 0 videos → 2026-11-17 Kyoto", folder: folder)])
    }

    @Test("T8 [R43 R45] cancelled or failed imports never eject")
    func postImportProblems() {
        let cancelled = PostImportPlanner.actions(for: result(photos: 1, videos: 1, cancelled: true), ejectWhenDone: true)
        #expect(cancelled.count == 1)
        if case let .notify(title, _, _) = cancelled[0] { #expect(title == "Import cancelled") } else { Issue.record("expected notify") }

        let failed = PostImportPlanner.actions(for: result(photos: 2, videos: 0, failed: 1), ejectWhenDone: true)
        #expect(failed.count == 1)
        if case let .notify(title, body, _) = failed[0] {
            #expect(title == "Imported 2 files, 1 failed")
            #expect(body == "2 photos, 0 videos → 2026-11-17 Kyoto")
        } else { Issue.record("expected notify") }
    }

    @Test("T9 [R44] progress fraction and remaining time")
    func progress() {
        #expect(CopyProgress(filesDone: 1, filesTotal: 4, bytesDone: 25, bytesTotal: 100).fraction == 0.25)
        #expect(CopyProgress(filesDone: 0, filesTotal: 0, bytesDone: 0, bytesTotal: 0).fraction == 0)
        #expect(ProgressFormatter.remaining(bytesDone: 25, bytesTotal: 100, elapsed: 10) == 30)
        #expect(ProgressFormatter.remaining(bytesDone: 0, bytesTotal: 100, elapsed: 10) == nil)
    }
}
