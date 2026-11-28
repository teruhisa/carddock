import Testing
import Foundation
import UniformTypeIdentifiers
@testable import CardImportCore

/// A small Sony card: two JPEGs shot 13:10 and 13:20 UTC (camera offset -08:00) and one clip at 15:00 with an XML sidecar.
struct EngineFixture {
    let card: URL
    let dest: URL
    let items: [MediaItem]

    static func make() throws -> EngineFixture {
        let card = try Fx.tempDir()
        try Fx.image(at: card.appendingPathComponent("DCIM/100MSDCF/DSC00001.JPG"), type: .jpeg,
                     dateTimeOriginal: "2026:11:17 13:10:00", offsetTime: "-08:00")
        try Fx.image(at: card.appendingPathComponent("DCIM/100MSDCF/DSC00002.JPG"), type: .jpeg,
                     dateTimeOriginal: "2026:11:17 13:20:00", offsetTime: "-08:00")
        try Fx.file(card, "PRIVATE/M4ROOT/CLIP/C0001.MP4", bytes: 2048, fill: 0x11, mtime: Fx.date("2026-11-17 15:00:00"))
        try Fx.file(card, "PRIVATE/M4ROOT/CLIP/C0001M01.XML", bytes: 64, fill: 0x22)
        let items = try CardScanner(metadata: ImageIOMetadataReader(timeZone: Fx.utc)).scan(volumeRoot: card)
        return EngineFixture(card: card, dest: try Fx.tempDir(), items: items)
    }

    func request(name: String = "Kyoto", items: [MediaItem]? = nil, offset: TimeInterval = 0,
                 utc: Int? = nil, delete: Bool = false) -> ImportRequest {
        ImportRequest(items: items ?? self.items, destinationRoot: dest, eventName: name, photoOffset: offset,
                      newUTCOffsetSeconds: utc, deleteAfterImport: delete, calendar: Fx.utcCal)
    }

    func src(_ rel: String) -> URL { card.appendingPathComponent(rel) }
    func out(_ rel: String) -> URL { dest.appendingPathComponent("2026-11-17 Kyoto").appendingPathComponent(rel) }
}

/// Copies normally, then zeroes the copy of `target` (same size, wrong bytes).
struct CorruptingCopier: FileCopying {
    let target: String
    func copyItem(at source: URL, to destination: URL) throws {
        try FileManager.default.copyItem(at: source, to: destination)
        if source.lastPathComponent == target {
            let n = try Data(contentsOf: destination).count
            try Data(repeating: 0, count: n).write(to: destination)
        }
    }
}

final class Box<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: [T] = []
    func append(_ v: T) { lock.withLock { value.append(v) } }
    var all: [T] { lock.withLock { value } }
}

private let plenty: @Sendable (URL) throws -> Int64 = { _ in 1 << 40 }
private func p(_ u: URL) -> String { u.resolvingSymlinksInPath().path }
private func paths(_ us: [URL]) -> Set<String> { Set(us.map(p)) }

struct ImportEngineTests {
    @Test("T61 [R26 R27 R41 R46] import creates the dated event folder with Photos and Videos")
    func basicImport() async throws {
        let f = try EngineFixture.make()
        #expect(f.items.count == 3)
        let r = try await ImportEngine(availableBytes: plenty).run(f.request())
        #expect(p(r.eventFolder) == p(f.dest.appendingPathComponent("2026-11-17 Kyoto")))
        let expected = ["Photos/DSC00001.JPG": "DCIM/100MSDCF/DSC00001.JPG",
                        "Photos/DSC00002.JPG": "DCIM/100MSDCF/DSC00002.JPG",
                        "Videos/C0001.MP4": "PRIVATE/M4ROOT/CLIP/C0001.MP4",
                        "Videos/C0001M01.XML": "PRIVATE/M4ROOT/CLIP/C0001M01.XML"]
        for (out, src) in expected {
            #expect(try Fx.sha256(f.out(out)) == Fx.sha256(f.src(src)), "\(out)")
        }
        #expect(Set(try Fx.tree(f.dest).keys) == Set(expected.keys.map { "2026-11-17 Kyoto/\($0)" }))
        #expect(paths(r.copied) == Set(expected.keys.map { p(f.out($0)) }))
        #expect(Set(r.importedItemIDs) == Set(f.items.map(\.id)))
        #expect(r.photoCount == 2 && r.videoCount == 1)
        #expect(r.failed.isEmpty && r.timeShiftFailures.isEmpty && r.deletedFromCard.isEmpty)
        #expect(r.cancelled == false)
    }

    @Test("T62 [R34 R46] card files are byte-identical after an import with a time offset")
    func cardUntouched() async throws {
        let f = try EngineFixture.make()
        let before = try Fx.tree(f.card)
        _ = try await ImportEngine(availableBytes: plenty).run(f.request(offset: 17 * 3600, utc: 9 * 3600))
        #expect(try Fx.tree(f.card) == before)
    }

