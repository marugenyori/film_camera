import AuthenticationServices
import CryptoKit
import Foundation
import Security
import SwiftUI

/// Spotify の 1 曲（ラジオに流すのに要る分だけ）
struct SpotifyTrack: Codable, Hashable, Identifiable {
    let id: String
    let name: String
    let artist: String
    /// ジャケットの画像（小さめのもの）
    let image: String?

    var uri: String { "spotify:track:\(id)" }
    /// 押すと Spotify アプリ（なければブラウザ）で開く
    var webURL: URL? { URL(string: "https://open.spotify.com/track/\(id)") }
}

/// 自分のプレイリスト（ライブラリから曲を選ぶのに使う）
struct SpotifyPlaylist: Hashable, Identifiable {
    let id: String
    let name: String
    let image: String?
}

/// Spotify の Web API とのつなぎ（ログインは PKCE、外部ライブラリなし）。
/// 2026年2月から Spotify の「開発モード」は、持ち主＋登録した 5 人まで・持ち主は Premium が必要・
/// 検索は 1 回 10 曲まで・プレイリストは POST /me/playlists と /playlists/{id}/items。
/// Client ID は GitHub の Secrets（SPOTIFY_CLIENT_ID）からビルドで Info.plist の SpotifyClientID に入る
@MainActor
final class SpotifyClient: ObservableObject {
    static let shared = SpotifyClient()

    @Published private(set) var isLoggedIn = false
    @Published private(set) var displayName: String?

    static let redirectURI = "filmcamera-radio://callback"
    static let callbackScheme = "filmcamera-radio"
    private static let scopes = ["user-read-currently-playing", "user-read-recently-played",
                                 "playlist-modify-private", "playlist-modify-public",
                                 "user-library-read", "playlist-read-private",
                                 // フル再生（Premium）：iPhone の Spotify アプリに「この曲を流して」と頼む
                                 "user-modify-playback-state", "user-read-playback-state"]

    /// ライブラリ（お気に入りの曲・自分のプレイリスト）を見てよいか。前の版でログインした人は、ログインし直すと見られる
    var canReadLibrary: Bool {
        let granted = UserDefaults.standard.string(forKey: "spotifyScopes") ?? ""
        return granted.contains("user-library-read")
    }

    /// Spotify アプリを操作してよいか（フル再生）。前の版でログインした人は、ログインし直すと使える
    var canControl: Bool {
        let granted = UserDefaults.standard.string(forKey: "spotifyScopes") ?? ""
        return granted.contains("user-modify-playback-state")
    }

    enum Failure: LocalizedError {
        case notConfigured, notAllowed, quota, loginNeeded, server(Int)

        var errorDescription: String? {
            switch self {
            case .notConfigured: return "Spotify とのつなぎの準備がまだです（持ち主の設定が必要）"
            case .notAllowed: return "この Spotify アカウントは、まだ使えるように登録されていません。持ち主に、Spotify の開発者サイトで登録してもらってください"
            case .quota: return "Spotify への問い合わせが多すぎました。しばらく待ってからもう一度"
            case .loginNeeded: return "Spotify にもう一度ログインしてください"
            case .server(let code): return "Spotify でうまくいきませんでした（\(code)）"
            }
        }
    }

