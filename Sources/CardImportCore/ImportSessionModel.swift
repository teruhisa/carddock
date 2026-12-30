import Foundation
import Observation

public enum ImportBlock: Equatable, Sendable {
    case nothingSelected, noDestination, missingEventName, insufficientSpace(shortBy: Int64),
         insufficientBackupSpace(shortBy: Int64)
}

public struct TimeAnchor: Equatable, Sendable {
    public let cameraItemID: String
    public let cameraDate: Date
    public let phoneDate: Date
    public init(cameraItemID: String, cameraDate: Date, phoneDate: Date) {
        self.cameraItemID = cameraItemID
        self.cameraDate = cameraDate
        self.phoneDate = phoneDate
    }
}

@MainActor @Observable public final class ImportSessionModel {
    public let card: MountedCard
    public let items: [MediaItem]
    public private(set) var alreadyImported: Set<String>

    @ObservationIgnored private let lastImport: Date?
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored public let cameraReadTimeZone: TimeZone
    @ObservationIgnored private let availableBytes: (URL) -> Int64?
    @ObservationIgnored private let listFolders: (URL) -> [EventFolder]
    @ObservationIgnored private let now: Date

    public var mode: SelectionMode {
        didSet {
            if mode == .dateRange && dateRange == nil {
                dateRange = defaultDateRange()   // reapplies via its own observer
            } else {
                reapply()
            }
        }
    }
    public var gapHours: Double { didSet { reapply() } }
    public var dateRange: ClosedRange<Date>? { didSet { reapply() } }
    public var filter: MediaFilter = .all
    public private(set) var selectedIDs: Set<String> = []

    public var eventName: String
    public var destination: URL? {
        didSet {
            reloadExistingFolders()
            target = .newEvent
        }
    }
    public var secondaryDestination: URL?
    public var folderLayout: FolderLayoutPreset
    public var targetTimeZone: TimeZone
    public private(set) var photoOffset: TimeInterval = 0
    public var shiftVideoTimestamps: Bool
    public private(set) var anchor: TimeAnchor?
    public private(set) var anchorLocalPhotoURL: URL?
    public var deleteAfterImport: Bool = false
    public var ejectWhenDone: Bool

    /// Rev 3 (R50): dated event folders already in `destination`, newest first.
    public private(set) var existingFolders: [EventFolder] = []
    public var suggestedExisting: EventFolder? { EventFolders.mostRecent(existingFolders, now: now) }
    public var target: EventTarget = .newEvent

    public init(card: MountedCard, items: [MediaItem], record: CardRecord?, preferences: Preferences,
                alreadyImported: Set<String>, now: Date = Date(), calendar: Calendar = .current,
                macTimeZone: TimeZone = .current, cameraReadTimeZone: TimeZone = .current,
                availableBytes: @escaping (URL) -> Int64?,
                listFolders: @escaping (URL) -> [EventFolder] = { EventFolders.list(under: $0) }) {
        self.card = card
        self.items = items.sortedByCapture()
        self.alreadyImported = alreadyImported
        self.lastImport = record?.lastImportedCaptureDate
        self.calendar = calendar
        self.cameraReadTimeZone = cameraReadTimeZone
        self.availableBytes = availableBytes
        self.listFolders = listFolders
        self.now = now
        self.mode = record?.lastMode ?? (record?.lastImportedCaptureDate != nil ? .sinceLastImport : .smartCluster)
        self.gapHours = preferences.clusterGapHours
        self.dateRange = nil
        self.eventName = CardLedger.prefillEventName(record, now: now)
        self.destination = preferences.destinationPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        self.secondaryDestination = preferences.secondaryDestinationPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        self.folderLayout = preferences.folderLayout
        self.targetTimeZone = macTimeZone
        self.shiftVideoTimestamps = preferences.shiftVideoTimestamps
        self.ejectWhenDone = preferences.ejectWhenDone
        if mode == .dateRange { dateRange = defaultDateRange() }
        reapply()
        reloadExistingFolders()
    }

    public func reloadExistingFolders() {
        existingFolders = destination.map(listFolders) ?? []
        if case let .existing(name) = target,
           !existingFolders.contains(where: { $0.name == name }) {
            target = .newEvent
        }
    }

    public func updateAlreadyImported(_ newImported: Set<String>) {
        alreadyImported = newImported
        reapply()
    }

    /// The existing folder name when `target` is `.existing`, else nil.
    public var existingFolderName: String? {
        if case let .existing(name) = target { return name }
        return nil
    }

    // MARK: Selection

    private var gap: TimeInterval { gapHours * 3600 }

    private func reapply() {
        selectedIDs = Selector.select(items, mode: mode, lastImport: lastImport, gap: gap,
                                      range: dateRange, alreadyImported: alreadyImported)
    }

