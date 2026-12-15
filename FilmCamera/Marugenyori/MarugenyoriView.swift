import SwiftUI
import WebKit

/// 雑誌「マルゲニョリ」：アルバムの下の段の「雑誌」のボタン（カメラ・ゲーム・シール帳と並ぶ）から開く。
/// 2 つのページ：
/// - LIKES（いいねのアーカイブ）：持ち主が X でいいねしたもの自体を、そのツイートを主役にした特集として深掘りする。それが何か、どこで買えるか、どこで見られるか、どこにまとめられているか。
/// - PICKS（おすすめ）：いいねの好みから選んだ「買ったほうがいいもの」。
/// 持ち主の「もっとかっこよく見やすく、GINE っぽく、写真が主体で」で（GINE は zine のことだったが、作り直しは不要と言われたのでこのまま）、白い紙・黒い文字・細い罫・大きな写真にした。
/// シール帳・ひみつのゲームと同じく、アルバムの外の「別の世界」なので docs/DESIGN.md の 6 色の決まりは当てはめない。
/// 写真は URL を AsyncImage で読むだけ（画像をアプリや GitHub に入れて配らない）。中身はアプリに入れた JSON だけを読む。
/// 買う機能は無い。お店・配信・まとめのページと、元のツイート（X の埋め込み）へのリンクだけ。
struct MarugenyoriView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page = .likes
    private let picks = MarugenyoriPicks.bundled
    private let likes = MarugenyoriLikes.load(picks: MarugenyoriPicks.bundled)

    enum Page: String, CaseIterable {
        case likes = "LIKES"
        case picks = "PICKS"
        var japanese: String { self == .likes ? "いいね" : "おすすめ" }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .likes: LikesIssue(likes: likes, picks: picks)
                case .picks: PicksIssue(file: picks)
                }
            }
            .background(Mag.paper.ignoresSafeArea())
            .safeAreaInset(edge: .top, spacing: 0) { pageSwitch }
            .navigationDestination(for: MarugenyoriLikes.Like.self) { like in
                LikeArticle(like: like, picks: picks)
            }
            .navigationDestination(for: MarugenyoriPicks.Item.self) { item in
                PickArticle(item: item)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                // 「マルゲニョリ」の題は持ち主の「いらない」で外し、いいねのアーカイブだと書く（12/15）
                ToolbarItem(placement: .principal) {
                    if page == .likes {
                        VStack(spacing: 1) {
                            Text("LIKES ARCHIVE")
                                .font(.system(size: 14, weight: .semibold))
                                .tracking(4)
                            Text("いいねのアーカイブ")
                                .font(Mag.sans(9, bold: false, relativeTo: .caption2))
                                .foregroundStyle(Mag.gray)
                        }
                        .foregroundStyle(Mag.ink)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Mag.paper, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .preferredColorScheme(.light)
        .tint(Mag.ink)
    }

    /// LIKES / PICKS の切り替え（下線で選んでいる方を示す）
    private var pageSwitch: some View {
        HStack(spacing: 28) {
            ForEach(Page.allCases, id: \.self) { item in
                Button {
                    withAnimation(.snappy) { page = item }
                } label: {
                    VStack(spacing: 5) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(item.rawValue)
                                .font(.system(size: 13, weight: .semibold))
                                .tracking(3)
                            Text(item.japanese)
                                .font(Mag.sans(11, bold: false, relativeTo: .caption))
                        }
                        .foregroundStyle(page == item ? Mag.ink : Mag.gray)
                        Rectangle()
                            .fill(page == item ? Mag.ink : Color.clear)
                            .frame(height: 1.5)
                    }
                    .fixedSize()
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
        .background(Mag.paper)
        .overlay(alignment: .bottom) { Mag.hairline }
    }
}

// MARK: - 誌面の決まり

/// 雑誌の見た目の決まり（アルバムの外の別の世界）。白い紙・黒い文字・細い罫・写真が主役
enum Mag {
    static let paper = Color(red: 0.985, green: 0.982, blue: 0.975)
    static let ink = Color(red: 0.07, green: 0.07, blue: 0.07)
    static let gray = Color(red: 0.50, green: 0.50, blue: 0.48)
    /// 写真が無いときの地
    static let blank = Color(red: 0.925, green: 0.920, blue: 0.905)
    static var hairline: some View { Rectangle().fill(ink.opacity(0.14)).frame(height: 0.5) }

    static func sans(_ size: CGFloat, bold: Bool = true, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(bold ? "HiraginoSans-W6" : "HiraginoSans-W3", size: size, relativeTo: style)
    }

    /// 英字の小見出し（字間を広く）
    static func label(_ text: String, size: CGFloat = 10) -> some View {
        Text(text.uppercased())
            .font(.system(size: size, weight: .semibold))
            .tracking(2.5)
            .foregroundStyle(gray)
    }

    static func date(_ text: String) -> String {
        text.replacingOccurrences(of: "-", with: ".")
    }
}

/// 写真。無い・読めないときは淡い地に題名（文字組みで見せる）
private struct Photo: View {
    let url: String
    let title: String
    var ratio: CGFloat = 1
    var big = false

    var body: some View {
        Mag.blank
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                if let link = MarugenyoriPicks.safeURL(url) {
                    AsyncImage(url: link, transaction: Transaction(animation: .easeOut(duration: 0.25))) { phase in
                        if let image = phase.image {
                            ZStack {
                                Color.white
                                image.resizable().scaledToFill()
                            }
                        } else {
                            placeholder
                        }
                    }
                } else {
                    placeholder
                }
            }
            .clipped()
    }

    private var placeholder: some View {
        Text(title)
            .font(Mag.sans(big ? 26 : 15, relativeTo: big ? .title : .subheadline))
            .foregroundStyle(Mag.ink.opacity(0.75))
            .lineLimit(big ? 5 : 4)
            .minimumScaleFactor(0.6)
            .padding(big ? 24 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
    }
}

/// 外のページへのリンクの 1 行（名前・ひとこと・↗）
private struct PlaceRow: View {
    let place: MarugenyoriLikes.Place

    var body: some View {
        let row = HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(place.name)
                    .font(Mag.sans(15, relativeTo: .subheadline))
                    .foregroundStyle(Mag.ink)
                    .fixedSize(horizontal: false, vertical: true)
                let detail = [place.priceText, place.note, place.checkedOn.isEmpty ? "" : "確認 \(Mag.date(place.checkedOn))"]
                    .filter { !$0.isEmpty }
                    .joined(separator: "・")
                if !detail.isEmpty {
                    Text(detail)
                        .font(Mag.sans(12, bold: false, relativeTo: .caption))
                        .foregroundStyle(Mag.gray)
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
        .padding(.vertical, 12)
        .contentShape(Rectangle())

        VStack(spacing: 0) {
            if let url = MarugenyoriPicks.safeURL(place.url) {
                Link(destination: url) { row }
                    .buttonStyle(.plain)
            } else {
                row
            }
            Mag.hairline
        }
    }
}

// MARK: - LIKES（いいねの深掘り）

private struct LikesIssue: View {
    let likes: MarugenyoriLikes.File
    let picks: MarugenyoriPicks.File
    @State private var category: String?

    private var categories: [String] {
        var seen: [String] = []
        for c in picks.categories where !seen.contains(c) { seen.append(c) }
        for like in likes.likes where !like.category.isEmpty && !seen.contains(like.category) { seen.append(like.category) }
        return seen.filter { c in likes.likes.contains { $0.category == c } }
    }

    private var shown: [MarugenyoriLikes.Like] {
        guard let category else { return likes.likes }
        return likes.likes.filter { $0.category == category }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                masthead
                categoryBar
                ForEach(shown) { like in
                    LikeFeatureCard(like: like, number: number(of: like))
                }
                Text(likes.isDerived
                     ? "いま載せているのは、おすすめの根拠にしたいいねです。見られる所・まとめのページは、調べがつきしだい足します。ツイートの日付は投稿日です。"
                     : "値段と在庫は、それぞれの「確認」の日の時点です。ツイートの日付は投稿日です。写真の権利はそれぞれのお店・メーカー・作者にあります。")
                    .font(Mag.sans(11, bold: false, relativeTo: .caption2))
                    .foregroundStyle(Mag.gray)
                    .padding(18)
                    .padding(.bottom, 40)
            }
        }
    }

    private func number(of like: MarugenyoriLikes.Like) -> Int {
        (likes.likes.firstIndex(of: like) ?? 0) + 1
    }

    private var masthead: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 大見出しと説明文は、持ち主の「どちらもいらない」（12/15）で外した
            Mag.label("\(likes.likes.count) likes · \(Mag.date(likes.updated ?? ""))")
        }
        .padding(.horizontal, 18)
        .padding(.top, 24)
        .padding(.bottom, 16)
    }

    private var categoryBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 18) {
                categoryButton("すべて", isOn: category == nil) { category = nil }
                ForEach(categories, id: \.self) { c in
                    categoryButton(c, isOn: category == c) { category = c }
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
        }
        .overlay(alignment: .top) { Mag.hairline }
        .overlay(alignment: .bottom) { Mag.hairline }
    }

    private func categoryButton(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Mag.sans(13, bold: isOn, relativeTo: .footnote))
                .foregroundStyle(isOn ? Mag.ink : Mag.gray)
                .underline(isOn)
        }
        .buttonStyle(.plain)
    }
}

