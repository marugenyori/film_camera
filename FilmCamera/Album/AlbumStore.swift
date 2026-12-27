import CloudKit
import CoreLocation
import ImageIO
import Photos
import SwiftUI
import UIKit
import WidgetKit

/// 共有アルバムの 1 枚
struct AlbumPhoto: Identifiable, Equatable {
    let id: CKRecord.ID
    let takenAt: Date
    let mode: String
    var thumbnail: UIImage?
    /// 入れた人（CloudKit が自動で記録する作成者。自分が入れたものは "__defaultOwner__" のこともある）
    let creator: String?
    /// 撮った場所（記録されていれば）
    var location: CLLocationCoordinate2D? = nil
    /// 落書きで上書きした写真か（元の写真に戻せる）
    var edited = false

    static func == (a: AlbumPhoto, b: AlbumPhoto) -> Bool { a.id == b.id }
}

/// 写真へのいいね・絵文字・コメント（レコード型 AlbumReaction。写真と同じゾーンに置くので、アルバムのメンバー全員に見える）
struct AlbumReaction: Identifiable, Equatable {
    /// nico＝落書きで「流す」にしたニコニコ風の文字（text は `NicoComment` の JSON。写真を開くと流れる）
    enum Kind: String { case like, emoji, comment, sticker, haiku, radio, review, verdict, nico }
    let id: CKRecord.ID
    /// どの写真への反応か（写真のレコード名）
    let photo: String
    let kind: Kind
    /// 絵文字、コメントの文、またはシールの名前
    let text: String
    let creator: String?
    let createdAt: Date
    /// 書いた人が自分で決めた名前（iCloud からは相手の名前が分からないので、反応と一緒に保存する）
    var author: String? = nil

    static func == (a: AlbumReaction, b: AlbumReaction) -> Bool { a.id == b.id }
}

/// 見られるアルバム（自分のアルバム、または招待された友だちのアルバム）
struct AlbumRef: Identifiable, Hashable {
    let zoneID: CKRecordZone.ID
    let isOwner: Bool
    let title: String
    var id: String { zoneID.ownerName + "/" + zoneID.zoneName }
}

/// iCloud（CloudKit）を使った共有アルバム。
/// 自分のアルバムは非公開データベースのゾーン 1 つずつ（最初の 1 つは "SharedAlbum"、追加分は "Album-…"）に置き、
/// ゾーンごと CKShare で共有する。友だちのグループごとにアルバムを分けて、それぞれ別の人を招待できる。
/// 招待を受けた友だちのアルバムは共有データベースに現れる。写真は「AlbumPhoto」レコードとして保存する
/// （フル解像度の image、一覧用の thumbnail、撮影日時 takenAt、モード名 mode）。
/// 一覧は検索（インデックスが要る）ではなく、ゾーンの変更の取得で読む
@MainActor
final class AlbumStore: ObservableObject {
    static let shared = AlbumStore()

    nonisolated static let container = CKContainer.default()
    nonisolated static let recordType = "AlbumPhoto"
    nonisolated static let reactionType = "AlbumReaction"
    /// 通知を出さない書き込み（AI 先生の査定）。通知の見張り（CKDatabaseSubscription）は AlbumPhoto と AlbumReaction だけなので、
    /// この種類で保存すればプッシュ自体が飛ばない（「添削は通知いかないようにして」、2026年12月12日）。欄は AlbumReaction と同じ
    nonisolated static let noteType = "AlbumNote"
    nonisolated static let ownZoneID = CKRecordZone.ID(zoneName: "SharedAlbum", ownerName: CKCurrentUserDefaultName)
    /// 追加で作ったアルバムのゾーン名の頭
    nonisolated static let albumZonePrefix = "Album-"
    nonisolated static let defaultShareTitle = "フィルムカメラの共有アルバム"

