import PhotosUI
import SwiftUI

/// シールにする写真（シートを開くのに使う）
struct StickerSource: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// シール帳だけの見た目（平成のシール帳・プリ帳のような、パステルと丸い文字。アプリのほかの画面とは別の世界）
enum Cute {
    static let pink = Color(red: 1, green: 0.494, blue: 0.714)
    static let pinkShadow = Color(red: 0.953, green: 0.702, blue: 0.812)
    static let pinkPale = Color(red: 1, green: 0.906, blue: 0.945)
    static let ink = Color(red: 0.42, green: 0.294, blue: 0.369)
    static let lavender = Color(red: 0.922, green: 0.867, blue: 1)
    static let mint = Color(red: 0.784, green: 0.941, blue: 0.886)
    static let mintDeep = Color(red: 0.714, green: 0.918, blue: 0.847)
    static let mintShadow = Color(red: 0.561, green: 0.827, blue: 0.737)
    static let mintInk = Color(red: 0.184, green: 0.561, blue: 0.447)
    static let ring = Color(red: 0.804, green: 0.722, blue: 0.902)
    static let tabs: [Color] = [
        Color(red: 1, green: 0.612, blue: 0.796), Color(red: 0.725, green: 0.635, blue: 1),
        Color(red: 0.498, green: 0.839, blue: 0.741), Color(red: 1, green: 0.808, blue: 0.361),
        Color(red: 0.62, green: 0.831, blue: 1),
    ]

    /// 丸ゴシック（iPhone に入っているヒラギノ丸ゴ）
    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("HiraMaruProN-W4", size: size, relativeTo: style)
    }

    static var background: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 1, green: 0.89, blue: 0.94), lavender], startPoint: .top, endPoint: .bottom)
            Canvas { context, size in
                let step: CGFloat = 26
                var y: CGFloat = 4
                while y < size.height {
                    var x: CGFloat = 4
                    while x < size.width {
                        context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 4, height: 4)), with: .color(.white.opacity(0.8)))
                        x += step
                    }
                    y += step
                }
            }
        }
        .ignoresSafeArea()
    }
}

/// ふちどりの文字（白い文字にピンクのふち）
private struct OutlinedText: View {
    let text: String
    let size: CGFloat
    var color: Color = Cute.pink

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { index in
                let angle = Double(index) * .pi / 4
                Text(text)
                    .font(Cute.font(size, relativeTo: .title2))
                    .foregroundStyle(color)
                    .offset(x: cos(angle) * 2.5, y: sin(angle) * 2.5)
            }
            Text(text)
                .font(Cute.font(size, relativeTo: .title2))
                .foregroundStyle(.white)
        }
    }
}

/// 白くて丸い、押すと沈むボタン
private struct CuteButtonStyle: ButtonStyle {
    var tint: Color = Cute.pink
    var shadow: Color = Cute.pinkShadow

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(Cute.font(13, relativeTo: .footnote))
            .foregroundStyle(tint)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(.white).shadow(color: shadow, radius: 0, x: 0, y: pressed ? 0 : 3))
            .offset(y: pressed ? 3 : 0)
            .animation(.snappy(duration: 0.08), value: pressed)
    }
}

/// 台紙の柄
private struct PagePattern: View {
    let style: PageStyle

    var body: some View {
        Canvas { context, size in
            switch style {
            case .dots:
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 1, green: 0.965, blue: 0.98)))
                dots(&context, size, step: 22, radius: 3, color: Color(red: 1, green: 0.702, blue: 0.827), shift: 0)
                dots(&context, size, step: 22, radius: 3, color: Color(red: 1, green: 0.851, blue: 0.918), shift: 11)
            case .gingham:
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.95, green: 1, blue: 0.976)))
                let band = Color(red: 0.494, green: 0.839, blue: 0.741).opacity(0.22)
                var p: CGFloat = 0
                while p < max(size.width, size.height) {
                    context.fill(Path(CGRect(x: p, y: 0, width: 11, height: size.height)), with: .color(band))
                    context.fill(Path(CGRect(x: 0, y: p, width: size.width, height: 11)), with: .color(band))
                    p += 22
                }
            case .hearts:
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.969, green: 0.949, blue: 1)))
                let heart = context.resolve(Text("♥").font(.system(size: 12)).foregroundColor(Color(red: 0.851, green: 0.796, blue: 1)))
                var row = 0
                var y: CGFloat = 12
                while y < size.height {
                    var x: CGFloat = row.isMultiple(of: 2) ? 12 : 27
                    while x < size.width {
                        context.draw(heart, at: CGPoint(x: x, y: y))
                        x += 30
                    }
                    y += 26
                    row += 1
                }
            case .grid:
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 0.957, green: 0.98, blue: 1)))
                let line = Color(red: 0.812, green: 0.902, blue: 1)
                var p: CGFloat = 0
                while p < max(size.width, size.height) {
                    context.fill(Path(CGRect(x: p, y: 0, width: 1, height: size.height)), with: .color(line))
                    context.fill(Path(CGRect(x: 0, y: p, width: size.width, height: 1)), with: .color(line))
                    p += 22
                }
            case .lemon:
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(red: 1, green: 0.984, blue: 0.902)))
                dots(&context, size, step: 18, radius: 2.5, color: Color(red: 1, green: 0.898, blue: 0.541), shift: 0)
            }
        }
    }

    private func dots(_ context: inout GraphicsContext, _ size: CGSize, step: CGFloat, radius: CGFloat,
                      color: Color, shift: CGFloat) {
        var y = shift
        while y < size.height + step {
            var x = shift
            while x < size.width + step {
                context.fill(Path(ellipseIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)),
                             with: .color(color))
                x += step
            }
            y += step
        }
    }
}

/// 台紙の上の 1 枚
struct BookPiece: Identifiable {
    let id: String
    let name: String
    let image: UIImage?
    let placement: StickerPlacement
    /// 自分のシール（動かせる）
    let item: StickerItem?
}

/// シールの見た目（白いふちの上に、ぷっくりシールのつや）
private struct StickerFace: View {
    let image: UIImage

