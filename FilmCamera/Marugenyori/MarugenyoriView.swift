import SwiftUI
import WebKit

/// archive（雑誌）：持ち主（マルゲニョリ）が X でいいねしたものを、1 件ずつ深掘りして雑誌のように見せる。
/// アルバムの下の段の「雑誌」のボタン（カメラ・ゲーム・シール帳と並ぶ）から開く。
/// 持ち主の「マルゲニョリではなくて、archive ってタイトルにして」「あくまで、購入を勧めるものではなくて、いいねしたものをふかぼるはなしね」
/// 「ものじゃなくても、関連イベントや、背景などに feature して」「フィギュアみて、フィギュア飾る棚を紹介するのはおかしい」（2026年12月15日）で、
/// いいねそのものの記事だけの雑誌にした。おすすめの品・値段・お店のボタン・手に入る所は出さない。
/// 号は月ごと（持ち主の「月ごとにまとめるようにして」「縦に長すぎるよ」「サイドバーとかつけて」）。画面には 1 つの号だけを出し、
/// 左上のボタンで開くサイドバー（号の一覧だけ）から、ほかの号へ飛ぶ。号の下の「前の号／次の号」でもめくれる。
/// いいねした日の記録は無いので、号はツイートの投稿月で分ける（データに issue_month・issue_title があればそれを使う）。
/// 見た目は 456 の雑誌のまま（明朝の見出し・号ごとの色・大きな写真）。シール帳・ひみつのゲームと同じ「別の世界」なので docs/DESIGN.md の 6 色の決まりは当てはめない。
/// 写真は image_url を MagImageLoader で読み、載せる大きさに縮めて端末のキャッシュにだけ置く（アプリにも GitHub にも画像は入れない）。
/// 号を開くと、その号と前後の号の写真を先に読む。写真が無い記事は号の色の斜め線の地に題名と「写真なし」。
struct MarugenyoriView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var content = MagContent.shared
    private var archive: MarugenyoriLikes.Archive { content.archive }
    @State private var selectedID: String?
    @State private var showingSidebar = false
    @State private var path = NavigationPath()
    @State private var scrollToTop = 0
    @AppStorage("magazine.gestureHintShown") private var hintShown = false
    @State private var showingHint = false

    private var selected: MarugenyoriLikes.Issue? {
        archive.issues.first { $0.id == selectedID } ?? archive.issues.first
    }

    /// 開いている号の写真（ツイートの写真を先に、無ければ image_url）を先に読み、続けて前後の号も読んでおく。GIF は記事で読むので除く
    private func prefetch() async {
        guard let current = selected,
              let index = archive.issues.firstIndex(where: { $0.id == current.id }) else { return }
        await Self.prefetch(current)
        var neighbours: [MarugenyoriLikes.Issue] = []
        if index + 1 < archive.issues.count { neighbours.append(archive.issues[index + 1]) }
        if index > 0 { neighbours.append(archive.issues[index - 1]) }
        for issue in neighbours {
            if Task.isCancelled { return }
            await Self.prefetch(issue)
        }
    }

    private static func prefetch(_ issue: MarugenyoriLikes.Issue) async {
        let lead = IssuePage.lead(of: issue)
        await withTaskGroup(of: Void.self) { group in
            for like in issue.likes.prefix(16) {
                group.addTask(priority: .utility) {
                    let size: MagImageLoader.Size = like.id == lead?.id ? .lead : .card
                    for (url, _) in await like.photoCandidates(allowGIF: false)
                    where await MagImageLoader.shared.image(url, size: size) != nil { break }
                }
            }
        }
    }

    private func color(for issue: MarugenyoriLikes.Issue) -> Color {
        Mag.palette[issue.order % Mag.palette.count]
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("top")
                        masthead
                        if let issue = selected {
                            IssuePage(issue: issue, color: color(for: issue))
                            pager(for: issue, proxy: proxy)
                        }
                        colophon
                    }
                }
                .background(Mag.paper.ignoresSafeArea())
                .onChange(of: selectedID) { _, _ in
                    proxy.scrollTo("top", anchor: .top)
                }
                .onChange(of: scrollToTop) { _, _ in
                    withAnimation(.snappy) { proxy.scrollTo("top", anchor: .top) }
                }
                .simultaneousGesture(issueSwipe)
                .task(id: selected?.id) { await prefetch() }
                .task { await content.refresh() }
            }
            .overlay { sidebar }
            .overlay(alignment: .bottom) { hint }
            .onAppear {
                if !hintShown {
                    hintShown = true
                    withAnimation(.easeOut.delay(0.6)) { showingHint = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 7) {
                        withAnimation(.easeIn) { showingHint = false }
                    }
                }
            }
            .navigationDestination(for: MarugenyoriLikes.Like.self) { like in
                if let issue = archive.issue(of: like) {
                    let order = IssuePage.order(of: issue)
                    let index = order.firstIndex(of: like) ?? 0
                    LikeArticle(like: like, issue: issue, color: color(for: issue),
                                previous: index > 0 ? order[index - 1] : nil,
                                next: index + 1 < order.count ? order[index + 1] : nil) { other in
                        // 前後の記事へ：いまの記事と入れ替える（戻ると号へ）
                        var plain = Transaction()
                        plain.disablesAnimations = true
                        withTransaction(plain) {
                            if !path.isEmpty { path.removeLast() }
                            path.append(other)
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        withAnimation(.snappy) { showingSidebar.toggle() }
                    } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel("号の一覧")
                    .keyboardShortcut("l", modifiers: .command)
                }
                ToolbarItem(placement: .principal) {
                    // 号の名前を押すと号の先頭へ
                    Button { scrollToTop += 1 } label: {
                        Text(selected?.title ?? "archive")
                            .font(Mag.mincho(15, relativeTo: .headline))
                            .foregroundStyle(Mag.ink)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("号の先頭へ")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("閉じる") { dismiss() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Mag.paper, for: .navigationBar)
        }
        .preferredColorScheme(.light)
        .tint(Mag.ink)
    }

    // MARK: 題字

    private var masthead: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .lastTextBaseline) {
                Text("archive")
                    .font(.system(size: 44, weight: .black, design: .serif))
                    .tracking(-1)
                    .lineLimit(1)
                Spacer()
                Text("いいねの深掘り")
                    .font(Mag.mincho(13, relativeTo: .footnote))
            }
            Rectangle().fill(Mag.ink).frame(height: 2).padding(.top, 4)
        }
        .foregroundStyle(Mag.ink)
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 12)
    }

    // MARK: 前の号・次の号

    private func pager(for issue: MarugenyoriLikes.Issue, proxy: ScrollViewProxy) -> some View {
        let index = archive.issues.firstIndex { $0.id == issue.id } ?? 0
        let newer = index > 0 ? archive.issues[index - 1] : nil
        let older = index + 1 < archive.issues.count ? archive.issues[index + 1] : nil
        return HStack(spacing: 12) {
            if let older {
                pageButton("前の号", older.title, systemImage: "chevron.left", leading: true) { open(older) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
            } else {
                Spacer().frame(maxWidth: .infinity)
            }
            if let newer {
                pageButton("次の号", newer.title, systemImage: "chevron.right", leading: false) { open(newer) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
            } else {
                Spacer().frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    private func pageButton(_ caption: String, _ title: String, systemImage: String, leading: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if leading { Image(systemName: systemImage).font(.footnote.weight(.bold)) }
                VStack(alignment: leading ? .leading : .trailing, spacing: 2) {
                    Text(caption)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Mag.gray)
                    Text(title)
                        .font(Mag.mincho(15, relativeTo: .subheadline))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                if !leading { Image(systemName: systemImage).font(.footnote.weight(.bold)) }
            }
            .foregroundStyle(Mag.ink)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Mag.ink.opacity(0.15)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func open(_ issue: MarugenyoriLikes.Issue) {
        selectedID = issue.id
    }

    // MARK: 操作のショートカット（持ち主の「雑誌の操作ショートカットもつけといて」2026年12月16日）
    // 左右のスワイプで前の号・次の号、左端から右へ引くと号の一覧、号の名前（上）を押すと号の先頭へ。
    // キーボードでは ← → で号をめくる、⌘L で号の一覧。

    private func neighbour(_ step: Int) -> MarugenyoriLikes.Issue? {
        guard let current = selected,
              let index = archive.issues.firstIndex(where: { $0.id == current.id }) else { return nil }
        let target = index + step   // 号は新しい順なので、-1 が次の号、+1 が前の号
        return archive.issues.indices.contains(target) ? archive.issues[target] : nil
    }

    private var issueSwipe: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .global)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                if value.startLocation.x < 28, dx > 60, abs(dx) > abs(dy) {
                    withAnimation(.snappy) { showingSidebar = true }
                    return
                }
                guard abs(dx) > 90, abs(dx) > abs(dy) * 2 else { return }
                if let issue = neighbour(dx < 0 ? -1 : 1) {
                    withAnimation(.snappy) { open(issue) }
                }
            }
    }

    @ViewBuilder
    private var hint: some View {
        if showingHint {
            VStack(alignment: .leading, spacing: 4) {
                Label("左右にスワイプで号をめくる", systemImage: "hand.draw")
                Label("左の端から右へ引くと号の一覧", systemImage: "sidebar.left")
                Label("上の号の名前を押すと先頭へ", systemImage: "arrow.up.to.line")
                Label("記事の中でも左右のスワイプで前後の記事へ", systemImage: "doc.text")
            }
            .font(.caption)
            .foregroundStyle(.white)
            .padding(14)
            .background(Mag.ink.opacity(0.88), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .padding(.bottom, 28)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .onTapGesture { withAnimation(.easeIn) { showingHint = false } }
            .accessibilityAddTraits(.isButton)
        }
    }

    // MARK: サイドバー（号の一覧）

    @ViewBuilder
    private var sidebar: some View {
        if showingSidebar {
            ZStack(alignment: .leading) {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .onTapGesture { withAnimation(.snappy) { showingSidebar = false } }
                SidebarList(archive: archive, selectedID: selected?.id, color: color(for:)) { issue in
                    open(issue)
                    withAnimation(.snappy) { showingSidebar = false }
                }
                .frame(width: 300)
                .frame(maxHeight: .infinity)
                .background(Mag.paper.ignoresSafeArea())
                .transition(.move(edge: .leading))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24).onEnded { value in
                        if value.translation.width < -60, abs(value.translation.width) > abs(value.translation.height) {
                            withAnimation(.snappy) { showingSidebar = false }
                        }
                    }
                )
            }
            .transition(.opacity)
        }
    }

    private var colophon: some View {
        Text("号は、ツイートの投稿月で分けています（いいねした日の記録は無いため）。写真の権利は、それぞれの持ち主にあります。")
            .font(.caption2)
            .foregroundStyle(Mag.gray)
            .padding(20)
            .padding(.bottom, 40)
    }
}

