import Testing
import Foundation
@testable import CardImportCore

/// Card contents used across selection tests (UTC):
/// o1, o2 = an older October shoot; t1…t4 = a trip with gaps of 28 h, 46 h and 46 h.
enum Trip {
    static let o1 = Fx.item("o1", .photo, "2026-10-03 10:00:00")
    static let o2 = Fx.item("o2", .video, "2026-10-04 09:00:00", size: 1000)
    static let t1 = Fx.item("t1", .photo, "2026-11-14 08:00:00")
    static let t2 = Fx.item("t2", .photo, "2026-11-15 12:00:00")
    static let t3 = Fx.item("t3", .video, "2026-11-17 10:00:00", size: 1000,
                            sidecars: [Sidecar(url: URL(fileURLWithPath: "/Volumes/CARD/t3M01.XML"), size: 5)])
    static let t4 = Fx.item("t4", .photo, "2026-11-19 08:00:00")
    static let all = [o1, o2, t1, t2, t3, t4]
    static let h: TimeInterval = 3600
}

struct SelectionTests {
    private func sel(_ mode: SelectionMode, last: Date? = nil, gap: TimeInterval = 48 * Trip.h,
                     range: ClosedRange<Date>? = nil, imported: Set<String> = []) -> Set<String> {
        Selector.select(Trip.all, mode: mode, lastImport: last, gap: gap, range: range, alreadyImported: imported)
    }

    @Test("T24 [R15] clusterStart walks back until a gap larger than the threshold")
    func clusterStart() {
        #expect(Selector.clusterStart(of: Trip.all, gap: 48 * Trip.h) == Trip.t1.captureDate)
        #expect(Selector.clusterStart(of: Trip.all.reversed(), gap: 48 * Trip.h) == Trip.t1.captureDate)
        #expect(Selector.clusterStart(of: Trip.all, gap: 24 * Trip.h) == Trip.t4.captureDate)
        #expect(Selector.clusterStart(of: [], gap: 48 * Trip.h) == nil)
        let a = Fx.item("a", .photo, "2026-01-01 00:00:00")
        let b = Fx.item("b", .photo, "2026-01-03 00:00:00")
        #expect(Selector.clusterStart(of: [a, b], gap: 48 * Trip.h) == a.captureDate, "gap equal to threshold stays in cluster")
    }

    @Test("T25 [R15] smart cluster selects the recent burst")
    func smart() {
        #expect(sel(.smartCluster) == ["t1", "t2", "t3", "t4"])
        #expect(sel(.smartCluster, gap: 24 * Trip.h) == ["t4"])
    }

    @Test("T26 [R14] since last import is strictly newer; nil falls back to smart cluster")
    func sinceLast() {
        #expect(sel(.sinceLastImport, last: Trip.t2.captureDate) == ["t3", "t4"])
        #expect(sel(.sinceLastImport, last: nil) == sel(.smartCluster))
        #expect(sel(.sinceLastImport, last: Fx.date("2027-01-01 00:00:00")).isEmpty)
    }

    @Test("T27 [R16] date range is inclusive; nil range selects nothing")
    func dateRange() {
        let r = Fx.date("2026-11-15 00:00:00")...Fx.date("2026-11-17 23:59:59")
        #expect(sel(.dateRange, range: r) == ["t2", "t3"])
        #expect(sel(.dateRange, range: Trip.t2.captureDate...Trip.t3.captureDate) == ["t2", "t3"])
        #expect(sel(.dateRange, range: nil).isEmpty)
    }

    @Test("T28 [R17] all selects everything")
    func all() {
        #expect(sel(.all) == ["o1", "o2", "t1", "t2", "t3", "t4"])
    }

