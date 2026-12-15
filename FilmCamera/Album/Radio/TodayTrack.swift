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

/// アルバムのラジオの下の「今日の一曲」のカード。押すと Spotify でその曲を開く
struct TodayTrackCard: View {
    @ObservedObject private var today = TodayTrack.shared
    @ObservedObject private var spotify = SpotifyClient.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var message: String?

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
                open(track)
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
            .accessibilityLabel("今日の一曲：\(track.name)、\(track.artist)。Spotify で聴く")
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
