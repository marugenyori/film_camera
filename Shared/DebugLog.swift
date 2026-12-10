import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// 何が起きたかを、あとから調べるための記録（アプリ・通知の拡張・ウィジェットで共通）。
/// App Group の debug.log に 1 行ずつ足していき、大きくなったら古い方を捨てる。
/// アルバムの「…」→「デバッグの記録」で見られ、共有で LINE などから送れる。
/// 2026年12月10日、iOS 27（ベータ）の端末が共有アルバムへの保存と削除を毎秒くり返し、
/// 何がそれを起こしているのかアプリの外からは分からなかったので入れた
enum DebugLog {
    private static let queue = DispatchQueue(label: "debuglog")
    private static let maxBytes = 600_000

    private static var appBundleID: String {
        var id = Bundle.main.bundleIdentifier ?? ""
        for suffix in [".widget", ".notify"] where id.hasSuffix(suffix) {
            id.removeLast(suffix.count)
        }
        return id
    }

    /// 記録のファイル（App Group の中。取れなければアプリの書類のフォルダ）
    static var fileURL: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group." + appBundleID)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("debug.log")
    }

    /// どこから動いているか（アプリ・通知の拡張・ウィジェット）
    private static var process: String {
        let id = Bundle.main.bundleIdentifier ?? ""
        if id.hasSuffix(".notify") { return "notify" }
        if id.hasSuffix(".widget") { return "widget" }
        return "app"
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Tokyo")
        f.dateFormat = "MM-dd HH:mm:ss.SSS"
        return f
    }()

    /// 1 行足す。file と line は、呼んだ場所が自動で入る
    static func add(_ message: String, file: String = #fileID, line: Int = #line) {
        let now = Date()
        let place = (file.split(separator: "/").last.map(String.init) ?? file) + ":\(line)"
        queue.async {
            let text = "\(formatter.string(from: now)) [\(process)] \(message)  @\(place)\n"
            append(text)
        }
    }

    /// 端末とアプリの情報（記録を見せるときの先頭に付ける）
    static var header: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        var os = ProcessInfo.processInfo.operatingSystemVersionString
        #if canImport(UIKit)
        os = "\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"
        #endif
        return "フィルムカメラ \(version) (\(build)) / \(os)\n"
    }

    static func read() -> String {
        queue.sync {
            (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
        }
    }

    static func clear() {
        queue.sync {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    private static func append(_ text: String) {
        let url = fileURL
        let data = Data(text.utf8)
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            let size = (try? handle.seekToEnd()) ?? 0
            try? handle.write(contentsOf: data)
            if size > UInt64(maxBytes) { trim(url) }
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// 大きくなりすぎたら、新しい方の半分だけ残す
    private static func trim(_ url: URL) {
        guard let all = try? Data(contentsOf: url) else { return }
        let keep = all.suffix(maxBytes / 2)
        let start = keep.firstIndex(of: UInt8(ascii: "\n")).map { keep.index(after: $0) } ?? keep.startIndex
        try? Data(keep[start...]).write(to: url, options: .atomic)
    }
}