/// サイドバーの中身：年ごとに号を並べる。押すとその号へ（記事の一覧は出さない）
private struct SidebarList: View {
    let archive: MarugenyoriLikes.Archive
    let selectedID: String?
    let color: (MarugenyoriLikes.Issue) -> Color
    let openIssue: (MarugenyoriLikes.Issue) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    Text("archive")
                        .font(.system(size: 28, weight: .black, design: .serif))
                        .foregroundStyle(Mag.ink)
                        .padding(.horizontal, 18)
                        .padding(.top, 16)
                    Text("\(archive.issues.count) 号・\(archive.issues.reduce(0) { $0 + $1.likes.count }) 本")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Mag.gray)
                        .padding(.horizontal, 18)
                        .padding(.bottom, 8)
                    ForEach(archive.years, id: \.self) { year in
                        Section {
                            ForEach(archive.issues.filter { $0.year == year }) { issue in
                                issueRow(issue)
                                    .id(issue.id)
                            }
                        } header: {
                            Text(year)
                                .font(.caption.weight(.heavy))
                                .tracking(3)
                                .foregroundStyle(Mag.gray)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Mag.paper)
                        }
                    }
                }
                .padding(.bottom, 40)
            }
            .onAppear {
                if let selectedID {
                    proxy.scrollTo(selectedID, anchor: .center)
                }
            }
        }
    }

    /// 号の 1 行。押すとその号へ（記事の一覧は開かない。持ち主の「それぞれのリンクは開かなくていい」2026年12月16日）
    private func issueRow(_ issue: MarugenyoriLikes.Issue) -> some View {
        let isCurrent = issue.id == selectedID
        return Button { openIssue(issue) } label: {
            HStack(spacing: 10) {
                Rectangle().fill(color(issue)).frame(width: 4, height: 26)
                HStack(alignment: .firstTextBaseline) {
                    Text(issue.title)
                        .font(Mag.mincho(16, bold: isCurrent, relativeTo: .body))
                        .foregroundStyle(Mag.ink)
                    Spacer(minLength: 6)
                    Text("\(issue.likes.count) 本")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Mag.gray)
                }
            }
            .padding(.leading, 18)
            .padding(.trailing, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isCurrent ? Mag.ink.opacity(0.06) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 誌面の部品

/// 雑誌の見た目の決まり（アルバムの外の別の世界）
enum Mag {
    static let paper = Color(red: 0.965, green: 0.953, blue: 0.925)
    static let ink = Color(red: 0.10, green: 0.10, blue: 0.10)
    static let gray = Color(red: 0.42, green: 0.41, blue: 0.39)
    /// 号ごとの色（白い字が読める濃さ）
    static let palette: [Color] = [
        Color(red: 0.80, green: 0.30, blue: 0.22),
        Color(red: 0.20, green: 0.33, blue: 0.58),
        Color(red: 0.13, green: 0.52, blue: 0.52),
        Color(red: 0.78, green: 0.40, blue: 0.52),
        Color(red: 0.34, green: 0.28, blue: 0.52),
        Color(red: 0.70, green: 0.52, blue: 0.12),
        Color(red: 0.22, green: 0.42, blue: 0.28),
        Color(red: 0.16, green: 0.16, blue: 0.18),
        Color(red: 0.52, green: 0.35, blue: 0.24),
        Color(red: 0.40, green: 0.44, blue: 0.50),
        Color(red: 0.86, green: 0.42, blue: 0.12),
        Color(red: 0.30, green: 0.48, blue: 0.70),
        Color(red: 0.44, green: 0.44, blue: 0.42),
        Color(red: 0.66, green: 0.18, blue: 0.32),
        Color(red: 0.45, green: 0.36, blue: 0.62),
    ]

    static func mincho(_ size: CGFloat, bold: Bool = true, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(bold ? "HiraMinProN-W6" : "HiraMinProN-W3", size: size, relativeTo: style)
    }

    /// 写真が無いときの印（カテゴリごと）
    static func symbol(for category: String) -> String {
        switch category {
        case let c where c.contains("フィギュア"): return "figure.stand"
        case let c where c.contains("ゲーム"): return "gamecontroller"
        case let c where c.contains("ガジェット"): return "wrench.and.screwdriver"
        case let c where c.contains("アニメ"): return "tv"
        case let c where c.contains("Y2K"): return "flip.phone"
        case let c where c.contains("音楽"): return "opticaldisc"
        case let c where c.contains("ポケカ"): return "rectangle.portrait.on.rectangle.portrait"
        case let c where c.contains("本"): return "book"
        case let c where c.contains("笑い"): return "face.smiling"
        case let c where c.contains("ミク"): return "music.mic"
        case let c where c.contains("lain"): return "network"
        case let c where c.contains("ちいかわ"): return "teddybear"
        case let c where c.contains("服"): return "tshirt"
        case let c where c.contains("街"): return "building.2"
        default: return "sparkles"
        }
    }

    static func date(_ text: String) -> String {
        text.replacingOccurrences(of: "-", with: ".")
    }
}

/// 記事の写真。載せる大きさに縮めた写真を MagImageLoader から出す。
/// 読み込み中・写真なし・読めなかったときは、それぞれ見分けがつく表示にする（持ち主の「読み込みが遅すぎるよ」2026年12月16日）。
private struct LikePhoto: View {
    let like: MarugenyoriLikes.Like
    let color: Color
    var ratio: CGFloat = 1
    var big = false
    var size: MagImageLoader.Size = .card
    /// 出した写真の出どころ（「X の元のツイート」かサイトの名前）を知らせる
    var onSource: ((String?) -> Void)? = nil

    private enum Phase { case loading, loaded(UIImage), failed }
    @State private var phase: Phase = .loading

    var body: some View {
        color
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                switch phase {
                case .loaded(let image):
                    ZStack {
                        Color.white
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                    .transition(.opacity)
                case .loading:
                    cover(loading: true)
                case .failed:
                    cover(loading: false)
                }
            }
            .clipped()
            .task(id: like.id + like.imageURL + "\(size.rawValue)") { await load() }
    }

    /// ツイートの写真 → image_url → リンク先のプレビュー画像 の順に出す
    private func load() async {
        if size != .article, let known = like.knownPhoto, let hit = MagImageLoader.shared.cached(known, size: size) {
            phase = .loaded(hit)
            return
        }
        phase = .loading
        let tries = await like.photoCandidates(allowGIF: size == .article)
        if Task.isCancelled { return }
        for (candidate, source) in tries {
            if let image = await MagImageLoader.shared.image(candidate, size: size) {
                if Task.isCancelled { return }
                withAnimation(.easeOut(duration: 0.2)) { phase = .loaded(image) }
                onSource?(source)
                return
            }
        }
        if Task.isCancelled { return }
        phase = .failed
        onSource?(nil)
    }

    /// 写真が出るまでの表紙：号の色に斜めの線と題名。読み込み中は線が動く（「写真なし」の札や印は出さない）
    private func cover(loading: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            Stripes(moving: loading)
            VStack(alignment: .leading, spacing: big ? 10 : 6) {
                HStack(spacing: 6) {
                    Text(like.category)
                        .font(.caption2.weight(.heavy))
                        .tracking(2)
                        .opacity(0.8)
                    Spacer(minLength: 0)
                    if loading {
                        ProgressView().tint(.white).controlSize(.small)
                    }
                }
                Spacer(minLength: 0)
                Text(like.title)
                    .font(Mag.mincho(big ? 30 : 17, relativeTo: big ? .largeTitle : .headline))
                    .lineLimit(big ? 6 : 5)
                    .minimumScaleFactor(0.6)
            }
            .foregroundStyle(.white)
            .padding(big ? 20 : 12)
        }
        .accessibilityElement(children: .combine)
    }
}

/// 写真の代わりの地の斜め線。moving なら読み込み中として流れる
private struct Stripes: View {
    var moving: Bool

    var body: some View {
        TimelineView(.animation(paused: !moving)) { context in
            Canvas { g, size in
                let gap: CGFloat = 14
                let shift = moving ? CGFloat(context.date.timeIntervalSinceReferenceDate * 18)
                    .truncatingRemainder(dividingBy: gap) : 0
                var x = -size.height + shift
                var path = Path()
                while x < size.width + gap {
                    path.move(to: CGPoint(x: x, y: size.height))
                    path.addLine(to: CGPoint(x: x + size.height, y: 0))
                    x += gap
                }
                g.stroke(path, with: .color(.white.opacity(moving ? 0.12 : 0.08)), lineWidth: 1)
            }
        }
        .allowsHitTesting(false)
    }
}

/// 1 つの号：色の扉 → 最初の記事は大きな写真のリード → 残りは 2 列
private struct IssuePage: View {
    let issue: MarugenyoriLikes.Issue
    let color: Color

    /// いちばん上（大きい写真）には写真のある記事を出す（ツイートの写真が分かっているもの → image_url のあるもの）。無ければ号の最初の記事
    /// 誌面に並ぶ順（いちばん上の記事 → 残り）。記事の中で前後へめくるときに使う
    static func order(of issue: MarugenyoriLikes.Issue) -> [MarugenyoriLikes.Like] {
        guard let lead = lead(of: issue) else { return issue.likes }
        return [lead] + issue.likes.filter { $0.id != lead.id }
    }

    static func lead(of issue: MarugenyoriLikes.Issue) -> MarugenyoriLikes.Like? {
        issue.likes.first { $0.knownPhoto != nil } ?? issue.likes.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 扉
            VStack(alignment: .leading, spacing: 6) {
                Text("ISSUE \(issue.key)")
                    .font(.caption.weight(.heavy))
                    .tracking(4)
                Text(issue.title)
                    .font(Mag.mincho(32, relativeTo: .largeTitle))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(issue.likes.count) 本")
                    .font(.footnote.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.top, 28)
            .padding(.bottom, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color)

            let lead = Self.lead(of: issue)
            if let lead {
                NavigationLink(value: lead) {
                    LeadStory(like: lead, color: color)
                }
                .buttonStyle(.plain)
            }

            let rest = issue.likes.filter { $0.id != lead?.id }
            if !rest.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top),
                                    GridItem(.flexible(), spacing: 14, alignment: .top)],
                          alignment: .leading, spacing: 22) {
                    ForEach(rest) { like in
                        NavigationLink(value: like) {
                            GridStory(like: like, color: color)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 32)
            } else {
                Spacer().frame(height: 24)
            }
        }
    }
}

