import CloudKit
import UIKit
import UserNotifications

/// 共有アルバムに友だちがコメントしたら通知する。
/// iCloud の「変更があったら知らせる」（CKDatabaseSubscription、自分のアルバム＝非公開 DB、友だちのアルバム＝共有 DB）を、
/// 目に見える通知（mutable-content 付き）で登録する。届いた通知は拡張（FilmCameraNotify）が iCloud から変更を読み、
/// 「〇〇さんがコメントしました：本文」に書き換えて出す（アプリが閉じていても届く）。
/// アプリを開いたときも同じ読み取り（AlbumActivity）で取りこぼしを確かめる。読んだ位置は App Group で共有するので、二重には出ない
final class AlbumNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlbumNotifier()

    private let container = AlbumActivity.container
    private let defaults = UserDefaults.standard
    private var running = false

    // MARK: - 準備

    /// アプリの起動時：許可済みならプッシュの登録と、iCloud の見張りの登録をしておく
    func start() {
        UNUserNotificationCenter.current().delegate = self
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
            await register()
        }
    }

    /// アルバムを開いたとき：まだなら通知の許可をたずねる
    func requestPermission() {
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
            let now = await center.notificationSettings()
            guard now.authorizationStatus == .authorized || now.authorizationStatus == .provisional else { return }
            await register()
        }
    }

    private func register() async {
        await MainActor.run { UIApplication.shared.registerForRemoteNotifications() }
        // 前の見張りは消す。
        // ・album-private / album-shared：音の出ないプッシュだけ（届かないことが多かった）
        // ・album-*-alert：データベースの変更なら何でも知らせていたので、シール帳を開く・シールを足すだけでも
        //   （シール帳は自分の iCloud と、共有アルバムの BookSticker に書く）通知が来てしまった
        for (db, id) in [(container.privateCloudDatabase, "album-private"), (container.sharedCloudDatabase, "album-shared"),
                         (container.privateCloudDatabase, "album-private-alert"),
                         (container.sharedCloudDatabase, "album-shared-alert")]
        where defaults.bool(forKey: "subscribed-" + id) {
            if (try? await db.deleteSubscription(withID: id)) != nil {
                defaults.set(false, forKey: "subscribed-" + id)
                DebugLog.add("古い iCloud の見張りを消した \(id)")
            } else {
                DebugLog.add("古い iCloud の見張りを消せなかった \(id)")
            }
        }
        // 見張りの登録（一度だけ）：写真（AlbumPhoto）と反応（AlbumReaction）が変わったときだけ、目に見える通知で届け、
        // 表示の前に拡張が文を書き換える。シール帳・ゲームなどほかの型の変更では、プッシュ自体が来ない
        for (db, scope) in [(container.privateCloudDatabase, "private"), (container.sharedCloudDatabase, "shared")] {
            for (type, name) in [(AlbumActivity.photoType, "photo"), (AlbumActivity.reactionType, "reaction")] {
                let id = "album-\(scope)-\(name)"
                guard !defaults.bool(forKey: "subscribed-" + id) else { continue }
                let subscription = CKDatabaseSubscription(subscriptionID: id)
                subscription.recordType = type
                let info = CKSubscription.NotificationInfo()
                info.title = "共有アルバム"
                info.alertBody = "新しいコメントや写真があります"
                info.soundName = "default"
                info.shouldSendMutableContent = true
                subscription.notificationInfo = info
                if (try? await db.save(subscription)) != nil {
                    defaults.set(true, forKey: "subscribed-" + id)
                    DebugLog.add("iCloud の見張りを登録 \(id)")
                } else {
                    DebugLog.add("iCloud の見張りの登録に失敗 \(id)")
                }
            }
        }
        // 今の位置を覚える（通知はしない）
        await catchUp(notify: false)
    }

    // MARK: - 変更を読む

    /// 前回からの変更を読み、友だちの動きがあれば通知する（拡張が先に読んでいれば、もう何も出ない）
    func catchUp(notify: Bool) async {
        guard !running else { return }
        running = true
        defer { running = false }
        let events = await AlbumActivity.fetch(notify: notify)
        DebugLog.add("変更を読んだ（アプリ） notify=\(notify) できごと \(events.count) 件")
        // 取り消しなどの小さな動きは、アプリからは通知しない
        let main = events.filter { !$0.minor }
        guard notify, !main.isEmpty else { return }
        await post(main)
    }

    private typealias Event = AlbumActivity.Event

    private func post(_ events: [Event]) async {
        let center = UNUserNotificationCenter.current()
        // たくさんあるときは 3 件まで出して、残りはまとめる
        for event in events.prefix(3) {
            let content = UNMutableNotificationContent()
            AlbumActivity.fill(content, with: event)
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
        if events.count > 3 {
            let content = UNMutableNotificationContent()
            content.title = "共有アルバム"
            content.body = "ほかに \(events.count - 3) 件の反応があります"
            content.threadIdentifier = "album"
            content.userInfo = ["album": true]
            try? await center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
    }

    // MARK: - 通知の表示とタップ

    /// アプリを開いているときも、上に通知を出す
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let content = notification.request.content
        DebugLog.add("通知を画面に出す前（アプリが前） ck=\(content.userInfo["ck"] != nil) 「\(content.title)」「\(content.body.prefix(30))」")
        // iCloud からの通知で、開いているアルバムを読み直すのはやめた。読み直しが iCloud への書き込みを起こすと、
        // それがまたプッシュになって回り続けた（2026年12月10日、3 分で 90 件）。アルバムは開いたとき・引っぱったときに読む
        // 拡張が「友だちの動きなし」として文を空にしたものは出さない
        if (content.title.isEmpty && content.body.isEmpty) || content.userInfo["empty"] != nil {
            completionHandler([])
        } else {
            completionHandler([.banner, .sound, .list])
        }
    }

    /// 通知をタップしたら、そのアルバムの、更新したところ（写真・今日の一句・ラジオ）へ飛ぶ
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let info = response.notification.request.content.userInfo
        if info["album"] != nil || info["ck"] != nil {
            let albumID = info["albumID"] as? String
            let target = info["target"] as? String
            DebugLog.add("通知をタップ アルバム=\(albumID ?? "-") 飛ぶ先=\(target ?? "-")")
            Task { @MainActor in
                let store = AlbumStore.shared
                if let albumID, !albumID.isEmpty { store.selectedID = albumID }
                store.jump = target
                store.showAlbum = true
                await store.refresh()
            }
        }
        completionHandler()
    }
}
