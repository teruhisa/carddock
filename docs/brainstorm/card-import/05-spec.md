# Card Import — Spec

Source: `03-prd.md` (approved), `04-decision.md` (keep), `mockup/index.html` (approved look and flow).
The implementer receives only this file, the test files listed below and the mockup. Everything needed is here.

## Scope

A macOS 14+ menu bar app, **Card Import**, built as a Swift package with two targets:

| Target | Kind | Contents | Tested by |
|---|---|---|---|
| `CardImportCore` | library | All logic: card detection, scanning, selection, planning, copying, verification, timestamp correction, Google Photos Picker client, persistence, view model, mount coordinator | `swift test` (this spec's tests) |
| `CardImport` | executable | Thin AppKit and SwiftUI shell: status item, popover panel, settings, OAuth web session, Keychain, notifications, eject, launch at login | Manual run plus the `Info.plist` test |

### Decisions taken for open PRD questions

The user can change these when approving the spec.

| PRD question | Decision in this spec |
|---|---|
| Q1 video timestamps | Photos only. Videos are never modified. |
| Q2 cluster presets | Single gap slider, default 48 h, range 6–168 h. No presets. |
| Q3 folder date | The earliest capture date among the imported items, after the photo offset. |
| Q4 RAW and JPEG | Both go in the single `Photos/` folder. |
| Q5 proxies | Sony `PRIVATE/M4ROOT/SUB` proxies are never copied. DJI `.LRF` and GoPro `.LRV` are copied only when `includeProxies` is on (default off). `.XML`, `.SRT` and `.THM` are always copied. |
| Q6 minimum OS | macOS 14 Sonoma. |
| Q7 other anchors | Google Photos only. |

### Refinements beyond the mockup

- **Target time zone (new control in the Adjust photo time sheet).** "Photos were taken in: [time zone]", defaulting to this Mac's zone. The user usually imports after getting home, when the Mac's zone is no longer the travel zone. Google Photos returns absolute UTC times, so the app needs to know which zone's local time to write. The suggestion, the anchor and the `OffsetTime*` tags all use this zone.
- **Google Photos Picker runs in the browser and cannot be pre-filtered.** Google's Picker API opens a Google-hosted page and has no date filter. The sheet shows the target phone time ("Look for a photo around Nov 18, 6:10 AM") and opens `pickerUri + "/autoclose"` in the default browser. The app then polls until the user finishes picking. The in-app picker grid in the mockup is replaced by this flow.
- **Video capture time is the file's modification date.** Sony, DJI and GoPro cameras write it at the end of recording. This keeps scanning fast. Photos use EXIF.

### Package layout (implementer creates all of this)

```
Package.swift
App/Info.plist
scripts/make-app.sh                 # builds .build/CardImport.app (bundle + Info.plist + ad-hoc codesign)
Sources/CardImportCore/...          # public API below, file split is the implementer's choice
Sources/CardImport/...              # app shell
Tests/CardImportCoreTests/...       # provided, do not edit
```

`Package.swift`, exactly:

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CardImport",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "CardImport", targets: ["CardImport"])],
    targets: [
        .target(name: "CardImportCore"),
        .executableTarget(name: "CardImport", dependencies: ["CardImportCore"]),
        .testTarget(name: "CardImportCoreTests", dependencies: ["CardImportCore"]),
    ],
    swiftLanguageModes: [.v5]
)
```

`App/Info.plist` must contain: `CFBundleIdentifier` = `dev.cardimport.CardImport`, `CFBundleName` = `Card Import`, `CFBundleExecutable` = `CardImport`, `LSUIElement` = true, `LSMinimumSystemVersion` = `14.0`, `GooglePhotosClientID` = empty string, and `GooglePhotosRedirectURI` = `dev.cardimport.CardImport:/oauth2redirect`. The user fills in the client ID from their own Google Cloud project. While it is empty, Google features are hidden.

No third-party dependencies. Use Foundation, ImageIO, CryptoKit, AppKit, SwiftUI, AuthenticationServices, Security, ServiceManagement, UserNotifications, Observation and (app shell only, rev 2) AVFoundation.

### Public API of `CardImportCore`

Tests compile against exactly these names and signatures. Extra internal helpers are fine.

```swift
import Foundation

// MARK: Models
public enum MediaKind: String, Codable, Sendable { case photo, video }
public enum CameraBrand: String, Codable, CaseIterable, Sendable {
    case sony, dji, gopro, insta360, canon, nikon, fujifilm, generic
}
public struct Sidecar: Hashable, Sendable {
    public let url: URL; public let size: Int64
    public init(url: URL, size: Int64)
}
public struct MediaItem: Identifiable, Hashable, Sendable {
    public let id: String                 // path relative to volume root, e.g. "DCIM/100MSDCF/DSC00001.ARW"
    public let url: URL
    public let kind: MediaKind
    public let captureDate: Date          // camera wall-clock, see R12
    public let size: Int64
    public let sidecars: [Sidecar]
    public let cameraUTCOffsetSeconds: Int?
    public var totalBytes: Int64 { get }  // size + sidecar sizes
    public init(id: String, url: URL, kind: MediaKind, captureDate: Date, size: Int64,
                sidecars: [Sidecar] = [], cameraUTCOffsetSeconds: Int? = nil)
}

// MARK: Scanning
public enum MediaClassifier {
    public static func kind(forExtension ext: String) -> MediaKind?
    public static func isSidecarExtension(_ ext: String, includeProxies: Bool) -> Bool
}
public struct CaptureInfo: Equatable, Sendable {
    public let date: Date; public let utcOffsetSeconds: Int?
    public init(date: Date, utcOffsetSeconds: Int?)
}
public protocol MetadataReading: Sendable {
    func captureInfo(for url: URL, kind: MediaKind) -> CaptureInfo?
}
public struct ImageIOMetadataReader: MetadataReading {
    public init(timeZone: TimeZone = .current)
    public func captureInfo(for url: URL, kind: MediaKind) -> CaptureInfo?
}
public struct CardScanner: Sendable {
    public init(metadata: any MetadataReading = ImageIOMetadataReader(), includeProxies: Bool = false)
    public func detectBrand(volumeRoot: URL) -> CameraBrand?
    public func scan(volumeRoot: URL) throws -> [MediaItem]
}