    /// 自分で作ったアルバムの名前（ゾーン名 → 名前）。招待した後は共有の題名からも読める
    private var albumTitles: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "albumTitles") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "albumTitles") }
    }

    @Published private(set) var albums: [AlbumRef] = []
    @Published var selectedID: String? {
        didSet {
            UserDefaults.standard.set(selectedID, forKey: "albumSelected")
            if oldValue != selectedID {
                share = nil
                Task { await loadPhotos() }
            }
        }
    }
    @Published private(set) var photos: [AlbumPhoto] = []
    /// アルバムごとの表紙（いちばん新しい写真）と枚数。切り替えのカードに出す
    @Published private(set) var covers: [String: UIImage] = [:]
    @Published private(set) var counts: [String: Int] = [:]
    /// 選んでいるアルバムのメンバー（ユーザーの recordName → 名前）。写真を入れた人の表示に使う
    @Published private(set) var members: [String: String] = [:]
    /// 反応に書いてあった名前（人 → 名前）。iCloud の共有では相手の名前が分からないことが多いので、これで補う
    @Published private(set) var authorNames: [String: String] = [:]
    /// 写真ごとの反応（写真のレコード名 → いいね・絵文字・コメント、古い順）
    @Published private(set) var reactions: [String: [AlbumReaction]] = [:]
    /// 撮影画面で使いたいモード（写真の「このフィルタで撮る」）。カメラの画面が受け取って切り替える
    @Published var requestedMode: String?
    /// ウィジェットの「カメラ」から開かれた（そのままのモードでカメラを開く）
    @Published var openCamera = false
    /// 自分の recordName（自分が入れた写真を見分ける）
    private var myRecordName: String?
    /// 大きく見た写真をしばらく取っておく
    private var fullCache: [CKRecord.ID: UIImage] = [:]
    private var fullOrder: [CKRecord.ID] = []
    /// 読み込み中の大きな写真（同じ写真を何度も受け取らない。先読みと表示が重なっても 1 回）
    private var fullLoading: [CKRecord.ID: Task<UIImage?, Never>] = [:]

    /// 画面に出すための読み込みは急いでもらう（iCloud の処理の優先度を上げる）
    private static let urgent: CKOperation.Configuration = {
        let configuration = CKOperation.Configuration()
        configuration.qualityOfService = .userInitiated
        return configuration
    }()
    @Published private(set) var isLoading = false
    @Published private(set) var uploading = 0
    /// うまくいかなかったときの説明（iCloud に未サインインなど）
    @Published var status: String?
    /// 撮った写真を自動で共有アルバムにも入れるか
    @Published var autoAdd: Bool {
        didSet { UserDefaults.standard.set(autoAdd, forKey: "albumAutoAdd") }
    }
    /// 用意できた招待（自分のアルバムの共有）。これがあると「招待を送る」が出る
    @Published private(set) var share: CKShare?
    @Published private(set) var isPreparingShare = false
    /// このアルバムに参加している友だちの名前（作った人は除く）
    var participantNames: [String] {
        guard let share else { return [] }
        return share.participants
            .filter { $0.role != .owner && $0.acceptanceStatus == .accepted }
            .map { participant in
                participant.userIdentity.nameComponents
                    .map { PersonNameComponentsFormatter().string(from: $0) }
                    .flatMap { $0.isEmpty ? nil : $0 } ?? "名前なしの参加者"
            }
    }

    /// 招待を受け取ったときなどに、アルバムの画面を開く
    @Published var showAlbum = false
    /// 通知をタップしたときの飛ぶ先（"photo:写真のレコード名"、"haiku"、"radio"）。飛んだら nil に戻す
    @Published var jump: String?

    var selected: AlbumRef? { albums.first { $0.id == selectedID } ?? albums.first }

    /// 一覧用の小さい画像を、読み込み直さずに使い回す（アルバム ID|レコード名 → 画像）
    private var thumbMemory: [String: UIImage] = [:]
    /// いま画面に出している写真がどのアルバムのものか
    private var shownAlbumID: String?

    private init() {
        AlbumCache.clearFullImagesOnce()
        AlbumCache.moveToSupportOnce()
        autoAdd = UserDefaults.standard.bool(forKey: "albumAutoAdd")
        selectedID = UserDefaults.standard.string(forKey: "albumSelected")
        // 前回の控えから、アルバムの一覧と写真をすぐ出す（iCloud からは後で差分だけ取り込む）
        albums = AlbumCache.loadAlbums().map {
            AlbumRef(zoneID: CKRecordZone.ID(zoneName: $0.zoneName, ownerName: $0.ownerName),
                     isOwner: $0.isOwner, title: $0.title)
        }
        for album in albums {
            apply(AlbumCache(albumID: album.id).load(), to: album)
        }
    }

    private func database(for album: AlbumRef) -> CKDatabase {
        album.isOwner ? Self.container.privateCloudDatabase : Self.container.sharedCloudDatabase
    }

    // MARK: - 読み込み

    /// アルバムの一覧と、選んでいるアルバムの写真を読み直す
    func refresh() async {
        DebugLog.add("アルバムを読み直す [\(Self.appState)]")
        isLoading = true
        defer { isLoading = false }
        do {
            guard try await Self.container.accountStatus() == .available else {
                status = "iCloud にサインインすると使えます（設定 → 自分の名前 → iCloud）"
                return
            }
            // 自分のアルバム（最初の 1 つは必ず用意する）
            try await Self.ensureZone(Self.ownZoneID)
            let privateDB = Self.container.privateCloudDatabase
            let titles = albumTitles
            var own: [AlbumRef] = []
            for zone in try await privateDB.allRecordZones() {
                let name = zone.zoneID.zoneName
                guard name == Self.ownZoneID.zoneName || name.hasPrefix(Self.albumZonePrefix) else { continue }
                let info = await Self.shareInfo(of: zone.zoneID, in: privateDB)
                let title = titles[name] ?? info.title
                    ?? (name == Self.ownZoneID.zoneName ? "自分のアルバム" : "アルバム")
                own.append(AlbumRef(zoneID: zone.zoneID, isOwner: true, title: title))
            }
            own.sort { a, b in
                if a.zoneID.zoneName == Self.ownZoneID.zoneName { return true }
                if b.zoneID.zoneName == Self.ownZoneID.zoneName { return false }
                return a.title < b.title
            }
            // 友だちのアルバム（招待を受けたもの）
            var list = own
            let shared = Self.container.sharedCloudDatabase
            for (index, zone) in try await shared.allRecordZones().enumerated() {
                let info = await Self.shareInfo(of: zone.zoneID, in: shared)
                let title = info.title ?? "友だちのアルバム \(index + 1)"
                list.append(AlbumRef(zoneID: zone.zoneID, isOwner: false,
                                     title: info.owner.map { "\(title)（\($0)）" } ?? title))
            }
            albums = list
            AlbumCache.saveAlbums(list.map {
                AlbumCache.Album(zoneName: $0.zoneID.zoneName, ownerName: $0.zoneID.ownerName,
                                 isOwner: $0.isOwner, title: $0.title)
            })
            status = nil
            await loadPhotos()
        } catch {
            // 読み込み中に画面を離れた・読み直しが重なったなどで取り消されたのはエラーではない
            guard !Self.isCancellation(error) else { return }
            status = Self.describe(error)
        }
    }

    /// 選んでいるアルバムの写真を読む。まず端末の控えをすぐ出し、
    /// iCloud からは前回読んだ位置より後の変更（追加・削除・反応）だけを受け取って控えに足す
    func loadPhotos() async {
        guard let album = selected else { return }
        let cache = AlbumCache(albumID: album.id)
        var state = cache.load()
        if state.token != nil || !state.photos.isEmpty {
            apply(state, to: album)
        } else if shownAlbumID != album.id {
            // 控えがまだない（初めて開く）アルバム：読み終わるまで「読み込み中」を出す
            photos = []
            reactions = [:]
        }
        isLoading = true
        defer { isLoading = false }
        let db = database(for: album)
        do {
            if album.isOwner { try await Self.ensureZone(album.zoneID) }
            if myRecordName == nil { myRecordName = try? await Self.container.userRecordID().recordName }
            // 招待があれば読んでおく（参加した人を表示し、すぐ招待を送れるように。写真を入れた人の名前にも使う）
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: album.zoneID)
            let existing = try? await db.record(for: shareID) as? CKShare
            if album.id == selected?.id {
                if album.isOwner { share = existing }
                members = Self.memberNames(of: existing)
            }
            do {
                try await fetchChanges(db, album: album, cache: cache, state: &state)
            } catch let error as CKError where error.code == .changeTokenExpired {
                // 読んだ位置が古すぎるときは、控えを捨てて最初から
                cache.clear()
                thumbMemory = thumbMemory.filter { !$0.key.hasPrefix(album.id + "|") }
                state = AlbumCache.State()
                try await fetchChanges(db, album: album, cache: cache, state: &state)
            }
            cache.save(state)
            apply(state, to: album)
            if album.id == selected?.id { freshAlbumID = album.id }
        } catch {
            guard !Self.isCancellation(error) else { return }
            // つながらないときも、控えの写真はそのまま見られる
            status = Self.describe(error)
        }
    }

    /// 前回の位置から後の変更を受け取って、控え（state と画像のファイル）に反映する
    private func fetchChanges(_ db: CKDatabase, album: AlbumRef, cache: AlbumCache,
                              state: inout AlbumCache.State) async throws {
        var token = state.changeToken
        var more = true
        while more {
            let since = token
            let changes = try await db.configuredWith(configuration: Self.urgent) { db in
                try await db.recordZoneChanges(inZoneWith: album.zoneID, since: since,
                                               desiredKeys: ["thumbnail", "takenAt", "mode", "location", "edited",
                                                             "photo", "kind", "text", "createdAt", "sticker", "author"])
            }
            for (_, result) in changes.modificationResultsByID {
                guard case .success(let modification) = result else { continue }
                let record = modification.record
                let name = record.recordID.recordName
                switch record.recordType {
                case Self.recordType:
                    // 前からある写真が書き換わった（落書き・元に戻す）：大きく見る用の控えは古いので捨てて、次に開いたとき読み直す
                    if state.photos[name] != nil {
                        try? FileManager.default.removeItem(at: cache.fullURL(name))
                        fullCache[record.recordID] = nil
                    }
                    state.photos[name] = AlbumCache.Photo(
                        name: name,
                        takenAt: record["takenAt"] as? Date ?? record.creationDate ?? .distantPast,
                        mode: record["mode"] as? String ?? "",
                        creator: record.creatorUserRecordID?.recordName,
                        latitude: (record["location"] as? CLLocation)?.coordinate.latitude,
                        longitude: (record["location"] as? CLLocation)?.coordinate.longitude,
                        edited: (record["edited"] as? Int64 ?? 0) != 0)
                    if let url = (record["thumbnail"] as? CKAsset)?.fileURL,
                       let image = Self.downsample(url, maxPixel: 600) {
                        cache.store(image, at: cache.thumbnailURL(name), quality: 0.8)
                        thumbMemory[album.id + "|" + name] = image
                    }
                case Self.reactionType, Self.noteType:
                    guard let photo = record["photo"] as? String, let kind = record["kind"] as? String else { continue }
                    // シールの反応は、画像を控えに取っておく
                    if let url = (record["sticker"] as? CKAsset)?.fileURL, let data = try? Data(contentsOf: url) {
                        let file = cache.stickerURL(name)
                        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                                 withIntermediateDirectories: true)
                        try? data.write(to: file, options: .atomic)
                        stickerMemory[file.path] = nil
                    }
                    state.reactions[name] = AlbumCache.Reaction(
                        name: name, photo: photo, kind: kind,
                        text: record["text"] as? String ?? "",
                        creator: record.creatorUserRecordID?.recordName,
                        createdAt: record["createdAt"] as? Date ?? record.creationDate ?? .distantPast,
                        author: record["author"] as? String)
                default:
                    break
                }
            }
            for deletion in changes.deletions {
                let name = deletion.recordID.recordName
                state.photos[name] = nil
                state.reactions[name] = nil
                cache.removeImages(name)
                thumbMemory[album.id + "|" + name] = nil
            }
            token = changes.changeToken
            more = changes.moreComing
            // 写真の多いアルバムは何回かに分けて届くので、届いた分からすぐ画面に出す（全部そろうまで待たせない）
            if more, album.id == selected?.id {
                state.changeToken = token
                cache.save(state)
                apply(state, to: album)
            }
        }
        state.changeToken = token
    }

    /// 控えの中身を画面に出す。選んでいないアルバムは、枚数と表紙だけ
    private func apply(_ state: AlbumCache.State, to album: AlbumRef) {
        let cache = AlbumCache(albumID: album.id)
        counts[album.id] = state.photos.count
        guard album.id == selected?.id else {
            if let newest = state.photos.values.max(by: { $0.takenAt < $1.takenAt }) {
                covers[album.id] = thumbnail(newest.name, album: album, cache: cache)
            } else {
                covers[album.id] = nil
            }
            return
        }
        let list = state.photos.values.map { photo in
            AlbumPhoto(id: CKRecord.ID(recordName: photo.name, zoneID: album.zoneID),
                       takenAt: photo.takenAt, mode: photo.mode,
                       thumbnail: thumbnail(photo.name, album: album, cache: cache),
                       creator: photo.creator,
                       location: photo.latitude.flatMap { latitude in
                           photo.longitude.map { CLLocationCoordinate2D(latitude: latitude, longitude: $0) }
                       },
                       edited: photo.edited ?? false)
        }
        .sorted { $0.takenAt > $1.takenAt }
        covers[album.id] = list.first?.thumbnail
        photos = list
        shownAlbumID = album.id
        updateWidget(list, album: album)
        let loaded = state.reactions.values.compactMap { item -> AlbumReaction? in
            guard let kind = AlbumReaction.Kind(rawValue: item.kind) else { return nil }
            return AlbumReaction(id: CKRecord.ID(recordName: item.name, zoneID: album.zoneID), photo: item.photo,
                                 kind: kind, text: item.text, creator: item.creator, createdAt: item.createdAt,
                                 author: item.author)
        }
        // 反応に書いてある名前から「だれ = どの人」を覚えておく（写真を入れた人の名前にも使う）
        var names = authorNames
        for item in loaded.sorted(by: { $0.createdAt < $1.createdAt }) {
            if let creator = item.creator, let author = item.author, !author.isEmpty { names[creator] = author }
        }
        authorNames = names
        AlbumActivity.rememberAuthors(names)
        reactions = Dictionary(grouping: Self.merge(loaded, pending: settlePending(state, album: album)), by: \.photo)
            .mapValues { $0.sorted { $0.createdAt < $1.createdAt } }
    }

    // MARK: 保存したばかりの反応を、読み直しで消さない（2026年12月16日、「納得不服が保存されない」）
    // 保存の途中や直後に読み直しが終わると、控え（state）にはまだ新しい反応が無いので、画面から消えていた。
    // 自分が保存・削除した反応は、iCloud から同じもの（以降）が届くまで、ここに取っておいて重ねる

    private struct PendingWrite {
        let albumID: String
        /// nil なら削除
        let reaction: AlbumReaction?
        let at: Date
    }
    private var pendingWrites: [String: PendingWrite] = [:]

    private func rememberPending(_ name: String, album: AlbumRef, reaction: AlbumReaction?) {
        pendingWrites[name] = PendingWrite(albumID: album.id, reaction: reaction, at: Date())
    }

    /// 届いた控えで片づいた保存を外し、まだ届いていない保存（と削除）を返す
    private func settlePending(_ state: AlbumCache.State, album: AlbumRef) -> [String: PendingWrite] {
        let now = Date()
        for (name, write) in pendingWrites where write.albumID == album.id {
            let arrived = state.reactions[name]
            let settled: Bool
            if let reaction = write.reaction {
                settled = arrived.map { $0.createdAt >= reaction.createdAt.addingTimeInterval(-1) } ?? false
            } else {
                settled = arrived == nil
            }
            // 10 分たっても届かないものは、もう重ねない（どこかで消された・上書きされた）
            if settled || now.timeIntervalSince(write.at) > 600 { pendingWrites[name] = nil }
        }
        return pendingWrites.filter { $0.value.albumID == album.id }
    }

    private static func merge(_ loaded: [AlbumReaction], pending: [String: PendingWrite]) -> [AlbumReaction] {
        guard !pending.isEmpty else { return loaded }
        var list = loaded.filter { pending[$0.id.recordName] == nil }
        list.append(contentsOf: pending.values.compactMap(\.reaction))
        return list
    }

    /// ホーム画面のウィジェットに、選んでいるアルバムの新しい写真を渡す（変わったときだけ書き直す）
    private func updateWidget(_ list: [AlbumPhoto], album: AlbumRef) {
        let newest = Array(list.prefix(AlbumWidgetData.maxEntries))
        let files = newest.map { $0.id.recordName + ".jpg" }
        let current = AlbumWidgetData.load()
        let dates = Array(list.prefix(AlbumWidgetData.maxDates).map(\.takenAt))
        guard current.entries.map(\.file) != files || current.entries.first?.albumTitle != album.title
                || current.totalCount != list.count || current.recentDates != dates,
              let folder = AlbumWidgetData.folder else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // 前の画像は消して、新しい分だけ置く
        for old in current.entries where !files.contains(old.file) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old.file))
        }
        var data = AlbumWidgetData()
        data.totalCount = list.count
        data.recentDates = dates
        for (photo, file) in zip(newest, files) {
            if let image = photo.thumbnail.map(Self.widgetSized), let jpeg = image.jpegData(compressionQuality: 0.8) {
                try? jpeg.write(to: folder.appendingPathComponent(file), options: .atomic)
            }
            data.entries.append(.init(file: file, albumTitle: album.title, who: creatorName(of: photo),
                                      takenAt: photo.takenAt))
        }
        data.save()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func thumbnail(_ name: String, album: AlbumRef, cache: AlbumCache) -> UIImage? {
        let key = album.id + "|" + name
        if let image = thumbMemory[key] { return image }
        let image = cache.thumbnail(name)
        if let image { thumbMemory[key] = image }
        return image
    }

    /// 1 枚をフル解像度で読む（表示用に長い辺 2400px まで縮める）
    func fullImage(of photo: AlbumPhoto) async -> UIImage? {
        if let cached = fullCache[photo.id] { return cached }
        if let running = fullLoading[photo.id] { return await running.value }
        let task = Task { await loadFullImage(of: photo) }
        fullLoading[photo.id] = task
        let image = await task.value
        fullLoading[photo.id] = nil
        return image
    }

    /// となりの写真を先に読んでおく（めくったときにすぐ大きく見られるように）
    func prefetchFull(_ photos: [AlbumPhoto]) {
        for photo in photos where fullCache[photo.id] == nil && fullLoading[photo.id] == nil {
            Task { _ = await fullImage(of: photo) }
        }
    }

    private func loadFullImage(of photo: AlbumPhoto) async -> UIImage? {
        // 一度見た写真は端末の控えから（iCloud から受け取り直さない）
        let cache = selected.map { AlbumCache(albumID: $0.id) }
        let image: UIImage
        if let stored = cache?.fullImage(photo.id.recordName) {
            image = stored
        } else {
            guard let url = await fullFile(of: photo) else { return nil }
            // 大きな写真を縮めるのは時間がかかるので、画面の処理を止めないよう別のところで
            guard let downloaded = await Task.detached(priority: .userInitiated, operation: {
                Self.downsample(url, maxPixel: 2400)
            }).value else { return nil }
            if let cache { cache.store(downloaded, at: cache.fullURL(photo.id.recordName), quality: 0.9) }
            image = downloaded
        }
        fullCache[photo.id] = image
        fullOrder.append(photo.id)
        if fullOrder.count > 12 { fullCache[fullOrder.removeFirst()] = nil }
        return image
    }

    /// 1 枚の元のファイル（CloudKit が一時的に置いた場所）
    private func fullFile(of photo: AlbumPhoto) async -> URL? {
        guard let album = selected else { return nil }
        guard let results = try? await database(for: album).configuredWith(configuration: Self.urgent, body: { db in
                  try await db.records(for: [photo.id], desiredKeys: ["image"])
              }),
              case .success(let record)? = results[photo.id],
              let asset = record["image"] as? CKAsset else { return nil }
        return asset.fileURL
    }

    // MARK: - 入れた人

    /// 写真を入れた人の名前（自分なら「自分」）
    func creatorName(of photo: AlbumPhoto) -> String {
        guard let creator = photo.creator else { return "だれか" }
        if isMine(photo) { return "自分" }
        return Self.bestName(creator, members: members, authors: authorNames)
    }

    /// 共有の参加者名が本物ならそれ、仮の名前（「名前なしの参加者」など）ならコメントに書いてあった名前
    private static func bestName(_ creator: String, members: [String: String], authors: [String: String]) -> String {
        if let real = members[creator], !AlbumActivity.placeholderNames.contains(real) { return real }
        return authors[creator] ?? AlbumActivity.rememberedAuthors()[creator] ?? members[creator] ?? "メンバー"
    }

    /// 反応・コメントに出す名前（自分で決めた名前を書いていればそれ）
    func name(of reaction: AlbumReaction) -> String {
        if isMine(reaction.creator) { return "自分" }
        if let author = reaction.author, !author.isEmpty { return author }
        return name(of: reaction.creator)
    }

    /// コメントに出す自分の名前（アルバムのメンバーに見える）
    @Published var nickname: String = UserDefaults.standard.string(forKey: "albumNickname") ?? "" {
        didSet { UserDefaults.standard.set(nickname, forKey: "albumNickname") }
    }

    func isMine(_ photo: AlbumPhoto) -> Bool { isMine(photo.creator) }

    func isMine(_ creator: String?) -> Bool {
        guard let creator else { return false }
        return creator == CKCurrentUserDefaultName || creator == myRecordName
    }

    /// 反応した人の名前（自分なら「自分」）
    func name(of creator: String?) -> String {
        guard let creator else { return "だれか" }
        if isMine(creator) { return "自分" }
        return Self.bestName(creator, members: members, authors: authorNames)
    }

    /// 消せる写真か（自分が入れたもの。自分のアルバムなら全部）
    func canDelete(_ photo: AlbumPhoto) -> Bool {
        selected?.isOwner == true || isMine(photo)
    }

    nonisolated static func memberNames(of share: CKShare?) -> [String: String] {
        AlbumActivity.memberNames(of: share)
    }

    // MARK: - 今週の一句（2026年12月15日、持ち主の「1日の俳句ではなく、一週間の俳句にして」で 1 日 1 句から週 1 句に）

    /// 一句の反応の target（句はすべてここにまとめる）
    nonisolated static let haikuTarget = "haiku"

    /// 選んでいるアルバムの句（新しい順）
    var haikus: [AlbumReaction] {
        (reactions[Self.haikuTarget] ?? []).filter { $0.kind == .haiku }.sorted { $0.createdAt > $1.createdAt }
    }

    /// 週の区切り（月曜はじまり）
    nonisolated static var weekCalendar: Calendar {
        var calendar = Calendar.current
        calendar.firstWeekday = 2
        return calendar
    }

    /// その日をふくむ週（月曜〜日曜）
    nonisolated static func week(of date: Date) -> DateInterval {
        weekCalendar.dateInterval(of: .weekOfYear, for: date)
            ?? DateInterval(start: Calendar.current.startOfDay(for: date), duration: 7 * 24 * 3600)
    }

    /// 今週よまれた句（新しい順）。2026年12月19日、持ち主の「今日の一句は何句でも出せるようにして」で、1 人 1 句の決まりをやめた
    var weekHaikus: [AlbumReaction] {
        let start = Self.week(of: Date()).start
        return haikus.filter { $0.createdAt >= start }
    }

    /// 今週の自分の句（新しい順）
    var myWeekHaikus: [AlbumReaction] { weekHaikus.filter { isMine($0.creator) } }
    var myWeekHaiku: AlbumReaction? { myWeekHaikus.first }

    private static let haikuStamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMddHHmmssSSS"
        return f
    }()

    /// 一句よむ（何句でも。レコード名は haiku-よんだ時刻-haiku-自分）。replacing を渡すと、その句を書き直す（同じレコードに上書き）
    func postHaiku(_ text: String, replacing old: AlbumReaction? = nil) async -> Bool {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return false }
        let key: String
        if let old, isMine(old.creator), let range = old.id.recordName.range(of: "-\(Self.haikuTarget)-", options: .backwards),
           !old.id.recordName[..<range.lowerBound].isEmpty {
            key = String(old.id.recordName[..<range.lowerBound])
        } else {
            key = "haiku-" + Self.haikuStamp.string(from: Date())
        }
        let ok = await addReaction(target: Self.haikuTarget, kind: .haiku, text: String(body.prefix(60)), key: key)
        // 投稿したらすぐ AI 先生に添削させる（持ち主の希望。先生を呼べない iPhone では何もしない）
        let me = myRecordName ?? CKCurrentUserDefaultName
        if ok, let posted = haikus.first(where: { $0.id.recordName == "\(key)-\(Self.haikuTarget)-\(me)" }) {
            Task { await autoReview(posted) }
        }
        return ok
    }

    /// 自分の句を消す（その句への講評・票・いいねは、だれにも見えなくなる）
    func deleteHaiku(_ haiku: AlbumReaction) async {
        guard isMine(haiku.creator) else { return }
        await removeReaction(haiku)
    }

    /// iCloud から読み終えたアルバム（控えだけで、まだ読めていないときは講評を新しく作らない。
    /// 読めていないと「講評がまだ無い」に見えて、別の講評ができ、みんなの納得・不服が消えていた）
    @Published private(set) var freshAlbumID: String?

    /// 句の講評を新しく作ってよいか（講評がまだ無く、iCloud から読み終えている）
    func canStartReview(_ haiku: AlbumReaction) -> Bool {
        review(of: haiku) == nil && freshAlbumID != nil && freshAlbumID == selected?.id
    }

    /// 添削中の句（レコード名）。アルバムの「AI 先生の添削」の帯に「添削中…」を出す
    @Published private(set) var reviewingHaikus: Set<String> = []
    private var autoReviewTried: Set<String> = []

    /// 自分の句をまだ添削していなければ、先生に添削させてアルバムに残す
    func autoReview(_ haiku: AlbumReaction) async {
        let key = haiku.id.recordName + "|" + haiku.text
        guard isMine(haiku.creator), canStartReview(haiku), HaikuTeacher.unavailableReason == nil,
              !autoReviewTried.contains(key) else { return }
        autoReviewTried.insert(key)
        reviewingHaikus.insert(haiku.id.recordName)
        defer { reviewingHaikus.remove(haiku.id.recordName) }
        do {
            let review = try await HaikuTeacher.review(haiku.text)
            _ = await saveReview(review, for: haiku)
        } catch {
            DebugLog.add("AI 先生：自動の添削ができなかった \(error)")
        }
    }

    /// 句をいまの先生で講評しなおす。**全員が「不服」のときだけ**（持ち主の希望、2026年12月16日。これ以外に講評をやり直す入口は無い）
    func reReview(_ haiku: AlbumReaction) async {
        guard verdicts(for: haiku).allObject, HaikuTeacher.unavailableReason == nil,
              !reviewingHaikus.contains(haiku.id.recordName) else { return }
        reviewingHaikus.insert(haiku.id.recordName)
        defer { reviewingHaikus.remove(haiku.id.recordName) }
        do {
            guard let current = self.review(of: haiku) else { return }
            var review = try await HaikuTeacher.review(haiku.text)
            review.after = Self.reviewMark(current)
            _ = await saveReview(review, for: haiku)
        } catch {
            DebugLog.add("AI 先生：添削しなおせなかった \(error)")
        }
    }

    /// アルバムを開いたとき、今週の自分の句でまだ添削されていないものを添削させる
    func autoReviewMyHaiku() async {
        for mine in myWeekHaikus { await autoReview(mine) }
    }

    /// AI 先生の査定（句ごと。いちばん新しいもの）
    struct HaikuReview: Codable {
        let rank: String
        let comment: String
        let revised: String
        /// 査定したときの句（同じ日によみ直したら、前の句の査定を出さないため。古い査定には無い）
        var original: String? = nil
        /// やり直した講評なら、前の講評の印（全員が不服でやり直したときだけ付く。これが無い講評があとから来ても、前の講評を替えない）
        var after: String? = nil
    }

    /// いまの講評。最初の講評（やり直しでないもの）のうちいちばん新しいものから、「全員が不服」でやり直した講評をたどる
    func review(of haiku: AlbumReaction) -> HaikuReview? {
        let all = (reactions[haiku.id.recordName] ?? []).filter { $0.kind == .review }
            .sorted { $0.createdAt > $1.createdAt }
            .compactMap { try? JSONDecoder().decode(HaikuReview.self, from: Data($0.text.utf8)) }
            .filter { $0.original == nil || $0.original == haiku.text }
            .map { HaikuReview(rank: $0.rank, comment: $0.comment, revised: HaikuTeacher.clean($0.revised),
                               original: $0.original, after: $0.after) }
        guard var current = all.first(where: { $0.after == nil }) ?? all.first else { return nil }
        var seen: Set<String> = []
        while seen.insert(Self.reviewMark(current)).inserted,
              let next = all.first(where: { $0.after == Self.reviewMark(current) }) {
            current = next
        }
        return current
    }

    /// 査定をアルバムに残す（みんなが見られる。同じ人がもう一度査定してもらうと上書き）
    func saveReview(_ review: HaikuReview, for haiku: AlbumReaction) async -> Bool {
        var review = review
        review.original = haiku.text
        // 先生が考えている間に、ほかの人の講評が届いていたら、最初の講評は重ねて作らない（票が消えないように）
        if review.after == nil, self.review(of: haiku) != nil {
            DebugLog.add("AI 先生：もう講評があるので、新しい講評は残さない")
            return true
        }
        guard let data = try? JSONEncoder().encode(review) else { return false }
        // 前の版は AlbumReaction の review-… に置いていた。種類の違うレコードは同じ名前にできないので、名前を分ける
        return await addReaction(target: haiku.id.recordName, kind: .review, text: String(decoding: data, as: UTF8.self),
                                 key: "note-review")
    }

    // MARK: 先生の講評に「納得」「不服」（持ち主の希望、2026年12月16日）
    // 1 人 1 票（レコード名 note-verdict-句のレコード名-自分、AlbumNote なので通知は飛ばない）。text は JSON で
    // { vote: agree / object / none, review: 講評の印 }。講評がやり直されると印が変わるので、前の票は数えない。
    // 「全員」は、その句がよまれた週に句をよんだ人全員（＋票を入れた人）。その全員が「不服」なら、講評をやり直せる

    enum Vote: String, Codable { case agree, object, none }
    private struct VoteBody: Codable { let vote: Vote; let review: String }

    struct Verdicts {
        /// 納得・不服を入れた人の名前
        var agree: [String] = []
        var object: [String] = []
        /// 全員の数（その週に句をよんだ人＋票を入れた人）
        var total = 0
        var mine: Vote = .none
        /// 全員が不服（講評をやり直せる）
        var allObject: Bool { total > 0 && object.count == total }
    }

    /// 講評の印（ランク・講評・添削した句から作る。どの端末でも同じになる）
    nonisolated static func reviewMark(_ review: HaikuReview) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in (review.rank + "|" + review.comment + "|" + review.revised).utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 36)
    }

    private func personKey(_ creator: String?, fallback: String) -> String {
        isMine(creator) ? "me" : (creator ?? fallback)
    }

    /// いまの講評への票
    func verdicts(for haiku: AlbumReaction) -> Verdicts {
        guard let review = review(of: haiku) else { return Verdicts() }
        let mark = Self.reviewMark(review)
        var votes: [String: (Vote, AlbumReaction)] = [:]
        for reaction in (reactions[haiku.id.recordName] ?? []).filter({ $0.kind == .verdict })
            .sorted(by: { $0.createdAt < $1.createdAt }) {
            guard let body = try? JSONDecoder().decode(VoteBody.self, from: Data(reaction.text.utf8)),
                  body.review == mark else { continue }
            votes[personKey(reaction.creator, fallback: reaction.id.recordName)] = (body.vote, reaction)
        }
        // その週に句をよんだ人
        let week = Self.week(of: haiku.createdAt)
        var people = Set(haikus.filter { week.contains($0.createdAt) }.map { personKey($0.creator, fallback: $0.id.recordName) })
        people.insert(personKey(haiku.creator, fallback: haiku.id.recordName))
        for (person, entry) in votes where entry.0 != .none { people.insert(person) }
        var result = Verdicts(total: people.count)
        for person in people.sorted() {
            guard let entry = votes[person] else { continue }
            if entry.0 == .agree { result.agree.append(name(of: entry.1)) }
            if entry.0 == .object { result.object.append(name(of: entry.1)) }
        }
        result.mine = votes["me"]?.0 ?? .none
        return result
    }

    /// 納得・不服を入れる（同じほうをもう一度押すと取り消し）
    /// 保存できなかったら false（理由は status）。連打で無視したときは true
    @discardableResult
    func vote(_ vote: Vote, on haiku: AlbumReaction) async -> Bool {
        guard let review = review(of: haiku) else { return false }
        guard canToggle("verdict-\(haiku.id.recordName)") else { return true }
        let next: Vote = verdicts(for: haiku).mine == vote ? .none : vote
        guard let data = try? JSONEncoder().encode(VoteBody(vote: next, review: Self.reviewMark(review))) else { return false }
        DebugLog.add("講評に \(next.rawValue)：\(haiku.id.recordName)")
        return await addReaction(target: haiku.id.recordName, kind: .verdict, text: String(decoding: data, as: UTF8.self),
                                 key: "note-verdict")
    }

    func haikuLikes(_ haiku: AlbumReaction) -> [AlbumReaction] {
        (reactions[haiku.id.recordName] ?? []).filter { $0.kind == .like }
    }

    func toggleHaikuLike(_ haiku: AlbumReaction) async {
        guard canToggle("like-\(haiku.id.recordName)") else { return }
        if let mine = haikuLikes(haiku).first(where: { isMine($0.creator) }) {
            await removeReaction(mine)
        } else {
            await addReaction(target: haiku.id.recordName, kind: .like, text: "", key: "like")
        }
    }

    // MARK: - ラジオ（Spotify の曲のリクエスト）

    /// 一曲のリクエスト（AlbumReaction の text に JSON で入れる。kind = radio、photo = "radio"）
    struct RadioPost: Codable {
        let track: SpotifyTrack
        let comment: String
    }

    nonisolated static let radioTarget = "radio"

    /// 選んでいるアルバムのリクエスト（新しい順）
    var radioPosts: [(reaction: AlbumReaction, post: RadioPost)] {
        (reactions[Self.radioTarget] ?? []).filter { $0.kind == .radio }
            .compactMap { reaction in
                (try? JSONDecoder().decode(RadioPost.self, from: Data(reaction.text.utf8))).map { (reaction, $0) }
            }
            .sorted { $0.reaction.createdAt > $1.reaction.createdAt }
    }

    /// 曲をリクエストする（DJ のひとことつき）
    func postRadio(_ track: SpotifyTrack, comment: String) async -> Bool {
        let post = RadioPost(track: track, comment: String(comment.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140)))
        guard let data = try? JSONEncoder().encode(post) else { return false }
        return await addReaction(target: Self.radioTarget, kind: .radio, text: String(decoding: data, as: UTF8.self), key: nil)
    }

    // MARK: - 書き込みの緊急ブレーキ

    /// 共有アルバムへの書き込みは、1 回ごとにメンバー全員へプッシュ（通知のもと）が飛ぶ。
    /// 2026年12月10日、iOS 27（ベータ）の端末 1 台が保存と削除を毎秒くり返し、全員に通知が 100 件近く届いた。
    /// 原因が何であっても嵐にならないよう、1 分間に 20 回を超えたら 5 分間書き込みを止める
    private var recentWrites: [Date] = []
    private var writesPausedUntil: Date?
    private var lastToggle: [String: Date] = [:]

    private func allowWrite(_ what: String, file: String = #fileID, line: Int = #line) -> Bool {
        let now = Date()
        let state = Self.appState
        if let until = writesPausedUntil, now < until {
            DebugLog.add("書き込みを止めた（ブレーキ中）: \(what) [\(state)]", file: file, line: line)
            return false
        }
        recentWrites = recentWrites.filter { now.timeIntervalSince($0) < 60 }
        guard recentWrites.count < 20 else {
            writesPausedUntil = now.addingTimeInterval(300)
            status = "短い間に書き込みが多すぎたので、5 分間止めています"
            DebugLog.add("⚠️ ブレーキ：1 分に 20 回をこえた。5 分止める: \(what) [\(state)]", file: file, line: line)
            return false
        }
        recentWrites.append(now)
        DebugLog.add("書き込み: \(what) [\(state)]", file: file, line: line)
        return true
    }

    /// アプリの今の状態（記録用）
    static var appState: String {
        switch UIApplication.shared.applicationState {
        case .active: return "前"
        case .inactive: return "切り替え中"
        case .background: return "裏"
        @unknown default: return "?"
        }
    }

    /// 同じ反応の付ける・外すは、1 秒以上あけないと受け付けない（連打や、画面の不具合で何度も呼ばれたとき）
    private func canToggle(_ key: String) -> Bool {
        let now = Date()
        if let last = lastToggle[key], now.timeIntervalSince(last) < 1 {
            DebugLog.add("付け外しが 1 秒以内にまた呼ばれたので無視: \(key) [\(Self.appState)]")
            return false
        }
        lastToggle[key] = now
        return true
    }

    // MARK: - いいね・絵文字・コメント

    func likes(of photo: AlbumPhoto) -> [AlbumReaction] {
        (reactions[photo.id.recordName] ?? []).filter { $0.kind == .like }
    }

    func comments(of photo: AlbumPhoto) -> [AlbumReaction] {
        (reactions[photo.id.recordName] ?? []).filter { $0.kind == .comment }
    }

    /// 落書きで「流す」にしたニコニコ風の文字（写真を開くと流れる）
    func nicoComments(of photo: AlbumPhoto) -> [AlbumReaction] {
        (reactions[photo.id.recordName] ?? []).filter { $0.kind == .nico }
    }

    /// 流れるコメントを保存する（1 回の落書きの分を 1 件にまとめる。通知も 1 回）
    @discardableResult
    func postNico(on photo: AlbumPhoto, items: [NicoComment]) async -> Bool {
        let list = items.filter { !$0.t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !list.isEmpty else { return true }
        return await addReaction(target: photo.id.recordName, kind: .nico, text: NicoComment.encode(list), key: nil)
    }

    /// 絵文字ごとの反応（よく使われた順）
    func emojis(of photo: AlbumPhoto) -> [(emoji: String, people: [AlbumReaction])] {
        let list = (reactions[photo.id.recordName] ?? []).filter { $0.kind == .emoji }
        return Dictionary(grouping: list, by: \.text)
            .map { (emoji: $0.key, people: $0.value) }
            .sorted { $0.people.count > $1.people.count || ($0.people.count == $1.people.count && $0.emoji < $1.emoji) }
    }

    /// シールごとの反応（名前でまとめる。よく使われた順）
    func stickers(of photo: AlbumPhoto) -> [(name: String, people: [AlbumReaction])] {
        let list = (reactions[photo.id.recordName] ?? []).filter { $0.kind == .sticker }
        return Dictionary(grouping: list, by: \.text)
            .map { (name: $0.key, people: $0.value) }
            .sorted { $0.people.count > $1.people.count || ($0.people.count == $1.people.count && $0.name < $1.name) }
    }

    func hasStuck(_ photo: AlbumPhoto, name: String) -> Bool {
        stickers(of: photo).first { $0.name == name }?.people.contains { isMine($0.creator) } ?? false
    }

    private var stickerMemory: [String: UIImage] = [:]

    /// シールの反応の画像
    func stickerImage(of reaction: AlbumReaction) -> UIImage? {
        guard let album = selected else { return nil }
        let file = AlbumCache(albumID: album.id).stickerURL(reaction.id.recordName)
        if let image = stickerMemory[file.path] { return image }
        guard let image = UIImage(contentsOfFile: file.path) else { return nil }
        stickerMemory[file.path] = image
        return image
    }

    /// シールで反応する・外す。自分のシール帳のシールか、ほかの人が付けた同じ名前のシールの画像を使う
    func toggleSticker(named name: String, on photo: AlbumPhoto, from item: StickerItem? = nil) async {
        guard canToggle("sticker-\(name)-\(photo.id.recordName)") else { return }
        let list = reactions[photo.id.recordName] ?? []
        if let mine = list.first(where: { $0.kind == .sticker && $0.text == name && isMine($0.creator) }) {
            await removeReaction(mine)
            return
        }
        let file: URL?
        if let item {
            file = StickerBook.shared.fileURL(item)
        } else if let own = StickerBook.shared.items.first(where: { $0.name == name }) {
            file = StickerBook.shared.fileURL(own)
        } else if let album = selected, let other = list.first(where: { $0.kind == .sticker && $0.text == name }) {
            file = AlbumCache(albumID: album.id).stickerURL(other.id.recordName)
        } else {
            file = nil
        }
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        await addReaction(to: photo, kind: .sticker, text: name, key: "sticker-" + name, asset: file)
    }

    func hasLiked(_ photo: AlbumPhoto) -> Bool { likes(of: photo).contains { isMine($0.creator) } }

    func hasReacted(_ photo: AlbumPhoto, with emoji: String) -> Bool {
        emojis(of: photo).first { $0.emoji == emoji }?.people.contains { isMine($0.creator) } ?? false
    }

    /// いいねを付ける・外す
    func toggleLike(_ photo: AlbumPhoto) async {
        guard canToggle("like-\(photo.id.recordName)") else { return }
        if let mine = likes(of: photo).first(where: { isMine($0.creator) }) {
            await removeReaction(mine)
        } else {
            await addReaction(to: photo, kind: .like, text: "", key: "like")
        }
    }

    /// 絵文字の反応を付ける・外す
    func toggleEmoji(_ emoji: String, on photo: AlbumPhoto) async {
        guard canToggle("emoji-\(emoji)-\(photo.id.recordName)") else { return }
        let mine = (reactions[photo.id.recordName] ?? [])
            .first { $0.kind == .emoji && $0.text == emoji && isMine($0.creator) }
        if let mine {
            await removeReaction(mine)
        } else {
            let code = emoji.unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: "-")
            await addReaction(to: photo, kind: .emoji, text: emoji, key: "emoji-" + code)
        }
    }

    func comment(on photo: AlbumPhoto, text: String) async {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        await addReaction(to: photo, kind: .comment, text: String(body.prefix(500)), key: nil)
    }

    /// 反応を保存する。いいねと絵文字は「写真＋人＋種類」で 1 つだけになるよう、決まった名前のレコードにする
    private func addReaction(to photo: AlbumPhoto, kind: AlbumReaction.Kind, text: String, key: String?,
                             asset: URL? = nil) async {
        await addReaction(target: photo.id.recordName, kind: kind, text: text, key: key, asset: asset)
    }

    /// 反応を保存する（target は写真のレコード名、今週の一句なら "haiku"、句へのいいねなら句のレコード名）
    @discardableResult
    private func addReaction(target: String, kind: AlbumReaction.Kind, text: String, key: String?,
                             asset: URL? = nil) async -> Bool {
        guard let album = selected, allowWrite("反応を保存 \(kind.rawValue) \(text.prefix(20)) 対象=\(target.prefix(12)) アルバム=「\(album.title)」\(album.zoneID.zoneName)") else { return false }
        let me = myRecordName ?? CKCurrentUserDefaultName
        let name = key.map { "\($0)-\(target)-\(me)" } ?? UUID().uuidString
        let recordID = CKRecord.ID(recordName: name, zoneID: album.zoneID)
        // 査定は通知の見張りの外（AlbumNote）に置く
        let record = CKRecord(recordType: kind == .review || kind == .verdict ? Self.noteType : Self.reactionType, recordID: recordID)
        record["photo"] = target as NSString
        record["kind"] = kind.rawValue as NSString
        record["text"] = text as NSString
        let now = Date()
        record["createdAt"] = now as NSDate
        let author = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty { record["author"] = author as NSString }
        if let asset {
            record["sticker"] = CKAsset(fileURL: asset)
            // すぐ画面に出せるよう、控えにも置く
            let file = AlbumCache(albumID: album.id).stickerURL(name)
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.copyItem(at: asset, to: file)
            stickerMemory[file.path] = nil
        }
        // 先に画面に出しておく（失敗したら戻す）
        let pending = AlbumReaction(id: recordID, photo: target, kind: kind, text: text,
                                    creator: CKCurrentUserDefaultName, createdAt: now, author: author)
        reactions[target, default: []].removeAll { $0.id == recordID }
        reactions[target, default: []].append(pending)
        // 前に入れていたもの（同じ名前）は、保存に失敗したら戻す
        let before = pendingWrites[name]
        rememberPending(name, album: album, reaction: pending)
        do {
            do {
                do {
                    try await saveOne(record, in: album)
                } catch let error as CKError where record.recordType == Self.noteType
                            && ![.networkUnavailable, .networkFailure, .requestRateLimited, .serviceUnavailable].contains(error.code) {
                    // 本番の iCloud に AlbumNote がまだ無い（スキーマを本番へ出す前）ときは、これまでどおり AlbumReaction に置く（通知は出る）
                    DebugLog.add("AlbumNote に保存できなかったので AlbumReaction に置く \(error)")
                    let fallback = CKRecord(recordType: Self.reactionType, recordID: recordID)
                    for key in record.allKeys() { fallback[key] = record[key] }
                    try await saveOne(fallback, in: album)
                }
            } catch let error as CKError where record["author"] != nil
                        && [.serverRejectedRequest, .invalidArguments, .partialFailure].contains(error.code) {
                // iCloud の設定（スキーマ）に名前の欄がまだ無いときは、名前なしで保存し直す
                record["author"] = nil
                try await saveOne(record, in: album)
            }
            status = nil
            DebugLog.add("反応を保存できた \(kind.rawValue) \(name)")
            return true
        } catch {
            reactions[target]?.removeAll { $0.id == recordID }
            pendingWrites[name] = before
            if let old = before?.reaction { reactions[target, default: []].append(old) }
            status = (kind == .comment || kind == .nico ? "コメントできませんでした：" : kind == .haiku ? "句を保存できませんでした：" : "反応できませんでした：")
                + Self.describe(error)
            DebugLog.add("⚠️ 反応の保存に失敗 \(kind.rawValue) \(name): \(error)")
            return false
        }
    }

    /// 1 件を保存する。まとめて送る方式（modifyRecords）は 1 件ごとの失敗をエラーとして上げず結果の欄に入れるので、
    /// それを取り出して投げる（見落とすと、保存できていないのに画面には出たままになり、読み直すと消えた：2026年12月11日の句）
    private func saveOne(_ record: CKRecord, in album: AlbumRef) async throws {
        let (saved, _) = try await database(for: album).modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        if case .failure(let error)? = saved[record.recordID] { throw error }
    }

    func removeReaction(_ reaction: AlbumReaction) async {
        guard let album = selected, allowWrite("反応を削除 \(reaction.kind.rawValue) \(reaction.text.prefix(20)) 写真=\(reaction.photo.prefix(8)) アルバム=\(album.zoneID.zoneName)") else { return }
        let backup = reactions[reaction.photo]
        let before = pendingWrites[reaction.id.recordName]
        reactions[reaction.photo]?.removeAll { $0.id == reaction.id }
        rememberPending(reaction.id.recordName, album: album, reaction: nil)
        do {
            _ = try await database(for: album).deleteRecord(withID: reaction.id)
        } catch let error as CKError where error.code == .unknownItem {
            // もう消えている
        } catch {
            DebugLog.add("⚠️ 反応の削除に失敗 \(reaction.id.recordName): \(error)")
            pendingWrites[reaction.id.recordName] = before
            reactions[reaction.photo] = backup
            status = "取り消せませんでした：" + Self.describe(error)
        }
    }

    /// 消せる反応か（自分のもの。自分のアルバムなら全部）
    func canDelete(_ reaction: AlbumReaction) -> Bool {
        selected?.isOwner == true || isMine(reaction.creator)
    }

    nonisolated private static func reaction(from record: CKRecord) -> AlbumReaction? {
        guard let photo = record["photo"] as? String,
              let kind = (record["kind"] as? String).flatMap(AlbumReaction.Kind.init(rawValue:)) else { return nil }
        return AlbumReaction(id: record.recordID, photo: photo, kind: kind,
                             text: record["text"] as? String ?? "",
                             creator: record.creatorUserRecordID?.recordName,
                             createdAt: record["createdAt"] as? Date ?? record.creationDate ?? .distantPast,
                             author: record["author"] as? String)
    }

    // MARK: - 落書き（上書きと、元に戻す）

    func isEdited(_ id: CKRecord.ID) -> Bool {
        photos.first { $0.id == id }?.edited ?? false
    }

    /// 落書きした画像で写真を上書きする。元の写真は original に取っておく（2 回目以降の落書きでは、最初の元の写真を残す）
    func applyDoodle(to photo: AlbumPhoto, image: UIImage) async -> Bool {
        DebugLog.add("書き込み: 落書きで写真を上書き \(photo.id.recordName.prefix(8)) [\(Self.appState)]")
        guard let album = selected, let jpeg = image.jpegData(compressionQuality: 0.9) else { return false }
        let db = database(for: album)
        let folder = FileManager.default.temporaryDirectory
        let imageURL = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        let thumbURL = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        let originalURL = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        defer {
            for url in [imageURL, thumbURL, originalURL] { try? FileManager.default.removeItem(at: url) }
        }
        do {
            let record = try await Self.retrying { try await db.record(for: photo.id) }
            try jpeg.write(to: imageURL)
            if let small = Self.thumbnailJPEG(image) { try small.write(to: thumbURL) }
            if (record["edited"] as? Int64 ?? 0) == 0 {
                // 元の写真は、iCloud が置いた場所のファイルをそのまま使わず、自分の一時ファイルに写してから送る
                guard let source = (record["image"] as? CKAsset)?.fileURL else {
                    status = "元の写真を読み込めませんでした"
                    return false
                }
                try FileManager.default.copyItem(at: source, to: originalURL)
                record["original"] = CKAsset(fileURL: originalURL)
            }
            record["image"] = CKAsset(fileURL: imageURL)
            record["thumbnail"] = CKAsset(fileURL: thumbURL)
            record["edited"] = 1 as Int64
            try await Self.retrying { () async throws -> Void in
                // 1 件ごとの失敗は結果の欄に入るので、取り出して投げる（見落とすと保存できたことになってしまう）
                let (saved, _) = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
                if case .failure(let error)? = saved[record.recordID] { throw error }
            }
            updateLocally(photo, full: image, edited: true)
            status = nil
            return true
        } catch {
            status = "落書きを保存できませんでした：" + Self.describe(error)
            return false
        }
    }

    /// 落書きを消して、元の写真に戻す
    func revertDoodle(_ photo: AlbumPhoto) async -> Bool {
        DebugLog.add("書き込み: 落書きを元に戻す \(photo.id.recordName.prefix(8)) [\(Self.appState)]")
        guard let album = selected else { return false }
        let db = database(for: album)
        let folder = FileManager.default.temporaryDirectory
        let thumbURL = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        defer {
            try? FileManager.default.removeItem(at: thumbURL)
            try? FileManager.default.removeItem(at: url)
        }
        do {
            let record = try await Self.retrying { try await db.record(for: photo.id) }
            guard let source = (record["original"] as? CKAsset)?.fileURL else {
                status = "元の写真が見つかりませんでした"
                return false
            }
            try FileManager.default.copyItem(at: source, to: url)
            guard let full = Self.downsample(url, maxPixel: 2400) else {
                status = "元の写真を読み込めませんでした"
                return false
            }
            if let small = Self.downsample(url, maxPixel: 800).flatMap(Self.thumbnailJPEG(_:)) {
                try small.write(to: thumbURL)
                record["thumbnail"] = CKAsset(fileURL: thumbURL)
            }
            record["image"] = CKAsset(fileURL: url)
            record["original"] = nil
            record["edited"] = nil
            try await Self.retrying { () async throws -> Void in
                // 1 件ごとの失敗は結果の欄に入るので、取り出して投げる（見落とすと保存できたことになってしまう）
                let (saved, _) = try await db.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
                if case .failure(let error)? = saved[record.recordID] { throw error }
            }
            updateLocally(photo, full: full, edited: false)
            status = nil
            return true
        } catch {
            status = "元に戻せませんでした：" + Self.describe(error)
            return false
        }
    }

    /// iCloud が一時的に使えないとき（混雑・つながらない）は、少し待って 2 回までやり直す
    private static func retrying<T>(_ work: () async throws -> T) async throws -> T {
        var attempt = 0
        while true {
            do {
                return try await work()
            } catch let error as CKError where attempt < 2 &&
                [.serviceUnavailable, .requestRateLimited, .zoneBusy, .networkFailure].contains(error.code) {
                attempt += 1
                let wait = error.retryAfterSeconds ?? Double(attempt) * 1.5
                try? await Task.sleep(for: .seconds(wait))
            }
        }
    }

    /// 上書き・元に戻したあと、画面と端末の控えをすぐ新しくする（次の差分の取り込みでも同じ内容が届く）
    private func updateLocally(_ photo: AlbumPhoto, full: UIImage, edited: Bool) {
        guard let album = selected else { return }
        let cache = AlbumCache(albumID: album.id)
        let name = photo.id.recordName
        let small = Self.thumbnailJPEG(full).flatMap(UIImage.init(data:))
        if let small {
            cache.store(small, at: cache.thumbnailURL(name), quality: 0.8)
            thumbMemory[album.id + "|" + name] = small
        }
        cache.store(full, at: cache.fullURL(name), quality: 0.9)
        fullCache[photo.id] = full
        var state = cache.load()
        if let entry = state.photos[name] {
            state.photos[name] = AlbumCache.Photo(name: entry.name, takenAt: entry.takenAt, mode: entry.mode,
                                                  creator: entry.creator, latitude: entry.latitude,
                                                  longitude: entry.longitude, edited: edited)
            cache.save(state)
        }
        if let index = photos.firstIndex(where: { $0.id == photo.id }) {
            photos[index].thumbnail = small ?? photos[index].thumbnail
            photos[index].edited = edited
        }
        if photos.first?.id == photo.id { covers[album.id] = small }
    }

    // MARK: - ほかのアルバムへ

    /// 写真を元の画質のまま、ほかのアルバムにも入れる
    func copy(_ photo: AlbumPhoto, to target: AlbumRef) async -> Bool {
        DebugLog.add("書き込み: 写真をほかのアルバムへ \(target.zoneID.zoneName) [\(Self.appState)]")
        guard let url = await fullFile(of: photo), let data = try? Data(contentsOf: url) else { return false }
        let type = CGImageSourceCreateWithData(data as CFData, nil)
            .flatMap { CGImageSourceGetType($0) as String? } ?? "public.jpeg"
        add(data: data, type: type, thumbnail: photo.thumbnail, mode: photo.mode,
            location: photo.location.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }, to: target)
        return true
    }

    // MARK: - 消す・保存する

    /// 写真を消す（消せないものは飛ばす）
    func delete(_ targets: [AlbumPhoto]) async {
        DebugLog.add("書き込み: 写真を \(targets.count) 枚削除 [\(Self.appState)]")
        guard let album = selected else { return }
        let ids = targets.filter { canDelete($0) }.map(\.id)
        guard !ids.isEmpty else { return }
        // 写真についた反応も消す（自分のアルバムなら全部、そうでなければ自分の分）
        let reactionIDs = ids.flatMap { id in
            (reactions[id.recordName] ?? []).filter { album.isOwner || isMine($0.creator) }.map(\.id)
        }
        do {
            let result = try await database(for: album).modifyRecords(saving: [], deleting: ids + reactionIDs)
            var deleted: Set<CKRecord.ID> = []
            for (id, outcome) in result.deleteResults {
                if case .success = outcome { deleted.insert(id) }
            }
            photos.removeAll { deleted.contains($0.id) }
            for id in ids where deleted.contains(id) { reactions[id.recordName] = nil }
            counts[album.id] = photos.count
            covers[album.id] = photos.first?.thumbnail
            status = deleted.isSuperset(of: ids) ? nil : "消せなかった写真があります"
        } catch {
            status = "消せませんでした：" + Self.describe(error)
        }
    }

    /// 写真を元の画質で写真アプリに保存する。保存できた枚数を返す
    func saveToLibrary(_ targets: [AlbumPhoto]) async -> Int {
        let allowed = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard allowed == .authorized || allowed == .limited else {
            status = "写真への保存が許可されていません（設定 → フィルムカメラ → 写真）"
            return 0
        }
        var saved = 0
        for photo in targets {
            guard let url = await fullFile(of: photo), let data = try? Data(contentsOf: url) else { continue }
            let ok = (try? await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, data: data, options: nil)
            }) != nil
            if ok { saved += 1 }
        }
        return saved
    }

    /// 写真アプリから選んだ写真をアルバムに入れる
    func importPhotos(_ files: [Data]) {
        for data in files {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { continue }
            let type = CGImageSourceGetType(source) as String? ?? "public.jpeg"
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 800,
            ]
            let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(UIImage.init(cgImage:))
            add(data: data, type: type, thumbnail: thumbnail, mode: "写真から",
                location: LocationProvider.location(inImage: data))
        }
    }

    // MARK: - 追加

    /// 撮った写真を自動で入れる設定なら、選んでいるアルバムに入れる
    func addIfAutomatic(data: Data, type: String, thumbnail: UIImage?, mode: String) {
        guard autoAdd else { return }
        add(data: data, type: type, thumbnail: thumbnail, mode: mode, location: LocationProvider.shared.recent)
    }

    /// 写真をアルバムに入れる（target を省くと、選んでいるアルバム）
    func add(data: Data, type: String, thumbnail: UIImage?, mode: String, location: CLLocation? = nil,
             to target: AlbumRef? = nil) {
        Task { await upload(data: data, type: type, thumbnail: thumbnail, mode: mode, location: location, to: target) }
    }

    /// 写真をアルバムに入れて、うまくいったかを返す（失敗したら呼んだ側で取っておいて、あとでやり直せる）
    @discardableResult
    // 写真の保存は upload の中で記録する
    func upload(data: Data, type: String, thumbnail: UIImage?, mode: String, location: CLLocation? = nil,
                to target: AlbumRef? = nil) async -> Bool {
        DebugLog.add("書き込み: 写真を保存 \(mode) [\(Self.appState)]")
        do {
            if albums.isEmpty { await refresh() }
            guard let album = target ?? selected else {
                status = status ?? "共有アルバムを準備できませんでした"
                return false
            }
            uploading += 1
            defer { uploading -= 1 }
            do {
                if album.isOwner { try await Self.ensureZone(album.zoneID) }
                let folder = FileManager.default.temporaryDirectory
                let ext = type == "public.heic" ? "heic" : "jpg"
                let imageURL = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext)
                try data.write(to: imageURL)
                defer { try? FileManager.default.removeItem(at: imageURL) }

                let record = CKRecord(recordType: Self.recordType,
                                      recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: album.zoneID))
                record["image"] = CKAsset(fileURL: imageURL)
                record["takenAt"] = Date() as NSDate
                record["mode"] = mode as NSString
                var thumbURL: URL?
                if let jpeg = thumbnail.flatMap(Self.thumbnailJPEG(_:)) {
                    let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
                    try jpeg.write(to: url)
                    record["thumbnail"] = CKAsset(fileURL: url)
                    thumbURL = url
                }
                defer { if let thumbURL { try? FileManager.default.removeItem(at: thumbURL) } }

                // 撮った場所。iCloud のスキーマに location がまだない（Deploy 前）ときは、場所なしで保存し直す
                record["location"] = location
                let saved: CKRecord
                if location != nil, let withPlace = try? await database(for: album).save(record) {
                    saved = withPlace
                } else {
                    record["location"] = nil
                    saved = try await database(for: album).save(record)
                }
                if album.id == selected?.id {
                    photos.insert(AlbumPhoto(id: saved.recordID, takenAt: Date(), mode: mode, thumbnail: thumbnail,
                                             creator: CKCurrentUserDefaultName,
                                             location: (saved["location"] as? CLLocation)?.coordinate), at: 0)
                }
                counts[album.id, default: 0] += 1
                if let thumbnail { covers[album.id] = thumbnail }
                status = nil
                return true
            } catch {
                status = "共有アルバムに追加できませんでした：" + Self.describe(error)
                return false
            }
        }
    }

    // MARK: - 共有

    /// 自分のアルバムの共有（招待のリンク）を用意する。なければ作る。
    /// LINE などにリンクだけ送れるよう「リンクを知っている人は誰でも参加して追加できる」にする
    /// （宛先を指定する方式だと、メールアドレスや電話番号を求められる）。題名はアルバムの名前にする
    nonisolated static func prepareShare(zoneID: CKRecordZone.ID, title: String) async throws -> CKShare {
        try await ensureZone(zoneID)
        let db = container.privateCloudDatabase
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        if let existing = try? await db.record(for: shareID) as? CKShare {
            let currentTitle = existing[CKShare.SystemFieldKey.title] as? String
            guard existing.publicPermission != .readWrite || currentTitle != title else { return existing }
            existing.publicPermission = .readWrite
            existing[CKShare.SystemFieldKey.title] = title as NSString
            return try await db.save(existing) as? CKShare ?? existing
        }
        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = title as NSString
        share.publicPermission = .readWrite
        return try await db.save(share) as? CKShare ?? share
    }

    /// 選んでいるアルバムの招待を用意する（うまくいかなければ理由を status に出す）
    func makeShare() async {
        guard let album = selected, album.isOwner else { return }
        isPreparingShare = true
        defer { isPreparingShare = false }
        do {
            let title = album.zoneID.zoneName == Self.ownZoneID.zoneName && album.title == "自分のアルバム"
                ? Self.defaultShareTitle : album.title
            share = try await Self.prepareShare(zoneID: album.zoneID, title: title)
            status = nil
        } catch {
            status = "招待を作れませんでした：" + Self.describe(error)
        }
    }

    // MARK: - アルバムを作る・消す

    /// 自分のアルバムの名前を変える（招待を作ってあれば、その題名も変える）
    func renameSelectedAlbum(to name: String) async {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let album = selected, album.isOwner, !title.isEmpty else { return }
        var titles = albumTitles
        titles[album.zoneID.zoneName] = title
        albumTitles = titles
        if share != nil {
            share = try? await Self.prepareShare(zoneID: album.zoneID, title: title)
        }
        await refresh()
    }

    /// 友だちのグループ用に、新しいアルバムを作って選ぶ
    func createAlbum(named name: String) async {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let zoneID = CKRecordZone.ID(zoneName: Self.albumZonePrefix + UUID().uuidString,
                                     ownerName: CKCurrentUserDefaultName)
        do {
            try await Self.ensureZone(zoneID)
            var titles = albumTitles
            titles[zoneID.zoneName] = title
            albumTitles = titles
            await refresh()
            if let album = albums.first(where: { $0.zoneID == zoneID }) { selectedID = album.id }
        } catch {
            status = "アルバムを作れませんでした：" + Self.describe(error)
        }
    }

    /// 選んでいるアルバムを消す（自分のアルバムなら写真ごと消え、招待した人も見られなくなる。
    /// 友だちのアルバムなら、そのアルバムから抜ける）。最初の「自分のアルバム」は消さない
    func removeSelectedAlbum() async {
        guard let album = selected, album.zoneID.zoneName != Self.ownZoneID.zoneName || !album.isOwner else { return }
        do {
            _ = try await database(for: album).deleteRecordZone(withID: album.zoneID)
            AlbumCache(albumID: album.id).clear()
            if album.isOwner {
                var titles = albumTitles
                titles[album.zoneID.zoneName] = nil
                albumTitles = titles
            }
            selectedID = nil
            await refresh()
        } catch {
            status = (album.isOwner ? "アルバムを消せませんでした：" : "アルバムから抜けられませんでした：")
                + Self.describe(error)
        }
    }

    /// ウィジェットをタップして開かれたとき（filmcamera://camera?mode=film、filmcamera://album）
    func open(_ url: URL) {
        guard url.scheme == "filmcamera" else { return }
        switch url.host {
        case "camera":
            let mode = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "mode" })?.value
            if let mode, let look = LookMode(rawValue: mode) {
                requestedMode = look.title
            } else {
                openCamera = true
            }
        default:
            showAlbum = true
        }
    }

    /// 友だちからの招待を受ける（招待のリンクを開いたとき）
    func accept(_ metadata: CKShare.Metadata) {
        showAlbum = true
        Task {
            do {
                let container = CKContainer(identifier: metadata.containerIdentifier)
                _ = try await container.accept(metadata)
                let zoneID = metadata.share.recordID.zoneID
                await refresh()
                if let album = albums.first(where: { $0.zoneID == zoneID }) {
                    selectedID = album.id
                }
            } catch {
                status = "招待を受けられませんでした：" + Self.describe(error)
            }
        }
    }

    // MARK: - 下ごしらえ

    nonisolated private static func ensureZone(_ zoneID: CKRecordZone.ID) async throws {
        let db = container.privateCloudDatabase
        // 本当に無いときだけ作る。読み取りが一時的に失敗しただけで作り直すと、ゾーンが変わったとして
        // 友だちと自分の端末にプッシュが飛ぶ（アプリを開いている間は、プッシュ → 読み直し → また作る、と回り続けた）
        do {
            _ = try await db.recordZone(for: zoneID)
            return
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .unknownItem {
            DebugLog.add("ゾーンを作る \(zoneID.zoneName)（無かった）")
            _ = try await db.save(CKRecordZone(zoneID: zoneID))
        } catch let error as CKError where error.code == .partialFailure
                    && error.partialErrorsByItemID?.values.contains(where: { ($0 as? CKError)?.code == .zoneNotFound }) == true {
            _ = try await db.save(CKRecordZone(zoneID: zoneID))
        }
    }

    /// アルバムの共有の題名と、作った人の名前（共有していなければどちらも nil）
    nonisolated private static func shareInfo(of zoneID: CKRecordZone.ID,
                                              in db: CKDatabase) async -> (title: String?, owner: String?) {
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        guard let share = try? await db.record(for: shareID) as? CKShare else { return (nil, nil) }
        var title = share[CKShare.SystemFieldKey.title] as? String
        if title == defaultShareTitle || title?.isEmpty == true { title = nil }
        let owner = share.owner.userIdentity.nameComponents
            .map { PersonNameComponentsFormatter().string(from: $0) }
            .flatMap { $0.isEmpty ? nil : $0 }
        return (title, owner)
    }

    nonisolated private static func photo(from record: CKRecord) -> AlbumPhoto {
        let thumbnail = (record["thumbnail"] as? CKAsset)?.fileURL.flatMap { downsample($0, maxPixel: 600) }
        return AlbumPhoto(id: record.recordID,
                          takenAt: record["takenAt"] as? Date ?? record.creationDate ?? .distantPast,
                          mode: record["mode"] as? String ?? "",
                          thumbnail: thumbnail,
                          creator: record.creatorUserRecordID?.recordName)
    }

    nonisolated private static func thumbnailJPEG(_ image: UIImage) -> Data? {
        let long = max(image.size.width, image.size.height)
        let scale = min(1, 800 / max(long, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let small = UIGraphicsImageRenderer(size: size).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return small.jpegData(compressionQuality: 0.8)
    }

    /// ウィジェットに渡す画像は長い辺 600px まで（撮ったばかりの写真は元の大きさのことがある）
    nonisolated private static func widgetSized(_ image: UIImage) -> UIImage {
        let longest = max(image.size.width, image.size.height) * image.scale
        guard longest > 600 else { return image }
        let ratio = 600 / longest * image.scale
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    nonisolated static func downsample(_ url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    // MARK: - シールのやりとり

    nonisolated static let stickerType = "AlbumSticker"

    /// シールをあげられる相手（全部の共有アルバムのメンバーから自分を除いたもの。同じ人は最初に見つけたアルバムで送る）
    struct StickerFriend: Identifiable {
        let id: String
        let name: String
        let album: AlbumRef
    }

    func stickerFriends() async -> [StickerFriend] {
        if myRecordName == nil { myRecordName = try? await Self.container.userRecordID().recordName }
        var found: [String: StickerFriend] = [:]
        for album in albums {
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: album.zoneID)
            guard let share = try? await database(for: album).record(for: shareID) as? CKShare else { continue }
            let names = Self.memberNames(of: share)
            for (member, _) in names where !isMine(member) && found[member] == nil {
                found[member] = StickerFriend(id: member, name: Self.bestName(member, members: names, authors: authorNames),
                                              album: album)
            }
        }
        return found.values.sorted { $0.name < $1.name }
    }

    /// シールのコピーを友だちにあげる（相手あてのレコードを、相手と共有しているアルバムに置く）
    func give(_ item: StickerItem, to friend: StickerFriend) async -> Bool {
        guard allowWrite("シールをあげる :\(item.name): → \(friend.name) アルバム=\(friend.album.zoneID.zoneName)") else { return false }
        let album = friend.album
        let record = CKRecord(recordType: Self.stickerType,
                              recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: album.zoneID))
        record["image"] = CKAsset(fileURL: StickerBook.shared.fileURL(item))
        record["to"] = friend.id as NSString
        record["name"] = item.name as NSString
        record["createdAt"] = Date() as NSDate
        let author = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty { record["author"] = author as NSString }
        do {
            let (saved, _) = try await database(for: album).modifyRecords(saving: [record], deleting: [],
                                                                          savePolicy: .allKeys)
            if case .failure(let error)? = saved[record.recordID] { throw error }
            return true
        } catch {
            status = "シールを送れませんでした：" + Self.describe(error)
            return false
        }
    }

    // MARK: - シール帳を共有アルバムのメンバーに見せる

    nonisolated static let bookStickerType = "BookSticker"
    private var lastPublish: Date?
    private static let publishedKey = "stickerBookPublished"

    /// 台紙に貼ったシールとページを、友だちと共有しているアルバムそれぞれに写す（変わった分だけ）
    func publishStickerBook() async {
        // 書き込みは 1 分に 1 回まで（共有アルバムに書くと、メンバー全員にプッシュが飛ぶ）
        if let last = lastPublish, Date().timeIntervalSince(last) < 60 { return }
        guard allowWrite("シール帳の写しを確かめる") else { return }
        lastPublish = Date()
        if myRecordName == nil { myRecordName = try? await Self.container.userRecordID().recordName }
        guard let me = myRecordName else { return }
        let book = StickerBook.shared
        let placed = book.items.filter { $0.placement != nil }
        var desired: [String: (hash: String, item: StickerItem?)] = [:]
        for item in placed {
            desired["booksticker-\(item.id)-\(me)"] = (hash: item.name + "|" + item.layoutString, item: item)
        }
        desired["bookinfo-\(me)"] = (hash: book.pagesString, item: nil)
        var published = UserDefaults.standard.dictionary(forKey: Self.publishedKey) as? [String: [String: String]] ?? [:]
        for album in albums {
            let db = database(for: album)
            let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: album.zoneID)
            // 共有していないアルバム（自分だけ）には写さない
            guard let share = try? await db.record(for: shareID), share is CKShare else { continue }
            let done = published[album.id] ?? [:]
            var saving: [CKRecord] = []
            for (name, entry) in desired where done[name] != entry.hash {
                let recordID = CKRecord.ID(recordName: name, zoneID: album.zoneID)
                if let item = entry.item {
                    let record = CKRecord(recordType: Self.bookStickerType, recordID: recordID)
                    record["image"] = CKAsset(fileURL: book.fileURL(item))
                    record["name"] = item.name as NSString
                    record["layout"] = item.layoutString as NSString
                    record["owner"] = me as NSString
                    saving.append(record)
                } else {
                    let record = CKRecord(recordType: StickerBook.infoType, recordID: recordID)
                    record["data"] = entry.hash as NSString
                    record["owner"] = me as NSString
                    saving.append(record)
                }
            }
            let deleting = done.keys.filter { desired[$0] == nil }.map { CKRecord.ID(recordName: $0, zoneID: album.zoneID) }
            guard !saving.isEmpty || !deleting.isEmpty else { continue }
            DebugLog.add("シール帳の写し: 保存 \(saving.count) 件・削除 \(deleting.count) 件 アルバム=\(album.zoneID.zoneName)")
            guard let response = try? await db.modifyRecords(saving: saving, deleting: deleting,
                                                              savePolicy: .allKeys, atomically: false) else { continue }
            var next = done
            for (id, result) in response.saveResults {
                if case .success = result, let entry = desired[id.recordName] { next[id.recordName] = entry.hash }
            }
            for (id, result) in response.deleteResults {
                if case .failure(let error) = result, (error as? CKError)?.code != .unknownItem { continue }
                next[id.recordName] = nil
            }
            published[album.id] = next
        }
        UserDefaults.standard.set(published, forKey: Self.publishedKey)
    }

    /// 友だちのシール帳（見るだけ）
    struct FriendBook {
        struct Piece: Identifiable {
            let id: String
            let name: String
            let image: UIImage
            let placement: StickerPlacement
        }
        var pages: [BookPage]
        var pieces: [Piece]
    }

    func friendBook(_ friend: StickerFriend) async -> FriendBook? {
        let db = database(for: friend.album)
        let query = CKQuery(recordType: Self.bookStickerType, predicate: NSPredicate(format: "owner == %@", friend.id))
        var pieces: [FriendBook.Piece] = []
        var cursor: CKQueryOperation.Cursor?
        do {
            let first = try await db.records(matching: query, inZoneWith: friend.album.zoneID, resultsLimit: 200)
            var results = first.matchResults
            cursor = first.queryCursor
            while let next = cursor {
                let more = try await db.records(continuingMatchFrom: next, resultsLimit: 200)
                results += more.matchResults
                cursor = more.queryCursor
            }
            for (id, result) in results {
                guard case .success(let record) = result,
                      let placement = StickerItem.placement(from: record["layout"] as? String),
                      let url = (record["image"] as? CKAsset)?.fileURL,
                      let image = UIImage(contentsOfFile: url.path) else { continue }
                pieces.append(FriendBook.Piece(id: id.recordName, name: record["name"] as? String ?? "sticker",
                                               image: image, placement: placement))
            }
        } catch let error as CKError where error.code == .unknownItem {
            // iCloud（本番）にシール帳の種類がまだ無い：CloudKit Console の「Deploy Schema Changes...」が済んでいない
            status = "まだ シール帳を 見られないよ（iCloud の じゅんび中）"
            return nil
        } catch {
            status = "シール帳を読めませんでした：" + Self.describe(error)
            return nil
        }
        let infoID = CKRecord.ID(recordName: "bookinfo-\(friend.id)", zoneID: friend.album.zoneID)
        let info = try? await db.record(for: infoID)
        var pages = StickerBook.pages(from: info?["data"] as? String) ?? [BookPage(style: .dots)]
        let last = pieces.map(\.placement.page).max() ?? 0
        while pages.count <= last { pages.append(BookPage(style: .dots)) }
        return FriendBook(pages: pages, pieces: pieces)
    }

    /// 全部のアルバムから、自分あてに届いたシールを受け取ってシール帳に入れる
    func receiveStickers() async {
        if myRecordName == nil { myRecordName = try? await Self.container.userRecordID().recordName }
        guard let me = myRecordName else { return }
        let book = StickerBook.shared
        let handled = Set(UserDefaults.standard.stringArray(forKey: Self.handledAsksKey) ?? [])
        var asks: [StickerAsk] = []
        for album in albums {
            let query = CKQuery(recordType: Self.stickerType, predicate: NSPredicate(format: "to == %@", me))
            // iCloud の設定（スキーマ）にまだシールが無いときなどは、そのアルバムを飛ばす
            guard let response = try? await database(for: album)
                .records(matching: query, inZoneWith: album.zoneID, resultsLimit: 100) else { continue }
            for (id, result) in response.matchResults {
                guard case .success(let record) = result else { continue }
                let fromID = record.creatorUserRecordID?.recordName ?? ""
                let from = (record["author"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? name(of: fromID)
                let label = record["name"] as? String ?? ""
                // 「ちょーだい」のリクエスト（画像なし、name が ask|シールの ID|シールの名前）
                if label.hasPrefix("ask|") {
                    let parts = label.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                    guard parts.count >= 3, !handled.contains(id.recordName) else { continue }
                    asks.append(StickerAsk(id: id.recordName, itemID: parts[1], stickerName: parts[2],
                                           fromName: from, fromID: fromID, album: album))
                    continue
                }
                guard !book.hasReceived(id.recordName),
                      let url = (record["image"] as? CKAsset)?.fileURL,
                      let image = UIImage(contentsOfFile: url.path) else { continue }
                book.receive(image, name: label, from: from, record: id.recordName)
            }
        }
        stickerAsks = asks
    }

    // MARK: - シールの「ちょーだい」

    /// 友だちから届いた「ちょーだい」
    struct StickerAsk: Identifiable {
        let id: String
        let itemID: String
        let stickerName: String
        let fromName: String
        let fromID: String
        let album: AlbumRef
    }

    @Published private(set) var stickerAsks: [StickerAsk] = []
    private static let handledAsksKey = "stickerAsksHandled"

    /// 友だちのシール帳のシールに「ちょーだい」を送る（相手と共有しているアルバムに、相手あての AlbumSticker を置く。画像なし）
    func askSticker(recordName: String, name stickerName: String, from friend: StickerFriend) async -> Bool {
        guard allowWrite("シールをちょーだい :\(stickerName): → \(friend.name)") else { return false }
        // 友だちのシール帳の写しのレコード名は booksticker-シールの ID-持ち主
        var itemID = recordName
        if itemID.hasPrefix("booksticker-") { itemID.removeFirst("booksticker-".count) }
        if itemID.hasSuffix("-" + friend.id) { itemID.removeLast(friend.id.count + 1) }
        let record = CKRecord(recordType: Self.stickerType,
                              recordID: CKRecord.ID(recordName: UUID().uuidString, zoneID: friend.album.zoneID))
        record["to"] = friend.id as NSString
        record["name"] = "ask|\(itemID)|\(stickerName)" as NSString
        record["createdAt"] = Date() as NSDate
        let author = nickname.trimmingCharacters(in: .whitespacesAndNewlines)
        if !author.isEmpty { record["author"] = author as NSString }
        do {
            try await saveOne(record, in: friend.album)
            return true
        } catch {
            status = "ちょーだいを送れませんでした：" + Self.describe(error)
            return false
        }
    }

    /// 届いた「ちょーだい」に答える（あげるならコピーを送る）
    func answer(_ ask: StickerAsk, give: Bool) async -> Bool {
        if give {
            guard let item = StickerBook.shared.items.first(where: { $0.id == ask.itemID }) else { return false }
            let friend = StickerFriend(id: ask.fromID, name: ask.fromName, album: ask.album)
            guard await self.give(item, to: friend) else { return false }
        }
        var handled = UserDefaults.standard.stringArray(forKey: Self.handledAsksKey) ?? []
        handled.append(ask.id)
        UserDefaults.standard.set(Array(handled.suffix(500)), forKey: Self.handledAsksKey)
        stickerAsks.removeAll { $0.id == ask.id }
        return true
    }

    /// 処理が取り消されただけか（LINE などから戻ったとき、前の読み込みが取り消されて「コード 20」と出ていた）
    nonisolated private static func isCancellation(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        guard let ck = error as? CKError else { return false }
        if ck.code == .operationCancelled { return true }
        if ck.code == .partialFailure, let inner = ck.partialErrorsByItemID?.values.first { return isCancellation(inner) }
        return false
    }

    nonisolated private static func describe(_ error: Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        // まとめて送ったうちの一部が失敗したときは、中身のエラーで説明する
        if ck.code == .partialFailure, let inner = ck.partialErrorsByItemID?.values.first {
            return describe(inner)
        }
        switch ck.code {
        case .notAuthenticated: return "iCloud にサインインしてください"
        case .networkUnavailable, .networkFailure: return "ネットにつながっていません"
        case .quotaExceeded: return "iCloud の空き容量が足りません"
        case .permissionFailure: return "このアルバムに追加する権限がありません"
        case .badContainer, .missingEntitlement: return "iCloud の設定が済んでいません（Apple Developer で iCloud コンテナの設定が必要）"
        case .serverRejectedRequest, .invalidArguments:
            return "iCloud の準備が済んでいません（CloudKit Console でスキーマの読み込みと公開が必要・コード \(ck.code.rawValue)）"
        default: return "\(ck.localizedDescription)（コード \(ck.code.rawValue)）"
        }
    }
}
