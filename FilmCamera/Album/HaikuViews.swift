import SwiftUI

/// 今日の一句：共有アルバムのメンバーが 1 日 1 句ずつよんで見せ合う（アルバムの画面の、情報の窓の下）。
/// 句は AlbumReaction（kind = haiku、photo = "haiku"、text = 3 行の句）に保存するので、iCloud のスキーマの変更はいらない。
/// 1 日 1 句（レコード名 haiku-yyyyMMdd-haiku-自分）で、同じ日によみ直すと上書き。句へのいいねは kind = like、photo = 句のレコード名
struct HaikuCorner: View {
    @ObservedObject var store: AlbumStore
    @State private var composing = false
    @State private var showingArchive = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("今日の一句")
                    .font(.headline)
                    .foregroundStyle(Deck.ink)
                Text(Date().formatted(.dateTime.month().day().weekday(.abbreviated)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Deck.print)
                Spacer()
                if store.haikus.count > store.todayHaikus.count {
                    Button("これまでの句") { showingArchive = true }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Deck.print)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    composeKey
                    ForEach(store.todayHaikus) { haiku in
                        TanzakuCard(store: store, haiku: haiku)
                    }
                    if store.todayHaikus.isEmpty {
                        Text("まだ だれも よんでいません")
                            .font(.footnote)
                            .foregroundStyle(Deck.print)
                            .frame(height: 196)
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
                Image(systemName: store.myTodayHaiku == nil ? "pencil.line" : "arrow.triangle.2.circlepath")
                    .font(.title3.weight(.semibold))
                Text(store.myTodayHaiku == nil ? "一句\nよむ" : "よみ\nなおす")
                    .font(.caption.weight(.bold))
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(store.myTodayHaiku == nil ? Color.white : Deck.ink)
            .frame(width: 64, height: 196)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(store.myTodayHaiku == nil ? Deck.orange : Deck.key)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(store.myTodayHaiku == nil ? "今日の一句をよむ" : "今日の一句をよみなおす")
    }
}

/// 短冊 1 枚（縦書きの句、よんだ人、いいね）
private struct TanzakuCard: View {
    @ObservedObject var store: AlbumStore
    let haiku: AlbumReaction

    var body: some View {
        let likes = store.haikuLikes(haiku)
        let liked = likes.contains { store.isMine($0.creator) }
        VStack(spacing: 6) {
            VerticalHaiku(text: haiku.text, size: 15)
                .frame(width: 92, height: 148, alignment: .top)
                .padding(.top, 10)
            Text(store.name(of: haiku))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Deck.print)
                .lineLimit(1)
            Button {
                Task { await store.toggleHaikuLike(haiku) }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: liked ? "heart.fill" : "heart")
                    if !likes.isEmpty { Text("\(likes.count)").monospacedDigit() }
                }
                .font(.caption2.weight(.bold))
                .foregroundStyle(liked ? Deck.orange : Deck.print)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.selection, trigger: liked)
            .padding(.bottom, 8)
        }
        .frame(width: 112, height: 196)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Deck.key)
            .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(store.name(of: haiku))の句：\(haiku.text.replacingOccurrences(of: "\n", with: "、"))")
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
            .navigationTitle("今日の一句")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.myTodayHaiku == nil ? "よむ" : "よみなおす") { send() }
                        .fontWeight(.bold)
                        .disabled(sending || lines.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty })
                }
            }
        }
        .onAppear {
            if let mine = store.myTodayHaiku {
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

/// これまでの句（日ごと）
private struct HaikuArchive: View {
    @ObservedObject var store: AlbumStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let days = Dictionary(grouping: store.haikus) { Calendar.current.startOfDay(for: $0.createdAt) }
            .sorted { $0.key > $1.key }
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(days, id: \.key) { day, list in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(day.formatted(.dateTime.year().month().day().weekday(.abbreviated)))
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
            }
        }
    }
}

/// TODAY の写真の上に乗る今日の一句（いちばん新しい句から順に、数秒ごとに入れ替わる）。
/// 句を押すと今日の句の一覧、まだ無ければ「一句よむ」
struct HaikuOnPhoto: View {
    @ObservedObject var store: AlbumStore
    @State private var showingSheet = false
    @State private var composing = false

    var body: some View {
        let today = store.todayHaikus
        ZStack(alignment: .topTrailing) {
            if today.isEmpty {
                Button {
                    composing = true
                } label: {
                    Label("一句よむ", systemImage: "pencil.line")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.black.opacity(0.45)))
                }
                .buttonStyle(.plain)
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            } else {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    let pick = today[Int(context.date.timeIntervalSinceReferenceDate / 5) % today.count]
                    // 写真の右上の半透明の短冊に乗せる（写真の柄に関係なく読める）。字の所を押すと今日の句の一覧
                    Button {
                        showingSheet = true
                    } label: {
                        VStack(alignment: .trailing, spacing: 6) {
                            VerticalHaiku(text: pick.text, size: 12, color: .white, indent: false)
                            Text(store.name(of: pick) + (today.count > 1 ? "\n＋\(today.count - 1)句" : ""))
                                .font(.system(size: 9, weight: .semibold))
                                .foregroundStyle(.white.opacity(0.75))
                                .multilineTextAlignment(.trailing)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.black.opacity(0.62)))
                        .padding(6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .id(pick.id)
                    .transition(.opacity)
                    .animation(.easeInOut(duration: 0.6), value: pick.id)
                    .accessibilityLabel("今日の一句：\(store.name(of: pick))「\(pick.text.replacingOccurrences(of: "\n", with: "、"))」")
                }
            }
        }
        .sheet(isPresented: $showingSheet) {
            NavigationStack {
                ScrollView {
                    HaikuCorner(store: store).padding(.vertical, 16)
                }
                .background(Deck.body.ignoresSafeArea())
                .navigationTitle("今日の一句")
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
        .sheet(isPresented: $composing) {
            HaikuComposer(store: store)
        }
    }
}
