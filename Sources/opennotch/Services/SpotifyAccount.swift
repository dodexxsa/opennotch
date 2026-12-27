import AppKit
import CryptoKit
import Security

/// The person's own Spotify account, only for Liked Songs. Spotify's Mac app has no command for that.
/// Signing in happens on Spotify's page in the browser; opennotch keeps just the renewal token, in the Keychain.
@MainActor final class SpotifyAccount: ObservableObject {
    static let shared = SpotifyAccount()
    nonisolated static let redirect = "opennotch://spotify"
    enum State: Equatable { case off, waiting, on, failed(String) }
    @Published private(set) var state: State = Snapshot.asked ? .off : renewal == nil ? .off : .on
    var connected: Bool { state == .on }
    private var access = "", until = Date.distantPast, verifier = "", ticket = ""

    // MARK: Sign-in (authorisation code with PKCE, so there is no secret to keep)

    nonisolated static func random() -> String { Data((0..<48).map { _ in UInt8.random(in: 0...255) }).urlText }
    nonisolated static func challenge(_ v: String) -> String { Data(SHA256.hash(data: Data(v.utf8))).urlText }
    /// A client ID is 32 letters and digits.
    nonisolated static func clean(_ id: String) -> String? { let t = id.trimmingCharacters(in: .whitespacesAndNewlines); return t.count == 32 && t.allSatisfy { $0.isASCII && $0.isHexDigit } ? t : nil }
    nonisolated static func signIn(client: String, verifier: String, ticket: String) -> URL {
        var u = URLComponents(string: "https://accounts.spotify.com/authorize")!
        u.queryItems = [.init(name: "client_id", value: client), .init(name: "response_type", value: "code"), .init(name: "redirect_uri", value: redirect), .init(name: "scope", value: "user-library-read user-library-modify"),
                        .init(name: "code_challenge_method", value: "S256"), .init(name: "code_challenge", value: challenge(verifier)), .init(name: "state", value: ticket)]
        return u.url!
    }
    func connect() {
        guard let id = Self.clean(Prefs.shared.c.spotifyClient) else { state = .failed(T("That is not a client ID. It has 32 letters and digits.")); return }
        verifier = Self.random(); ticket = Self.random(); state = .waiting; NSWorkspace.shared.open(Self.signIn(client: id, verifier: verifier, ticket: ticket))
    }
    /// The code in Spotify's answer, but only for the sign-in that was started here.
    nonisolated static func code(in u: URL, ticket: String) -> String? {
        let q = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []; func v(_ n: String) -> String? { q.first { $0.name == n }?.value }
        guard u.scheme == "opennotch", u.host() == "spotify", !ticket.isEmpty, v("state") == ticket else { return nil }; return v("code")
    }
    func answer(_ u: URL) {
        guard state == .waiting else { return }
        guard let code = Self.code(in: u, ticket: ticket) else { state = .failed(T("Spotify was not connected")); return }
        let v = verifier; ticket = ""; verifier = ""
        Task { let ok = await token(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirect, "code_verifier": v]); state = ok ? .on : .failed(T("Spotify was not connected")) }
    }
    func disconnect() { Self.renewal = nil; access = ""; until = .distantPast; ticket = ""; state = .off }

    private func token(_ form: [String: String]) async -> Bool {
        var f = URLComponents(); f.queryItems = form.merging(["client_id": Prefs.shared.c.spotifyClient.trimmingCharacters(in: .whitespacesAndNewlines)]) { $1 }.map { .init(name: $0.key, value: $0.value) }
        var r = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!, timeoutInterval: 12); r.httpMethod = "POST"; r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = f.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        guard let (d, a) = try? await URLSession.shared.data(for: r) else { return false }
        let code = (a as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let t = o["access_token"] as? String else {
            if code == 400, form["grant_type"] == "refresh_token" { Self.renewal = nil; state = .failed(T("Spotify asks you to connect again")) }; return false }
        access = t; until = .now + ((o["expires_in"] as? Double ?? 3600) - 60); if let n = o["refresh_token"] as? String { Self.renewal = n }; return true
    }

    // MARK: Liked Songs

    enum Problem: Error { case text(String) }
    nonisolated static func request(_ method: String, _ path: String, uri: String, token: String) -> URLRequest {
        var u = URLComponents(string: "https://api.spotify.com/v1/me/library\(path)")!; u.queryItems = [.init(name: "uris", value: uri)]
        var r = URLRequest(url: u.url!, timeoutInterval: 10); r.httpMethod = method; r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization"); return r
    }
    /// Songs and episodes can be liked; files from your own disk cannot.
    nonisolated static func likeable(_ id: String) -> Bool { let p = id.split(separator: ":"); return p.count == 3 && p[0] == "spotify" && ["track", "episode"].contains(p[1]) }
    private func send(_ method: String, _ path: String, _ uri: String, again: Bool = true) async throws -> Data {
        if until < .now { guard let r = Self.renewal, await token(["grant_type": "refresh_token", "refresh_token": r]) else { throw Problem.text(T("Spotify could not be reached")) } }
        guard let (d, a) = try? await URLSession.shared.data(for: Self.request(method, path, uri: uri, token: access)) else { throw Problem.text(T("Spotify could not be reached")) }
        switch (a as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200..<300: return d
        case 401 where again: until = .distantPast; return try await send(method, path, uri, again: false)
        case 403: throw Problem.text(T("Spotify refused. It needs Premium for this."))
        case 429: throw Problem.text(T("Spotify asks to wait a moment"))
        case let c: throw Problem.text(T("The server answered with %@", c)) }
    }
    func isLiked(_ uri: String) async throws -> Bool { (try JSONSerialization.jsonObject(with: await send("GET", "/contains", uri)) as? [Bool])?.first ?? false }
    func like(_ uri: String, _ on: Bool) async throws { _ = try await send(on ? "PUT" : "DELETE", "", uri) }

    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "opennotch Spotify", kSecAttrAccount: "renewal"]
    private static var renewal: String? {
        get { var r: CFTypeRef?; guard SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }; return String(data: d, encoding: .utf8) }
        set { SecItemDelete(item as CFDictionary); if let v = newValue { SecItemAdd(item.merging([kSecValueData: Data(v.utf8)]) { $1 } as CFDictionary, nil) } }
    }
}
private extension Data { var urlText: String { base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") } }
