import SafariServices
import SwiftUI

/// おもしろフラッシュ館：2000年代の「おもしろフラッシュ」の名作へのリンク集（ひみつのゲームの一覧から開く）。
/// 作品そのものは他人の著作物なのでアプリには入れず、作者の公式サイト・Internet Archive（Ruffle でブラウザ再生できるもの）・
/// 当時のページ（Wayback Machine）・解説記事へのリンクだけを並べる。
/// 一覧は GitHub の main にある flash_links.json を読む（main に入れるだけで増やせる。読めなければアプリに入れた版）
struct FlashArchiveView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var catalog: FlashCatalog.File = FlashCatalog.bundled
    @State private var section: Section = .bank
    @State private var tag: String?

    enum Section: String, CaseIterable {
        case bank = "リンクバンク"
        case works = "名作"
    }

    private var works: [FlashWork] { catalog.works }
    @State private var opening: FlashLinkTarget?

    private var tags: [String] {
        var seen: [String] = []
        for work in works where !seen.contains(work.tag) { seen.append(work.tag) }
        return seen
    }

    private var shown: [FlashWork] {
        guard let tag else { return works }
        return works.filter { $0.tag == tag }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("おもしろフラッシュ館")
                            .font(.title.weight(.heavy))
                        Text("2000年代のフラッシュを見られるアーカイブやリンク集と、名作へのリンク。作品は作者のサイトや Internet Archive で見られます（「再生できる」はブラウザでそのまま動きます）。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Picker("表示", selection: $section) {
                        ForEach(Section.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if section == .bank {
                        ForEach(FlashCatalog.siteGroups(catalog.sites), id: \.0) { group, sites in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(group)
                                    .font(.subheadline.weight(.heavy))
                                    .foregroundStyle(FlashCatalog.color(for: group))
                                ForEach(sites) { site in
                                    siteRow(site)
                                }
                            }
                        }
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                chip("すべて", isOn: tag == nil) { tag = nil }
                                ForEach(tags, id: \.self) { item in
                                    chip(item, isOn: tag == item) { tag = item }
                                }
                            }
                        }
                        ForEach(shown) { work in
                            card(work)
                        }
                    }
                    Text("作品の権利は、それぞれの作者にあります。リンク先が消えていたら、Internet Archive の Wayback Machine で探すと見つかることがあります。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.top, 8)
                }
                .padding(20)
            }
            .background(Color(white: 0.08).ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { if let latest = await FlashCatalog.fetchLatest() { catalog = latest } }
        .sheet(item: $opening) { target in
            SafariView(url: target.url).ignoresSafeArea()
        }
    }

    private func chip(_ title: String, isOn: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.bold))
                .foregroundStyle(isOn ? .black : .white)
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(isOn ? FlashCatalog.color(for: title) : Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
    }

    /// リンクバンクの 1 行（押すとアプリの中のブラウザで開く）
    private func siteRow(_ site: FlashSite) -> some View {
        Button {
            if let url = URL(string: site.url) { opening = FlashLinkTarget(url: url) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(site.title)
                        .font(.subheadline.weight(.bold))
                        .multilineTextAlignment(.leading)
                    Text(site.note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                    Text(URL(string: site.url)?.host() ?? site.url)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.tertiary)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(FlashCatalog.color(for: site.tag))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.07)))
        }
        .buttonStyle(.plain)
    }

    private func card(_ work: FlashWork) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(work.tag)
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.black)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(FlashCatalog.color(for: work.tag)))
                Text(work.title)
                    .font(.headline)
                Spacer(minLength: 0)
            }
            Text([work.author, work.year.isEmpty ? nil : work.year + "年"].compactMap { $0 }.joined(separator: "・"))
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(work.note)
                .font(.subheadline)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(work.links) { link in
                    Button {
                        if let url = URL(string: link.url) { opening = FlashLinkTarget(url: url) }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: link.label.contains("再生") ? "play.circle.fill" : "arrow.up.right.square")
                            Text(link.label)
                                .multilineTextAlignment(.leading)
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(link.label.contains("再生") ? FlashCatalog.color(for: work.tag) : .white.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}

/// 作品 1 つ
struct FlashWork: Codable, Identifiable, Hashable {
    struct Link: Codable, Identifiable, Hashable {
        let label: String
        let url: String
        var id: String { url }
    }

    let id: String
    let title: String
    let author: String
    let year: String
    let tag: String
    let note: String
    let links: [Link]
}

/// リンクバンクの 1 件（アーカイブのサイト・リンク集・読みもの）
struct FlashSite: Codable, Identifiable, Hashable {
    let id: String
    let title: String
    let tag: String
    let note: String
    let url: String
}

private struct FlashLinkTarget: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// 一覧の読み込み（アプリに入れた版と、GitHub の最新版）
enum FlashCatalog {
    struct File: Codable {
        var works: [FlashWork] = []
        var sites: [FlashSite] = []

        init() {}

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            works = try c.decodeIfPresent([FlashWork].self, forKey: .works) ?? []
            sites = try c.decodeIfPresent([FlashSite].self, forKey: .sites) ?? []
        }
    }

    /// リンクバンクを種類ごとに（JSON に出てきた順）
    static func siteGroups(_ sites: [FlashSite]) -> [(String, [FlashSite])] {
        var order: [String] = []
        for site in sites where !order.contains(site.tag) { order.append(site.tag) }
        return order.map { tag in (tag, sites.filter { $0.tag == tag }) }
    }

    private static let remote = URL(string:
        "https://raw.githubusercontent.com/marugenyori/film_camera/main/FilmCamera/Game/Flash/flash_links.json")!

    static var bundled: File {
        guard let url = Bundle.main.url(forResource: "flash_links", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return File() }
        return file
    }

    static func fetchLatest() async -> File? {
        var request = URLRequest(url: remote, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let file = try? JSONDecoder().decode(File.self, from: data),
              !file.works.isEmpty || !file.sites.isEmpty else { return nil }
        return file
    }

    /// 種類ごとの色
    static func color(for tag: String) -> Color {
        switch tag {
        case "ギャグ": return .yellow
        case "泣ける": return .cyan
        case "空耳": return .orange
        case "AA": return .mint
        case "音楽": return .pink
        case "アニメ": return .purple
        case "テンプレ": return .green
        case "アーカイブ": return .orange
        case "リンク集": return .pink
        case "道具": return .mint
        case "読みもの": return .cyan
        default: return .white
        }
    }
}

/// アプリの中で開くブラウザ（Internet Archive の Flash の再生も、ここで動く）
private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        SFSafariViewController(url: url)
    }

    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
