import CloudKit
import CoreImage
import SwiftUI
import UIKit
import Vision

/// 台紙に貼った位置（ページの幅・高さに対する 0〜1 の位置、大きさ、向き、重なりの順）
struct StickerPlacement: Codable, Hashable {
    var page: Int
    var x: Double
    var y: Double
    var scale: Double = 1
    /// 度
    var angle: Double = 0
    var z: Double = 0
}

/// シール帳の 1 枚
struct StickerItem: Codable, Identifiable, Hashable {
    let id: String
    let createdAt: Date
    /// Discord の絵文字のような名前（:name: の中身）
    var name: String
    /// 友だちからもらったシールなら、くれた人の名前
    var from: String?
    /// もらったばかりで、まだシール帳で見ていない
    var isNew = false
    /// iCloud に保存済みか
    var uploaded = false
    /// 台紙に貼った位置（nil ならシールいれの中）
    var placement: StickerPlacement?

    init(id: String = UUID().uuidString, createdAt: Date = Date(), name: String, from: String? = nil,
         isNew: Bool = false, uploaded: Bool = false, placement: StickerPlacement? = nil) {
        self.id = id
        self.createdAt = createdAt
        self.name = name
        self.from = from
        self.isNew = isNew
        self.uploaded = uploaded
        self.placement = placement
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "sticker"
        from = try c.decodeIfPresent(String.self, forKey: .from)
        isNew = try c.decodeIfPresent(Bool.self, forKey: .isNew) ?? false
        uploaded = try c.decodeIfPresent(Bool.self, forKey: .uploaded) ?? false
        placement = try c.decodeIfPresent(StickerPlacement.self, forKey: .placement)
    }

    /// iCloud に置く、貼った位置の文字列（貼っていなければ空）
    var layoutString: String {
        // キーの並び順を固定する（並びが変わると、同じ位置でも「変わった」とみなして書き直してしまう）
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let placement, let data = try? encoder.encode(placement) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func placement(from layout: String?) -> StickerPlacement? {
        guard let layout, !layout.isEmpty else { return nil }
        return try? JSONDecoder().decode(StickerPlacement.self, from: Data(layout.utf8))
    }
}

/// 台紙の柄
enum PageStyle: String, Codable, CaseIterable, Hashable {
    case dots, gingham, hearts, grid, lemon

    var title: String {
        switch self {
        case .dots: return "みずたま"
        case .gingham: return "ギンガム"
        case .hearts: return "ハート"
        case .grid: return "ほうがん"
        case .lemon: return "レモン"
        }
    }
}

/// シール帳の 1 ページ（柄と、右のタブに出す見出し）
struct BookPage: Codable, Hashable {
    var style: PageStyle
    var title: String = ""
}

/// シール帳：一人ひとり専用（アルバムの写真とは別）。台紙のページに好きな位置・向きで貼る。
/// 端末の中に PNG と index.json・book.json で持ち、自分の iCloud（非公開のデータベースの「Stickers」ゾーン）にも保存して、
/// 機種を変えても残る。貼ったシールとページは共有アルバムにも写して、アルバムのメンバーが見られる（`AlbumStore.publishStickerBook`）
@MainActor
final class StickerBook: ObservableObject {
    static let shared = StickerBook()

    @Published private(set) var items: [StickerItem] = []
    @Published private(set) var pages: [BookPage] = [BookPage(style: .dots)]
    @Published private(set) var isSyncing = false
    private var images: [String: UIImage] = [:]
    private var pagesUploaded = true
    private let folder: URL
    private static let importedKey = "stickerImportedRecords"
    private static let deletedKey = "stickerPendingDeletes"
    private static let tokenKey = "stickerZoneToken"
    nonisolated static let recordType = "Sticker"
    nonisolated static let infoType = "StickerBookInfo"
    nonisolated static let zoneID = CKRecordZone.ID(zoneName: "Stickers", ownerName: CKCurrentUserDefaultName)
    private static let infoName = "book-info"

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("Stickers", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([StickerItem].self, from: data) {
            items = saved
        }
        if let data = try? Data(contentsOf: pagesURL),
           let saved = try? JSONDecoder().decode(SavedPages.self, from: data), !saved.pages.isEmpty {
            pages = saved.pages
            pagesUploaded = saved.uploaded
        }
    }

