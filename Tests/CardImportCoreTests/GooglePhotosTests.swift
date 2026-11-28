import Testing
import Foundation
@testable import CardImportCore

/// Records requests and replies with queued (status, body) pairs.
final class StubHTTP: HTTPClient, @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [(Int, String)]
    private(set) var requests: [URLRequest] = []
    init(_ responses: [(Int, String)]) { queue = responses }
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (status, body) = lock.withLock { () -> (Int, String) in
            requests.append(request)
            return queue.isEmpty ? (500, "") : queue.removeFirst()
        }
        let resp = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        return (Data(body.utf8), resp)
    }
    var recorded: [URLRequest] { lock.withLock { requests } }
}

private func query(_ url: URL) -> [String: String] {
    var out: [String: String] = [:]
    for q in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] { out[q.name] = q.value }
    return out
}

private func form(_ body: Data?) -> [String: String] {
    var c = URLComponents(); c.percentEncodedQuery = String(decoding: body ?? Data(), as: UTF8.self)
    var out: [String: String] = [:]
    for q in c.queryItems ?? [] { out[q.name] = q.value?.removingPercentEncoding ?? q.value }
    return out
}

struct GooglePhotosTests {
    let config = GoogleConfig(clientID: "123.apps.googleusercontent.com", redirectURI: "dev.cardimport.CardImport:/oauth2redirect")

    private func client(_ http: StubHTTP) -> GooglePhotosPickerClient {
        GooglePhotosPickerClient(http: http, accessToken: { "tok" })
    }

