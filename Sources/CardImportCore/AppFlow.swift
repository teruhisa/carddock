import Foundation

public struct MountedCard: Equatable, Sendable {
    public let volumeURL: URL
    public let volumeUUID: String
    public let name: String
    public let brand: CameraBrand
    public init(volumeURL: URL, volumeUUID: String, name: String, brand: CameraBrand) {
        self.volumeURL = volumeURL
        self.volumeUUID = volumeUUID
        self.name = name
        self.brand = brand
    }
}

public enum CardGate {
    public static func accept(brand: CameraBrand?, enabled: Set<CameraBrand>) -> Bool {
        guard let brand else { return false }
        if enabled.contains(brand) { return true }
        return brand != .generic && enabled.contains(.generic)
    }
}

@MainActor public protocol PanelPresenting: AnyObject {
    func setBadge(_ on: Bool)
    func presentCard(_ card: MountedCard, openPanel: Bool)
    func cardRemoved(volumeURL: URL)
}

@MainActor public final class MountCoordinator {
    private let preferences: () -> Preferences
    private let scanner: CardScanner
    private let presenter: any PanelPresenting

    public private(set) var currentCard: MountedCard?

    public init(preferences: @escaping () -> Preferences, scanner: CardScanner, presenter: any PanelPresenting) {
        self.preferences = preferences
        self.scanner = scanner
        self.presenter = presenter
    }

    public func volumeDidMount(url: URL, uuid: String, name: String, isRemovable: Bool) {
        guard isRemovable else { return }
        let prefs = preferences()
        let brand = scanner.detectBrand(volumeRoot: url)
        guard let brand, CardGate.accept(brand: brand, enabled: prefs.enabledBrands) else { return }
        let card = MountedCard(volumeURL: url, volumeUUID: uuid, name: name, brand: brand)
        currentCard = card
        presenter.setBadge(true)
        presenter.presentCard(card, openPanel: prefs.autoOpenPanel)
    }

    public func volumeDidUnmount(url: URL) {
        guard let card = currentCard, Self.same(card.volumeURL, url) else { return }
        currentCard = nil
        presenter.cardRemoved(volumeURL: card.volumeURL)
        presenter.setBadge(false)
    }

    static func same(_ a: URL, _ b: URL) -> Bool {
        func norm(_ u: URL) -> String {
            var p = u.standardizedFileURL.path
            while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
            return p
        }
        return norm(a) == norm(b)
    }
}

public enum PostImportAction: Equatable, Sendable { case notify(title: String, body: String, folder: URL), eject }

public enum PostImportPlanner {
    public static func actions(for result: ImportResult, ejectWhenDone: Bool) -> [PostImportAction] {
        func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
        let n = result.importedItemIDs.count
        let title: String
        if result.cancelled {
            title = "Import cancelled"
        } else if result.failed.isEmpty {
            title = "Imported \(plural(n, "file"))"
        } else {
            title = "Imported \(plural(n, "file")), \(result.failed.count) failed"
        }
        let body = "\(plural(result.photoCount, "photo")), \(plural(result.videoCount, "video")) → \(result.eventFolder.lastPathComponent)"
        var actions: [PostImportAction] = [.notify(title: title, body: body, folder: result.eventFolder)]
        if ejectWhenDone && !result.cancelled && result.failed.isEmpty { actions.append(.eject) }
        return actions
    }
}
