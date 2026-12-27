import PencilKit
import SwiftUI

/// 写真への落書き。DS Lite・PSP のような見た目（つやのある白い本体・丸いキー・黒いふちの画面）。3 つのモードを切り替えて使う：
/// - もじ：写真をタップした所に文字を置く（ニコニコのコメント風・お絵かきチャット風の吹き出し・ドット文字・PSP のメニュー風の光る文字、10 色）。
///   ニコニコ風ではアスキーアート（`AAText`）・AA のテンプレート（`AATemplates`、種類ごとに選ぶ `AATemplateSheet`）・弾幕・突然の死の枠も使える
/// - もじとステッカーは、上の「大きさ」（小・中・大・つまみ）で大きさを決められる（選んでいるもの。選んでいなければ次に置くもの）
/// - ペン：PencilKit のペン・マーカー・消しゴム・色えらび（下の道具パレット）で写真の上に描く
/// - ステッカー：上の列から選んで貼る。指で動かす、2 本指で大きさと向きを変える、2 回タップで文字を書き換える
///   （ボックスロゴ風・HELLO my name is・CAUTION・日付・ふきだし・マスキングテープ・絵文字）
/// 「保存」で、写真・落書き・ステッカーを重ねた 1 枚で写真を上書きする（元の写真は iCloud に取っておき、「元に戻す」で戻せる）
struct DoodleEditor: View {
    let image: UIImage
    /// 重ねた画像（焼きつけるものが何もなければ nil）と、「流す」にしたニコニコ風の文字を受け取る
    let onSave: (UIImage?, [NicoComment]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var canvas = PKCanvasView()
    @ObservedObject private var book = StickerBook.shared
    @ObservedObject private var myArts = MyAsciiArts.shared
    @State private var mode: Mode = .pen
    @State private var stickers: [Sticker] = []
    @State private var selected: UUID?
    @State private var dragStart: CGPoint?
    @State private var pinchBase: (scale: CGFloat, angle: Angle)?
    /// 文字を入れる（新しく貼るとき・書き換えるとき）
    @State private var textEntry: TextEntry?
    @State private var entryText = ""
    /// 文字のモードで使う文字の種類と色
    @State private var textKind: Sticker.Kind = .nico
    @State private var textTint = 1
    /// 次に置く文字・ステッカーの大きさ（大きさのつまみで変える）
    @State private var nextScale: CGFloat = 1
    /// アスキーアートを入れる画面
    @State private var aaSheet: AASheet?
    /// 新しく置くニコニコ風の文字を「流す」にするか（写真に焼きつけず、写真を開いたとき右から左へ流れる）
    @AppStorage("doodleNicoFlow") private var flowNew = true
    /// AA のテンプレートの画面
    @State private var showingTemplates = false

    enum Mode { case pen, sticker, text }

    private struct AASheet: Identifiable {
        let id = UUID()
        /// 書き換えるアスキーアート（新しく入れるときは nil）
        var editing: UUID?
        var text: String
    }

    private struct TextEntry {
        /// 新しく貼る種類（書き換えのときは nil）
        var newKind: Sticker.Kind?
        var editing: UUID?
        /// 文字のモードで、タップした場所に置く
        var at: CGPoint?
    }

    private static let emojis = ["❤️", "⭐️", "✨", "😂", "😍", "🥹", "😎", "🎉", "🔥", "👑", "💯", "🌸",
                                 "🍓", "🐶", "🐱", "👍", "✌️", "💋", "🌈", "☀️", "🌙", "📸", "🎂", "🍻"]

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let size = fittedSize(in: geo.size)
                ZStack {
                    // DS Lite のような、つやのある白い本体
                    DSStyle.body.ignoresSafeArea()
                        .onTapGesture { selected = nil }
                    ZStack {
                        Image(uiImage: image)
                            .resizable()
                        CanvasRepresentable(canvas: canvas, drawing: mode == .pen)
                            .allowsHitTesting(mode == .pen)
                        stickerLayer(canvasWidth: size.width)
                            .allowsHitTesting(mode != .pen)
                    }
                    .frame(width: size.width, height: size.height)
                    .clipped()
                    // 画面のまわりの黒いふち（ゲーム機の液晶のように）
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DSStyle.bezel))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(.white.opacity(0.6), lineWidth: 1).blendMode(.overlay))
                    .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .safeAreaInset(edge: .top) { topBar }
            .navigationTitle("落書き")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(DSStyle.top, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        selected = nil
                        // 「流す」の文字は焼きつけず、流れるコメントとして渡す
                        let flowing = stickers.filter(\.flows).map {
                            NicoComment(t: $0.text, c: $0.tint, s: Double($0.scale))
                        }
                        let burns = !canvas.drawing.strokes.isEmpty || stickers.contains { !$0.flows }
                        onSave(burns ? composite() : nil, flowing)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .alert(textEntry?.newKind == nil ? "文字を書き換える" : "文字を入れる",
                   isPresented: Binding(get: { textEntry != nil }, set: { if !$0 { textEntry = nil } })) {
                TextField("文字", text: $entryText, axis: .vertical)
                Button("OK") { commitText() }
                Button("キャンセル", role: .cancel) { textEntry = nil }
            }
            .sheet(isPresented: $showingTemplates) {
                AATemplateSheet { text in placeNico(text) }
                    .presentationDetents([.medium, .large])
            }
            .sheet(item: $aaSheet) { sheet in
                AAComposer(initial: sheet.text, tint: Sticker.palette[min(textTint, Sticker.palette.count - 1)]) { art in
                    if let id = sheet.editing, let index = stickers.firstIndex(where: { $0.id == id }) {
                        stickers[index].text = art
                    } else {
                        placeNico(art)
                    }
                }
                .presentationDetents([.large])
            }
        }
    }

    // MARK: 上の列（モード・元に戻す・ステッカー）

    private var topBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                modeKey("ペン", "pencil.tip", .pen)
                modeKey("もじ", "character.cursor.ibeam", .text)
                modeKey("スタンプ", "star.square.on.square", .sticker)
                Spacer()
                if let selected, mode != .pen, stickers.count > 1,
                   let index = stickers.firstIndex(where: { $0.id == selected }) {
                    // 重なりの上下（あとに並んでいるほど上に描かれる）
                    Button {
                        let sticker = stickers.remove(at: index)
                        stickers.insert(sticker, at: min(index + 1, stickers.count))
                    } label: {
                        Image(systemName: "square.2.layers.3d.top.filled")
                    }
                    .disabled(index == stickers.count - 1)
                    .accessibilityLabel("選んだステッカーをひとつ上へ")
                    Button {
                        let sticker = stickers.remove(at: index)
                        stickers.insert(sticker, at: max(index - 1, 0))
                    } label: {
                        Image(systemName: "square.2.layers.3d.bottom.filled")
                    }
                    .disabled(index == 0)
                    .accessibilityLabel("選んだステッカーをひとつ下へ")
                }
                if let selected, mode != .pen {
                    Button {
                        stickers.removeAll { $0.id == selected }
                        self.selected = nil
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("選んだステッカーを消す")
                }
                Button {
                    undo()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                }
                .accessibilityLabel("元に戻す")
            }
            .font(.headline)
            .foregroundStyle(DSStyle.ink)
            .padding(.horizontal, 16)
            if mode == .sticker {
                stickerTray
            } else if mode == .text {
                textTray
            }
            if mode != .pen {
                sizeRow
            }
        }
        .padding(.vertical, 8)
        .background(DSStyle.top)
        .onChange(of: mode) { _, newMode in
            if newMode == .pen { selected = nil }
        }
    }

    /// つやのある丸いキー（DS Lite のボタンのように）。選ばれているモードは青く光る
    private func modeKey(_ title: String, _ icon: String, _ value: Mode) -> some View {
        let on = mode == value
        return Button {
            mode = value
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                Text(title).font(.caption.weight(.heavy))
            }
            .foregroundStyle(on ? .white : DSStyle.ink)
            .padding(.horizontal, 12)
            .frame(height: 32)
            .background(DSStyle.key(lit: on), in: Capsule())
            .overlay(Capsule().stroke(.black.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(on ? 0.1 : 0.2), radius: 0, y: on ? 1 : 2)
        }
        .buttonStyle(.plain)
    }

    /// 文字のモード：文字の種類（ニコニコ風・チャット・ドット・XMB）と色。写真をタップした所に文字を置く。
    /// ニコニコ風を選んでいると、アスキーアート・すぐ置ける文字・弾幕・枠の列も出る
    private var textTray: some View {
        VStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Sticker.Kind.freeTextKinds, id: \.self) { kind in
                        Button {
                            textKind = kind
                        } label: {
                            textSample(kind)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(kind.name)
                    }
                }
                .padding(.horizontal, 16)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Sticker.palette.indices, id: \.self) { index in
                        Button {
                            textTint = index
                            // 選んでいる文字の色も変える
                            if let id = selected, let i = stickers.firstIndex(where: { $0.id == id }),
                               Sticker.Kind.freeTextKinds.contains(stickers[i].kind) {
                                stickers[i].tint = index
                            }
                        } label: {
                            Circle()
                                .fill(Sticker.palette[index])
                                .frame(width: 24, height: 24)
                                .overlay(Circle().stroke(.black.opacity(0.25), lineWidth: 0.5))
                                .overlay(Circle().stroke(DSStyle.lit, lineWidth: textTint == index ? 2.5 : 0).padding(-4))
                        }
                        .buttonStyle(.plain)
                    }
                    Text("写真をタップして文字を入れる")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(DSStyle.ink.opacity(0.6))
                        .padding(.leading, 4)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 4)
            }
            if textKind == .nico {
                nicoRow
            }
        }
    }

    /// ニコニコ風：アスキーアートを入れる・弾幕・枠、じぶんの AA、すぐ置ける AA と文字
    private var nicoRow: some View {
        let selectedNico = selected.flatMap { id in stickers.first(where: { $0.id == id && $0.kind == .nico }) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                // 流す／焼きつける（選んでいる文字も切り替える）
                let flowing = selectedNico?.flows ?? flowNew
                Button {
                    let on = !flowing
                    flowNew = on
                    if let id = selectedNico?.id, let index = stickers.firstIndex(where: { $0.id == id }) {
                        stickers[index].flows = on
                    }
                } label: {
                    Label(flowing ? "流す" : "焼きつけ", systemImage: flowing ? "wind" : "pin.fill")
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(flowing ? .white : DSStyle.ink)
                        .padding(.horizontal, 10)
                        .frame(height: 40)
                        .background(flowing ? AnyShapeStyle(Color.orange) : AnyShapeStyle(DSStyle.key(lit: false)), in: Capsule())
                        .overlay(Capsule().stroke(.black.opacity(0.12), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(flowing ? "流れるコメントにする（押すと写真に焼きつける）" : "写真に焼きつける（押すと流れるコメントにする）")
                nicoAction("テンプレート", "square.grid.2x2") {
                    showingTemplates = true
                }
                nicoAction("AA を入れる", "plus") {
                    aaSheet = AASheet(editing: nil, text: "")
                }
                if let sticker = selectedNico {
                    nicoAction("弾幕にする", "text.line.first.and.arrowtriangle.forward") { barrage(sticker) }
                    if !AAText.isArt(sticker.text) {
                        nicoAction("突然の死の枠", "rectangle.dashed") {
                            if let index = stickers.firstIndex(where: { $0.id == sticker.id }) {
                                stickers[index].text = NicoPresets.frame(sticker.text)
                            }
                        }
                    }
                }
                // じぶんの AA と、よく使いそうなもの（全部はテンプレートの画面に）
                ForEach(myArts.items + AATemplates.quick.filter { !myArts.items.contains($0) }, id: \.self) { text in
                    Button { placeNico(text) } label: {
                        presetChip {
                            if AAText.isArt(text) {
                                AAText(text: text, color: .white, size: 6)
                            } else {
                                NicoText(text: text, color: .white, size: 12)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func nicoAction(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.heavy))
                .foregroundStyle(DSStyle.ink)
                .padding(.horizontal, 10)
                .frame(height: 40)
                .background(DSStyle.key(lit: false), in: Capsule())
                .overlay(Capsule().stroke(.black.opacity(0.12), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
    }

    /// すぐ置ける文字・AA の見本（写真の上を思わせる暗い地）
    private func presetChip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .frame(maxWidth: 120, maxHeight: 40)
            .padding(.horizontal, 6)
            .frame(height: 40)
            .clipped()
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.32)))
    }

    /// 大きさ：小・中・大とつまみ。選んでいる文字・ステッカーを変える（選んでいなければ次に置くものの大きさ）
    private var sizeRow: some View {
        let current = currentScale
        return HStack(spacing: 6) {
            Text("大きさ")
                .font(.caption2.weight(.heavy))
                .foregroundStyle(DSStyle.ink)
            ForEach([("小", 0.6), ("中", 1.0), ("大", 1.6)], id: \.0) { item in
                let on = abs(current - item.1) < 0.02
                Button {
                    setScale(item.1)
                } label: {
                    Text(item.0)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(on ? .white : DSStyle.ink)
                        .frame(width: 30, height: 26)
                        .background(DSStyle.key(lit: on), in: Capsule())
                        .overlay(Capsule().stroke(.black.opacity(0.12), lineWidth: 0.5))
                }
                .buttonStyle(.plain)
            }
            // つまみは倍率の対数（20%〜600% を同じ手ざわりで動かせる）
            Slider(value: Binding(get: { log(currentScale) },
                                  set: { setScale(exp($0)) }),
                   in: log(Self.minScale)...log(Self.maxScale))
                .tint(DSStyle.lit)
            Text("\(Int((current * 100).rounded()))%")
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(DSStyle.ink)
                .frame(width: 40, alignment: .trailing)
        }
        .padding(.horizontal, 16)
    }

    private static let minScale: CGFloat = 0.2
    private static let maxScale: CGFloat = 6

    private var currentScale: CGFloat {
        if let id = selected, let sticker = stickers.first(where: { $0.id == id }) { return sticker.scale }
        return nextScale
    }

    private func setScale(_ value: CGFloat) {
        let scale = min(max(value, Self.minScale), Self.maxScale)
        nextScale = scale
        if let id = selected, let index = stickers.firstIndex(where: { $0.id == id }) {
            stickers[index].scale = scale
        }
    }

    /// ニコニコ風の文字・AA を写真のまんなかに置く
    private func placeNico(_ text: String) {
        var sticker = Sticker(kind: .nico, text: text)
        sticker.tint = textTint
        sticker.flows = flowNew
        add(sticker)
    }

    /// 弾幕：選んでいる文字を、写真いっぱいに段をずらして何個も置く
    private func barrage(_ source: Sticker) {
        let bounds = canvas.bounds
        guard bounds.width > 0 else { return }
        let rows = 8
        for row in 0..<rows {
            var copy = Sticker(kind: source.kind, text: source.text, tint: source.tint)
            copy.scale = source.scale
            copy.angle = source.angle
            copy.flows = source.flows
            // 段ごとに左右をずらす（毎回同じ並びになる、ばらけた位置）
            let shift = CGFloat((row * 37 + 11) % 100) / 100
            copy.center = CGPoint(x: bounds.minX + bounds.width * (0.15 + 0.7 * shift),
                                  y: bounds.minY + bounds.height * (CGFloat(row) + 0.5) / CGFloat(rows))
            stickers.append(copy)
        }
        selected = nil
    }

    /// 文字の種類の見本（XMB は PSP のメニューのような青い地に白い文字）
    private func textSample(_ kind: Sticker.Kind) -> some View {
        let chosen = textKind == kind
        let tint = kind == .xmb ? 1 : textTint
        let back: AnyShapeStyle = kind == .xmb ? AnyShapeStyle(DSStyle.xmbBack)
            : kind == .nico ? AnyShapeStyle(Color(white: 0.35)) : AnyShapeStyle(Color.white)
        let edge: Color = chosen ? DSStyle.lit : Color.black.opacity(0.12)
        return StickerView(sticker: Sticker(kind: kind, text: kind.sampleText, tint: tint), base: 70)
            .frame(width: 88, height: 46)
            .clipped()
            .background(RoundedRectangle(cornerRadius: 10).fill(back))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(edge, lineWidth: chosen ? 2.5 : 0.5))
    }

    private var stickerTray: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                // シール帳のシール
                ForEach(book.items) { item in
                    if let picture = book.image(item) {
                        Button {
                            add(Sticker(kind: .custom, text: "", image: picture))
                        } label: {
                            Image(uiImage: picture)
                                .resizable()
                                .scaledToFit()
                                .padding(4)
                                .frame(width: 48, height: 48)
                                .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.12)))
                        }
                        .accessibilityLabel("シール")
                    }
                }
                ForEach(Sticker.Kind.textKinds, id: \.self) { kind in
                    Button {
                        entryText = kind.defaultText
                        textEntry = TextEntry(newKind: kind)
                    } label: {
                        StickerView(sticker: Sticker(kind: kind, text: kind.sampleText), base: 64)
                            .frame(width: 76, height: 48)
                            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.12)))
                    }
                    .accessibilityLabel(kind.name)
                }
                ForEach(Self.emojis, id: \.self) { emoji in
                    Button {
                        add(Sticker(kind: .emoji, text: emoji))
                    } label: {
                        Text(emoji)
                            .font(.title2)
                            .frame(width: 48, height: 48)
                            .background(RoundedRectangle(cornerRadius: 10).fill(.white.opacity(0.12)))
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: ステッカーの層

    private func stickerLayer(canvasWidth: CGFloat) -> some View {
        let base = canvasWidth * 0.42
        return ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(coordinateSpace: .local) { point in
                    if mode == .text, selected == nil {
                        entryText = ""
                        textEntry = TextEntry(newKind: textKind, at: point)
                    } else {
                        selected = nil
                    }
                }
            ForEach(stickers) { sticker in
                let isSelected = sticker.id == selected
                StickerView(sticker: sticker, base: base)
                    .overlay {
                        if isSelected {
                            Rectangle()
                                .stroke(.white, style: StrokeStyle(lineWidth: 1.5 / sticker.scale,
                                                                   dash: [6 / sticker.scale]))
                                .padding(-8)
                                .shadow(radius: 2)
                        }
                    }
                    .overlay(alignment: .topLeading) {
                        if sticker.flows {
                            // 流れるコメントの印（写真には焼きつかない）
                            Label("流れる", systemImage: "wind")
                                .font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.orange))
                                .scaleEffect(1 / max(sticker.scale, 0.2), anchor: .bottomLeading)
                                .offset(y: -14)
                        }
                    }
                    .scaleEffect(sticker.scale)
                    .rotationEffect(sticker.angle)
                    // 触れる場所はステッカーの上だけ（position より前に付ける）
                    .onTapGesture(count: 2) { edit(sticker) }
                    .onTapGesture { selected = sticker.id }
                    .gesture(dragGesture(for: sticker.id))
                    .position(sticker.center)
            }
        }
        // 2 本指：選んでいるステッカーの大きさと向きを変える（ステッカーの外でつまんでもいい）
        .simultaneousGesture(
            MagnifyGesture().simultaneously(with: RotateGesture())
                .onChanged { value in
                    guard let id = selected, let index = stickers.firstIndex(where: { $0.id == id }) else { return }
                    if pinchBase == nil { pinchBase = (stickers[index].scale, stickers[index].angle) }
                    guard let base = pinchBase else { return }
                    if let magnify = value.first {
                        stickers[index].scale = min(max(base.scale * magnify.magnification, Self.minScale), Self.maxScale)
                    }
                    if let rotate = value.second {
                        stickers[index].angle = base.angle + rotate.rotation
                    }
                }
                .onEnded { _ in pinchBase = nil }
        )
    }

    private func dragGesture(for id: UUID) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard let index = stickers.firstIndex(where: { $0.id == id }) else { return }
                if dragStart == nil {
                    dragStart = stickers[index].center
                    selected = id
                }
                guard let start = dragStart else { return }
                stickers[index].center = CGPoint(x: start.x + value.translation.width,
                                                 y: start.y + value.translation.height)
            }
            .onEnded { _ in dragStart = nil }
    }

    // MARK: 操作

    private func add(_ sticker: Sticker, at point: CGPoint? = nil) {
        var sticker = sticker
        let bounds = canvas.bounds
        if let point {
            sticker.center = point
        } else {
            // 少しずつずらして、写真のまんなかあたりに置く
            let offset = CGFloat(stickers.count % 5) * 18 - 36
            sticker.center = CGPoint(x: bounds.midX + offset, y: bounds.midY + offset)
        }
        sticker.angle = sticker.kind.defaultAngle
        sticker.scale = nextScale
        stickers.append(sticker)
        selected = sticker.id
        if !Sticker.Kind.freeTextKinds.contains(sticker.kind) { mode = .sticker }
    }

    private func edit(_ sticker: Sticker) {
        guard sticker.kind != .emoji, sticker.kind != .custom else { return }
        selected = sticker.id
        if sticker.kind == .nico, AAText.isArt(sticker.text) {
            aaSheet = AASheet(editing: sticker.id, text: sticker.text)
            return
        }
        entryText = sticker.text
        textEntry = TextEntry(newKind: nil, editing: sticker.id)
    }

    private func commitText() {
        guard let entry = textEntry else { return }
        let text = entryText.trimmingCharacters(in: .whitespacesAndNewlines)
        textEntry = nil
        guard !text.isEmpty else { return }
        if let kind = entry.newKind {
            var sticker = Sticker(kind: kind, text: text)
            if Sticker.Kind.freeTextKinds.contains(kind) { sticker.tint = textTint }
            if kind == .nico { sticker.flows = flowNew }
            add(sticker, at: entry.at)
        } else if let id = entry.editing, let index = stickers.firstIndex(where: { $0.id == id }) {
            stickers[index].text = text
        }
    }

    private func undo() {
        if mode != .pen, !stickers.isEmpty {
            let last = stickers.removeLast()
            if selected == last.id { selected = nil }
        } else {
            canvas.undoManager?.undo()
        }
    }

    private func fittedSize(in area: CGSize) -> CGSize {
        let ratio = image.size.width / max(image.size.height, 1)
        let width = min(area.width, area.height * ratio)
        return CGSize(width: width, height: width / ratio)
    }

    /// 元の写真の大きさで、写真・落書き・ステッカーを 1 枚に重ねる（ステッカーは落書きの上）
    @MainActor
    private func composite() -> UIImage {
        let bounds = canvas.bounds
        let scale = image.size.width / max(bounds.width, 1)
        var stickerImage: UIImage?
        let burned = stickers.filter { !$0.flows }
        if !burned.isEmpty {
            let layer = ZStack {
                ForEach(burned) { sticker in
                    StickerView(sticker: sticker, base: bounds.width * 0.42)
                        .scaleEffect(sticker.scale)
                        .rotationEffect(sticker.angle)
                        .position(sticker.center)
                }
            }
            .frame(width: bounds.width, height: bounds.height)
            let renderer = ImageRenderer(content: layer)
            renderer.scale = scale
            renderer.isOpaque = false
            stickerImage = renderer.uiImage
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            let rect = CGRect(origin: .zero, size: image.size)
            image.draw(in: rect)
            canvas.drawing.image(from: bounds, scale: scale).draw(in: rect)
            stickerImage?.draw(in: rect)
        }
    }
}

