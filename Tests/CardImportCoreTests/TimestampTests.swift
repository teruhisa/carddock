import Testing
import Foundation
import UniformTypeIdentifiers
@testable import CardImportCore

struct TimestampTests {
    private func size(_ u: URL) throws -> Int {
        (try FileManager.default.attributesOfItem(atPath: u.path)[.size] as? NSNumber)?.intValue ?? -1
    }

    @Test("T41 [R32] JPEG dates are shifted in place and offset tags rewritten")
    func jpegInPlace() throws {
        let u = try Fx.tempDir().appendingPathComponent("DSC00001.JPG")
        try Fx.image(at: u, type: .jpeg, dateTimeOriginal: "2026:11:17 13:10:00", offsetTime: "-08:00")
        let before = try size(u)
        let outcome = try TimestampWriter.shift(fileAt: u, by: 17 * 3600 + 120, newUTCOffsetSeconds: 9 * 3600)
        #expect(outcome == .patchedInPlace)
        #expect(try size(u) == before)
        let d = try Fx.exifDates(u, hint: .jpeg)
        #expect(d.original == "2026:11:18 06:12:00")
        #expect(d.digitized == "2026:11:18 06:12:00")
        #expect(d.offsetOriginal == "+09:00")
        // DateTime, DateTimeOriginal and DateTimeDigitized are all rewritten in the raw bytes
        // (ImageIO does not surface IFD0 DateTime for JPEG, so check the bytes directly).
        #expect(try Fx.occurrences(of: "2026:11:17 13:10:00", in: u) == 0)
        #expect(try Fx.occurrences(of: "2026:11:18 06:12:00", in: u) == 3)
        #expect(try Fx.occurrences(of: "-08:00", in: u) == 0)
    }

