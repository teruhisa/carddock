import Testing
import Foundation
@testable import CardImportCore

private struct MockUpdateHTTP: HTTPClient {
    let statusCode: Int
    let body: Data
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let resp = HTTPURLResponse(url: request.url!, statusCode: statusCode, httpVersion: nil, headerFields: nil)!
        return (body, resp)
    }
}

struct UpdateCheckerTests {
    @Test("AppVersion parses 2-part, 3-part, v-prefixed, and pre-release strings and compares accurately")
    func versionParsingAndComparison() {
        #expect(AppVersion("1.0") == AppVersion("1.0.0"))
        #expect(AppVersion("v1.0.0") == AppVersion(major: 1, minor: 0, patch: 0))
        #expect(AppVersion("V2.3.4+build9") == AppVersion(major: 2, minor: 3, patch: 4))
        #expect(AppVersion("invalid") == nil)
        #expect(AppVersion("1") == nil)
        #expect(AppVersion("1.2.3-") == nil)

        #expect(AppVersion("1.0.1")! > AppVersion("1.0")!)
        #expect(AppVersion("1.10.0")! > AppVersion("1.2.9")!)
        #expect(AppVersion("2.0.0")! > AppVersion("1.99.99")!)
        #expect(AppVersion("1.1.0-beta.1")! < AppVersion("1.1.0")!)
        #expect(AppVersion("1.1.0-beta.2")! < AppVersion("1.1.0-beta.10")!)
    }

    @Test("UpdateChecker detects newer stable release with DMG and SHA256SUMS assets")
    func detectsUpdateAvailable() async throws {
        let payload = """
        {
          "tag_name": "v1.2.0",
          "html_url": "https://github.com/teruhisa/carddock/releases/tag/v1.2.0",
          "draft": false,
          "prerelease": false,
          "body": "Added faster RAW thumbnails.",
          "assets": [
            {
              "name": "CardDock-1.2.0-macos.dmg",
              "browser_download_url": "https://github.com/teruhisa/carddock/releases/download/v1.2.0/CardDock-1.2.0-macos.dmg"
            },
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://github.com/teruhisa/carddock/releases/download/v1.2.0/SHA256SUMS.txt"
            }
          ]
        }
        """
        let checker = UpdateChecker(http: MockUpdateHTTP(statusCode: 200, body: Data(payload.utf8)))
        let outcome = try await checker.check(currentVersion: AppVersion("1.0")!)

        guard case .updateAvailable(let info) = outcome else {
            Issue.record("Expected updateAvailable, got \(outcome)")
            return
        }
        #expect(info.version == AppVersion("1.2.0"))
        #expect(info.tagName == "v1.2.0")
        #expect(info.dmgDownloadURL?.lastPathComponent == "CardDock-1.2.0-macos.dmg")
        #expect(info.checksumsURL?.lastPathComponent == "SHA256SUMS.txt")
        #expect(info.releaseNotes == "Added faster RAW thumbnails.")

        // Same version (1.2 == 1.2.0) reports upToDate.
        let same = try await checker.check(currentVersion: AppVersion("1.2")!)
        #expect(same == .upToDate(latest: AppVersion("1.2.0")!))
    }

    @Test("UpdateChecker ignores drafts/prereleases and handles 404 or server errors")
    func handlesNonStableAndErrors() async {
        let prePayload = """
        {
          "tag_name": "v2.0.0-rc.1",
          "html_url": "https://github.com/teruhisa/carddock/releases/tag/v2.0.0-rc.1",
          "draft": false,
          "prerelease": true,
          "assets": []
        }
        """
        let preChecker = UpdateChecker(http: MockUpdateHTTP(statusCode: 200, body: Data(prePayload.utf8)))
        await #expect(throws: UpdateCheckError.noStableRelease) {
            _ = try await preChecker.check(currentVersion: AppVersion("1.0.0")!)
        }

        let notFound = UpdateChecker(http: MockUpdateHTTP(statusCode: 404, body: Data()))
        await #expect(throws: UpdateCheckError.noStableRelease) {
            _ = try await notFound.check(currentVersion: AppVersion("1.0.0")!)
        }

        let rateLimited = UpdateChecker(http: MockUpdateHTTP(statusCode: 403, body: Data()))
        await #expect(throws: UpdateCheckError.http(403)) {
            _ = try await rateLimited.check(currentVersion: AppVersion("1.0.0")!)
        }
    }

    @Test("Auto-check respects 24-hour throttle window")
    func autoCheckThrottle() {
        let now = Fx.date("2026-12-28 12:00:00")
        #expect(UpdateChecker.shouldAutoCheck(lastCheck: nil, now: now) == true)
        #expect(UpdateChecker.shouldAutoCheck(lastCheck: now.addingTimeInterval(-12 * 3600), now: now) == false)
        #expect(UpdateChecker.shouldAutoCheck(lastCheck: now.addingTimeInterval(-25 * 3600), now: now) == true)
    }

    @Test("SHA256SUMS parser and local file verifier validate downloaded DMG integrity")
    func checksumParsingAndVerification() throws {
        let dir = try Fx.tempDir()
        let dmg = try Fx.file(dir, "CardDock-1.2.0-macos.dmg", bytes: 2048, fill: 0x5A)
        let actualHash = try Fx.sha256(dmg)

        let sumsText = """
        \(actualHash)  CardDock-1.2.0-macos.dmg
        0000000000000000000000000000000000000000000000000000000000000000  other.zip
        """
        let parsed = UpdateChecker.expectedSHA256(forFileName: "CardDock-1.2.0-macos.dmg", inChecksumsText: sumsText)
        #expect(parsed == actualHash)
        #expect(UpdateChecker.expectedSHA256(forFileName: "missing.dmg", inChecksumsText: sumsText) == nil)
        #expect(try UpdateChecker.verifyFile(dmg, expectedSHA256: actualHash) == true)
        #expect(try UpdateChecker.verifyFile(dmg, expectedSHA256: String(repeating: "0", count: 64)) == false)
    }
}