// MARK: - ステッカー

struct Sticker: Identifiable {
    enum Kind: Hashable {
        case emoji
        /// 赤い箱に白い斜めの太字（ストリートブランドのボックスロゴ風。文字は自分で入れる）
        case boxLogo
        /// 名札「HELLO my name is」
        case nameTag
        /// 黄色と黒の CAUTION テープ
        case caution
        /// フィルムカメラの日付（オレンジの数字）
        case dateStamp
        /// ふきだし
        case bubble
        /// マスキングテープに手書き
        case tape
        /// 携帯ゲーム機のお絵かきチャットのような、罫線の入った白い吹き出し（名前のタブつき、ドットの文字）
        case chat
        /// ドットの文字（白いふちどり）
        case pixel
        /// PSP のメニューのような、細くて光る文字
        case xmb
        /// ニコニコ動画のコメントのような、ふちどりの太字。2 行以上はアスキーアート（`AAText`）
        case nico
        /// シール帳のシール（写真から切り抜いたもの）
        case custom

        static let textKinds: [Kind] = [.boxLogo, .nameTag, .caution, .dateStamp, .bubble, .tape]
        /// 文字のモードで選べる種類
        static let freeTextKinds: [Kind] = [.nico, .chat, .pixel, .xmb]

        var name: String {
            switch self {
            case .emoji: return "絵文字"
            case .boxLogo: return "ボックスロゴ"
            case .nameTag: return "HELLO my name is"
            case .caution: return "CAUTION テープ"
            case .dateStamp: return "日付"
            case .bubble: return "ふきだし"
            case .tape: return "マスキングテープ"
            case .chat: return "チャット"
            case .pixel: return "ドット文字"
            case .xmb: return "XMB 風の文字"
            case .nico: return "ニコニコ風"
            case .custom: return "シール"
            }
        }

