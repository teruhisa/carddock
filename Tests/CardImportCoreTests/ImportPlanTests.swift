import Testing
import Foundation
@testable import CardImportCore

struct ImportPlanTests {
    @Test("T34 [R25] event names are sanitized for use as folder names")
    func sanitize() {
        #expect(ImportPlanner.sanitize("  Kyoto / Day:3  ") == "Kyoto - Day-3")
        #expect(ImportPlanner.sanitize("Hokkaido   Trip") == "Hokkaido Trip")
        #expect(ImportPlanner.sanitize("a\tb") == "a b")
        #expect(ImportPlanner.sanitize("..hidden") == "hidden")
        #expect(ImportPlanner.sanitize("   ") == "")
    }

    @Test("T35 [R26] folder date is the earliest capture, photo offset applied to photos only")
    func folderName() throws {
        let p = Fx.item("p", .photo, "2026-11-17 22:00:00")
        let v = Fx.item("v", .video, "2026-11-18 03:00:00")
        #expect(try ImportPlanner.folderName(eventName: "Hokkaido Trip", items: [p, v], photoOffset: 0, calendar: Fx.utcCal)
                == "2026-11-17 Hokkaido Trip")
        #expect(try ImportPlanner.folderName(eventName: "Hokkaido Trip", items: [p, v], photoOffset: 17 * 3600, calendar: Fx.utcCal)
                == "2026-11-18 Hokkaido Trip")
        #expect(try ImportPlanner.folderName(eventName: "Trip", items: [p, v], photoOffset: -24 * 3600, calendar: Fx.utcCal)
                == "2026-11-16 Trip")
        var tokyo = Calendar(identifier: .gregorian); tokyo.timeZone = Fx.tokyo
        #expect(try ImportPlanner.folderName(eventName: "Trip", items: [p, v], photoOffset: 0, calendar: tokyo)
                == "2026-11-18 Trip")
        #expect(try ImportPlanner.folderName(eventName: " Kyoto / Day:3 ", items: [p], photoOffset: 0, calendar: Fx.utcCal)
                == "2026-11-17 Kyoto - Day-3")
    }

    @Test("T36 [R26] folder name errors")
    func folderNameErrors() {
        let p = Fx.item("p", .photo, "2026-11-17 22:00:00")
        #expect(throws: ImportError.emptyEventName) {
            try ImportPlanner.folderName(eventName: "  ", items: [p], photoOffset: 0, calendar: Fx.utcCal)
        }
        #expect(throws: ImportError.nothingSelected) {
            try ImportPlanner.folderName(eventName: "Trip", items: [], photoOffset: 0, calendar: Fx.utcCal)
        }
    }

    @Test("T37 [R27] subfolders and required bytes")
    func subfoldersAndBytes() {
        #expect(ImportPlanner.subfolder(for: .photo) == "Photos")
        #expect(ImportPlanner.subfolder(for: .video) == "Videos")
        #expect(ImportPlanner.requiredBytes([Trip.t3, Trip.t1]) == 1105)
        #expect(ImportPlanner.requiredBytes([]) == 0)
    }

    @Test("T38 [R28] unique destination never reuses an existing name")
    func uniqueDestination() throws {
        let d = try Fx.tempDir()
        let a = d.appendingPathComponent("a.jpg")
        #expect(ImportPlanner.uniqueDestination(for: a) == a)
        try Fx.file(d, "a.jpg")
        #expect(ImportPlanner.uniqueDestination(for: a).lastPathComponent == "a (1).jpg")
        try Fx.file(d, "a (1).jpg")
        #expect(ImportPlanner.uniqueDestination(for: a).lastPathComponent == "a (2).jpg")
    }

    @Test("T39 [R40] space check includes a 2% margin, rounded up")
    func spaceCheck() {
        #expect(SpaceChecker.margin == 0.02)
        #expect(SpaceChecker.check(required: 1000, available: 1020) == .ok)
        #expect(SpaceChecker.check(required: 1000, available: 1019) == .insufficient(shortBy: 1))
        #expect(SpaceChecker.check(required: 101, available: 100) == .insufficient(shortBy: 4))
        #expect(SpaceChecker.check(required: 0, available: 0) == .ok)
    }

    @Test("T40 [R40] available bytes are read from the volume")
    func availableBytes() throws {
        #expect(try SpaceChecker.availableBytes(at: try Fx.tempDir()) > 0)
    }
}
