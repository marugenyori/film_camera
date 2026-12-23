import SwiftUI

/// 今週の一句：共有アルバムのメンバーが 1 週間に 1 句ずつよんで見せ合う（アルバムの画面の、情報の窓の下）。
/// 2026年12月15日、持ち主の「1日の俳句ではなく、一週間の俳句にして」で、1 日 1 句から週 1 句（月曜はじまり）に変えた。
/// 句は AlbumReaction（kind = haiku、photo = "haiku"、text = 3 行の句）に保存するので、iCloud のスキーマの変更はいらない。
/// 2026年12月19日、持ち主の「何句でも出せるようにして」で、1 人何句でも（レコード名 haiku-よんだ時刻-haiku-自分）。
/// 自分の句は長押しで「よみなおす」（同じレコードに上書き）と「消す」。句へのいいねは kind = like、photo = 句のレコード名
struct HaikuCorner: View {
    @ObservedObject var store: AlbumStore
    @State private var composing = false
    @State private var showingArchive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("今週の一句")
                    .font(.headline)
                    .foregroundStyle(Deck.ink)
                Text(HaikuWeek.label(AlbumStore.week(of: Date())))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Deck.print)
                Spacer()
                if store.haikus.count > store.weekHaikus.count {
                    Button("これまでの句") { showingArchive = true }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Deck.print)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    composeKey
                    ForEach(store.weekHaikus) { haiku in
                        TanzakuCard(store: store, haiku: haiku)
                    }
                    if store.weekHaikus.isEmpty {
                        Text("今週は まだ だれも よんでいません")
                            .font(.footnote)
                            .foregroundStyle(Deck.print)
                            .frame(height: 232)
                            .padding(.leading, 4)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .padding(.horizontal, 16)
        .sheet(isPresented: $composing) {
            HaikuComposer(store: store)
                .presentationDetents([.large])
        }
        .sheet(isPresented: $showingArchive) {
            HaikuArchive(store: store)
        }
    }

    /// 一句よむ（何句でも。書き直しは自分の短冊の長押しから）
    private var composeKey: some View {
        Button {
            composing = true
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "pencil.line")
                    .font(.title3.weight(.semibold))
                Text(store.myWeekHaiku == nil ? "一句\nよむ" : "もう\n一句")
                    .font(.caption.weight(.bold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(Color.white)
            .frame(width: 64, height: 232)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Deck.orange)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.myWeekHaiku == nil ? "今週の一句をよむ" : "もう一句よむ")
    }
}

/// 短冊 1 枚（縦書きの句、よんだ人、いいね）
private struct TanzakuCard: View {
    /// 高さ 148 に入る字の大きさ（1 字の高さは字の 1.15 倍、2・3 行目の下げは最大で字の 1.8 倍）
    static func fitSize(_ text: String) -> CGFloat {
        let longest = text.split(separator: "\n").map(\.count).max() ?? 1
        return min(15, 148 / (CGFloat(longest) * 1.15 + 1.8))
    }

    @ObservedObject var store: AlbumStore
    let haiku: AlbumReaction
    @State private var reviewing = false
    @State private var rewriting = false
    @State private var confirmingDelete = false

    var body: some View {
        let likes = store.haikuLikes(haiku)
        let liked = likes.contains { store.isMine($0.creator) }
        VStack(spacing: 6) {
            // 長い句は短冊からはみ出さないよう、字を小さくする（「ゆるキャン△アニメ58期」が名前とはんこに重なった）
            VerticalHaiku(text: haiku.text, size: Self.fitSize(haiku.text))
                .frame(width: 92, height: 148, alignment: .top)
                .padding(.top, 10)
            Text(store.name(of: haiku))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Deck.print)
                .lineLimit(1)
            // AI 先生：まだなら黒い「添削」キー、済んでいれば査定のはんこ（「控えめすぎる」と言われて目立たせた）
            Button {
                reviewing = true
            } label: {
                if let review = store.review(of: haiku) {
                    RankStamp(rank: review.rank)
                } else {
                    Label("添削", systemImage: "pencil.and.scribble")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(.white)
                        .frame(width: 92, height: 28)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Deck.display)
                            .shadow(color: .black.opacity(0.25), radius: 0, x: 0, y: 2))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.review(of: haiku).map { "AI 先生の査定：\($0.rank)" } ?? "AI 先生に添削してもらう")
            HStack(spacing: 12) {
                Button {
                    Task { await store.toggleHaikuLike(haiku) }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: liked ? "heart.fill" : "heart")
                        if !likes.isEmpty { Text("\(likes.count)").monospacedDigit() }
                    }
                    .foregroundStyle(liked ? Deck.orange : Deck.print)
                }
                .sensoryFeedback(.selection, trigger: liked)
            }
            .font(.caption2.weight(.bold))
            .buttonStyle(.plain)
            .padding(.bottom, 8)
        }
        .frame(width: 112, height: 232)
        .sheet(isPresented: $reviewing) {
            HaikuReviewSheet(store: store, haiku: haiku)
                .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $rewriting) {
            HaikuComposer(store: store, editing: haiku)
                .presentationDetents([.large])
        }
        // 自分の句は長押しで、よみなおす・消す（何句でもよめるようになったので、まちがえた句を直せるように）
        .contextMenu {
            if store.isMine(haiku.creator) {
                Button {
                    rewriting = true
                } label: {
                    Label("よみなおす", systemImage: "arrow.triangle.2.circlepath")
                }
                Button(role: .destructive) {
                    confirmingDelete = true
                } label: {
                    Label("この句を消す", systemImage: "trash")
                }
            }
        }
        .confirmationDialog("この句を消しますか？", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("消す", role: .destructive) { Task { await store.deleteHaiku(haiku) } }
        } message: {
            Text("先生の講評・納得・不服・いいねも見えなくなります。元に戻せません。")
        }
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Deck.key)
            .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(store.name(of: haiku))の句：\(haiku.text.replacingOccurrences(of: "\n", with: "、"))")
    }
}