        /// 貼るときに最初に入っている文字
        var defaultText: String {
            switch self {
            case .emoji: return ""
            case .boxLogo: return "Film"
            case .nameTag: return "なまえ"
            case .caution: return "CAUTION"
            case .dateStamp: return Self.today
            case .bubble: return "やっほー！"
            case .tape: return "memories"
            case .chat, .pixel, .xmb, .nico, .custom: return ""
            }
        }

        /// 上の列の見本の文字
        var sampleText: String {
            switch self {
            case .nameTag: return "Me"
            case .bubble: return "Hi!"
            case .tape: return "memo"
            case .chat: return "やっほー"
            case .pixel: return "PLAY!"
            case .xmb: return "Photo"
            case .nico: return "ｷﾀ━(ﾟ∀ﾟ)━!!"
            default: return defaultText
            }
        }

        var defaultAngle: Angle {
            switch self {
            case .nameTag: return .degrees(-6)
            case .caution: return .degrees(-12)
            case .tape: return .degrees(4)
            default: return .zero
            }
        }

        /// フィルムカメラの写し込みの日付の形（'26 10 11）
        private static var today: String {
            let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            return String(format: "'%02d %02d %02d", (parts.year ?? 0) % 100, parts.month ?? 0, parts.day ?? 0)
        }
    }