// MARK: Selection
public enum SelectionMode: String, Codable, CaseIterable, Sendable { case sinceLastImport, smartCluster, dateRange, all }
public enum MediaFilter: String, CaseIterable, Sendable { case all, photos, videos }
public struct SelectionSummary: Equatable, Sendable {
    public let photos: Int; public let videos: Int; public let bytes: Int64
    public let first: Date?; public let last: Date?; public let dayCount: Int
    public init(photos: Int, videos: Int, bytes: Int64, first: Date?, last: Date?, dayCount: Int)
}
public struct DayGroup: Equatable, Sendable {
    public let day: Date; public let items: [MediaItem]
    public init(day: Date, items: [MediaItem])
}
public enum Selector {
    public static func clusterStart(of items: [MediaItem], gap: TimeInterval) -> Date?
    public static func select(_ items: [MediaItem], mode: SelectionMode, lastImport: Date?, gap: TimeInterval,
                              range: ClosedRange<Date>?, alreadyImported: Set<String>) -> Set<String>
    public static func summarize(_ items: [MediaItem], calendar: Calendar) -> SelectionSummary
    public static func groupByDay(_ items: [MediaItem], calendar: Calendar) -> [DayGroup]
}
public struct FileKey: Hashable, Sendable {
    public let name: String; public let size: Int64
    public init(name: String, size: Int64)   // stores name lowercased
}
public enum DuplicateFinder {
    public static func existingKeys(underDestination root: URL) -> Set<FileKey>
    public static func alreadyImportedIDs(_ items: [MediaItem], existing: Set<FileKey>) -> Set<String>
}

// MARK: Planning and space
public enum ImportError: Error, Equatable { case emptyEventName, nothingSelected, noDestination, insufficientSpace(shortBy: Int64), existingFolderMissing }
public enum ImportPlanner {
    public static func sanitize(_ eventName: String) -> String
    public static func folderName(eventName: String, items: [MediaItem], photoOffset: TimeInterval, calendar: Calendar) throws -> String
    public static func subfolder(for kind: MediaKind) -> String
    public static func requiredBytes(_ items: [MediaItem]) -> Int64
    public static func uniqueDestination(for url: URL, fileManager: FileManager = .default) -> URL
}
public enum SpaceResult: Equatable, Sendable { case ok, insufficient(shortBy: Int64) }
public enum SpaceChecker {
    public static let margin: Double              // 0.02
    public static func check(required: Int64, available: Int64) -> SpaceResult
    public static func availableBytes(at url: URL) throws -> Int64
}

// MARK: Copy engine
public protocol FileCopying: Sendable { func copyItem(at source: URL, to destination: URL) throws }
public struct FileManagerCopier: FileCopying { public init(); public func copyItem(at source: URL, to destination: URL) throws }
public struct ImportRequest: Sendable {
    public var items: [MediaItem]; public var destinationRoot: URL; public var eventName: String
    public var photoOffset: TimeInterval; public var newUTCOffsetSeconds: Int?
    public var deleteAfterImport: Bool; public var calendar: Calendar
    public var existingFolderName: String?        // rev 3: import into this existing event folder (R49)
    public init(items: [MediaItem], destinationRoot: URL, eventName: String, photoOffset: TimeInterval = 0,
                newUTCOffsetSeconds: Int? = nil, deleteAfterImport: Bool = false, calendar: Calendar = .current,
                existingFolderName: String? = nil)
}
public struct CopyProgress: Equatable, Sendable {
    public let filesDone: Int; public let filesTotal: Int; public let bytesDone: Int64; public let bytesTotal: Int64
    public init(filesDone: Int, filesTotal: Int, bytesDone: Int64, bytesTotal: Int64)
    public var fraction: Double { get }          // bytesDone / bytesTotal, 0 when bytesTotal == 0
}
public struct ImportResult: Equatable, Sendable {
    public let eventFolder: URL
    public let importedItemIDs: [String]         // items whose main file and sidecars all verified
    public let copied: [URL]                     // verified destination files (mains and sidecars)
    public let failed: [URL]                     // source URLs (main files) whose copy failed verification
    public let timeShiftFailures: [URL]          // destination URLs
    public let deletedFromCard: [URL]            // source URLs removed from the card
    public let cancelled: Bool
    public let photoCount: Int; public let videoCount: Int   // counts of importedItemIDs by kind
    public init(eventFolder: URL, importedItemIDs: [String], copied: [URL], failed: [URL], timeShiftFailures: [URL],
                deletedFromCard: [URL], cancelled: Bool, photoCount: Int, videoCount: Int)
}
public final class ImportEngine: @unchecked Sendable {
    public init(copier: any FileCopying = FileManagerCopier(),
                availableBytes: @escaping @Sendable (URL) throws -> Int64 = { try SpaceChecker.availableBytes(at: $0) })
    public func run(_ request: ImportRequest, progress: @escaping @Sendable (CopyProgress) -> Void = { _ in }) async throws -> ImportResult
    public func cancel()
}
public enum ProgressFormatter {
    public static func remaining(bytesDone: Int64, bytesTotal: Int64, elapsed: TimeInterval) -> TimeInterval?
}

// MARK: Time
public enum TimeShiftOutcome: Equatable, Sendable { case patchedInPlace, wroteXMPSidecar(URL) }
public enum TimeShiftError: Error, Equatable { case unreadable, noDateTags, sidecarExists }
public enum TimestampWriter {
    public static func shift(fileAt url: URL, by offset: TimeInterval, newUTCOffsetSeconds: Int?) throws -> TimeShiftOutcome
}
public enum TimeOffsetAdvisor {
    public static func suggestedOffset(cameraUTCOffsetSeconds: Int?, targetTimeZone: TimeZone, at date: Date) -> TimeInterval?
    public static func offset(phoneDate: Date, cameraDate: Date, targetTimeZone: TimeZone, cameraReadTimeZone: TimeZone) -> TimeInterval
    public static func format(_ offset: TimeInterval) -> String
}

