import Foundation

public enum MediaKind: String, Codable, Sendable { case photo, video }

public enum CameraBrand: String, Codable, CaseIterable, Sendable {
    case sony, dji, gopro, insta360, canon, nikon, fujifilm, generic
}

public struct Sidecar: Hashable, Sendable {
    public let url: URL
    public let size: Int64
    public init(url: URL, size: Int64) {
        self.url = url
        self.size = size
    }
}

public struct MediaItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let url: URL
    public let kind: MediaKind
    public let captureDate: Date
    public let size: Int64
    public let sidecars: [Sidecar]
    public let cameraUTCOffsetSeconds: Int?

    public var totalBytes: Int64 { size + sidecars.reduce(0) { $0 + $1.size } }

    public init(id: String, url: URL, kind: MediaKind, captureDate: Date, size: Int64,
                sidecars: [Sidecar] = [], cameraUTCOffsetSeconds: Int? = nil) {
        self.id = id
        self.url = url
        self.kind = kind
        self.captureDate = captureDate
        self.size = size
        self.sidecars = sidecars
        self.cameraUTCOffsetSeconds = cameraUTCOffsetSeconds
    }
}

extension Array where Element == MediaItem {
    /// Ascending by capture date, then id.
    func sortedByCapture() -> [MediaItem] {
        sorted { a, b in
            a.captureDate != b.captureDate ? a.captureDate < b.captureDate : a.id < b.id
        }
    }
}