    let id = UUID()
    var kind: Kind
    var text: String
    /// 落書きの面の中の位置
    var center: CGPoint = .zero
    var scale: CGFloat = 1
    var angle: Angle = .zero
    /// 文字の色（`palette` の番号）
    var tint = 0
    /// シール帳のシールの画像
    var image: UIImage?
    /// ニコニコ風の文字を、写真に焼きつけず流れるコメントにする
    var flows = false

    init(kind: Kind, text: String, tint: Int = 0, image: UIImage? = nil) {
        self.kind = kind
        self.text = text
        self.tint = tint
        self.image = image
    }

    /// 文字の色：黒・白・赤・青・緑・ピンク（お絵かきチャットのような、はっきりした色）と、
    /// ニコニコのコメントの色から 黄・オレンジ・水色・紫。番号は保存しないが、前の 6 色の順は変えない
    static let palette: [Color] = [
        Color(red: 0.1, green: 0.1, blue: 0.12), .white, Color(red: 0.92, green: 0.16, blue: 0.2),
        Color(red: 0.15, green: 0.4, blue: 0.95), Color(red: 0.1, green: 0.7, blue: 0.3), Color(red: 1, green: 0.45, blue: 0.72),
        Color(red: 1, green: 0.92, blue: 0.1), Color(red: 1, green: 0.6, blue: 0.1), Color(red: 0.1, green: 0.9, blue: 1),
        Color(red: 0.65, green: 0.35, blue: 0.95),
    ]
}