    @Test("T63 [R40] not enough space: nothing is created")
    func insufficientSpace() async throws {
        let f = try EngineFixture.make()
        let req = ImportPlanner.requiredBytes(f.items)
        let need = req + Int64((Double(req) * 0.02).rounded(.up))
        await #expect(throws: ImportError.insufficientSpace(shortBy: need - 10)) {
            _ = try await ImportEngine(availableBytes: { _ in 10 }).run(f.request())
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.dest.path).isEmpty)
    }

    @Test("T64 [R26] empty event name or empty selection fail before copying")
    func requestErrors() async throws {
        let f = try EngineFixture.make()
        await #expect(throws: ImportError.emptyEventName) {
            _ = try await ImportEngine(availableBytes: plenty).run(f.request(name: "   "))
        }
        await #expect(throws: ImportError.nothingSelected) {
            _ = try await ImportEngine(availableBytes: plenty).run(f.request(items: []))
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: f.dest.path).isEmpty)
    }

    @Test("T65 [R28] merging into an existing event folder never overwrites")
    func mergeNoOverwrite() async throws {
        let f = try EngineFixture.make()
        let existing = try Fx.file(f.dest, "2026-11-17 Kyoto/Photos/DSC00001.JPG", bytes: 5, fill: 0x77)
        let r = try await ImportEngine(availableBytes: plenty).run(f.request())
        #expect(try Data(contentsOf: existing) == Data(repeating: 0x77, count: 5))
        #expect(try Fx.sha256(f.out("Photos/DSC00001 (1).JPG")) == Fx.sha256(f.src("DCIM/100MSDCF/DSC00001.JPG")))
        #expect(try Fx.sha256(f.out("Photos/DSC00002.JPG")) == Fx.sha256(f.src("DCIM/100MSDCF/DSC00002.JPG")))
        #expect(r.importedItemIDs.count == 3)
    }

    @Test("T66 [R41] a copy that fails verification is reported and not counted")
    func verificationFailure() async throws {
        let f = try EngineFixture.make()
        let r = try await ImportEngine(copier: CorruptingCopier(target: "DSC00002.JPG"), availableBytes: plenty).run(f.request())
        #expect(paths(r.failed) == [p(f.src("DCIM/100MSDCF/DSC00002.JPG"))])
        #expect(!r.importedItemIDs.contains("DCIM/100MSDCF/DSC00002.JPG"))
        #expect(r.photoCount == 1 && r.videoCount == 1)

        let g = try EngineFixture.make()
        let r2 = try await ImportEngine(copier: CorruptingCopier(target: "C0001M01.XML"), availableBytes: plenty).run(g.request())
        #expect(paths(r2.failed) == [p(g.src("PRIVATE/M4ROOT/CLIP/C0001.MP4"))])
        #expect(r2.videoCount == 0 && r2.photoCount == 2)
    }

    @Test("T67 [R42] delete after import removes only verified items and their sidecars")
    func deleteVerifiedOnly() async throws {
        let f = try EngineFixture.make()
        let r = try await ImportEngine(copier: CorruptingCopier(target: "DSC00002.JPG"), availableBytes: plenty)
            .run(f.request(delete: true))
        #expect(!Fx.exists(f.src("DCIM/100MSDCF/DSC00001.JPG")))
        #expect(Fx.exists(f.src("DCIM/100MSDCF/DSC00002.JPG")))
        #expect(!Fx.exists(f.src("PRIVATE/M4ROOT/CLIP/C0001.MP4")))
        #expect(!Fx.exists(f.src("PRIVATE/M4ROOT/CLIP/C0001M01.XML")))
        #expect(Set(r.deletedFromCard.map { $0.lastPathComponent }) == ["DSC00001.JPG", "C0001.MP4", "C0001M01.XML"])
    }

    @Test("T68 [R42 R44] cancel keeps copied files and deletes nothing from the card")
    func cancel() async throws {
        let f = try EngineFixture.make()
        let before = try Fx.tree(f.card)
        let engine = ImportEngine(availableBytes: plenty)
        let r = try await engine.run(f.request(delete: true)) { prog in
            if prog.filesDone >= 1 { engine.cancel() }
        }
        #expect(r.cancelled == true)
        #expect(r.importedItemIDs.count == 1)
        #expect(r.deletedFromCard.isEmpty)
        #expect(try Fx.tree(f.card) == before)
        #expect(Fx.exists(f.out("Photos/DSC00001.JPG")))
    }

    @Test("T69 [R44] progress is reported per item and ends complete")
    func progress() async throws {
        let f = try EngineFixture.make()
        let box = Box<CopyProgress>()
        _ = try await ImportEngine(availableBytes: plenty).run(f.request()) { box.append($0) }
        let events = box.all
        #expect(events.count >= 3)
        let total = ImportPlanner.requiredBytes(f.items)
        #expect(events.last == CopyProgress(filesDone: 3, filesTotal: 3, bytesDone: total, bytesTotal: total))
        for (a, b) in zip(events, events.dropFirst()) {
            #expect(a.filesDone <= b.filesDone && a.bytesDone <= b.bytesDone)
        }
    }

    @Test("T70 [R34 R32] photo copies are time-shifted; videos are not")
    func timeShiftOnCopies() async throws {
        let f = try EngineFixture.make()
        let r = try await ImportEngine(availableBytes: plenty).run(f.request(offset: 17 * 3600, utc: 9 * 3600))
        #expect(r.timeShiftFailures.isEmpty)
        #expect(p(r.eventFolder) == p(f.dest.appendingPathComponent("2026-11-17 Kyoto")))
        let copy = try Fx.exifDates(f.out("Photos/DSC00001.JPG"), hint: .jpeg)
        #expect(copy.original == "2026:11:18 06:10:00")
        #expect(copy.offsetOriginal == "+09:00")
        #expect(try Fx.exifDates(f.src("DCIM/100MSDCF/DSC00001.JPG"), hint: .jpeg).original == "2026:11:17 13:10:00")
        #expect(try Fx.sha256(f.out("Videos/C0001.MP4")) == Fx.sha256(f.src("PRIVATE/M4ROOT/CLIP/C0001.MP4")))
    }
}