/// 号の最初の記事：大きな写真・見出し・ツイートの要約
private struct LeadStory: View {
    let like: MarugenyoriLikes.Like
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LikePhoto(like: like, color: color, ratio: 4.0 / 3.0, big: true, size: .lead)
            VStack(alignment: .leading, spacing: 10) {
                Text(like.category)
                    .font(.caption.weight(.heavy))
                    .tracking(3)
                    .foregroundStyle(color)
                Text(like.title)
                    .font(Mag.mincho(24, relativeTo: .title2))
                    .foregroundStyle(Mag.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if !like.summary.isEmpty && like.summary != like.title {
                    Text(like.summary)
                        .font(Mag.mincho(16, bold: false, relativeTo: .body))
                        .foregroundStyle(Mag.ink)
                        .lineSpacing(5)
                        .lineLimit(4)
                        .multilineTextAlignment(.leading)
                }
                HStack(alignment: .firstTextBaseline) {
                    if !like.postedOn.isEmpty {
                        Text("投稿 \(Mag.date(like.postedOn))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Mag.gray)
                    }
                    Spacer()
                    Text("記事を読む")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(color)
                    Image(systemName: "arrow.right")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(color)
                }
            }
            .padding(20)
        }
        .contentShape(Rectangle())
    }
}

/// 2 列の誌面の 1 本
private struct GridStory: View {
    let like: MarugenyoriLikes.Like
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LikePhoto(like: like, color: color, ratio: 1)
            Text(like.category)
                .font(.caption2.weight(.heavy))
                .tracking(1)
                .foregroundStyle(color)
                .lineLimit(1)
            Text(like.title)
                .font(Mag.mincho(15, relativeTo: .subheadline))
                .foregroundStyle(Mag.ink)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if !like.postedOn.isEmpty {
                Text("投稿 \(Mag.date(like.postedOn))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Mag.gray)
            }
        }
        .contentShape(Rectangle())
    }
}