    @Test("T42 [R32] TIFF-structured RAW (.ARW) is patched; offset kept when not given")
    func tiffRaw() throws {
        let u = try Fx.tempDir().appendingPathComponent("DSC00002.ARW")
        try Fx.image(at: u, type: .tiff, dateTimeOriginal: "2026:11:17 13:10:00", offsetTime: "-08:00")
        let before = try size(u)
        #expect(try TimestampWriter.shift(fileAt: u, by: -3600, newUTCOffsetSeconds: nil) == .patchedInPlace)
        #expect(try size(u) == before)
        #expect(try Fx.exifDates(u, hint: .tiff) ==
                Fx.ExifDates(original: "2026:11:17 12:10:00", digitized: "2026:11:17 12:10:00",
                             tiffDateTime: "2026:11:17 12:10:00", offsetOriginal: "-08:00"))
        #expect(try Fx.occurrences(of: "2026:11:17 13:10:00", in: u) == 0)
        #expect(try Fx.occurrences(of: "-08:00", in: u) == 3)
    }

    @Test("T43 [R32] shifting across a year boundary")
    func yearBoundary() throws {
        let u = try Fx.tempDir().appendingPathComponent("NY.JPG")
        try Fx.image(at: u, type: .jpeg, dateTimeOriginal: "2026:01:01 00:30:00")
        _ = try TimestampWriter.shift(fileAt: u, by: -3600, newUTCOffsetSeconds: nil)
        #expect(try Fx.exifDates(u, hint: .jpeg).original == "2025:12:31 23:30:00")
    }

    @Test("T44 [R32] a JPEG without date tags throws noDateTags")
    func noDates() throws {
        let u = try Fx.tempDir().appendingPathComponent("NODATE.JPG")
        try Fx.image(at: u, type: .jpeg, dateTimeOriginal: nil)
        #expect(throws: TimeShiftError.noDateTags) {
            try TimestampWriter.shift(fileAt: u, by: 3600, newUTCOffsetSeconds: nil)
        }
    }

    @Test("T45 [R33] HEIC gets an XMP sidecar and is not modified")
    func heicSidecar() throws {
        let d = try Fx.tempDir()
        let u = d.appendingPathComponent("IMG_0001.HEIC")
        try Fx.image(at: u, type: .heic, dateTimeOriginal: "2026:11:17 13:10:00")
        let hash = try Fx.sha256(u)
        let outcome = try TimestampWriter.shift(fileAt: u, by: 17 * 3600, newUTCOffsetSeconds: 9 * 3600)
        let xmp = d.appendingPathComponent("IMG_0001.xmp")
        #expect(outcome == .wroteXMPSidecar(xmp))
        #expect(try Fx.sha256(u) == hash)
        let text = try String(contentsOf: xmp, encoding: .utf8)
        #expect(text.contains("exif:DateTimeOriginal"))
        #expect(text.contains("xmp:CreateDate"))
        #expect(text.contains("2026-11-18T06:10:00+09:00"))

        let u2 = d.appendingPathComponent("IMG_0002.HEIC")
        try Fx.image(at: u2, type: .heic, dateTimeOriginal: "2026:11:17 13:10:00")
        _ = try TimestampWriter.shift(fileAt: u2, by: 17 * 3600, newUTCOffsetSeconds: nil)
        let text2 = try String(contentsOf: d.appendingPathComponent("IMG_0002.xmp"), encoding: .utf8)
        #expect(text2.contains("2026-11-18T06:10:00"))
        #expect(!text2.contains("2026-11-18T06:10:00+"))
        #expect(!text2.contains("2026-11-18T06:10:00-"))
    }

    @Test("T46 [R33] an existing XMP sidecar is never overwritten")
    func sidecarExists() throws {
        let d = try Fx.tempDir()
        let u = d.appendingPathComponent("IMG_0003.HEIC")
        try Fx.image(at: u, type: .heic, dateTimeOriginal: "2026:11:17 13:10:00")
        let xmp = try Fx.file(d, "IMG_0003.xmp", bytes: 3)
        #expect(throws: TimeShiftError.sidecarExists) {
            try TimestampWriter.shift(fileAt: u, by: 3600, newUTCOffsetSeconds: nil)
        }
        #expect(try Data(contentsOf: xmp) == Data(repeating: 0xAB, count: 3))
    }

    @Test("T47 [R33] unreadable files throw unreadable")
    func unreadable() throws {
        let u = try Fx.file(try Fx.tempDir(), "BAD.JPG", bytes: 256, fill: 0x00)
        #expect(throws: TimeShiftError.unreadable) {
            try TimestampWriter.shift(fileAt: u, by: 3600, newUTCOffsetSeconds: nil)
        }
    }

    @Test("T48 [R29] suggested offset from camera offset versus target time zone")
    func suggestion() {
        let nov = Fx.date("2026-11-17 12:00:00")
        let jul = Fx.date("2026-07-01 12:00:00")
        #expect(TimeOffsetAdvisor.suggestedOffset(cameraUTCOffsetSeconds: -28800, targetTimeZone: Fx.tokyo, at: nov) == 61200)
        #expect(TimeOffsetAdvisor.suggestedOffset(cameraUTCOffsetSeconds: nil, targetTimeZone: Fx.tokyo, at: nov) == nil)
        #expect(TimeOffsetAdvisor.suggestedOffset(cameraUTCOffsetSeconds: 32400, targetTimeZone: Fx.tokyo, at: nov) == nil)
        #expect(TimeOffsetAdvisor.suggestedOffset(cameraUTCOffsetSeconds: -28800, targetTimeZone: Fx.losAngeles, at: jul) == 3600)
        #expect(TimeOffsetAdvisor.suggestedOffset(cameraUTCOffsetSeconds: -28800, targetTimeZone: Fx.losAngeles, at: nov) == nil)
    }

    @Test("T49 [R30] phone anchor offset, independent of the camera read zone, rounded to the minute")
    func anchorOffset() {
        let phone = Fx.date("2026-11-17 21:12:20")        // absolute; 06:12:20 next day in Tokyo
        let camUTC = Fx.date("2026-11-17 13:10:00")       // wall clock 13:10 read as UTC
        let camTokyo = Fx.date("2026-11-17 13:10:00", tz: Fx.tokyo)
        #expect(TimeOffsetAdvisor.offset(phoneDate: phone, cameraDate: camUTC, targetTimeZone: Fx.tokyo, cameraReadTimeZone: Fx.utc) == 61320)
        #expect(TimeOffsetAdvisor.offset(phoneDate: phone, cameraDate: camTokyo, targetTimeZone: Fx.tokyo, cameraReadTimeZone: Fx.tokyo) == 61320)
        let phoneLater = Fx.date("2026-11-17 21:12:40")
        #expect(TimeOffsetAdvisor.offset(phoneDate: phoneLater, cameraDate: camUTC, targetTimeZone: Fx.tokyo, cameraReadTimeZone: Fx.utc) == 61380)
    }

    @Test("T50 [R31] offset formatting")
    func format() {
        #expect(TimeOffsetAdvisor.format(61320) == "+17:02")
        #expect(TimeOffsetAdvisor.format(-28800) == "-08:00")
        #expect(TimeOffsetAdvisor.format(0) == "+00:00")
        #expect(TimeOffsetAdvisor.format(-5400) == "-01:30")
    }
}
