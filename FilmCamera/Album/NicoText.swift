import SwiftUI

// MARK: - ニコニコ動画のコメント風の文字とアスキーアート
//
// 持ち主の「スタンプっていうかテキストね」「大きさを指定できたり」「アスキーアートをいれれたい」
// 「ニコニコ動画のノリを参考にして」（2026年12月27日）で足した。
// - 1 行の文字：白い太字に黒いふち（ニコニコのコメントのような見た目）
// - 2 行以上（アスキーアート）：半角 1 マス・全角 2 マスのます目に 1 字ずつ置く（`AAText`）。
//   iPhone には日本語の等幅フォントがないので、ふつうに描くと行がずれる。ます目に置けば、どの行もそろう

/// アスキーアートの 1 字が何マスか（半角 1・全角 2）。日本の等幅の約束どおり、ギリシャ文字・罫線・記号などのあいまいな字も 2 マス
enum AAWidth {
    static func of(_ character: Character) -> Int {
        let scalars = character.unicodeScalars
        guard let value = scalars.first?.value else { return 1 }
        if value < 0x20 { return 0 }
        if value <= 0x7E { return 1 }
        // 半角カナ（ﾟ∀ﾟ の ﾟ など）
        if (0xFF61...0xFF9F).contains(value) { return 1 }
        // 絵文字として出る字
        if scalars.contains(where: { $0.value == 0xFE0F }) { return 2 }
        for range in wide where range.contains(value) { return 2 }
        return 1
    }

    static func of(line: String) -> Int {
        line.reduce(0) { $0 + of($1) }
    }

    /// 全角・あいまいな字の範囲（UAX #11 の W・F と、日本語でよく全角で使う A）
    private static let wide: [ClosedRange<UInt32>] = [
        0x1100...0x115F, 0x2E80...0x303E, 0x3041...0x33FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xA000...0xA4CF,
        0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFF60, 0xFFE0...0xFFE6,
        0x1F300...0x1F64F, 0x1F900...0x1F9FF, 0x20000...0x3FFFD,
        // あいまいな字（ギリシャ・キリル、‐〜…、※、℃、矢印、数学記号、丸数字、罫線・ブロック・図形・記号）。
        // ´ ° × などラテン 1 の字は、iPhone の字の形が細いので半角（2026年12月28日、顔文字のすき間が開きすぎたので）
        0x391...0x3C9, 0x401...0x451, 0x2010...0x2027, 0x2030...0x203B, 0x2103...0x2103, 0x2116...0x2116,
        0x2160...0x2169, 0x2190...0x21FF, 0x2200...0x22FF, 0x2312...0x2312, 0x2460...0x24FF, 0x2500...0x27BF,
    ]
}

/// 文字のふちの色：明るい文字には黒、暗い文字には白
enum TextEdge {
    static func color(for color: Color) -> Color {
        var white: CGFloat = 0
        UIColor(color).getWhite(&white, alpha: nil)
        return white > 0.35 ? .black : .white
    }

    /// ふちを描く 8 方向
    static let offsets: [CGSize] = [
        CGSize(width: -1, height: -1), CGSize(width: 0, height: -1), CGSize(width: 1, height: -1),
        CGSize(width: -1, height: 0), CGSize(width: 1, height: 0),
        CGSize(width: -1, height: 1), CGSize(width: 0, height: 1), CGSize(width: 1, height: 1),
    ]
}

/// ニコニコのコメント風の 1 行の文字：太いゴシックに黒いふち
struct NicoText: View {
    let text: String
    let color: Color
    /// 文字の大きさ（pt）
    let size: CGFloat

    var body: some View {
        let edge = TextEdge.color(for: color)
        let width = max(size * 0.07, 1)
        let font = Font.custom("HiraginoSans-W7", size: size)
        ZStack {
            ForEach(TextEdge.offsets.indices, id: \.self) { index in
                Text(text)
                    .font(font)
                    .foregroundStyle(edge)
                    .offset(x: TextEdge.offsets[index].width * width, y: TextEdge.offsets[index].height * width)
            }
            Text(text)
                .font(font)
                .foregroundStyle(color)
        }
        .lineLimit(1)
        .fixedSize()
        .padding(width)
    }
}

/// アスキーアート：1 字ずつ、半角 1 マス・全角 2 マスのます目に置く。ふちどりつき
struct AAText: View {
    let text: String
    let color: Color
    /// 文字の大きさ（pt）。半角 1 マスはこの半分の幅
    let size: CGFloat