/// いいね 1 件の特集の入口：見出し → 元のツイート（X の埋め込み）→ 買える所などの数と「特集を読む」
/// 持ち主の「もっと、ツイートもとに feature したまとめ方にして」（12/15）で、商品写真ではなくツイートを主役にした
private struct LikeFeatureCard: View {
    let like: MarugenyoriLikes.Like
    let number: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            NavigationLink(value: like) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        LikeMeta(like: like, number: number)
                        Spacer(minLength: 8)
                        if !like.postedOn.isEmpty {
                            Text("投稿 \(Mag.date(like.postedOn))")
                                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                                .foregroundStyle(Mag.gray)
                        }
                    }
                    Text(like.title)
                        .font(Mag.sans(21, relativeTo: .title2))
                        .foregroundStyle(Mag.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if !like.summary.isEmpty && like.summary != like.title {
                        Text(like.summary)
                            .font(Mag.sans(13, bold: false, relativeTo: .footnote))
                            .foregroundStyle(Mag.gray)
                            .lineSpacing(3)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // 主役：いいねしたツイートそのもの（画面から外れたら読み込みをやめて軽くする）
            TweetEmbed(tweet: like.tweet, showCaption: false, unloadWhenHidden: true)

            NavigationLink(value: like) {
                HStack(alignment: .firstTextBaseline) {
                    WhereCounts(like: like)
                    Spacer(minLength: 8)
                    HStack(spacing: 4) {
                        Text("特集を読む")
                        Image(systemName: "arrow.right")
                    }
                    .font(Mag.sans(13, relativeTo: .footnote))
                    .foregroundStyle(Mag.ink)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 22)
        .overlay(alignment: .bottom) { Mag.hairline.padding(.horizontal, 18) }
    }
}

private struct LikeMeta: View {
    let like: MarugenyoriLikes.Like
    let number: Int

    var body: some View {
        HStack(spacing: 8) {
            Text(String(format: "No.%03d", number))
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .tracking(1.5)
                .foregroundStyle(Mag.ink)
            if !like.category.isEmpty {
                Text(like.category)
                    .font(Mag.sans(10, bold: false, relativeTo: .caption2))
                    .foregroundStyle(Mag.gray)
                    .lineLimit(1)
            }
        }
    }
}

/// 買える所・見られる所・まとめの数（あるものだけ）
private struct WhereCounts: View {
    let like: MarugenyoriLikes.Like

    var body: some View {
        let parts = [("買える", like.whereToBuy.count), ("見られる", like.whereToSee.count), ("まとめ", like.whereCollected.count)]
            .filter { $0.1 > 0 }
        if !parts.isEmpty {
            Text(parts.map { "\($0.0) \($0.1)" }.joined(separator: "　"))
                .font(Mag.sans(11, relativeTo: .caption2))
                .foregroundStyle(Mag.ink)
        }
    }
}

/// いいね 1 件の記事
private struct LikeArticle: View {
    let like: MarugenyoriLikes.Like
    let picks: MarugenyoriPicks.File

    private var related: [MarugenyoriPicks.Item] {
        like.relatedItemIDs.compactMap { id in picks.items.first { $0.key == id } }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // 特集の組み方：見出し → 元のツイート（主役）→ 解説 → そのものの写真 → 見どころ → 買える所・見られる所・まとめ
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        Mag.label(like.category.isEmpty ? "Feature" : "Feature · \(like.category)")
                        Spacer()
                        if !like.postedOn.isEmpty {
                            Mag.label("投稿 \(Mag.date(like.postedOn))")
                        }
                    }
                    Text(like.title)
                        .font(Mag.sans(26, relativeTo: .title))
                        .foregroundStyle(Mag.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if !like.summary.isEmpty && like.summary != like.title {
                        Text(like.summary)
                            .font(Mag.sans(13, bold: false, relativeTo: .footnote))
                            .foregroundStyle(Mag.gray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    // 主役：いいねしたツイートそのもの（X の埋め込み）
                    TweetEmbed(tweet: like.tweet, showCaption: false)
                        .padding(.top, 4)
                    // 解説（それが何か・誰の作品か・背景）
                    if !like.about.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Mag.label("About")
                            Text(like.about)
                                .font(Mag.sans(15, bold: false, relativeTo: .body))
                                .foregroundStyle(Mag.ink)
                                .lineSpacing(7)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 4)
                    }
                    // そのものの写真（いいねに写真があるときだけ。関連のおすすめの写真は使わない）
                    if MarugenyoriPicks.safeURL(like.imageURL) != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            Photo(url: like.imageURL, title: like.title, ratio: 4.0 / 3.0, big: true)
                            if !like.imageSource.isEmpty {
                                Text("写真：\(MarugenyoriLikes.siteName(like.imageSource))")
                                    .font(Mag.sans(10, bold: false, relativeTo: .caption2))
                                    .foregroundStyle(Mag.gray)
                            }
                        }
                        .padding(.top, 8)
                    }
                    // 見どころ
                    if !like.highlights.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Mag.label("Highlights")
                                Text("見どころ")
                                    .font(Mag.sans(13, relativeTo: .footnote))
                                    .foregroundStyle(Mag.ink)
                            }
                            .padding(.bottom, 4)
                            Mag.hairline
                            ForEach(Array(like.highlights.enumerated()), id: \.offset) { index, text in
                                HStack(alignment: .firstTextBaseline, spacing: 12) {
                                    Text(String(format: "%02d", index + 1))
                                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                                        .foregroundStyle(Mag.gray)
                                    Text(text)
                                        .font(Mag.sans(14, bold: false, relativeTo: .subheadline))
                                        .foregroundStyle(Mag.ink)
                                        .lineSpacing(4)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(.vertical, 10)
                                Mag.hairline
                            }
                        }
                        .padding(.top, 8)
                    }

                    placeSection("Where to buy", "買える所", like.whereToBuy)
                    placeSection("Where to see", "見られる所", like.whereToSee)
                    placeSection("Collected", "まとめられている所", like.whereCollected)

                    if !related.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Mag.label("Picks")
                            Text("このいいねから選んだおすすめ")
                                .font(Mag.sans(17, relativeTo: .headline))
                                .foregroundStyle(Mag.ink)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(alignment: .top, spacing: 12) {
                                    ForEach(related) { item in
                                        NavigationLink(value: item) {
                                            VStack(alignment: .leading, spacing: 6) {
                                                Photo(url: item.imageURL, title: item.name, ratio: 1)
                                                    .frame(width: 140)
                                                Text(item.name)
                                                    .font(Mag.sans(12, relativeTo: .caption))
                                                    .foregroundStyle(Mag.ink)
                                                    .lineLimit(2)
                                                    .frame(width: 140, alignment: .leading)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(.top, 16)
                    }
                }
                .padding(18)
                .padding(.bottom, 32)
            }
        }
        .background(Mag.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Mag.paper, for: .navigationBar)
    }

    @ViewBuilder
    private func placeSection(_ english: String, _ japanese: String, _ places: [MarugenyoriLikes.Place]) -> some View {
        if !places.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Mag.label(english)
                    Text(japanese)
                        .font(Mag.sans(13, relativeTo: .footnote))
                        .foregroundStyle(Mag.ink)
                }
                .padding(.bottom, 4)
                Mag.hairline
                ForEach(places) { place in
                    PlaceRow(place: place)
                }
            }
            .padding(.top, 14)
        }
    }
}