    private struct SavedPages: Codable {
        var pages: [BookPage]
        var uploaded: Bool
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }
    private var pagesURL: URL { folder.appendingPathComponent("book.json") }

    /// まだ見ていない、もらったシールの数（シール帳のボタンのランプに使う）
    var unseen: Int { items.filter(\.isNew).count }

    /// まだ貼っていないシール（シールいれ）
    var loose: [StickerItem] { items.filter { $0.placement == nil } }

    /// あるページに貼ったシール（下から順）
    func placed(on page: Int) -> [StickerItem] {
        items.filter { $0.placement?.page == page }.sorted { ($0.placement?.z ?? 0) < ($1.placement?.z ?? 0) }
    }

    /// ページの中身を iCloud・共有アルバムに置く文字列
    var pagesString: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(pages) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func pages(from string: String?) -> [BookPage]? {
        guard let string, let pages = try? JSONDecoder().decode([BookPage].self, from: Data(string.utf8)),
              !pages.isEmpty else { return nil }
        return pages
    }

    func fileURL(_ item: StickerItem) -> URL { folder.appendingPathComponent(item.id + ".png") }

    func image(_ item: StickerItem) -> UIImage? {
        if let image = images[item.id] { return image }
        guard let image = UIImage(contentsOfFile: fileURL(item).path) else { return nil }
        images[item.id] = image
        return image
    }

    /// 名前を決める（空なら sticker、同じ名前があれば 2, 3… を付ける。Discord の絵文字と同じく英数字と _ にそろえる）
    func uniqueName(_ wanted: String, except id: String? = nil) -> String {
        var base = wanted.lowercased().map { ($0.isLetter || $0.isNumber || $0 == "_") ? String($0) : "_" }.joined()
        base = String(base.prefix(24))
        if base.isEmpty || base.allSatisfy({ $0 == "_" }) { base = "sticker" }
        let taken = Set(items.filter { $0.id != id }.map(\.name))
        guard taken.contains(base) else { return base }
        var number = 2
        while taken.contains("\(base)\(number)") { number += 1 }
        return "\(base)\(number)"
    }

    /// シールを入れる（シールいれの先頭に）。iCloud への保存は後ろで
    @discardableResult
    func add(_ image: UIImage, name: String = "", from: String? = nil, isNew: Bool = false) -> StickerItem? {
        let item = StickerItem(name: uniqueName(name), from: from, isNew: isNew)
        guard let data = image.pngData(), (try? data.write(to: fileURL(item))) != nil else { return nil }
        images[item.id] = image
        items.insert(item, at: 0)
        save()
        // iCloud には、シール帳を閉じたとき・アプリを開いたときにまとめて送る（1 回ごとに送ると、友だちや自分の別の端末に通知のもとが何度も飛ぶ）
        return item
    }

    func rename(_ item: StickerItem, to name: String) {
        let newName = uniqueName(name, except: item.id)
        update(item.id) { $0.name = newName }
    }

    func remove(_ item: StickerItem) {
        try? FileManager.default.removeItem(at: fileURL(item))
        images[item.id] = nil
        items.removeAll { $0.id == item.id }
        save()
        var pending = UserDefaults.standard.stringArray(forKey: Self.deletedKey) ?? []
        pending.append(item.id)
        UserDefaults.standard.set(pending, forKey: Self.deletedKey)
        // iCloud には、シール帳を閉じたとき・アプリを開いたときにまとめて送る（1 回ごとに送ると、友だちや自分の別の端末に通知のもとが何度も飛ぶ）
    }

    func markAllSeen() {
        guard items.contains(where: \.isNew) else { return }
        for index in items.indices { items[index].isNew = false }
        save()
    }

    // MARK: 貼る・動かす・はがす

