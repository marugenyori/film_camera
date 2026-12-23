import AuthenticationServices
import SwiftUI
import UIKit

/// 今日の一曲：Spotify のいいね（お気に入りの曲）から、毎日 1 曲を選んでアルバムに出す（持ち主の希望、2026年12月15日）。
/// 選ぶのはその人自身のいいねから（ログインした Spotify のアカウント）。同じ日は同じ曲のまま（端末に覚えておく）、
/// 日付が変わると選び直す。曲の数だけ聞いてから、日付で決まる位置の 1 曲だけ受け取るので、いいねが多くても軽い
@MainActor
final class TodayTrack: ObservableObject {
    static let shared = TodayTrack()

    enum Phase: Equatable { case idle, loading, ready, empty, failed }

    @Published private(set) var track: SpotifyTrack?
    @Published private(set) var state: Phase = .idle

    private static let key = "todayTrack"
    private struct Saved: Codable { let day: String; let account: String; let track: SpotifyTrack }

    private init() {}

    static var today: String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    /// 今日の曲を出す（今日もう選んであれば、その曲のまま）
    func refresh() async {
        let spotify = SpotifyClient.shared
        guard SpotifyClient.isConfigured, spotify.isLoggedIn, spotify.canReadLibrary else {
            track = nil
            state = .idle
            return
        }
        let day = Self.today
        let account = spotify.displayName ?? ""
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(Saved.self, from: data), saved.day == day, saved.account == account {
            track = saved.track
            state = .ready
            return
        }
        guard state != .loading else { return }
        state = .loading
        do {
            // まず数だけ聞いて、日付で決まる位置の 1 曲を受け取る
            let first = try await spotify.savedTrack(at: 0)
            guard first.total > 0 else {
                track = nil
                state = .empty
                return
            }
            let offset = Self.offset(for: day, count: first.total)
            let picked = offset == 0 ? first.track : (try await spotify.savedTrack(at: offset).track ?? first.track)
            guard let picked else {
                track = nil
                state = .empty
                return
            }
            track = picked
            state = .ready
            if let data = try? JSONEncoder().encode(Saved(day: day, account: account, track: picked)) {
                UserDefaults.standard.set(data, forKey: Self.key)
            }
        } catch {
            DebugLog.add("今日の一曲を読めなかった \(error)")
            state = track == nil ? .failed : .ready
        }
    }

