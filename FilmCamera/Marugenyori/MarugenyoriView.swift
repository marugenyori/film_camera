import SwiftUI
import WebKit

/// archive（雑誌）：持ち主（マルゲニョリ）が X でいいねしたものを、1 件ずつ深掘りして雑誌のように見せる。
/// アルバムの下の段の「雑誌」のボタン（カメラ・ゲーム・シール帳と並ぶ）から開く。
/// 表紙 → 目次（号の一覧）→ 週ごとの号（色の扉・大きな写真のリード・2 列の誌面）→ 1 件ずつの記事。
/// 持ち主の「マルゲニョリではなくて、archive ってタイトルにして」「あくまで、購入を勧めるものではなくて、いいねしたものをふかぼるはなしね」
/// 「ものじゃなくても、関連イベントや、背景などに feature して」「フィギュアみて、フィギュア飾る棚を紹介するのはおかしい」（2026年12月15日）で、
/// 「買ったほうがいいもの」の雑誌（ビルド 456〜465）から、いいねそのものの記事だけの雑誌に変えた。おすすめの品・値段・お店のボタンは出さない。
/// 号は週ごと（新しい号が先）。いいねした日の記録は無いので、ツイートの投稿日（posted_on）の週で分ける。データに号（issue）があればそれを使う。
/// 見た目は 456 の雑誌のまま（明朝の見出し・号ごとの色・大きな写真）。シール帳・ひみつのゲームと同じ「別の世界」なので docs/DESIGN.md の 6 色の決まりは当てはめない。
/// 写真は image_url を AsyncImage で読むだけ（アプリにも GitHub にも画像は入れない）。写真が無い記事は号の色の地に題名。
struct MarugenyoriView: View {
    @Environment(\.dismiss) private var dismiss
    private let archive = MarugenyoriLikes.Archive.bundled