// MARK: - PICKS（おすすめ）

private struct PicksIssue: View {
    let file: MarugenyoriPicks.File
    @State private var category: String?

    private var categories: [String] {
        var seen: [String] = []
        for c in file.categories where !seen.contains(c) { seen.append(c) }
        for item in file.items where !seen.contains(item.categoryName) { seen.append(item.categoryName) }
        return seen.filter { c in file.items.contains { $0.categoryName == c } }
    }

    /// カテゴリの中は、いちおし → 写真のある品 → 元の並び
    private var shown: [MarugenyoriPicks.Item] {
        let list = category.map { c in file.items.filter { $0.categoryName == c } } ?? file.items
        let top = list.filter(\.topPick)
        let rest = list.filter { !$0.topPick }
        return top + rest.filter(\.hasImage) + rest.filter { !$0.hasImage }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 10) {
                    Mag.label("Picks · \(Mag.date(file.updated ?? ""))")
                    Text("いいねの好みから\n選んだもの")
                        .font(Mag.sans(28, relativeTo: .largeTitle))
                        .foregroundStyle(Mag.ink)
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(file.items.count) 品。値段と在庫は確認した日の時点です。「要確認」は買う前にお店で確かめてください。")
                        .font(Mag.sans(13, bold: false, relativeTo: .footnote))
                        .foregroundStyle(Mag.gray)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.top, 24)
                .padding(.bottom, 16)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 18) {
                        button("すべて", isOn: category == nil) { category = nil }
                        ForEach(categories, id: \.self) { c in
                            button(c, isOn: category == c) { category = c }
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                }
                .overlay(alignment: .top) { Mag.hairline }
                .overlay(alignment: .bottom) { Mag.hairline }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top),
                                    GridItem(.flexible(), spacing: 14, alignment: .top)],
                          alignment: .leading, spacing: 26) {
                    ForEach(shown) { item in
                        NavigationLink(value: item) {
                            PickTile(item: item)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)

                if !file.notFound.isEmpty && category == nil {
                    VStack(alignment: .leading, spacing: 0) {
                        Mag.label("Not found")
                        Text("見つからなかったもの")
                            .font(Mag.sans(17, relativeTo: .headline))
                            .foregroundStyle(Mag.ink)
                            .padding(.bottom, 8)
                        ForEach(file.notFound) { miss in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(miss.name)
                                    .font(Mag.sans(14, relativeTo: .subheadline))
                                    .foregroundStyle(Mag.ink)
                                if !miss.note.isEmpty {
                                    Text(miss.note)
                                        .font(Mag.sans(12, bold: false, relativeTo: .caption))
                                        .foregroundStyle(Mag.gray)
                                }
                                ForEach(miss.referenceTweets) { tweet in
                                    TweetEmbed(tweet: tweet)
                                }
                            }
                            .padding(.vertical, 12)
                            Mag.hairline
                        }
                    }
                    .padding(18)
                }
                Spacer().frame(height: 40)
            }
        }
    }

    private func button(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Mag.sans(13, bold: isOn, relativeTo: .footnote))
                .foregroundStyle(isOn ? Mag.ink : Mag.gray)
                .underline(isOn)
        }
        .buttonStyle(.plain)
    }
}