/// AI 先生の査定（ランク・講評・添削した句）。まだなら「見てもらう」。査定はアルバムに残り、みんなが見られる
private struct HaikuReviewSheet: View {
    @ObservedObject var store: AlbumStore
    let haiku: AlbumReaction
    @Environment(\.dismiss) private var dismiss
    @State private var thinking = false
    @State private var message: String?

    var body: some View {
        let review = store.review(of: haiku)
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    HStack(alignment: .top, spacing: 24) {
                        if let review {
                            VStack(spacing: 6) {
                                Text("添削")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(Deck.orange)
                                VerticalHaiku(text: review.revised, size: 17)
                            }
                        }
                        VStack(spacing: 6) {
                            Text(store.name(of: haiku))
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Deck.print)
                            VerticalHaiku(text: haiku.text, size: 17)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Deck.key))
                    if let review {
                        VStack(alignment: .leading, spacing: 8) {
                            RankStamp(rank: review.rank, large: true)
                            Text(review.comment)
                                .font(.subheadline)
                                .foregroundStyle(Deck.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if thinking {
                        ProgressView("先生が読んでいます…").font(.footnote)
                    }
                    if let message {
                        Text(message).font(.footnote).foregroundStyle(Deck.print).multilineTextAlignment(.center)
                    }
                    if review == nil {
                        Button("AI 先生に見てもらう") { ask() }
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Deck.orange)
                                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
                            .disabled(thinking)
                    } else {
                        // 講評に納得・不服。全員が不服のときだけ、講評をやり直せる（これ以外にやり直す入口は無い）
                        VerdictPanel(store: store, haiku: haiku, thinking: $thinking, message: $message)
                    }
                    Text(HaikuTeacher.cloud != nil
                         ? "AI 先生（Claude）が査定します。句は先生のサーバーに送ります。査定はアルバムのみんなにも見えます。"
                         : "iPhone の中の AI（Apple Intelligence）が査定します。句はネットに送りません。査定はアルバムのみんなにも見えます。")
                        .font(.caption2)
                        .foregroundStyle(Deck.print)
                        .multilineTextAlignment(.center)
                }
                .padding(16)
            }
            .background(Deck.body.ignoresSafeArea())
            .task {
                // 自分の句を開いたら、まだ査定がなければすぐ先生に見せる（ボタンを押す手間をはぶく）。
                // ほかの人の句は、よんだ人の iPhone の先生が添削するので、ここでは勝手に作らない（講評が 2 つできて票が消えていた）
                if store.isMine(haiku.creator) && store.canStartReview(haiku) && !thinking { ask() }
            }
            .navigationTitle("AI 先生の査定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
            }
        }
    }

    /// まだ講評が無い句を先生に見せる（講評のやり直しは VerdictPanel から、全員が不服のときだけ）
    private func ask() {
        guard store.review(of: haiku) == nil else { return }
        guard store.canStartReview(haiku) else {
            message = "まだアルバムを読み込んでいます。少し待ってから、もう一度押してください"
            return
        }
        thinking = true
        message = nil
        Task {
            defer { thinking = false }
            do {
                let review = try await HaikuTeacher.review(haiku.text)
                if !(await store.saveReview(review, for: haiku)) {
                    message = store.status ?? "査定を保存できませんでした"
                }
            } catch {
                message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

/// 先生の講評への「納得」「不服」（持ち主の希望、2026年12月16日）。その週に句をよんだ人全員（＋票を入れた人）が
/// 不服なら「講評をやり直す」が出る。講評がやり直されると、票はまっさらに戻る
struct VerdictPanel: View {
    @ObservedObject var store: AlbumStore
    let haiku: AlbumReaction
    @Binding var thinking: Bool
    @Binding var message: String?
    /// 今週の一句のカードの中に置く小さい版（名前は出さず、数だけ）
    var compact = false

    var body: some View {
        let verdicts = store.verdicts(for: haiku)
        VStack(alignment: .leading, spacing: compact ? 6 : 10) {
            HStack(spacing: compact ? 8 : 10) {
                voteKey("納得", icon: "hand.thumbsup.fill", vote: .agree, names: verdicts.agree, mine: verdicts.mine)
                voteKey("不服", icon: "hand.thumbsdown.fill", vote: .object, names: verdicts.object, mine: verdicts.mine)
            }
            Text(verdicts.allObject
                 ? "全員（\(verdicts.total) 人）が不服です。講評をやり直してもらえます。"
                 : compact ? "不服 \(verdicts.object.count) / \(verdicts.total) 人（全員が不服なら講評をやり直せる）"
                 : "不服 \(verdicts.object.count) / \(verdicts.total) 人。今週句をよんだ全員が不服なら、講評をやり直せます。")
                .font(compact ? .caption2 : .caption)
                .foregroundStyle(Deck.print)
                .fixedSize(horizontal: false, vertical: true)
            if verdicts.allObject {
                Button("講評をやり直してもらう") { redo() }
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: compact ? 36 : 46)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Deck.orange)
                        .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
                    .disabled(thinking)
            }
            if compact, thinking {
                ProgressView("先生が読み直しています…").font(.caption2)
            }
            if compact, let message {
                Text(message).font(.caption2).foregroundStyle(Deck.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func voteKey(_ title: String, icon: String, vote: AlbumStore.Vote, names: [String],
                         mine: AlbumStore.Vote) -> some View {
        let lit = mine == vote
        return Button {
            message = nil
            Task {
                if !(await store.vote(vote, on: haiku)) {
                    message = "保存できませんでした" + (store.status.map { "：\($0)" } ?? "。もう一度押してください")
                }
            }
        } label: {
            VStack(spacing: 4) {
                Label("\(title)\(names.isEmpty ? "" : " \(names.count)")", systemImage: icon)
                    .font(compact ? .footnote.weight(.bold) : .subheadline.weight(.bold))
                if !compact {
                    Text(names.isEmpty ? " " : names.joined(separator: "・"))
                        .font(.caption2)
                        .lineLimit(1)
                        .opacity(0.8)
                }
            }
            .foregroundStyle(lit ? Color.white : Deck.ink)
            .frame(maxWidth: .infinity)
            .frame(height: compact ? 36 : 56)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(lit ? (vote == .agree ? Deck.display : Deck.orange) : Deck.key)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: lit)
        .disabled(thinking)
        .accessibilityLabel("\(title)（\(names.count) 人）")
    }

    private func redo() {
        thinking = true
        message = nil
        Task {
            defer { thinking = false }
            let before = store.review(of: haiku).map(AlbumStore.reviewMark)
            await store.reReview(haiku)
            if store.review(of: haiku).map(AlbumStore.reviewMark) == before {
                message = store.status ?? "講評をやり直せませんでした"
            }
        }
    }
}

/// 縦書きの句（1 行目がいちばん右）。のばす音や記号は縦向きに直す
struct VerticalHaiku: View {
    let text: String
    let size: CGFloat
    var color: Color = Deck.ink
    /// 2 行目・3 行目を少しずつ下げる（短冊の書き方）。写真の上では下まで伸びないよう、下げない
    var indent = true
    /// 先生が直した句。あれば、元の句の上に朱で赤入れを重ねる（消す字に線、直した字は左の余白に朱の小さい字）
    var revised: String? = nil

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        let marks = revised.map { RedPen.marks(original: lines.map(Self.upright), revised: Self.upright($0)) }
        let corrected = marks?.contains { $0.contains { $0.deleted || !$0.before.isEmpty || !$0.after.isEmpty } } ?? false
        HStack(alignment: .top, spacing: size * (corrected ? 1.1 : 0.45)) {
            ForEach(Array(Array(lines.enumerated()).reversed()), id: \.offset) { index, line in
                VStack(spacing: 0) {
                    ForEach(Array(Self.upright(line).enumerated()), id: \.offset) { offset, char in
                        if let mark = marks?[safe: index]?[safe: offset] {
                            glyph(char).overlay { redPen(mark) }
                        } else {
                            glyph(char)
                        }
                    }
                    // 行の最後に足す字（「クーポン→クーポン切れて」の「切れて」）は、その行の下に朱で続けて書く
                    if let after = marks?[safe: index]?.last?.after, !after.isEmpty {
                        RedPen.column(after, size: size * 0.8, color: Color(red: 0.8, green: 0.16, blue: 0.12))
                            .padding(.top, size * 0.1)
                    }
                }
                // 2 行目・3 行目を少しずつ下げる（短冊の書き方）
                .padding(.top, indent ? CGFloat(index) * size * 0.9 : 0)
            }
        }
        // 赤入れの書き込みは行の右（ふりがなの側）に出るので、いちばん右の行の分をあける
        .padding(.trailing, corrected ? size * 0.75 : 0)
        .foregroundStyle(color)
    }

    /// 半角の英数字は、縦書きでも字の太さがそろうよう全角に直す
    static func upright(_ line: String) -> String {
        String(line.unicodeScalars.map { scalar -> Character in
            if (0x21...0x7E).contains(scalar.value), let wide = Unicode.Scalar(scalar.value + 0xFEE0) {
                return Character(wide)
            }
            return Character(scalar)
        })
    }

    /// 1 字ぶんの朱筆：消す字に縦の線、その字の前（後）に入れる字を左の余白に小さく
    /// 1 字ぶんの朱筆：消す字に縦の線、直した字は消し線のすぐ右（縦書きのふりがなの側）に小さく、消した字の並びの真ん中に。
    /// 2026年12月20日、持ち主の「赤入れている部分と、校正後の文の挿入箇所がおかしい」：前は左の余白の上寄りに書いていて、
    /// 行と行のあいだに浮き、隣の行の直しに見えた
    private func redPen(_ mark: RedPen.Mark) -> some View {
        let red = Color(red: 0.8, green: 0.16, blue: 0.12)
        let small = size * 0.62
        let cell = CGSize(width: size * 1.1, height: size * 1.15)
        let written = CGFloat(mark.before.count) * small * 1.12
        // 消した字の並び（span 字）の真ん中に。書き込みのほうが長ければ、消した最初の字から下へ
        let top = mark.span > 0 ? max(0, (CGFloat(mark.span) * cell.height - written) / 2) : -small * 0.5
        return ZStack(alignment: .topLeading) {
            if mark.deleted {
                Rectangle().fill(red).frame(width: max(1.2, size * 0.09), height: cell.height)
                    .frame(width: cell.width, height: cell.height)
            }
            if !mark.before.isEmpty {
                RedPen.column(mark.before, size: small, color: red)
                    .offset(x: cell.width * 0.9, y: top)
            }
        }
        .frame(width: cell.width, height: cell.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func glyph(_ char: Character) -> some View {
        let rotated: Set<Character> = ["ー", "〜", "～", "…", "‥", "-", "－", "―", "(", ")", "（", "）", "「", "」"]
        let small: Set<Character> = ["ゃ", "ゅ", "ょ", "っ", "ぁ", "ぃ", "ぅ", "ぇ", "ぉ", "ャ", "ュ", "ョ", "ッ", "ァ", "ィ", "ゥ", "ェ", "ォ"]
        let label = Text(String(char)).font(.custom("HiraMinProN-W6", size: size, relativeTo: .body))
        if rotated.contains(char) {
            label.rotationEffect(.degrees(90)).frame(width: size * 1.1, height: size * 1.15)
        } else if small.contains(char) {
            // 小さい「ゃ・っ」などは、右上に寄せる
            label.offset(x: size * 0.12, y: -size * 0.12).frame(width: size * 1.1, height: size * 1.15)
        } else if "、。".contains(char) {
            label.offset(x: size * 0.5, y: -size * 0.45).frame(width: size * 1.1, height: size * 1.15)
        } else {
            label.frame(width: size * 1.1, height: size * 1.15)
        }
    }
}

/// 先生の添削を、元の句への赤入れ（朱筆）にする。行の数が同じなら行ごとに比べる（行をまたいで字を合わせない）。
/// 元の字ごとに「消す」「この字の横に書く字」（行の最後に足す字は「後に入れる字」）を出す。
/// 2026年12月19日、持ち主の「赤の場所と、挿入場所が違う気がする」：字ひとつずつ合わせていたので、
/// 「今週の→夏の夕」の「の」だけが合って「夏」と「夕」が離れ、「クーポン→クーポン切れて」の「切れて」が次の行の「店じまい」とひと続きになっていた。
/// いまは、変えたところにはさまれた 1 字だけの一致は合わせず、ひとまとまりの置き換えにする
enum RedPen {
    struct Mark {
        var deleted = false
        var before = ""
        var after = ""
        /// before が置き換えなら、消す字の数（その字から続けて何字消すか）。書き込みを消し線の横の真ん中に置くのに使う
        var span = 0
    }

    static func marks(original lines: [String], revised: String) -> [[Mark]] {
        let clean = { (text: String) in Array(text.filter { !$0.isWhitespace }) }
        let revisedLines = revised.split(separator: "\n").map { clean(String($0)) }.filter { !$0.isEmpty }
        let originalLines = lines.map(clean)
        var flat: [[Mark]]
        if revisedLines.count == originalLines.count {
            flat = zip(originalLines, revisedLines).map { line(Array($0), Array($1)) }
        } else {
            // 行の数がちがうときは、句全体で比べてから行に分け直す
            let all = line(originalLines.flatMap { $0 }, revisedLines.flatMap { $0 })
            flat = []
            var k = 0
            for original in originalLines {
                flat.append(Array(all[k..<min(k + original.count, all.count)]))
                k += original.count
            }
        }
        // 空白の字（元の行にあれば）には何も付けない
        return zip(lines, flat).map { line, marks in
            var row: [Mark] = []
            var k = 0
            for char in line {
                if char.isWhitespace { row.append(Mark()) } else { row.append(k < marks.count ? marks[k] : Mark()); k += 1 }
            }
            return row
        }
    }

    private enum Op { case same(Int, Int), drop(Int), add(Int) }

    /// 1 行（または句全体）を比べる
    private static func line(_ a: [Character], _ b: [Character]) -> [Mark] {
        var marks = Array(repeating: Mark(), count: a.count)
        // 最長共通部分列
        var table = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        if !a.isEmpty && !b.isEmpty {
            for i in stride(from: a.count - 1, through: 0, by: -1) {
                for j in stride(from: b.count - 1, through: 0, by: -1) {
                    table[i][j] = a[i] == b[j] ? table[i + 1][j + 1] + 1 : max(table[i + 1][j], table[i][j + 1])
                }
            }
        }
        var ops: [Op] = []
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] {
                ops.append(.same(i, j)); i += 1; j += 1
            } else if i < a.count, j == b.count || table[i + 1][j] >= table[i][j + 1] {
                ops.append(.drop(i)); i += 1
            } else {
                ops.append(.add(j)); j += 1
            }
        }
        // 変えたところにはさまれた 1 字だけの一致は、置き換えの一部にする（「今週の→夏の夕」の「の」）
        var runs: [(same: Bool, ops: [Op])] = []
        for op in ops {
            let same: Bool
            if case .same = op { same = true } else { same = false }
            if let last = runs.last, last.same == same { runs[runs.count - 1].ops.append(op) } else { runs.append((same, [op])) }
        }
        var merged: [Op] = []
        for (n, run) in runs.enumerated() {
            if run.same, run.ops.count == 1, n > 0, n < runs.count - 1, case .same(let x, let y) = run.ops[0] {
                merged += [.drop(x), .add(y)]
            } else {
                merged += run.ops
            }
        }
        // ひとまとまりの変更ごとに、消す字と入れる字を元の字に付ける
        var k = 0
        while k < merged.count {
            if case .same = merged[k] { k += 1; continue }
            var drops: [Int] = [], adds: [Int] = []
            while k < merged.count {
                switch merged[k] {
                case .same: break
                case .drop(let x): drops.append(x)
                case .add(let y): adds.append(y)
                }
                if case .same = merged[k] { break }
                k += 1
            }
            for x in drops { marks[x].deleted = true }
            let text = String(adds.sorted().map { b[$0] })
            guard !text.isEmpty else { continue }
            if let first = drops.first {
                marks[first].before += text
                marks[first].span = drops.count
            } else if k < merged.count, case .same(let next, _) = merged[k] {
                marks[next].before += text
            } else if !marks.isEmpty {
                // 行の最後に足す字は、その行の下に続けて書く
                marks[marks.count - 1].after += text
            }
        }
        return marks
    }

    /// 朱の小さい縦書き（赤入れの書き込み）
    static func column(_ text: String, size: CGFloat, color: Color) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, char in
                Text(String(char))
                    .font(.custom("HiraMinProN-W6", size: size, relativeTo: .caption))
                    .rotationEffect(.degrees("ー〜～…‥-－―".contains(char) ? 90 : 0))
                    .frame(width: size * 1.1, height: size * 1.12)
            }
        }
        .foregroundStyle(color)
        .fixedSize()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

/// 一句よむ（上の句・中の句・下の句。音の数のめやすを出す）
private struct HaikuComposer: View {
    @ObservedObject var store: AlbumStore
    /// 書き直す句（nil なら新しい句）
    var editing: AlbumReaction? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var lines = ["", "", ""]
    @State private var sending = false
    @State private var restored = false
    @FocusState private var focused: Int?

    private static let targets = [5, 7, 5]

    // MARK: 書きかけ（2026年12月23日、持ち主の「他のアプリいくと、下書き消えるのやめて」）
    // ほかのアプリへ行ったあいだに画面が作り直されたり、アプリが閉じられたりしても消えないよう、打つたびに端末に残す。
    // 「よむ」で送れたら消す。「やめる」では消さない（次に開いたとき続きから）。アルバムごと、書き直しは句ごとに分ける

    private static let draftsKey = "haikuDrafts"

    private var draftKey: String {
        (store.selectedID ?? "-") + "|" + (editing?.id.recordName ?? "new")
    }

    private func saveDraft() {
        guard restored else { return }
        var drafts = UserDefaults.standard.dictionary(forKey: Self.draftsKey) as? [String: [String]] ?? [:]
        if lines.allSatisfy({ $0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            drafts[draftKey] = nil
        } else {
            drafts[draftKey] = lines
        }
        UserDefaults.standard.set(drafts, forKey: Self.draftsKey)
    }

    private func clearDraft() {
        var drafts = UserDefaults.standard.dictionary(forKey: Self.draftsKey) as? [String: [String]] ?? [:]
        drafts[draftKey] = nil
        UserDefaults.standard.set(drafts, forKey: Self.draftsKey)
    }
    private static let names = ["上の句", "中の句", "下の句"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    VerticalHaiku(text: lines.joined(separator: "\n"), size: 22)
                        .frame(height: 230, alignment: .top)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 18)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Deck.key)
                            .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
                    ForEach(0..<3, id: \.self) { index in
                        field(index)
                    }
                    Text("音の数は、ひらがな・カタカナで数えためやすです（小さい「ゃ」などは数えません）。漢字は読みで数えてください。字余り・字足らずもどうぞ。")
                        .font(.caption)
                        .foregroundStyle(Deck.print)
                }
                .padding(16)
            }
            .background(Deck.body.ignoresSafeArea())
            .navigationTitle("今週の一句")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "よむ" : "よみなおす") { send() }
                        .fontWeight(.bold)
                        .disabled(sending || lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty })
                }
            }
        }
        .onAppear {
            if !restored {
                let drafts = UserDefaults.standard.dictionary(forKey: Self.draftsKey) as? [String: [String]] ?? [:]
                if let draft = drafts[draftKey], draft.count == 3 {
                    lines = draft
                } else if let mine = editing {
                    let parts = mine.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                    lines = (0..<3).map { parts.indices.contains($0) ? parts[$0] : "" }
                }
                restored = true
            }
            focused = 0
        }
        .onChange(of: lines) { _, _ in saveDraft() }
    }

    private func field(_ index: Int) -> some View {
        let count = Self.mora(lines[index])
        let target = Self.targets[index]
        return HStack(spacing: 10) {
            Text(Self.names[index])
                .font(.caption.weight(.semibold))
                .foregroundStyle(Deck.print)
                .frame(width: 48, alignment: .leading)
            TextField("\(target) 音", text: $lines[index])
                .font(.body)
                .focused($focused, equals: index)
                .submitLabel(index < 2 ? .next : .done)
                .onSubmit { focused = index < 2 ? index + 1 : nil }
                .onChange(of: lines[index]) { _, value in
                    // 改行やスペースは入れない（1 行が 1 句の部分）
                    let cleaned = value.replacingOccurrences(of: "\n", with: "")
                    if cleaned != value { lines[index] = cleaned }
                }
            Text("\(count)/\(target)")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(count == target ? Deck.orange : Deck.print)
                .frame(width: 40, alignment: .trailing)
        }
        .padding(.horizontal, 12)
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Deck.key))
    }

    private func send() {
        let text = lines.map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        sending = true
        Task {
            let ok = await store.postHaiku(text, replacing: editing)
            sending = false
            if ok {
                clearDraft()
                dismiss()
            }
        }
    }

    /// 音の数のめやす（ひらがな・カタカナ。小さい「ゃゅょぁぃぅぇぉ」は数えない。「っ」「ー」「ん」は 1 音）
    static func mora(_ text: String) -> Int {
        let small: Set<Character> = ["ゃ", "ゅ", "ょ", "ぁ", "ぃ", "ぅ", "ぇ", "ぉ", "ャ", "ュ", "ョ", "ァ", "ィ", "ゥ", "ェ", "ォ"]
        return text.filter { char in
            guard !small.contains(char), let scalar = char.unicodeScalars.first else { return false }
            switch scalar.value {
            case 0x3041...0x3096, 0x30A1...0x30FA, 0x30FC: return true   // ひらがな・カタカナ・ー
            case 0x4E00...0x9FFF: return true                             // 漢字はとりあえず 1 音
            default: return false
            }
        }.count
    }
}

