import CloudKit
import Foundation
import UserNotifications

/// 共有アルバムの新しい動き（友だちのコメント・写真・いいね）を iCloud から読んで、通知の文にする。
/// アプリ本体と、通知を書き換える拡張（FilmCameraNotify）の両方で使う。
/// どこまで読んだか（CKServerChangeToken）は App Group に置いて、両方で同じ位置を使う（同じ通知を 2 回出さない）。
/// 初めて見るアルバムは位置を覚えるだけで、昔のコメントはまとめて通知しない
enum AlbumActivity {
    struct Event {
        let title: String
        let body: String
        let album: String
        /// 通知に添える写真（一覧用の小さい画像を一時ファイルに写したもの）
        var imageURL: URL? = nil
        /// 控えめに出す（音もバナーもなし、通知センターに静かに入る）。自分に関係の薄い動き
        var quiet = false
        /// タップしたときに開くアルバム（AlbumRef.id ＝ 持ち主/ゾーン名）
        var albumID = ""
        /// タップしたときに飛ぶ先："photo:写真のレコード名"、"haiku"（今日の一句）、"radio"（ラジオ）。nil ならアルバムだけ
        var target: String? = nil
        /// 前の版のアプリの査定など、ほかに出すものが無いときだけ出す小さな動き
        var minor = false
    }

    static let photoType = "AlbumPhoto"
    static let reactionType = "AlbumReaction"
    static let ownZoneName = "SharedAlbum"
    static let albumZonePrefix = "Album-"

    /// アプリの Bundle ID（拡張から呼ばれたときは .widget / .notify を外す）
    static var appBundleID: String {
        var id = Bundle.main.bundleIdentifier ?? ""
        for suffix in [".widget", ".notify"] where id.hasSuffix(suffix) {
            id.removeLast(suffix.count)
        }
        return id
    }