// MARK: Google Photos Picker
public protocol HTTPClient: Sendable { func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) }
public struct GoogleConfig: Equatable, Sendable {
    public let clientID: String; public let redirectURI: String
    public init(clientID: String, redirectURI: String)
    public static func load(infoDictionary: [String: Any]) -> GoogleConfig?
}
public enum PKCE {
    public static func makeVerifier() -> String
    public static func challenge(for verifier: String) -> String
}
public enum GoogleOAuth {
    public static let scope: String   // "https://www.googleapis.com/auth/photospicker.mediaitems.readonly"
    public static func authorizationURL(config: GoogleConfig, challenge: String, state: String) -> URL
    public static func tokenRequest(config: GoogleConfig, code: String, verifier: String) -> URLRequest
}
public struct PickerSession: Equatable, Sendable {
    public let id: String; public let pickerURL: URL; public let pollInterval: TimeInterval; public let mediaItemsSet: Bool
    public init(id: String, pickerURL: URL, pollInterval: TimeInterval, mediaItemsSet: Bool)
}
public struct PickedPhoto: Equatable, Sendable {
    public let id: String; public let createTime: Date
    public init(id: String, createTime: Date)
}
public enum GooglePhotosError: Error, Equatable { case http(Int), malformedResponse }
public struct GooglePhotosPickerClient: Sendable {
    public init(http: any HTTPClient, accessToken: @escaping @Sendable () async throws -> String)
    public func createSession() async throws -> PickerSession
    public func getSession(id: String) async throws -> PickerSession
    public func pickedPhotos(sessionID: String) async throws -> [PickedPhoto]
    public func deleteSession(id: String) async throws
}

// MARK: Persistence
public struct Preferences: Codable, Equatable, Sendable {
    public var destinationPath: String?
    public var enabledBrands: Set<CameraBrand>
    public var clusterGapHours: Double
    public var autoOpenPanel: Bool
    public var launchAtLogin: Bool
    public var ejectWhenDone: Bool
    public var includeProxies: Bool
    public var googleAccountEmail: String?
    public init()   // defaults in R6, R7
}
public final class PreferencesStore: @unchecked Sendable {
    public init(fileURL: URL)
    public func load() -> Preferences
    public func save(_ preferences: Preferences) throws
}
public struct CardRecord: Codable, Equatable, Sendable {
    public var volumeUUID: String
    public var lastImportedCaptureDate: Date?
    public var lastMode: SelectionMode?
    public var lastEventName: String?
    public var lastImportAt: Date?
    public init(volumeUUID: String)
}
public final class CardLedger: @unchecked Sendable {
    public init(fileURL: URL)
    public func record(for volumeUUID: String) -> CardRecord?
    public func save(_ record: CardRecord) throws
    public static func updated(_ record: CardRecord, after result: ImportResult, items: [MediaItem],
                               mode: SelectionMode, eventName: String, at now: Date) -> CardRecord
    public static func prefillEventName(_ record: CardRecord?, now: Date) -> String
}

// MARK: App flow
public struct MountedCard: Equatable, Sendable {
    public let volumeURL: URL; public let volumeUUID: String; public let name: String; public let brand: CameraBrand
    public init(volumeURL: URL, volumeUUID: String, name: String, brand: CameraBrand)
}
public enum CardGate { public static func accept(brand: CameraBrand?, enabled: Set<CameraBrand>) -> Bool }
@MainActor public protocol PanelPresenting: AnyObject {
    func setBadge(_ on: Bool)
    func presentCard(_ card: MountedCard, openPanel: Bool)
    func cardRemoved(volumeURL: URL)
}
@MainActor public final class MountCoordinator {
    public init(preferences: @escaping () -> Preferences, scanner: CardScanner, presenter: any PanelPresenting)
    public private(set) var currentCard: MountedCard?
    public func volumeDidMount(url: URL, uuid: String, name: String, isRemovable: Bool)
    public func volumeDidUnmount(url: URL)
}
public enum PostImportAction: Equatable, Sendable { case notify(title: String, body: String, folder: URL), eject }
public enum PostImportPlanner {
    public static func actions(for result: ImportResult, ejectWhenDone: Bool) -> [PostImportAction]
}

// MARK: Existing event folders (rev 3)
public struct EventFolder: Equatable, Sendable {
    public let name: String; public let modified: Date
    public init(name: String, modified: Date)
}
public enum EventFolders {
    public static func list(under root: URL) -> [EventFolder]
    public static func mostRecent(_ folders: [EventFolder], now: Date, within: TimeInterval = 24 * 3600) -> EventFolder?
}
public enum EventTarget: Equatable, Sendable { case newEvent, existing(String) }