/// 週の見出し（「12月14日〜20日」。月をまたぐときは「12月28日〜1月3日」）
enum HaikuWeek {
    static func label(_ week: DateInterval) -> String {
        let calendar = AlbumStore.weekCalendar
        let last = calendar.date(byAdding: .day, value: -1, to: week.end) ?? week.end
        let start = calendar.dateComponents([.year, .month, .day], from: week.start)
        let end = calendar.dateComponents([.year, .month, .day], from: last)
        let thisYear = calendar.component(.year, from: Date())
        let head = (start.year != thisYear ? "\(start.year ?? 0)年" : "") + "\(start.month ?? 0)月\(start.day ?? 0)日"
        let tail = start.month == end.month ? "\(end.day ?? 0)日" : "\(end.month ?? 0)月\(end.day ?? 0)日"
        return head + "〜" + tail
    }
}

/// これまでの句（週ごと）
private struct HaikuArchive: View {
    @ObservedObject var store: AlbumStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let weeks = Dictionary(grouping: store.haikus) { AlbumStore.week(of: $0.createdAt).start }
            .sorted { $0.key > $1.key }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(weeks, id: \.key) { start, list in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(HaikuWeek.label(AlbumStore.week(of: start)))
                                .font(.subheadline.weight(.bold))
                                .foregroundStyle(Deck.ink)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(list) { haiku in
                                        TanzakuCard(store: store, haiku: haiku)
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                            // その週の句の添削（元の句・直した句・講評・はんこ。押すと全文と「納得」「不服」）
                            TeacherStrip(store: store, haikus: list, inset: 0)
                        }
                    }
                }
                .padding(16)
            }
            .background(Deck.body.ignoresSafeArea())
            .navigationTitle("これまでの句")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                // 「まとめて添削」は外した（講評のやり直しは、全員が不服のときだけ。2026年12月16日）
            }
        }
    }
}

