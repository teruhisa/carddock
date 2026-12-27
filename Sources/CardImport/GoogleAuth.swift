import AppKit
import AuthenticationServices
import CardImportCore

enum GoogleAuthError: LocalizedError {
    case cancelled, noCode, stateMismatch, tokenExchange(String), notSignedIn

    var errorDescription: String? {
        switch self {
        case .cancelled: return "Sign-in was cancelled."
        case .noCode: return "Google did not return an authorization code."
        case .stateMismatch: return "The sign-in response did not match the request."
        case .tokenExchange(let m): return "Google sign-in failed: \(m)"
        case .notSignedIn: return "Not connected to Google Photos."
        }
    }
}

/// OAuth (PKCE + ASWebAuthenticationSession) with the refresh token kept in the Keychain.
@MainActor
final class GoogleAuth: NSObject, ASWebAuthenticationPresentationContextProviding {
    let config: GoogleConfig
    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast
    private var session: ASWebAuthenticationSession?
    private var anchorWindow: NSWindow?

    init(config: GoogleConfig) { self.config = config }

    var hasStoredToken: Bool { Keychain.read() != nil }

    /// Runs the browser sign-in. Returns the account email when the id_token carries one.
    func signIn() async throws -> String? {
        try Task.checkCancellation()
        let verifier = PKCE.makeVerifier()
        let state = UUID().uuidString
        let url = GoogleOAuth.authorizationURL(config: config, challenge: PKCE.challenge(for: verifier), state: state)
        let scheme = URLComponents(string: config.redirectURI)?.scheme ?? config.redirectURI

        let gate = ContinuationGate<URL>()
        let callback: URL = try await withTaskCancellationHandler {
            defer { self.session = nil }
            return try await withCheckedThrowingContinuation { cont in
                gate.install(cont)
                guard !Task.isCancelled else {
                    gate.resume(with: .failure(CancellationError()))
                    return
                }
                let s = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { url, error in
                    if let url {
                        gate.resume(with: .success(url))
                    } else if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
                        gate.resume(with: .failure(GoogleAuthError.cancelled))
                    } else {
                        gate.resume(with: .failure(error ?? GoogleAuthError.noCode))
                    }
                }
                s.presentationContextProvider = self
                s.prefersEphemeralWebBrowserSession = false
                self.session = s
                if !s.start() {
                    self.session = nil
                    gate.resume(with: .failure(GoogleAuthError.cancelled))
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.session?.cancel()
                gate.resume(with: .failure(CancellationError()))
            }
        }

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state else { throw GoogleAuthError.stateMismatch }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw GoogleAuthError.noCode }

        let json = try await tokenCall(GoogleOAuth.tokenRequest(config: config, code: code, verifier: verifier))
        if let refresh = json["refresh_token"] as? String { Keychain.write(refresh) }
        store(json)
        return (json["id_token"] as? String).flatMap(Self.email(fromIDToken:))
    }

    func validAccessToken() async throws -> String {
        if let accessToken, accessTokenExpiry > Date().addingTimeInterval(60) { return accessToken }
        guard let refresh = Keychain.read() else { throw GoogleAuthError.notSignedIn }
        let json = try await tokenCall(GoogleOAuth.refreshRequest(config: config, refreshToken: refresh))
        store(json)
        guard let token = accessToken else { throw GoogleAuthError.tokenExchange("no access token") }
        return token
    }

    func disconnect() {
        Keychain.delete()
        accessToken = nil
        accessTokenExpiry = .distantPast
    }

    private func store(_ json: [String: Any]) {
        if let t = json["access_token"] as? String {
            accessToken = t
            let ttl = (json["expires_in"] as? Double) ?? Double(json["expires_in"] as? Int ?? 3600)
            accessTokenExpiry = Date().addingTimeInterval(ttl)
        }
    }

    private func tokenCall(_ request: URLRequest) async throws -> [String: Any] {
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let json = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        guard (200..<300).contains(status) else {
            if status == 400 || status == 401 {
                Keychain.delete()
                accessToken = nil
                accessTokenExpiry = .distantPast
            }
            throw GoogleAuthError.tokenExchange((json["error_description"] as? String) ?? (json["error"] as? String) ?? "HTTP \(status)")
        }
        return json
    }

    static func email(fromIDToken token: String) -> String? {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["email"] as? String
    }

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            if let w = NSApp.keyWindow ?? NSApp.windows.first(where: { $0.isVisible }) { return w }
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: [], backing: .buffered, defer: true)
            w.center()
            anchorWindow = w
            return w
        }
    }
}

/// Ensures a `CheckedContinuation` is resumed at most once across racing callbacks, `start() == false`, and cancellation.
private final class ContinuationGate<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var pendingResult: Result<T, Error>?
    private var resumed = false

    func install(_ continuation: CheckedContinuation<T, Error>) {
        lock.lock()
        if let result = pendingResult, !resumed {
            resumed = true
            pendingResult = nil
            lock.unlock()
            continuation.resume(with: result)
            return
        }
        self.continuation = continuation
        lock.unlock()
    }

    func resume(with result: Result<T, Error>) {
        lock.lock()
        guard !resumed && pendingResult == nil else {
            lock.unlock()
            return
        }
        if let cont = continuation {
            resumed = true
            continuation = nil
            lock.unlock()
            cont.resume(with: result)
        } else {
            pendingResult = result
            lock.unlock()
        }
    }
}