    var body: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
            .overlay {
                LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0)], startPoint: .topLeading, endPoint: .center)
                    .mask(Image(uiImage: image).resizable().scaledToFit())
                    .blendMode(.screen)
            }
            .shadow(color: Color(red: 0.78, green: 0.35, blue: 0.55).opacity(0.35), radius: 1.5, x: 0, y: 2)
    }
}

/// 台紙に貼ったシール 1 枚。自分のシールなら、指で動かす・2 本指で大きさと向き・長押しでメニュー
private struct PlacedSticker: View {
    let piece: BookPiece
    let pageSize: CGSize
    let editable: Bool
    var onCommit: (Double, Double, Double, Double) -> Void = { _, _, _, _ in }
    var menu: AnyView? = nil

    @State private var drag: CGSize = .zero
    @State private var pinch: CGFloat = 1
    @State private var twist: Angle = .zero

    var body: some View {
        let base = min(pageSize.width, pageSize.height) * 0.34
        let placement = piece.placement
        Group {
            if let image = piece.image {
                StickerFace(image: image)
            } else {
                Image(systemName: "seal").foregroundStyle(Cute.pink)
            }
        }
        .frame(width: base, height: base)
        .scaleEffect(placement.scale * pinch)
        .rotationEffect(.degrees(placement.angle) + twist)
        .position(x: placement.x * pageSize.width + drag.width, y: placement.y * pageSize.height + drag.height)
        .gesture(dragGesture, including: editable ? .all : .subviews)
        .simultaneousGesture(pinchGesture, including: editable ? .all : .subviews)
        .contextMenu {
            if let menu { menu }
        }
        .accessibilityLabel(":\(piece.name):")
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { drag = $0.translation }
            .onEnded { _ in commit() }
    }

    private var pinchGesture: some Gesture {
        MagnifyGesture()
            .simultaneously(with: RotateGesture())
            .onChanged { value in
                if let magnify = value.first { pinch = magnify.magnification }
                if let rotate = value.second { twist = rotate.rotation }
            }
            .onEnded { _ in commit() }
    }

    private func commit() {
        let p = piece.placement
        let x = p.x + drag.width / max(pageSize.width, 1)
        let y = p.y + drag.height / max(pageSize.height, 1)
        onCommit(x, y, p.scale * pinch, p.angle + twist.degrees)
        drag = .zero
        pinch = 1
        twist = .zero
    }
}

/// 台紙 1 ページ（柄、キラキラ、貼ったシール。自分の帳ならシールいれから引っぱって貼れる）
private struct BookPageView: View {
    let page: BookPage
    let index: Int
    let pieces: [BookPiece]
    let editable: Bool
    var onCommit: (BookPiece, Double, Double, Double, Double) -> Void = { _, _, _, _, _ in }
    var onDrop: (String, Double, Double) -> Void = { _, _, _ in }
    var menu: (BookPiece) -> AnyView? = { _ in nil }

    var body: some View {
        GeometryReader { geo in
            let shape = UnevenRoundedRectangle(topLeadingRadius: 10, bottomLeadingRadius: 10,
                                               bottomTrailingRadius: 22, topTrailingRadius: 22, style: .continuous)
            ZStack {
                PagePattern(style: page.style)
                sparkles(in: geo.size)
                ForEach(pieces) { piece in
                    PlacedSticker(piece: piece, pageSize: geo.size, editable: editable && piece.item != nil,
                                  onCommit: { x, y, s, a in onCommit(piece, x, y, s, a) },
                                  menu: menu(piece))
                }
                if pieces.isEmpty && editable {
                    Text("下のシールいれから\nひっぱって はってね")
                        .font(Cute.font(14, relativeTo: .subheadline))
                        .foregroundStyle(Cute.pink.opacity(0.6))
                        .multilineTextAlignment(.center)
                }
            }
            .clipShape(shape)
            .overlay(shape.stroke(.white, lineWidth: 3))
            .background(shape.fill(Cute.pinkShadow).offset(y: 4))
            .contentShape(shape)
            .dropDestination(for: String.self) { ids, location in
                guard editable, let id = ids.first else { return false }
                onDrop(id, location.x / max(geo.size.width, 1), location.y / max(geo.size.height, 1))
                return true
            }
        }
    }

    /// ページごとに決まった位置のキラキラ
    private func sparkles(in size: CGSize) -> some View {
        var generator = SparkleRandom(seed: UInt64(index + 1) * 2654435761)
        let points = (0..<5).map { _ in
            CGPoint(x: generator.next() * size.width, y: generator.next() * size.height)
        }
        return ZStack {
            ForEach(points.indices, id: \.self) { i in
                Text("✦")
                    .font(.system(size: i.isMultiple(of: 2) ? 14 : 10))
                    .foregroundStyle(.white)
                    .shadow(color: Cute.pink.opacity(0.6), radius: 3)
                    .position(points[i])
            }
        }
        .allowsHitTesting(false)
    }
}

/// 毎回同じ並びになる乱数（キラキラの位置を、開くたびに変えないため）
private struct SparkleRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed == 0 ? 1 : seed }
    mutating func next() -> CGFloat {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return CGFloat(state % 10_000) / 10_000
    }
}

/// 本の飾り（左のバインダーのリング、上のしおりのリボン、右のインデックスのタブ）
private struct BookFrame<Content: View>: View {
    let pages: [BookPage]
    @Binding var current: Int
    @ViewBuilder let content: Content