/// ステッカー 1 枚の見た目。base は大きさのもと（写真の幅の 4 割ほど）
struct StickerView: View {
    let sticker: Sticker
    let base: CGFloat

    private static let red = Color(red: 0.88, green: 0.1, blue: 0.15)
    private static let yellow = Color(red: 1, green: 0.84, blue: 0.0)

    var body: some View {
        switch sticker.kind {
        case .emoji:
            Text(sticker.text)
                .font(.system(size: base * 0.55))

        case .custom:
            if let image = sticker.image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: base * 0.9, height: base * 0.9)
            }

        case .boxLogo:
            Text(sticker.text)
                .font(.custom("Futura-Bold", size: base * 0.2))
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                // 右に傾けた太字（Futura の太字には斜体がないので、ゆがめて作る）
                .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.2, d: 1, tx: base * 0.03, ty: 0))
                .padding(.horizontal, base * 0.07)
                .padding(.vertical, base * 0.025)
                .background(Self.red)

        case .nameTag:
            VStack(spacing: 0) {
                VStack(spacing: base * 0.005) {
                    Text("HELLO")
                        .font(.system(size: base * 0.17, weight: .black))
                    Text("my name is")
                        .font(.system(size: base * 0.065, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.vertical, base * 0.04)
                .frame(maxWidth: .infinity)
                .background(Self.red)
                Text(sticker.text)
                    .font(.custom("MarkerFelt-Wide", size: base * 0.17))
                    .foregroundStyle(.black)
                    .lineLimit(1)
                    .minimumScaleFactor(0.4)
                    .padding(.horizontal, base * 0.05)
                    .frame(maxWidth: .infinity, minHeight: base * 0.32)
                    .background(Color.white)
                Self.red.frame(height: base * 0.06)
            }
            .frame(width: base)
            .clipShape(RoundedRectangle(cornerRadius: base * 0.06, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: base * 0.02, y: base * 0.01)

        case .caution:
            Text(sticker.text)
                .font(.system(size: base * 0.11, weight: .black))
                .tracking(base * 0.01)
                .foregroundStyle(.black)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, base * 0.12)
                .padding(.vertical, base * 0.06)
                .background(Self.yellow)
                .overlay(alignment: .top) { CautionStripes().frame(height: base * 0.035) }
                .overlay(alignment: .bottom) { CautionStripes().frame(height: base * 0.035) }

        case .dateStamp:
            Text(sticker.text)
                .font(.system(size: base * 0.13, weight: .semibold, design: .monospaced))
                .foregroundStyle(Color(red: 1, green: 0.55, blue: 0.1))
                .lineLimit(1)
                .fixedSize()
                .shadow(color: Color(red: 1, green: 0.4, blue: 0).opacity(0.8), radius: base * 0.015)

        case .bubble:
            Text(sticker.text)
                .font(.system(size: base * 0.1, weight: .bold, design: .rounded))
                .foregroundStyle(.black)
                .multilineTextAlignment(.center)
                .frame(maxWidth: base * 1.2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, base * 0.08)
                .padding(.vertical, base * 0.05)
                .background(BubbleShape(tail: base * 0.08).fill(.white))
                .overlay(BubbleShape(tail: base * 0.08).stroke(.black, lineWidth: max(base * 0.012, 1)))
                .padding(.bottom, base * 0.08)

        case .chat:
            ChatBubbleText(text: sticker.text, color: Sticker.palette[min(sticker.tint, Sticker.palette.count - 1)],
                           base: base)

        case .pixel:
            PixelText(text: sticker.text, color: UIColor(Sticker.palette[min(sticker.tint, Sticker.palette.count - 1)]),
                      dot: max(base * 0.022, 1.5))

        case .nico:
            let color = Sticker.palette[min(sticker.tint, Sticker.palette.count - 1)]
            if AAText.isArt(sticker.text) {
                AAText(text: sticker.text, color: color, size: base * 0.075)
            } else {
                NicoText(text: sticker.text, color: color, size: base * 0.14)
            }

        case .xmb:
            Text(sticker.text)
                .font(.system(size: base * 0.14, weight: .light))
                .tracking(base * 0.004)
                .foregroundStyle(Sticker.palette[min(sticker.tint, Sticker.palette.count - 1)])
                .multilineTextAlignment(.center)
                .fixedSize()
                // ふわっと光る
                .shadow(color: .white.opacity(0.9), radius: base * 0.02)
                .shadow(color: .white.opacity(0.5), radius: base * 0.06)

        case .tape:
            Text(sticker.text)
                .font(.custom("Noteworthy-Bold", size: base * 0.11))
                .foregroundStyle(Color(red: 0.25, green: 0.22, blue: 0.2))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, base * 0.1)
                .padding(.vertical, base * 0.035)
                .background(Color(red: 0.96, green: 0.86, blue: 0.62).opacity(0.85))
        }
    }
}