    var body: some View {
        let lines = Self.lines(text)
        let columns = max(lines.map { AAWidth.of(line: $0) }.max() ?? 1, 1)
        let cell = size * 0.5
        let lineHeight = size * 1.12
        let pad = size * 0.12
        let edge = TextEdge.color(for: color)
        let edgeWidth = max(size * 0.07, 0.8)
        Canvas { context, _ in
            for (row, line) in lines.enumerated() {
                var column = 0
                for character in line {
                    let span = AAWidth.of(character)
                    guard span > 0 else { continue }
                    defer { column += span }
                    if character == " " || character == "\u{3000}" { continue }
                    let center = CGPoint(x: pad + (CGFloat(column) + CGFloat(span) / 2) * cell,
                                         y: pad + (CGFloat(row) + 0.5) * lineHeight)
                    let ascii = character.isASCII
                    // 半角の英数字は Menlo（幅 0.6）を 0.5 に縮めて、マスにぴったり入れる
                    let font: Font = ascii ? .custom("Menlo-Bold", size: size) : .custom("HiraginoSans-W6", size: size)
                    let squeeze: CGFloat = ascii ? 0.83 : 1
                    let back = context.resolve(Text(String(character)).font(font).foregroundColor(edge))
                    let front = context.resolve(Text(String(character)).font(font).foregroundColor(color))
                    var glyph = context
                    glyph.translateBy(x: center.x, y: center.y)
                    glyph.scaleBy(x: squeeze, y: 1)
                    for offset in TextEdge.offsets {
                        glyph.draw(back, at: CGPoint(x: offset.width * edgeWidth / squeeze, y: offset.height * edgeWidth),
                                   anchor: .center)
                    }
                    glyph.draw(front, at: .zero, anchor: .center)
                }
            }
        }
        .frame(width: CGFloat(columns) * cell + pad * 2, height: CGFloat(lines.count) * lineHeight + pad * 2)
    }

    static func lines(_ text: String) -> [String] {
        text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }

    /// 2 行以上ならアスキーアートとして描く
    static func isArt(_ text: String) -> Bool {
        text.contains("\n")
    }
}

/// ニコニコ動画のノリの枠（テンプレートは `AATemplates`）
enum NicoPresets {
    /// 「＿人人人＿ ＞ 突然の死 ＜ ￣Y^Y^Y￣」の枠で囲む（1 行の文字だけ）
    static func frame(_ text: String) -> String {
        let line = text.replacingOccurrences(of: "\n", with: " ")
        let width = AAWidth.of(line: line)
        // 中の行は「＞　」＋文字＋「　＜」。上の「人」は 2 マスずつなので、中の幅に合わせて数を決める
        let people = max((width + 4 + 1) / 2, 2)
        let inner = people * 2 + 4
        let space = inner - 8 - width
        let left = String(repeating: " ", count: space / 2)
        let right = String(repeating: " ", count: space - space / 2)
        let top = "＿" + String(repeating: "人", count: people) + "＿"
        let middle = "＞　" + left + line + right + "　＜"
        let bottom = "￣" + String(String(repeating: "Y^", count: people).dropLast()) + " ￣"
        return [top, middle, bottom].joined(separator: "\n")
    }
}

/// 自分で入れたアスキーアート（端末に 30 件まで）
@MainActor
final class MyAsciiArts: ObservableObject {
    static let shared = MyAsciiArts()
    private let key = "myAsciiArts"
    @Published private(set) var items: [String]

    private init() {
        items = UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    func remember(_ text: String) {
        items.removeAll { $0 == text }
        items.insert(text, at: 0)
        if items.count > 30 { items.removeLast(items.count - 30) }
        UserDefaults.standard.set(items, forKey: key)
    }

    func remove(_ text: String) {
        items.removeAll { $0 == text }
        UserDefaults.standard.set(items, forKey: key)
    }
}

/// アスキーアートを入れる・貼りつける画面（下に見本が出る）
struct AAComposer: View {
    let initial: String
    let tint: Color
    let onDone: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var mine = MyAsciiArts.shared
    @State private var text = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                // 見本（写真の上を思わせる暗い地）
                ScrollView([.horizontal, .vertical]) {
                    AAText(text: text.isEmpty ? "（ここに出ます）" : text, color: tint, size: 18)
                        .padding(12)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 170)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.25)))

                TextEditor(text: $text)
                    .font(.system(size: 15, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .scrollContentBackground(.hidden)
                    .padding(6)
                    .frame(minHeight: 120)
                    .background(RoundedRectangle(cornerRadius: 12).fill(Color(white: 0.95)))
                    .overlay(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("アスキーアートを入れる・貼りつける\n（コピーしたものもそのまま使えます）")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(12)
                                .allowsHitTesting(false)
                        }
                    }

                HStack {
                    Button("突然の死の枠で囲む") {
                        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !line.isEmpty, !AAText.isArt(line) { text = NicoPresets.frame(line) }
                    }
                    .disabled(text.isEmpty || AAText.isArt(text.trimmingCharacters(in: .whitespacesAndNewlines)))
                    Spacer()
                    Button("消す") { text = "" }
                        .disabled(text.isEmpty)
                }
                .font(.subheadline.weight(.semibold))

                if !mine.items.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("じぶんの AA（長押しで消す）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(mine.items, id: \.self) { item in
                                    Button { text = item } label: {
                                        AAText(text: item, color: .white, size: 8)
                                            .frame(maxWidth: 110, maxHeight: 60)
                                            .clipped()
                                            .padding(6)
                                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.3)))
                                    }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("消す", role: .destructive) { mine.remove(item) }
                                    }
                                }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .navigationTitle("アスキーアート")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("貼る") {
                        let art = text.trimmingCharacters(in: .newlines)
                        if !art.trimmingCharacters(in: .whitespaces).isEmpty {
                            mine.remember(art)
                            onDone(art)
                        }
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear { text = initial }
        }
    }
}