    /// ページに貼る（x, y は 0〜1。向きは少しだけばらつかせる）
    func stick(_ item: StickerItem, page: Int, x: Double, y: Double) {
        let top = (items.compactMap { $0.placement?.page == page ? $0.placement?.z : nil }.max() ?? 0) + 1
        let placement = StickerPlacement(page: page, x: min(max(x, 0.05), 0.95), y: min(max(y, 0.05), 0.95),
                                         scale: 1, angle: Double.random(in: -12...12), z: top)
        update(item.id) {
            $0.placement = placement
            $0.isNew = false
        }
    }

    /// 動かし終わった・大きさを変え終わったときに保存する（指を動かしている間は画面の中だけで動かす）。
    /// 重なりの上下は変えない（「かさなり」で下に送ったシールが、動かしただけで上に戻らないように）
    func move(_ item: StickerItem, x: Double, y: Double, scale: Double, angle: Double) {
        let page = item.placement?.page ?? 0
        let z = items.first(where: { $0.id == item.id })?.placement?.z ?? item.placement?.z ?? 0
        update(item.id) {
            $0.placement = StickerPlacement(page: page, x: min(max(x, 0), 1), y: min(max(y, 0), 1),
                                            scale: min(max(scale, 0.3), 3), angle: angle, z: z)
        }
    }

    // MARK: 重なりの上下

    enum Layer { case front, forward, backward, back }

    /// 同じページで、このシールが下から何番目か（0 始まり）と、ページのシールの数
    func layerPosition(of item: StickerItem) -> (index: Int, count: Int)? {
        guard let page = item.placement?.page else { return nil }
        let stack = placed(on: page)
        guard let index = stack.firstIndex(where: { $0.id == item.id }) else { return nil }
        return (index, stack.count)
    }

    /// いちばん上へ・ひとつ上へ・ひとつ下へ・いちばん下へ。変えるのはこのシールの z だけ（ほかのシールは送り直さない）
    func reorder(_ item: StickerItem, _ layer: Layer) {
        guard let page = item.placement?.page else { return }
        let stack = placed(on: page)
        guard let index = stack.firstIndex(where: { $0.id == item.id }) else { return }
        let zs = stack.map { $0.placement?.z ?? 0 }
        let others = zs.enumerated().filter { $0.offset != index }.map(\.element)
        let newZ: Double
        switch layer {
        case .front:
            guard index < stack.count - 1 else { return }
            newZ = (others.max() ?? 0) + 1
        case .back:
            guard index > 0 else { return }
            newZ = (others.min() ?? 0) - 1
        case .forward:
            guard index < stack.count - 1 else { return }
            // ひとつ上のシールと、そのさらに上のシールの間に入れる
            newZ = index + 2 < stack.count ? (zs[index + 1] + zs[index + 2]) / 2 : zs[index + 1] + 1
        case .backward:
            guard index > 0 else { return }
            newZ = index - 2 >= 0 ? (zs[index - 1] + zs[index - 2]) / 2 : zs[index - 1] - 1
        }
        update(item.id) { $0.placement?.z = newZ }
    }

    /// はがして、シールいれに戻す
    func peel(_ item: StickerItem) {
        update(item.id) { $0.placement = nil }
    }

    private func update(_ id: String, _ change: (inout StickerItem) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
        items[index].uploaded = false
        save()
        // iCloud には、シール帳を閉じたとき・アプリを開いたときにまとめて送る（1 回ごとに送ると、友だちや自分の別の端末に通知のもとが何度も飛ぶ）
    }

    // MARK: ページ

    func addPage() {
        let styles = PageStyle.allCases
        pages.append(BookPage(style: styles[pages.count % styles.count]))
        pagesChanged()
    }

    func setStyle(_ style: PageStyle, page: Int) {
        guard pages.indices.contains(page) else { return }
        pages[page].style = style
        pagesChanged()
    }

    func setTitle(_ title: String, page: Int) {
        guard pages.indices.contains(page) else { return }
        pages[page].title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(8))
        pagesChanged()
    }

    /// ページを消す（貼ってあったシールはシールいれに戻し、後ろのページを 1 つずつ前へ）
    func removePage(_ page: Int) {
        guard pages.count > 1, pages.indices.contains(page) else { return }
        for index in items.indices {
            guard let current = items[index].placement?.page else { continue }
            if current == page {
                items[index].placement = nil
                items[index].uploaded = false
            } else if current > page {
                items[index].placement?.page = current - 1
                items[index].uploaded = false
            }
        }
        pages.remove(at: page)
        pagesChanged()
    }