/// 写真の上に重ねる札：いちおし・販売の状態（販売中・予約中以外）・要確認
private struct StatusTags: View {
    let item: MarugenyoriPicks.Item

    var body: some View {
        HStack(spacing: 4) {
            if item.topPick { tag("いちおし", fill: Mag.ink, text: .white) }
            if !item.status.isEmpty && !item.isAvailable { tag(item.status, fill: Mag.ink, text: .white) }
            if item.needsCheck { tag("要確認", fill: .white, text: Mag.ink) }
        }
    }

    private func tag(_ title: String, fill: Color, text: Color) -> some View {
        Text(title)
            .font(Mag.sans(10, relativeTo: .caption2))
            .foregroundStyle(text)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(Rectangle().fill(fill))
    }
}

private struct PickTile: View {
    let item: MarugenyoriPicks.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Photo(url: item.imageURL, title: item.name, ratio: 3.0 / 4.0)
                .overlay(alignment: .topLeading) { StatusTags(item: item).padding(6) }
            Text(item.categoryName)
                .font(Mag.sans(10, bold: false, relativeTo: .caption2))
                .foregroundStyle(Mag.gray)
            Text(item.name)
                .font(Mag.sans(14, relativeTo: .subheadline))
                .foregroundStyle(Mag.ink)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.priceText)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(Mag.ink)
                .lineLimit(2)
        }
        .contentShape(Rectangle())
    }
}