/// アルバムの上の白いカードに書く今週の一句（縦書き、墨の字。写真には重ねない）。
/// 今週の句が何句かあれば横に並べ、入りきらなければゆっくり流す。押すと今週の句の一覧（よむ・いいね・これまでの句）
struct HaikuColumn: View {
    @ObservedObject var store: AlbumStore
    /// 句の字の大きさ（黒い窓いっぱいに出すので大きめ）
    var size: CGFloat = 12
    @State private var showingSheet = false
    /// 押した句（レコード名）。その句の先生の解説と「納得」「不服」を下に出す
    @State private var picked: String?

    var body: some View {
        let today = store.weekHaikus
        VStack(alignment: .leading, spacing: 10) {
            if today.isEmpty {
                // 今週まだだれもよんでいないときは 1 行だけ（押すとよむ画面）
                Button {
                    showingSheet = true
                } label: {
                    HStack(spacing: 10) {
                        Text("今週の一句")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Deck.print)
                        Spacer(minLength: 0)
                        Label("一句よむ", systemImage: "pencil.line")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Deck.ink)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("今週の一句をよむ")
            } else {
                HStack(spacing: 10) {
                    Text("今週の一句")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Deck.print)
                    Spacer(minLength: 0)
                    // よむ・いいね・これまでの句は、ここから（句を押すと解説になったので）
                    Button {
                        showingSheet = true
                    } label: {
                        Label(store.myWeekHaiku == nil ? "一句よむ" : "よむ・みんなの句", systemImage: "chevron.right")
                            .labelStyle(TrailingIcon())
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Deck.ink)
                    }
                    .buttonStyle(.plain)
                }
                // 今週よんだ全員の句を横に並べる（縦書きなので右から読む。新しい句ほど右）。
                // 入りきれば右に寄せて並べ、入りきらなければゆっくり流す。句を押すと、その句の先生の解説
                ViewThatFits(in: .horizontal) {
                    haikuRow(today)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    // 入りきらないときは、絵巻のように左から右へゆっくり流れ続ける
                    HaikuMarquee(paused: picked != nil) { haikuRow(today) }
                }
                .frame(minWidth: 0, maxWidth: .infinity)
                .clipped()
                // 押した句の解説（持ち主の「句を押したら、解説が表示されるようにして」、2026年12月17日。
                // 前は全員の添削カードを横に並べていて、どの句の解説か探す形だった）
                if let haiku = today.first(where: { $0.id.recordName == picked }) {
                    CritiquePanel(store: store, haiku: haiku)
                        .id(haiku.id.recordName)
                        .transition(.opacity)
                } else {
                    Text("句を押すと、先生の添削と解説が出ます")
                        .font(.caption2)
                        .foregroundStyle(Deck.print)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
        }
        // 通知をタップしたとき：今週の一句を開く
        .task(id: store.jump) {
            guard store.jump == "haiku" else { return }
            store.jump = nil
            showingSheet = true
        }
        .sheet(isPresented: $showingSheet) {
            NavigationStack {
                ScrollView {
                    HaikuCorner(store: store).padding(.vertical, 16)
                }
                .background(Deck.body.ignoresSafeArea())
                .navigationTitle("今週の一句")
                .navigationBarTitleDisplayMode(.inline)
                .toolbarBackground(Deck.body, for: .navigationBar)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("閉じる") { showingSheet = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func haikuRow(_ today: [AlbumReaction]) -> some View {
        HStack(alignment: .top, spacing: size * 1.2) {
            ForEach(today.reversed()) { haiku in
                let name = haiku.id.recordName
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { picked = picked == name ? nil : name }
                } label: {
                    VStack(spacing: 6) {
                        // 元の句に、先生の赤入れを朱で重ねる（持ち主の「赤入れたものを今週の一句に反映して」「後の句じゃない」、2026年12月17日）
                        VerticalHaiku(text: haiku.text, size: size, color: Deck.ink, revised: store.review(of: haiku)?.revised)
                        Text(store.name(of: haiku))
                            .font(.system(size: max(9, size * 0.65), weight: .semibold))
                            .foregroundStyle(picked == name ? Deck.ink : Deck.print)
                            .lineLimit(1)
                            .frame(maxWidth: size * 5.5)
                        if let review = store.review(of: haiku) {
                            RankStamp(rank: review.rank, small: true)
                        }
                    }
                    .padding(6)
                    // 押している句は、うすく囲む
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Deck.ink.opacity(picked == name ? 0.07 : 0)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .accessibilityLabel("\(store.name(of: haiku))の句。押すと先生の解説")
            }
        }
    }
}

/// 字のあとに小さいアイコン（「みんなの句 ›」）
private struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 2) {
            configuration.title
            configuration.icon.imageScale(.small)
        }
    }
}

/// 押した句への先生の解説（はんこ・講評の全文）と「納得」「不服」。解説を押すと、査定の画面（大きいはんこ・名前つきの票）
private struct CritiquePanel: View {
    @ObservedObject var store: AlbumStore
    let haiku: AlbumReaction
    @State private var opened = false
    @State private var thinking = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                opened = true
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text("先生の添削")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Deck.print)
                        Text(store.name(of: haiku))
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Deck.ink)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        if let review = store.review(of: haiku) { RankStamp(rank: review.rank) }
                    }
                    if let review = store.review(of: haiku) {
                        // 直した字は、上の句に朱で書き込んである
                        Text(review.comment)
                            .font(.caption)
                            .foregroundStyle(Deck.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if store.reviewingHaikus.contains(haiku.id.recordName) {
                        HStack(spacing: 6) {
                            ProgressView()
                            Text("先生が添削しています…").font(.caption).foregroundStyle(Deck.print)
                        }
                    } else {
                        Text("まだ添削されていません（押すと先生に見せられます）")
                            .font(.caption)
                            .foregroundStyle(Deck.print)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if store.review(of: haiku) != nil {
                VerdictPanel(store: store, haiku: haiku, thinking: $thinking, message: $message, compact: true)
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Deck.ink.opacity(0.05)))
        .sheet(isPresented: $opened) {
            HaikuReviewSheet(store: store, haiku: haiku)
                .presentationDetents([.medium, .large])
        }
    }
}

