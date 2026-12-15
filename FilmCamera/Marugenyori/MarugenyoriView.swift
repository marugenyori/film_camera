import SwiftUI
import WebKit

/// マルゲニョリ（雑誌）：持ち主（マルゲニョリ）が X でいいねした投稿から選んだ「買ったほうがいいもの」を、雑誌のように見せる。
/// アルバムの下の段の「雑誌」のボタン（カメラ・ゲーム・シール帳と並ぶ）から開く。
/// 表紙 → 目次 → カテゴリごとの特集（色の扉・大きな写真のピックアップ・2 列の誌面）→ 1 品ずつの記事。
/// 持ち主の「文字だけで見にくい」「雑誌みたいにして」で作り直した。シール帳・ひみつのゲームと同じく、アルバムの外の「別の世界」なので、
/// docs/DESIGN.md の 6 色の決まりは当てはめず、明朝の見出し・カテゴリの色・大きな写真で見せる。
/// 一覧は GitHub の main にある marugenyori_picks.json を読む（main に入れるだけで更新できる。読めなければアプリに入れた版）。
/// 商品写真は image_url を AsyncImage で読むだけ（アプリにも GitHub にも画像は入れない）。写真が無い品はカテゴリの色の地に名前。
/// 買う機能は無い。お店のページと、根拠のツイート（X）へのリンクだけ。
struct MarugenyoriView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var file: MarugenyoriPicks.File = MarugenyoriPicks.bundled

    /// カテゴリの並び：JSON の categories の順、無ければ出てきた順
    private var categories: [String] {
        var seen: [String] = []
        for c in file.categories where !seen.contains(c) { seen.append(c) }
        for item in file.items where !seen.contains(item.categoryName) { seen.append(item.categoryName) }
        return seen.filter { c in file.items.contains { $0.categoryName == c } }
    }

    /// カテゴリの中は、いちおし → 写真のある品 → 元の並び
    private func items(in category: String) -> [MarugenyoriPicks.Item] {
        let list = file.items.filter { $0.categoryName == category }
        let top = list.filter(\.topPick)
        let rest = list.filter { !$0.topPick }
        return top + rest.filter(\.hasImage) + rest.filter { !$0.hasImage }
    }

    private func color(for category: String) -> Color {
        let index = categories.firstIndex(of: category) ?? 0
        return Mag.palette[index % Mag.palette.count]
    }

    /// 表紙の写真：いちおしで写真のある品、無ければ写真のある最初の品
    private var coverItem: MarugenyoriPicks.Item? {
        file.items.first { $0.topPick && $0.hasImage } ?? file.items.first(where: \.hasImage) ?? file.items.first
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        cover
                        contents(proxy)
                            .id("contents")
                        ForEach(Array(categories.enumerated()), id: \.element) { index, category in
                            feature(category, number: index + 1)
                                .id(category)
                        }
                        if !file.notFound.isEmpty {
                            notFoundSection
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
            .navigationDestination(for: MarugenyoriPicks.Item.self) { item in
                MarugenyoriArticle(item: item, color: color(for: item.categoryName))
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
        .task {
            if let latest = await MarugenyoriPicks.fetchLatest() { file = latest }
        }
    }

    // MARK: 表紙

    private var cover: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text("MARUGENYORI")
                    .font(.system(size: 46, weight: .black, design: .serif))
                    .tracking(-1)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)
                HStack {
                    Text("マルゲニョリ")
                        .font(Mag.mincho(15, relativeTo: .subheadline))
                    Spacer()
                    Text(issueLabel)
                        .font(.caption.weight(.semibold).monospacedDigit())
                }
                .foregroundStyle(Mag.ink)
                Rectangle().fill(Mag.ink).frame(height: 2).padding(.top, 6)
            }
            .foregroundStyle(Mag.ink)
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)

            ZStack(alignment: .bottomLeading) {
                if let coverItem {
                    NavigationLink(value: coverItem) {
                        ProductPhoto(item: coverItem, color: color(for: coverItem.categoryName), ratio: 4.0 / 5.0, big: true)
                    }
                    .buttonStyle(.plain)
                } else {
                    Mag.ink.aspectRatio(4.0 / 5.0, contentMode: .fit)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("総力特集")
                        .font(.caption.weight(.heavy))
                        .tracking(4)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Rectangle().fill(Color.white))
                        .foregroundStyle(Mag.ink)
                    Text("いいねから選んだ\n買ったほうがいいもの")
                        .font(Mag.mincho(28, relativeTo: .largeTitle))
                        .foregroundStyle(.white)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(file.items.count) 品・\(categories.count) 特集")
                        .font(.subheadline.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                )
                .allowsHitTesting(false)
            }

            // 表紙の見出し（カバーライン）
            VStack(alignment: .leading, spacing: 4) {
                ForEach(categories.prefix(6), id: \.self) { category in
                    HStack(spacing: 8) {
                        Rectangle().fill(color(for: category)).frame(width: 10, height: 10)
                        Text(category)
                            .font(Mag.mincho(16, relativeTo: .body))
                            .foregroundStyle(Mag.ink)
                    }
                }
                if categories.count > 6 {
                    Text("ほか \(categories.count - 6) 特集")
                        .font(.footnote)
                        .foregroundStyle(Mag.gray)
                }
            }
            .padding(20)
        }
    }

    private var issueLabel: String {
        guard let updated = file.updated, !updated.isEmpty else { return "創刊号" }
        return updated.replacingOccurrences(of: "-", with: ".") + " 号"
    }

    // MARK: 目次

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
            ForEach(Array(categories.enumerated()), id: \.element) { index, category in
                Button {
                    withAnimation(.snappy) { proxy.scrollTo(category, anchor: .top) }
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(String(format: "%02d", index + 1))
                            .font(.system(.title3, design: .serif).weight(.black).monospacedDigit())
                            .foregroundStyle(color(for: category))
                        Text(category)
                            .font(Mag.mincho(17, relativeTo: .body))
                            .foregroundStyle(Mag.ink)
                        Spacer(minLength: 8)
                        Text("\(file.items.filter { $0.categoryName == category }.count) 品")
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(Mag.gray)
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

    // MARK: 特集

    private func feature(_ category: String, number: Int) -> some View {
        let list = items(in: category)
        let tint = color(for: category)
        return VStack(alignment: .leading, spacing: 0) {
            // 扉
            VStack(alignment: .leading, spacing: 6) {
                Text(String(format: "FEATURE %02d", number))
                    .font(.caption.weight(.heavy))
                    .tracking(4)
                Text(category)
                    .font(Mag.mincho(34, relativeTo: .largeTitle))
                    .fixedSize(horizontal: false, vertical: true)
                Text("\(list.count) 品")
                    .font(.footnote.weight(.semibold).monospacedDigit())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.top, 44)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint)

            if let first = list.first {
                NavigationLink(value: first) {
                    PickUp(item: first, color: tint)
                }
                .buttonStyle(.plain)
            }

            let rest = Array(list.dropFirst())
            if !rest.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14, alignment: .top),
                                    GridItem(.flexible(), spacing: 14, alignment: .top)],
                          alignment: .leading, spacing: 22) {
                    ForEach(rest) { item in
                        NavigationLink(value: item) {
                            GridArticle(item: item, color: tint)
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

    private var notFoundSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("見つからなかったもの")
                .font(Mag.mincho(20, relativeTo: .title3))
                .foregroundStyle(Mag.ink)
            ForEach(file.notFound) { miss in
                VStack(alignment: .leading, spacing: 6) {
                    Text(miss.name)
                        .font(Mag.mincho(15, relativeTo: .subheadline))
                        .foregroundStyle(Mag.ink)
                    if !miss.note.isEmpty {
                        Text(miss.note)
                            .font(.footnote)
                            .foregroundStyle(Mag.gray)
                    }
                    ForEach(miss.referenceTweets) { tweet in
                        TweetEmbed(tweet: tweet)
                    }
                }
                .padding(.vertical, 8)
                Rectangle().fill(Mag.ink.opacity(0.12)).frame(height: 1)
            }
        }
        .padding(20)
    }

    private var colophon: some View {
        Text("値段と在庫は、それぞれの「確認日」の時点です。「要確認」の品は古いページの写しなどで見たものなので、買う前にお店のページで確かめてください。ツイートの日付は投稿日です。写真の権利はそれぞれのお店・メーカーにあります。")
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
    /// 特集ごとの色（白い字が読める濃さ）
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
}

/// 商品写真。写真が無い・読めないときは、カテゴリの色の地に名前
private struct ProductPhoto: View {
    let item: MarugenyoriPicks.Item
    let color: Color
    var ratio: CGFloat = 1
    var big = false

    var body: some View {
        color
            .aspectRatio(ratio, contentMode: .fit)
            .overlay {
                if let url = MarugenyoriPicks.safeURL(item.imageURL) {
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
            Text(item.categoryName)
                .font(.caption2.weight(.heavy))
                .tracking(2)
                .opacity(0.75)
            Spacer(minLength: 0)
            Text(item.name)
                .font(Mag.mincho(big ? 30 : 17, relativeTo: big ? .largeTitle : .headline))
                .lineLimit(big ? 6 : 5)
                .minimumScaleFactor(0.6)
                .fixedSize(horizontal: false, vertical: false)
        }
        .foregroundStyle(.white)
        .padding(big ? 20 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 写真の上に重ねる札：いちおし・販売の状態（販売中・予約中以外）・要確認
private struct StatusTags: View {
    let item: MarugenyoriPicks.Item

    var body: some View {
        HStack(spacing: 4) {
            if item.topPick { tag("いちおし", fill: Color.accentColor) }
            if !item.status.isEmpty && !item.isAvailable { tag(item.status, fill: Mag.ink) }
            if item.needsCheck { tag("要確認", fill: Color.white, text: Mag.ink) }
        }
    }

    private func tag(_ title: String, fill: Color, text: Color = .white) -> some View {
        Text(title)
            .font(.caption2.weight(.bold))
            .foregroundStyle(text)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(Capsule().fill(fill))
    }
}

/// 特集の最初の 1 品：大きな写真と見出しとリード
private struct PickUp: View {
    let item: MarugenyoriPicks.Item
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ProductPhoto(item: item, color: color, ratio: 4.0 / 3.0, big: true)
                .overlay(alignment: .topLeading) { StatusTags(item: item).padding(12) }
            VStack(alignment: .leading, spacing: 10) {
                Text("PICK UP")
                    .font(.caption.weight(.heavy))
                    .tracking(4)
                    .foregroundStyle(color)
                Text(item.name)
                    .font(Mag.mincho(24, relativeTo: .title2))
                    .foregroundStyle(Mag.ink)
                    .fixedSize(horizontal: false, vertical: true)
                if !item.why.isEmpty {
                    Text(item.why)
                        .font(Mag.mincho(16, bold: false, relativeTo: .body))
                        .foregroundStyle(Mag.ink)
                        .lineSpacing(5)
                        .lineLimit(4)
                }
                HStack(alignment: .firstTextBaseline) {
                    Text(item.priceText)
                        .font(.headline.monospacedDigit())
                        .foregroundStyle(Mag.ink)
                    Text(item.status)
                        .font(.caption)
                        .foregroundStyle(Mag.gray)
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

/// 2 列の誌面の 1 品
private struct GridArticle: View {
    let item: MarugenyoriPicks.Item
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProductPhoto(item: item, color: color, ratio: 1)
                .overlay(alignment: .topLeading) { StatusTags(item: item).padding(6) }
            Text(item.name)
                .font(Mag.mincho(15, relativeTo: .subheadline))
                .foregroundStyle(Mag.ink)
                .lineLimit(3)
                .fixedSize(horizontal: false, vertical: true)
            Text(item.priceText)
                .font(.footnote.weight(.bold).monospacedDigit())
                .foregroundStyle(Mag.ink)
                .lineLimit(2)
            if !item.status.isEmpty {
                Text(item.status)
                    .font(.caption2)
                    .foregroundStyle(Mag.gray)
            }
        }
        .contentShape(Rectangle())
    }
}

/// 1 品の記事
private struct MarugenyoriArticle: View {
    let item: MarugenyoriPicks.Item
    let color: Color

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ProductPhoto(item: item, color: color, ratio: 1, big: true)
                if !item.imageSource.isEmpty {
                    Text("写真：\(item.imageSourceLabel)")
                        .font(.caption2)
                        .foregroundStyle(Mag.gray)
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                }
                VStack(alignment: .leading, spacing: 16) {
                    Text(item.categoryName)
                        .font(.caption.weight(.heavy))
                        .tracking(3)
                        .foregroundStyle(color)
                    Text(item.name)
                        .font(Mag.mincho(26, relativeTo: .title))
                        .foregroundStyle(Mag.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    StatusTags(item: item)
                    if !item.why.isEmpty {
                        Text(item.why)
                            .font(Mag.mincho(18, bold: false, relativeTo: .title3))
                            .foregroundStyle(Mag.ink)
                            .lineSpacing(6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Rectangle().fill(color).frame(width: 40, height: 3)
                    if !item.description.isEmpty {
                        Text(item.description)
                            .font(.body)
                            .foregroundStyle(Mag.ink)
                            .lineSpacing(5)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    dataBox
                    if !item.notes.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("メモ")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Mag.gray)
                            Text(item.notes)
                                .font(.subheadline)
                                .foregroundStyle(Mag.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if let url = MarugenyoriPicks.safeURL(item.shopURL) {
                        Link(destination: url) {
                            HStack {
                                Text("お店のページを開く")
                                Image(systemName: "arrow.up.right")
                            }
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(Capsule().fill(Mag.ink))
                        }
                    }
                    if !item.referenceTweets.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("元のツイート")
                                .font(Mag.mincho(17, relativeTo: .headline))
                                .foregroundStyle(Mag.ink)
                            ForEach(item.referenceTweets) { tweet in
                                TweetEmbed(tweet: tweet)
                            }
                        }
                        .padding(.top, 6)
                    }
                }
                .padding(20)
                .padding(.bottom, 24)
            }
        }
        .background(Mag.paper.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Mag.paper, for: .navigationBar)
    }

    private var dataBox: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("DATA")
                .font(.caption2.weight(.heavy))
                .tracking(3)
                .foregroundStyle(Color.white.opacity(0.5))
            infoRow("値段", item.priceText)
            if !item.shopName.isEmpty { infoRow("お店", item.shopName) }
            if !item.status.isEmpty { infoRow("状態", item.status) }
            if let deadline = item.deadline, !deadline.isEmpty { infoRow("締切", deadline) }
            if let stock = item.stock, !stock.isEmpty { infoRow("在庫", stock) }
            infoRow("確認日", item.checkedOn.isEmpty ? "未確認" : item.checkedOn)
            if item.needsCheck {
                infoRow("要確認", "古いページの写しなどで見た値段・在庫です。買う前にお店で確かめてください")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Mag.ink))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.55))
                .frame(width: 44, alignment: .leading)
            Text(value)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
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
                if height > 0, !tweet.summary.isEmpty {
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
