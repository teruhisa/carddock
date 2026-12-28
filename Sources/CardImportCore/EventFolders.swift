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
    /// R47: non-hidden subdirectories named `yyyy-MM-dd <something>` (at root or inside `YYYY/`), newest `modified` first.
    public static func list(under root: URL) -> [EventFolder] {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: root.path) else { return [] }
        var result: [EventFolder] = []

        func collectEvent(relativeName: String, url: URL) {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
                  let own = modificationDate(url) else { return }
            var latest = own
            for sub in ["Photos", "Photos/RAW", "Photos/JPG", "Videos"] {
                let s = url.appendingPathComponent(sub, isDirectory: true)
                var subIsDir: ObjCBool = false
                if fm.fileExists(atPath: s.path, isDirectory: &subIsDir), subIsDir.boolValue,
                   let d = modificationDate(s), d > latest {
                    latest = d
                }
            }
            result.append(EventFolder(name: relativeName, modified: latest))
        }

        for name in names where !name.hasPrefix(".") {
            let url = root.appendingPathComponent(name, isDirectory: true)
            if isEventName(name) {
                collectEvent(relativeName: name, url: url)
            } else if isYearFolder(name) {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue,
                      let subNames = try? fm.contentsOfDirectory(atPath: url.path) else { continue }
                for subName in subNames where !subName.hasPrefix(".") && isEventName(subName) {
                    collectEvent(relativeName: "\(name)/\(subName)", url: url.appendingPathComponent(subName, isDirectory: true))
                }
            }
        }
        return result.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.name < $1.name }
    }

    /// R48: first folder modified within `within` seconds before `now`.
    public static func mostRecent(_ folders: [EventFolder], now: Date, within: TimeInterval = 24 * 3600) -> EventFolder? {
        folders.first { $0.modified <= now && now.timeIntervalSince($0.modified) <= within }
    }

    static func isYearFolder(_ name: String) -> Bool {
        let chars = Array(name)
        return chars.count == 4 && chars.allSatisfy { $0.isASCII && $0.isNumber }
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

    /// Validates an existing folder reference: either a safe single segment or `YYYY/<event-folder>`.
    static func isSafeExistingRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.contains("\\") else { return false }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        switch parts.count {
        case 1:
            let p = parts[0]
            return !p.isEmpty && p != "." && p != ".."
        case 2:
            return isYearFolder(parts[0]) && isEventName(parts[1])
        default:
            return false
        }
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }
}

public enum EventTarget: Equatable, Sendable { case newEvent, existing(String) }