// MARK: View model
public enum ImportBlock: Equatable, Sendable { case nothingSelected, noDestination, missingEventName, insufficientSpace(shortBy: Int64) }
public struct TimeAnchor: Equatable, Sendable {
    public let cameraItemID: String; public let cameraDate: Date; public let phoneDate: Date
    public init(cameraItemID: String, cameraDate: Date, phoneDate: Date)
}
@MainActor @Observable public final class ImportSessionModel {
    public init(card: MountedCard, items: [MediaItem], record: CardRecord?, preferences: Preferences,
                alreadyImported: Set<String>, now: Date = Date(), calendar: Calendar = .current,
                macTimeZone: TimeZone = .current, cameraReadTimeZone: TimeZone = .current,
                availableBytes: @escaping (URL) -> Int64?,
                listFolders: @escaping (URL) -> [EventFolder] = { EventFolders.list(under: $0) })
    public let card: MountedCard
    public let items: [MediaItem]
    public let alreadyImported: Set<String>
    public var mode: SelectionMode
    public var gapHours: Double
    public var dateRange: ClosedRange<Date>?
    public var filter: MediaFilter
    public private(set) var selectedIDs: Set<String>
    public func toggle(_ id: String)
    public func toggleDay(_ day: Date)
    public var importItems: [MediaItem] { get }
    public var summary: SelectionSummary { get }
    public var dayGroups: [DayGroup] { get }
    public var eventName: String
    public var destination: URL?
    public var targetTimeZone: TimeZone
    public private(set) var photoOffset: TimeInterval
    public var suggestedOffset: TimeInterval? { get }
    public private(set) var anchor: TimeAnchor?
    public func setAnchor(cameraItemID: String, phoneDate: Date)
    public func setManualOffset(_ offset: TimeInterval)
    public var deleteAfterImport: Bool
    public var ejectWhenDone: Bool
    public private(set) var existingFolders: [EventFolder]   // rev 3
    public var suggestedExisting: EventFolder? { get }      // rev 3
    public var target: EventTarget                         // rev 3
    public var folderPreview: String { get }
    public var block: ImportBlock? { get }
    public var canImport: Bool { get }
    public func makeRequest() throws -> ImportRequest
}
```

### App shell behavior (`CardImport` target, not unit-tested)

Follow `mockup/index.html` for layout, copy and states. The scenario strip at the top of the mockup is a prototype control and is not part of the app.

- `NSApplication` with `.accessory` activation policy. An `NSStatusItem` shows a template SF Symbol (`sdcard`). It gets a red dot badge via `setBadge`, and a circular progress overlay while copying using `CopyProgress.fraction`.
- An `NSPopover` (behavior `.transient`, about 560 pt wide) hosts SwiftUI views bound to `ImportSessionModel`. Clicking the status item toggles it, and `presentCard(_, openPanel: true)` shows it.
- Mounts come from `NSWorkspace.didMountNotification` and `didUnmountNotification`. The UUID comes from `URLResourceValues.volumeUUIDString` and removability from `volumeIsRemovable || volumeIsEjectable`. Scanning runs off the main actor.
- The Adjust photo time sheet follows the mockup: reference photo thumbnail (via `CGImageSourceCreateThumbnailAtIndex`), ‹ › stepping through selected photos, −1h/−1m/+1m/+1h buttons, a time-zone guess button, a target time zone picker, and the Google Photos anchor box. The "Choose from Google Photos…" flow:
  1. If there is no stored token, run OAuth with `ASWebAuthenticationSession` using PKCE and `GoogleOAuth`. Store the refresh token in the Keychain (service `dev.cardimport.google`), and the account email in `Preferences.googleAccountEmail` (from the `id_token`, or `"Google account"` if unavailable).
  2. Call `createSession`, then open `pickerURL + "/autoclose"` with `NSWorkspace.open`.
  3. Poll `getSession` every `pollInterval` until `mediaItemsSet`, for up to 10 minutes.
  4. Call `pickedPhotos`, use the first photo's `createTime`, call `setAnchor(cameraItemID:phoneDate:)`, then `deleteSession`.
- Video thumbnails in the review grid (rev 2): use the clip's low-res `.LRF` proxy, either the attached sidecar or a same-stem `.LRF` in the same folder whether or not `includeProxies` is on. Read it with `AVAssetImageGenerator`, overriding the MIME type to `video/mp4`, at about 1 s, falling back to 0 s. Clips without an `.LRF` keep the film icon. Full-resolution video files are never decoded for thumbnails.
- Event field (rev 3): above the Event name field, a segmented control **New event | Add to existing**. "Add to existing" replaces the text field with a picker of `existingFolders`, showing each name with a relative "updated 2 h ago". While the target is New event and `suggestedExisting` is set, a one-click chip under the field reads "Add to <name> (updated 2 h ago)" and sets `target = .existing(name)`. The folder tree preview shows the existing folder's name. Typical use: import the Sony card as a new event, then insert the DJI Osmo Pocket card and click the chip.
- Settings view, as in the mockup: brand toggles, default destination, gap hours, auto-open, launch at login (`SMAppService.mainApp`), eject when done, include proxy files, and Google Photos Disconnect (clears the Keychain entry and `googleAccountEmail`).
- After `ImportEngine.run`: apply `PostImportPlanner.actions`. `.notify` posts a `UNUserNotification` with a "Show in Finder" action that calls `NSWorkspace.activateFileViewerSelecting`. `.eject` calls `NSWorkspace.shared.unmountAndEjectDevice(at:)`. Then save `CardLedger.updated(...)` and persist the destination to `Preferences`.
- Storage lives in `~/Library/Application Support/CardImport/` as `preferences.json` and `cards.json`.
- `scripts/make-app.sh` runs `swift build -c release`, assembles `.build/CardImport.app/Contents/{MacOS,Info.plist}` from `App/Info.plist`, and runs `codesign --force --sign - --deep` on it.

## Requirements

**Menu bar, detection, persistence**

- **R1.** The app is menu-bar only: `App/Info.plist` has `LSUIElement` = true, `LSMinimumSystemVersion` = `14.0`, a non-empty `CFBundleIdentifier`, and a `GooglePhotosClientID` key.
- **R2.** `Preferences()` defaults to `launchAtLogin = true` and `autoOpenPanel = true`.
- **R3.** `MountCoordinator` ignores a mount if the volume is not removable, has no detected brand, or is rejected by `CardGate`.
- **R4.** On an accepted mount, the coordinator sets `currentCard`, calls `setBadge(true)` and `presentCard(card, openPanel: preferences.autoOpenPanel)`. Unmounting the current card calls `cardRemoved` and `setBadge(false)` and clears `currentCard`. Unmounting any other volume does nothing.
- **R5.** `detectBrand` checks these rules in order and matches folder names case-insensitively. **sony**: `PRIVATE/M4ROOT` exists, or a `DCIM` subfolder ends in `MSDCF`. **dji**: a `DCIM` subfolder starts with `DJI_` or ends in `MEDIA`. **gopro**: ends in `GOPRO`. **insta360**: starts with `Camera0`. **canon**: ends in `CANON`. **nikon**: ends in `NIKON`. **fujifilm**: ends in `_FUJI`. **generic**: `DCIM` exists. Otherwise `nil`.
- **R6.** Default `enabledBrands` = `[.sony, .dji]`. `CardGate.accept` returns false for `nil`, true if the brand is enabled, true if `.generic` is enabled and the brand is not `.generic`, and false otherwise.
- **R7.** `PreferencesStore` saves JSON and loads it back unchanged. A missing or corrupt file loads `Preferences()`. The other defaults are `destinationPath = nil`, `clusterGapHours = 48`, `ejectWhenDone = true`, `includeProxies = false` and `googleAccountEmail = nil`.
- **R8.** `CardLedger` stores one `CardRecord` per volume UUID in JSON and survives a new instance on the same file. `updated(...)` sets `lastImportedCaptureDate` to the max of the old value and the newest capture date among `result.importedItemIDs` (it never decreases), and sets `lastMode`, `lastEventName` and `lastImportAt = now`.

**Scanning**

- **R9.** `MediaClassifier.kind`, case-insensitive. Photo extensions: `jpg jpeg arw dng heic heif hif cr2 cr3 nef nrw raf orf rw2 insp gpr`. Video extensions: `mp4 mov mts m2ts insv avi`. Anything else is `nil`. `isSidecarExtension` is true for `xml srt thm`, and also for `lrf lrv` only when `includeProxies` is on.
- **R10.** `scan` walks `DCIM/` recursively and `PRIVATE/M4ROOT/CLIP/`. It skips hidden files (names starting with `.`) and never reads `PRIVATE/M4ROOT/SUB/`. Items come back sorted by `captureDate` ascending, then by `id`, and `id` is the path relative to the volume root.
- **R11.** Sidecars are non-media files in the same folder whose stem equals the media stem, or the media stem + `M01` (Sony XML), ignoring case, and whose extension passes `isSidecarExtension`. Sidecars are attached to their item with sizes, never returned as items, and `totalBytes` includes them.
- **R12.** Capture date. The scanner calls `metadata.captureInfo(for:kind:)` for every item. It uses the result when non-nil, and otherwise the file's modification date with a nil offset. `ImageIOMetadataReader` parses EXIF `DateTimeOriginal` as a wall-clock time in its `timeZone`, ignoring offset tags, and returns `OffsetTimeOriginal` (`±HH:MM`) as `utcOffsetSeconds`. It returns nil for videos, so videos use the modification date, and nil for unreadable files.
- **R13.** Scanning a card of 2,000 files (1,500 photos and 500 videos) with the real reader finishes in under 3 seconds.

**Selection and review**

- **R14.** `.sinceLastImport` selects items with `captureDate > lastImport`. When `lastImport` is nil it behaves like `.smartCluster`.
- **R15.** `clusterStart` sorts by date, starts at the newest item and walks back while the gap to the previous item is ≤ `gap`. It returns that item's date, or nil for an empty list. `.smartCluster` selects items with `captureDate ≥ clusterStart`.
- **R16.** `.dateRange` selects items whose `captureDate` falls inside `range` (inclusive), and nothing when `range` is nil.
- **R17.** `.all` selects every item.
- **R18.** Every mode excludes `alreadyImported`. `DuplicateFinder.existingKeys` collects `(lowercased name, size)` for files directly inside `root/*/Photos/` and `root/*/Videos/` only. `alreadyImportedIDs` matches items by main file name (case-insensitive) and size.
- **R19.** `summarize` returns photo and video counts, `bytes` as the sum of `totalBytes`, first and last dates, and `dayCount` as the inclusive number of calendar days from first to last. An empty list gives all zeros and nil dates.
- **R20.** `groupByDay` returns groups with the newest day first, `day` = the calendar's start of day, and items ascending within each group. In the model, `toggle(id)` flips one item, and `toggleDay(day)` deselects every item of that day if all are selected, otherwise selects them all.
- **R21.** In the model, `importItems` = selected items matching `filter`, sorted ascending. `summary` is computed over `importItems`. `dayGroups` covers all items. `makeRequest()` returns `importItems`, `destination`, `eventName`, `photoOffset`, `deleteAfterImport` and the model's calendar. `newUTCOffsetSeconds` is `targetTimeZone`'s GMT offset at the first import item's date when `photoOffset ≠ 0`, and nil otherwise. When `block` is non-nil, it throws the matching `ImportError`: `.nothingSelected`, `.noDestination`, `.emptyEventName` for `.missingEventName`, or `.insufficientSpace`.
- **R22.** The model's initial `mode` is `record.lastMode` if set. Otherwise it is `.sinceLastImport` when `record?.lastImportedCaptureDate` is set, and `.smartCluster` if not. `gapHours` starts at `preferences.clusterGapHours`. Changing `mode`, `gapHours` or `dateRange` reapplies the selection. Switching to `.dateRange` while `dateRange` is nil sets it to start of day of `clusterStart` through end of day (23:59:59) of the newest item.

**Destination and event folder**

- **R23.** The model's `destination` starts from `preferences.destinationPath`, as a file URL, or nil.
- **R24.** The event name is required. The model's `eventName` starts as `CardLedger.prefillEventName(record, now)`, which returns `lastEventName` if `lastImportAt` is within 24 h of `now` and `""` otherwise.
- **R25.** `sanitize` trims whitespace, replaces `/` and `:` with `-`, collapses runs of whitespace to one space, and strips leading dots.
- **R26.** `folderName` = `"yyyy-MM-dd <sanitized name>"`. The date is the earliest `captureDate` among items, adding `photoOffset` to photos only, formatted in `calendar.timeZone`. It throws `.emptyEventName` if the sanitized name is empty and `.nothingSelected` if there are no items. The model's `folderPreview` uses the same rule, with the placeholder `Event name` for an empty name and `YYYY-MM-DD` for no items.
- **R27.** Photos go to `<event>/Photos/` and videos to `<event>/Videos/`, and sidecars go to their item's folder. `subfolder(for:)` returns `"Photos"` or `"Videos"`.
- **R28.** An existing event folder is merged into. A file is never overwritten. `uniqueDestination` returns `name (1).ext`, `name (2).ext` and so on, for the first name that doesn't exist.

**Time correction (photos)**

- **R29.** `suggestedOffset` = target zone's GMT offset at `date` − camera offset. It is nil when the camera offset is nil or the two are equal. The model's `suggestedOffset` uses the first `importItems` photo that has a camera offset, together with `targetTimeZone` (default `macTimeZone`).
- **R30.** Anchor: `offset(phoneDate:cameraDate:targetTimeZone:cameraReadTimeZone:)` = (phone time as wall-clock in the target zone) − (camera time as wall-clock in the read zone), rounded to the nearest minute. The model's `setAnchor` stores a `TimeAnchor` and sets `photoOffset` from it, using the item's `captureDate` and the model's `cameraReadTimeZone`.
- **R31.** `setManualOffset` sets `photoOffset` and clears `anchor`. `format` renders `±HH:MM`, for example `+17:02`, `-08:00` or `+00:00`.
- **R32.** `TimestampWriter.shift` patches files in place without changing their size. This applies to JPEG files (detected by the `FFD8` signature) and TIFF-structured files (`II*\0` and `MM\0*`, plus ORF `IIRO` and RW2 `IIU\0`), which covers ARW, DNG, NEF, CR2, ORF and RW2. It rewrites the ASCII tags `DateTime` (0x0132), `DateTimeOriginal` (0x9003) and `DateTimeDigitized` (0x9004) by `offset`. When `newUTCOffsetSeconds` is non-nil, it also rewrites `OffsetTime`, `OffsetTimeOriginal` and `OffsetTimeDigitized` (0x9010–0x9012) wherever they exist. It throws `.noDateTags` if none of the date tags exist, and returns `.patchedInPlace`.
- **R33.** Other photo formats (HEIC, HEIF, CR3, RAF, INSP) get an XMP sidecar `<stem>.xmp` next to the file, and the file itself is not modified. The sidecar sets `exif:DateTimeOriginal` and `xmp:CreateDate` to `yyyy-MM-ddTHH:mm:ss`, with a `±HH:MM` suffix when `newUTCOffsetSeconds` is set. The original date is read through ImageIO. It throws `.sidecarExists` if the `.xmp` already exists, and `.unreadable` if the date can't be read.
- **R34.** The engine applies the shift only to verified destination copies of photos, and only when `photoOffset ≠ 0`. Videos and card files are never modified. Shift failures go into `timeShiftFailures` and do not fail the import.

**Google Photos anchor**

- **R35.** `GoogleConfig.load` returns a config only when `GooglePhotosClientID` and `GooglePhotosRedirectURI` are both non-empty strings. When it returns nil, the app hides the Google anchor UI.
- **R36.** `PKCE.challenge` is base64url(SHA-256(verifier)) with no padding. `makeVerifier` returns 43–128 characters from `[A-Za-z0-9-._~]`. `authorizationURL` goes to `https://accounts.google.com/o/oauth2/v2/auth` with `client_id`, `redirect_uri`, `response_type=code`, `scope`, `code_challenge`, `code_challenge_method=S256`, `state` and `access_type=offline`. `tokenRequest` POSTs form-encoded data to `https://oauth2.googleapis.com/token` with `grant_type=authorization_code`, `code`, `code_verifier`, `client_id` and `redirect_uri`.
- **R37.** The picker client sends `Authorization: Bearer <token>`:
  - `createSession` sends POST `https://photospicker.googleapis.com/v1/sessions` with body `{}`.
  - `getSession` sends GET `/v1/sessions/{id}`.
  - `pickedPhotos` sends GET `/v1/mediaItems?sessionId={id}&pageSize=100` and follows `nextPageToken` with `&pageToken=`.
  - `deleteSession` sends DELETE `/v1/sessions/{id}`.
  - `pollingConfig.pollInterval` (for example `"3.5s"`) is parsed to seconds, defaulting to 5.
  - `createTime` is parsed as RFC 3339, with or without fractional seconds.
  - A non-2xx status throws `.http(status)`, and an undecodable body throws `.malformedResponse`.
