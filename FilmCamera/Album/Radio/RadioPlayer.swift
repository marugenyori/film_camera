import SwiftUI
import WebKit

/// ラジオを流す係。Spotify の公式の埋め込みプレイヤー（Embed の iFrame API）をアプリの中の WebView に置き、
/// 曲を選ぶと流し、1 曲終わると次のリクエストへ進む。Spotify アプリには移らない。
/// Spotify の決まりで、ほかのアプリが音を直接流すことはできない。埋め込みは、プレイヤーで Spotify に
/// ログインしていない人には 30 秒の試聴になる（Premium でログインしていれば全部流れることがある）
@MainActor
final class RadioPlayer: NSObject, ObservableObject, WKScriptMessageHandler {
    /// 流している順番（ラジオの一覧と同じ並び）と、今の位置
    @Published private(set) var queue: [SpotifyTrack] = []
    @Published private(set) var index: Int?
    @Published private(set) var isPaused = true
    @Published private(set) var progress: Double = 0
    /// いまの位置と曲の長さ（秒）。シークバーに出す（試聴のときは試聴の長さ）
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0

    let webView: WKWebView
    private var ready = false
    private var pending: String?
    private var lastPosition: Double = 0
    private var lastDuration: Double = 0

    var current: SpotifyTrack? { index.flatMap { queue.indices.contains($0) ? queue[$0] : nil } }

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.isScrollEnabled = false
        super.init()
        configuration.userContentController.add(WeakHandler(self), name: "radio")
        load()
    }

    /// Spotify アプリで鳴らしている（フル再生）。iPhone の埋め込みプレイヤーは、Premium でログインしていても
    /// 試聴にしかならなかった（2026年12月13日、実機）ので、Premium の人は Spotify の再生の操作（Web API）で
    /// iPhone の Spotify アプリを鳴らす。アプリを閉じても Spotify アプリが流し続け、1 曲終わると次のリクエストへ
    @Published private(set) var onSpotify = false
    /// 鳴らし方の知らせ（Spotify アプリを起こしています… など）
    @Published var notice: String?
    private var poller: Task<Void, Never>?
    /// Spotify アプリで鳴らしている機器（操作のたびに名指しする）
    private var deviceID: String?
    /// その機器の名前（画面に「〇〇の Spotify で再生中」と出す）
    @Published private(set) var deviceName: String?
    /// Spotify アプリで鳴らしているときの、最後に分かった位置と、そのときの時刻（間は手元で進める）
    private var anchor: (position: Double, at: Date)?
    private var ticker: Task<Void, Never>?
    /// 眠っている Spotify アプリを起こしてよいか（ラジオ・「全部聴く」は起こす、今日の一曲は起こさない）
    private var wakeAllowed = true
    /// Spotify が「流している」と言うのに位置が進まなかった回数（3 秒ごと）
    private var stalls = 0
    private var lastReported: Double?

    private func load() {
        ready = false
        webView.loadHTMLString(Self.html, baseURL: URL(string: "https://open.spotify.com/"))
    }

    /// 一覧の i 曲目から流す（そのあとは順番に）。
    /// wake が false なら、Spotify アプリが眠っていても起こさない（アプリを行き来しない）で、アプリの中の試聴で流す
    /// （今日の一曲。持ち主の「毎回、Spotify に行って帰ってきたり、微妙」、2026年12月18日）
    func play(_ tracks: [SpotifyTrack], from start: Int, wake: Bool = true) {
        queue = tracks
        index = start
        wakeAllowed = wake
        let spotify = SpotifyClient.shared
        if spotify.isLoggedIn && spotify.canControl {
            Task { await playOnSpotify(from: start, wake: wake) }
        } else {
            load(current, play: true)
        }
    }

    /// 試聴で流しているときに、Spotify アプリで最後まで流す（眠っていれば一度だけ起こす）
    func playFull() {
        guard !onSpotify, let start = index else { return }
        let at = position
        wakeAllowed = true
        Task { await playOnSpotify(from: start, wake: true, at: at) }
    }

    /// Spotify アプリで全部流せるか（Premium でログインしている）
    var canPlayFull: Bool { SpotifyClient.shared.isLoggedIn && SpotifyClient.shared.canControl }

    func toggle() {
        guard onSpotify else {
            webView.evaluateJavaScript("toggle()")
            return
        }
        let wasPaused = isPaused
        isPaused.toggle()
        if wasPaused {
            anchor = (position, Date())
            lastReported = nil
            stalls = 0
        }
        Task {
            do {
                if wasPaused {
                    try await SpotifyClient.shared.resume(deviceID: deviceID)
                } else {
                    try await SpotifyClient.shared.pause(deviceID: deviceID)
                }
            } catch SpotifyClient.Failure.server(404) where wasPaused {
                // Spotify が鳴らす機器を見失った（Spotify アプリが止まっていた）。同じ曲を、止めたところから流し直す
                await restart()
            } catch SpotifyClient.Failure.server(404) {
                // もう止まっている
                isPaused = true
            } catch {
                notice = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// 0〜1 の位置へ飛ぶ（シークバー）
    func seek(to fraction: Double) {
        guard duration > 0 else { return }
        let target = min(max(fraction, 0), 1) * duration
        position = target
        progress = target / duration
        if onSpotify {
            anchor = (target, Date())
            lastReported = nil
            stalls = 0
            Task {
                do {
                    try await SpotifyClient.shared.seek(toMs: Int(target * 1000), deviceID: deviceID)
                } catch SpotifyClient.Failure.server(404) {
                    await restart()
                } catch {
                    notice = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        } else {
            webView.evaluateJavaScript("seek(\(target))")
        }
    }

    /// Spotify アプリが眠っていて鳴らないとき。起こしてよければ一度だけ起こして流し直し、そうでなければアプリの中の試聴へ
    private func recoverFromStall() async {
        DebugLog.add("今日の一曲・ラジオ：Spotify の位置が進まない（眠っている）")
        guard wakeAllowed, let track = current else {
            fallBackToPreview("iPhone の Spotify アプリが眠っていたので、試聴で流しています。全部聴くときは下のボタンで")
            return
        }
        notice = "Spotify アプリを起こしています…（すぐ戻ってきます）"
        guard await SpotifyWaker.wake(playing: track.uri) else {
            fallBackToPreview("Spotify アプリを起こせなかったので、試聴で流します")
            return
        }
        await restart()
    }

    /// Spotify アプリで、いまの曲をいまの位置から流し直す。だめなら試聴に切りかえる
    private func restart() async {
        guard let device = (try? await pickDevice()) ?? deviceID, let start = index else {
            fallBackToPreview("Spotify アプリが見つからなかったので、試聴で流します")
            return
        }
        do {
            try await SpotifyClient.shared.startPlayback(uris: queue.map(\.uri), offset: start, deviceID: device,
                                                         positionMs: Int(position * 1000))
            deviceID = device
            isPaused = false
            anchor = (position, Date())
            stalls = 0
            lastReported = nil
            notice = nil
        } catch {
            DebugLog.add("今日の一曲：流し直せなかった \(error)")
            fallBackToPreview("Spotify アプリで流せなかったので、試聴で流します")
        }
    }

    private func fallBackToPreview(_ message: String) {
        // Spotify アプリがあとから鳴りだして二重にならないよう、止めておく
        if let deviceID { Task { try? await SpotifyClient.shared.pause(deviceID: deviceID) } }
        onSpotify = false
        poller?.cancel()
        ticker?.cancel()
        notice = message
        load(current, play: true)
    }

    func next() {
        guard let index, index + 1 < queue.count else { return }
        self.index = index + 1
        if onSpotify {
            Task { try? await SpotifyClient.shared.skipNext() }
        } else {
            load(current, play: true)
        }
    }

    func previous() {
        guard let index, index > 0 else { return }
        self.index = index - 1
        if onSpotify {
            Task { try? await SpotifyClient.shared.skipPrevious() }
        } else {
            load(current, play: true)
        }
    }

    /// ラジオの画面を閉じたとき。Spotify アプリで鳴らしているときは、止めずに流し続ける（見張りだけやめる）
    func stop() {
        poller?.cancel()
        poller = nil
        ticker?.cancel()
        ticker = nil
        if !onSpotify {
            webView.evaluateJavaScript("pause()")
            index = nil
        }
    }

    // MARK: Spotify アプリで鳴らす（Premium）

    private func playOnSpotify(from start: Int, wake: Bool = true, at seconds: Double = 0) async {
        do {
            var device = try await pickDevice()
            if device == nil && !wake {
                // 起こさない（アプリを行き来しない）。アプリの中の試聴で流す
                notice = nil
                load(current, play: true)
                return
            }
            if device == nil, let track = current {
                // Spotify アプリが眠っていると機器に出てこないので、公式の SDK で起こす（流しはじめて、自動でこのアプリに戻る）
                notice = "Spotify アプリを起こしています…（すぐ戻ってきます）"
                guard await SpotifyWaker.wake(playing: track.uri) else {
                    notice = "Spotify アプリを起こせませんでした。試聴で流します"
                    load(current, play: true)
                    return
                }
                notice = "つないでいます…"
                for _ in 0..<10 {
                    try? await Task.sleep(for: .seconds(1.5))
                    device = try await pickDevice()
                    if device != nil { break }
                }
            }
            guard let device else {
                notice = "Spotify アプリが見つかりませんでした。試聴で流します"
                load(current, play: true)
                return
            }
            try await SpotifyClient.shared.startPlayback(uris: queue.map(\.uri), offset: start, deviceID: device,
                                                         positionMs: Int(seconds * 1000))
            webView.evaluateJavaScript("pause()", completionHandler: nil)
            deviceID = device
            onSpotify = true
            isPaused = false
            position = seconds
            duration = 0
            anchor = (seconds, Date())
            stalls = 0
            lastReported = nil
            notice = nil
            watch()
        } catch SpotifyClient.Failure.notAllowed {
            notice = "フル再生は Spotify Premium の人だけです。試聴で流します"
            load(current, play: true)
        } catch {
            DebugLog.add("ラジオ：Spotify アプリで流せなかった \(error)")
            // 起こさない流し方では、知らせを出さずに試聴へ（Spotify アプリが止まっていると 404 になる）
            notice = wake ? "Spotify アプリで流せませんでした。試聴で流します" : nil
            load(current, play: true)
        }
    }

    /// この iPhone の Spotify アプリ（種類が Smartphone のもの。いま鳴っているものを先に）。
    /// 前は見つからないとき「いま鳴っている機器」や一覧の最初（パソコン・スピーカーなど）を選んでいて、
    /// 画面ではフルで進んでいるのに、iPhone からは聞こえないことがあった（2026年12月21日、「音楽もフルで聴けない」）
    private func pickDevice() async throws -> String? {
        let list = try await SpotifyClient.shared.devices().filter { $0.type == "Smartphone" && $0.id != nil }
        let device = list.first { $0.is_active } ?? list.first
        deviceName = device?.name
        return device?.id
    }

    /// 画面を開いているあいだ、Spotify アプリで流れている曲と位置を見る
    private func watch() {
        poller?.cancel()
        poller = Task { [weak self] in
            while !Task.isCancelled {
                let answer: SpotifyClient.Playback??
                do { answer = .some(try await SpotifyClient.shared.playback()) } catch { answer = nil }
                guard let self else { return }
                // 何も流れていない（Spotify アプリが止まった・ほかの機器に移った）ら、止まったと出す（問い合わせの失敗は数えない）
                if case .some(.none) = answer { self.isPaused = true }
                if case .some(.some(let playback)) = answer {
                    // 「流している」のに位置が進まない：iPhone の Spotify アプリが眠っていて、操作を受けても鳴っていない
                    // （2026年12月21日、「音楽もフルで聴けない」：0:05 のまま進まなかった）
                    if playback.isPlaying, let last = self.lastReported, playback.progress - last < 1000 {
                        self.stalls += 1
                    } else {
                        self.stalls = 0
                    }
                    self.lastReported = playback.progress
                    if self.stalls >= 2 {
                        self.stalls = 0
                        await self.recoverFromStall()
                        if !self.onSpotify { return }
                        try? await Task.sleep(for: .seconds(3))
                        continue
                    }
                    self.isPaused = !playback.isPlaying
                    if playback.duration > 0 {
                        self.duration = playback.duration / 1000
                        self.position = playback.progress / 1000
                        self.progress = min(max(playback.progress / playback.duration, 0), 1)
                        self.anchor = (self.position, Date())
                    }
                    if let id = playback.trackID, let at = self.queue.firstIndex(where: { $0.id == id }) { self.index = at }
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
        // 問い合わせの間（3 秒）も、シークバーが止まって見えないよう手元で進める
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, self.onSpotify, !self.isPaused, let anchor = self.anchor, self.duration > 0 else { continue }
                self.position = min(anchor.position + Date().timeIntervalSince(anchor.at), self.duration)
                self.progress = self.position / self.duration
            }
        }
    }

    private func load(_ track: SpotifyTrack?, play: Bool) {
        guard let track else { return }
        lastPosition = 0
        lastDuration = 0
        progress = 0
        position = 0
        duration = 0
        let call = "load('\(track.uri)', \(play))"
        if ready {
            webView.evaluateJavaScript(call)
        } else {
            pending = call
        }
    }

    // MARK: プレイヤーからの知らせ

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        let paused = body["paused"] as? Bool ?? true
        let position = (body["position"] as? NSNumber)?.doubleValue ?? 0
        let duration = (body["duration"] as? NSNumber)?.doubleValue ?? 0
        handle(type: type, paused: paused, position: position, duration: duration)
    }

    private func handle(type: String, paused: Bool, position: Double, duration: Double) {
        switch type {
        case "ready":
            ready = true
            if let pending { webView.evaluateJavaScript(pending) }
            pending = nil
        case "update":
            // 最後まで流れて止まったら、次の曲へ（埋め込みは終わると先頭に戻って止まる）
            let ended = paused && lastDuration > 0 && !isPaused
                && (lastPosition >= lastDuration - 1500 || (position == 0 && lastPosition > 1000))
            isPaused = paused
            if duration > 0 {
                progress = min(max(position / duration, 0), 1)
                lastDuration = duration
                self.duration = duration / 1000
            }
            self.position = position / 1000
            lastPosition = position
            if ended { next() }
        default:
            break
        }
    }

    private static let html = """
    <!doctype html><html><head>
    <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
    <style>html,body{margin:0;padding:0;background:transparent;overflow:hidden}</style>
    </head><body><div id="embed"></div>
    <script>
    let API = null, ctl = null;
    function post(m){ window.webkit.messageHandlers.radio.postMessage(m); }
    window.onSpotifyIframeApiReady = (a) => { API = a; post({ type: 'ready' }); };
    function listen(c){
      c.addListener('playback_update', (e) => post({ type: 'update', paused: e.data.isPaused,
        position: e.data.position, duration: e.data.duration }));
    }
    function load(uri, play){
      if(!API) return;
      if(!ctl){
        API.createController(document.getElementById('embed'), { uri: uri, width: '100%', height: 80 },
          (c) => { ctl = c; listen(c); if(play){ setTimeout(() => c.play(), 700); } });
        return;
      }
      ctl.loadUri(uri);
      if(play){ setTimeout(() => ctl.play(), 700); }
    }
    function toggle(){ if(ctl) ctl.togglePlay(); }
    function pause(){ if(ctl) ctl.pause(); }
    function seek(s){ if(ctl) ctl.seek(s); }
    </script>
    <script src="https://open.spotify.com/embed/iframe-api/v1" async></script>
    </body></html>
    """
}

/// WebView が RadioPlayer を強く持ち続けないための仲立ち
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var target: (any WKScriptMessageHandler)?
    init(_ target: any WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}

/// 埋め込みプレイヤーを画面に置く
struct RadioPlayerView: UIViewRepresentable {
    let player: RadioPlayer

    func makeUIView(context: Context) -> WKWebView { player.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

/// ラジオの画面の下に出る、いま流れている曲の帯（Spotify のプレイヤー＋前・次）
struct RadioPlayerBar: View {
    @ObservedObject var player: RadioPlayer

    var body: some View {
        VStack(spacing: 8) {
            if let notice = player.notice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(Deck.print)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if player.onSpotify, let track = player.current {
                spotifyBar(track)
            } else {
                RadioPlayerView(player: player)
                    .frame(height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            HStack(spacing: 18) {
                Button {
                    player.previous()
                } label: {
                    Image(systemName: "backward.fill")
                }
                .disabled((player.index ?? 0) == 0)
                Text(player.index.map { "\($0 + 1) / \(player.queue.count)" } ?? "")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Deck.print)
                Button {
                    player.next()
                } label: {
                    Image(systemName: "forward.fill")
                }
                .disabled((player.index ?? 0) + 1 >= player.queue.count)
                Spacer()
                Text(player.onSpotify ? "Spotify アプリでフル再生中" : "1 曲終わると次のリクエストへ")
                    .font(.caption2)
                    .foregroundStyle(Deck.print)
            }
            .font(.subheadline)
            .foregroundStyle(Deck.ink)
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(Deck.body.ignoresSafeArea())
        .overlay(alignment: .top) { Rectangle().fill(.black.opacity(0.08)).frame(height: 1) }
    }

    /// Spotify アプリで鳴らしているときの帯（ジャケット・曲名・進み具合・再生と一時停止）
    private func spotifyBar(_ track: SpotifyTrack) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: track.image.flatMap(URL.init(string:))) { image in
                image.resizable().scaledToFill()
            } placeholder: {
                Deck.display
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(track.name)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Deck.ink)
                    .lineLimit(1)
                Text(track.artist)
                    .font(.caption)
                    .foregroundStyle(Deck.print)
                    .lineLimit(1)
                ProgressView(value: player.progress)
                    .tint(Deck.orange)
            }
            Button {
                player.toggle()
            } label: {
                Image(systemName: player.isPaused ? "play.circle.fill" : "pause.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(Deck.orange)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPaused ? "再生" : "一時停止")
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Deck.key))
    }
}