/// DS Lite・PSP のような見た目の色
enum DSStyle {
    /// つやのある白い本体（上が明るく、下が少し灰色）
    static let body = LinearGradient(colors: [Color(white: 0.97), Color(white: 0.88)], startPoint: .top, endPoint: .bottom)
    static let top = Color(white: 0.95)
    static let bezel = Color(white: 0.12)
    static let ink = Color(white: 0.22)
    /// 選ばれているキーの、DS のような明るい青
    static let lit = Color(red: 0.12, green: 0.55, blue: 0.95)
    /// PSP のメニューの背景のような、深い青
    static let xmbBack = LinearGradient(colors: [Color(red: 0.1, green: 0.2, blue: 0.45), Color(red: 0.25, green: 0.45, blue: 0.75)],
                                        startPoint: .bottomLeading, endPoint: .topTrailing)

    /// つやのあるキー（上半分に光の帯）
    static func key(lit on: Bool) -> LinearGradient {
        on ? LinearGradient(colors: [Color(red: 0.4, green: 0.75, blue: 1), lit], startPoint: .top, endPoint: .bottom)
           : LinearGradient(colors: [.white, Color(white: 0.86)], startPoint: .top, endPoint: .bottom)
    }
}

/// ドットの文字：小さく文字を描いてから、ぼかさずに拡大する（にじみのない、ゲーム機の画面のような文字）。
/// まわりを 1 ドット白でふちどって、どんな写真の上でも読めるようにする
struct PixelText: View {
    let text: String
    let color: UIColor
    /// 1 ドットの大きさ
    let dot: CGFloat