- **R38.** Only capture times are read from Google Photos. The client never requests a media `baseUrl`, and every request goes to `photospicker.googleapis.com`.
- **R39.** Google is opt-in. `googleAccountEmail` defaults to nil and persists through `PreferencesStore`.

**Safety and copy**

- **R40.** `SpaceChecker.check` requires `required + ceil(required × 0.02)` bytes. The engine calls `availableBytes(destinationRoot)` before creating anything. If space is short, it throws `.insufficientSpace(shortBy:)` and leaves the destination unchanged. The model's `block` reports the same as `.insufficientSpace` when `availableBytes` returns a value. When it returns nil (unknown), the model does not block, and the engine still checks.
- **R41.** Each copied file, main or sidecar, is verified by size and SHA-256 against its source. If a main file or any of its sidecars fails, the item's source URL goes into `failed` and the item is left out of `importedItemIDs`.
- **R42.** "Delete from card" is opt-in. The model starts with `deleteAfterImport = false` regardless of preferences. With it on, the engine deletes only the sources (main and sidecars) of verified items, after all copying finishes, and lists them in `deletedFromCard`. It never deletes anything when the import was cancelled.
- **R43.** The model's `ejectWhenDone` starts from preferences (default true). `PostImportPlanner` adds `.eject` only when `ejectWhenDone` is on, the import was not cancelled and `failed` is empty.
- **R44.** Progress is reported after each item, with `filesTotal` = item count and `bytesTotal` = `requiredBytes`. The final report has `filesDone == filesTotal` and `bytesDone == bytesTotal` unless the import was cancelled. `cancel()` takes effect before the next item starts: items already copied stay, and the result has `cancelled = true`. `ProgressFormatter.remaining` = elapsed × (total − done) / done, or nil when done is 0.
- **R45.** `PostImportPlanner` always produces exactly one `.notify`, first. The title is `"Imported N file(s)"`, or `"Imported N file(s), M failed"`, or `"Import cancelled"`. The body is `"P photo(s), V video(s) → <folder name>"` with singular and plural forms. `folder` is `eventFolder`. No other actions are produced.
- **R46.** The engine's only file-system effects are creating the event folder and subfolders, copying files, writing time shifts or `.xmp` sidecars inside the event folder, and the opt-in deletes. With `deleteAfterImport = false`, every card file is byte-identical before and after an import.

