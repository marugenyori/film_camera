import SwiftUI

/// 今週の一句：共有アルバムのメンバーが 1 週間に 1 句ずつよんで見せ合う（アルバムの画面の、情報の窓の下）。
/// 2026年12月15日、持ち主の「1日の俳句ではなく、一週間の俳句にして」で、1 日 1 句から週 1 句（月曜はじまり）に変えた。
/// 句は AlbumReaction（kind = haiku、photo = "haiku"、text = 3 行の句）に保存するので、iCloud のスキーマの変更はいらない。
/// 週 1 句（レコード名 haiku-その週に最初によんだ日 yyyyMMdd-haiku-自分）で、同じ週によみ直すと上書き。句へのいいねは kind = like、photo = 句のレコード名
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

    /// 一句よむ（よんだあとは、書き直す）
    private var composeKey: some View {
        Button {
            composing = true
        } label: {
            VStack(spacing: 8) {
                Image(systemName: store.myWeekHaiku == nil ? "pencil.line" : "arrow.triangle.2.circlepath")
                    .font(.title3.weight(.semibold))
                Text(store.myWeekHaiku == nil ? "一句\nよむ" : "よみ\nなおす")
                    .font(.caption.weight(.bold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(store.myWeekHaiku == nil ? Color.white : Deck.ink)
            .frame(width: 64, height: 232)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(store.myWeekHaiku == nil ? Deck.orange : Deck.key)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.myWeekHaiku == nil ? "今週の一句をよむ" : "今週の一句をよみなおす")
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

    var body: some View {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        HStack(alignment: .top, spacing: size * 0.45) {
            ForEach(Array(Array(lines.enumerated()).reversed()), id: \.offset) { index, line in
                VStack(spacing: 0) {
                    ForEach(Array(Self.upright(line).enumerated()), id: \.offset) { _, char in
                        glyph(char)
                    }
                }
                // 2 行目・3 行目を少しずつ下げる（短冊の書き方）
                .padding(.top, indent ? CGFloat(index) * size * 0.9 : 0)
            }
        }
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

/// 一句よむ（上の句・中の句・下の句。音の数のめやすを出す）
private struct HaikuComposer: View {
    @ObservedObject var store: AlbumStore
    @Environment(\.dismiss) private var dismiss
    @State private var lines = ["", "", ""]
    @State private var sending = false
    @FocusState private var focused: Int?

    private static let targets = [5, 7, 5]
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
                    Button(store.myWeekHaiku == nil ? "よむ" : "よみなおす") { send() }
                        .fontWeight(.bold)
                        .disabled(sending || lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty })
                }
            }
        }
        .onAppear {
            if let mine = store.myWeekHaiku {
                let parts = mine.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                lines = (0..<3).map { parts.indices.contains($0) ? parts[$0] : "" }
            }
            focused = 0
        }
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
            let ok = await store.postHaiku(text)
            sending = false
            if ok { dismiss() }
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

    var body: some View {
        let today = store.weekHaikus
        VStack(alignment: .leading, spacing: 10) {
            haikuButton(today)
            // 先生の添削と、その場で「納得」「不服」（持ち主の「添削は今週の一句に載せといて。そこで納得不服ボタン置いていて」、2026年12月16日）
            if !today.isEmpty { WeekCritiques(store: store, haikus: today) }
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

    /// 句を並べたところ（押すと今週の句の一覧）
    private func haikuButton(_ today: [AlbumReaction]) -> some View {
        Button {
            showingSheet = true
        } label: {
            // 白いカード（キーの色）に墨の字（持ち主の「白くする」、2026年12月15日。前は黒い窓いっぱい）
            if today.isEmpty {
                // 今週まだだれもよんでいないときは 1 行だけ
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
            } else {
                VStack(alignment: .trailing, spacing: 6) {
                    Text("今週の一句")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Deck.print)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // 今週よんだ全員の句を横に並べる（縦書きなので右から読む。新しい句ほど右）。
                    // 入りきれば右に寄せて並べ、入りきらなければゆっくり流す
                    ViewThatFits(in: .horizontal) {
                        haikuRow(today)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                        // 入りきらないときは、絵巻のように左から右へゆっくり流れ続ける
                        HaikuMarquee { haikuRow(today) }
                    }
                    .frame(minWidth: 0, maxWidth: .infinity)
                    .clipped()
                }
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(today.isEmpty ? "今週の一句をよむ" : "今週の一句")
    }

    private func haikuRow(_ today: [AlbumReaction]) -> some View {
        HStack(alignment: .top, spacing: size * 1.2) {
            ForEach(today.reversed()) { haiku in
                VStack(spacing: 6) {
                    VerticalHaiku(text: haiku.text, size: size, color: Deck.ink)
                    Text(store.name(of: haiku))
                        .font(.system(size: max(9, size * 0.65), weight: .semibold))
                        .foregroundStyle(Deck.print)
                        .lineLimit(1)
                        .frame(maxWidth: size * 5.5)
                    if let review = store.review(of: haiku) {
                        RankStamp(rank: review.rank, small: true)
                    }
                }
                .fixedSize()
            }
        }
    }
}

/// 今週の一句のカードの中：句ごとの先生の添削（はんこ・直した句・講評）と「納得」「不服」。
/// 1 句なら幅いっぱい、何句かあれば横に並べる。添削の字を押すと、全文の査定（大きいはんこ・名前つきの票）
private struct WeekCritiques: View {
    @ObservedObject var store: AlbumStore
    let haikus: [AlbumReaction]

    var body: some View {
        if haikus.count == 1, let haiku = haikus.first {
            CritiquePanel(store: store, haiku: haiku)
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 8) {
                    ForEach(haikus) { haiku in
                        CritiquePanel(store: store, haiku: haiku).frame(width: 264)
                    }
                }
            }
        }
    }
}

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
                        TeacherStrip.marked(review.revised, against: haiku.text)
                            .font(.custom("HiraMinProN-W6", size: 14, relativeTo: .subheadline))
                            .lineLimit(2)
                        Text(review.comment)
                            .font(.caption)
                            .foregroundStyle(Deck.ink)
                            .lineLimit(3)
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
    @ViewBuilder let content: Content
    @State private var width: CGFloat = 0
    private let gap: CGFloat = 28
    /// 1 秒に進む点の数
    private let speed: CGFloat = 14

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let cycle = max(width + gap, 1)
            let phase = CGFloat(context.date.timeIntervalSinceReferenceDate).truncatingRemainder(dividingBy: cycle / speed) * speed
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