/// いいね 1 件の記事：写真 → 見出し → 元のツイート → 背景 → 見どころ → 関連イベント・見られる所 → まとめ（手に入る所は出さない）
private struct LikeArticle: View {
    let like: MarugenyoriLikes.Like
    let issue: MarugenyoriLikes.Issue
    let color: Color
    /// 誌面で前・次に並ぶ記事（左右のスワイプと下のボタンでめくる）
    var previous: MarugenyoriLikes.Like? = nil
    var next: MarugenyoriLikes.Like? = nil
    var go: (MarugenyoriLikes.Like) -> Void = { _ in }
    @ObservedObject private var content = MagContent.shared
    @State private var photoSource: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LikePhoto(like: like, color: color, ratio: 1, big: true, size: .article) { photoSource = $0 }
                if let photoSource {
                    Text("写真：\(photoSource)")
                        .font(.caption2)
                        .foregroundStyle(Mag.gray)
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                }
                VStack(alignment: .leading, spacing: 16) {
                    Text("\(issue.title)　\(like.category)")
                        .font(.caption.weight(.heavy))
                        .tracking(3)
                        .foregroundStyle(color)
                    Text(like.title)
                        .font(Mag.mincho(26, relativeTo: .title))
                        .foregroundStyle(Mag.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !like.postedOn.isEmpty {
                        Text("ツイートの投稿 \(Mag.date(like.postedOn))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Mag.gray)
                    }
                    if !like.summary.isEmpty && like.summary != like.title {
                        Text(like.summary)
                            .font(Mag.mincho(18, bold: false, relativeTo: .title3))
                            .foregroundStyle(Mag.ink)
                            .lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Rectangle().fill(color).frame(width: 40, height: 3)

                    // いいねしたツイートそのもの
                    VStack(alignment: .leading, spacing: 8) {
                        heading("元のツイート")
                        TweetEmbed(tweet: like.tweet, showCaption: false)
                    }

                    if !like.about.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            heading("背景")
                            Text(like.about)
                                .font(.body)
                                .foregroundStyle(Mag.ink)
                                .lineSpacing(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if !like.highlights.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            heading("見どころ")
                            ForEach(Array(like.highlights.enumerated()), id: \.offset) { index, text in
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.system(.footnote, design: .serif).weight(.black).monospacedDigit())
                                        .foregroundStyle(color)
                                    Text(text)
                                        .font(.subheadline)
                                        .foregroundStyle(Mag.ink)
                                        .lineSpacing(3)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }

                    placeSection("関連イベント・見られる所", like.whereToSee)
                    placeSection("購入先", like.whereToBuy)
                    relatedSection(content.relatedItems(of: like))
                    placeSection("まとめられている所", like.whereCollected)

                    articlePager
                }
                .padding(20)
                .padding(.bottom, 24)
            }
        }
        .background(Mag.paper.ignoresSafeArea())
        .simultaneousGesture(
            // 左右のスワイプで前後の記事へ（左の端からは「戻る」なので使わない）
            DragGesture(minimumDistance: 24, coordinateSpace: .global).onEnded { value in
                let dx = value.translation.width
                guard value.startLocation.x > 32, abs(dx) > 90, abs(dx) > abs(value.translation.height) * 2 else { return }
                if dx < 0, let next { go(next) }
                if dx > 0, let previous { go(previous) }
            }
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Mag.paper, for: .navigationBar)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(Mag.mincho(17, relativeTo: .headline))
            .foregroundStyle(Mag.ink)
    }