**Existing event folders (rev 3)**

- **R47.** `EventFolders.list(under:)` returns the immediate, non-hidden subdirectories of `root` whose name is `yyyy-MM-dd` followed by a space and at least one more character. Other entries are ignored, as is a missing root, which gives an empty list. `modified` is the latest modification date among the folder itself and its `Photos/` and `Videos/` subfolders, when they exist. The list is sorted by `modified`, newest first.
- **R48.** `EventFolders.mostRecent` returns the first folder whose `modified` is within `within` seconds before `now`, or nil.
- **R49.** When `ImportRequest.existingFolderName` is set, the engine imports into `destinationRoot/existingFolderName` exactly, using the same `Photos/` and `Videos/` routing and the never-overwrite merge rule (R27, R28). It ignores `eventName` and does not compute a date prefix. The checks run in this order before anything is written: `.nothingSelected`, then `.existingFolderMissing` if that folder does not exist, then the space check (R40). No new event folder is created.
- **R50.** The model's `existingFolders` comes from `listFolders(destination)`, or is empty when `destination` is nil, and `suggestedExisting` = `EventFolders.mostRecent(existingFolders, now:)`. `target` starts as `.newEvent`. With `.existing(name)`: `folderPreview` = `name`, the event name is not required (no `.missingEventName` block), and `makeRequest` sets `existingFolderName = name` and `eventName = name`. With `.newEvent`, `existingFolderName` is nil. Setting `destination` reloads `existingFolders` from the new destination and resets `target` to `.newEvent`.

