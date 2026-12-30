import AppKit
import SwiftUI
import Observation
import ServiceManagement
import UserNotifications
import UniformTypeIdentifiers
import CardImportCore

struct CopyState: Equatable {
    var folderName: String
    var backupDestinationName: String?
    var progress: CopyProgress
    var startedAt: Date
    var writesTime: String?
    var shiftsVideos: Bool = false
    var deletes: Bool
    var ejects: Bool
    var cancelling: Bool = false
}

struct DoneState: Equatable {
    var result: ImportResult
    var bytes: Int64
    var ejected: Bool
}

enum UpdateState: Equatable {
    case idle
    case checking
    case upToDate
    case available(ReleaseInfo)
    case downloading(ReleaseInfo)
    case failed(String)
}

enum Phase {
    case idle
    case scanning(MountedCard)
    case review(ImportSessionModel)
    case copying(CopyState)
    case done(DoneState)
}

/// Owns app state and the AppKit pieces. SwiftUI views read and call into it.
@MainActor @Observable
final class AppController: NSObject, PanelPresenting, UNUserNotificationCenterDelegate {
    var phase: Phase = .idle { didSet { syncPopoverSize() } }
    var selectedSettingsTab: SettingsTab = .cameras {
        didSet { if selectedSettingsTab != .folders { backupFolderError = nil } }
    }
    var preferences: Preferences { didSet { syncPopoverSize() } }
    var scanError: String? { didSet { syncPopoverSize() } }
    var importError: String? { didSet { syncPopoverSize() } }
    var backupFolderError: String?
    var currentRecord: CardRecord?
    var currentCard: MountedCard?
    var showTimeSheet = false
    var googleStatus: String?
    var googleBusy = false
    var updateState: UpdateState = .idle { didSet { syncPopoverSize() } }
    var volumeGeneration = 0 { didSet { syncPopoverSize() } }

    @ObservationIgnored let googleConfig: GoogleConfig?
    @ObservationIgnored private(set) var googleAuth: GoogleAuth?
    @ObservationIgnored private let updateChecker = UpdateChecker()
    @ObservationIgnored private let prefsStore = PreferencesStore(fileURL: Storage.preferencesURL)
    @ObservationIgnored private let ledger = CardLedger(fileURL: Storage.cardsURL)
    @ObservationIgnored private var coordinator: MountCoordinator!
    @ObservationIgnored private var statusItem: StatusItemController!
    @ObservationIgnored private var settingsWindow: SettingsWindowController!
    @ObservationIgnored private let popover = NSPopover()
    @ObservationIgnored private var engine: ImportEngine?
    @ObservationIgnored private var pendingCard: MountedCard?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var googleTask: Task<Void, Never>?
    @ObservationIgnored private var googleTaskID: UUID?
    @ObservationIgnored private var duplicateRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var autoUpdateLoopTask: Task<Void, Never>?

    nonisolated static let notificationCategory = "IMPORT_DONE"
    nonisolated static let showInFinderAction = "SHOW_IN_FINDER"

    override init() {
        preferences = PreferencesStore(fileURL: Storage.preferencesURL).load()
        googleConfig = GoogleConfig.load(infoDictionary: Bundle.main.infoDictionary ?? [:])
        super.init()
        if let googleConfig { googleAuth = GoogleAuth(config: googleConfig) }
    }

    // MARK: Startup