/// 中身を左から右へゆっくり流し続ける（2 つ並べて切れ目なくつなぐ）。縦書きは右から読むので、左から次の句が出てくる
private struct HaikuMarquee<Content: View>: View {
    /// 止める（句を押して解説を開いている間。持ち主の「句を押したら、流れを止めるようにして」、2026年12月17日）
    var paused = false
    @ViewBuilder let content: Content
    @State private var width: CGFloat = 0
    /// 止めていた時間の合計（動き出したとき、止めたところから続ける）
    @State private var stoppedTotal: TimeInterval = 0
    @State private var stoppedAt: Date?
    private let gap: CGFloat = 28
    /// 1 秒に進む点の数
    private let speed: CGFloat = 14

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused)) { context in
            let cycle = max(width + gap, 1)
            let now = (stoppedAt ?? context.date).timeIntervalSinceReferenceDate - stoppedTotal
            let phase = CGFloat(now).truncatingRemainder(dividingBy: cycle / speed) * speed
            HStack(spacing: gap) {
                content
                    .background(GeometryReader { geo in
                        Color.clear.onAppear { width = geo.size.width }
                            .onChange(of: geo.size.width) { _, new in width = new }
                    })
                content
            }
            .fixedSize()
            .offset(x: phase - cycle)
            // minWidth: 0 がないと、横に長い中身の幅がそのまま外へ伝わり、アルバムの画面全体が横にはみ出す
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        }
        .clipped()
        .onAppear { if paused { stoppedAt = Date() } }
        .onChange(of: paused) { _, stop in
            if stop {
                stoppedAt = Date()
            } else if let at = stoppedAt {
                stoppedTotal += Date().timeIntervalSince(at)
                stoppedAt = nil
            }
        }
        .accessibilityHidden(true)
    }
}