    var body: some View {
        content
            .overlay(alignment: .leading) {
                VStack {
                    ForEach(0..<3, id: \.self) { i in
                        if i > 0 { Spacer() }
                        Capsule()
                            .fill(LinearGradient(colors: [.white, Cute.ring], startPoint: .top, endPoint: .bottom))
                            .frame(width: 24, height: 14)
                            .shadow(color: Cute.ring.opacity(0.8), radius: 0, x: 0, y: 2)
                    }
                }
                .padding(.vertical, 50)
                .offset(x: -10)
                .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                Rectangle()
                    .fill(LinearGradient(colors: [Color(red: 1, green: 0.56, blue: 0.76), Cute.pink],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: 16, height: 64)
                    .mask(RibbonTail())
                    .offset(x: -40, y: -6)
                    .allowsHitTesting(false)
            }
            .overlay(alignment: .topTrailing) {
                VStack(spacing: 6) {
                    ForEach(Array(pages.enumerated()).filter { !$0.element.title.isEmpty }, id: \.offset) { entry in
                        Button {
                            withAnimation(.snappy) { current = entry.offset }
                        } label: {
                            Text(entry.element.title)
                                .font(Cute.font(10, relativeTo: .caption2))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .fixedSize()
                                .rotationEffect(.degrees(90))
                                .frame(width: 26, height: 64)
                                .background(UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: 0,
                                                                   bottomTrailingRadius: 10, topTrailingRadius: 10)
                                    .fill(Cute.tabs[entry.offset % Cute.tabs.count]))
                                .offset(x: current == entry.offset ? 4 : 0)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 30)
                .offset(x: 24)
            }
    }
}

/// リボンの先（V の字に切れた形）
private struct RibbonTail: Shape {
    func path(in rect: CGRect) -> Path {
        Path { p in
            p.move(to: .zero)
            p.addLine(to: CGPoint(x: rect.maxX, y: 0))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.width * 0.6))
            p.addLine(to: CGPoint(x: 0, y: rect.maxY))
            p.closeSubpath()
        }
    }
}

/// ページの番号（ハートの中）と、めくる矢印
private struct PageCounter: View {
    @Binding var current: Int
    let count: Int

    var body: some View {
        HStack(spacing: 10) {
            Button {
                withAnimation(.snappy) { current = max(current - 1, 0) }
            } label: {
                Image(systemName: "arrowtriangle.left.fill").font(.caption)
            }
            .buttonStyle(CuteButtonStyle())
            .disabled(current == 0)
            ZStack {
                Image(systemName: "heart.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Cute.pink)
                Text("\(current + 1)")
                    .font(Cute.font(13, relativeTo: .footnote))
                    .foregroundStyle(.white)
                    .offset(y: -1)
            }
            Text("/ \(count)")
                .font(Cute.font(13, relativeTo: .footnote))
                .foregroundStyle(Cute.pink)
            Button {
                withAnimation(.snappy) { current = min(current + 1, count - 1) }
            } label: {
                Image(systemName: "arrowtriangle.right.fill").font(.caption)
            }
            .buttonStyle(CuteButtonStyle())
            .disabled(current >= count - 1)
        }
    }
}

// MARK: - 自分のシール帳

/// シール帳：自分専用（アルバムの写真とは別）。ページに好きな位置・向きで貼る。シールいれから引っぱって（またはタップで）貼る、
/// 長押しで はがす・あげる・名前・消す。貼ったページは共有アルバムのメンバーにも見える
struct StickerBookView: View {
    @ObservedObject var store: AlbumStore
    @ObservedObject private var book = StickerBook.shared
    @Environment(\.dismiss) private var dismiss
    @State private var current = 0
    @State private var pickingOne = false
    @State private var pickingMany = false
    @State private var oneItem: PhotosPickerItem?
    @State private var manyItems: [PhotosPickerItem] = []
    @State private var making: StickerSource?
    @State private var giving: StickerItem?
    @State private var friends: [AlbumStore.StickerFriend] = []
    @State private var renaming: StickerItem?
    @State private var nameField = ""
    @State private var titling = false
    @State private var titleField = ""
    @State private var showingFriends = false
    @State private var batch: (done: Int, total: Int)?
    @State private var toast: String?
    @State private var stuck = 0
    @State private var breeding = false

    var body: some View {
        ZStack {
            Cute.background
            VStack(spacing: 14) {
                topBar
                if !store.stickerAsks.isEmpty { asksBanner }
                BookFrame(pages: book.pages, current: $current) {
                    TabView(selection: $current) {
                        ForEach(book.pages.indices, id: \.self) { index in
                            BookPageView(page: book.pages[index], index: index, pieces: pieces(on: index), editable: true,
                                         onCommit: { piece, x, y, s, a in
                                             if let item = piece.item { book.move(item, x: x, y: y, scale: s, angle: a) }
                                         },
                                         onDrop: { id, x, y in stick(id, x: x, y: y) },
                                         menu: { piece in piece.item.map { AnyView(menu(for: $0, placed: true)) } })
                                .padding(.vertical, 6)
                                .tag(index)
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                }
                .padding(.leading, 18)
                .padding(.trailing, 30)
                pageRow
                tray
            }
            .padding(.top, 8)
            if let message = batch.map({ "シールを つくってるよ \($0.done)/\($0.total)" }) ?? toast {
                VStack {
                    Spacer()
                    Text(message)
                        .font(Cute.font(13, relativeTo: .footnote))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Cute.pink))
                        .padding(.bottom, 170)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: stuck)
        .photosPicker(isPresented: $pickingOne, selection: $oneItem, matching: .images)
        .photosPicker(isPresented: $pickingMany, selection: $manyItems, maxSelectionCount: 20, matching: .images)
        .task {
            DebugLog.add("シール帳を開いた")
            await refresh()
        }
        .onDisappear {
            DebugLog.add("シール帳が閉じた")
            book.markAllSeen()
            Task {
                await book.sync()
                await store.publishStickerBook()
            }
        }
        .onChange(of: book.pages.count) { _, count in
            if current >= count { current = max(count - 1, 0) }
        }
        .onChange(of: oneItem) { _, item in
            guard let item else { return }
            oneItem = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    making = StickerSource(image: image)
                }
            }
        }
        .onChange(of: manyItems) { _, items in
            guard !items.isEmpty else { return }
            manyItems = []
            makeMany(items)
        }
        .sheet(item: $making) { source in
            StickerMakerView(source: source.image)
        }
        .sheet(isPresented: $breeding) {
            BreedSheet()
        }
        .sheet(isPresented: $showingFriends) {
            FriendBooksSheet(store: store)
        }
        .confirmationDialog("だれに あげる？", isPresented: present($giving), titleVisibility: .visible,
                            presenting: giving) { item in
            ForEach(friends) { friend in
                Button(friend.name) { give(item, to: friend) }
            }
        } message: { _ in
            Text(friends.isEmpty ? "共有アルバムに友だちがいると、あげられます。" : "コピーをあげます（自分の分も残ります）。")
        }
        .alert("シールの名前", isPresented: present($renaming)) {
            TextField("name", text: $nameField)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("変更") {
                if let item = renaming { book.rename(item, to: nameField) }
            }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("英数字と _ が使えます（Discord の絵文字のような :名前:）")
        }
        .alert("タブの名前", isPresented: $titling) {
            TextField("たべもの", text: $titleField)
            Button("決定") { book.setTitle(titleField, page: current) }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("右のインデックスのタブに出ます（8 文字まで。空にするとタブを外します）")
        }
    }