    /// 前の記事・次の記事（← → キーでも）
    @ViewBuilder
    private var articlePager: some View {
        if previous != nil || next != nil {
            HStack(spacing: 12) {
                if let previous {
                    Button { go(previous) } label: { pagerLabel("前の記事", previous.title, leading: true) }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.leftArrow, modifiers: [])
                } else {
                    Spacer().frame(maxWidth: .infinity)
                }
                if let next {
                    Button { go(next) } label: { pagerLabel("次の記事", next.title, leading: false) }
                        .buttonStyle(.plain)
                        .keyboardShortcut(.rightArrow, modifiers: [])
                } else {
                    Spacer().frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 8)
        }
    }

    private func pagerLabel(_ caption: String, _ title: String, leading: Bool) -> some View {
        HStack(spacing: 8) {
            if leading { Image(systemName: "chevron.left").font(.footnote.weight(.bold)) }
            VStack(alignment: leading ? .leading : .trailing, spacing: 2) {
                Text(caption)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Mag.gray)
                Text(title)
                    .font(Mag.mincho(13, relativeTo: .footnote))
                    .lineLimit(2)
                    .multilineTextAlignment(leading ? .leading : .trailing)
            }
            if !leading { Image(systemName: "chevron.right").font(.footnote.weight(.bold)) }
        }
        .foregroundStyle(Mag.ink)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Mag.ink.opacity(0.15)))
        .contentShape(Rectangle())
    }

    /// 関連する品とお店のリンク（marugenyori_picks.json の品。値段は出さない）
    @ViewBuilder
    private func relatedSection(_ items: [MarugenyoriPicks.Item]) -> some View {
        if !items.isEmpty {
            placeSection("関連する品とお店", items.map { item in
                MarugenyoriLikes.Place(name: item.name, url: item.shopURL,
                                       checkedOn: "", note: item.shopName.isEmpty ? "" : item.shopName)
            })
        }
    }

    @ViewBuilder
    private func placeSection(_ title: String, _ places: [MarugenyoriLikes.Place]) -> some View {
        if !places.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                heading(title)
                    .padding(.bottom, 6)
                Rectangle().fill(Mag.ink.opacity(0.12)).frame(height: 1)
                ForEach(places) { place in
                    PlaceRow(place: place)
                }
            }
        }
    }
}

/// 外のページへのリンクの 1 行（名前・ひとこと・確認した日・↗）
private struct PlaceRow: View {
    let place: MarugenyoriLikes.Place

    var body: some View {
        let row = HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(place.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Mag.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                let detail = [place.note, place.checkedOn.isEmpty ? "" : "確認 \(Mag.date(place.checkedOn))"]
                    .filter { !$0.isEmpty }
                    .joined(separator: "・")
                if !detail.isEmpty {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Mag.gray)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            if MarugenyoriPicks.safeURL(place.url) != nil {
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Mag.ink)
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())

        VStack(spacing: 0) {
            if let url = MarugenyoriPicks.safeURL(place.url) {
                Link(destination: url) { row }
                    .buttonStyle(.plain)
            } else {
                row
            }
            Rectangle().fill(Mag.ink.opacity(0.12)).frame(height: 1)
        }
    }
}

// MARK: - いいねのデータ

enum MarugenyoriLikes {
    struct Place: Decodable, Identifiable {
        let name: String
        let url: String
        let checkedOn: String
        let note: String
        let id = UUID()

        enum CodingKeys: String, CodingKey {
            case name, url, checkedOn = "checked_on", note
        }

        init(name: String, url: String, checkedOn: String, note: String) {
            self.name = name
            self.url = url
            self.checkedOn = checkedOn
            self.note = note
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = c.flexibleString(.name)
            url = c.flexibleString(.url)
            checkedOn = c.flexibleString(.checkedOn)
            note = c.flexibleString(.note)
        }
    }

    struct Like: Decodable, Identifiable, Hashable {
        let tweetID: String
        let url: String
        let postedOn: String
        let category: String
        let title: String
        let summary: String
        let about: String
        let highlights: [String]
        let imageURL: String
        let imageSource: String
        let whereToSee: [Place]
        let whereCollected: [Place]
        /// 購入先（記事の詳細だけに出す。持ち主の「詳細を押した時に、購入先リンクとか表示するようにして」2026年12月16日）
        let whereToBuy: [Place]
        /// marugenyori_picks.json の品の id（記事の詳細で、関連する品とお店のリンクを出す）
        let relatedItemIDs: [String]
        /// データが号を持っているとき（issue_month「2026-12」と issue_title「2026年12月号」）
        let issueMonth: String
        let issueTitle: String
        var id: String { tweetID.isEmpty ? url : tweetID }
        var hasImage: Bool { MarugenyoriPicks.safeURL(imageURL) != nil }