    /// 日付から、いいねの何曲目にするかを決める（日ごとにばらばらに飛ぶよう、日付の文字をかき混ぜる）
    static func offset(for day: String, count: Int) -> Int {
        var x: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in day.utf8 { x = (x ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
        x ^= x >> 33
        x = x &* 0xFF51_AFD7_ED55_8CCD
        x ^= x >> 33
        return Int(x % UInt64(max(count, 1)))
    }
}

/// アルバムのラジオの下の「今日の一曲」のカード。押すとアプリの中のプレイヤーで流す
/// （持ち主の「今日の一曲も、再生はアプリ内で完結するようにして」、2026年12月16日。前は Spotify アプリを開いていた）
struct TodayTrackCard: View {
    @ObservedObject private var today = TodayTrack.shared
    @ObservedObject private var spotify = SpotifyClient.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var message: String?
    @State private var playing: SpotifyTrack?

    var body: some View {
        if SpotifyClient.isConfigured {
            content
                .task(id: "\(spotify.isLoggedIn)-\(spotify.canReadLibrary)") { await today.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                    Task { await today.refresh() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                    Task { await today.refresh() }
                }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let track = today.track, spotify.isLoggedIn {
            Button {
                playing = track
            } label: {
                HStack(spacing: 12) {
                    Artwork(url: track.image, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("今日の一曲")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Deck.print)
                        Text(track.name)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Deck.ink)
                            .lineLimit(1)
                        Text(track.artist)
                            .font(.caption)
                            .foregroundStyle(Deck.print)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Deck.orange)
                }
                .padding(10)
                .background(card)
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    open(track)
                } label: {
                    Label("Spotify アプリで開く", systemImage: "arrow.up.forward.app")
                }
            }
            .accessibilityLabel("今日の一曲：\(track.name)、\(track.artist)。再生する")
            .sheet(item: $playing) { track in
                TodayTrackPlayer(track: track)
                    .presentationDetents([.medium, .large])
            }
        } else {
            // まだ曲が無いときは 1 行だけ（ログイン・ログインし直し・読み込み中など）
            HStack(spacing: 10) {
                Text("今日の一曲")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Deck.print)
                Text(line)
                    .font(.footnote)
                    .foregroundStyle(Deck.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if today.state == .loading {
                    ProgressView()
                } else if !spotify.isLoggedIn || !spotify.canReadLibrary {
                    Button("ログイン") { logIn() }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Deck.orange)
                } else if today.state == .failed {
                    Button("もう一度") { Task { await today.refresh() } }
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Deck.orange)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(card)
        }
    }

    private var line: String {
        if let message { return message }
        if !spotify.isLoggedIn { return "Spotify のいいねから毎日 1 曲" }
        if !spotify.canReadLibrary { return "もう一度ログインすると出ます" }
        switch today.state {
        case .loading: return "えらんでいます…"
        case .empty: return "Spotify のいいねがまだありません"
        case .failed: return "曲を読めませんでした"
        default: return "Spotify のいいねから毎日 1 曲"
        }
    }

    private var card: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Deck.key)
            .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2)
    }

    /// Spotify アプリがあればアプリで、無ければブラウザで開く
    private func open(_ track: SpotifyTrack) {
        if let app = URL(string: track.uri), UIApplication.shared.canOpenURL(app) {
            openURL(app)
        } else if let web = track.webURL {
            openURL(web)
        }
    }

    private func logIn() {
        Task {
            do {
                try await spotify.logIn(using: webAuth)
                message = nil
                await today.refresh()
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // やめた
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

/// 今日の一曲のプレイヤー（アプリの中で流す）。ラジオと同じ RadioPlayer を使う。
/// 2026年12月18日、持ち主の「毎回、Spotify に行って帰ってきたり、微妙」「シークバーもつけて」「楽曲の解説も出るように」で：
/// Spotify アプリが動いていれば（Premium）このアプリから操作して最後まで流し、眠っていれば起こさずに（アプリを行き来せず）
/// 埋め込みの試聴で流す。全部聴きたいときだけ「Spotify アプリで全部聴く」で一度起こす。下に曲の解説（AI が調べて書く）
private struct TodayTrackPlayer: View {
    let track: SpotifyTrack
    @StateObject private var player = RadioPlayer()
    @Environment(\.dismiss) private var dismiss
    /// シークバーを動かしている間の位置（0〜1）
    @State private var scrubbing: Double?
    @State private var about: String?
    @State private var aboutError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    Artwork(url: track.image, size: 150)
                        .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2)
                    VStack(spacing: 2) {
                        Text(track.name)
                            .font(.headline)
                            .foregroundStyle(Deck.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        Text(track.artist)
                            .font(.subheadline)
                            .foregroundStyle(Deck.print)
                            .lineLimit(1)
                    }
                    if let notice = player.notice {
                        Text(notice)
                            .font(.caption)
                            .foregroundStyle(Deck.print)
                            .multilineTextAlignment(.center)
                    }
                    seekBar
                    if player.onSpotify {
                        Button {
                            player.toggle()
                        } label: {
                            Image(systemName: player.isPaused ? "play.circle.fill" : "pause.circle.fill")
                                .font(.system(size: 52))
                                .foregroundStyle(Deck.orange)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(player.isPaused ? "再生" : "一時停止")
                        // どこで鳴っているか（この iPhone の Spotify アプリ）
                        Text("\(player.deviceName ?? "この iPhone") の Spotify アプリで再生中")
                            .font(.caption2)
                            .foregroundStyle(Deck.print)
                    } else {
                        // 試聴のときは、全部聴くボタンを Spotify のプレイヤーより上に目立たせる
                        // （2026年12月23日、Koki のスクショでは画面の下に隠れていて、試聴のまま終わっていた）
                        if player.canPlayFull {
                            Button {
                                player.playFull()
                            } label: {
                                Label("Spotify アプリで全部聴く", systemImage: "arrow.up.forward.app")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(Color.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Deck.orange))
                            }
                            .buttonStyle(.plain)
                            Text("Spotify アプリが閉じているので、いまは試聴（30 秒）です。ボタンで一度 Spotify アプリが開いて、最後まで流れます")
                                .font(.caption2)
                                .foregroundStyle(Deck.print)
                                .multilineTextAlignment(.center)
                        }
                        RadioPlayerView(player: player)
                            .frame(height: 80)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    aboutSection
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .background(Deck.body.ignoresSafeArea())
            .navigationTitle("今日の一曲")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .onAppear { player.play([track], from: 0, wake: false) }
        // 閉じたら止める（Spotify アプリで流しているときは、ラジオと同じく流し続ける）
        .onDisappear { player.stop() }
        .task(id: track.id) { await loadAbout() }
    }

    /// シークバー（動かして離すと、その位置へ飛ぶ）と、いまの位置・長さ
    private var seekBar: some View {
        VStack(spacing: 2) {
            Slider(value: Binding(get: { scrubbing ?? player.progress }, set: { scrubbing = $0 }), in: 0...1, onEditingChanged: { editing in
                if !editing, let value = scrubbing {
                    player.seek(to: value)
                    scrubbing = nil
                }
            })
            .tint(Deck.orange)
            .disabled(player.duration <= 0)
            HStack {
                Text(Self.clock((scrubbing ?? player.progress) * player.duration))
                Spacer()
                if !player.onSpotify && player.duration > 0 && player.duration < 40 {
                    Text("試聴")
                }
                Spacer()
                Text(Self.clock(player.duration))
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Deck.print)
        }
    }

    /// 曲の解説（書けなかったときは、欄ごと出さない。2026年12月21日、失敗のおわびの文がそのまま出ていた）
    @ViewBuilder
    private var aboutSection: some View {
        if aboutError == nil {
            aboutCard
        }
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("この曲について")
                .font(.caption.weight(.bold))
                .foregroundStyle(Deck.print)
            if let about {
                Text(about)
                    .font(.subheadline)
                    .foregroundStyle(Deck.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("AI が Web で調べて書いた解説です。まちがっていることもあります。")
                    .font(.caption2)
                    .foregroundStyle(Deck.print)
            } else {
                HStack(spacing: 8) {
                    ProgressView()
                    Text("調べています…").font(.footnote).foregroundStyle(Deck.print)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Deck.key))
    }

    private func loadAbout() async {
        aboutError = nil
        // つながらなかったときは、少し待ってもう一度だけ
        for attempt in 0..<2 {
            do {
                about = try await SongNotes.about(track)
                return
            } catch SongNotes.Failure.noInfo {
                break
            } catch {
                if attempt == 0 { try? await Task.sleep(for: .seconds(2)) }
            }
        }
        aboutError = "解説を書けませんでした"
    }

    private static func clock(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// 今日の一曲の解説（AI 先生のサーバーの /song。Claude が Web 検索で調べて書く）。曲ごとに端末に取っておき、2 回目からは聞かない
enum SongNotes {
    enum Failure: LocalizedError {
        case noServer, noInfo, server(String)
        var errorDescription: String? {
            switch self {
            case .noServer: return "解説のサーバーがまだ用意されていません"
            case .noInfo: return "この曲の解説は書けませんでした"
            case .server(let reason): return reason
            }
        }
    }

    /// 2026年12月21日に名前を変えた（前の控えには、失敗のおわびの文が解説として残っていたので、書き直させる）
    private static let key = "songNotes2"

    @MainActor
    static func about(_ track: SpotifyTrack) async throws -> String {
        var saved = UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:]
        if let text = saved[track.id] { return text }
        guard let cloud = HaikuTeacher.cloud else { throw Failure.noInfo }
        // 先生の URL（…/review）と同じサーバーの /song
        let url = cloud.url.deletingLastPathComponent().appendingPathComponent("song")
        var request = URLRequest(url: url, timeoutInterval: 120)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(cloud.token, forHTTPHeaderField: "x-app-token")
        request.httpBody = try JSONEncoder().encode(["name": track.name, "artist": track.artist])
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        struct Answer: Decodable { let about: String?; let error: String? }
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        if status == 404 || answer?.error == "no_info" || answer?.error == "refused" { throw Failure.noInfo }
        if status == 200, let text = answer?.about, !usable(text) { throw Failure.noInfo }
        guard status == 200, let text = answer?.about, !text.isEmpty else {
            DebugLog.add("今日の一曲：解説を読めなかった \(status) \(answer?.error ?? "")")
            throw Failure.server(answer?.error == "busy" ? "いま混んでいます。少ししてからもう一度どうぞ"
                                 : "解説を読めませんでした（\(status)）")
        }
        // 多くなりすぎないよう、60 曲分だけ取っておく（書けなかった曲は取っておかないので、次に開いたとき書き直す）
        if saved.count > 60 { saved = [:] }
        saved[track.id] = text
        UserDefaults.standard.set(saved, forKey: key)
        return text
    }

    /// 解説として出してよい文か（サーバーでも見ているが、念のため。失敗のおわびや、読む人へのお願いは出さない）
    private static func usable(_ text: String) -> Bool {
        !["NO_INFO", "検索ツール", "確かめられません", "教えてください"].contains { text.contains($0) }
    }
}