    // MARK: ちょーだい

    /// 友だちから届いた「ちょーだい」（あげる・ことわる）
    private var asksBanner: some View {
        VStack(spacing: 6) {
            ForEach(store.stickerAsks) { ask in
                let item = book.items.first { $0.id == ask.itemID }
                HStack(spacing: 10) {
                    Group {
                        if let item, let image = book.image(item) {
                            StickerFace(image: image)
                        } else {
                            Image(systemName: "questionmark.circle").foregroundStyle(Cute.pink)
                        }
                    }
                    .frame(width: 36, height: 36)
                    Text("\(ask.fromName)が :\(ask.stickerName): を ちょーだいって！")
                        .font(Cute.font(12, relativeTo: .footnote))
                        .foregroundStyle(Cute.ink)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                    if item != nil {
                        Button("あげる") { answer(ask, give: true) }
                            .buttonStyle(CuteButtonStyle())
                    }
                    Button("ことわる") { answer(ask, give: false) }
                        .font(Cute.font(11, relativeTo: .caption))
                        .foregroundStyle(Cute.ink.opacity(0.6))
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white)
                    .shadow(color: Cute.pinkShadow, radius: 0, x: 0, y: 3))
            }
        }
        .padding(.horizontal, 14)
    }

    private func answer(_ ask: AlbumStore.StickerAsk, give: Bool) {
        Task {
            let done = await store.answer(ask, give: give)
            if give { show(done ? "\(ask.fromName)に :\(ask.stickerName): を あげたよ" : (store.status ?? "送れませんでした")) }
        }
    }