        /// 表紙の写真の候補を、使う順に（持ち主の「ツイートに画像が貼っているのは絶対にツイートの画像を貼るようにして」
        /// 「写真なしはやめて、リンク先のプレビュー画像など。画像は絶対に載せるようにして」2026年12月16日）
        /// ツイートの写真（動画の表紙・リンクのカードの画像も）→ image_url → まとめられている所・見られる所・購入先のページのプレビュー画像
        func photoCandidates(allowGIF: Bool) async -> [(URL, String)] {
            var list: [(URL, String)] = []
            if let photo = await MagTweetMedia.shared.photo(for: tweetID) {
                return [(photo, "X の元のツイート")]   // ツイートに写真があれば必ずそれ
            }
            if let url = MarugenyoriPicks.safeURL(imageURL), allowGIF || url.pathExtension.lowercased() != "gif" {
                list.append((url, imageSource.isEmpty ? MarugenyoriLikes.siteName(url.absoluteString) : MarugenyoriLikes.siteName(imageSource)))
            }
            for page in previewPages {
                if let image = await MagLinkPreview.shared.image(for: page) {
                    list.append((image, MarugenyoriLikes.siteName(page.absoluteString)))
                }
                if list.count >= 3 { break }
            }
            return list
        }

        /// すでに分かっている写真（待たない。号のいちばん上を選ぶのに使う）
        var knownPhoto: URL? {
            if let photo = MagTweetMedia.known(tweetID) { return photo }
            if let url = MarugenyoriPicks.safeURL(imageURL), url.pathExtension.lowercased() != "gif" { return url }
            return previewPages.lazy.compactMap { MagLinkPreview.known($0) }.first
        }

        /// プレビュー画像を探すページ（X のページは除く）
        var previewPages: [URL] {
            (whereCollected + whereToSee + whereToBuy).compactMap { MarugenyoriPicks.safeURL($0.url) }
                .filter { !["x.com", "twitter.com", "www.x.com", "mobile.twitter.com"].contains($0.host?.lowercased() ?? "") }
                .prefix(5).map { $0 }
        }

        var tweet: MarugenyoriPicks.Tweet {
            MarugenyoriPicks.Tweet(tweetID: tweetID, url: url, summary: summary, postedOn: postedOn)
        }

        static func == (a: Like, b: Like) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }

        enum CodingKeys: String, CodingKey {
            case tweetID = "tweet_id", url, postedOn = "posted_on", category, title, summary, about, highlights
            case imageURL = "image_url", imageSource = "image_source"
            case whereToSee = "where_to_see", whereCollected = "where_collected", whereToBuy = "where_to_buy"
            case relatedItemIDs = "related_item_ids"
            case issueMonth = "issue_month", issueTitle = "issue_title"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tweetID = c.flexibleString(.tweetID)
            url = c.flexibleString(.url)
            postedOn = c.flexibleString(.postedOn)
            category = c.flexibleString(.category)
            summary = c.flexibleString(.summary)
            let t = c.flexibleString(.title)
            title = t.isEmpty ? summary : t
            about = c.flexibleString(.about)
            highlights = ((try? c.decodeIfPresent([String].self, forKey: .highlights)) ?? [])
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            imageURL = c.flexibleString(.imageURL)
            imageSource = c.flexibleString(.imageSource)
            whereToSee = (try? c.decodeIfPresent([Place].self, forKey: .whereToSee)) ?? []
            whereCollected = (try? c.decodeIfPresent([Place].self, forKey: .whereCollected)) ?? []
            whereToBuy = (try? c.decodeIfPresent([Place].self, forKey: .whereToBuy)) ?? []
            if let ints = try? c.decodeIfPresent([Int].self, forKey: .relatedItemIDs) {
                relatedItemIDs = ints.map(String.init)
            } else {
                relatedItemIDs = (try? c.decodeIfPresent([String].self, forKey: .relatedItemIDs)) ?? []
            }
            issueMonth = c.flexibleString(.issueMonth)
            issueTitle = c.flexibleString(.issueTitle)
        }
    }

    /// 月ごとの号
    struct Issue: Identifiable {
        /// 「2026-12」。日付の無いいいねは "unknown"
        let key: String
        /// 「2026年12月号」
        let title: String
        /// 古い号から 0, 1, 2…（号の色に使う）
        let order: Int
        let likes: [Like]
        var id: String { key }
        var year: String { key == "unknown" ? "日付不明" : String(key.prefix(4)) }
    }

    struct Archive {
        /// 新しい号が先
        let issues: [Issue]
        /// 新しい年が先
        let years: [String]
        private let issueByLike: [String: Int]

        func issue(of like: Like) -> Issue? {
            issueByLike[like.id].map { issues[$0] }
        }

        init(likes: [Like]) {
            var groups: [String: [Like]] = [:]
            var titles: [String: String] = [:]
            for like in likes {
                let month = like.issueMonth.isEmpty ? String(like.postedOn.prefix(7)) : like.issueMonth
                let key = month.count == 7 ? month : "unknown"
                groups[key, default: []].append(like)
                if !like.issueTitle.isEmpty { titles[key] = like.issueTitle }
            }
            let ordered = groups.keys.filter { $0 != "unknown" }.sorted()
            var result: [Issue] = []
            for (index, key) in ordered.enumerated() {
                let list = (groups[key] ?? []).sorted { $0.postedOn > $1.postedOn }
                result.append(Issue(key: key, title: titles[key] ?? Self.title(forMonth: key), order: index, likes: list))
            }
            result.reverse()
            if let unknown = groups["unknown"] {
                result.append(Issue(key: "unknown", title: "日付のわからないいいね", order: ordered.count, likes: unknown))
            }
            issues = result
            var seenYears: [String] = []
            for issue in result where !seenYears.contains(issue.year) { seenYears.append(issue.year) }
            years = seenYears
            var map: [String: Int] = [:]
            for (index, issue) in result.enumerated() {
                for like in issue.likes { map[like.id] = index }
            }
            issueByLike = map
        }

        static let bundled: Archive = {
            guard let url = Bundle.main.url(forResource: "likes_deepdive", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(File.self, from: data) else { return Archive(likes: []) }
            return Archive(likes: file.likes)
        }()

        /// 「2026-12」→「2026年12月号」
        static func title(forMonth key: String) -> String {
            let parts = key.split(separator: "-")
            guard parts.count == 2, let month = Int(parts[1]) else { return key }
            return "\(parts[0])年\(month)月号"
        }
    }

    struct File: Decodable {
        var updated: String?
        var likes: [Like] = []

        enum CodingKeys: String, CodingKey { case updated, likes }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            updated = try? c.decodeIfPresent(String.self, forKey: .updated)
            likes = (try? c.decode([Like].self, forKey: .likes)) ?? []
        }
    }

    /// 写真の出どころの表示（URL ならサイトの名前だけ）
    static func siteName(_ text: String) -> String {
        guard let url = URL(string: text), let host = url.host else { return text }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}

