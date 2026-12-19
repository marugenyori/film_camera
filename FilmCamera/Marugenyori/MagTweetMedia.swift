import Foundation

/// 雑誌 archive：いいねしたツイートに写真（動画ならその表紙）があれば、その写真の URL を調べる。
/// 持ち主の「ツイートで写真があるやつは、その写真を表示するようにして」（2026年12月16日）で作った。
/// X の埋め込み（widgets.js）が使っているのと同じ公開の読み取り口（cdn.syndication.twimg.com の tweet-result）を読むだけ。
/// 写真そのものは pbs.twimg.com から MagImageLoader が小さい版で読み、縮めて端末のキャッシュに置く（配らない）。
/// X の窓口が写真を返さないツイート（2026年3〜4月のいいねに多い）は、公開の読み取り口 api.fxtwitter.com に元写真の URL を聞く。
/// こちらも URL を読むだけで、写真を落として配ったりはしない（持ち主の「ダウンロードして再配布しない作り」）。
/// 調べた結果（写真の URL か「写真なし」）は端末に覚えておき、2 回目からはネットに聞かない。「写真なし」は 3 日たったら聞き直す。
actor MagTweetMedia {
    static let shared = MagTweetMedia()

    private struct Entry: Codable {
        var url: String
        var checked: Date
    }

    private var entries: [String: Entry]
    private var running: [String: Task<URL?, Never>] = [:]
    private let file: URL
    private let session: URLSession

    init() {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Magazine", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        file = folder.appendingPathComponent("tweet_media_v2.json")
        // 前の版の覚え（X の窓口だけで調べたもの）からは、見つかった写真だけを持ち越す。「写真なし」は別の読み口で聞き直す
        let old = folder.appendingPathComponent("tweet_media.json")
        var saved = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) }
        if saved == nil {
            saved = ((try? Data(contentsOf: old)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:])
                .filter { !$0.value.url.isEmpty }
            try? FileManager.default.removeItem(at: old)
        }
        let loaded = saved ?? [:]
        entries = loaded
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: config)
        Self.store(loaded.compactMapValues { $0.url.isEmpty ? nil : $0.url })
    }

    /// すでに分かっている写真の URL（待たない）
    nonisolated static func known(_ tweetID: String) -> URL? {
        lock.lock(); defer { lock.unlock() }
        return knownURLs[tweetID].flatMap(URL.init(string:))
    }

    /// ツイートの写真の URL。写真が無い・読めないときは nil
    func photo(for tweetID: String) async -> URL? {
        guard !tweetID.isEmpty, tweetID.allSatisfy(\.isNumber) else { return nil }
        if let entry = entries[tweetID] {
            if !entry.url.isEmpty { return URL(string: entry.url) }
            if Date().timeIntervalSince(entry.checked) < 3 * 24 * 3600 { return nil }
        }
        if let task = running[tweetID] { return await task.value }
        let task = Task<URL?, Never> { [session] in
            await Self.lookup(tweetID, session: session)
        }
        running[tweetID] = task
        let result = await task.value
        running[tweetID] = nil
        return result
    }

    // MARK: - 中身

    private static let lock = NSLock()
    nonisolated(unsafe) private static var knownURLs: [String: String] = [:]
    private static func store(_ urls: [String: String]) {
        lock.lock(); defer { lock.unlock() }
        knownURLs.merge(urls) { _, new in new }
    }

    private enum Outcome { case photo(URL), none, unknown }

    private static func lookup(_ tweetID: String, session: URLSession) async -> URL? {
        var outcome = await fetch(tweetID, session: session)
        if case .photo = outcome {} else {
            // X の窓口に写真が無い・読めないときだけ、別の読み口に聞く
            switch await fetchFx(tweetID, session: session) {
            case .photo(let url): outcome = .photo(url)
            case .unknown: if case .none = outcome { outcome = .unknown }   // どちらかが読めなかったら覚えない
            case .none: break
            }
        }
        switch outcome {
        case .photo(let url):
            await shared.remember(tweetID, url.absoluteString)
            return url
        case .none:
            await shared.remember(tweetID, "")
            return nil
        case .unknown:
            return nil   // 通信の失敗は覚えない（次に開いたときにまた聞く）
        }
    }

    private func remember(_ tweetID: String, _ url: String) {
        entries[tweetID] = Entry(url: url, checked: Date())
        if !url.isEmpty { Self.store([tweetID: url]) }
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: file, options: .atomic)
        }
    }

    private static func fetch(_ tweetID: String, session: URLSession) async -> Outcome {
        var parts = URLComponents(string: "https://cdn.syndication.twimg.com/tweet-result")!
        parts.queryItems = [
            URLQueryItem(name: "id", value: tweetID),
            URLQueryItem(name: "lang", value: "ja"),
            URLQueryItem(name: "token", value: token(tweetID)),
        ]
        guard let url = parts.url,
              let (data, response) = try? await session.data(from: url),
              let http = response as? HTTPURLResponse else { return .unknown }
        if http.statusCode == 404 { return .none }
        guard http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return .unknown }
        if let found = photoURL(in: json) { return .photo(found) }
        if let quoted = json["quoted_tweet"] as? [String: Any], let found = photoURL(in: quoted) { return .photo(found) }
        return .none
    }

    /// 別の読み口（api.fxtwitter.com）。tweet.media の写真 → 動画の表紙 → 引用ツイートの同じもの の順に、pbs.twimg.com の URL だけを採る
    private static func fetchFx(_ tweetID: String, session: URLSession) async -> Outcome {
        guard let url = URL(string: "https://api.fxtwitter.com/i/status/\(tweetID)") else { return .unknown }
        var request = URLRequest(url: url)
        request.setValue("camcam_chan", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else { return .unknown }
        if http.statusCode == 404 { return .none }
        guard http.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tweet = json["tweet"] as? [String: Any] else { return .unknown }
        if let found = fxPhotoURL(in: tweet) { return .photo(found) }
        if let quote = tweet["quote"] as? [String: Any], let found = fxPhotoURL(in: quote) { return .photo(found) }
        return .none
    }

    static func fxPhotoURL(in tweet: [String: Any]) -> URL? {
        guard let media = tweet["media"] as? [String: Any] else { return nil }
        var candidates: [String] = []
        if let photos = media["photos"] as? [[String: Any]] { candidates += photos.compactMap { $0["url"] as? String } }
        if let videos = media["videos"] as? [[String: Any]] { candidates += videos.compactMap { $0["thumbnail_url"] as? String } }
        if let all = media["all"] as? [[String: Any]] {
            candidates += all.compactMap { ($0["type"] as? String) == "photo" ? $0["url"] as? String : $0["thumbnail_url"] as? String }
        }
        for text in candidates {
            if let url = URL(string: text), url.scheme == "https", url.host?.lowercased() == "pbs.twimg.com" {
                return url
            }
        }
        return nil
    }

    /// 写真 → 動画の表紙 → リンクのカードの画像 の順に、pbs.twimg.com の https の URL だけを採る
    static func photoURL(in json: [String: Any]) -> URL? {
        var candidates: [String] = []
        if let media = json["mediaDetails"] as? [[String: Any]] {
            candidates += media.compactMap { $0["media_url_https"] as? String }
        }
        if let photos = json["photos"] as? [[String: Any]] {
            candidates += photos.compactMap { $0["url"] as? String }
        }
        if let video = json["video"] as? [String: Any], let poster = video["poster"] as? String {
            candidates.append(poster)
        }
        // リンクを貼ったツイートのカードの画像（リンク先のプレビュー）
        if let card = json["card"] as? [String: Any], let values = card["binding_values"] as? [String: Any] {
            for key in ["photo_image_full_size_large", "thumbnail_image_large", "summary_photo_image_large",
                        "photo_image_full_size_original", "thumbnail_image_original", "summary_photo_image_original",
                        "player_image_large", "player_image_original"] {
                if let value = values[key] as? [String: Any], let image = value["image_value"] as? [String: Any],
                   let url = image["url"] as? String {
                    candidates.append(url)
                    break
                }
            }
        }
        for text in candidates {
            if let url = URL(string: text), url.scheme == "https", url.host?.lowercased() == "pbs.twimg.com" {
                return url
            }
        }
        return nil
    }

    /// 埋め込みと同じ token：((id / 1e15) * π) を 36 進数にして 0 と . を除いたもの（JavaScript の toString(36) と同じ桁の出し方）
    static func token(_ tweetID: String) -> String {
        guard let n = Double(tweetID) else { return "" }
        return radix36(n / 1e15 * Double.pi).filter { $0 != "0" && $0 != "." }
    }

    static func radix36(_ value: Double) -> String {
        let chars = Array("0123456789abcdefghijklmnopqrstuvwxyz")
        var integer = value.rounded(.down)
        var fraction = value - integer
        var delta = max(0.5 * (value.nextUp - value), Double(0).nextUp)
        var digits: [Int] = []
        if fraction >= delta {
            repeat {
                fraction *= 36
                delta *= 36
                let digit = Int(fraction)
                digits.append(digit)
                fraction -= Double(digit)
                if fraction > 0.5 || (fraction == 0.5 && digit & 1 == 1), fraction + delta > 1 {
                    while true {
                        guard let last = digits.popLast() else { integer += 1; break }
                        if last + 1 < 36 { digits.append(last + 1); break }
                    }
                    break
                }
            } while fraction >= delta
        }
        var n = Int(integer)
        var head = n == 0 ? "0" : ""
        while n > 0 {
            head = String(chars[n % 36]) + head
            n /= 36
        }
        return digits.isEmpty ? head : head + "." + String(digits.map { chars[$0] })
    }
}