    private func pagesChanged() {
        pagesUploaded = false
        save()
        // iCloud には、シール帳を閉じたとき・アプリを開いたときにまとめて送る（1 回ごとに送ると、友だちや自分の別の端末に通知のもとが何度も飛ぶ）
    }

    // MARK: もらったシール

    func hasReceived(_ recordName: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: Self.importedKey) ?? []).contains(recordName)
    }

    func receive(_ image: UIImage, name: String, from: String, record recordName: String) {
        var done = UserDefaults.standard.stringArray(forKey: Self.importedKey) ?? []
        guard !done.contains(recordName) else { return }
        guard add(image, name: name, from: from, isNew: true) != nil else { return }
        done.append(recordName)
        UserDefaults.standard.set(Array(done.suffix(500)), forKey: Self.importedKey)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: indexURL, options: .atomic) }
        if let data = try? JSONEncoder().encode(SavedPages(pages: pages, uploaded: pagesUploaded)) {
            try? data.write(to: pagesURL, options: .atomic)
        }
    }

    // MARK: iCloud（自分専用）

    private var db: CKDatabase { AlbumStore.container.privateCloudDatabase }
    private var uploading = false

    /// 端末と iCloud のシール帳をそろえる（まだ送っていない分を送り、ほかの端末で増えた・消えた分を受け取る）
    func sync() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        guard (try? await AlbumStore.container.accountStatus()) == .available else { return }
        // ゾーンは本当に無いときだけ作る（作り直すたびにプッシュが飛ぶ）
        do {
            _ = try await db.recordZone(for: Self.zoneID)
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .unknownItem {
            DebugLog.add("シール帳のゾーンを作る（無かった）")
            guard (try? await db.save(CKRecordZone(zoneID: Self.zoneID))) != nil else { return }
        } catch {
            return
        }
        await upload()
        await download()
    }

    /// まだ iCloud に無いシール・動かしたシール・ページと、消したシールを送る
    private func upload() async {
        guard !uploading else { return }
        uploading = true
        defer { uploading = false }
        let pendingDeletes = (UserDefaults.standard.stringArray(forKey: Self.deletedKey) ?? [])
            .map { CKRecord.ID(recordName: $0, zoneID: Self.zoneID) }
        let sending = items.filter { !$0.uploaded }
        var records: [CKRecord] = sending.map { item in
            let record = CKRecord(recordType: Self.recordType,
                                  recordID: CKRecord.ID(recordName: item.id, zoneID: Self.zoneID))
            record["image"] = CKAsset(fileURL: fileURL(item))
            record["name"] = item.name as NSString
            record["createdAt"] = item.createdAt as NSDate
            record["layout"] = item.layoutString as NSString
            if let from = item.from { record["giver"] = from as NSString }
            return record
        }
        let sendingPages = !pagesUploaded
        if sendingPages {
            let info = CKRecord(recordType: Self.infoType,
                                recordID: CKRecord.ID(recordName: Self.infoName, zoneID: Self.zoneID))
            info["data"] = pagesString as NSString
            records.append(info)
        }
        guard !records.isEmpty || !pendingDeletes.isEmpty else { return }
        DebugLog.add("シール帳を自分の iCloud へ: 保存 \(records.count) 件・削除 \(pendingDeletes.count) 件")
        guard let response = try? await db.modifyRecords(saving: records, deleting: pendingDeletes,
                                                          savePolicy: .allKeys, atomically: false)
        else { return }
        for (id, result) in response.saveResults {
            guard case .success = result else { continue }
            if id.recordName == Self.infoName {
                pagesUploaded = true
            } else if let index = items.firstIndex(where: { $0.id == id.recordName }),
                      let sent = sending.first(where: { $0.id == id.recordName }),
                      items[index].name == sent.name, items[index].placement == sent.placement {
                // 送っている間にまた動かしていなければ、送れたことにする
                items[index].uploaded = true
            }
        }
        let gone = Set(response.deleteResults.compactMap { id, result -> String? in
            if case .failure(let error) = result, (error as? CKError)?.code != .unknownItem { return nil }
            return id.recordName
        })
        let left = (UserDefaults.standard.stringArray(forKey: Self.deletedKey) ?? []).filter { !gone.contains($0) }
        UserDefaults.standard.set(left, forKey: Self.deletedKey)
        save()
    }

    /// ほかの端末で足した・動かした・消したシールと、ページを受け取る
    private func download() async {
        var token = UserDefaults.standard.data(forKey: Self.tokenKey)
            .flatMap { try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: $0) }
        var more = true
        while more {
            guard let changes = try? await db.recordZoneChanges(inZoneWith: Self.zoneID, since: token) else { return }
            for (id, result) in changes.modificationResultsByID {
                guard case .success(let modification) = result else { continue }
                let record = modification.record
                if record.recordType == Self.infoType {
                    if pagesUploaded, let saved = Self.pages(from: record["data"] as? String) { pages = saved }
                    continue
                }
                if let index = items.firstIndex(where: { $0.id == id.recordName }) {
                    // まだ送っていない手元の変更は、上書きしない
                    guard items[index].uploaded else { continue }
                    if let name = record["name"] as? String { items[index].name = name }
                    items[index].placement = StickerItem.placement(from: record["layout"] as? String)
                    continue
                }
                guard let url = (record["image"] as? CKAsset)?.fileURL,
                      let data = try? Data(contentsOf: url) else { continue }
                let item = StickerItem(id: id.recordName,
                                       createdAt: record["createdAt"] as? Date ?? record.creationDate ?? Date(),
                                       name: record["name"] as? String ?? "sticker",
                                       from: record["giver"] as? String, uploaded: true,
                                       placement: StickerItem.placement(from: record["layout"] as? String))
                guard (try? data.write(to: fileURL(item))) != nil else { continue }
                items.append(item)
            }
            for deletion in changes.deletions {
                let name = deletion.recordID.recordName
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(name + ".png"))
                images[name] = nil
                items.removeAll { $0.id == name }
            }
            token = changes.changeToken
            more = changes.moreComing
        }
        items.sort { $0.createdAt > $1.createdAt }
        // ページより後ろに貼ってあるシールがあれば、ページを足す
        let lastPage = items.compactMap { $0.placement?.page }.max() ?? 0
        while pages.count <= lastPage { pages.append(BookPage(style: .dots)) }
        if let token, let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) {
            UserDefaults.standard.set(data, forKey: Self.tokenKey)
        }
        save()
    }
}