    var body: some View {
        let bitmap = Self.bitmap(text, color: color)
        Image(uiImage: bitmap)
            .interpolation(.none)
            .resizable()
            .frame(width: bitmap.size.width * dot, height: bitmap.size.height * dot)
    }

    static func bitmap(_ text: String, color: UIColor, outline: Bool = true) -> UIImage {
        let font = UIFont(name: "HiraginoSans-W6", size: 12) ?? .boldSystemFont(ofSize: 12)
        let string = text.isEmpty ? " " : text
        let main = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
        let edgeColor: UIColor = isLight(color) ? .black : .white
        let edge = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: edgeColor])
        let box = main.boundingRect(with: CGSize(width: 400, height: 400), options: [.usesLineFragmentOrigin], context: nil)
        let pad: CGFloat = outline ? 1 : 0
        let size = CGSize(width: ceil(box.width) + pad * 2, height: ceil(box.height) + pad * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            // ぼかさない（1 ドットずつの、くっきりした文字にする）
            context.cgContext.setShouldAntialias(false)
            context.cgContext.setAllowsAntialiasing(false)
            context.cgContext.setShouldSmoothFonts(false)
            if outline {
                for (dx, dy) in [(-1.0, 0.0), (1, 0), (0, -1), (0, 1)] {
                    edge.draw(with: CGRect(x: pad + dx, y: pad + dy, width: box.width, height: box.height),
                              options: [.usesLineFragmentOrigin], context: nil)
                }
            }
            main.draw(with: CGRect(x: pad, y: pad, width: box.width, height: box.height),
                      options: [.usesLineFragmentOrigin], context: nil)
        }
    }

    private static func isLight(_ color: UIColor) -> Bool {
        var white: CGFloat = 0
        color.getWhite(&white, alpha: nil)
        return white > 0.7
    }
}