    // MARK: 上の帯

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Label("とじる", systemImage: "xmark").labelStyle(.titleAndIcon)
            }
            .buttonStyle(CuteButtonStyle())
            Spacer()
            VStack(spacing: 0) {
                OutlinedText(text: "シール帳", size: 22)
                Text("STICKER BOOK")
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .tracking(3)
                    .foregroundStyle(Cute.pink)
            }
            Spacer()
            Menu {
                Button {
                    pickingOne = true
                } label: {
                    Label("写真から つくる", systemImage: "scissors")
                }
                Button {
                    pickingMany = true
                } label: {
                    Label("まとめて つくる（自動で切り抜き）", systemImage: "square.stack.3d.up")
                }
                Button {
                    paste()
                } label: {
                    Label("コピーした画像から つくる", systemImage: "doc.on.clipboard")
                }
                Button {
                    breeding = true
                } label: {
                    Label("はいごう（2 まいから子どもを つくる）", systemImage: "sparkles")
                }
                .disabled(book.items.count < 2)
            } label: {
                Label("つくる", systemImage: "plus").labelStyle(.titleAndIcon)
            }
            .buttonStyle(CuteButtonStyle())
            .disabled(batch != nil)
        }
        .padding(.horizontal, 14)
    }

    // MARK: ページの番号と設定

    private var pageRow: some View {
        HStack {
            Button {
                showingFriends = true
            } label: {
                Label("ともだち", systemImage: "person.2.fill").labelStyle(.titleAndIcon)
            }
            .buttonStyle(CuteButtonStyle(tint: Color(red: 0.55, green: 0.42, blue: 0.9),
                                         shadow: Color(red: 0.84, green: 0.79, blue: 0.98)))
            Spacer()
            PageCounter(current: $current, count: book.pages.count)
            Spacer()
            Menu {
                Picker("台紙の柄", selection: Binding(get: { book.pages[safe: current]?.style ?? .dots },
                                                    set: { book.setStyle($0, page: current) })) {
                    ForEach(PageStyle.allCases, id: \.self) { style in
                        Text(style.title).tag(style)
                    }
                }
                Button {
                    titleField = book.pages[safe: current]?.title ?? ""
                    titling = true
                } label: {
                    Label("タブの名前", systemImage: "bookmark")
                }
                Button {
                    book.addPage()
                    withAnimation(.snappy) { current = book.pages.count - 1 }
                } label: {
                    Label("ページを ふやす", systemImage: "plus.rectangle.on.rectangle")
                }
                Button(role: .destructive) {
                    book.removePage(current)
                } label: {
                    Label("このページを けす（シールはシールいれへ）", systemImage: "trash")
                }
                .disabled(book.pages.count <= 1)
            } label: {
                Image(systemName: "paintpalette.fill")
            }
            .buttonStyle(CuteButtonStyle())
            .accessibilityLabel("ページの設定")
        }
        .padding(.horizontal, 14)
    }

    // MARK: シールいれ

    private var tray: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("シールいれ \(book.loose.count)")
                    .font(Cute.font(13, relativeTo: .footnote))
                    .foregroundStyle(Cute.mintInk)
                Spacer()
                Text(book.loose.isEmpty ? "＋つくる で つくってね" : "ひっぱって はってね")
                    .font(Cute.font(10, relativeTo: .caption2))
                    .foregroundStyle(Cute.mintInk)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(.white))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(book.loose) { item in
                        trayCell(item)
                    }
                }
                .padding(.vertical, 6)
            }
            .frame(height: 74)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Cute.mint)
                .overlay {
                    // ストライプ
                    Canvas { context, size in
                        var x: CGFloat = -size.height
                        while x < size.width {
                            var p = Path()
                            p.move(to: CGPoint(x: x, y: size.height))
                            p.addLine(to: CGPoint(x: x + size.height, y: 0))
                            context.stroke(p, with: .color(Cute.mintDeep), lineWidth: 10)
                            x += 28
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                }
                .overlay {
                    // ステッチ
                    RoundedRectangle(cornerRadius: 19, style: .continuous)
                        .strokeBorder(.white, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                        .padding(5)
                }
                .shadow(color: Cute.mintShadow, radius: 0, x: 0, y: 4)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 8)
    }

    private func trayCell(_ item: StickerItem) -> some View {
        Group {
            if let image = book.image(item) {
                StickerFace(image: image).padding(6)
            } else {
                Color.clear
            }
        }
        .frame(width: 62, height: 62)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.75)))
        .overlay(alignment: .topTrailing) {
            if item.isNew {
                Text("NEW")
                    .font(.system(size: 8, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Cute.pink))
                    .offset(x: 6, y: -6)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture {
            // タップでも、今のページのまんなか近くに貼る
            stick(item.id, x: Double.random(in: 0.3...0.7), y: Double.random(in: 0.3...0.7))
        }
        .draggable(item.id) {
            if let image = book.image(item) {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 90, height: 90)
            }
        }
        .contextMenu { menu(for: item, placed: false) }
    }

    @ViewBuilder
    private func menu(for item: StickerItem, placed: Bool) -> some View {
        Text(":\(item.name):" + (item.from.map { "（\($0)から）" } ?? ""))
        if placed {
            Button {
                book.peel(item)
            } label: {
                Label("はがす（シールいれへ）", systemImage: "arrow.uturn.down")
            }
            if let position = book.layerPosition(of: item), position.count > 1 {
                let top = position.index == position.count - 1
                let bottom = position.index == 0
                Menu {
                    Button { book.reorder(item, .front) } label: {
                        Label("いちばん上へ", systemImage: "square.3.layers.3d.top.filled")
                    }
                    .disabled(top)
                    Button { book.reorder(item, .forward) } label: {
                        Label("ひとつ上へ", systemImage: "arrow.up")
                    }
                    .disabled(top)
                    Button { book.reorder(item, .backward) } label: {
                        Label("ひとつ下へ", systemImage: "arrow.down")
                    }
                    .disabled(bottom)
                    Button { book.reorder(item, .back) } label: {
                        Label("いちばん下へ", systemImage: "square.3.layers.3d.bottom.filled")
                    }
                    .disabled(bottom)
                } label: {
                    Label("かさなり（上・下）", systemImage: "square.3.layers.3d")
                }
            }
        }
        Button {
            chooseFriend(for: item)
        } label: {
            Label("ともだちに あげる", systemImage: "gift")
        }
        Button {
            nameField = item.name
            renaming = item
        } label: {
            Label("名前を かえる", systemImage: "character.cursor.ibeam")
        }
        Button(role: .destructive) {
            book.remove(item)
        } label: {
            Label("すてる", systemImage: "trash")
        }
    }

    // MARK: 動き

    private func pieces(on page: Int) -> [BookPiece] {
        book.placed(on: page).compactMap { item in
            item.placement.map {
                BookPiece(id: item.id, name: item.name, image: book.image(item), placement: $0, item: item)
            }
        }
    }

    private func stick(_ id: String, x: Double, y: Double) {
        guard let item = book.items.first(where: { $0.id == id }) else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
            book.stick(item, page: current, x: x, y: y)
        }
        stuck += 1
    }

    private func refresh() async {
        await book.sync()
        await store.receiveStickers()
    }

    /// 選んだ写真を 1 枚ずつ自動で切り抜いて、どんどんシールいれに入れる
    private func makeMany(_ items: [PhotosPickerItem]) {
        batch = (0, items.count)
        Task {
            var made = 0
            for (index, item) in items.enumerated() {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                   let sticker = await StickerMaker.autoSticker(from: image) {
                    book.add(sticker)
                    made += 1
                }
                batch = (index + 1, items.count)
            }
            batch = nil
            let missed = items.count - made
            show(missed == 0 ? "\(made) まい つくったよ" : "\(made) まい つくったよ（\(missed) まいは切り抜けなかった）")
        }
    }

    /// 写真アプリで被写体を長押しして「コピー」した画像などから作る
    private func paste() {
        if let image = UIPasteboard.general.image {
            making = StickerSource(image: image)
        } else {
            show("コピーした画像が ないよ")
        }
    }

    private func chooseFriend(for item: StickerItem) {
        Task {
            friends = await store.stickerFriends()
            giving = item
        }
    }

    private func give(_ item: StickerItem, to friend: AlbumStore.StickerFriend) {
        Task {
            let done = await store.give(item, to: friend)
            show(done ? "\(friend.name)に :\(item.name): を あげたよ" : (store.status ?? "送れませんでした"))
        }
    }

    private func show(_ message: String) {
        withAnimation(.snappy) { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(.snappy) { if toast == message { toast = nil } }
        }
    }

    private func present<T>(_ value: Binding<T?>) -> Binding<Bool> {
        Binding(get: { value.wrappedValue != nil }, set: { if !$0 { value.wrappedValue = nil } })
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - ともだちのシール帳

/// 共有アルバムのメンバーのシール帳を選ぶ
private struct FriendBooksSheet: View {
    @ObservedObject var store: AlbumStore
    @Environment(\.dismiss) private var dismiss
    @State private var friends: [AlbumStore.StickerFriend]?

    var body: some View {
        NavigationStack {
            ZStack {
                Cute.background
                ScrollView {
                    VStack(spacing: 12) {
                        if let friends {
                            if friends.isEmpty {
                                Text("共有アルバムに友だちがいると、\nその人のシール帳が見られるよ")
                                    .font(Cute.font(14, relativeTo: .subheadline))
                                    .foregroundStyle(Cute.ink)
                                    .multilineTextAlignment(.center)
                                    .padding(.top, 60)
                            }
                            ForEach(Array(friends.enumerated()), id: \.element.id) { index, friend in
                                NavigationLink {
                                    FriendBookView(store: store, friend: friend)
                                } label: {
                                    HStack(spacing: 12) {
                                        Text(String(friend.name.prefix(1)))
                                            .font(Cute.font(16, relativeTo: .headline))
                                            .foregroundStyle(.white)
                                            .frame(width: 40, height: 40)
                                            .background(Circle().fill(Cute.tabs[index % Cute.tabs.count]))
                                        Text("\(friend.name)の シール帳")
                                            .font(Cute.font(15, relativeTo: .body))
                                            .foregroundStyle(Cute.ink)
                                        Spacer()
                                        Image(systemName: "chevron.right").foregroundStyle(Cute.pink)
                                    }
                                    .padding(14)
                                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.white)
                                        .shadow(color: Cute.pinkShadow, radius: 0, x: 0, y: 3))
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            ProgressView().padding(.top, 60)
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("ともだちの シール帳")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("とじる") { dismiss() }.tint(Cute.pink)
                }
            }
        }
        .task { friends = await store.stickerFriends() }
    }
}

/// 友だちのシール帳（見るだけ）
private struct FriendBookView: View {
    @ObservedObject var store: AlbumStore
    let friend: AlbumStore.StickerFriend
    @State private var book: AlbumStore.FriendBook?
    @State private var failed = false
    @State private var current = 0
    @State private var toast: String?

    var body: some View {
        ZStack {
            Cute.background
            if let toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(Cute.font(13, relativeTo: .footnote))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Cute.pink))
                        .padding(.bottom, 70)
                }
                .zIndex(2)
                .allowsHitTesting(false)
            }
            if let book {
                VStack(spacing: 14) {
                    BookFrame(pages: book.pages, current: $current) {
                        TabView(selection: $current) {
                            ForEach(book.pages.indices, id: \.self) { index in
                                BookPageView(page: book.pages[index], index: index, pieces: pieces(book, on: index),
                                             editable: false,
                                             menu: { piece in AnyView(Button {
                                                 ask(piece)
                                             } label: {
                                                 Label("ちょーだい！", systemImage: "hand.raised.fill")
                                             }) })
                                    .padding(.vertical, 6)
                                    .tag(index)
                            }
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))
                    }
                    .padding(.leading, 18)
                    .padding(.trailing, 30)
                    if book.pieces.isEmpty {
                        Text("\(friend.name)は まだ シールを はっていないよ")
                            .font(Cute.font(13, relativeTo: .footnote))
                            .foregroundStyle(Cute.ink)
                    }
                    PageCounter(current: $current, count: book.pages.count)
                        .padding(.bottom, 16)
                }
                .padding(.top, 8)
            } else if failed {
                Text(store.status ?? "シール帳を読めませんでした")
                    .font(Cute.font(14, relativeTo: .subheadline))
                    .foregroundStyle(Cute.ink)
                    .multilineTextAlignment(.center)
                    .padding(32)
            } else {
                ProgressView()
            }
        }
        .navigationTitle("\(friend.name)の シール帳")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            book = await store.friendBook(friend)
            failed = book == nil
        }
    }

    /// 長押しの「ちょーだい！」：持ち主に、このシールをほしいと送る
    private func ask(_ piece: BookPiece) {
        Task {
            let done = await store.askSticker(recordName: piece.id, name: piece.name, from: friend)
            withAnimation { toast = done ? "\(friend.name)に ちょーだいって おくったよ" : (store.status ?? "おくれなかった") }
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation { toast = nil }
        }
    }

    private func pieces(_ book: AlbumStore.FriendBook, on page: Int) -> [BookPiece] {
        book.pieces.filter { $0.placement.page == page }
            .sorted { $0.placement.z < $1.placement.z }
            .map { BookPiece(id: $0.id, name: $0.name, image: $0.image, placement: $0.placement, item: nil) }
    }
}

