import Foundation
import SpotifyiOS

/// 眠っている Spotify アプリを起こして曲を流しはじめ、終わったら自動でこのアプリに戻ってくる（Spotify 公式の iOS SDK）。
/// 前は `spotify:` を開くだけで、Spotify アプリが開いたままになり、自分で戻ってくる必要があった（「自動で戻ってくるようにして」、2026年12月13日）。
/// SDK は起こすところだけに使い、曲の並び・一時停止・次へは Web API（SpotifyClient）で操作する。
/// Spotify の開発者サイトのアプリ設定で「iOS」を選び、このアプリの Bundle ID を登録しておく必要がある
@MainActor
enum SpotifyWaker {
    private static let remote: SPTAppRemote = {
        let configuration = SPTConfiguration(clientID: SpotifyClient.clientID,
                                             redirectURL: URL(string: SpotifyClient.redirectURI)!)
        return SPTAppRemote(configuration: configuration, logLevel: .error)
    }()

    private static var waiting: CheckedContinuation<Bool, Never>?

    /// Spotify アプリを起こして uri を流しはじめる。このアプリに戻ってきたら true（Spotify アプリが無い・断られたら false）
    static func wake(playing uri: String) async -> Bool {
        finish(false)
        return await withCheckedContinuation { continuation in
            waiting = continuation
            remote.authorizeAndPlayURI(uri) { started in
                Task { @MainActor in
                    if !started { finish(false) }
                }
            }
            // 戻ってこなかったとき（Spotify アプリで止まったまま）に待ち続けないよう、1 分で切り上げる
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(60))
                finish(false)
            }
        }
    }

    /// Spotify アプリから戻ってきたときの URL（filmcamera-radio://callback?...）。SDK のものなら true
    static func handle(_ url: URL) -> Bool {
        guard url.scheme == SpotifyClient.callbackScheme, waiting != nil,
              let parameters = remote.authorizationParametersFromURL(url) else { return false }
        if let error = parameters[SPTAppRemoteErrorDescriptionKey] {
            DebugLog.add("ラジオ：Spotify アプリが断った \(error)")
        }
        finish(parameters[SPTAppRemoteAccessTokenKey] != nil)
        return true
    }

    private static func finish(_ result: Bool) {
        waiting?.resume(returning: result)
        waiting = nil
    }
}
