import Foundation
import CryptoKit

public protocol HTTPClient: Sendable { func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) }

/// URLSession-backed client for the app.
public struct URLSessionHTTPClient: HTTPClient {
    public init() {}
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw GooglePhotosError.malformedResponse }
        return (data, http)
    }
}

public struct GoogleConfig: Equatable, Sendable {
    public let clientID: String
    public let redirectURI: String
    public init(clientID: String, redirectURI: String) {
        self.clientID = clientID
        self.redirectURI = redirectURI
    }

    public static func load(infoDictionary: [String: Any]) -> GoogleConfig? {
        guard let id = infoDictionary["GooglePhotosClientID"] as? String, !id.isEmpty,
              let redirect = infoDictionary["GooglePhotosRedirectURI"] as? String, !redirect.isEmpty else { return nil }
        return GoogleConfig(clientID: id, redirectURI: redirect)
    }
}

public enum PKCE {
    static let charset = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    public static func makeVerifier() -> String {
        var rng = SystemRandomNumberGenerator()
        return String((0..<64).map { _ in charset[Int(rng.next(upperBound: UInt(charset.count)))] })
    }

    public static func challenge(for verifier: String) -> String {
        base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
    }

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

public enum GoogleOAuth {
    public static let scope = "https://www.googleapis.com/auth/photospicker.mediaitems.readonly"
    static let authEndpoint = "https://accounts.google.com/o/oauth2/v2/auth"
    static let tokenEndpoint = "https://oauth2.googleapis.com/token"

    public static func authorizationURL(config: GoogleConfig, challenge: String, state: String) -> URL {
        var c = URLComponents(string: authEndpoint)!
        c.queryItems = [
            URLQueryItem(name: "client_id", value: config.clientID),
            URLQueryItem(name: "redirect_uri", value: config.redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
        ]
        return c.url!
    }

    public static func tokenRequest(config: GoogleConfig, code: String, verifier: String) -> URLRequest {
        formRequest([
            ("grant_type", "authorization_code"),
            ("code", code),
            ("code_verifier", verifier),
            ("client_id", config.clientID),
            ("redirect_uri", config.redirectURI),
        ])
    }

    /// Refresh-token grant, used by the app shell.
    public static func refreshRequest(config: GoogleConfig, refreshToken: String) -> URLRequest {
        formRequest([
            ("grant_type", "refresh_token"),
            ("refresh_token", refreshToken),
            ("client_id", config.clientID),
        ])
    }

    static func formRequest(_ fields: [(String, String)]) -> URLRequest {
        var r = URLRequest(url: URL(string: tokenEndpoint)!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data(fields.map { "\(formEncode($0.0))=\(formEncode($0.1))" }.joined(separator: "&").utf8)
        return r
    }

    static func formEncode(_ s: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
    }
}

public struct PickerSession: Equatable, Sendable {
    public let id: String
    public let pickerURL: URL
    public let pollInterval: TimeInterval
    public let mediaItemsSet: Bool
    public init(id: String, pickerURL: URL, pollInterval: TimeInterval, mediaItemsSet: Bool) {
        self.id = id
        self.pickerURL = pickerURL
        self.pollInterval = pollInterval
        self.mediaItemsSet = mediaItemsSet
    }
}

public struct PickedPhoto: Equatable, Sendable {
    public let id: String
    public let createTime: Date
    public init(id: String, createTime: Date) {
        self.id = id
        self.createTime = createTime
    }
}

public enum GooglePhotosError: Error, Equatable { case http(Int), malformedResponse }

public struct GooglePhotosPickerClient: Sendable {
    static let base = "https://photospicker.googleapis.com/v1"
    private let http: any HTTPClient
    private let accessToken: @Sendable () async throws -> String

    public init(http: any HTTPClient, accessToken: @escaping @Sendable () async throws -> String) {
        self.http = http
        self.accessToken = accessToken
    }

    public func createSession() async throws -> PickerSession {
        var r = URLRequest(url: URL(string: Self.base + "/sessions")!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data("{}".utf8)
        return try Self.session(from: try await send(r))
    }

    public func getSession(id: String) async throws -> PickerSession {
        var r = URLRequest(url: URL(string: Self.base + "/sessions/" + Self.pathEscape(id))!)
        r.httpMethod = "GET"
        return try Self.session(from: try await send(r))
    }

    public func pickedPhotos(sessionID: String) async throws -> [PickedPhoto] {
        var out: [PickedPhoto] = []
        var pageToken: String?
        var pages = 0
        repeat {
            var c = URLComponents(string: Self.base + "/mediaItems")!
            var q = [URLQueryItem(name: "sessionId", value: sessionID), URLQueryItem(name: "pageSize", value: "100")]
            if let pageToken { q.append(URLQueryItem(name: "pageToken", value: pageToken)) }
            c.queryItems = q
            var r = URLRequest(url: c.url!)
            r.httpMethod = "GET"
            let json = try Self.object(try await send(r))
            let list = json["mediaItems"] as? [[String: Any]] ?? []
            for m in list {
                guard let id = m["id"] as? String, let t = m["createTime"] as? String,
                      let date = Self.parseRFC3339(t) else { throw GooglePhotosError.malformedResponse }
                out.append(PickedPhoto(id: id, createTime: date))
            }
            pageToken = (json["nextPageToken"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            pages += 1
        } while pageToken != nil && pages < 100
        return out
    }

    public func deleteSession(id: String) async throws {
        var r = URLRequest(url: URL(string: Self.base + "/sessions/" + Self.pathEscape(id))!)
        r.httpMethod = "DELETE"
        _ = try await send(r)
    }

    // MARK: Helpers

    private func send(_ request: URLRequest) async throws -> Data {
        var r = request
        r.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await http.send(r)
        guard (200..<300).contains(response.statusCode) else { throw GooglePhotosError.http(response.statusCode) }
        return data
    }

    static func pathEscape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? s
    }

    static func object(_ data: Data) throws -> [String: Any] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GooglePhotosError.malformedResponse
        }
        return obj
    }

    static func session(from data: Data) throws -> PickerSession {
        let json = try object(data)
        guard let id = json["id"] as? String, let uri = json["pickerUri"] as? String,
              let url = URL(string: uri) else { throw GooglePhotosError.malformedResponse }
        let polling = json["pollingConfig"] as? [String: Any]
        let interval = (polling?["pollInterval"] as? String).flatMap(parseDuration) ?? 5
        return PickerSession(id: id, pickerURL: url, pollInterval: interval,
                             mediaItemsSet: json["mediaItemsSet"] as? Bool ?? false)
    }

    /// Parses protobuf duration strings like "3.5s".
    static func parseDuration(_ s: String) -> TimeInterval? {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasSuffix("s") { t.removeLast() }
        guard let v = Double(t), v > 0 else { return nil }
        return v
    }

    /// RFC 3339 with or without fractional seconds (any number of digits).
    static func parseRFC3339(_ s: String) -> Date? {
        var whole = s
        var fraction = 0.0
        if let dot = s.firstIndex(of: ".") {
            let rest = s[s.index(after: dot)...]
            let digits = rest.prefix { $0.isNumber }
            guard !digits.isEmpty else { return nil }
            fraction = Double("0." + digits) ?? 0
            whole = String(s[..<dot]) + String(rest.dropFirst(digits.count))
        }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        guard let d = f.date(from: whole) else { return nil }
        return d.addingTimeInterval(fraction)
    }
}
