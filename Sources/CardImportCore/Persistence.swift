import Foundation

public struct Preferences: Codable, Equatable, Sendable {
    public var destinationPath: String?
    public var secondaryDestinationPath: String?
    public var enabledBrands: Set<CameraBrand>
    public var hasCompletedOnboarding: Bool
    public var folderLayout: FolderLayoutPreset
    public var shiftVideoTimestamps: Bool
    public var clusterGapHours: Double
    public var autoOpenPanel: Bool
    public var launchAtLogin: Bool
    public var ejectWhenDone: Bool
    public var includeProxies: Bool
    public var automaticallyCheckForUpdates: Bool
    public var lastUpdateCheckAt: Date?
    public var skippedUpdateVersion: String?
    public var googleAccountEmail: String?

    public init() {
        destinationPath = nil
        secondaryDestinationPath = nil
        enabledBrands = []
        hasCompletedOnboarding = false
        folderLayout = .flatEvent
        shiftVideoTimestamps = false
        clusterGapHours = 48
        autoOpenPanel = true
        launchAtLogin = true
        ejectWhenDone = true
        includeProxies = false
        automaticallyCheckForUpdates = true
        lastUpdateCheckAt = nil
        skippedUpdateVersion = nil
        googleAccountEmail = nil
    }

    enum CodingKeys: String, CodingKey {
        case destinationPath, secondaryDestinationPath, enabledBrands, hasCompletedOnboarding,
             folderLayout, shiftVideoTimestamps, clusterGapHours, autoOpenPanel, launchAtLogin,
             ejectWhenDone, includeProxies, automaticallyCheckForUpdates, lastUpdateCheckAt,
             skippedUpdateVersion, googleAccountEmail
    }

    /// Missing keys fall back to defaults so older files keep loading cleanly.
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        destinationPath = try c.decodeIfPresent(String.self, forKey: .destinationPath)
        secondaryDestinationPath = try c.decodeIfPresent(String.self, forKey: .secondaryDestinationPath)
        let decodedBrands = try c.decodeIfPresent(Set<CameraBrand>.self, forKey: .enabledBrands)
        enabledBrands = decodedBrands ?? enabledBrands
        if let explicitOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasCompletedOnboarding) {
            hasCompletedOnboarding = explicitOnboarding
        } else {
            // Existing users upgrading from an earlier preferences.json already configured the app.
            hasCompletedOnboarding = destinationPath != nil || !(decodedBrands ?? []).isEmpty
        }
        folderLayout = try c.decodeIfPresent(FolderLayoutPreset.self, forKey: .folderLayout) ?? folderLayout
        shiftVideoTimestamps = try c.decodeIfPresent(Bool.self, forKey: .shiftVideoTimestamps) ?? shiftVideoTimestamps
        clusterGapHours = try c.decodeIfPresent(Double.self, forKey: .clusterGapHours) ?? clusterGapHours
        autoOpenPanel = try c.decodeIfPresent(Bool.self, forKey: .autoOpenPanel) ?? autoOpenPanel
        launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? launchAtLogin
        ejectWhenDone = try c.decodeIfPresent(Bool.self, forKey: .ejectWhenDone) ?? ejectWhenDone
        includeProxies = try c.decodeIfPresent(Bool.self, forKey: .includeProxies) ?? includeProxies
        automaticallyCheckForUpdates = try c.decodeIfPresent(Bool.self, forKey: .automaticallyCheckForUpdates) ?? automaticallyCheckForUpdates
        lastUpdateCheckAt = try c.decodeIfPresent(Date.self, forKey: .lastUpdateCheckAt)
        skippedUpdateVersion = try c.decodeIfPresent(String.self, forKey: .skippedUpdateVersion)
        googleAccountEmail = try c.decodeIfPresent(String.self, forKey: .googleAccountEmail)
    }
}

private func writeJSON<T: Encodable>(_ value: T, to url: URL) throws {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys]
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try enc.encode(value).write(to: url, options: .atomic)
}

public final class PreferencesStore: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()

    public init(fileURL: URL) { self.fileURL = fileURL }

    public func load() -> Preferences {
        lock.withLock {
            guard let data = try? Data(contentsOf: fileURL),
                  let p = try? JSONDecoder().decode(Preferences.self, from: data) else { return Preferences() }
            return p
        }
    }

    public func save(_ preferences: Preferences) throws {
        try lock.withLock { try writeJSON(preferences, to: fileURL) }
    }
}

public struct CardRecord: Codable, Equatable, Sendable {
    public var volumeUUID: String
    public var lastImportedCaptureDate: Date?
    public var lastMode: SelectionMode?
    public var lastEventName: String?
    public var lastImportAt: Date?
    public init(volumeUUID: String) { self.volumeUUID = volumeUUID }
}

public final class CardLedger: @unchecked Sendable {
    private let fileURL: URL
    private let lock = NSLock()
    private var records: [String: CardRecord]

    public init(fileURL: URL) {
        self.fileURL = fileURL
        if let data = try? Data(contentsOf: fileURL),
           let r = try? JSONDecoder().decode([String: CardRecord].self, from: data) {
            records = r
        } else {
            records = [:]
        }
    }

    public func record(for volumeUUID: String) -> CardRecord? {
        lock.withLock { records[volumeUUID] }
    }

    public func save(_ record: CardRecord) throws {
        try lock.withLock {
            var next = records
            next[record.volumeUUID] = record
            try writeJSON(next, to: fileURL)
            records = next
        }
    }

    public static func updated(_ record: CardRecord, after result: ImportResult, items: [MediaItem],
                               mode: SelectionMode, eventName: String, at now: Date) -> CardRecord {
        var r = record
        let ids = Set(result.importedItemIDs)
        let newest = items.filter { ids.contains($0.id) }.map(\.captureDate).max()
        switch (r.lastImportedCaptureDate, newest) {
        case let (old?, new?): r.lastImportedCaptureDate = max(old, new)
        case let (nil, new?): r.lastImportedCaptureDate = new
        default: break
        }
        r.lastMode = mode
        r.lastEventName = eventName
        r.lastImportAt = now
        return r
    }

    public static func prefillEventName(_ record: CardRecord?, now: Date) -> String {
        guard let record, let at = record.lastImportAt, let name = record.lastEventName else { return "" }
        let age = now.timeIntervalSince(at)
        return (age >= 0 && age <= 24 * 3600) ? name : ""
    }
}
