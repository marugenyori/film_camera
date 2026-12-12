import AuthenticationServices
import SwiftUI

/// ラジオの帯（アルバムの黒い窓の下）。いちばん新しいリクエストを出し、押すとラジオの画面
struct RadioStrip: View {
    @ObservedObject var store: AlbumStore
    /// 左右に 16 の余白をつける（横に今日の一枚を並べるときは false）
    var inset = true
    @State private var showing = false

    var body: some View {
        let latest = store.radioPosts.first
        Button {
            showing = true
        } label: {
            HStack(spacing: 12) {
                Artwork(url: latest?.post.track.image, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text("RADIO")
                        .font(.caption2.weight(.bold).monospaced())
                        .foregroundStyle(Deck.print)
                    if let latest {
                        Text(latest.post.track.name)
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Deck.ink)
                            .lineLimit(1)
                        Text("\(latest.post.track.artist)　DJ \(store.name(of: latest.reaction))")
                            .font(.caption)
                            .foregroundStyle(Deck.print)
                            .lineLimit(1)
                    } else {
                        Text("まだリクエストがありません")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Deck.ink)
                        Text("Spotify の曲を、みんなで持ち寄る")
                            .font(.caption)
                            .foregroundStyle(Deck.print)
                    }
                }
                Spacer(minLength: 0)
                if store.radioPosts.count > 1 {
                    Text("\(store.radioPosts.count) 曲")
                        .font(.caption.monospacedDigit().weight(.semibold))
                        .foregroundStyle(Deck.print)
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Deck.print)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Deck.key)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, inset ? 16 : 0)
        // 通知をタップしたとき：ラジオを開く
        .task(id: store.jump) {
            guard store.jump == "radio" else { return }
            store.jump = nil
            showing = true
        }
        .sheet(isPresented: $showing) {
            RadioSheet(store: store)
        }
    }
}

/// ジャケットの画像（読み込み中・無しのときは黒い四角）
private struct Artwork: View {
    let url: String?
    let size: CGFloat

