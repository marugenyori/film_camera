import SwiftUI
import UIKit
import ImageIO
import CryptoKit

/// 雑誌 archive の写真を速く出すための読み込み係。
/// 持ち主の「読み込みが遅すぎるよ」「画質落とすとか、くふうして」（2026年12月16日）で作った。
/// - 載せる大きさに合わせて縮めてから画面に出す（元の写真をそのまま広げない。メモリも軽い）
/// - 縮めた写真は端末のキャッシュ（Caches）にだけ置く。2 回目からはネットに行かない。アプリや GitHub には入れない（配らない）
/// - 縮小版の URL が分かるサイト（X の写真・imgix・kgl）は、小さい版を先に頼む。だめなら元の URL
/// - 号を開いたら、その号と前後の号の写真を先に読み始める
/// - 同じ写真を同時に 2 回読まない
actor MagImageLoader {
    static let shared = MagImageLoader()

    /// 載せる場所ごとの長い辺のピクセル数
    enum Size: Int {
        case card = 560      // 2 列の小さい写真
        case lead = 1000     // 号のいちばん上の大きい写真
        case article = 1200  // 記事の写真
    }

    private let session: URLSession
    private let memory = NSCache<NSString, UIImage>()
    private var running: [String: Task<UIImage?, Never>] = [:]
    private let folder: URL

    init() {
        let config = URLSessionConfiguration.default
        config.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 150 << 20)
        config.requestCachePolicy = .returnCacheDataElseLoad
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 30
        config.httpMaximumConnectionsPerHost = 4
        config.waitsForConnectivity = false
        session = URLSession(configuration: config)
        memory.totalCostLimit = 60 << 20
        folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MagImages", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// すでに手元（メモリ）にあれば、待たずに返す
    nonisolated func cached(_ url: URL, size: Size) -> UIImage? {
        MagImageLoader.memoryPeek(Self.key(url, size))
    }

    func image(_ url: URL, size: Size) async -> UIImage? {
        let key = Self.key(url, size)
        if let hit = memory.object(forKey: key as NSString) { return hit }
        if let task = running[key] { return await task.value }
        let task = Task<UIImage?, Never> { [session, folder] in
            let file = folder.appendingPathComponent(key).appendingPathExtension("jpg")
            if let data = try? Data(contentsOf: file), let img = UIImage(data: data) {
                return img
            }
            for candidate in Self.candidates(for: url, size: size) {
                guard let data = await Self.fetch(candidate, session: session),
                      let img = Self.downsample(data, maxPixel: CGFloat(size.rawValue)) else { continue }
                if let jpg = img.jpegData(compressionQuality: 0.72) {
                    try? jpg.write(to: file, options: .atomic)
                }
                return img
            }
            return nil
        }
        running[key] = task
        let img = await task.value
        running[key] = nil
        if let img {
            memory.setObject(img, forKey: key as NSString, cost: Int(img.size.width * img.size.height * img.scale * img.scale * 4))
            MagImageLoader.memoryPut(key, img)
        }
        return img
    }

    /// 先読み（結果は使わない）
    func prefetch(_ items: [(URL, Size)]) async {
        await withTaskGroup(of: Void.self) { group in
            for (url, size) in items.prefix(16) {
                group.addTask(priority: .utility) { _ = await self.image(url, size: size) }
            }
        }
    }

    // MARK: - 中身

    private static func key(_ url: URL, _ size: Size) -> String {
        let digest = SHA256.hash(data: Data((url.absoluteString + "#\(size.rawValue)").utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    /// 小さい版の URL（分かるサイトだけ）→ 元の URL の順に試す
    static func candidates(for url: URL, size: Size) -> [URL] {
        var list: [URL] = []
        if let lighter = lighter(url, size: size), lighter != url { list.append(lighter) }
        list.append(url)
        return list
    }

    static func lighter(_ url: URL, size: Size) -> URL? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let host = parts.host?.lowercased() else { return nil }
        var query = parts.queryItems ?? []
        func set(_ name: String, _ value: String) {
            query.removeAll { $0.name == name }
            query.append(URLQueryItem(name: name, value: value))
        }
        if host == "pbs.twimg.com" {
            set("name", size == .card ? "small" : "medium")           // X の写真は小さい版（680・1200）がある
        } else if host.hasSuffix("kgl-systems.io"), query.contains(where: { $0.name == "x" }) {
            set("x", "640")                                           // 幅の指定
        } else if query.contains(where: { $0.name == "auto" && $0.value == "format" }) {
            set("w", "720")                                           // imgix 形式
        } else {
            return nil
        }
        parts.queryItems = query
        return parts.url
    }

    private static func fetch(_ url: URL, session: URLSession) async -> Data? {
        var request = URLRequest(url: url)
        request.setValue("image/webp,image/jpeg,image/png,image/*;q=0.8", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              !data.isEmpty else { return nil }
        return data
    }

    /// 元の写真を全部広げずに、載せる大きさまで縮めて読む（GIF などは 1 枚目だけ）
    static func downsample(_ data: Data, maxPixel: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cg)
    }

    // 画面がすぐ出せるよう、メモリの写真はメインからも覗けるようにしておく
    private static let peekLock = NSLock()
    nonisolated(unsafe) private static var peek: [String: UIImage] = [:]
    private static func memoryPeek(_ key: String) -> UIImage? {
        peekLock.lock(); defer { peekLock.unlock() }
        return peek[key]
    }
    private static func memoryPut(_ key: String, _ image: UIImage) {
        peekLock.lock(); defer { peekLock.unlock() }
        if peek.count > 120 { peek.removeAll() }
        peek[key] = image
    }
}
