import SwiftUI

/// マルゲニョリのページ：持ち主（マルゲニョリ）が X でいいねした投稿から選んだ「買ったほうがいいもの」を、1 品ずつ詳しく紹介する。
/// アルバムの右上の「…」→「マルゲニョリ（買ったほうがいいもの）」から開く。カテゴリごとの見出しつきで、上の列から各カテゴリへ飛べる。
/// 一覧は GitHub の main にある marugenyori_picks.json を読む（main に入れるだけで更新できる。読めなければアプリに入れた版）。
/// 買う機能は無い。お店のページと、根拠のツイート（X）へのリンクだけ。
struct MarugenyoriView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var file: MarugenyoriPicks.File = MarugenyoriPicks.bundled
    @State private var current: String?

    /// カテゴリの並び：JSON の categories の順、無ければ出てきた順
    private var categories: [String] {
        var seen: [String] = []
        for c in file.categories where !seen.contains(c) { seen.append(c) }
        for item in file.items where !seen.contains(item.categoryName) { seen.append(item.categoryName) }
        return seen.filter { c in file.items.contains { $0.categoryName == c } }
    }

    /// カテゴリの中は、いちおしが先、あとは元の並び
    private func items(in category: String) -> [MarugenyoriPicks.Item] {
        let list = file.items.filter { $0.categoryName == category }
        return list.filter(\.topPick) + list.filter { !$0.topPick }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
                        header
                            .padding(.horizontal, 16)
                            .padding(.bottom, 4)
                        if file.items.isEmpty {
                            Text("まだ何も入っていません。")
                                .font(.footnote)
                                .foregroundStyle(Deck.print)
                                .padding(.horizontal, 16)
                        }
                        ForEach(categories, id: \.self) { category in
                            Section {
                                ForEach(items(in: category)) { item in
                                    MarugenyoriCard(item: item)
                                        .padding(.horizontal, 16)
                                }
                            } header: {
                                sectionHeader(category)
                                    .id(category)
                            }
                        }
                        if !file.notFound.isEmpty {
                            notFoundSection
                                .padding(.horizontal, 16)
                        }
                        Text("値段と在庫は、それぞれの「確認日」の時点です。「要確認」の品は古いページの写しなどで見たものなので、買う前にお店のページで確かめてください。ツイートの日付は投稿日です。")
                            .font(.caption2)
                            .foregroundStyle(Deck.print)
                            .padding(.horizontal, 16)
                            .padding(.top, 4)
                            .padding(.bottom, 24)
                    }
                }
                .background(Deck.body.ignoresSafeArea())
                .safeAreaInset(edge: .top, spacing: 0) {
                    if categories.count > 1 {
                        categoryBar(proxy)
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .principal) {
                    Text("マルゲニョリ")
                        .font(.headline)
                        .foregroundStyle(Deck.ink)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .preferredColorScheme(.light)
        .tint(Deck.ink)
        .task {
            if let latest = await MarugenyoriPicks.fetchLatest() { file = latest }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("買ったほうがいいもの")
                .font(.title2.weight(.bold))
                .foregroundStyle(Deck.ink)
            Text("X でいいねした投稿から選んだ \(file.items.count) 品を、理由と元のツイートといっしょに紹介します。上の見出しを押すと、そのカテゴリへ飛びます。")
                .font(.footnote)
                .foregroundStyle(Deck.print)
            if let updated = file.updated, !updated.isEmpty {
                Text("更新 \(updated)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(Deck.print)
            }
        }
        .padding(.top, 8)
    }

    /// 上に固定したカテゴリの列。押すとそのカテゴリの見出しへ飛ぶ
    private func categoryBar(_ proxy: ScrollViewProxy) -> some View {
        ScrollViewReader { bar in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(categories, id: \.self) { category in
                        chip("\(category) \(file.items.filter { $0.categoryName == category }.count)",
                             isOn: current == category) {
                            current = category
                            withAnimation(.snappy) {
                                proxy.scrollTo(category, anchor: .top)
                                bar.scrollTo(category, anchor: .center)
                            }
                        }
                        .id(category)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
        }
        .background(Deck.body)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Deck.print.opacity(0.25)).frame(height: 0.5)
        }
    }

    private func sectionHeader(_ category: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(category)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Deck.ink)
            Spacer()
            Text("\(file.items.filter { $0.categoryName == category }.count) 品")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Deck.print)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Deck.body)
        .onAppear { current = category }
    }

    private var notFoundSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("見つからなかったもの")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Deck.ink)
            ForEach(file.notFound) { miss in
                VStack(alignment: .leading, spacing: 4) {
                    Text(miss.name)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Deck.ink)
                    if !miss.note.isEmpty {
                        Text(miss.note)
                            .font(.caption)
                            .foregroundStyle(Deck.print)
                    }
                    ForEach(miss.referenceTweets) { tweet in
                        TweetRow(tweet: tweet)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Deck.key.opacity(0.6)))
            }
        }
        .padding(.top, 8)
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isOn ? AnyShapeStyle(Deck.orange) : AnyShapeStyle(Deck.print.opacity(0.35)))
                    .frame(width: 5, height: 5)
                Text(title)
                    .font(.footnote.weight(isOn ? .bold : .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Deck.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Capsule().fill(Deck.key))
        }
        .buttonStyle(.plain)
    }
}