    var body: some View {
        AsyncImage(url: url.flatMap(URL.init(string:))) { image in
            image.resizable().scaledToFill()
        } placeholder: {
            ZStack {
                Deck.display
                Image(systemName: "music.note").foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// ラジオの画面：リクエストの一覧（押すと Spotify で聴く）、リクエストする、自分の Spotify にプレイリストを作る
struct RadioSheet: View {
    @ObservedObject var store: AlbumStore
    @ObservedObject private var spotify = SpotifyClient.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var webAuth
    @StateObject private var player = RadioPlayer()
    @State private var requesting = false
    @State private var busy = false
    @State private var message: String?
    @State private var webLogin = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    account
                    fullPlay
                    HStack(spacing: 10) {
                        Button {
                            requesting = true
                        } label: {
                            Label("リクエストする", systemImage: "plus")
                        }
                        .buttonStyle(RadioKeyStyle(lit: true))
                        .disabled(!spotify.isLoggedIn)
                        Button {
                            makePlaylist()
                        } label: {
                            Label("プレイリストにする", systemImage: "music.note.list")
                        }
                        .buttonStyle(RadioKeyStyle(lit: false))
                        .disabled(!spotify.isLoggedIn || store.radioPosts.isEmpty || busy)
                    }
                    if let message {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(Deck.print)
                    }
                    if store.radioPosts.isEmpty {
                        Text("まだリクエストがありません。Spotify にログインして、最初の一曲をどうぞ。")
                            .font(.footnote)
                            .foregroundStyle(Deck.print)
                            .padding(.top, 20)
                    }
                    ForEach(Array(store.radioPosts.enumerated()), id: \.element.reaction.id) { offset, item in
                        row(item.reaction, item.post, at: offset)
                    }
                }
                .padding(16)
            }
            .background(Deck.body.ignoresSafeArea())
            .navigationTitle("ラジオ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .sheet(isPresented: $requesting) {
                RadioRequestSheet(store: store)
            }
            .sheet(isPresented: $webLogin) {
                NavigationStack {
                    SpotifyWebLoginView {
                        webLogin = false
                        Task { await player.reloadAfterLogin() }
                    }
                    .ignoresSafeArea(edges: .bottom)
                    .navigationTitle("Spotify にログイン")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("閉じる") {
                                webLogin = false
                                Task { await player.reloadAfterLogin() }
                            }
                        }
                    }
                }
            }
            // いま流れている曲のプレイヤー（Spotify の埋め込み。アプリの中で流れる）
            .safeAreaInset(edge: .bottom) {
                if player.index != nil {
                    RadioPlayerBar(player: player)
                }
            }
            .onDisappear { player.stop() }
        }
    }

    /// プレイヤーのフル再生（プレイヤー側の Spotify にログインしていれば、Premium の人は全部流れる）。
    /// リクエスト用のログイン（Web API）とは別に、プレイヤー（埋め込み）にもログインがいる
    private var fullPlay: some View {
        HStack(spacing: 10) {
            Image(systemName: player.webLoggedIn ? "music.note" : "music.note.list")
                .foregroundStyle(player.webLoggedIn ? Deck.orange : Deck.print)
            Text(player.webLoggedIn ? "フル再生：オン（Premium なら最後まで流れます）" : "いまは 30 秒の試聴。Premium の人は、プレイヤーにログインするとフルで聴けます")
                .font(.footnote)
                .foregroundStyle(Deck.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if !player.webLoggedIn {
                Button("ログイン") { webLogin = true }
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Deck.orange)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Deck.key))
    }

    /// Spotify のログインの状態
    @ViewBuilder
    private var account: some View {
        HStack(spacing: 10) {
            Image(systemName: "dot.radiowaves.left.and.right")
                .foregroundStyle(spotify.isLoggedIn ? Deck.orange : Deck.print)
            if !SpotifyClient.isConfigured {
                Text("Spotify とのつなぎの準備がまだです（持ち主の設定が必要）。曲を聴くことはできます。")
                    .font(.footnote)
                    .foregroundStyle(Deck.print)
            } else if spotify.isLoggedIn {
                Text("Spotify：\(spotify.displayName ?? "ログイン中")")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Deck.ink)
                Spacer()
                Button("ログアウト") { spotify.logOut() }
                    .font(.footnote)
                    .foregroundStyle(Deck.print)
            } else {
                Text("リクエストするには Spotify にログイン")
                    .font(.footnote)
                    .foregroundStyle(Deck.ink)
                Spacer()
                Button("ログイン") { logIn() }
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Deck.orange)
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Deck.key))
    }

    private func row(_ reaction: AlbumReaction, _ post: AlbumStore.RadioPost, at offset: Int) -> some View {
        let playing = player.index == offset && player.current?.id == post.track.id
        return Button {
            // アプリの中のプレイヤーで、この曲から順番に流す
            player.play(store.radioPosts.map(\.post.track), from: offset)
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Artwork(url: post.track.image, size: 56)
                VStack(alignment: .leading, spacing: 3) {
                    Text(post.track.name)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(Deck.ink)
                        .lineLimit(2)
                    Text(post.track.artist)
                        .font(.caption)
                        .foregroundStyle(Deck.print)
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text("DJ \(store.name(of: reaction))")
                            .font(.caption2.weight(.bold))
                        Text(reaction.createdAt.formatted(.dateTime.month().day().hour().minute()))
                            .font(.caption2.monospacedDigit())
                    }
                    .foregroundStyle(Deck.print)
                    if !post.comment.isEmpty {
                        Text("「\(post.comment)」")
                            .font(.footnote)
                            .foregroundStyle(Deck.ink)
                            .padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: playing ? "speaker.wave.2.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Deck.orange)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Deck.key)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let url = post.track.webURL {
                Button {
                    openURL(url)
                } label: {
                    Label("Spotify アプリで開く", systemImage: "arrow.up.right.square")
                }
            }
            if store.canDelete(reaction) {
                Button(role: .destructive) {
                    Task { await store.removeReaction(reaction) }
                } label: {
                    Label("リクエストを消す", systemImage: "trash")
                }
            }
        }
        .accessibilityLabel("\(post.track.name)、\(post.track.artist)。DJ \(store.name(of: reaction))。押すとここで流す")
    }

    private func logIn() {
        Task {
            do {
                try await spotify.logIn(using: webAuth)
                message = nil
            } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
                // やめた
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    /// 集まった曲で、自分の Spotify に非公開のプレイリストを作って開く
    private func makePlaylist() {
        busy = true
        message = "プレイリストを作っています…"
        Task {
            defer { busy = false }
            var seen = Set<String>()
            let tracks = store.radioPosts.reversed().map(\.post.track).filter { seen.insert($0.id).inserted }
            let title = "\(store.selected?.title ?? "アルバム") ラジオ"
            do {
                if let url = try await spotify.makePlaylist(name: title,
                                                            description: "フィルムカメラの共有アルバムのラジオ（\(tracks.count) 曲）",
                                                            tracks: tracks) {
                    message = "「\(title)」を作りました"
                    openURL(url)
                } else {
                    message = "「\(title)」を作りました（Spotify で見てください）"
                }
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

/// 一曲リクエストする：いま聴いている曲・最近聴いた曲・検索から選んで、DJ のひとことを添える
private struct RadioRequestSheet: View {
    @ObservedObject var store: AlbumStore
    @ObservedObject private var spotify = SpotifyClient.shared
    @Environment(\.dismiss) private var dismiss
    @State private var source: Source = .now
    @State private var tracks: [SpotifyTrack] = []
    @State private var query = ""
    @State private var picked: SpotifyTrack?
    @State private var comment = ""
    @State private var loading = false
    @State private var message: String?
    @State private var playlists: [SpotifyPlaylist] = []
    @State private var openedPlaylist: SpotifyPlaylist?
    @Environment(\.webAuthenticationSession) private var webAuth

    enum Source: String, CaseIterable {
        case now = "いま"
        case recent = "最近"
        case library = "ライブラリ"
        case search = "さがす"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Picker("どこから", selection: $source) {
                    ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if source == .search {
                    TextField("曲名・アーティスト", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .submitLabel(.search)
                        .onSubmit { Task { await load() } }
                }
                if let picked {
                    pickedCard(picked)
                } else if source == .library && !spotify.canReadLibrary {
                    VStack(spacing: 10) {
                        Text("ライブラリを見るには、Spotify にログインし直してください（見てよい範囲が増えたため）")
                            .font(.footnote)
                            .foregroundStyle(Deck.print)
                            .multilineTextAlignment(.center)
                        Button("ログインし直す") { relogin() }
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Deck.orange)
                    }
                    .padding(20)
                } else {
                    if source == .library { libraryHeader }
                    list
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(Deck.print)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(Deck.body.ignoresSafeArea())
            .navigationTitle("リクエスト")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
            }
        }
        .task(id: source) { await load() }
    }

    private var list: some View {
        ScrollView {
            VStack(spacing: 8) {
                if loading { ProgressView().padding(20) }
                if !loading && tracks.isEmpty {
                    Text(source == .now ? "いま Spotify で何も流れていません" : source == .search ? "曲名を入れて検索してください" : "見つかりませんでした")
                        .font(.footnote)
                        .foregroundStyle(Deck.print)
                        .padding(20)
                }
                ForEach(tracks) { track in
                    Button {
                        picked = track
                    } label: {
                        HStack(spacing: 10) {
                            Artwork(url: track.image, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(track.name).font(.subheadline.weight(.semibold)).foregroundStyle(Deck.ink).lineLimit(1)
                                Text(track.artist).font(.caption).foregroundStyle(Deck.print).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Deck.key))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// ライブラリ：お気に入りの曲と、自分のプレイリスト（押すと中の曲）
    private var libraryHeader: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                libraryChip("お気に入り", isOn: openedPlaylist == nil) {
                    openedPlaylist = nil
                    Task { await load() }
                }
                ForEach(playlists) { playlist in
                    libraryChip(playlist.name, isOn: openedPlaylist == playlist) {
                        openedPlaylist = playlist
                        Task { await load() }
                    }
                }
            }
        }
    }

    private func libraryChip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.bold))
                .lineLimit(1)
                .foregroundStyle(isOn ? Color.white : Deck.ink)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Capsule().fill(isOn ? Deck.orange : Deck.key))
        }
        .buttonStyle(.plain)
    }

    private func relogin() {
        Task {
            do {
                try await spotify.logIn(using: webAuth)
                await load()
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func pickedCard(_ track: SpotifyTrack) -> some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                Artwork(url: track.image, size: 72)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.name).font(.headline).foregroundStyle(Deck.ink).lineLimit(2)
                    Text(track.artist).font(.subheadline).foregroundStyle(Deck.print).lineLimit(1)
                }
                Spacer(minLength: 0)
                Button("えらびなおす") { picked = nil }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Deck.print)
            }
            TextField("DJ のひとこと（なくてもOK）", text: $comment, axis: .vertical)
                .lineLimit(1...3)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Deck.key))
            Button {
                send(track)
            } label: {
                Label("リクエストする", systemImage: "dot.radiowaves.left.and.right")
            }
            .buttonStyle(RadioKeyStyle(lit: true))
            .disabled(loading)
        }
    }

    private func load() async {
        message = nil
        loading = true
        defer { loading = false }
        do {
            switch source {
            case .now: tracks = try await spotify.nowPlaying().map { [$0] } ?? []
            case .recent: tracks = try await spotify.recentlyPlayed()
            case .search: tracks = query.isEmpty ? [] : try await spotify.search(query)
            case .library:
                guard spotify.canReadLibrary else { tracks = []; return }
                if playlists.isEmpty { playlists = (try? await spotify.myPlaylists()) ?? [] }
                if let openedPlaylist {
                    tracks = try await spotify.playlistTracks(openedPlaylist)
                } else {
                    tracks = try await spotify.savedTracks()
                }
            }
        } catch {
            tracks = []
            message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func send(_ track: SpotifyTrack) {
        loading = true
        Task {
            let ok = await store.postRadio(track, comment: comment)
            loading = false
            if ok { dismiss() } else { message = store.status ?? "リクエストできませんでした" }
        }
    }
}

/// カメラのキーと同じ、押すと沈む四角いキー（lit はオレンジ）
private struct RadioKeyStyle: ButtonStyle {
    let lit: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(lit ? Color.white : Deck.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(lit ? Deck.orange : Deck.key)
                .shadow(color: .black.opacity(pressed ? 0 : 0.22), radius: 0, x: 0, y: pressed ? 0 : 2))
            .offset(y: pressed ? 2 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.snappy(duration: 0.08), value: pressed)
    }
}