    /// アプリの iCloud コンテナ（拡張の CKContainer.default() は拡張の名前になってしまうので、名前で指定する）
    static var container: CKContainer {
        CKContainer(identifier: "iCloud." + appBundleID)
    }

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: "group." + appBundleID) ?? .standard
    }

    // MARK: - 読む

    /// 前回からの変更を読み、友だちの動きを返す（notify が false なら位置を進めるだけ）
    static func fetch(notify: Bool) async -> [Event] {
        let container = Self.container
        let me = await myRecordName(container)
        // 通知の拡張は約 30 秒で打ち切られる。iCloud の読み取りが後回しにされないよう優先度を上げ、
        // 1 回の問い合わせが止まったままにならないよう時間の上限を付け、自分と友だちのアルバムを同時に読む
        let config = CKOperation.Configuration()
        config.qualityOfService = .userInitiated
        config.timeoutIntervalForRequest = 10
        config.timeoutIntervalForResource = 20
        async let own = container.privateCloudDatabase.configuredWith(configuration: config) { db in
            await changes(in: db, scope: "private", me: me, notify: notify)
        }
        async let friends = container.sharedCloudDatabase.configuredWith(configuration: config) { db in
            await changes(in: db, scope: "shared", me: me, notify: notify)
        }
        let events = await own + friends
        return notify ? events : []
    }

    private static func changes(in db: CKDatabase, scope: String, me: String?, notify: Bool) async -> [Event] {
        let dbKey = "notifier-db-" + scope
        var token = loadToken(dbKey)
        var zones: [CKRecordZone.ID] = []
        do {
            var more = true
            while more {
                let result = try await db.databaseChanges(since: token)
                zones += result.modifications.map(\.zoneID)
                token = result.changeToken
                more = result.moreComing
            }
        } catch let error as CKError where error.code == .changeTokenExpired {
            saveToken(nil, dbKey)
            return []
        } catch {
            return []
        }
        var events: [Event] = []
        for zone in Set(zones) where scope == "shared" || zone.zoneName == ownZoneName
            || zone.zoneName.hasPrefix(albumZonePrefix) {
            events += await zoneChanges(db, zone: zone, scope: scope, me: me, notify: notify)
        }
        saveToken(token, dbKey)
        return events
    }

    private static func zoneChanges(_ db: CKDatabase, zone: CKRecordZone.ID, scope: String, me: String?,
                                    notify: Bool) async -> [Event] {
        let key = "notifier-zone-\(scope)-\(zone.ownerName)-\(zone.zoneName)"
        let start = loadToken(key)
        let shouldNotify = notify && start != nil
        var token = start
        var reactions: [CKRecord] = []
        var photos: [CKRecord] = []
        var doodled: [CKRecord] = []
        var deleted: [(id: CKRecord.ID, type: String)] = []
        do {
            var more = true
            while more {
                let result = try await db.recordZoneChanges(inZoneWith: zone, since: token,
                                                            desiredKeys: ["photo", "kind", "text", "edited", "author"])
                for (_, outcome) in result.modificationResultsByID {
                    guard case .success(let modification) = outcome else { continue }
                    let record = modification.record
                    // 何が変わったかを記録に残す（通知が来た理由をあとで調べられるように）
                    if notify {
                        let by = record.lastModifiedUserRecordID?.recordName ?? record.creatorUserRecordID?.recordName ?? "?"
                        let detail = record.recordType == reactionType
                            ? "\(record["kind"] as? String ?? "?") 「\((record["text"] as? String ?? "").prefix(12))」 対象=\((record["photo"] as? String ?? "").prefix(10))"
                            : record.recordType == photoType ? (isNew(record) ? "新しい写真" : "写真の書き換え") : ""
                        DebugLog.add("変更: \(record.recordType) \(detail) だれ=\(by.prefix(10))\(by == me || by == CKCurrentUserDefaultName ? "（自分）" : "") \(zone.zoneName.prefix(14))")
                    }
                    if record.recordType == reactionType {
                        reactions.append(record)
                    } else if record.recordType == photoType {
                        if isNew(record) {
                            photos.append(record)
                        } else if (record["edited"] as? Int64 ?? 0) != 0 {
                            doodled.append(record)
                        }
                    }
                }
                deleted += result.deletions.map { ($0.recordID, $0.recordType) }
                if notify && !result.deletions.isEmpty {
                    let kinds = Set(result.deletions.map(\.recordType)).joined(separator: "・")
                    DebugLog.add("変更: 削除 \(result.deletions.count) 件（\(kinds)） \(zone.zoneName.prefix(14))")
                }
                token = result.changeToken
                more = result.moreComing
            }
        } catch let error as CKError where error.code == .changeTokenExpired {
            saveToken(nil, key)
            return []
        } catch {
            return []
        }
        saveToken(token, key)
        guard shouldNotify else { return [] }

        func isMine(_ creator: String?) -> Bool {
            guard let creator else { return false }
            return creator == CKCurrentUserDefaultName || creator == me
        }
        let freshReactions = reactions.filter { !isMine($0.creatorUserRecordID?.recordName) }
        let freshPhotos = photos.filter { !isMine($0.creatorUserRecordID?.recordName) }
        let freshDoodles = doodled.filter { !isMine($0.lastModifiedUserRecordID?.recordName) }
        // 取り消し・削除：写真と反応だけ。自分が消した分（レコード名の最後の「-_…」が自分）は数えない
        let someoneDeleted = deleted.contains { item in
            guard item.type == photoType || item.type == reactionType else { return false }
            guard let range = item.id.recordName.range(of: "-_", options: .backwards) else { return true }
            return !isMine(String(item.id.recordName[item.id.recordName.index(after: range.lowerBound)...]))
        }
        guard !freshReactions.isEmpty || !freshPhotos.isEmpty || !freshDoodles.isEmpty || someoneDeleted else { return [] }
        let albumID = "\(zone.ownerName)/\(zone.zoneName)"

        // 名前とアルバムの題名は、アルバムの共有（招待）から読む
        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zone)
        let share = try? await db.record(for: shareID) as? CKShare
        let names = memberNames(of: share)
        let albumTitle = (share?[CKShare.SystemFieldKey.title] as? String) ?? "共有アルバム"
        // iCloud の共有からは相手の名前が分からないことが多いので、コメントに書いてあった名前で補う
        for record in reactions {
            if let creator = record.creatorUserRecordID?.recordName, let author = record["author"] as? String {
                rememberAuthors([creator: author])
            }
        }
        let authors = rememberedAuthors()
        func name(_ id: CKRecord.ID?) -> String {
            guard let key = id?.recordName else { return "メンバー" }
            if let real = names[key], !placeholderNames.contains(real) { return real }
            return authors[key] ?? names[key] ?? "メンバー"
        }

        // 反応が付いた写真を、小さい画像と入れた人つきでまとめて読む
        let photoNames = Set(freshReactions.compactMap { $0["photo"] as? String })
        let photoIDs = photoNames.map { CKRecord.ID(recordName: $0, zoneID: zone) }
        var target: [String: CKRecord] = [:]
        if !photoIDs.isEmpty, let results = try? await db.records(for: photoIDs, desiredKeys: ["thumbnail"]) {
            for (id, result) in results {
                if case .success(let record) = result { target[id.recordName] = record }
            }
        }
        /// 「あなたの写真」「〇〇さんの写真」
        func whose(_ photo: CKRecord?) -> String {
            guard let photo else { return "写真" }
            if isMine(photo.creatorUserRecordID?.recordName) { return "あなたの写真" }
            return "\(name(photo.creatorUserRecordID))さんの写真"
        }

        var events: [Event] = []
        for record in freshReactions.sorted(by: { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }) {
            let written = (record["author"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            let who = written ?? name(record.creatorUserRecordID)
            let kind = record["kind"] as? String ?? ""
            let text = record["text"] as? String ?? ""
            let photo = (record["photo"] as? String).flatMap { target[$0] }
            let mine = isMine(photo?.creatorUserRecordID?.recordName)
            switch kind {
            case "comment":
                events.append(Event(title: "💬 \(who)さんが\(whose(photo))にコメント",
                                    body: "「\(text)」", album: albumTitle, imageURL: thumbnailFile(photo),
                                    quiet: followUp(record), albumID: albumID, target: photoTarget(record)))
            case "nico":
                // 流れるコメント（ニコニコ風・AA）。text は {"items":[{"t":文字,...}]} の JSON
                let pack = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
                let lines = (pack?["items"] as? [[String: Any]] ?? []).compactMap { $0["t"] as? String }
                let first = lines.first.map { $0.contains("\n") ? "（アスキーアート）" : $0 } ?? ""
                let more = lines.count > 1 ? " ほか \(lines.count - 1) 件" : ""
                events.append(Event(title: "💬 \(who)さんが\(whose(photo))に流れるコメント",
                                    body: "「\(first.prefix(60))」\(more)", album: albumTitle, imageURL: thumbnailFile(photo),
                                    quiet: followUp(record), albumID: albumID, target: photoTarget(record)))
            case "like" where mine:
                events.append(Event(title: "❤️ \(who)さんがあなたの写真にいいね",
                                    body: "タップして写真を見る", album: albumTitle, imageURL: thumbnailFile(photo),
                                    albumID: albumID, target: photoTarget(record)))
            case "haiku":
                events.append(Event(title: "✍️ \(who)さんの今週の一句", body: text.replacingOccurrences(of: "\n", with: "　"),
                                    album: albumTitle, imageURL: nil, albumID: albumID, target: "haiku"))
            case "sticker" where mine:
                events.append(Event(title: "\(who)さんがあなたの写真にシール :\(text):",
                                    body: "タップして写真を見る", album: albumTitle, imageURL: thumbnailFile(photo),
                                    albumID: albumID, target: photoTarget(record)))
            case "emoji" where mine:
                events.append(Event(title: "\(who)さんがあなたの写真に \(text)",
                                    body: "タップして写真を見る", album: albumTitle, imageURL: thumbnailFile(photo),
                                    albumID: albumID, target: photoTarget(record)))
            case "radio":
                // text は {"track":{"name","artist",...},"comment"} の JSON
                let post = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
                let track = post?["track"] as? [String: Any]
                let song = [track?["name"] as? String, track?["artist"] as? String].compactMap { $0 }.joined(separator: " / ")
                let comment = post?["comment"] as? String ?? ""
                events.append(Event(title: "📻 \(who)さんのリクエスト：\(song)",
                                    body: comment.isEmpty ? "タップしてラジオを聴く" : "「\(comment)」",
                                    album: albumTitle, imageURL: nil, albumID: albumID, target: "radio"))
            case "review":
                // AI 先生の査定は通知しない（持ち主の希望）。新しい版は AlbumNote に置くのでプッシュ自体が飛ばない。
                // 前の版のアプリが AlbumReaction に置いた分はプッシュが来てしまうので、ほかに無いときだけ中身を書いて静かに出す
                let review = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]
                events.append(Event(title: "👓 \(who)さんが AI 先生に添削してもらいました：\(review?["rank"] as? String ?? "")",
                                    body: (review?["revised"] as? String)?.replacingOccurrences(of: "\n", with: "　") ?? "タップして見る",
                                    album: albumTitle, imageURL: nil, quiet: true, albumID: albumID, target: "haiku", minor: true))
            case "like", "emoji", "sticker":
                // ほかの人の写真・句への反応も、控えめに出す。iOS 27 では、拡張が文を空にして「出さない」としても
                // 元の「新しいコメントや写真があります」が出てしまうので、0 件にしないで中身を書く（2026年12月12日）
                let isHaiku = (record["photo"] as? String) == nil || photo == nil
                let what = isHaiku ? "句" : whose(photo)
                let mark = kind == "like" ? "❤️" : kind == "sticker" ? ":\(text):" : text
                events.append(Event(title: "\(who)さんが\(what)に \(mark)",
                                    body: isHaiku ? "タップして今週の一句を見る" : "タップして写真を見る",
                                    album: albumTitle, imageURL: thumbnailFile(photo), quiet: true,
                                    albumID: albumID, target: isHaiku ? "haiku" : photoTarget(record)))
            default:
                continue
            }
        }
        // 写真は人ごとに 1 件にまとめる（最初の 1 枚を添える）
        let byPerson = Dictionary(grouping: freshPhotos, by: { name($0.creatorUserRecordID) })
        for (who, list) in byPerson.sorted(by: { $0.key < $1.key }) {
            let first = list.max(by: { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) })
            events.append(Event(title: "📷 \(who)さんが写真を \(list.count) 枚追加",
                                body: "タップして写真を見る", album: albumTitle,
                                imageURL: await thumbnailFile(of: first?.recordID, in: db),
                                albumID: albumID, target: first.map { "photo:" + $0.recordID.recordName }))
        }
        for record in freshDoodles {
            let who = name(record.lastModifiedUserRecordID)
            let thumb = await thumbnailFile(of: record.recordID, in: db)
            let owner: String
            if isMine(record.creatorUserRecordID?.recordName) {
                owner = "あなたの写真"
            } else if record.creatorUserRecordID?.recordName == record.lastModifiedUserRecordID?.recordName {
                owner = "自分の写真"
            } else {
                owner = "\(name(record.creatorUserRecordID))さんの写真"
            }
            events.append(Event(title: "✏️ \(who)さんが\(owner)に落書き",
                                body: "タップして見る", album: albumTitle, imageURL: thumb,
                                albumID: albumID, target: "photo:" + record.recordID.recordName))
        }
        // 取り消し・削除は、だれが何を消したかは書かない（詮索しない）。ユーモアのある一言を、ほかに無いときだけ静かに出す
        if someoneDeleted {
            let lines = [
                ("🕰️ だれかが思い出をちょっと修正したみたい", "歴史はいつだって書きかえられるものです"),
                ("🧹 アルバムに片づけ屋さんが通りました", "きれいになった気がします"),
                ("✂️ 思い出に、そっと編集が入りました", "ディレクターズカット版です"),
                ("📼 思い出のテープが少し巻き戻されました", "気にしない、気にしない"),
                ("🫧 アルバムのどこかで、小さな泡がはじけました", "そういう日もあります"),
            ]
            let line = lines.randomElement() ?? lines[0]
            events.append(Event(title: line.0, body: line.1, album: albumTitle, imageURL: nil, quiet: true,
                                albumID: albumID, minor: true))
        }
        return events
    }

    /// 反応が付いた写真へ飛ぶ先（句への反応なら今日の一句）
    private static func photoTarget(_ reaction: CKRecord) -> String? {
        guard let photo = reaction["photo"] as? String, !photo.isEmpty else { return nil }
        if photo == "haiku" || photo.hasPrefix("haiku-") { return "haiku" }
        if photo == "radio" { return "radio" }
        return "photo:" + photo
    }

    /// 写真のレコードの小さい画像を、通知に添えられる一時ファイルに写す
    private static func thumbnailFile(_ photo: CKRecord?) -> URL? {
        guard let source = (photo?["thumbnail"] as? CKAsset)?.fileURL else { return nil }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("jpg")
        return (try? FileManager.default.copyItem(at: source, to: url)) != nil ? url : nil
    }

    private static func thumbnailFile(of id: CKRecord.ID?, in db: CKDatabase) async -> URL? {
        guard let id, let results = try? await db.records(for: [id], desiredKeys: ["thumbnail"]),
              case .success(let record)? = results[id] else { return nil }
        return thumbnailFile(record)
    }

    /// 自分の recordName（毎回 iCloud に聞くと通知が遅れるので、覚えておく）
    private static func myRecordName(_ container: CKContainer) async -> String? {
        if let saved = defaults.string(forKey: "myRecordName") { return saved }
        guard let name = try? await container.userRecordID().recordName else { return nil }
        defaults.set(name, forKey: "myRecordName")
        return name
    }

    /// 新しく入った写真か（落書きの上書きなど、あとからの書き換えは数えない）
    private static func isNew(_ record: CKRecord) -> Bool {
        guard let created = record.creationDate, let modified = record.modificationDate else { return true }
        return modified.timeIntervalSince(created) < 5
    }

    /// 名前が分からないときの仮の名前（コメントに書いてあった名前があれば、そちらを使う）
    static let placeholderNames: Set<String> = ["アルバムの持ち主", "名前なしの参加者"]

    /// コメントに書いてあった名前（人の recordName → 名前）を覚える。アプリと通知の拡張の両方から読めるよう App Group に置く
    static func rememberAuthors(_ new: [String: String]) {
        var all = rememberedAuthors()
        var changed = false
        for (key, value) in new where !value.isEmpty && all[key] != value {
            all[key] = value
            changed = true
        }
        if changed { defaults.set(all, forKey: "albumAuthorNames") }
    }

    static func rememberedAuthors() -> [String: String] {
        defaults.dictionary(forKey: "albumAuthorNames") as? [String: String] ?? [:]
    }

    static func memberNames(of share: CKShare?) -> [String: String] {
        guard let share else { return [:] }
        var names: [String: String] = [:]
        for participant in share.participants {
            guard let id = participant.userIdentity.userRecordID?.recordName else { continue }
            let name = participant.userIdentity.nameComponents
                .map { PersonNameComponentsFormatter().string(from: $0) }
                .flatMap { $0.isEmpty ? nil : $0 }
            names[id] = name ?? (participant.role == .owner ? "アルバムの持ち主" : "名前なしの参加者")
        }
        return names
    }

    // MARK: - 通知の文

    /// 通知の中身にする（others が 1 以上なら「ほか N 件」を添える）
    /// 同じ人が同じ写真に 10 分以内に続けて書いたコメントは、2 件目から静かに出す（音もバナーもなし）。
    /// コメントをワンタップで続けて流せるようにしたので、友だちの端末が鳴りつづけないように（2026年12月28日）
    private static func followUp(_ record: CKRecord) -> Bool {
        let who = record.creatorUserRecordID?.recordName ?? "?"
        let photo = record["photo"] as? String ?? ""
        let key = "lastCommentAlert-\(who)-\(photo)"
        let at = record.creationDate ?? Date()
        let last = defaults.object(forKey: key) as? Date
        defaults.set(max(at, last ?? at), forKey: key)
        guard let last else { return false }
        return abs(at.timeIntervalSince(last)) < 600
    }

    static func fill(_ content: UNMutableNotificationContent, with event: Event, others: Int = 0) {
        content.title = event.title
        content.subtitle = event.album
        content.body = others > 0 ? "\(event.body)\n（ほか \(others) 件）" : event.body
        content.sound = event.quiet ? nil : .default
        content.interruptionLevel = event.quiet ? .passive : .active
        content.threadIdentifier = "album-" + event.album
        content.userInfo["album"] = true
        content.userInfo["albumID"] = event.albumID
        if let target = event.target { content.userInfo["target"] = target }
        if let url = event.imageURL,
           let attachment = try? UNNotificationAttachment(identifier: "photo", url: url,
                                                          options: [UNNotificationAttachmentOptionsTypeHintKey: "public.jpeg"]) {
            content.attachments = [attachment]
        }
    }

    // MARK: - 読んだ位置

    private static func loadToken(_ key: String) -> CKServerChangeToken? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: CKServerChangeToken.self, from: data)
    }

    private static func saveToken(_ token: CKServerChangeToken?, _ key: String) {
        guard let token,
              let data = try? NSKeyedArchiver.archivedData(withRootObject: token, requiringSecureCoding: true) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(data, forKey: key)
    }
}
