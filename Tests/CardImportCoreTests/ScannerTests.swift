import Testing
import Foundation
import UniformTypeIdentifiers
@testable import CardImportCore

struct ScannerTests {
    @Test("T16 [R5] brand detection from folder layout",
          arguments: [
            ("PRIVATE/M4ROOT/CLIP/C0001.MP4", CameraBrand.sony),
            ("DCIM/100MSDCF/DSC00001.ARW", .sony),
            ("dcim/101msdcf/DSC00002.ARW", .sony),
            ("DCIM/DJI_001/DJI_0001.MP4", .dji),
            ("DCIM/100MEDIA/DJI_0001.JPG", .dji),
            ("DCIM/100GOPRO/GX010001.MP4", .gopro),
            ("DCIM/Camera01/VID_20261117.insv", .insta360),
            ("DCIM/100CANON/IMG_0001.CR3", .canon),
            ("DCIM/100NIKON/DSC_0001.NEF", .nikon),
            ("DCIM/100_FUJI/DSCF0001.RAF", .fujifilm),
            ("DCIM/100PHOTO/IMG_0001.JPG", .generic),
          ])
    func detectsBrand(_ c: (String, CameraBrand)) throws {
        let v = try Fx.tempDir()
        try Fx.file(v, c.0)
        #expect(CardScanner().detectBrand(volumeRoot: v) == c.1)
    }

    @Test("T17 [R5] a volume without camera folders is not a card")
    func nonCamera() throws {
        let v = try Fx.tempDir()
        try Fx.file(v, "Documents/notes.txt")
        try Fx.file(v, "Movies/clip.mp4")
        #expect(CardScanner().detectBrand(volumeRoot: v) == nil)
    }

    @Test("T18 [R9] media classification and sidecar extensions")
    func classification() {
        for e in ["jpg", "JPEG", "arw", "DNG", "heic", "heif", "hif", "cr2", "CR3", "nef", "nrw", "raf", "orf", "rw2", "insp", "gpr"] {
            #expect(MediaClassifier.kind(forExtension: e) == .photo, "\(e)")
        }
        for e in ["mp4", "MOV", "mts", "m2ts", "insv", "avi"] {
            #expect(MediaClassifier.kind(forExtension: e) == .video, "\(e)")
        }
        for e in ["xml", "srt", "lrf", "thm", "txt", "", "png"] {
            #expect(MediaClassifier.kind(forExtension: e) == nil, "\(e)")
        }
        for e in ["xml", "SRT", "thm"] {
            #expect(MediaClassifier.isSidecarExtension(e, includeProxies: false))
            #expect(MediaClassifier.isSidecarExtension(e, includeProxies: true))
        }
        for e in ["lrf", "LRV"] {
            #expect(!MediaClassifier.isSidecarExtension(e, includeProxies: false))
            #expect(MediaClassifier.isSidecarExtension(e, includeProxies: true))
        }
        #expect(!MediaClassifier.isSidecarExtension("txt", includeProxies: true))
    }

    /// Mixed Sony + DJI card used by T19–T21.
    private func mixedCard() throws -> URL {
        let v = try Fx.tempDir()
        try Fx.file(v, "DCIM/100MSDCF/DSC00001.ARW", bytes: 40, mtime: Fx.date("2026-11-17 10:00:00"))
        try Fx.file(v, "DCIM/100MSDCF/.DS_Store")
        try Fx.file(v, "DCIM/100MSDCF/._DSC00001.ARW")
        try Fx.file(v, "DCIM/100MSDCF/readme.txt")
        try Fx.file(v, "PRIVATE/M4ROOT/CLIP/C0001.MP4", bytes: 50, mtime: Fx.date("2026-11-17 11:00:00"))
        try Fx.file(v, "PRIVATE/M4ROOT/CLIP/C0001M01.XML", bytes: 10)
        try Fx.file(v, "PRIVATE/M4ROOT/SUB/C0001S03.MP4", mtime: Fx.date("2026-11-17 12:00:00"))
        try Fx.file(v, "PRIVATE/M4ROOT/THMBNL/C0001T01.JPG")
        try Fx.file(v, "DCIM/DJI_001/DJI_0001.MP4", bytes: 60, mtime: Fx.date("2026-11-17 09:00:00"))
        try Fx.file(v, "DCIM/DJI_001/DJI_0001.SRT", bytes: 7)
        try Fx.file(v, "DCIM/DJI_001/DJI_0001.LRF", bytes: 30)
        return v
    }