/// 根拠のツイート 1 件：要約・投稿日・X で開く（画像の URL があれば小さく出す。読むだけ）
private struct TweetRow: View {
    let tweet: MarugenyoriPicks.Tweet

    var body: some View {
        if let url = MarugenyoriPicks.safeURL(tweet.url) {
            Link(destination: url) { content(link: true) }
                .buttonStyle(.plain)
        } else {
            content(link: false)
        }
    }

    private func content(link: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            if let image = MarugenyoriPicks.safeURL(tweet.imageURL) {
                AsyncImage(url: image) { phase in
                    if let picture = phase.image {
                        picture.resizable().scaledToFill()
                    } else {
                        Mag.ink.opacity(0.08)
                    }
                }
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 4) {
                if !tweet.summary.isEmpty {
                    Text(tweet.summary)
                        .font(.footnote)
                        .foregroundStyle(Mag.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    if !tweet.postedOn.isEmpty {
                        Text("投稿 \(tweet.postedOn)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(Mag.gray)
                    }
                    Spacer(minLength: 0)
                    if link {
                        Text("X で開く")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Mag.ink)
                        Image(systemName: "arrow.up.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Mag.ink)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Mag.ink.opacity(0.15), lineWidth: 1)
        )
    }
}

// MARK: - データ

enum MarugenyoriPicks {
    struct Tweet: Decodable, Identifiable {
        let tweetID: String
        let url: String
        let summary: String
        let postedOn: String
        let imageURL: String
        var id: String { tweetID.isEmpty ? url : tweetID }

        enum CodingKeys: String, CodingKey {
            case tweetID = "tweet_id", url, summary, postedOn = "posted_on", imageURL = "tweet_image_url"
        }

        init(tweetID: String, url: String, summary: String, postedOn: String, imageURL: String = "") {
            self.tweetID = tweetID
            self.url = url
            self.summary = summary
            self.postedOn = postedOn
            self.imageURL = imageURL
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tweetID = c.flexibleString(.tweetID)
            url = c.flexibleString(.url)
            summary = c.flexibleString(.summary)
            postedOn = c.flexibleString(.postedOn)
            imageURL = c.flexibleString(.imageURL)
        }
    }

    struct Item: Decodable, Identifiable, Hashable {
        let name: String
        let category: String
        let topPick: Bool
        let why: String
        let description: String
        let price: String
        let currency: String
        let shopName: String
        let shopURL: String
        let deadline: String?
        let stock: String?
        let checkedOn: String
        let referenceTweets: [Tweet]
        let status: String
        let needsCheck: Bool
        let notes: String
        let key: String
        let imageURL: String
        let imageSource: String
        var hasImage: Bool { MarugenyoriPicks.safeURL(imageURL) != nil }
        /// 写真の出どころ（ページの URL ならサイトの名前だけ）
        var imageSourceLabel: String {
            if let host = URL(string: imageSource)?.host, imageSource.hasPrefix("http") { return host }
            return imageSource
        }

        static func == (a: Item, b: Item) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }
        var id: String { key.isEmpty ? name + shopURL : key }
        var categoryName: String { category.isEmpty ? "そのほか" : category }
        /// 「販売中・予約中」のときだけ買える状態としてランプをつける
        var isAvailable: Bool { status.hasPrefix("販売中") }

        enum CodingKeys: String, CodingKey {
            case name, category, topPick = "top_pick", why, desc = "description", price, currency
            case shopName = "shop_name", shopURL = "shop_url", deadline, stock
            case checkedOn = "checked_on", referenceTweets = "reference_tweets"
            case status, needsCheck = "needs_check", notes, key = "id"
            case imageURL = "image_url", imageSource = "image_source"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = c.flexibleString(.name)
            category = c.flexibleString(.category)
            topPick = (try? c.decodeIfPresent(Bool.self, forKey: .topPick)) ?? false
            why = c.flexibleString(.why)
            description = c.flexibleString(.desc)
            price = c.flexibleString(.price)
            currency = c.flexibleString(.currency)
            shopName = c.flexibleString(.shopName)
            shopURL = c.flexibleString(.shopURL)
            let d = c.flexibleString(.deadline)
            deadline = d.isEmpty ? nil : d
            let s = c.flexibleString(.stock)
            stock = s.isEmpty ? nil : s
            checkedOn = c.flexibleString(.checkedOn)
            referenceTweets = (try? c.decodeIfPresent([Tweet].self, forKey: .referenceTweets)) ?? []
            status = c.flexibleString(.status)
            needsCheck = (try? c.decodeIfPresent(Bool.self, forKey: .needsCheck)) ?? false
            notes = c.flexibleString(.notes)
            key = c.flexibleString(.key)
            imageURL = c.flexibleString(.imageURL)
            imageSource = c.flexibleString(.imageSource)
        }

        /// 「￥12,800」「$45.00（USD）」のように。値段が無ければ「未定」
        var priceText: String {
            guard !price.isEmpty else { return "未定" }
            guard let number = Double(price.replacingOccurrences(of: ",", with: "")) else {
                return currency.isEmpty ? price : "\(currency) \(price)"
            }
            let formatter = NumberFormatter()
            formatter.numberStyle = .currency
            formatter.currencyCode = currency.isEmpty ? "JPY" : currency
            formatter.locale = Locale(identifier: "ja_JP")
            if formatter.currencyCode == "JPY" { formatter.maximumFractionDigits = 0 }
            let text = formatter.string(from: NSNumber(value: number)) ?? price
            return currency.isEmpty || currency == "JPY" ? text : "\(text)（\(currency)）"
        }
    }

    struct Missing: Decodable, Identifiable {
        let name: String
        let note: String
        let referenceTweets: [Tweet]
        var id: String { name }

        enum CodingKeys: String, CodingKey {
            case name, note, reason, why, referenceTweets = "reference_tweets"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = c.flexibleString(.name)
            let n = c.flexibleString(.note)
            let r = c.flexibleString(.reason)
            note = !n.isEmpty ? n : (!r.isEmpty ? r : c.flexibleString(.why))
            referenceTweets = (try? c.decodeIfPresent([Tweet].self, forKey: .referenceTweets)) ?? []
        }
    }

    struct File: Decodable {
        var updated: String?
        var categories: [String] = []
        var items: [Item] = []
        var notFound: [Missing] = []

        enum CodingKeys: String, CodingKey {
            case updated, categories, items, notFound = "not_found"
        }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let u = c.flexibleString(.updated)
            updated = u.isEmpty ? nil : u
            categories = (try? c.decodeIfPresent([String].self, forKey: .categories)) ?? []
            items = (try? c.decodeIfPresent([Item].self, forKey: .items)) ?? []
            notFound = (try? c.decodeIfPresent([Missing].self, forKey: .notFound)) ?? []
        }
    }

    private static let latestURL = URL(string:
        "https://raw.githubusercontent.com/marugenyori/film_camera/main/FilmCamera/Marugenyori/marugenyori_picks.json")!

    static let bundled: File = {
        guard let url = Bundle.main.url(forResource: "marugenyori_picks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return File() }
        return file
    }()

    static func fetchLatest() async -> File? {
        var request = URLRequest(url: latestURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 8
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let file = try? JSONDecoder().decode(File.self, from: data),
              !file.items.isEmpty else { return nil }
        return file
    }

    /// https のリンクだけ開く
    static func safeURL(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespaces)),
              url.scheme?.lowercased() == "https", url.host != nil else { return nil }
        return url
    }
}

private extension KeyedDecodingContainer {
    /// 文字・数・null のどれでも文字にして読む（無ければ空）
    func flexibleString(_ key: Key) -> String {
        if let s = try? decodeIfPresent(String.self, forKey: key) { return s }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return String(i) }
        if let d = try? decodeIfPresent(Double.self, forKey: key) {
            return d == d.rounded() ? String(Int(d)) : String(d)
        }
        if let b = try? decodeIfPresent(Bool.self, forKey: key) { return b ? "あり" : "なし" }
        return ""
    }
}

// MARK: - ツイートの埋め込み

/// 根拠のツイートを X の公式の埋め込み（widgets.js）で写真ごと見せる。
/// 記事を開いて画面に入ったときだけ読み込む。読み込むまでと、読めなかったとき（消えた投稿・つながらない・12 秒たっても出ない）はリンクの表示。
private struct TweetEmbed: View {
    let tweet: MarugenyoriPicks.Tweet
    /// 埋め込みの下にツイートの要約を添える（記事では見出しの下に要約があるので出さない）
    var showCaption = true
    @State private var height: CGFloat = 0
    @State private var failed = false
    @State private var visible = false

