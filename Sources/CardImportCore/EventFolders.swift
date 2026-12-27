import Foundation

// MARK: Existing event folders (rev 3)

public struct EventFolder: Equatable, Sendable {
    public let name: String
    public let modified: Date
    public init(name: String, modified: Date) {
        self.name = name
        self.modified = modified
    }
}

public enum EventFolders {
    /// R47: immediate, non-hidden subdirectories named `yyyy-MM-dd <something>`, newest `modified` first.
    public static func list(under root: URL) -> [EventFolder] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return [] }
        var result: [EventFolder] = []
        for name in names where !name.hasPrefix(".") && isEventName(name) {
            let url = root.appendingPathComponent(name, isDirectory: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
                  let own = modificationDate(url) else { continue }
            var latest = own
            for sub in ["Photos", "Videos"] {
                let s = url.appendingPathComponent(sub, isDirectory: true)
                var subIsDir: ObjCBool = false
                if fm.fileExists(atPath: s.path, isDirectory: &subIsDir), subIsDir.boolValue,
                   let d = modificationDate(s), d > latest {
                    latest = d
                }
            }
            result.append(EventFolder(name: name, modified: latest))
        }
        return result.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.name < $1.name }
    }

    /// R48: first folder modified within `within` seconds before `now`.
    public static func mostRecent(_ folders: [EventFolder], now: Date, within: TimeInterval = 24 * 3600) -> EventFolder? {
        folders.first { $0.modified <= now && now.timeIntervalSince($0.modified) <= within }
    }

    static func isEventName(_ name: String) -> Bool {
        let chars = Array(name)
        guard chars.count >= 12, chars[10] == " " else { return false }
        for (i, c) in chars.prefix(10).enumerated() {
            if i == 4 || i == 7 {
                if c != "-" { return false }
            } else if !(c.isASCII && c.isNumber) {
                return false
            }
        }
        return true
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}

public enum EventTarget: Equatable, Sendable { case newEvent, existing(String) }