    func start() {
        statusItem = StatusItemController(
            onPrimaryAction: { [weak self] in self?.togglePopover(nil) },
            menuProvider: { [weak self] in self?.makeStatusMenu() ?? NSMenu() }
        )
        coordinator = MountCoordinator(preferences: { [unowned self] in self.preferences },
                                       scanner: CardScanner(includeProxies: preferences.includeProxies),
                                       presenter: self)
        settingsWindow = SettingsWindowController(app: self)

        popover.behavior = .transient
        popover.animates = true
        popover.contentSize = preferredPopoverSize
        popover.contentViewController = NSHostingController(rootView: PanelView(app: self))

        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            MainActor.assumeIsolated { self?.handleMount(url) }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            MainActor.assumeIsolated { self?.handleUnmount(url) }
        })

        if isBundled {
            let nc = UNUserNotificationCenter.current()
            nc.delegate = self
            let show = UNNotificationAction(identifier: Self.showInFinderAction, title: "Show in Finder", options: [.foreground])
            nc.setNotificationCategories([UNNotificationCategory(identifier: Self.notificationCategory, actions: [show],
                                                                 intentIdentifiers: [], options: [])])
            nc.requestAuthorization(options: [.alert, .sound]) { _, _ in }
            applyLaunchAtLogin()
        }

        // On first launch, open onboarding so users pick their camera brands; otherwise scan mounted cards.
        if needsOnboarding {
            DispatchQueue.main.async { [weak self] in self?.showPopover() }
        } else {
            scanMountedVolumes()
        }

        startAutoUpdateLoop()
    }

    var needsOnboarding: Bool { !preferences.hasCompletedOnboarding }

    func completeOnboarding(brands: Set<CameraBrand>, destination: URL?) {
        backupFolderError = nil
        let brandsChanged = preferences.enabledBrands != brands
        let wasIdle: Bool
        if case .idle = phase { wasIdle = true } else { wasIdle = false }

        updatePreferences {
            $0.enabledBrands = brands
            if let destination {
                $0.destinationPath = destination.path
                if let sec = $0.secondaryDestinationPath,
                   Self.sameFolder(URL(fileURLWithPath: sec, isDirectory: true), destination) {
                    $0.secondaryDestinationPath = nil
                }
            }
            $0.hasCompletedOnboarding = true
        }

        let activeCard: MountedCard? = switch phase {
        case .scanning(let card): card
        case .review(let model): model.card
        default: nil
        }

        if let activeCard, !CardGate.accept(brand: activeCard.brand, enabled: brands) {
            coordinator.volumeDidUnmount(url: activeCard.volumeURL)
            if case .idle = phase {
                // Already transitioned to idle via coordinator -> cardRemoved -> setBadge(false).
            } else {
                cardRemoved(volumeURL: activeCard.volumeURL)
                statusItem.setBadge(false)
            }
            currentRecord = nil
            importError = nil
            scanMountedVolumes()
        } else if case .review(let model) = phase, let destination,
                  model.destination.map({ !Self.sameFolder($0, destination) }) ?? true {
            setDestination(destination, for: model)
        } else if case .idle = phase, !wasIdle || !brandsChanged {
            scanMountedVolumes()
        }
    }

    func openSettings(tab: SettingsTab? = nil) {
        if case .idle = phase { closePopover() }
        settingsWindow.show(tab: tab)
    }

    func closeSettings() {
        backupFolderError = nil
        settingsWindow.close()
    }

    func rerunOnboarding() {
        closeSettings()
        updatePreferences { $0.hasCompletedOnboarding = false }
        showPopover()
    }

    func scanMountedVolumes(excluding excludedURL: URL? = nil) {
        guard case .idle = phase else { return }
        scanError = nil
        for url in FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? [] {
            if let excludedURL, Self.sameVolume(url, excludedURL) { continue }
            handleMount(url)
            if case .idle = phase { continue }
            break
        }
    }

    private static func sameVolume(_ a: URL, _ b: URL) -> Bool {
        a.standardizedFileURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            == b.standardizedFileURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    private func handleMount(_ url: URL) {
        let keys: Set<URLResourceKey> = [.volumeUUIDStringKey, .volumeIsRemovableKey, .volumeIsEjectableKey,
                                         .volumeLocalizedNameKey, .volumeNameKey, .volumeIsInternalKey]
        let v = try? url.resourceValues(forKeys: keys)
        let removable = (v?.volumeIsRemovable ?? false) || (v?.volumeIsEjectable ?? false)
        let uuid = v?.volumeUUIDString ?? url.path
        let name = v?.volumeLocalizedName ?? v?.volumeName ?? url.lastPathComponent
        let cardBefore = coordinator.currentCard
        coordinator.volumeDidMount(url: url, uuid: uuid, name: name, isRemovable: removable)
        if coordinator.currentCard == cardBefore {
            volumeGeneration &+= 1
            if case .review(let model) = phase {
                model.reloadExistingFolders()
            }
        }
    }

    private func handleUnmount(_ url: URL) {
        let cardBefore = coordinator.currentCard
        coordinator.volumeDidUnmount(url: url)
        if coordinator.currentCard == nil, cardBefore != nil {
            if case .idle = phase {
                scanMountedVolumes(excluding: url)
            }
        } else if coordinator.currentCard == cardBefore {
            volumeGeneration &+= 1
            if case .review(let model) = phase {
                model.reloadExistingFolders()
            }
        }
    }

    // MARK: PanelPresenting

    func setBadge(_ on: Bool) { statusItem.setBadge(on) }

    func presentCard(_ card: MountedCard, openPanel: Bool) {
        if case .copying = phase {
            pendingCard = card
            return
        }
        beginScan(card)
        if openPanel { showPopover() }
    }

    func cardRemoved(volumeURL: URL) {
        Thumbnails.shared.clear()
        switch phase {
        case .idle:
            scanError = nil
            if let card = currentCard, Self.sameVolume(card.volumeURL, volumeURL) {
                currentCard = nil
            }
        case .scanning, .review:
            duplicateRefreshTask?.cancel()
            duplicateRefreshTask = nil
            phase = .idle
            currentCard = nil
            showTimeSheet = false
        case .done:
            if let card = currentCard, Self.sameVolume(card.volumeURL, volumeURL) {
                currentCard = nil
            }
        case .copying(var s):
            if let card = currentCard, Self.sameVolume(card.volumeURL, volumeURL) {
                engine?.cancel()
                s.cancelling = true
                phase = .copying(s)
                currentCard = nil
            }
        }
        if let pending = pendingCard, Self.sameVolume(pending.volumeURL, volumeURL) {
            pendingCard = nil
        }
    }

    // MARK: Scanning

    private func beginScan(_ card: MountedCard) {
        if currentCard != card {
            Thumbnails.shared.clear()
        }
        duplicateRefreshTask?.cancel()
        duplicateRefreshTask = nil
        phase = .scanning(card)
        currentCard = card
        scanError = nil
        importError = nil
        showTimeSheet = false
        let prefs = preferences
        let record = ledger.record(for: card.volumeUUID)
        currentRecord = record
        Task {
            let scanned: Result<([MediaItem], Set<String>), Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let items = try CardScanner(includeProxies: prefs.includeProxies).scan(volumeRoot: card.volumeURL)
                    var imported: Set<String> = []
                    if let dest = prefs.destinationPath {
                        let keys = DuplicateFinder.existingKeys(underDestination: URL(fileURLWithPath: dest, isDirectory: true))
                        imported = DuplicateFinder.alreadyImportedIDs(items, existing: keys)
                    }
                    return .success((items, imported))
                } catch {
                    return .failure(error)
                }
            }.value
            guard case .scanning(let c) = self.phase, c == card else { return }
            switch scanned {
            case .success(let (items, imported)):
                let model = ImportSessionModel(card: card, items: items, record: record, preferences: prefs,
                                               alreadyImported: imported,
                                               availableBytes: { url in try? SpaceChecker.availableBytes(at: URL(fileURLWithPath: url.path)) })
                self.phase = .review(model)
            case .failure(let error):
                self.scanError = "Could not read \(card.name): \(error.localizedDescription)"
                self.phase = .idle
                self.currentCard = nil
                self.currentRecord = nil
                self.statusItem.setBadge(false)
            }
        }
    }

    // MARK: Popover & Dynamic Sizing

    var idleRecentFolders: [EventFolder] {
        let _ = volumeGeneration
        guard let path = preferences.destinationPath else { return [] }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else { return [] }
        return Array(EventFolders.list(under: url).prefix(3))
    }

    var preferredPopoverSize: NSSize {
        if needsOnboarding {
            return NSSize(width: 460, height: 536)
        }
        switch phase {
        case .idle:
            let recentCount = idleRecentFolders.count
            let base: CGFloat = 176
            let statusExtra: CGFloat = scanError != nil ? 68 : 26
            let updateExtra: CGFloat = bannerAvailableRelease != nil ? 62 : 0
            let recentExtra: CGFloat = recentCount > 0 ? CGFloat(24 + recentCount * 30) : 0
            return NSSize(width: 360, height: base + statusExtra + updateExtra + recentExtra)
        case .scanning:
            return NSSize(width: 360, height: 180)
        case .review:
            return NSSize(width: 680, height: 580)
        case .copying:
            return NSSize(width: 460, height: 310)
        case .done(let state):
            let r = state.result
            var height: CGFloat = 280
            if r.secondaryEventFolder != nil { height += 22 }
            if !r.failed.isEmpty { height += 48 }
            if !r.timeShiftFailures.isEmpty { height += 22 }
            if !r.deletedFromCard.isEmpty { height += 20 }
            if state.ejected { height += 20 }
            if importError != nil { height += 24 }
            return NSSize(width: 430, height: min(height, 430))
        }
    }

    private func syncPopoverSize() {
        let target = preferredPopoverSize
        if popover.contentSize != target {
            popover.contentSize = target
        }
    }

    @objc func togglePopover(_ sender: Any?) {
        if popover.isShown { popover.performClose(sender) } else { showPopover() }
    }

    func showPopover() {
        guard let button = statusItem.item.button else { return }
        syncPopoverSize()
        NSApp.activate(ignoringOtherApps: true)
        if !popover.isShown {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    func chooseDefaultDestination() {
        let start = preferences.destinationPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        if let url = chooseFolder(startingAt: start) {
            setPrimaryDestination(url)
        }
        showPopover()
    }

    func closePopover() { popover.performClose(nil) }

    // MARK: Status Menu & App Lifecycle

    private func makeStatusMenu() -> NSMenu {
        closePopover()
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "Open CardDock", action: #selector(openFromMenu(_:)), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        let updateTitle: String
        if let release = availableRelease {
            updateTitle = "Update Available (\(release.tagName))…"
        } else {
            updateTitle = "Check for Updates…"
        }
        let updateItem = NSMenuItem(title: updateTitle, action: #selector(checkUpdatesFromMenu(_:)), keyEquivalent: "")
        updateItem.target = self
        menu.addItem(updateItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu(_:)), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit CardDock", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func openFromMenu(_ sender: Any?) {
        showPopover()
    }

    @objc private func checkUpdatesFromMenu(_ sender: Any?) {
        openSettings(tab: .updates)
        checkForUpdates(manual: true)
    }

    @objc private func openSettingsFromMenu(_ sender: Any?) {
        openSettings()
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    // MARK: Preferences

    private static let sameBackupFolderMessage = "Backup drive must be a different folder from your primary destination."

    private static func sameFolder(_ a: URL, _ b: URL) -> Bool {
        a.resolvingSymlinksInPath().standardizedFileURL.path == b.resolvingSymlinksInPath().standardizedFileURL.path
    }

    func setPrimaryDestination(_ url: URL) {
        if case .review(let model) = phase {
            setDestination(url, for: model)
            return
        }
        backupFolderError = nil
        updatePreferences {
            $0.destinationPath = url.path
            if let sec = $0.secondaryDestinationPath,
               Self.sameFolder(URL(fileURLWithPath: sec, isDirectory: true), url) {
                $0.secondaryDestinationPath = nil
            }
        }
    }

    func setDestination(_ url: URL, for model: ImportSessionModel) {
        model.destination = url
        importError = nil
        backupFolderError = nil
        let conflictsWithPref = preferences.secondaryDestinationPath.map {
            Self.sameFolder(URL(fileURLWithPath: $0, isDirectory: true), url)
        } ?? false
        if conflictsWithPref || model.secondaryDestination.map({ Self.sameFolder($0, url) }) == true {
            model.secondaryDestination = nil
        }
        updatePreferences {
            $0.destinationPath = url.path
            if conflictsWithPref { $0.secondaryDestinationPath = nil }
        }
        refreshAlreadyImported(for: model, destination: url)
    }

    func setSecondaryDestination(_ url: URL?, for model: ImportSessionModel) {
        if let url,
           let primary = model.destination ?? preferences.destinationPath.map({ URL(fileURLWithPath: $0, isDirectory: true) }),
           Self.sameFolder(url, primary) {
            importError = Self.sameBackupFolderMessage
            return
        }
        model.secondaryDestination = url
        importError = nil
        backupFolderError = nil
        updatePreferences { $0.secondaryDestinationPath = url?.path }
    }

    func setSecondaryDestinationFromSettings(_ url: URL?) {
        let primary: URL? = {
            if case .review(let model) = phase, let dest = model.destination { return dest }
            return preferences.destinationPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
        }()
        if let url, let primary, Self.sameFolder(url, primary) {
            backupFolderError = Self.sameBackupFolderMessage
            return
        }
        backupFolderError = nil
        if case .review(let model) = phase {
            model.secondaryDestination = url
            importError = nil
        }
        updatePreferences { $0.secondaryDestinationPath = url?.path }
    }

    private func refreshAlreadyImported(for model: ImportSessionModel, destination url: URL) {
        duplicateRefreshTask?.cancel()
        let items = model.items
        duplicateRefreshTask = Task { [weak self] in
            let imported = await Task.detached(priority: .userInitiated) {
                let keys = DuplicateFinder.existingKeys(underDestination: url)
                return DuplicateFinder.alreadyImportedIDs(items, existing: keys)
            }.value
            guard !Task.isCancelled,
                  let self,
                  case .review(let current) = self.phase,
                  current === model,
                  current.destination == url else { return }
            current.updateAlreadyImported(imported)
        }
    }

    func updatePreferences(_ change: (inout Preferences) -> Void) {
        let before = preferences
        change(&preferences)
        try? prefsStore.save(preferences)
        if before.launchAtLogin != preferences.launchAtLogin { applyLaunchAtLogin() }

        if !needsOnboarding, before.enabledBrands != preferences.enabledBrands, case .idle = phase {
            scanMountedVolumes()
        }

        if before.includeProxies != preferences.includeProxies, case .review(let model) = phase {
            beginScan(model.card)
            return
        }

        if case .review(let model) = phase {
            if before.clusterGapHours != preferences.clusterGapHours, model.gapHours != preferences.clusterGapHours {
                model.gapHours = preferences.clusterGapHours
            }
            if before.ejectWhenDone != preferences.ejectWhenDone, model.ejectWhenDone != preferences.ejectWhenDone {
                model.ejectWhenDone = preferences.ejectWhenDone
            }
            if before.folderLayout != preferences.folderLayout, model.folderLayout != preferences.folderLayout {
                model.folderLayout = preferences.folderLayout
            }
            if before.shiftVideoTimestamps != preferences.shiftVideoTimestamps,
               model.shiftVideoTimestamps != preferences.shiftVideoTimestamps {
                model.shiftVideoTimestamps = preferences.shiftVideoTimestamps
            }
            if before.secondaryDestinationPath != preferences.secondaryDestinationPath {
                model.secondaryDestination = preferences.secondaryDestinationPath.map { URL(fileURLWithPath: $0, isDirectory: true) }
            }
        }
    }

    private func applyLaunchAtLogin() {
        guard isBundled else { return }
        let service = SMAppService.mainApp
        do {
            if preferences.launchAtLogin {
                if service.status != .enabled { try service.register() }
            } else if service.status == .enabled {
                try service.unregister()
            }
        } catch {
            NSLog("CardDock: launch at login change failed: \(error)")
        }
    }

    func chooseFolder(startingAt: URL?) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose where event folders are created."
        if let dir = startingAt {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue {
                panel.directoryURL = dir
            }
        }
        let previousBehavior = popover.behavior
        popover.behavior = .applicationDefined
        defer { popover.behavior = previousBehavior }
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    func choosePhonePhoto() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image]
        panel.prompt = "Match Photo"
        panel.message = "Choose a phone photo taken around the same moment as the reference shot."
        let previousBehavior = popover.behavior
        popover.behavior = .applicationDefined
        defer { popover.behavior = previousBehavior }
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    // MARK: Eject

    func ejectCurrentCard() {
        guard let card = currentCard else { return }
        do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: card.volumeURL)
        } catch {
            importError = "Could not eject \(card.name): \(error.localizedDescription)"
        }
    }

    // MARK: Import

    func startImport(_ model: ImportSessionModel) {
        let request: ImportRequest
        do {
            request = try model.makeRequest()
        } catch {
            importError = Self.describe(error)
            return
        }
        let folder = request.existingFolderName
            ?? (try? ImportPlanner.relativeEventPath(eventName: request.eventName, items: request.items,
                                                     photoOffset: request.photoOffset,
                                                     shiftVideos: request.shiftVideoTimestamps,
                                                     layout: request.folderLayout,
                                                     calendar: request.calendar))
            ?? request.eventName
        let total = ImportPlanner.requiredBytes(request.items)
        let card = model.card
        let mode = model.mode
        let ejectWhenDone = model.ejectWhenDone
        let record = currentRecord ?? CardRecord(volumeUUID: card.volumeUUID)

        let engine = ImportEngine()
        self.engine = engine
        duplicateRefreshTask?.cancel()
        duplicateRefreshTask = nil
        importError = nil
        showTimeSheet = false
        phase = .copying(CopyState(folderName: folder,
                                   backupDestinationName: request.secondaryDestinationRoot?.lastPathComponent,
                                   progress: CopyProgress(filesDone: 0, filesTotal: request.items.count, bytesDone: 0, bytesTotal: total),
                                   startedAt: Date(),
                                   writesTime: request.photoOffset != 0 ? TimeOffsetAdvisor.format(request.photoOffset) : nil,
                                   shiftsVideos: request.shiftVideoTimestamps,
                                   deletes: request.deleteAfterImport, ejects: ejectWhenDone))
        statusItem.setBadge(false)
        statusItem.setProgress(0)

        let onProgress: @Sendable (CopyProgress) -> Void = { [weak self] p in
            guard let controller = self else { return }
            Task { @MainActor in controller.updateProgress(p) }
        }

        Task { [weak self] in
            do {
                let result = try await engine.run(request, progress: onProgress)
                self?.finish(result: result, request: request, mode: mode, record: record,
                             ejectWhenDone: ejectWhenDone, bytes: total)
            } catch {
                if error as? ImportError == .existingFolderMissing {
                    model.reloadExistingFolders()
                    model.target = .newEvent
                }
                guard let self else { return }
                self.statusItem.setProgress(nil)
                self.statusItem.setBadge(self.currentCard != nil)
                self.importError = Self.describe(error)
                self.phase = .review(model)
            }
            self?.engine = nil
        }
    }

    private func updateProgress(_ p: CopyProgress) {
        guard case .copying(var s) = phase else { return }
        if p.filesDone >= s.progress.filesDone { s.progress = p }
        phase = .copying(s)
        statusItem.setProgress(p.fraction)
    }

    func cancelImport() {
        engine?.cancel()
        if case .copying(var s) = phase {
            s.cancelling = true
            phase = .copying(s)
        }
    }

    private func finish(result: ImportResult, request: ImportRequest, mode: SelectionMode, record: CardRecord,
                        ejectWhenDone: Bool, bytes: Int64) {
        statusItem.setProgress(nil)
        if !result.importedItemIDs.isEmpty {
            let updated = CardLedger.updated(record, after: result, items: request.items, mode: mode,
                                             eventName: Self.ledgerEventName(for: request), at: Date())
            try? ledger.save(updated)
            currentRecord = updated
        }
        updatePreferences { $0.destinationPath = request.destinationRoot.path }

        var ejected = false
        for action in PostImportPlanner.actions(for: result, ejectWhenDone: ejectWhenDone) {
            switch action {
            case let .notify(title, body, folder):
                postNotification(title: title, body: body, folder: folder)
            case .eject:
                if let card = currentCard {
                    do {
                        try NSWorkspace.shared.unmountAndEjectDevice(at: card.volumeURL)
                        ejected = true
                    } catch {
                        importError = "Could not eject \(card.name): \(error.localizedDescription)"
                    }
                }
            }
        }
        if ejected {
            currentCard = nil
        }
        phase = .done(DoneState(result: result, bytes: bytes, ejected: ejected))
        if !ejected { statusItem.setBadge(currentCard != nil) }

        if let next = pendingCard {
            pendingCard = nil
            beginScan(next)
        }
    }

    func dismissDone() {
        importError = nil
        if let card = currentCard, coordinator.currentCard == card {
            beginScan(card)
        } else {
            phase = .idle
            currentCard = nil
        }
        closePopover()
    }

    /// The bare event name to remember for this card. For an existing folder (rev 3) the
    /// `yyyy-MM-dd ` prefix is dropped so the next prefill does not get a second date.
    static func ledgerEventName(for request: ImportRequest) -> String {
        guard let existing = request.existingFolderName else { return ImportPlanner.sanitize(request.eventName) }
        let leaf = existing.split(separator: "/").last.map(String.init) ?? existing
        let chars = Array(leaf)
        if chars.count > 11, chars[10] == " ", chars[4] == "-", chars[7] == "-",
           chars.prefix(10).enumerated().allSatisfy({ $0.offset == 4 || $0.offset == 7 || $0.element.isNumber }) {
            return ImportPlanner.sanitize(String(chars.dropFirst(11)))
        }
        return ImportPlanner.sanitize(leaf)
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case ImportError.emptyEventName: return "Enter an event name."
        case ImportError.nothingSelected: return "Nothing is selected."
        case ImportError.noDestination: return "Choose a destination folder."
        case ImportError.existingFolderMissing:
            return "That event folder no longer exists. Pick another folder or start a new event. Nothing has been copied."
        case ImportError.insufficientSpace(let short):
            return "Not enough space on destination. You need \(Fmt.bytes(short)) more. Nothing has been copied."
        case ImportError.insufficientBackupSpace(let short):
            return "Not enough space on your backup drive. You need \(Fmt.bytes(short)) more. Nothing has been copied."
        case let cocoa as CocoaError where cocoa.code == .fileReadNoSuchFile || cocoa.code == .fileNoSuchFile:
            return "The destination folder is unavailable. Reconnect the drive or choose another folder. Nothing has been copied."
        case let posix as POSIXError where posix.code == .ENOENT:
            return "The destination folder is unavailable. Reconnect the drive or choose another folder. Nothing has been copied."
        default: return error.localizedDescription
        }
    }

    // MARK: Notifications

    private func postNotification(title: String, body: String, folder: URL) {
        guard isBundled else {
            NSLog("CardDock: \(title): \(body)")
            return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.categoryIdentifier = Self.notificationCategory
        content.userInfo = ["folder": folder.path]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let id = response.actionIdentifier
        let path = response.notification.request.content.userInfo["folder"] as? String
        if let path, id == Self.showInFinderAction || id == UNNotificationDefaultActionIdentifier {
            DispatchQueue.main.async {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func showInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: Auto-Updates (GitHub Releases)

    var currentAppVersion: AppVersion {
        if let raw = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           let parsed = AppVersion(raw) {
            return parsed
        }
        return AppVersion(major: 1, minor: 0, patch: 0)
    }

    var availableRelease: ReleaseInfo? {
        switch updateState {
        case .available(let r), .downloading(let r): return r
        default: return nil
        }
    }

    var bannerAvailableRelease: ReleaseInfo? {
        guard let release = availableRelease,
              preferences.skippedUpdateVersion != release.tagName else { return nil }
        return release
    }

    private func startAutoUpdateLoop() {
        autoUpdateLoopTask?.cancel()
        autoUpdateLoopTask = Task { [weak self] in
            // Short startup delay so launch stays instant.
            try? await Task.sleep(nanoseconds: 5_000_000_000)
            while !Task.isCancelled {
                if let self, self.preferences.automaticallyCheckForUpdates,
                   UpdateChecker.shouldAutoCheck(lastCheck: self.preferences.lastUpdateCheckAt) {
                    self.checkForUpdates(manual: false)
                }
                // Re-evaluate every 6 hours; actual network call is throttled to 24 hours.
                try? await Task.sleep(nanoseconds: 6 * 3600 * 1_000_000_000)
            }
        }
    }

    func checkForUpdates(manual: Bool) {
        if case .checking = updateState { return }
        if case .downloading = updateState { return }
        if manual { updateState = .checking }

        let current = currentAppVersion
        let checker = updateChecker
        updateTask?.cancel()
        updateTask = Task { [weak self] in
            do {
                let outcome = try await checker.check(currentVersion: current)
                guard !Task.isCancelled, let self else { return }
                self.updatePreferences { $0.lastUpdateCheckAt = Date() }
                switch outcome {
                case .updateAvailable(let release):
                    if manual, self.preferences.skippedUpdateVersion == release.tagName {
                        self.updatePreferences { $0.skippedUpdateVersion = nil }
                    }
                    self.updateState = .available(release)
                case .upToDate:
                    self.updateState = manual ? .upToDate : .idle
                }
            } catch {
                guard !Task.isCancelled, let self else { return }
                if manual {
                    self.updateState = .failed(error.localizedDescription)
                }
            }
        }
    }

    func skipUpdate(_ release: ReleaseInfo) {
        updatePreferences { $0.skippedUpdateVersion = release.tagName }
    }

    func openReleasePage(_ release: ReleaseInfo) {
        NSWorkspace.shared.open(release.releasePageURL)
    }

    /// Downloads the release DMG, verifies its SHA-256 against SHA256SUMS.txt when present, and opens it.
    func downloadAndOpenUpdate(_ release: ReleaseInfo) {
        guard let dmgURL = release.dmgDownloadURL else {
            openReleasePage(release)
            return
        }
        if case .downloading = updateState { return }
        updateState = .downloading(release)

        updateTask?.cancel()
        updateTask = Task { [weak self] in
            do {
                let (tempFile, response) = try await URLSession.shared.download(from: dmgURL)
                var tempFileMoved = false
                defer {
                    if !tempFileMoved {
                        try? FileManager.default.removeItem(at: tempFile)
                    }
                }
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw UpdateCheckError.http(http.statusCode)
                }
                guard !Task.isCancelled else { return }

                let fileName = dmgURL.lastPathComponent

                // Verify SHA-256 checksum against the release's SHA256SUMS.txt BEFORE moving into ~/Downloads.
                if let sumsURL = release.checksumsURL {
                    let (sumsData, sumsResp) = try await URLSession.shared.data(from: sumsURL)
                    guard let sumsHTTP = sumsResp as? HTTPURLResponse else {
                        throw UpdateCheckError.malformedResponse
                    }
                    try await Task.detached(priority: .userInitiated) {
                        try UpdateChecker.verifyDownloadedAsset(at: tempFile, fileName: fileName,
                                                                checksumsData: sumsData, statusCode: sumsHTTP.statusCode)
                    }.value
                }

                guard !Task.isCancelled, let self else { return }

                let destDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                    ?? FileManager.default.temporaryDirectory
                let destURL = ImportPlanner.uniqueDestination(for: destDir.appendingPathComponent(fileName))
                try FileManager.default.moveItem(at: tempFile, to: destURL)
                tempFileMoved = true

                self.updateState = .available(release)
                NSWorkspace.shared.open(destURL)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.updateState = .failed(error.localizedDescription)
            }
        }
    }

    // MARK: Google Photos anchor

    var googleConnected: Bool { preferences.googleAccountEmail != nil && (googleAuth?.hasStoredToken ?? false) }

    func disconnectGoogle() {
        googleAuth?.disconnect()
        updatePreferences { $0.googleAccountEmail = nil }
    }

    func cancelGooglePick() {
        googleTask?.cancel()
        googleTask = nil
        googleTaskID = nil
        googleBusy = false
        googleStatus = nil
    }

    /// Sign in if needed, open the Picker in the browser, poll, and anchor `cameraItemID` to the first picked photo.
    func chooseFromGooglePhotos(model: ImportSessionModel, cameraItemID: String) {
        guard let auth = googleAuth, !googleBusy else { return }
        googleBusy = true
        googleStatus = nil
        let taskID = UUID()
        googleTaskID = taskID
        googleTask = Task {
            defer {
                if self.googleTaskID == taskID {
                    self.googleBusy = false
                    self.googleTask = nil
                    self.googleTaskID = nil
                }
            }
            let client = GooglePhotosPickerClient(http: URLSessionHTTPClient(),
                                                  accessToken: { try await auth.validAccessToken() })
            var sessionID: String?
            do {
                if !auth.hasStoredToken {
                    self.googleStatus = "Signing in to Google…"
                    let email = try await auth.signIn()
                    self.updatePreferences { $0.googleAccountEmail = email ?? "Google account" }
                } else if self.preferences.googleAccountEmail == nil {
                    self.updatePreferences { $0.googleAccountEmail = "Google account" }
                }
                var session = try await client.createSession()
                sessionID = session.id
                if let url = URL(string: session.pickerURL.absoluteString + "/autoclose") {
                    NSWorkspace.shared.open(url)
                }
                self.googleStatus = "Pick one phone photo in your browser, then press Done there…"
                let deadline = Date().addingTimeInterval(10 * 60)
                while !session.mediaItemsSet {
                    guard Date() < deadline else {
                        sessionID = nil
                        try? await client.deleteSession(id: session.id)
                        self.googleStatus = "Timed out waiting for a pick. Try again."
                        return
                    }
                    try await Task.sleep(nanoseconds: UInt64(max(1, session.pollInterval) * 1_000_000_000))
                    session = try await client.getSession(id: session.id)
                }
                let photos = try await client.pickedPhotos(sessionID: session.id)
                sessionID = nil
                try? await client.deleteSession(id: session.id)
                guard let first = photos.first else {
                    self.googleStatus = "No photo was picked."
                    return
                }
                model.setAnchor(cameraItemID: cameraItemID, phoneDate: first.createTime)
                self.googleStatus = nil
                self.showPopover()
            } catch where error is CancellationError || (Task.isCancelled && (error as? URLError)?.code == .cancelled) {
                if let id = sessionID {
                    sessionID = nil
                    Task.detached { try? await client.deleteSession(id: id) }
                }
                if self.googleTaskID == taskID { self.googleStatus = nil }
            } catch GoogleAuthError.cancelled {
                if self.googleTaskID == taskID { self.googleStatus = nil }
            } catch {
                if let id = sessionID {
                    sessionID = nil
                    Task.detached { try? await client.deleteSession(id: id) }
                }
                if !auth.hasStoredToken && self.preferences.googleAccountEmail != nil {
                    self.updatePreferences { $0.googleAccountEmail = nil }
                }
                if self.googleTaskID == taskID {
                    self.googleStatus = "Google Photos: \(error.localizedDescription)"
                    self.showPopover()
                }
            }
        }
    }
}