// MARK: - シールを作る

/// 切り抜いたあとの白いふち
enum StickerEdge: CaseIterable, Hashable {
    case none, thin, thick

    var title: String {
        switch self {
        case .none: return "なし"
        case .thin: return "細い"
        case .thick: return "太い"
        }
    }

    /// 長い辺に対するふちの太さ
    var ratio: CGFloat {
        switch self {
        case .none: return 0
        case .thin: return 0.025
        case .thick: return 0.05
        }
    }
}

/// 切り抜く形
enum StickerShape: CaseIterable, Hashable {
    case circle, rounded, heart, star

    var title: String {
        switch self {
        case .circle: return "丸"
        case .rounded: return "四角"
        case .heart: return "ハート"
        case .star: return "星"
        }
    }

    var systemImage: String {
        switch self {
        case .circle: return "circle"
        case .rounded: return "square"
        case .heart: return "heart"
        case .star: return "star"
        }
    }

    /// rect に収まる形の線
    func path(in rect: CGRect) -> CGPath {
        switch self {
        case .circle:
            return CGPath(ellipseIn: rect, transform: nil)
        case .rounded:
            let r = min(rect.width, rect.height) * 0.18
            return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
        case .heart:
            let p = CGMutablePath()
            let w = rect.width, h = rect.height, x = rect.minX, y = rect.minY
            p.move(to: CGPoint(x: x + w * 0.5, y: y + h * 0.95))
            p.addCurve(to: CGPoint(x: x, y: y + h * 0.32),
                       control1: CGPoint(x: x + w * 0.18, y: y + h * 0.72), control2: CGPoint(x: x, y: y + h * 0.55))
            p.addCurve(to: CGPoint(x: x + w * 0.5, y: y + h * 0.2),
                       control1: CGPoint(x: x, y: y + h * 0.02), control2: CGPoint(x: x + w * 0.4, y: y - h * 0.02))
            p.addCurve(to: CGPoint(x: x + w, y: y + h * 0.32),
                       control1: CGPoint(x: x + w * 0.6, y: y - h * 0.02), control2: CGPoint(x: x + w, y: y + h * 0.02))
            p.addCurve(to: CGPoint(x: x + w * 0.5, y: y + h * 0.95),
                       control1: CGPoint(x: x + w, y: y + h * 0.55), control2: CGPoint(x: x + w * 0.82, y: y + h * 0.72))
            p.closeSubpath()
            return p
        case .star:
            let p = CGMutablePath()
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let outer = min(rect.width, rect.height) / 2, inner = outer * 0.48
            for i in 0..<10 {
                let radius = i.isMultiple(of: 2) ? outer : inner
                let angle = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5
                let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                if i == 0 { p.move(to: point) } else { p.addLine(to: point) }
            }
            p.closeSubpath()
            return p
        }
    }
}