    private func defaultDateRange() -> ClosedRange<Date>? {
        guard let start = Selector.clusterStart(of: items, gap: gap),
              let newest = items.map(\.captureDate).max() else { return nil }
        let from = calendar.startOfDay(for: start)
        let nextDay = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: newest)) ?? newest
        let to = nextDay.addingTimeInterval(-1)
        return from...max(from, to)
    }

    public func toggle(_ id: String) {
        if selectedIDs.contains(id) { selectedIDs.remove(id) } else { selectedIDs.insert(id) }
    }

    public func toggleDay(_ day: Date) {
        let start = calendar.startOfDay(for: day)
        let ids = Set(items.filter { calendar.startOfDay(for: $0.captureDate) == start }.map(\.id))
        guard !ids.isEmpty else { return }
        if ids.isSubset(of: selectedIDs) { selectedIDs.subtract(ids) } else { selectedIDs.formUnion(ids) }
    }

    private func matches(_ item: MediaItem) -> Bool {
        switch filter {
        case .all: return true
        case .photos: return item.kind == .photo
        case .videos: return item.kind == .video
        }
    }

    public var importItems: [MediaItem] { items.filter { selectedIDs.contains($0.id) && matches($0) } }
    public var summary: SelectionSummary { Selector.summarize(importItems, calendar: calendar) }
    public var dayGroups: [DayGroup] { Selector.groupByDay(items, calendar: calendar) }

    // MARK: Time

    public var suggestedOffset: TimeInterval? {
        guard let photo = importItems.first(where: { $0.kind == .photo && $0.cameraUTCOffsetSeconds != nil }) else { return nil }
        return TimeOffsetAdvisor.suggestedOffset(cameraUTCOffsetSeconds: photo.cameraUTCOffsetSeconds,
                                                 targetTimeZone: targetTimeZone, at: photo.captureDate)
    }

    public func setAnchor(cameraItemID: String, phoneDate: Date, localPhotoURL: URL? = nil) {
        guard let item = items.first(where: { $0.id == cameraItemID }) else { return }
        anchor = TimeAnchor(cameraItemID: cameraItemID, cameraDate: item.captureDate, phoneDate: phoneDate)
        anchorLocalPhotoURL = localPhotoURL
        photoOffset = TimeOffsetAdvisor.offset(phoneDate: phoneDate, cameraDate: item.captureDate,
                                               targetTimeZone: targetTimeZone, cameraReadTimeZone: cameraReadTimeZone)
    }

    public func setManualOffset(_ offset: TimeInterval) {
        photoOffset = offset
        anchor = nil
        anchorLocalPhotoURL = nil
    }

    // MARK: Destination and validation

    public var destinationAvailableBytes: Int64? { destination.flatMap(availableBytes) }

    public var secondaryDestinationAvailableBytes: Int64? {
        guard let sec = activeSecondaryDestination else { return nil }
        return availableBytes(sec)
    }

    public var activeSecondaryDestination: URL? {
        guard let sec = secondaryDestination else { return nil }
        if let dest = destination,
           sec.resolvingSymlinksInPath().standardizedFileURL.path == dest.resolvingSymlinksInPath().standardizedFileURL.path {
            return nil
        }
        return sec
    }

    public var folderPreview: String {
        if let existing = existingFolderName { return existing }
        let name = ImportPlanner.sanitize(eventName)
        let date = ImportPlanner.earliestDate(importItems, photoOffset: photoOffset, shiftVideos: shiftVideoTimestamps)
            .map { ImportPlanner.dayString($0, calendar: calendar) } ?? "YYYY-MM-DD"
        let base = date + " " + (name.isEmpty ? "Event name" : name)
        if folderLayout == .yearGrouped {
            return String(date.prefix(4)) + "/" + base
        }
        return base
    }

    public var block: ImportBlock? {
        let list = importItems
        if list.isEmpty { return .nothingSelected }
        guard let destination else { return .noDestination }
        if existingFolderName == nil, ImportPlanner.sanitize(eventName).isEmpty { return .missingEventName }
        let required = ImportPlanner.requiredBytes(list)
        let primaryFree = availableBytes(destination)
        if let primaryFree,
           case let .insufficient(short) = SpaceChecker.check(required: required, available: primaryFree) {
            return .insufficientSpace(shortBy: short)
        }
        if let sec = activeSecondaryDestination,
           let secFree = availableBytes(sec) {
            if case let .insufficient(short) = SpaceChecker.check(required: required, available: secFree) {
                return .insufficientBackupSpace(shortBy: short)
            }
            if let primaryFree,
               SpaceChecker.sharesVolume(destination, sec),
               abs(primaryFree - secFree) <= (1 << 20),
               case let .insufficient(short) = SpaceChecker.check(required: required * 2, available: min(primaryFree, secFree)) {
                return .insufficientBackupSpace(shortBy: short)
            }
        }
        return nil
    }

    public var canImport: Bool { block == nil }

    public func makeRequest() throws -> ImportRequest {
        switch block {
        case .nothingSelected?: throw ImportError.nothingSelected
        case .noDestination?: throw ImportError.noDestination
        case .missingEventName?: throw ImportError.emptyEventName
        case let .insufficientSpace(short)?: throw ImportError.insufficientSpace(shortBy: short)
        case let .insufficientBackupSpace(short)?: throw ImportError.insufficientBackupSpace(shortBy: short)
        case nil: break
        }
        let list = importItems
        let utcReference = list.first(where: { $0.kind == .photo }) ?? list.first
        let utc: Int? = (photoOffset != 0) ? utcReference.map { targetTimeZone.secondsFromGMT(for: $0.captureDate) } : nil
        let existing = existingFolderName
        return ImportRequest(items: list, destinationRoot: destination!,
                             secondaryDestinationRoot: activeSecondaryDestination,
                             eventName: existing ?? eventName,
                             photoOffset: photoOffset, shiftVideoTimestamps: shiftVideoTimestamps,
                             newUTCOffsetSeconds: utc,
                             deleteAfterImport: deleteAfterImport, folderLayout: folderLayout,
                             calendar: calendar, existingFolderName: existing)
    }
}