// MARK: - 流れるコメント（2026年12月27日、持ち主の「流れるようにして」）
// 落書きで「流す」にしたニコニコ風の文字は、写真に焼きつけず、反応（AlbumReaction、kind "nico"）として保存する。
// 写真を開くと、ほかのコメントと一緒に右から左へ流れる（`DanmakuLayer`）。text は {"items":[{"t","c","s"}]} の JSON。
// 一度の保存（弾幕も）で 1 件にまとめるので、友だちへの通知も 1 回。前の版のアプリは知らない種類として読み飛ばす

/// 流れるコメント 1 つ（文字・色の番号・大きさ）
struct NicoComment: Codable, Hashable {
    /// 文字（2 行以上はアスキーアート）
    var t: String
    /// 色（`Sticker.palette` の番号）
    var c: Int
    /// 大きさ（1 が「中」）
    var s: Double

    private struct Pack: Codable { var items: [NicoComment] }

    static func encode(_ items: [NicoComment]) -> String {
        let pack = Pack(items: Array(items.prefix(30)).map {
            NicoComment(t: String($0.t.prefix(2000)), c: $0.c, s: min(max($0.s, 0.2), 6))
        })
        guard let data = try? JSONEncoder().encode(pack) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    static func decode(_ text: String) -> [NicoComment] {
        (try? JSONDecoder().decode(Pack.self, from: Data(text.utf8)))?.items ?? []
    }

    /// 一覧に出す短い文（AA は「（AA）」）
    static func summary(_ text: String) -> String {
        decode(text).map { AAText.isArt($0.t) ? "（AA）" : $0.t }.joined(separator: "　")
    }

    private static let cache = NSCache<NSString, UIImage>()

    /// 流すための画像（落書きと同じ見た目。1 行は 24pt × 大きさ、AA は 12pt × 大きさ）
    @MainActor
    func image() -> UIImage? {
        let key = "\(c)|\(s)|\(t)" as NSString
        if let image = Self.cache.object(forKey: key) { return image }
        let color = Sticker.palette[min(max(c, 0), Sticker.palette.count - 1)]
        let scale = CGFloat(min(max(s, 0.2), 6))
        let view: AnyView = AAText.isArt(t)
            ? AnyView(AAText(text: t, color: color, size: 12 * scale))
            : AnyView(NicoText(text: t, color: color, size: 24 * scale))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        renderer.isOpaque = false
        guard let image = renderer.uiImage else { return nil }
        Self.cache.setObject(image, forKey: key)
        return image
    }
}

/// AA のテンプレートを種類ごとに選ぶ画面。押すと写真のまんなかに置いて閉じる
struct AATemplateSheet: View {
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var mine = MyAsciiArts.shared
    @State private var category = 0

    private var categories: [AATemplates.Category] {
        let own = mine.items.map { AATemplate(name: "", text: $0) }
        return (own.isEmpty ? [] : [AATemplates.Category(title: "じぶん", items: own)]) + AATemplates.categories
    }

    var body: some View {
        let list = categories
        let current = list[min(category, list.count - 1)]
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(list.indices, id: \.self) { index in
                            let on = index == min(category, list.count - 1)
                            Button {
                                category = index
                            } label: {
                                Text("\(list[index].title)（\(list[index].items.count)）")
                                    .font(.caption.weight(.heavy))
                                    .foregroundStyle(on ? .white : DSStyle.ink)
                                    .padding(.horizontal, 12)
                                    .frame(height: 30)
                                    .background(DSStyle.key(lit: on), in: Capsule())
                                    .overlay(Capsule().stroke(.black.opacity(0.12), lineWidth: 0.5))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                }
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(current.items, id: \.self) { item in
                            Button {
                                onPick(item.text)
                                dismiss()
                            } label: {
                                card(item)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(item.name.isEmpty ? item.text : item.name)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                }
            }
            .navigationTitle("AA のテンプレート")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    /// 見本のカード（写真の上を思わせる暗い地）。大きい AA はカードに収まる大きさで描く
    private func card(_ item: AATemplate) -> some View {
        let art = AAText.isArt(item.text)
        let lines = AAText.lines(item.text)
        let columns = CGFloat(max(lines.map { AAWidth.of(line: $0) }.max() ?? 1, 1))
        let size: CGFloat = art ? min(11, 150 / (columns * 0.5), 84 / (CGFloat(lines.count) * 1.12))
            : min(15, 150 / (columns * 0.55))
        return VStack(spacing: 4) {
            Spacer(minLength: 0)
            if art {
                AAText(text: item.text, color: .white, size: max(size, 3))
            } else {
                NicoText(text: item.text, color: .white, size: max(size, 6))
            }
            Spacer(minLength: 0)
            if !item.name.isEmpty {
                Text(item.name)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.7))
                    .lineLimit(1)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity)
        .frame(height: art ? 120 : 64)
        .clipped()
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.3)))
    }
}