## Tests

All tests use Swift Testing, in `Tests/CardImportCoreTests/`. Each test's display name starts with its ID.

| File | Tests |
|---|---|
| `Support/Fixtures.swift` | Shared helpers (no tests) |
| `AppFlowTests.swift` | T1–T9 |
| `PersistenceTests.swift` | T10–T15 |
| `ScannerTests.swift` | T16–T23 |
| `SelectionTests.swift` | T24–T33 |
| `ImportPlanTests.swift` | T34–T40 |
| `TimestampTests.swift` | T41–T50 |
| `GooglePhotosTests.swift` | T51–T60 |
| `ImportEngineTests.swift` | T61–T70 |
| `SessionModelTests.swift` | T71–T84 |
| `ExistingFolderTests.swift` | T85–T91 (rev 3) |

| ID | Checks | Requirements |
|---|---|---|
| T1 | Info.plist keys | R1 |
| T2 | Accepted mount opens panel and sets badge | R3 R4 |
| T3 | autoOpen off: badge only | R4 R2 |
| T4 | Non-removable, non-camera and disabled brand are ignored | R3 R6 |
| T5 | Unmount current versus other volume | R4 |
| T6 | CardGate table | R6 |
| T7 | Post-import actions, success with and without eject | R43 R45 |
| T8 | Post-import, cancelled or failed: no eject, titles | R43 R45 |
| T9 | Progress fraction and remaining time | R44 |
| T10 | Preferences defaults | R2 R6 R7 R39 R43 |
| T11 | PreferencesStore round trip, missing and corrupt file | R7 R39 |
| T12 | CardLedger persistence per UUID | R8 |
| T13 | CardLedger.updated never decreases and sets fields | R8 |
| T14 | prefillEventName within and outside 24 h | R24 |
| T15 | Destination path persists | R7 R23 |
| T16 | Brand detection table | R5 |
| T17 | Non-camera volume is nil | R5 |
| T18 | Media classification and sidecar extensions | R9 |
| T19 | Scan roots, hidden files, SUB skipped, ordering, ids | R10 |
| T20 | Sidecar matching and proxies flag | R11 |
| T21 | Reader result used, mtime fallback | R12 |
| T22 | ImageIOMetadataReader parses EXIF and offset | R12 |
| T23 | 2,000-file scan under 3 s | R13 |
| T24 | clusterStart gaps, inclusive boundary, empty | R15 |
| T25 | smartCluster selection | R15 |
| T26 | sinceLastImport and nil fallback | R14 |
| T27 | dateRange inclusive and nil | R16 |
| T28 | all | R17 |
| T29 | alreadyImported excluded in all modes | R18 |
| T30 | DuplicateFinder scan depth and keys | R18 |
| T31 | alreadyImportedIDs case and size | R18 |
| T32 | summarize | R19 |
| T33 | groupByDay | R20 |
| T34 | sanitize | R25 |
| T35 | folderName with and without offset | R26 |
| T36 | folderName errors | R26 |
| T37 | subfolder and requiredBytes | R27 |
| T38 | uniqueDestination | R28 |
| T39 | SpaceChecker margin | R40 |
| T40 | availableBytes on a real volume | R40 |
| T41 | JPEG in-place shift with OffsetTime rewrite | R32 |
| T42 | TIFF-structured RAW (.ARW) shift, offset kept | R32 |
| T43 | Shift across a year boundary | R32 |
| T44 | JPEG without date tags throws noDateTags | R32 |
| T45 | HEIC gets an XMP sidecar and the file is unchanged | R33 |
| T46 | Existing XMP throws sidecarExists | R33 |
| T47 | Garbage file throws unreadable | R33 |
| T48 | suggestedOffset cases including DST | R29 |
| T49 | Anchor offset is independent of read zone, rounded | R30 |
| T50 | format | R31 |
| T51 | GoogleConfig.load | R35 |
| T52 | PKCE RFC 7636 vector and verifier charset | R36 |
| T53 | authorizationURL | R36 |
| T54 | tokenRequest | R36 |
| T55 | createSession | R37 |
| T56 | getSession default poll interval | R37 |
| T57 | pickedPhotos paging and time parsing | R37 R38 |
| T58 | deleteSession | R37 |
| T59 | HTTP error and malformed body | R37 |
| T60 | All requests go to the picker host, no baseUrl fetch | R38 |
| T61 | Basic import layout and hashes | R26 R27 R41 R46 |
| T62 | Card untouched, with offset | R34 R46 |
| T63 | Insufficient space: nothing created | R40 |
| T64 | Empty name and no items errors | R26 |
| T65 | Merge into existing folder without overwrite | R28 |
| T66 | Verification failure | R41 |
| T67 | Delete after import only removes verified items | R42 |
| T68 | Cancel: no deletes, partial copy | R42 R44 |
| T69 | Progress sequence | R44 |
| T70 | Time shift on copies, video untouched | R34 R32 |
| T71 | Initial mode rules | R22 |
| T72 | Mode and gap changes reapply selection | R22 R15 |
| T73 | Default dateRange when switching | R22 |
| T74 | toggle and toggleDay | R20 |
| T75 | filter, importItems and summary | R21 |
| T76 | alreadyImported deselected at start | R18 |
| T77 | Block order and canImport | R23 R24 R40 |
| T78 | folderPreview | R26 |
| T79 | suggestedOffset in model | R29 |
| T80 | setAnchor and setManualOffset | R30 R31 |
| T81 | Delete off, eject from preferences | R42 R43 |
| T82 | makeRequest contents | R21 R34 |
| T83 | eventName prefill and destination from preferences | R23 R24 |
| T84 | dayGroups cover all items | R21 |
| T85 | EventFolders.list filter, modified date and ordering | R47 |
| T86 | mostRecent within and outside 24 h | R48 |
| T87 | Engine imports into an existing folder without a new date folder | R49 R27 R28 |
| T88 | Missing existing folder throws before writing | R49 |
| T89 | Model target existing: preview, no name needed, request | R50 |
| T90 | Destination change reloads folders and resets target | R50 |
| T91 | New-event request has no existing folder; suggestion | R50 R48 |

