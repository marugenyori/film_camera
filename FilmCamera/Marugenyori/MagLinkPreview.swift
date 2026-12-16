import Foundation

/// 雑誌 archive：ツイートに写真が無い記事の表紙に、記事のリンク先（まとめられている所・見られる所・購入先）のページのプレビュー画像
/// （og:image / twitter:image）を使う。持ち主の「写真なしはやめて、リンク先のプレビュー画像など。画像は絶対に載せるようにして」（2026年12月16日）。
/// ページの頭（最大 256KB）だけを読んで画像の URL を探し、見つけた URL（か「無し」）を端末に覚えておく。画像そのものは MagImageLoader が縮めて読む（配らない）。
actor MagLinkPreview {
    static let shared = MagLinkPreview()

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
        file = folder.appendingPathComponent("link_preview.json")
        let loaded = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        entries = loaded
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        config.httpMaximumConnectionsPerHost = 3
        session = URLSession(configuration: config)
        Self.store(loaded.compactMapValues { $0.url.isEmpty ? nil : $0.url })
    }

    /// すでに分かっているプレビュー画像（待たない）
    nonisolated static func known(_ page: URL) -> URL? {
        lock.lock(); defer { lock.unlock() }
        return knownURLs[page.absoluteString].flatMap(URL.init(string:))
    }

    /// ページのプレビュー画像の URL。無い・読めないときは nil
    func image(for page: URL) async -> URL? {
        let key = page.absoluteString
        if let entry = entries[key] {
            if !entry.url.isEmpty { return URL(string: entry.url) }
            if Date().timeIntervalSince(entry.checked) < 24 * 3600 { return nil }
        }
        if let task = running[key] { return await task.value }
        let task = Task<URL?, Never> { [session] in await Self.fetch(page, session: session) }
        running[key] = task
        let result = await task.value
        running[key] = nil
        if let result {
            remember(key, result.absoluteString)
        } else if result == nil, !Task.isCancelled {
            remember(key, "")
        }
        return result
    }

    // MARK: - 中身

    private static let lock = NSLock()
    nonisolated(unsafe) private static var knownURLs: [String: String] = [:]
    private static func store(_ urls: [String: String]) {
        lock.lock(); defer { lock.unlock() }
        knownURLs.merge(urls) { _, new in new }
    }

    private func remember(_ key: String, _ url: String) {
        entries[key] = Entry(url: url, checked: Date())
        if !url.isEmpty { Self.store([key: url]) }
        if let data = try? JSONEncoder().encode(entries) {
            try? data.write(to: file, options: .atomic)
        }
    }

    private static func fetch(_ page: URL, session: URLSession) async -> URL? {
        guard page.scheme == "https" else { return nil }
        var request = URLRequest(url: page)
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        request.setValue("ja,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        guard let (bytes, response) = try? await session.bytes(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        var data = Data()
        data.reserveCapacity(64 << 10)
        do {
            for try await byte in bytes {
                data.append(byte)
                if data.count >= 256 << 10 { break }
                // <head> が終わったら十分
                if byte == UInt8(ascii: ">"), data.count > 1024,
                   data.suffix(7) == Data("</head>".utf8) { break }
            }
        } catch {
            if data.isEmpty { return nil }
        }
        let html = String(decoding: data, as: UTF8.self)
        return imageURL(in: html, base: http.url ?? page)
    }

    /// <meta property="og:image" content="…"> などから画像の URL を取り出す（https だけ）
    static func imageURL(in html: String, base: URL) -> URL? {
        let keys = ["og:image:secure_url", "og:image", "og:image:url", "twitter:image", "twitter:image:src"]
        guard let tag = try? NSRegularExpression(pattern: "<meta\\b[^>]*>", options: [.caseInsensitive]) else { return nil }
        let range = NSRange(html.startIndex..., in: html)
        var found: [String: String] = [:]
        for match in tag.matches(in: html, range: range) {
            guard let r = Range(match.range, in: html) else { continue }
            let meta = String(html[r])
            let name = (attribute("property", in: meta) ?? attribute("name", in: meta))?.lowercased()
            guard let name, keys.contains(name), let content = attribute("content", in: meta),
                  found[name] == nil else { continue }
            found[name] = content
        }
        for key in keys {
            guard let raw = found[key] else { continue }
            let text = raw.replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespaces)
            if let url = URL(string: text, relativeTo: base)?.absoluteURL, url.scheme == "https" {
                return url
            }
        }
        return nil
    }

    private static func attribute(_ name: String, in tag: String) -> String? {
        let pattern = "\\b\(name)\\s*=\\s*(\"([^\"]*)\"|'([^']*)')"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: tag, range: NSRange(tag.startIndex..., in: tag)) else { return nil }
        for index in [2, 3] {
            if let r = Range(match.range(at: index), in: tag) { return String(tag[r]) }
        }
        return nil
    }
}
