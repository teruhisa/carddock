import Foundation
import CryptoKit

/// Semantic version parser and comparator (handles `1.0`, `1.0.0`, `v1.2.3`, and pre-release tags like `1.1.0-beta.1`).
public struct AppVersion: Equatable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init(major: Int, minor: Int, patch: Int = 0, prerelease: String? = nil) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease?.isEmpty == true ? nil : prerelease
    }

    public init?(_ raw: String) {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
        guard !s.isEmpty else { return nil }

        // Strip build metadata (+...) if present.
        if let plus = s.firstIndex(of: "+") { s = String(s[..<plus]) }

        let pre: String?
        let core: String
        if let dash = s.firstIndex(of: "-") {
            core = String(s[..<dash])
            pre = String(s[s.index(after: dash)...])
            if pre?.isEmpty == true { return nil }
        } else {
            core = s
            pre = nil
        }

        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return nil }
        guard let maj = Int(parts[0]), let min = Int(parts[1]), maj >= 0, min >= 0 else { return nil }
        let pat: Int
        if parts.count == 3 {
            guard let parsed = Int(parts[2]), parsed >= 0 else { return nil }
            pat = parsed
        } else {
            pat = 0
        }
        self.init(major: maj, minor: min, patch: pat, prerelease: pre)
    }

    public var description: String {
        let base = "\(major).\(minor).\(patch)"
        if let prerelease { return "\(base)-\(prerelease)" }
        return base
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil): return false
        case (_?, nil): return true   // 1.0.0-beta < 1.0.0
        case (nil, _?): return false
        case let (a?, b?): return a.compare(b, options: .numeric) == .orderedAscending
        }
    }
}

public struct ReleaseInfo: Equatable, Sendable {
    public let version: AppVersion
    public let tagName: String
    public let releasePageURL: URL
    public let dmgDownloadURL: URL?
    public let checksumsURL: URL?
    public let releaseNotes: String?

    public init(version: AppVersion, tagName: String, releasePageURL: URL,
                dmgDownloadURL: URL? = nil, checksumsURL: URL? = nil, releaseNotes: String? = nil) {
        self.version = version
        self.tagName = tagName
        self.releasePageURL = releasePageURL
        self.dmgDownloadURL = dmgDownloadURL
        self.checksumsURL = checksumsURL
        self.releaseNotes = releaseNotes
    }
}

public enum UpdateCheckOutcome: Equatable, Sendable {
    case upToDate(latest: AppVersion)
    case updateAvailable(ReleaseInfo)
}

public enum UpdateCheckError: Error, Equatable, LocalizedError {
    case http(Int)
    case malformedResponse
    case noStableRelease
    case checksumMismatch

    public var errorDescription: String? {
        switch self {
        case .http(let code): return "Could not reach GitHub Releases (HTTP \(code))."
        case .malformedResponse: return "Received an unexpected response from GitHub Releases."
        case .noStableRelease: return "No published release was found yet."
        case .checksumMismatch: return "Downloaded update failed SHA-256 integrity verification."
        }
    }
}

/// Checks GitHub Releases for newer stable versions of CardDock and verifies downloaded DMG checksums.
public struct UpdateChecker: Sendable {
    public static let defaultRepository = "teruhisa/carddock"
    public static let defaultCheckInterval: TimeInterval = 24 * 3600

    private let repository: String
    private let http: any HTTPClient

    public init(repository: String = UpdateChecker.defaultRepository,
                http: any HTTPClient = URLSessionHTTPClient()) {
        self.repository = repository
        self.http = http
    }

    public var latestReleaseAPIURL: URL {
        URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!
    }

    public static func shouldAutoCheck(lastCheck: Date?, now: Date = Date(),
                                       interval: TimeInterval = defaultCheckInterval) -> Bool {
        guard let lastCheck else { return true }
        return now.timeIntervalSince(lastCheck) >= interval
    }

    public func check(currentVersion: AppVersion) async throws -> UpdateCheckOutcome {
        var req = URLRequest(url: latestReleaseAPIURL)
        req.httpMethod = "GET"
        req.timeoutInterval = 15
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("CardDock/\(currentVersion.description)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await http.send(req)
        if response.statusCode == 404 { throw UpdateCheckError.noStableRelease }
        guard (200..<300).contains(response.statusCode) else { throw UpdateCheckError.http(response.statusCode) }

        let release = try Self.parseRelease(data)
        if release.version > currentVersion {
            return .updateAvailable(release)
        }
        return .upToDate(latest: release.version)
    }

    public static func parseRelease(_ data: Data) throws -> ReleaseInfo {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let version = AppVersion(tag),
              let htmlStr = json["html_url"] as? String,
              let pageURL = URL(string: htmlStr) else {
            throw UpdateCheckError.malformedResponse
        }
        if (json["draft"] as? Bool) == true || (json["prerelease"] as? Bool) == true {
            throw UpdateCheckError.noStableRelease
        }

        let assets = json["assets"] as? [[String: Any]] ?? []
        var dmgURL: URL?
        var sumsURL: URL?
        for asset in assets {
            guard let name = asset["name"] as? String,
                  let dlStr = asset["browser_download_url"] as? String,
                  let dlURL = URL(string: dlStr) else { continue }
            let lower = name.lowercased()
            if lower.hasSuffix(".dmg"), dmgURL == nil {
                dmgURL = dlURL
            } else if lower == "sha256sums.txt", sumsURL == nil {
                sumsURL = dlURL
            }
        }
        let notes = (json["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReleaseInfo(version: version, tagName: tag, releasePageURL: pageURL,
                           dmgDownloadURL: dmgURL, checksumsURL: sumsURL,
                           releaseNotes: notes?.isEmpty == true ? nil : notes)
    }

    /// Parses standard `shasum -a 256` lines (`<64-hex>  <filename>`) to extract the expected hash for `fileName`.
    public static func expectedSHA256(forFileName fileName: String, inChecksumsText text: String) -> String? {
        let target = fileName.lowercased()
        for rawLine in text.split(whereSeparator: \.isNewline) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let parts = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let hash = String(parts[0]).lowercased()
            var name = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            let leaf = (name as NSString).lastPathComponent.lowercased()
            guard hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) else { continue }
            if leaf == target { return hash }
        }
        return nil
    }

    /// Computes streaming SHA-256 of a local file and compares against `expectedHex` (case-insensitive).
    public static func verifyFile(_ url: URL, expectedSHA256 expectedHex: String) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try autoreleasepool { try handle.read(upToCount: 4 << 20) }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        let actual = hasher.finalize().map { String(format: "%02x", $0) }.joined()
        return actual == expectedHex.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// Verifies a downloaded asset against a fetched `SHA256SUMS.txt` response, failing closed on
    /// non-2xx HTTP status, invalid UTF-8, missing/malformed filename entry, or hash mismatch.
    public static func verifyDownloadedAsset(at fileURL: URL, fileName: String,
                                             checksumsData: Data, statusCode: Int) throws {
        guard (200..<300).contains(statusCode) else {
            throw UpdateCheckError.http(statusCode)
        }
        guard let sumsText = String(data: checksumsData, encoding: .utf8),
              let expected = expectedSHA256(forFileName: fileName, inChecksumsText: sumsText) else {
            throw UpdateCheckError.checksumMismatch
        }
        guard try verifyFile(fileURL, expectedSHA256: expected) else {
            throw UpdateCheckError.checksumMismatch
        }
    }
}
