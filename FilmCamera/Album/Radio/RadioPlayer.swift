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
        webView.loadHTMLString(Self.html, baseURL: URL(string: "https://filmcamera.local/"))
    }

    /// 一覧の i 曲目から流す（そのあとは順番に）
    func play(_ tracks: [SpotifyTrack], from start: Int) {
        queue = tracks
        index = start
        load(current, play: true)
    }

    func toggle() {
        webView.evaluateJavaScript("toggle()")
    }

    func next() {
        guard let index, index + 1 < queue.count else { return }
        self.index = index + 1
        load(current, play: true)
    }

    func previous() {
        guard let index, index > 0 else { return }
        self.index = index - 1
        load(current, play: true)
    }

    func stop() {
        webView.evaluateJavaScript("pause()")
        index = nil
    }

    private func load(_ track: SpotifyTrack?, play: Bool) {
        guard let track else { return }
        lastPosition = 0
        lastDuration = 0
        progress = 0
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
            }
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
            RadioPlayerView(player: player)
                .frame(height: 80)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                Text("1 曲終わると次のリクエストへ")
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
}