    @Test("T19 [R10] scan roots, hidden files, SUB skipped, ordering and ids")
    func scanRoots() throws {
        let v = try mixedCard()
        let items = try CardScanner(metadata: FixedReader(map: [:])).scan(volumeRoot: v)
        #expect(items.map(\.id) == ["DCIM/DJI_001/DJI_0001.MP4",
                                    "DCIM/100MSDCF/DSC00001.ARW",
                                    "PRIVATE/M4ROOT/CLIP/C0001.MP4"])
        #expect(items.map(\.kind) == [.video, .photo, .video])
        #expect(items.map(\.size) == [60, 40, 50])
        #expect(items[1].captureDate == Fx.date("2026-11-17 10:00:00"))
    }

    @Test("T20 [R11] sidecars attach to their item; proxies only when enabled")
    func sidecars() throws {
        let v = try mixedCard()
        let plain = try CardScanner(metadata: FixedReader(map: [:])).scan(volumeRoot: v)
        let sony = try #require(plain.first { $0.id.hasSuffix("C0001.MP4") })
        #expect(sony.sidecars.map(\.url.lastPathComponent) == ["C0001M01.XML"])
        #expect(sony.sidecars.first?.size == 10)
        #expect(sony.totalBytes == 60)
        let dji = try #require(plain.first { $0.id.hasSuffix("DJI_0001.MP4") })
        #expect(dji.sidecars.map(\.url.lastPathComponent) == ["DJI_0001.SRT"])

        let proxies = try CardScanner(metadata: FixedReader(map: [:]), includeProxies: true).scan(volumeRoot: v)
        let dji2 = try #require(proxies.first { $0.id.hasSuffix("DJI_0001.MP4") })
        #expect(Set(dji2.sidecars.map(\.url.lastPathComponent)) == ["DJI_0001.SRT", "DJI_0001.LRF"])
        #expect(dji2.totalBytes == 97)
        #expect(proxies.count == 3)
    }

    @Test("T21 [R12] reader result wins; modification date is the fallback")
    func readerAndFallback() throws {
        let v = try mixedCard()
        let photoInfo = CaptureInfo(date: Fx.date("2026-11-01 08:00:00"), utcOffsetSeconds: -28800)
        let videoInfo = CaptureInfo(date: Fx.date("2026-11-02 08:00:00"), utcOffsetSeconds: nil)
        let items = try CardScanner(metadata: FixedReader(map: ["DSC00001.ARW": photoInfo, "C0001.MP4": videoInfo]))
            .scan(volumeRoot: v)
        #expect(items.map(\.id) == ["DCIM/100MSDCF/DSC00001.ARW", "PRIVATE/M4ROOT/CLIP/C0001.MP4", "DCIM/DJI_001/DJI_0001.MP4"])
        #expect(items[0].captureDate == photoInfo.date)
        #expect(items[0].cameraUTCOffsetSeconds == -28800)
        #expect(items[1].captureDate == videoInfo.date)
        #expect(items[2].captureDate == Fx.date("2026-11-17 09:00:00"))
        #expect(items[2].cameraUTCOffsetSeconds == nil)
    }

    @Test("T22 [R12] ImageIOMetadataReader reads EXIF wall-clock time and offset")
    func imageIOReader() throws {
        let d = try Fx.tempDir()
        let withOffset = d.appendingPathComponent("A.JPG")
        try Fx.image(at: withOffset, type: .jpeg, dateTimeOriginal: "2026:11:17 13:10:00", offsetTime: "-08:00")
        let noOffset = d.appendingPathComponent("B.JPG")
        try Fx.image(at: noOffset, type: .jpeg, dateTimeOriginal: "2026:11:17 13:10:00")
        let garbage = try Fx.file(d, "C.JPG", bytes: 64, fill: 0x00)
        let video = try Fx.file(d, "D.MP4", bytes: 64)

        let utcReader = ImageIOMetadataReader(timeZone: Fx.utc)
        #expect(utcReader.captureInfo(for: withOffset, kind: .photo) ==
                CaptureInfo(date: Fx.date("2026-11-17 13:10:00"), utcOffsetSeconds: -28800))
        #expect(utcReader.captureInfo(for: noOffset, kind: .photo) ==
                CaptureInfo(date: Fx.date("2026-11-17 13:10:00"), utcOffsetSeconds: nil))
        #expect(ImageIOMetadataReader(timeZone: Fx.tokyo).captureInfo(for: withOffset, kind: .photo)?.date ==
                Fx.date("2026-11-17 13:10:00", tz: Fx.tokyo))
        #expect(utcReader.captureInfo(for: garbage, kind: .photo) == nil)
        #expect(utcReader.captureInfo(for: video, kind: .video) == nil)
    }

    @Test("T23 [R13] scanning 2,000 files takes under 3 seconds")
    func scanPerformance() throws {
        let v = try Fx.tempDir()
        let base = Fx.date("2026-11-01 00:00:00")
        for i in 0..<1500 {
            try Fx.file(v, String(format: "DCIM/100MSDCF/DSC%05d.JPG", i), bytes: 32, mtime: base.addingTimeInterval(Double(i) * 60))
        }
        for i in 0..<500 {
            try Fx.file(v, String(format: "PRIVATE/M4ROOT/CLIP/C%04d.MP4", i), bytes: 32, mtime: base.addingTimeInterval(Double(i) * 90))
        }
        let clock = ContinuousClock()
        var items: [MediaItem] = []
        let elapsed = try clock.measure { items = try CardScanner().scan(volumeRoot: v) }
        #expect(items.count == 2000)
        #expect(elapsed < .seconds(3))
    }
}