/// AI 先生の査定のはんこ（才能あり＝朱、凡人＝灰、才能なし＝黒）
struct RankStamp: View {
    let rank: String
    var large = false
    var small = false

    private var color: Color {
        if rank.contains("才能あり") { return Color(red: 0.8, green: 0.16, blue: 0.12) }
        if rank.contains("才能なし") { return Deck.display }
        return Deck.print
    }

    var body: some View {
        Text(rank)
            .font(.custom("HiraMinProN-W6", size: large ? 26 : small ? 9 : 13, relativeTo: large ? .title2 : .caption))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, large ? 12 : small ? 4 : 8)
            .padding(.vertical, large ? 4 : small ? 1 : 3)
            .overlay(RoundedRectangle(cornerRadius: large ? 6 : 3, style: .continuous)
                .stroke(color, lineWidth: large ? 2.5 : small ? 1 : 1.5))
            .background(small ? Color.white.opacity(0.9) : .clear, in: RoundedRectangle(cornerRadius: 3, style: .continuous))
            .rotationEffect(.degrees(-4))
    }
}


/// アルバムの一句のカードのすぐ下：今週の句への AI 先生の添削（「もっと見えるところで」と言われて置いた）。
/// 句が投稿されると、投稿した人の iPhone の先生がすぐ添削して、ここに並ぶ
struct TeacherStrip: View {
    @ObservedObject var store: AlbumStore
    /// 出す句（nil なら今週の句）。「これまでの句」では週ごとの句
    var haikus: [AlbumReaction]? = nil
    var inset: CGFloat = 16
    @State private var opened: AlbumReaction?

