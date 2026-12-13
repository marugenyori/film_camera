import CloudKit
import UIKit

/// 共有アルバムの端末内の控え（キャッシュ）。アルバムごとにフォルダを分けて、
/// 写真と反応の一覧（index.json）、一覧用の小さい画像（thumbs/）、大きく見た画像（full/）、
/// そして iCloud の「どこまで読んだか」（CKServerChangeToken）を置く。
/// 次に開いたときはまず控えをすぐ出し、iCloud からはその位置より後の変更（追加・削除）だけを取り込む。
/// 一覧（index.json）・小さい画像・シールは Application Support に置く（Caches だと端末の空きが少ないときに OS が消し、
/// 起動してから全部を iCloud から読み直すまで 1 分ほど「写真を読み込んでいます」のままになった。2026年12月13日）。
/// 大きく見た画像（full/）は大きいので Caches のまま（消えたら開いたときに読み直すだけ）
struct AlbumCache {
    struct Photo: Codable {
        let name: String
        let takenAt: Date
        let mode: String
        let creator: String?
        /// 撮った場所（記録されていれば）
        var latitude: Double? = nil
        var longitude: Double? = nil
        /// 落書きで上書きしてあるか
        var edited: Bool? = nil
    }

    struct Reaction: Codable {
        let name: String
        let photo: String
        let kind: String
        let text: String
        let creator: String?
        let createdAt: Date
        /// 書いた人が決めた名前（古い控えには無い）
        var author: String? = nil
    }

    struct State: Codable {
        var token: Data?
        var photos: [String: Photo] = [:]
        var reactions: [String: Reaction] = [:]

        var changeToken: CKServerChangeToken? {
            get {
                token.flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
            }
            set {
                token = newValue.flatMap { try? NSKeyedArchiver.archivedData(withRootObject: $0, requiringSecureCoding: true) }
            }
        }
    }

    /// アルバムの一覧（起動してすぐ出すため）
    struct Album: Codable {
        let zoneName: String
        let ownerName: String
        let isOwner: Bool
        let title: String
    }

    /// 一覧・小さい画像・シール（OS に消されない場所）
    let folder: URL
    /// 大きく見た画像（消えてもよい場所）
    let fullFolder: URL

    init(albumID: String) {
        let safe = String(albumID.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" })
        folder = Self.root.appendingPathComponent(safe, isDirectory: true)
        fullFolder = Self.cacheRoot.appendingPathComponent(safe, isDirectory: true)
            .appendingPathComponent("full", isDirectory: true)
    }

    static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AlbumCache", isDirectory: true)
    }

    /// 前の版の場所（Caches）。大きく見た画像はここに置く
    static var cacheRoot: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AlbumCache", isDirectory: true)
    }

    /// 前の版が Caches に置いた一覧・小さい画像・シールを、消されない場所へ一度だけ移す
    static func moveToSupportOnce() {
        let key = "albumCacheMovedToSupport1"
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: key) else { return }
        let fm = FileManager.default
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var rootURL = root
        try? rootURL.setResourceValues(values)
        let folders = (try? fm.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil)) ?? []
        for old in folders {
            let new = root.appendingPathComponent(old.lastPathComponent, isDirectory: true)
            try? fm.createDirectory(at: new, withIntermediateDirectories: true)
            for item in ["index.json", "thumbs", "stickers"] {
                let from = old.appendingPathComponent(item)
                let to = new.appendingPathComponent(item)
                guard fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) else { continue }
                try? fm.moveItem(at: from, to: to)
            }
        }
        defaults.set(true, forKey: key)
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    func load() -> State {
        guard let data = try? Data(contentsOf: indexURL),
              let state = try? JSONDecoder().decode(State.self, from: data) else { return State() }
        return state
    }

    func save(_ state: State) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    /// 控えを全部消す（読んだ位置が古すぎて使えないときなど）
    func clear() {
        try? FileManager.default.removeItem(at: folder)
        try? FileManager.default.removeItem(at: fullFolder)
    }

    // MARK: 画像

    func thumbnailURL(_ name: String) -> URL {
        folder.appendingPathComponent("thumbs", isDirectory: true).appendingPathComponent(name + ".jpg")
    }

    func fullURL(_ name: String) -> URL {
        fullFolder.appendingPathComponent(name + ".jpg")
    }

    func thumbnail(_ name: String) -> UIImage? {
        UIImage(contentsOfFile: thumbnailURL(name).path)
    }

    func fullImage(_ name: String) -> UIImage? {
        UIImage(contentsOfFile: fullURL(name).path)
    }

    func store(_ image: UIImage, at url: URL, quality: CGFloat) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = image.jpegData(compressionQuality: quality) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// シールの反応の画像（PNG）
    func stickerURL(_ name: String) -> URL {
        folder.appendingPathComponent("stickers", isDirectory: true).appendingPathComponent(name + ".png")
    }

    func removeImages(_ name: String) {
        try? FileManager.default.removeItem(at: stickerURL(name))
        try? FileManager.default.removeItem(at: thumbnailURL(name))
        try? FileManager.default.removeItem(at: fullURL(name))
    }

    /// 大きく見る用の控え（full/）を、全アルバムで一度だけ消す。
    /// 落書きで写真が書き換わっても古い控えが残り、開くと落書き前の写真が出ていたため（今は書き換わったら消している）
    static func clearFullImagesOnce() {
        let key = "albumFullCacheCleared1"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let folders = (try? FileManager.default.contentsOfDirectory(at: cacheRoot, includingPropertiesForKeys: nil)) ?? []
        for folder in folders {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent("full", isDirectory: true))
        }
        UserDefaults.standard.set(true, forKey: key)
    }

    // MARK: アルバムの一覧

    static func loadAlbums() -> [Album] {
        guard let data = UserDefaults.standard.data(forKey: "albumListCache"),
              let list = try? JSONDecoder().decode([Album].self, from: data) else { return [] }
        return list
    }

    static func saveAlbums(_ list: [Album]) {
        if let data = try? JSONEncoder().encode(list) {
            UserDefaults.standard.set(data, forKey: "albumListCache")
        }
    }
}