// MARK: - シールを作る画面

/// 写真からシールを作る：自動（被写体をタップで選ぶ）・なぞる（指で囲む）・形（丸・四角・ハート・星を指で引く）・そのまま。
/// 白いふちと名前を決めて「シール帳に入れる」
struct StickerMakerView: View {
    let source: UIImage

    enum Method: CaseIterable, Hashable {
        case auto, lasso, shape, whole

        var title: String {
            switch self {
            case .auto: return "自動"
            case .lasso: return "なぞる"
            case .shape: return "形"
            case .whole: return "そのまま"
            }
        }

        var systemImage: String {
            switch self {
            case .auto: return "person.crop.circle.dashed"
            case .lasso: return "lasso"
            case .shape: return "heart"
            case .whole: return "photo"
            }
        }
    }

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var method: Method = .auto
    @State private var shape: StickerShape = .circle
    @State private var edge: StickerEdge = .thin
    @State private var name = ""
    // 自動
    @State private var subjects: StickerMaker.Subjects?
    @State private var picked = IndexSet()
    @State private var subjectOverlay: UIImage?
    @State private var noSubject = false
    // なぞる・形（画像の中の座標）
    @State private var lasso: [CGPoint] = []
    @State private var shapeRect: CGRect?
    @State private var dragStart: CGPoint?
    // できあがりの見本
    @State private var preview: UIImage?
    @State private var previewVersion = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                canvas
                controls
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
            .background(Deck.body.ignoresSafeArea())
            .navigationTitle("シールを作る")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("やめる") { dismiss() }
                }
            }
        }
        .task {
            let prepared = StickerMaker.upright(source, maxPixel: 1400)
            image = prepared
            shapeRect = Self.defaultRect(for: prepared.size)
            if Self.hasTransparency(source) {
                // 透明のある画像（写真アプリでコピーした被写体など）は、そのまま使うのがいちばん
                method = .whole
            }
            do {
                let found = try await StickerMaker.subjects(in: prepared)
                subjects = found
                picked = found.all
            } catch {
                noSubject = true
                if method == .auto { method = .lasso }
            }
            await refreshOverlay()
            refreshPreview()
        }
        .onChange(of: method) { _, _ in refreshPreview() }
        .onChange(of: shape) { _, _ in refreshPreview() }
        .onChange(of: edge) { _, _ in refreshPreview() }
    }

    // MARK: 写真の面

    private var canvas: some View {
        GeometryReader { geo in
            if let image {
                let fit = Self.fit(image.size, in: geo.size)
                let scale = fit.width / image.size.width
                ZStack {
                    Image(uiImage: image)
                        .resizable()
                        .opacity(method == .auto && subjectOverlay != nil ? 0.35 : 1)
                    if method == .auto, let subjectOverlay {
                        Image(uiImage: subjectOverlay).resizable()
                    }
                    if let path = currentPath(), method == .lasso || method == .shape {
                        let shown = Path(path).applying(CGAffineTransform(scaleX: scale, y: scale))
                        // 切り取る外側を暗く
                        Path { p in
                            p.addRect(CGRect(origin: .zero, size: fit))
                            p.addPath(shown)
                        }
                        .fill(Color.black.opacity(0.5), style: FillStyle(eoFill: true))
                        shown.stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    }
                }
                .frame(width: fit.width, height: fit.height)
                .contentShape(Rectangle())
                .gesture(drawGesture(scale: scale))
                .onTapGesture(coordinateSpace: .local) { point in
                    guard method == .auto, let subjects,
                          let index = subjects.instance(at: CGPoint(x: point.x / scale, y: point.y / scale)) else { return }
                    if picked.contains(index) { picked.remove(index) } else { picked.insert(index) }
                    Task {
                        await refreshOverlay()
                        refreshPreview()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .overlay(alignment: .top) {
            Text(hint)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Deck.display.opacity(0.8)))
                .padding(.top, 6)
        }
    }

    private var hint: String {
        switch method {
        case .auto:
            if noSubject { return "被写体が見つかりません。なぞる・形で切れます" }
            return (subjects?.all.count ?? 0) > 1 ? "タップで使う人・物を選べます" : "写っている人・物を切り抜きます"
        case .lasso: return "指で囲んだところを切り抜きます"
        case .shape: return "指で引いた大きさに切り抜きます"
        case .whole: return "画像をそのまま使います"
        }
    }

    private func drawGesture(scale: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .local)
            .onChanged { value in
                let point = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                switch method {
                case .lasso:
                    if dragStart == nil {
                        dragStart = point
                        lasso = [CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)]
                    }
                    lasso.append(point)
                case .shape:
                    let start = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
                    dragStart = start
                    shapeRect = CGRect(x: min(start.x, point.x), y: min(start.y, point.y),
                                       width: abs(point.x - start.x), height: abs(point.y - start.y))
                default:
                    break
                }
            }
            .onEnded { _ in
                dragStart = nil
                refreshPreview()
            }
    }

    /// なぞった線・形の線（画像の中の座標）
    private func currentPath() -> CGPath? {
        switch method {
        case .lasso:
            guard lasso.count > 2 else { return nil }
            let path = CGMutablePath()
            path.addLines(between: lasso)
            if dragStart == nil { path.closeSubpath() }
            return path
        case .shape:
            guard let rect = shapeRect, rect.width > 8, rect.height > 8 else { return nil }
            return shape.path(in: rect)
        default:
            return nil
        }
    }

    // MARK: 操作パネル

    private var controls: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(Method.allCases, id: \.self) { item in
                    Button {
                        method = item
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: item.systemImage).font(.subheadline.weight(.semibold))
                            Text(item.title).font(.caption2.weight(.semibold))
                        }
                    }
                    .buttonStyle(MakerKeyStyle(lit: method == item, height: 48))
                    .disabled(item == .auto && noSubject)
                }
            }
            if method == .shape {
                HStack(spacing: 8) {
                    ForEach(StickerShape.allCases, id: \.self) { item in
                        Button {
                            shape = item
                        } label: {
                            Image(systemName: item.systemImage).font(.subheadline.weight(.semibold))
                        }
                        .buttonStyle(MakerKeyStyle(lit: shape == item, height: 36))
                        .accessibilityLabel(item.title)
                    }
                }
            }
            HStack(spacing: 8) {
                Text("ふち")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Deck.print)
                    .frame(width: 40, alignment: .leading)
                ForEach(StickerEdge.allCases, id: \.self) { item in
                    Button(item.title) { edge = item }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(MakerKeyStyle(lit: edge == item, height: 32))
                }
            }
            HStack(spacing: 10) {
                // できあがりの見本
                Group {
                    if let preview {
                        Image(uiImage: preview).resizable().scaledToFit().padding(6)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Deck.display))
                HStack(spacing: 2) {
                    Text(":").foregroundStyle(Deck.print)
                    TextField("name", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Text(":").foregroundStyle(Deck.print)
                }
                .font(.subheadline.monospaced())
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Deck.key))
            }
            Button("シール帳に入れる") {
                if let preview { StickerBook.shared.add(preview, name: name) }
                dismiss()
            }
            .font(.subheadline.weight(.bold))
            .buttonStyle(MakerKeyStyle(lit: true, height: 50))
            .disabled(preview == nil)
        }
    }

    // MARK: 作る

    /// 自動のときの、選んだ被写体だけを明るく見せる重ね絵
    private func refreshOverlay() async {
        guard let subjects else { subjectOverlay = nil; return }
        let chosen = picked
        subjectOverlay = await Task.detached(priority: .userInitiated) { () -> UIImage? in
            guard !chosen.isEmpty,
                  let buffer = try? subjects.observation.generateMaskedImage(ofInstances: chosen, from: subjects.handler,
                                                                            croppedToInstancesExtent: false),
                  let cg = CIContext().createCGImage(CIImage(cvPixelBuffer: buffer),
                                                     from: CIImage(cvPixelBuffer: buffer).extent) else { return nil }
            return UIImage(cgImage: cg)
        }.value
    }

    /// 今の設定でシールを作って見本に出す（あとから始めた計算が勝つ）
    private func refreshPreview() {
        guard let image else { return }
        previewVersion += 1
        let version = previewVersion
        let method = self.method, edge = self.edge, subjects = self.subjects, picked = self.picked
        let path = currentPath()
        Task {
            let made = await Task.detached(priority: .userInitiated) { () -> UIImage? in
                let piece: CIImage?
                switch method {
                case .auto:
                    if picked.isEmpty {
                        piece = nil
                    } else {
                        piece = try? subjects?.cut(picked)
                    }
                case .lasso, .shape:
                    piece = path.flatMap { StickerMaker.cut(image, along: $0) }
                case .whole:
                    piece = image.cgImage.map { CIImage(cgImage: $0) }
                }
                return piece.flatMap { StickerMaker.finish($0, edge: edge) }
            }.value
            if version == previewVersion { preview = made }
        }
    }

    /// 透明の部分を持てる画像か
    private static func hasTransparency(_ image: UIImage) -> Bool {
        guard let info = image.cgImage?.alphaInfo else { return false }
        let opaque: [CGImageAlphaInfo] = [.none, .noneSkipLast, .noneSkipFirst]
        return !opaque.contains(info)
    }

    private static func fit(_ size: CGSize, in area: CGSize) -> CGSize {
        let ratio = min(area.width / max(size.width, 1), area.height / max(size.height, 1))
        return CGSize(width: size.width * ratio, height: size.height * ratio)
    }

    private static func defaultRect(for size: CGSize) -> CGRect {
        let side = min(size.width, size.height) * 0.7
        return CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side)
    }
}

