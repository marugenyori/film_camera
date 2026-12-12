import Foundation
import UserNotifications

/// iCloud から届いた「共有アルバムが変わった」というプッシュを、表示する前に書き換える拡張。
/// iCloud から変更を読んで、「〇〇さんがコメントしました：本文」のような通知にする。
/// 友だちの動きでなかったとき（自分の別の端末での変更など）は、文を空にして表示しない。
///
/// iCloud のプッシュは何通か続けて届くことがある。前はそれぞれが同時に同じ位置から読みに行き、
/// 書き換えが間に合わないと、そのままの文「新しいコメントや写真があります」が何件も並んだ（2026年12月、実機で 3 件）。
/// いまは読み取りを 1 つずつ順番にし（あとの分は前の分が読んだ続きから読むのですぐ終わる）、
/// 時間切れのときも、そのままの文を出すのは先頭の 1 件だけにする
final class NotificationService: UNNotificationServiceExtension {
    private let lock = NSLock()
    private var contentHandler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?
    /// 前の読み取りの後ろに並んだか（時間切れのとき、並んでいた分は出さない）
    private var queued = false

    override func didReceive(_ request: UNNotificationRequest,
                             withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        let started = Date()
        DebugLog.add("プッシュが届いた（拡張） id=\(request.identifier.prefix(8))")
        lock.lock()
        self.contentHandler = contentHandler
        self.content = content
        lock.unlock()
        Task {
            let (task, queued) = await FetchQueue.shared.enqueue()
            lock.lock()
            self.queued = queued
            lock.unlock()
            let events = await task.value
            DebugLog.add("拡張が読み終えた できごと \(events.count) 件 並んだ=\(queued) \(String(format: "%.1f", Date().timeIntervalSince(started))) 秒")
            lock.lock()
            // 取り消しなどの小さな動きは、ほかに出すものが無いときだけ
            let main = events.filter { !$0.minor }
            if let first = main.first ?? events.first {
                AlbumActivity.fill(content, with: first, others: (main.isEmpty ? events.count : main.count) - 1)
            } else {
                Self.hide(content)
            }
            lock.unlock()
            finish()
        }
    }

    /// 時間切れ（約 30 秒）のとき：届いたままの文「新しいコメントや写真があります」は出さない。
    /// 先頭の 1 件だけ出す作りだったが、プッシュのたびに先頭になって 49 件並んだ（2026年12月10日、実機）。
    /// 読めなかった分は、次にアプリを開いたときの読み取り（AlbumNotifier.catchUp）で通知する
    override func serviceExtensionTimeWillExpire() {
        DebugLog.add("⚠️ 拡張が時間切れ（文を消して出さない）")
        lock.lock()
        if let content { Self.hide(content) }
        lock.unlock()
        finish()
    }

    /// 友だちの動きが見つからなかった・時間切れのとき（アプリが先に読んでいた、自分の別の端末での変更など）。
    /// iOS 27 では通知を出さないことができない（文を空にしても届いたままの文が出る）。
    /// 「アルバムが少し更新されました」はやめてと言われた（2026年12月12日）ので、何が起きたかを確かめに行ける文にし、
    /// アプリが前にいるときは出さない（AlbumNotifier の willPresent が "empty" を見て消す）
    private static func hide(_ content: UNMutableNotificationContent) {
        content.title = "共有アルバム"
        content.subtitle = ""
        content.body = "新しい動きがありました。タップして見る"
        content.sound = nil
        content.interruptionLevel = .passive
        content.threadIdentifier = "album-quiet"
        content.attachments = []
        content.userInfo["album"] = true
        content.userInfo["empty"] = true
    }

    private func finish() {
        lock.lock()
        let handler = contentHandler
        let content = self.content
        contentHandler = nil
        lock.unlock()
        guard let handler, let content else { return }
        handler(content)
    }
}

/// iCloud からの読み取りを 1 つずつ順番に行う（同じ変更を何度も通知しないため）
private actor FetchQueue {
    static let shared = FetchQueue()
    private var last: Task<[AlbumActivity.Event], Never>?
    private var running = 0

    /// 読み取りを予約する。前の読み取りがまだ終わっていなければ、その後ろに並んだことも返す
    func enqueue() -> (Task<[AlbumActivity.Event], Never>, Bool) {
        let previous = last
        let queued = running > 0
        running += 1
        let task = Task { () -> [AlbumActivity.Event] in
            _ = await previous?.value
            let events = await AlbumActivity.fetch(notify: true)
            await self.done()
            return events
        }
        last = task
        return (task, queued)
    }

    private func done() {
        running -= 1
    }
}