    @Test("T51 [R35] config is loaded only when both keys are non-empty")
    func configLoading() {
        #expect(GoogleConfig.load(infoDictionary: ["GooglePhotosClientID": "abc", "GooglePhotosRedirectURI": "x:/cb"]) ==
                GoogleConfig(clientID: "abc", redirectURI: "x:/cb"))
        #expect(GoogleConfig.load(infoDictionary: ["GooglePhotosClientID": "", "GooglePhotosRedirectURI": "x:/cb"]) == nil)
        #expect(GoogleConfig.load(infoDictionary: ["GooglePhotosRedirectURI": "x:/cb"]) == nil)
        #expect(GoogleConfig.load(infoDictionary: [:]) == nil)
    }

    @Test("T52 [R36] PKCE matches the RFC 7636 test vector; verifiers are well formed")
    func pkce() {
        #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        for _ in 0..<5 {
            let v = PKCE.makeVerifier()
            #expect((43...128).contains(v.count))
            #expect(v.allSatisfy { allowed.contains($0) })
        }
        #expect(PKCE.makeVerifier() != PKCE.makeVerifier())
    }

    @Test("T53 [R36] authorization URL")
    func authURL() {
        let u = GoogleOAuth.authorizationURL(config: config, challenge: "CH", state: "ST")
        #expect(u.scheme == "https")
        #expect(u.host == "accounts.google.com")
        #expect(u.path == "/o/oauth2/v2/auth")
        let q = query(u)
        #expect(q["client_id"] == config.clientID)
        #expect(q["redirect_uri"] == config.redirectURI)
        #expect(q["response_type"] == "code")
        #expect(q["scope"] == "https://www.googleapis.com/auth/photospicker.mediaitems.readonly")
        #expect(GoogleOAuth.scope == "https://www.googleapis.com/auth/photospicker.mediaitems.readonly")
        #expect(q["code_challenge"] == "CH")
        #expect(q["code_challenge_method"] == "S256")
        #expect(q["state"] == "ST")
        #expect(q["access_type"] == "offline")
    }

    @Test("T54 [R36] token request")
    func tokenRequest() {
        let r = GoogleOAuth.tokenRequest(config: config, code: "C/1", verifier: "V")
        #expect(r.httpMethod == "POST")
        #expect(r.url?.absoluteString == "https://oauth2.googleapis.com/token")
        #expect(r.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("application/x-www-form-urlencoded") == true)
        let f = form(r.httpBody)
        #expect(f["grant_type"] == "authorization_code")
        #expect(f["code"] == "C/1")
        #expect(f["code_verifier"] == "V")
        #expect(f["client_id"] == config.clientID)
        #expect(f["redirect_uri"] == config.redirectURI)
    }

    @Test("T55 [R37] create session")
    func createSession() async throws {
        let http = StubHTTP([(200, #"{"id":"s1","pickerUri":"https://photos.google.com/picker/s1","pollingConfig":{"pollInterval":"3.5s","timeoutIn":"1800s"},"mediaItemsSet":false}"#)])
        let s = try await client(http).createSession()
        #expect(s == PickerSession(id: "s1", pickerURL: URL(string: "https://photos.google.com/picker/s1")!, pollInterval: 3.5, mediaItemsSet: false))
        let r = try #require(http.recorded.first)
        #expect(r.httpMethod == "POST")
        #expect(r.url?.absoluteString == "https://photospicker.googleapis.com/v1/sessions")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
    }

    @Test("T56 [R37] get session; poll interval defaults to 5 s")
    func getSession() async throws {
        let http = StubHTTP([(200, #"{"id":"s1","pickerUri":"https://photos.google.com/picker/s1","mediaItemsSet":true}"#)])
        let s = try await client(http).getSession(id: "s1")
        #expect(s.mediaItemsSet == true)
        #expect(s.pollInterval == 5)
        let r = try #require(http.recorded.first)
        #expect(r.httpMethod ?? "GET" == "GET")
        #expect(r.url?.absoluteString == "https://photospicker.googleapis.com/v1/sessions/s1")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer tok")
    }

    @Test("T57 [R37 R38] picked photos follow paging and parse RFC 3339 times")
    func pickedPhotos() async throws {
        let page1 = #"{"mediaItems":[{"id":"m1","createTime":"2026-11-17T21:12:20Z","type":"PHOTO","mediaFile":{"baseUrl":"https://lh3.googleusercontent.com/m1","mimeType":"image/jpeg","filename":"PXL_1.jpg"}}],"nextPageToken":"p2"}"#
        let page2 = #"{"mediaItems":[{"id":"m2","createTime":"2026-11-17T21:12:20.123456Z","type":"PHOTO","mediaFile":{"baseUrl":"https://lh3.googleusercontent.com/m2","mimeType":"image/jpeg","filename":"PXL_2.jpg"}}]}"#
        let http = StubHTTP([(200, page1), (200, page2)])
        let photos = try await client(http).pickedPhotos(sessionID: "s1")
        #expect(photos.map(\.id) == ["m1", "m2"])
        #expect(photos[0].createTime == Fx.date("2026-11-17 21:12:20"))
        #expect(abs(photos[1].createTime.timeIntervalSince(Fx.date("2026-11-17 21:12:20")) - 0.123456) < 0.001)
        let reqs = http.recorded
        #expect(reqs.count == 2)
        let q1 = query(reqs[0].url!), q2 = query(reqs[1].url!)
        #expect(reqs[0].url?.path == "/v1/mediaItems")
        #expect(q1["sessionId"] == "s1" && q1["pageSize"] == "100" && q1["pageToken"] == nil)
        #expect(q2["sessionId"] == "s1" && q2["pageToken"] == "p2")
    }

    @Test("T58 [R37] delete session")
    func deleteSession() async throws {
        let http = StubHTTP([(200, "{}")])
        try await client(http).deleteSession(id: "s1")
        let r = try #require(http.recorded.first)
        #expect(r.httpMethod == "DELETE")
        #expect(r.url?.absoluteString == "https://photospicker.googleapis.com/v1/sessions/s1")
    }

    @Test("T59 [R37] HTTP errors and malformed bodies")
    func errors() async {
        await #expect(throws: GooglePhotosError.http(403)) {
            _ = try await client(StubHTTP([(403, #"{"error":{}}"#)])).createSession()
        }
        await #expect(throws: GooglePhotosError.malformedResponse) {
            _ = try await client(StubHTTP([(200, "not json")])).getSession(id: "s1")
        }
        await #expect(throws: GooglePhotosError.malformedResponse) {
            _ = try await client(StubHTTP([(200, #"{"mediaItems":[{"id":"m1","createTime":"yesterday"}]}"#)])).pickedPhotos(sessionID: "s1")
        }
    }

    @Test("T60 [R38] every request goes to the picker host; media baseUrls are never fetched")
    func onlyPickerHost() async throws {
        let http = StubHTTP([
            (200, #"{"id":"s1","pickerUri":"https://photos.google.com/picker/s1","mediaItemsSet":false}"#),
            (200, #"{"id":"s1","pickerUri":"https://photos.google.com/picker/s1","mediaItemsSet":true}"#),
            (200, #"{"mediaItems":[{"id":"m1","createTime":"2026-11-17T21:12:20Z","mediaFile":{"baseUrl":"https://lh3.googleusercontent.com/m1"}}]}"#),
            (200, "{}"),
        ])
        let c = client(http)
        _ = try await c.createSession()
        _ = try await c.getSession(id: "s1")
        _ = try await c.pickedPhotos(sessionID: "s1")
        try await c.deleteSession(id: "s1")
        #expect(http.recorded.count == 4)
        #expect(http.recorded.allSatisfy { $0.url?.host == "photospicker.googleapis.com" })
    }
}