/// カメラのキーと同じ、押すと沈む四角いキー（lit は選択中・決定でオレンジ）
private struct MakerKeyStyle: ButtonStyle {
    let lit: Bool
    var height: CGFloat = 44
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .foregroundStyle(lit ? Color.white : Deck.ink)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(lit ? Deck.orange : Deck.key)
                .shadow(color: .black.opacity(pressed ? 0 : 0.22), radius: 0, x: 0, y: pressed ? 0 : 2))
            .offset(y: pressed ? 2 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.snappy(duration: 0.08), value: pressed)
    }
}

// MARK: - シールで反応する

/// 写真への反応に使うシールを、自分のシール帳から選ぶ（Discord の絵文字の一覧のように、名前で探せる）
struct StickerPickerSheet: View {
    let onPick: (StickerItem) -> Void
    @ObservedObject private var book = StickerBook.shared
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var shown: [StickerItem] {
        let key = search.trimmingCharacters(in: .whitespaces).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        guard !key.isEmpty else { return book.items }
        return book.items.filter { $0.name.contains(key) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if book.items.isEmpty {
                    Text("シール帳にシールがありません。写真を開いて「シール」で作れます。")
                        .font(.footnote)
                        .foregroundStyle(Deck.print)
                        .padding(24)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 10)], spacing: 12) {
                        ForEach(shown) { item in
                            Button {
                                onPick(item)
                                dismiss()
                            } label: {
                                VStack(spacing: 3) {
                                    Group {
                                        if let image = book.image(item) {
                                            Image(uiImage: image).resizable().scaledToFit()
                                        } else {
                                            Color.clear
                                        }
                                    }
                                    .frame(height: 60)
                                    Text(":\(item.name):")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(Deck.print)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .background(Deck.body.ignoresSafeArea())
            .searchable(text: $search, prompt: ":名前: で探す")
            .navigationTitle("シールで反応")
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


// MARK: - 配合

/// 2 まいのシールから子どもを つくる（親 1 の形に親 2 の柄、色はちょっと変わる）
private struct BreedSheet: View {
    @ObservedObject private var book = StickerBook.shared
    @Environment(\.dismiss) private var dismiss
    @State private var parents: [StickerItem] = []
    @State private var child: UIImage?
    @State private var childName = ""
    @State private var working = false

    var body: some View {
        NavigationStack {
            ZStack {
                Cute.background
                ScrollView {
                    VStack(spacing: 16) {
                        HStack(spacing: 14) {
                            parentSlot(0)
                            Text("×").font(Cute.font(24, relativeTo: .title)).foregroundStyle(Cute.pink)
                            parentSlot(1)
                            Text("＝").font(Cute.font(24, relativeTo: .title)).foregroundStyle(Cute.pink)
                            ZStack {
                                RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white)
                                if let child {
                                    StickerFace(image: child).padding(8)
                                } else if working {
                                    ProgressView()
                                } else {
                                    Text("？").font(Cute.font(26, relativeTo: .title)).foregroundStyle(Cute.pink.opacity(0.5))
                                }
                            }
                            .frame(width: 84, height: 84)
                        }
                        if child != nil {
                            HStack(spacing: 4) {
                                Text(":").foregroundStyle(Cute.ink.opacity(0.5))
                                TextField("name", text: $childName)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                Text(":").foregroundStyle(Cute.ink.opacity(0.5))
                            }
                            .font(.subheadline.monospaced())
                            .padding(.horizontal, 12)
                            .frame(height: 40)
                            .background(Capsule().fill(.white))
                            HStack(spacing: 10) {
                                Button("もういちど") { Task { await makeChild() } }
                                    .buttonStyle(CuteButtonStyle())
                                Button("シールいれに いれる") {
                                    if let child { book.add(child, name: childName) }
                                    dismiss()
                                }
                                .buttonStyle(CuteButtonStyle(tint: .white, shadow: Cute.pinkShadow))
                                .background(Capsule().fill(Cute.pink).offset(y: -0.5))
                            }
                        }
                        Text(parents.count < 2 ? "親にする シールを 2 まい えらんでね（1 まいめの形に、2 まいめの柄がまざるよ）" : "")
                            .font(Cute.font(12, relativeTo: .footnote))
                            .foregroundStyle(Cute.ink)
                            .multilineTextAlignment(.center)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
                            ForEach(book.items) { item in
                                let chosen = parents.contains(item)
                                Button {
                                    pick(item)
                                } label: {
                                    Group {
                                        if let image = book.image(item) { StickerFace(image: image).padding(6) } else { Color.clear }
                                    }
                                    .frame(width: 64, height: 64)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(.white.opacity(chosen ? 1 : 0.6)))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(Cute.pink, lineWidth: chosen ? 3 : 0))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .navigationTitle("はいごう")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("とじる") { dismiss() }.tint(Cute.pink)
                }
            }
        }
    }

    private func parentSlot(_ index: Int) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.white.opacity(0.8))
            if parents.indices.contains(index), let image = book.image(parents[index]) {
                StickerFace(image: image).padding(8)
            } else {
                Text(index == 0 ? "かたち" : "がら")
                    .font(Cute.font(11, relativeTo: .caption))
                    .foregroundStyle(Cute.ink.opacity(0.5))
            }
        }
        .frame(width: 64, height: 64)
    }

    private func pick(_ item: StickerItem) {
        if let index = parents.firstIndex(of: item) {
            parents.remove(at: index)
        } else {
            if parents.count == 2 { parents.removeFirst() }
            parents.append(item)
        }
        child = nil
        if parents.count == 2 { Task { await makeChild() } }
    }

    private func makeChild() async {
        guard parents.count == 2, let a = book.image(parents[0]), let b = book.image(parents[1]) else { return }
        working = true
        child = await StickerBreeder.breed(a, b)
        childName = StickerBreeder.childName(parents[0].name, parents[1].name)
        working = false
    }
}