/// 写真からシールを作る道具（iOS 17 の被写体の切り抜き、指でなぞった形、決まった形、白いふち）
enum StickerMaker {
    enum Failure: LocalizedError {
        case noSubject
        var errorDescription: String? { "写っている人や物を見つけられませんでした" }
    }

    /// 被写体の切り抜きの下ごしらえ（どの被写体を使うか選べるように、結果を取っておく）
    final class Subjects: @unchecked Sendable {
        let observation: VNInstanceMaskObservation
        let handler: VNImageRequestHandler
        let size: CGSize

        init(observation: VNInstanceMaskObservation, handler: VNImageRequestHandler, size: CGSize) {
            self.observation = observation
            self.handler = handler
            self.size = size
        }

        var all: IndexSet { observation.allInstances }

        /// 画像の中の点（左上が 0）にある被写体の番号（なければ nil）
        func instance(at point: CGPoint) -> Int? {
            let mask = observation.instanceMask
            CVPixelBufferLockBaseAddress(mask, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
            let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
            let x = Int(point.x / size.width * CGFloat(width)), y = Int(point.y / size.height * CGFloat(height))
            guard (0..<width).contains(x), (0..<height).contains(y),
                  let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
            let row = CVPixelBufferGetBytesPerRow(mask)
            let value = Int(base.load(fromByteOffset: y * row + x, as: UInt8.self))
            return value == 0 ? nil : value
        }

        /// 選んだ被写体だけを切り抜く（透明の背景、被写体の大きさに詰める）
        func cut(_ instances: IndexSet) throws -> CIImage {
            let buffer = try observation.generateMaskedImage(ofInstances: instances, from: handler,
                                                             croppedToInstancesExtent: true)
            return CIImage(cvPixelBuffer: buffer)
        }
    }