    /// 数字だけのツイート ID（埋め込みに使う。ほかの文字が入っていたらリンクだけ）
    private var statusID: String? {
        let id = tweet.tweetID.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty, id.allSatisfy(\.isASCII), id.allSatisfy(\.isNumber) else { return nil }
        return id
    }

    var body: some View {
        if failed || statusID == nil {
            TweetRow(tweet: tweet)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                ZStack(alignment: .top) {
                    if visible, let statusID {
                        TweetWebView(statusID: statusID, height: $height, failed: $failed)
                            .frame(height: max(height, 1))
                            .opacity(height > 0 ? 1 : 0)
                    }
                    if height == 0 {
                        TweetRow(tweet: tweet)
                    }
                }
                if showCaption, height > 0, !tweet.summary.isEmpty {
                    Text(tweet.summary)
                        .font(.caption)
                        .foregroundStyle(Mag.gray)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .onAppear { visible = true }
        }
    }
}

private struct TweetWebView: UIViewRepresentable {
    let statusID: String
    @Binding var height: CGFloat
    @Binding var failed: Bool

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.userContentController.add(WeakMessageHandler(context.coordinator), name: "tweet")
        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false
        web.scrollView.bounces = false
        web.navigationDelegate = context.coordinator
        web.uiDelegate = context.coordinator
        web.loadHTMLString(Self.html(statusID), baseURL: URL(string: "https://platform.twitter.com"))
        let coordinator = context.coordinator
        DispatchQueue.main.asyncAfter(deadline: .now() + 12) {
            if !coordinator.rendered { coordinator.parent.failed = true }
        }
        return web
    }

    func updateUIView(_ web: WKWebView, context: Context) {
        context.coordinator.parent = self
    }

    static func dismantleUIView(_ web: WKWebView, coordinator: Coordinator) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "tweet")
    }

    /// 写真や動画の入ったツイートは、持ち主の「画像が入っているやつは小さく表示しといて」（12/15）で幅を 250（埋め込みの最小）にして真ん中に置く。
    /// 埋め込みの中身は同じ platform.twitter.com から読むので、中に写真・動画があるかを見られる（見られなければ普通の大きさのまま）
    private static func html(_ id: String) -> String {
        """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>html,body{margin:0;padding:0;background:transparent}.twitter-tweet{margin:0 auto!important}body.media #w{width:250px;margin:0 auto}</style>
        </head><body>
        <div id="w"><blockquote class="twitter-tweet" data-dnt="true" data-lang="ja" data-theme="light"><a href="https://twitter.com/x/status/\(id)"></a></blockquote></div>
        <script>
        function post(v){try{webkit.messageHandlers.tweet.postMessage(v)}catch(e){}}
        var small=false;
        function media(f){if(small||!f)return;try{var d=f.contentDocument;if(d&&d.querySelector('img[src*="/media/"],img[src*="video_thumb"],video')){small=true;document.body.className='media'}}catch(e){}}
        function report(){var f=document.querySelector('iframe');media(f);var h=Math.ceil(document.body.getBoundingClientRect().height);if(f&&h>60){post(h)}}
        setInterval(report,400);
        if(window.ResizeObserver){new ResizeObserver(report).observe(document.body)}
        </script>
        <script async src="https://platform.twitter.com/widgets.js" charset="utf-8" onerror="post(-1)"></script>
        </body></html>
        """
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: TweetWebView
        var rendered = false

        init(_ parent: TweetWebView) { self.parent = parent }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let value = message.body as? NSNumber else { return }
            let h = CGFloat(truncating: value)
            if h < 0 {
                if !rendered { parent.failed = true }
                return
            }
            rendered = true
            if abs(parent.height - h) > 1 { parent.height = h }
        }

        /// 埋め込みの中で押したリンク（投稿・写真・アカウント）は、X のアプリかブラウザで開く
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if action.navigationType == .linkActivated, let url = action.request.url,
               url.scheme?.lowercased() == "https" {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                     for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if let url = action.request.url, url.scheme?.lowercased() == "https" {
                UIApplication.shared.open(url)
            }
            return nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            if !rendered { parent.failed = true }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            if !rendered { parent.failed = true }
        }
    }
}

/// WKUserContentController がメッセージの受け手を強く持つので、弱く持つための仲立ち
private final class WeakMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(controller, didReceive: message)
    }
}