/// おすすめ 1 品の記事
private struct PickArticle: View {
    let item: MarugenyoriPicks.Item

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Photo(url: item.imageURL, title: item.name, ratio: 4.0 / 5.0, big: true)
                if !item.imageSource.isEmpty {
                    Text("写真：\(item.imageSourceLabel)")
                        .font(Mag.sans(10, bold: false, relativeTo: .caption2))
                        .foregroundStyle(Mag.gray)
                        .padding(.horizontal, 18)
                        .padding(.top, 6)
                }
                VStack(alignment: .leading, spacing: 14) {
                    Mag.label("Picks · \(item.categoryName)")
                    Text(item.name)
                        .font(Mag.sans(24, relativeTo: .title))
                        .foregroundStyle(Mag.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    StatusTags(item: item)
                    if !item.why.isEmpty {
                        Text(item.why)
                            .font(Mag.sans(16, relativeTo: .body))
                            .foregroundStyle(Mag.ink)
                            .lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if !item.description.isEmpty {
                        Text(item.description)
                            .font(Mag.sans(14, bold: false, relativeTo: .subheadline))
                            .foregroundStyle(Mag.ink)
                            .lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    dataTable
                    if !item.notes.isEmpty {
                        Text(item.notes)
                            .font(Mag.sans(12, bold: false, relativeTo: .caption))
                            .foregroundStyle(Mag.gray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let url = MarugenyoriPicks.safeURL(item.shopURL) {
                        Link(destination: url) {
                            HStack {
                                Text("お店のページを開く")
                                Image(systemName: "arrow.up.right")
                            }
                            .font(Mag.sans(14, relativeTo: .subheadline))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(Rectangle().fill(Mag.ink))
                        }
                    }
                    if !item.referenceTweets.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Mag.label("The posts")
                            ForEach(item.referenceTweets) { tweet in
                                TweetEmbed(tweet: tweet)
                            }
                        }
                        .padding(.top, 8)
                    }
                }
                .padding(18)
                .padding(.bottom, 32)
            }
        }
        .background(Mag.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Mag.paper, for: .navigationBar)
    }