    static var clientID: String {
        (Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
    }

    static var isConfigured: Bool { !clientID.isEmpty && !clientID.hasPrefix("$(") }

    private var accessToken: String?
    private var expiresAt = Date.distantPast

    private init() {
        isLoggedIn = Keychain.read("spotify-refresh") != nil
        displayName = UserDefaults.standard.string(forKey: "spotifyName")
    }

    // MARK: ログイン

    /// ログインの画面を開く（SwiftUI の webAuthenticationSession を渡してもらう）
    func logIn(using session: WebAuthenticationSession) async throws {
        guard Self.isConfigured else { throw Failure.notConfigured }
        let verifier = Self.randomVerifier()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
        ]
        let callback = try await session.authenticate(using: components.url!, callbackURLScheme: Self.callbackScheme,
                                                      preferredBrowserSession: .shared)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if items.first(where: { $0.name == "error" }) != nil { throw Failure.notAllowed }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw Failure.loginNeeded }
        try await requestToken([
            "grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirectURI,
            "client_id": Self.clientID, "code_verifier": verifier,
        ])
        if let me: Me = try? await get("/me") {
            displayName = me.display_name
            UserDefaults.standard.set(me.display_name, forKey: "spotifyName")
        }
    }

    func logOut() {
        Keychain.delete("spotify-refresh")
        accessToken = nil
        expiresAt = .distantPast
        isLoggedIn = false
        displayName = nil
        UserDefaults.standard.removeObject(forKey: "spotifyName")
    }

    private func requestToken(_ form: [String: String]) async throws {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = form.map { "\($0.key)=\($0.value.formEncoded)" }.joined(separator: "&").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200, let token = try? JSONDecoder().decode(Token.self, from: data) else {
            if form["grant_type"] == "refresh_token" { logOut() }
            DebugLog.add("Spotify のトークンを取れなかった \(status) \(String(decoding: data.prefix(200), as: UTF8.self))")
            throw status == 403 ? Failure.notAllowed : Failure.loginNeeded
        }
        accessToken = token.access_token
        if let scope = token.scope { UserDefaults.standard.set(scope, forKey: "spotifyScopes") }
        expiresAt = Date().addingTimeInterval(Double(token.expires_in) - 60)
        if let refresh = token.refresh_token { Keychain.save(refresh, for: "spotify-refresh") }
        isLoggedIn = true
    }

    private func validToken() async throws -> String {
        if let accessToken, Date() < expiresAt { return accessToken }
        guard let refresh = Keychain.read("spotify-refresh") else { throw Failure.loginNeeded }
        try await requestToken(["grant_type": "refresh_token", "refresh_token": refresh, "client_id": Self.clientID])
        guard let accessToken else { throw Failure.loginNeeded }
        return accessToken
    }

    // MARK: 曲

    func search(_ text: String) async throws -> [SpotifyTrack] {
        let q = text.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        let result: SearchResult = try await get("/search", query: ["q": q, "type": "track", "limit": "10"])
        return result.tracks.items.map(\.track)
    }

    /// いま聴いている曲（何も流れていなければ nil）
    func nowPlaying() async throws -> SpotifyTrack? {
        let data = try await raw(get: "/me/player/currently-playing")
        guard !data.isEmpty else { return nil }
        return try JSONDecoder().decode(Playing.self, from: data).item?.track
    }

    func recentlyPlayed() async throws -> [SpotifyTrack] {
        let result: Recent = try await get("/me/player/recently-played", query: ["limit": "20"])
        var seen = Set<String>()
        return result.items.map(\.track.track).filter { seen.insert($0.id).inserted }
    }

    // MARK: ライブラリ

    /// お気に入りの曲（新しく入れた順に 50 曲）
    func savedTracks() async throws -> [SpotifyTrack] {
        let result: Paged<Saved> = try await get("/me/tracks", query: ["limit": "50"])
        return result.items.compactMap { $0.track?.track }
    }

    /// お気に入りの曲の offset 番目の 1 曲と、お気に入りの曲の数（今日の一曲で使う）
    func savedTrack(at offset: Int) async throws -> (track: SpotifyTrack?, total: Int) {
        let result: SavedPage = try await get("/me/tracks", query: ["limit": "1", "offset": String(max(0, offset))])
        return (result.items.first?.track?.track, result.total)
    }

    /// 自分のプレイリスト（50 件まで）
    func myPlaylists() async throws -> [SpotifyPlaylist] {
        let result: Paged<RawPlaylist> = try await get("/me/playlists", query: ["limit": "50"])
        return result.items.map {
            SpotifyPlaylist(id: $0.id, name: $0.name, image: $0.images?.first?.url)
        }
    }

    /// プレイリストの曲（100 曲まで。ポッドキャストなどは飛ばす）。自分のプレイリストだけ中身が返ってくる
    func playlistTracks(_ playlist: SpotifyPlaylist) async throws -> [SpotifyTrack] {
        let result: Paged<Entry> = try await get("/playlists/\(playlist.id)/items", query: ["limit": "100"])
        return result.items.compactMap { ($0.item ?? $0.track)?.track }
    }

    /// 自分の Spotify に非公開のプレイリストを作って曲を入れ、開くための URL を返す
    func makePlaylist(name: String, description: String, tracks: [SpotifyTrack]) async throws -> URL? {
        let created: Playlist = try await send("POST", "/me/playlists",
                                               body: ["name": name, "public": false, "description": description])
        let uris = tracks.map(\.uri)
        for start in stride(from: 0, to: uris.count, by: 100) {
            let _: Snapshot = try await send("POST", "/playlists/\(created.id)/items",
                                             body: ["uris": Array(uris[start..<min(start + 100, uris.count)])])
        }
        return URL(string: created.external_urls.spotify)
    }

    // MARK: 再生の操作（Premium だけ。iPhone の Spotify アプリが鳴る）

    struct Device: Decodable {
        let id: String?
        let is_active: Bool
        let type: String
        let name: String
    }

    struct Playback {
        let trackID: String?
        let isPlaying: Bool
        let progress: Double
        let duration: Double
    }

    func devices() async throws -> [Device] {
        struct Answer: Decodable { let devices: [Device] }
        let answer: Answer = try await get("/me/player/devices")
        return answer.devices
    }

    /// 曲の並びを、offset 曲目から流す（1 曲終わると Spotify が次へ進む）。positionMs で曲の途中から
    func startPlayback(uris: [String], offset: Int, deviceID: String, positionMs: Int = 0) async throws {
        var body: [String: Any] = ["uris": uris, "offset": ["position": offset]]
        if positionMs > 0 { body["position_ms"] = positionMs }
        try await command("PUT", "/me/player/play", query: ["device_id": deviceID], body: body)
    }

    /// 機器を決めて送る（決めないと、Spotify が「いま鳴っている機器」を見失ったとき 404 になっていた。2026年12月18日）
    func resume(deviceID: String? = nil) async throws {
        try await command("PUT", "/me/player/play", query: deviceID.map { ["device_id": $0] } ?? [:])
    }
    func pause(deviceID: String? = nil) async throws {
        try await command("PUT", "/me/player/pause", query: deviceID.map { ["device_id": $0] } ?? [:])
    }
    /// 曲の中の位置へ飛ぶ（シークバー）
    func seek(toMs position: Int, deviceID: String? = nil) async throws {
        var query = ["position_ms": String(max(0, position))]
        if let deviceID { query["device_id"] = deviceID }
        try await command("PUT", "/me/player/seek", query: query)
    }
    func skipNext() async throws { try await command("POST", "/me/player/next") }
    func skipPrevious() async throws { try await command("POST", "/me/player/previous") }

    /// いま流れているもの（何も流れていなければ nil）
    func playback() async throws -> Playback? {
        struct Item: Decodable { let id: String?; let duration_ms: Double? }
        struct Answer: Decodable { let is_playing: Bool; let progress_ms: Double?; let item: Item? }
        let data = try await raw(get: "/me/player")
        guard !data.isEmpty, let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        return Playback(trackID: answer.item?.id, isPlaying: answer.is_playing,
                        progress: answer.progress_ms ?? 0, duration: answer.item?.duration_ms ?? 0)
    }

    private func command(_ method: String, _ path: String, query: [String: String] = [:],
                         body: [String: Any]? = nil) async throws {
        var components = URLComponents(string: "https://api.spotify.com/v1" + path)!
        if !query.isEmpty { components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        } else {
            request.httpBody = Data()
        }
        _ = try await perform(&request)
    }

    // MARK: 通信

    private func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T {
        try JSONDecoder().decode(T.self, from: try await raw(get: path, query: query))
    }

    private func raw(get path: String, query: [String: String] = [:]) async throws -> Data {
        var components = URLComponents(string: "https://api.spotify.com/v1" + path)!
        if !query.isEmpty { components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var request = URLRequest(url: components.url!)
        return try await perform(&request)
    }

    private func send<T: Decodable>(_ method: String, _ path: String, body: [String: Any]) async throws -> T {
        var request = URLRequest(url: URL(string: "https://api.spotify.com/v1" + path)!)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try JSONDecoder().decode(T.self, from: try await perform(&request))
    }

    /// 送って、返ってきた中身を返す（何も再生していないときなどは空）
    private func perform(_ request: inout URLRequest) async throws -> Data {
        let token = try await validToken()
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        switch status {
        case 200...299:
            return status == 204 ? Data() : data
        case 401:
            accessToken = nil
            throw Failure.loginNeeded
        case 403:
            DebugLog.add("Spotify 403 \(request.url?.path ?? "") \(String(decoding: data.prefix(200), as: UTF8.self))")
            throw Failure.notAllowed
        case 429:
            throw Failure.quota
        default:
            DebugLog.add("Spotify \(status) \(request.url?.path ?? "") \(String(decoding: data.prefix(200), as: UTF8.self))")
            throw Failure.server(status)
        }
    }

    private static func randomVerifier() -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<64).map { _ in chars.randomElement()! })
    }

    // MARK: 受け取る形

    private struct Token: Decodable {
        let access_token: String
        let expires_in: Int
        let refresh_token: String?
        let scope: String?
    }

    private struct Me: Decodable { let display_name: String? }

    private struct RawTrack: Decodable {
        struct Artist: Decodable { let name: String }
        struct Album: Decodable {
            struct Image: Decodable { let url: String; let width: Int? }
            let images: [Image]
        }
        let id: String
        let name: String
        let artists: [Artist]
        let album: Album

        var track: SpotifyTrack {
            // 小さめ（300px 前後）のジャケット
            let image = album.images.sorted { ($0.width ?? 0) < ($1.width ?? 0) }
                .first { ($0.width ?? 0) >= 200 }?.url ?? album.images.first?.url
            return SpotifyTrack(id: id, name: name, artist: artists.map(\.name).joined(separator: ", "), image: image)
        }
    }

    private struct SearchResult: Decodable {
        struct Tracks: Decodable { let items: [RawTrack] }
        let tracks: Tracks
    }

    private struct Playing: Decodable { let item: RawTrack? }

    private struct Recent: Decodable {
        struct Item: Decodable { let track: RawTrack }
        let items: [Item]
    }

    private struct Playlist: Decodable {
        struct Links: Decodable { let spotify: String }
        let id: String
        let external_urls: Links
    }

    private struct Snapshot: Decodable { let snapshot_id: String? }

    /// 中身が読めないもの（曲でないもの・消えた曲）は nil にして飛ばす
    private struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    private struct Paged<T: Decodable>: Decodable {
        let items: [T]
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = (try c.decodeIfPresent([Lenient<T>].self, forKey: .items) ?? []).compactMap(\.value)
        }
        enum CodingKeys: String, CodingKey { case items }
    }

    private struct Saved: Decodable {
        let track: RawTrack?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            track = try? c.decode(RawTrack.self, forKey: .track)
        }
        enum CodingKeys: String, CodingKey { case track }
    }

    /// お気に入りの曲の 1 ページと全部の数
    private struct SavedPage: Decodable {
        let items: [Saved]
        let total: Int
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = (try c.decodeIfPresent([Lenient<Saved>].self, forKey: .items) ?? []).compactMap(\.value)
            total = (try? c.decode(Int.self, forKey: .total)) ?? items.count
        }
        enum CodingKeys: String, CodingKey { case items, total }
    }

    /// プレイリストの 1 行（2026年からは item、前は track に曲が入る）
    private struct Entry: Decodable {
        let item: RawTrack?
        let track: RawTrack?
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            item = try? c.decode(RawTrack.self, forKey: .item)
            track = try? c.decode(RawTrack.self, forKey: .track)
        }
        enum CodingKeys: String, CodingKey { case item, track }
    }

    private struct RawPlaylist: Decodable {
        struct Image: Decodable { let url: String }
        let id: String
        let name: String
        let images: [Image]?
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

private extension String {
    var formEncoded: String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return addingPercentEncoding(withAllowedCharacters: allowed) ?? self
    }
}

/// Spotify のログインの鍵（refresh token）を、端末のキーチェーンに置く
enum Keychain {
    static func save(_ value: String, for key: String) {
        delete(key)
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                    kSecValueData as String: Data(value.utf8),
                                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func read(_ key: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                    kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
    }
}