/// お絵かきチャットのような吹き出し：白い紙に水色の罫線、左上に名前のタブ、ドットの文字
private struct ChatBubbleText: View {
    let text: String
    let color: Color
    let base: CGFloat

    var body: some View {
        let dot = max(base * 0.02, 1.5)
        let name = AlbumStore.shared.nickname.isEmpty ? "ME" : AlbumStore.shared.nickname
        VStack(alignment: .leading, spacing: 0) {
            PixelText(text: name, color: UIColor(red: 0.55, green: 0.3, blue: 0.75, alpha: 1), dot: dot * 0.8)
                .padding(.horizontal, base * 0.03)
                .padding(.vertical, base * 0.012)
                .background(Color(red: 0.93, green: 0.88, blue: 1))
                .overlay(Rectangle().stroke(Color(red: 0.55, green: 0.3, blue: 0.75), lineWidth: max(dot * 0.6, 1)))
            PixelText(text: text, color: UIColor(color == .white ? Color(white: 0.1) : color), dot: dot)
                .padding(.horizontal, base * 0.05)
                .padding(.vertical, base * 0.04)
                .frame(minWidth: base * 0.6, alignment: .leading)
                .background(
                    // 水色の罫線
                    Canvas { context, size in
                        context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
                        let step = max(dot * 14, 6)
                        var y = step
                        while y < size.height {
                            context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: max(dot * 0.5, 0.75))),
                                         with: .color(Color(red: 0.6, green: 0.8, blue: 0.95)))
                            y += step
                        }
                    }
                )
                .overlay(Rectangle().stroke(Color(red: 0.55, green: 0.3, blue: 0.75), lineWidth: max(dot * 0.6, 1)))
        }
        .fixedSize()
        .shadow(color: .black.opacity(0.25), radius: base * 0.01, y: base * 0.008)
    }
}

/// CAUTION テープのふちの、黄色と黒の斜めのしま
private struct CautionStripes: View {
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.black))
            let step = max(size.height * 2, 2)
            var x = -size.height
            while x < size.width + size.height {
                var path = Path()
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                path.addLine(to: CGPoint(x: x + size.height + step / 2, y: 0))
                path.addLine(to: CGPoint(x: x + step / 2, y: size.height))
                path.closeSubpath()
                context.fill(path, with: .color(Color(red: 1, green: 0.84, blue: 0.0)))
                x += step
            }
        }
    }
}

/// ふきだし：角の丸い四角と、左下のしっぽ
private struct BubbleShape: Shape {
    let tail: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(roundedRect: rect, cornerRadius: min(rect.height / 2, tail * 2.5))
        path.move(to: CGPoint(x: rect.minX + tail * 1.5, y: rect.maxY - 1))
        path.addLine(to: CGPoint(x: rect.minX + tail * 0.8, y: rect.maxY + tail))
        path.addLine(to: CGPoint(x: rect.minX + tail * 3, y: rect.maxY - 1))
        path.closeSubpath()
        return path
    }
}

/// PencilKit の描くところ。ペンのモードのときだけ道具パレットを出す
private struct CanvasRepresentable: UIViewRepresentable {
    let canvas: PKCanvasView
    let drawing: Bool

    func makeUIView(context: Context) -> PKCanvasView {
        canvas.drawingPolicy = .anyInput
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.tool = PKInkingTool(.marker, color: .systemPink, width: 18)
        context.coordinator.picker.addObserver(canvas)
        return canvas
    }

    func updateUIView(_ view: PKCanvasView, context: Context) {
        let picker = context.coordinator.picker
        let show = drawing
        DispatchQueue.main.async {
            picker.setVisible(show, forFirstResponder: view)
            if show { view.becomeFirstResponder() } else { view.resignFirstResponder() }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        let picker = PKToolPicker()
    }
}