    private var dataTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            Mag.hairline
            row("値段", item.priceText)
            if !item.shopName.isEmpty { row("お店", item.shopName) }
            if !item.status.isEmpty { row("状態", item.status) }
            if let deadline = item.deadline, !deadline.isEmpty { row("締切", deadline) }
            if let stock = item.stock, !stock.isEmpty { row("在庫", stock) }
            row("確認日", item.checkedOn.isEmpty ? "未確認" : item.checkedOn)
            if item.needsCheck {
                row("要確認", "古いページの写しなどで見た値段・在庫です。買う前にお店で確かめてください")
            }
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(label)
                    .font(Mag.sans(11, bold: false, relativeTo: .caption))
                    .foregroundStyle(Mag.gray)
                    .frame(width: 48, alignment: .leading)
                Text(value)
                    .font(Mag.sans(13, bold: false, relativeTo: .footnote))
                    .foregroundStyle(Mag.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 9)
            Mag.hairline
        }
    }
}

/// 根拠のツイート 1 件のリンク表示（埋め込みを読むまでと、読めなかったとき）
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
        VStack(alignment: .leading, spacing: 4) {
            if !tweet.summary.isEmpty {
                Text(tweet.summary)
                    .font(Mag.sans(13, bold: false, relativeTo: .footnote))
                    .foregroundStyle(Mag.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                if !tweet.postedOn.isEmpty {
                    Text("投稿 \(Mag.date(tweet.postedOn))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Mag.gray)
                }
                Spacer(minLength: 0)
                if link {
                    Text("X で開く")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Mag.ink)
                    Image(systemName: "arrow.up.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Mag.ink)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(Rectangle().strokeBorder(Mag.ink.opacity(0.14), lineWidth: 0.5))
    }
}

// MARK: - いいねのデータ

enum MarugenyoriLikes {
    struct Place: Decodable, Identifiable {
        let name: String
        let url: String
        let price: String
        let currency: String
        let checkedOn: String
        let note: String
        var id: String { name + url }

        /// 「￥6,900」「$45（USD）」。数でなければそのまま
        var priceText: String {
            guard !price.isEmpty else { return "" }
            return MarugenyoriPicks.formatPrice(price, currency: currency)
        }

        enum CodingKeys: String, CodingKey {
            case name, url, price, currency, checkedOn = "checked_on", note
        }

        init(name: String, url: String, price: String = "", checkedOn: String = "", note: String = "") {
            self.name = name; self.url = url; self.price = price; self.currency = ""; self.checkedOn = checkedOn; self.note = note
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = c.flexibleString(.name)
            url = c.flexibleString(.url)
            price = c.flexibleString(.price)
            currency = c.flexibleString(.currency)
            checkedOn = c.flexibleString(.checkedOn)
            note = c.flexibleString(.note)
        }
    }

    struct Like: Decodable, Identifiable, Hashable {
        var tweetID: String
        var url: String
        var postedOn: String
        var category: String
        var title: String
        var summary: String
        var about: String
        var highlights: [String]
        var imageURL: String
        var imageSource: String
        var whereToBuy: [Place]
        var whereToSee: [Place]
        var whereCollected: [Place]
        var relatedItemIDs: [String]
        var id: String { tweetID.isEmpty ? url : tweetID }

        var tweet: MarugenyoriPicks.Tweet {
            MarugenyoriPicks.Tweet(tweetID: tweetID, url: url, summary: summary, postedOn: postedOn, imageURL: "")
        }

        static func == (a: Like, b: Like) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }

        enum CodingKeys: String, CodingKey {
            case tweetID = "tweet_id", url, postedOn = "posted_on", category, title, summary, about, highlights
            case imageURL = "image_url", imageSource = "image_source"
            case whereToBuy = "where_to_buy", whereToSee = "where_to_see", whereCollected = "where_collected"
            case relatedItemIDs = "related_item_ids"
        }

        init(tweet: MarugenyoriPicks.Tweet, category: String) {
            tweetID = tweet.tweetID; url = tweet.url; postedOn = tweet.postedOn
            self.category = category; title = tweet.summary; summary = ""; about = ""; highlights = []
            imageURL = ""; imageSource = ""
            whereToBuy = []; whereToSee = []; whereCollected = []; relatedItemIDs = []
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
            whereToBuy = (try? c.decodeIfPresent([Place].self, forKey: .whereToBuy)) ?? []
            whereToSee = (try? c.decodeIfPresent([Place].self, forKey: .whereToSee)) ?? []
            whereCollected = (try? c.decodeIfPresent([Place].self, forKey: .whereCollected)) ?? []
            if let ints = try? c.decodeIfPresent([Int].self, forKey: .relatedItemIDs) {
                relatedItemIDs = ints.map(String.init)
            } else {
                relatedItemIDs = (try? c.decodeIfPresent([String].self, forKey: .relatedItemIDs)) ?? []
            }
        }
    }

    struct File: Decodable {
        var updated: String?
        var likes: [Like] = []
        /// likes_deepdive.json がまだ無く、おすすめの根拠のツイートから組んだ仮の形
        var isDerived = false

        enum CodingKeys: String, CodingKey { case updated, likes }

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            let u = c.flexibleString(.updated)
            updated = u.isEmpty ? nil : u
            likes = (try? c.decodeIfPresent([Like].self, forKey: .likes)) ?? []
        }
    }

    /// アプリに入れた likes_deepdive.json を読む。無ければ、おすすめの根拠のツイートから組む
    static func load(picks: MarugenyoriPicks.File) -> File {
        if let url = Bundle.main.url(forResource: "likes_deepdive", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           var file = try? JSONDecoder().decode(File.self, from: data),
           !file.likes.isEmpty {
            // 写真が主役の誌面なので、写真のあるいいねを先に（その中は元の並び）
            let withPhoto = file.likes.filter { !photo(for: $0, picks: picks).isEmpty }
            let without = file.likes.filter { photo(for: $0, picks: picks).isEmpty }
            file.likes = withPhoto + without
            return file
        }
        return derived(from: picks)
    }

    /// おすすめの根拠のツイートを、いいね 1 件ずつにまとめ直す（売っている所は、そのツイートを根拠にした品のお店）
    static func derived(from picks: MarugenyoriPicks.File) -> File {
        var order: [String] = []
        var map: [String: Like] = [:]
        for item in picks.items {
            for tweet in item.referenceTweets {
                let key = tweet.tweetID.isEmpty ? tweet.url : tweet.tweetID
                var like = map[key] ?? Like(tweet: tweet, category: item.categoryName)
                if map[key] == nil { order.append(key) }
                if !item.key.isEmpty, !like.relatedItemIDs.contains(item.key) {
                    like.relatedItemIDs.append(item.key)
                }
                if like.imageURL.isEmpty, item.hasImage {
                    like.imageURL = item.imageURL
                    like.imageSource = item.imageSource
                }
                if !item.shopURL.isEmpty, !like.whereToBuy.contains(where: { $0.url == item.shopURL }) {
                    like.whereToBuy.append(Place(name: item.shopName.isEmpty ? item.name : "\(item.name)（\(item.shopName)）",
                                                 url: item.shopURL,
                                                 price: item.price.isEmpty ? "" : item.priceText,
                                                 checkedOn: "",
                                                 note: item.status))
                }
                map[key] = like
            }
        }
        var file = File()
        file.updated = picks.updated
        file.isDerived = true
        file.likes = order.compactMap { map[$0] }.sorted { $0.postedOn > $1.postedOn }
        return file
    }

    /// 記事と誌面の写真：いいねの写真、無ければ関係するおすすめの写真
    static func photo(for like: Like, picks: MarugenyoriPicks.File) -> String {
        if MarugenyoriPicks.safeURL(like.imageURL) != nil { return like.imageURL }
        for id in like.relatedItemIDs {
            if let item = picks.items.first(where: { $0.key == id }), item.hasImage { return item.imageURL }
        }
        return ""
    }

    static func siteName(_ text: String) -> String {
        if text.hasPrefix("http"), let host = URL(string: text)?.host { return host }
        return text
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

        init(tweetID: String, url: String, summary: String, postedOn: String, imageURL: String) {
            self.tweetID = tweetID; self.url = url; self.summary = summary; self.postedOn = postedOn; self.imageURL = imageURL
        }

        enum CodingKeys: String, CodingKey {
            case tweetID = "tweet_id", url, summary, postedOn = "posted_on", imageURL = "tweet_image_url"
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
            return MarugenyoriPicks.formatPrice(price, currency: currency)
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

    static let bundled: File = {
        guard let url = Bundle.main.url(forResource: "marugenyori_picks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return File() }
        return file
    }()

    /// 値段の表示：数なら通貨の書き方で（円以外は通貨名を添える）、数でなければ通貨名と並べてそのまま
    static func formatPrice(_ price: String, currency: String) -> String {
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
    /// 埋め込みの下にツイートの要約を添える
    var showCaption = true
    /// 一覧のように数が多いところでは、画面から外れたら読み込みをやめる（高さは覚えておく）
    var unloadWhenHidden = false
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
                    } else if height > 0 {
                        // 読み込みをやめている間も、同じ高さを空けておく（一覧が跳ねないように）
                        Color.clear.frame(height: height)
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
            .onDisappear { if unloadWhenHidden { visible = false } }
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