    var body: some View {
        let today = haikus ?? store.weekHaikus
        let reviewed = today.compactMap { haiku in store.review(of: haiku).map { (haiku, $0) } }
        let working = today.filter { store.reviewingHaikus.contains($0.id.recordName) }
        // まだ添削されていない句も出す（押すとその場で先生が添削する）
        let waiting = today.filter { haiku in
            store.review(of: haiku) == nil && !store.reviewingHaikus.contains(haiku.id.recordName)
        }
        if !today.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(working) { haiku in
                        card {
                            HStack(spacing: 8) {
                                ProgressView()
                                Text("先生が \(store.name(of: haiku))の句を添削しています…")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Deck.ink)
                            }
                            .frame(maxHeight: .infinity)
                        }
                    }
                    ForEach(waiting) { haiku in
                        Button {
                            opened = haiku
                        } label: {
                            card {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("AI 先生の添削")
                                        .font(.caption2.weight(.bold).monospaced())
                                        .foregroundStyle(Deck.print)
                                    Text(haiku.text.replacingOccurrences(of: "\n", with: "　"))
                                        .font(.custom("HiraMinProN-W6", size: 13, relativeTo: .footnote))
                                        .foregroundStyle(Deck.ink)
                                        .lineLimit(2)
                                    Text("\(store.name(of: haiku))の句は、まだ添削されていません")
                                        .font(.caption)
                                        .foregroundStyle(Deck.print)
                                    Spacer(minLength: 0)
                                    Label("先生に添削させる", systemImage: "pencil.and.scribble")
                                        .font(.caption.weight(.heavy))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 12)
                                        .frame(height: 30)
                                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Deck.display))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    ForEach(reviewed, id: \.0.id) { haiku, review in
                        Button {
                            opened = haiku
                        } label: {
                            card {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Text("AI 先生の添削")
                                            .font(.caption2.weight(.bold).monospaced())
                                            .foregroundStyle(Deck.print)
                                        Text(store.name(of: haiku))
                                            .font(.caption2.weight(.bold))
                                            .foregroundStyle(Deck.ink)
                                            .lineLimit(1)
                                        Spacer(minLength: 0)
                                        RankStamp(rank: review.rank)
                                    }
                                    Text(haiku.text.replacingOccurrences(of: "\n", with: "　"))
                                        .font(.custom("HiraMinProN-W6", size: 12, relativeTo: .caption))
                                        .foregroundStyle(Deck.print)
                                        .strikethrough(color: Color(red: 0.8, green: 0.16, blue: 0.12).opacity(0.7))
                                        .lineLimit(1)
                                    Self.marked(review.revised, against: haiku.text)
                                        .font(.custom("HiraMinProN-W6", size: 14, relativeTo: .subheadline))
                                        .lineLimit(2)
                                    Text(review.comment)
                                        .font(.caption)
                                        .foregroundStyle(Deck.ink)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                    let verdicts = store.verdicts(for: haiku)
                                    Text("納得 \(verdicts.agree.count)・不服 \(verdicts.object.count) / \(verdicts.total)"
                                         + (verdicts.allObject ? "　講評をやり直せます" : ""))
                                        .font(.caption2.weight(.bold).monospacedDigit())
                                        .foregroundStyle(verdicts.allObject ? Deck.orange : Deck.print)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, inset)
            }
            .sheet(item: $opened) { haiku in
                HaikuReviewSheet(store: store, haiku: haiku)
                    .presentationDetents([.medium, .large])
            }
        }
    }

    /// 添削した句のうち、元の句に無い字（直したところ）だけ朱色にする
    static func marked(_ revised: String, against original: String) -> Text {
        let kept = Set(original.filter { !$0.isWhitespace })
        let red = Color(red: 0.8, green: 0.16, blue: 0.12)
        var result = Text("")
        for char in revised.replacingOccurrences(of: "\n", with: "　") {
            let piece = Text(String(char))
            result = result + (kept.contains(char) || char == "　" ? piece.foregroundStyle(Deck.ink) : piece.foregroundStyle(red))
        }
        return result
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(12)
            .frame(width: 290, height: 150, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Deck.key)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
    }
}