    private func color(for issue: MarugenyoriLikes.Issue) -> Color {
        Mag.palette[(issue.volume - 1) % Mag.palette.count]
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        cover
                        contents(proxy)
                            .id("contents")
                        ForEach(archive.issues) { issue in
                            IssueSection(issue: issue, color: color(for: issue))
                                .id(issue.id)
                        }
                        colophon
                    }
                }
                .background(Mag.paper.ignoresSafeArea())
                .overlay(alignment: .bottomTrailing) {
                    Button {
                        withAnimation(.snappy) { proxy.scrollTo("contents", anchor: .top) }
                    } label: {
                        Label("目次", systemImage: "list.bullet")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(Mag.ink))
                    }
                    .buttonStyle(.plain)
                    .padding(16)
                }
            }
            .navigationDestination(for: MarugenyoriLikes.Like.self) { like in
                if let issue = archive.issue(of: like) {
                    LikeArticle(like: like, issue: issue, color: color(for: issue))
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Mag.paper, for: .navigationBar)
        }
        .preferredColorScheme(.light)
        .tint(Mag.ink)
    }

    // MARK: 表紙

    private var latest: MarugenyoriLikes.Issue? { archive.issues.first }

    /// 表紙の写真：最新号で写真のある記事、無ければ新しい号から順に写真のある記事
    private var coverStory: MarugenyoriLikes.Like? {
        if let latest, let story = latest.likes.first(where: \.hasImage) { return story }
        for issue in archive.issues {
            if let story = issue.likes.first(where: \.hasImage) { return story }
        }
        return latest?.likes.first
    }

    private var cover: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("archive")
                    .font(.system(size: 54, weight: .black, design: .serif))
                    .tracking(-1)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                HStack {
                    Text("いいねの深掘り")
                        .font(Mag.mincho(15, relativeTo: .subheadline))
                    Spacer()
                    if let latest {
                        Text("VOL.\(latest.volume)　\(latest.label)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                    }
                }
                Rectangle().fill(Mag.ink).frame(height: 2).padding(.top, 6)
            }
            .foregroundStyle(Mag.ink)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)

            if let story = coverStory, let issue = archive.issue(of: story) {
                NavigationLink(value: story) {
                    ZStack(alignment: .bottomLeading) {
                        LikePhoto(like: story, color: color(for: issue), ratio: 4.0 / 5.0, big: true)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(issue.id == latest?.id ? "最新号" : "VOL.\(issue.volume)")
                                .font(.caption.weight(.heavy))
                                .tracking(4)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Rectangle().fill(Color.white))
                                .foregroundStyle(Mag.ink)
                            Text(story.title)
                                .font(Mag.mincho(26, relativeTo: .largeTitle))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.leading)
                                .lineLimit(4)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                        )
                    }
                }
                .buttonStyle(.plain)
            }

            // 表紙の見出し：最新号の記事
            if let latest {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(latest.likes.prefix(5)) { like in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Rectangle().fill(color(for: latest)).frame(width: 10, height: 10)
                            Text(like.title)
                                .font(Mag.mincho(16, relativeTo: .body))
                                .foregroundStyle(Mag.ink)
                                .lineLimit(2)
                        }
                    }
                }
                .padding(20)
            }
        }
    }

    // MARK: 目次（号の一覧。新しい号が先）

    private func contents(_ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("CONTENTS")
                .font(.caption.weight(.heavy))
                .tracking(4)
                .foregroundStyle(Mag.gray)
            Text("目次")
                .font(Mag.mincho(26, relativeTo: .title))
                .foregroundStyle(Mag.ink)
                .padding(.bottom, 10)
            ForEach(archive.issues) { issue in
                Button {
                    withAnimation(.snappy) { proxy.scrollTo(issue.id, anchor: .top) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(String(format: "%02d", issue.volume))
                            .font(.system(.title3, design: .serif).weight(.black).monospacedDigit())
                            .foregroundStyle(color(for: issue))
                            .frame(minWidth: 34, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(issue.label)
                                .font(.footnote.weight(.semibold).monospacedDigit())
                                .foregroundStyle(Mag.gray)
                            Text(issue.likes.map(\.title).joined(separator: "／"))
                                .font(Mag.mincho(15, relativeTo: .body))
                                .foregroundStyle(Mag.ink)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Mag.gray)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Rectangle().fill(Mag.ink.opacity(0.12)).frame(height: 1)
            }
        }
        .padding(20)
        .padding(.bottom, 12)
    }

    private var colophon: some View {
        Text("号は、ツイートの投稿日の週で分けています（いいねした日の記録は無いため）。写真の権利は、それぞれの持ち主にあります。")
            .font(.caption2)
            .foregroundStyle(Mag.gray)
            .padding(20)
            .padding(.bottom, 60)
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

    static func date(_ text: String) -> String {
        text.replacingOccurrences(of: "-", with: ".")
    }
}

/// 記事の写真。写真が無い・読めないときは、号の色の地に題名
private struct LikePhoto: View {
    let like: MarugenyoriLikes.Like
    let color: Color
    var ratio: CGFloat = 1
    var big = false

    var body: some View {
        color
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                if let url = MarugenyoriPicks.safeURL(like.imageURL) {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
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
        VStack(alignment: .leading, spacing: big ? 10 : 6) {
            Text(like.category)
                .font(.caption2.weight(.heavy))
                .tracking(2)
                .opacity(0.75)
            Spacer(minLength: 0)
            Text(like.title)
                .font(Mag.mincho(big ? 30 : 17, relativeTo: big ? .largeTitle : .headline))
                .lineLimit(big ? 6 : 5)
                .minimumScaleFactor(0.6)
        }
        .foregroundStyle(.white)
        .padding(big ? 20 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 1 つの号：色の扉 → 最初の記事は大きな写真のリード → 残りは 2 列
private struct IssueSection: View {
    let issue: MarugenyoriLikes.Issue
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 扉
            VStack(alignment: .leading, spacing: 6) {
                Text("VOL.\(issue.volume)")
                    .font(.caption.weight(.heavy))
                    .tracking(4)
                Text(issue.label)
                    .font(Mag.mincho(30, relativeTo: .largeTitle))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(issue.likes.count) 本")
                    .font(.footnote.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.top, 44)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color)

            if let first = issue.likes.first {
                NavigationLink(value: first) {
                    LeadStory(like: first, color: color)
                }
                .buttonStyle(.plain)
            }

            let rest = Array(issue.likes.dropFirst())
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
            LikePhoto(like: like, color: color, ratio: 4.0 / 3.0, big: true)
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

/// いいね 1 件の記事：写真 → 見出し → 元のツイート → 背景 → 見どころ → 関連イベント・見られる所 → まとめ → 手に入る所
private struct LikeArticle: View {
    let like: MarugenyoriLikes.Like
    let issue: MarugenyoriLikes.Issue
    let color: Color

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                LikePhoto(like: like, color: color, ratio: 1, big: true)
                if like.hasImage && !like.imageSource.isEmpty {
                    Text("写真：\(MarugenyoriLikes.siteName(like.imageSource))")
                        .font(.caption2)
                        .foregroundStyle(Mag.gray)
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                }
                VStack(alignment: .leading, spacing: 16) {
                    Text("VOL.\(issue.volume)　\(like.category)")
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
                    placeSection("まとめられている所", like.whereCollected)
                    placeSection("手に入る所", like.whereToBuy)
                }
                .padding(20)
                .padding(.bottom, 24)
            }
        }
        .background(Mag.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Mag.paper, for: .navigationBar)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(Mag.mincho(17, relativeTo: .headline))
            .foregroundStyle(Mag.ink)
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

/// 外のページへのリンクの 1 行（名前・ひとこと・確認した日・↗）。値段は出さない（買うことを勧める記事ではないので）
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
        let whereToBuy: [Place]
        let whereToSee: [Place]
        let whereCollected: [Place]
        /// データが号を持っているとき（週の始まりの日 yyyy-MM-dd と、表示の名前）
        let issueKey: String
        let issueLabel: String
        var id: String { tweetID.isEmpty ? url : tweetID }
        var hasImage: Bool { MarugenyoriPicks.safeURL(imageURL) != nil }

        var tweet: MarugenyoriPicks.Tweet {
            MarugenyoriPicks.Tweet(tweetID: tweetID, url: url, summary: summary, postedOn: postedOn)
        }

        static func == (a: Like, b: Like) -> Bool { a.id == b.id }
        func hash(into hasher: inout Hasher) { hasher.combine(id) }

        enum CodingKeys: String, CodingKey {
            case tweetID = "tweet_id", url, postedOn = "posted_on", category, title, summary, about, highlights
            case imageURL = "image_url", imageSource = "image_source"
            case whereToBuy = "where_to_buy", whereToSee = "where_to_see", whereCollected = "where_collected"
            case weekStart = "week_start", issueWeekStart = "issue_week_start", issue, issueLabel = "issue_label"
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
            let start = c.flexibleString(.weekStart)
            issueKey = start.isEmpty ? c.flexibleString(.issueWeekStart) : start
            let label = c.flexibleString(.issueLabel)
            issueLabel = label.isEmpty ? c.flexibleString(.issue) : label
        }
    }

    /// 週ごとの号
    struct Issue: Identifiable {
        /// 週の始まり（月曜）の日 yyyy-MM-dd。日付の無いいいねは "unknown"
        let id: String
        let label: String
        let volume: Int
        let likes: [Like]
    }

    struct Archive {
        /// 新しい号が先
        let issues: [Issue]
        private let issueByLike: [String: Int]

        func issue(of like: Like) -> Issue? {
            issueByLike[like.id].map { issues[$0] }
        }

        init(likes: [Like]) {
            var groups: [String: [Like]] = [:]
            var labels: [String: String] = [:]
            for like in likes {
                let key = like.issueKey.isEmpty ? Self.weekStart(of: like.postedOn) ?? "unknown" : like.issueKey
                groups[key, default: []].append(like)
                if !like.issueLabel.isEmpty { labels[key] = like.issueLabel }
            }
            // 号の番号は古い号から 1, 2, 3…。日付の無い号は最後
            let ordered = groups.keys.filter { $0 != "unknown" }.sorted()
            var result: [Issue] = []
            for (index, key) in ordered.enumerated() {
                let list = (groups[key] ?? []).sorted { $0.postedOn > $1.postedOn }
                result.append(Issue(id: key, label: labels[key] ?? Self.label(forWeekStarting: key), volume: index + 1, likes: list))
            }
            result.reverse()
            if let unknown = groups["unknown"] {
                result.append(Issue(id: "unknown", label: "日付のわからないいいね", volume: ordered.count + 1, likes: unknown))
            }
            issues = result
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

        private static var calendar: Calendar {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "Asia/Tokyo") ?? .current
            cal.firstWeekday = 2
            return cal
        }

        private static func formatter(_ format: String) -> DateFormatter {
            let f = DateFormatter()
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = format
            return f
        }

        /// 投稿日の週の月曜（yyyy-MM-dd）
        static func weekStart(of day: String) -> String? {
            let day = String(day.prefix(10))
            let f = formatter("yyyy-MM-dd")
            guard let date = f.date(from: day),
                  let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start else { return nil }
            return f.string(from: start)
        }

        /// 「2026.12.07 – 12.13」
        static func label(forWeekStarting key: String) -> String {
            let f = formatter("yyyy-MM-dd")
            guard let start = f.date(from: key),
                  let end = calendar.date(byAdding: .day, value: 6, to: start) else { return key }
            let sameYear = calendar.component(.year, from: start) == calendar.component(.year, from: end)
            return formatter("yyyy.MM.dd").string(from: start) + " – " + formatter(sameYear ? "MM.dd" : "yyyy.MM.dd").string(from: end)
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