    @Test("T29 [R18] already-imported items are excluded in every mode")
    func excludesImported() {
        let imp: Set<String> = ["o1", "t4"]
        #expect(sel(.all, imported: imp) == ["o2", "t1", "t2", "t3"])
        #expect(sel(.smartCluster, imported: imp) == ["t1", "t2", "t3"])
        #expect(sel(.sinceLastImport, last: Trip.t2.captureDate, imported: imp) == ["t3"])
        let wide = Fx.date("2026-01-01 00:00:00")...Fx.date("2027-01-01 00:00:00")
        #expect(sel(.dateRange, range: wide, imported: imp) == ["o2", "t1", "t2", "t3"])
    }

    @Test("T30 [R18] existingKeys scans only <root>/*/Photos and <root>/*/Videos")
    func existingKeys() throws {
        let root = try Fx.tempDir()
        try Fx.file(root, "2026-11-01 A/Photos/DSC00001.ARW", bytes: 100)
        try Fx.file(root, "2026-11-01 A/Videos/C0001.MP4", bytes: 5)
        try Fx.file(root, "2026-11-02 B/Photos/sub/DEEP.ARW", bytes: 9)
        try Fx.file(root, "2026-11-02 B/Other/X.ARW", bytes: 9)
        try Fx.file(root, "loose.ARW", bytes: 9)
        #expect(DuplicateFinder.existingKeys(underDestination: root) ==
                [FileKey(name: "DSC00001.ARW", size: 100), FileKey(name: "C0001.MP4", size: 5)])
        #expect(FileKey(name: "ABC.JPG", size: 1) == FileKey(name: "abc.jpg", size: 1))
        #expect(DuplicateFinder.existingKeys(underDestination: root.appendingPathComponent("missing")).isEmpty)
    }

    @Test("T31 [R18] alreadyImportedIDs matches by case-insensitive name and size")
    func importedIDs() {
        let existing: Set<FileKey> = [FileKey(name: "dsc00001.arw", size: 100)]
        let same = Fx.item("DCIM/100MSDCF/DSC00001.ARW", .photo, "2026-11-17 10:00:00", size: 100)
        let otherSize = Fx.item("DCIM/101MSDCF/DSC00001.ARW", .photo, "2026-11-17 10:00:00", size: 101)
        let otherName = Fx.item("DCIM/100MSDCF/DSC00002.ARW", .photo, "2026-11-17 10:00:00", size: 100)
        #expect(DuplicateFinder.alreadyImportedIDs([same, otherSize, otherName], existing: existing) == [same.id])
    }

    @Test("T32 [R19] summary counts, bytes and inclusive day span")
    func summary() {
        let s = Selector.summarize([Trip.t1, Trip.t2, Trip.t3, Trip.t4], calendar: Fx.utcCal)
        #expect(s.photos == 3)
        #expect(s.videos == 1)
        #expect(s.bytes == 1305)
        #expect(s.first == Trip.t1.captureDate)
        #expect(s.last == Trip.t4.captureDate)
        #expect(s.dayCount == 6)

        let night = Selector.summarize([Fx.item("a", .photo, "2026-11-14 23:00:00"),
                                        Fx.item("b", .photo, "2026-11-15 01:00:00")], calendar: Fx.utcCal)
        #expect(night.dayCount == 2)

        let empty = Selector.summarize([], calendar: Fx.utcCal)
        #expect(empty.photos == 0 && empty.videos == 0 && empty.bytes == 0 && empty.dayCount == 0)
        #expect(empty.first == nil && empty.last == nil)
    }

    @Test("T33 [R20] groups are newest day first with items ascending")
    func groups() {
        let t1b = Fx.item("t1b", .photo, "2026-11-14 20:00:00")
        let g = Selector.groupByDay([Trip.t4, t1b, Trip.t2, Trip.t1, Trip.t3], calendar: Fx.utcCal)
        #expect(g.map(\.day) == [Fx.date("2026-11-19 00:00:00"), Fx.date("2026-11-17 00:00:00"),
                                 Fx.date("2026-11-15 00:00:00"), Fx.date("2026-11-14 00:00:00")])
        #expect(g.last?.items.map(\.id) == ["t1", "t1b"])
    }
}