    /// 向きを上にそろえ、長い辺を maxPixel 以下に縮める（透明はそのまま）
    nonisolated static func upright(_ image: UIImage, maxPixel: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        let ratio = min(1, maxPixel / max(longest, 1))
        let size = CGSize(width: (image.size.width * ratio).rounded(), height: (image.size.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// 被写体を探す（見つからなければ Failure.noSubject）
    nonisolated static func subjects(in image: UIImage) async throws -> Subjects {
        try await Task.detached(priority: .userInitiated) {
            guard let cgImage = image.cgImage else { throw Failure.noSubject }
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
            try handler.perform([request])
            guard let result = request.results?.first, !result.allInstances.isEmpty else { throw Failure.noSubject }
            return Subjects(observation: result, handler: handler, size: image.size)
        }.value
    }

    /// 線（画像の中の座標、左上が 0）で切り抜く。線の外は透明、線の範囲に詰める
    nonisolated static func cut(_ image: UIImage, along path: CGPath) -> CIImage? {
        let bounds = path.boundingBoxOfPath.intersection(CGRect(origin: .zero, size: image.size)).integral
        guard bounds.width > 4, bounds.height > 4 else { return nil }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        let clipped = UIGraphicsImageRenderer(size: bounds.size, format: format).image { context in
            let cg = context.cgContext
            cg.translateBy(x: -bounds.minX, y: -bounds.minY)
            cg.addPath(path)
            cg.clip()
            image.draw(at: .zero)
        }
        return clipped.cgImage.map { CIImage(cgImage: $0) }
    }

    /// 切り抜いたものに白いふちを付けて、シールの画像にする
    nonisolated static func finish(_ subject: CIImage, edge: StickerEdge) -> UIImage? {
        let extent = subject.extent
        guard extent.width > 4, extent.height > 4 else { return nil }
        var sticker = subject
        if edge != .none {
            let width = max(extent.width, extent.height) * edge.ratio
            let zero = CIVector(x: 0, y: 0, z: 0, w: 0)
            let white = subject.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": zero, "inputGVector": zero, "inputBVector": zero,
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0),
            ])
            let border = white
                .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: width])
                .cropped(to: extent.insetBy(dx: -width * 1.5, dy: -width * 1.5))
            sticker = subject.composited(over: border)
        }
        guard let output = CIContext().createCGImage(sticker, from: sticker.extent) else { return nil }
        return upright(UIImage(cgImage: output), maxPixel: 800)
    }

    /// まとめて作るとき：いちばん大きく写っているものを自動で切り抜き、細い白ふちを付ける（見つからなければ nil）
    nonisolated static func autoSticker(from image: UIImage) async -> UIImage? {
        let source = upright(image, maxPixel: 1400)
        guard let found = try? await subjects(in: source) else { return nil }
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard let piece = try? found.cut(found.all) else { return nil }
            return finish(piece, edge: .thin)
        }.value
    }
}

// MARK: - 配合（2 枚のシールから子どもを作る）

/// 2 枚のシールから子どものシールを作る。親 1 の形に、親 2 の柄が混ざり、色が少し変わる。
/// 名前は親 1 の前半と親 2 の後半をつなぐ（ゲームの「配合」のしくみだけをまねる。名前や絵はまねない）
enum StickerBreeder {
    nonisolated static func breed(_ first: UIImage, _ second: UIImage) async -> UIImage? {
        await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let a = StickerMaker.upright(first, maxPixel: 600)
            let b = StickerMaker.upright(second, maxPixel: 600)
            guard let aCG = a.cgImage, let bCG = b.cgImage else { return nil }
            let shape = CIImage(cgImage: aCG)
            let pattern = CIImage(cgImage: bCG)
            let extent = shape.extent
            // 親 2 を、親 1 の大きさいっぱいに広げる
            let scale = max(extent.width / max(pattern.extent.width, 1), extent.height / max(pattern.extent.height, 1))
            let fitted = pattern.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            let fill = fitted
                .transformed(by: CGAffineTransform(translationX: extent.midX - fitted.extent.midX,
                                                   y: extent.midY - fitted.extent.midY))
                .cropped(to: extent)
            // 親 1 の形で切り抜いて、半分くらいの濃さで重ねる
            let masked = fill.applyingFilter("CIBlendWithAlphaMask", parameters: [
                kCIInputBackgroundImageKey: CIImage.empty().cropped(to: extent),
                kCIInputMaskImageKey: shape,
            ])
            let faded = masked.applyingFilter("CIColorMatrix", parameters: [
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: CGFloat.random(in: 0.45...0.65)),
            ])
            // 色が少し変わる（突然変異）
            let child = faded.composited(over: shape)
                .applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: Double.random(in: -0.8...0.8)])
                .cropped(to: extent)
            guard let output = CIContext().createCGImage(child, from: extent) else { return nil }
            return UIImage(cgImage: output)
        }.value
    }

    /// 子どもの名前（親 1 の前半＋親 2 の後半）
    static func childName(_ first: String, _ second: String) -> String {
        let a = Array(first), b = Array(second)
        let head = String(a.prefix(max(1, (a.count + 1) / 2)))
        let tail = String(b.suffix(max(1, b.count / 2)))
        return head + tail
    }
}