/// 1 品のカード
private struct MarugenyoriCard: View {
    let item: MarugenyoriPicks.Item

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 10) {
                        if item.topPick {
                            Text("いちおし")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Deck.ink)
                        }
                        if !item.status.isEmpty {
                            // 買える状態のときだけランプをつける
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(item.isAvailable ? AnyShapeStyle(Deck.orange) : AnyShapeStyle(Deck.print.opacity(0.35)))
                                    .frame(width: 5, height: 5)
                                Text(item.status)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(item.isAvailable ? Deck.ink : Deck.print)
                            }
                        }
                        if item.needsCheck {
                            Label("要確認", systemImage: "exclamationmark.circle")
                                .labelStyle(.titleAndIcon)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Deck.ink)
                        }
                    }
                    Text(item.name)
                        .font(.headline)
                        .foregroundStyle(Deck.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            // 値段・店・締切・確認日は黒い窓にまとめる
            VStack(alignment: .leading, spacing: 6) {
                infoRow("値段", item.priceText)
                if !item.shopName.isEmpty { infoRow("お店", item.shopName) }
                if let deadline = item.deadline, !deadline.isEmpty { infoRow("締切", deadline) }
                if let stock = item.stock, !stock.isEmpty { infoRow("在庫", stock) }
                infoRow("確認日", item.checkedOn.isEmpty ? "未確認" : item.checkedOn)
                if item.needsCheck {
                    infoRow("要確認", "古いページの写しなどで見た値段・在庫です。買う前にお店で確かめてください")
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Deck.display))

            if !item.why.isEmpty {
                section("選んだ理由", item.why)
            }
            if !item.description.isEmpty {
                section("どんなもの", item.description)
            }
            if !item.notes.isEmpty {
                section("メモ", item.notes)
            }

            if let url = MarugenyoriPicks.safeURL(item.shopURL) {
                Link(destination: url) {
                    Label("お店のページを開く", systemImage: "bag")
                        .font(.footnote.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                }
                .buttonStyle(MarugenyoriKeyStyle())
            }

            if !item.referenceTweets.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("元のツイート")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Deck.print)
                    ForEach(item.referenceTweets) { tweet in
                        TweetRow(tweet: tweet)
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Deck.key))
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.5))
                .frame(width: 44, alignment: .leading)
            Text(value)
                .font(.footnote.monospacedDigit())
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func section(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(Deck.print)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(Deck.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 根拠のツイート 1 件：要約・投稿日・X で開く
private struct TweetRow: View {
    let tweet: MarugenyoriPicks.Tweet

    var body: some View {
        let content = VStack(alignment: .leading, spacing: 4) {
            if !tweet.summary.isEmpty {
                Text(tweet.summary)
                    .font(.footnote)
                    .foregroundStyle(Deck.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 6) {
                if !tweet.postedOn.isEmpty {
                    Text("投稿 \(tweet.postedOn)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(Deck.print)
                }
                Spacer(minLength: 0)
                if MarugenyoriPicks.safeURL(tweet.url) != nil {
                    Label("X で開く", systemImage: "arrow.up.right")
                        .labelStyle(.titleAndIcon)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Deck.ink)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(Deck.print.opacity(0.3), lineWidth: 1)
        )

        if let url = MarugenyoriPicks.safeURL(tweet.url) {
            Link(destination: url) { content }
                .buttonStyle(.plain)
        } else {
            content
        }
    }
}

/// アルバムのキーと同じ決まり：ぼかしなしの影 2pt、押すと沈む
private struct MarugenyoriKeyStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(Deck.ink)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Deck.body)
                    .shadow(color: .black.opacity(pressed ? 0 : 0.22), radius: 0, x: 0, y: pressed ? 0 : 2)
            )
            .offset(y: pressed ? 2 : 0)
            .animation(.snappy(duration: 0.08), value: pressed)
    }
}

// MARK: - データ

enum MarugenyoriPicks {
    struct Tweet: Decodable, Identifiable {
        let tweetID: String
        let url: String
        let summary: String
        let postedOn: String
        var id: String { tweetID.isEmpty ? url : tweetID }

        enum CodingKeys: String, CodingKey {
            case tweetID = "tweet_id", url, summary, postedOn = "posted_on"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            tweetID = c.flexibleString(.tweetID)
            url = c.flexibleString(.url)
            summary = c.flexibleString(.summary)
            postedOn = c.flexibleString(.postedOn)
        }
    }

    struct Item: Decodable, Identifiable {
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
        var id: String { key.isEmpty ? name + shopURL : key }
        var categoryName: String { category.isEmpty ? "そのほか" : category }
        /// 「販売中・予約中」のときだけ買える状態としてランプをつける
        var isAvailable: Bool { status.hasPrefix("販売中") }

        enum CodingKeys: String, CodingKey {
            case name, category, topPick = "top_pick", why, desc = "description", price, currency
            case shopName = "shop_name", shopURL = "shop_url", deadline, stock
            case checkedOn = "checked_on", referenceTweets = "reference_tweets"
            case status, needsCheck = "needs_check", notes, key = "id"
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