### Revisions

- **2026-11-28, rev 1 (approved by the user):** T72 used `Fx.prefs(gap: 36)`, which contradicts R15, because the Trip fixture has a 46 h gap between t3 and t4. Build attempt 1 found this. T72 now uses `Fx.prefs(gap: 72)`. No requirement changed.

- **2026-11-28, rev 2 (requested by the user):** DJI video thumbnails come from the `.LRF` proxy, and AVFoundation is allowed in the app shell. This affects the untested app shell only. No requirement or test changed.

- **2026-11-28, rev 3 (requested by the user):** Import into an existing event folder, so cards from different cameras (for example a Sony camera and a DJI Osmo Pocket) can go into the same event. Adds R47–R50 and tests T85–T91 in `ExistingFolderTests.swift`, and extends `ImportRequest`, `ImportError` and `ImportSessionModel` with defaulted additions only, so existing call sites are unchanged.

- **2026-11-28, rev 4 (requested by the user):** In the panel, Destination sits on its own full-width row above the event field (New event / Add to existing), instead of the mockup's two-column layout. This affects the app shell layout only. No requirement or test changed.
- **2026-11-28, rev 5 (requested by the user):** The success screen no longer shows the "Open the folder in Lightroom or Resolve" hint. This affects the app shell only. No requirement or test changed.

### Coverage check

Every requirement has at least one test:

R1 T1 · R2 T3 T10 · R3 T2 T4 · R4 T2 T3 T5 · R5 T16 T17 · R6 T4 T6 T10 · R7 T10 T11 T15 · R8 T12 T13 · R9 T18 · R10 T19 · R11 T20 · R12 T21 T22 · R13 T23 · R14 T26 · R15 T24 T25 T72 · R16 T27 · R17 T28 · R18 T29 T30 T31 T76 · R19 T32 · R20 T33 T74 · R21 T75 T82 T84 · R22 T71 T72 T73 · R23 T15 T77 T83 · R24 T14 T77 T83 · R25 T34 · R26 T35 T36 T61 T64 T78 · R27 T37 T61 · R28 T38 T65 · R29 T48 T79 · R30 T49 T80 · R31 T50 T80 · R32 T41–T44 T70 · R33 T45–T47 · R34 T62 T70 T82 · R35 T51 · R36 T52–T54 · R37 T55–T59 · R38 T57 T60 · R39 T10 T11 · R40 T39 T40 T63 T77 · R41 T61 T66 · R42 T67 T68 T81 · R43 T7 T8 T10 T81 · R44 T9 T68 T69 · R45 T7 T8 · R46 T61 T62 · R47 T85 · R48 T86 T91 · R49 T87 T88 · R50 T89 T90 T91.

No gaps. The PRD goal of under 30 seconds from mount to copy started is a user-timed outcome, so it has no automated test. R13 and the auto-open behavior (R4) are its testable parts.

## Verification

Run from the repository root on the feature branch, on macOS 14 or later with Xcode 16 or later:

```bash
swift build && swift test
```

Both must exit 0. No network, GUI, signing or manual steps are needed. The tests write only to temporary directories.

## Implementer manifest

The implementer may read only these files:

- `docs/brainstorm/card-import/05-spec.md`
- `docs/brainstorm/card-import/mockup/index.html`
- `Tests/CardImportCoreTests/Support/Fixtures.swift`
- `Tests/CardImportCoreTests/AppFlowTests.swift`
- `Tests/CardImportCoreTests/PersistenceTests.swift`
- `Tests/CardImportCoreTests/ScannerTests.swift`
- `Tests/CardImportCoreTests/SelectionTests.swift`
- `Tests/CardImportCoreTests/ImportPlanTests.swift`
- `Tests/CardImportCoreTests/TimestampTests.swift`
- `Tests/CardImportCoreTests/GooglePhotosTests.swift`
- `Tests/CardImportCoreTests/ImportEngineTests.swift`
- `Tests/CardImportCoreTests/SessionModelTests.swift`
- `Tests/CardImportCoreTests/ExistingFolderTests.swift`

The test files must not be edited. A test that looks wrong is a spec defect: stop and report it.

## Out of scope

- Opening or importing into Lightroom, DaVinci Resolve or any other app, and cloud sync or upload.
- Downloading, importing or modifying anything in Google Photos.
- Fixing video timestamps. Renaming, transcoding, rating or tagging files.
- Sony `PRIVATE/M4ROOT/SUB` proxy files.
- Cluster presets, multiple destinations per import, and a second backup copy.
- Apple Photos or drag-and-drop phone photos as anchors.
- Notarization and distribution outside this Mac. The app is ad-hoc signed.
- Automated UI tests of the SwiftUI and AppKit shell.
