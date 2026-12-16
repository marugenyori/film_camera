import Foundation

/// 雑誌 archive の中身（記事の JSON と、記事からたどる品とお店の JSON）。
/// 持ち主の「この雑誌は内容更新とアプリ更新を、紐付けたくない」（2026年12月16日）で、アプリの更新なしに中身を差し替えられるようにした。
/// - 雑誌を開くたびに GitHub の main にある JSON を読みに行き、読めたら端末（Application Support/Magazine）に保存して差し替える
/// - 次に開いたときは、まず保存したものを出す（ネットが無くても前回の中身が出る）。保存が無ければアプリに入れた版
/// - 置き場所：marugenyori/film_camera の main の FilmCamera/Marugenyori/likes_deepdive.json と marugenyori_picks.json
///   （main に push すれば、数分で次に雑誌を開いた人に届く。写真は JSON の URL から読むので、写真を直すのも JSON だけでよい）
@MainActor
final class MagContent: ObservableObject {
    static let shared = MagContent()

    @Published private(set) var archive: MarugenyoriLikes.Archive
    /// related_item_ids でたどる品（id → 品）
    @Published private(set) var items: [String: MarugenyoriPicks.Item]
    /// いま出している中身の更新日（JSON の updated）
    @Published private(set) var updated: String?

    private static let base = "https://raw.githubusercontent.com/marugenyori/film_camera/main/FilmCamera/Marugenyori/"
    private static let likesName = "likes_deepdive.json"
    private static let picksName = "marugenyori_picks.json"
    private var lastRefresh: Date?

    private init() {
        let likes = Self.decodeLikes(Self.saved(Self.likesName)) ?? Self.decodeLikes(Self.bundled("likes_deepdive"))
        archive = MarugenyoriLikes.Archive(likes: likes?.likes ?? [])
        updated = likes?.updated
        let picks = Self.decodePicks(Self.saved(Self.picksName)) ?? Self.decodePicks(Self.bundled("marugenyori_picks"))
        items = Self.index(picks)
    }

    /// GitHub の最新を読み、変わっていれば差し替える（2 分以内に読んだばかりなら何もしない）
    func refresh() async {
        if let last = lastRefresh, Date().timeIntervalSince(last) < 120 { return }
        lastRefresh = Date()
        async let likesData = Self.download(Self.likesName)
        async let picksData = Self.download(Self.picksName)
        if let data = await likesData, let file = Self.decodeLikes(data), !file.likes.isEmpty {
            Self.save(data, Self.likesName)
            archive = MarugenyoriLikes.Archive(likes: file.likes)
            updated = file.updated
        }
        if let data = await picksData, let file = Self.decodePicks(data), !file.items.isEmpty {
            Self.save(data, Self.picksName)
            items = Self.index(file)
        }
    }

    func relatedItems(of like: MarugenyoriLikes.Like) -> [MarugenyoriPicks.Item] {
        like.relatedItemIDs.compactMap { items[$0] }
    }

    // MARK: - 中身

    private static var folder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Magazine", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func saved(_ name: String) -> Data? {
        try? Data(contentsOf: folder.appendingPathComponent(name))
    }

    private static func save(_ data: Data, _ name: String) {
        try? data.write(to: folder.appendingPathComponent(name), options: .atomic)
    }

    private static func bundled(_ name: String) -> Data? {
        Bundle.main.url(forResource: name, withExtension: "json").flatMap { try? Data(contentsOf: $0) }
    }

    private static func decodeLikes(_ data: Data?) -> MarugenyoriLikes.File? {
        guard let data, let file = try? JSONDecoder().decode(MarugenyoriLikes.File.self, from: data),
              !file.likes.isEmpty else { return nil }
        return file
    }

    private static func decodePicks(_ data: Data?) -> MarugenyoriPicks.File? {
        guard let data, let file = try? JSONDecoder().decode(MarugenyoriPicks.File.self, from: data),
              !file.items.isEmpty else { return nil }
        return file
    }

    private static func index(_ file: MarugenyoriPicks.File?) -> [String: MarugenyoriPicks.Item] {
        var map: [String: MarugenyoriPicks.Item] = [:]
        for item in file?.items ?? [] where !item.key.isEmpty { map[item.key] = item }
        return map
    }

    private static func download(_ name: String) async -> Data? {
        guard var parts = URLComponents(string: base + name) else { return nil }
        // GitHub の配信の古い写しを避ける（5 分ごとに変わる印）
        parts.queryItems = [URLQueryItem(name: "v", value: String(Int(Date().timeIntervalSince1970 / 300)))]
        guard let url = parts.url else { return nil }
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 10
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}
