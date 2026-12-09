import PhotosUI
import SwiftUI

/// シールにする写真（シートを開くのに使う）
struct StickerSource: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// シール帳：自分専用（アルバムの写真とは別）。作る（1 枚ずつ・まとめて・貼り付け）、名前で探す、友だちにあげる、名前を変える、消す
struct StickerBookView: View {
    @ObservedObject var store: AlbumStore
    @ObservedObject private var book = StickerBook.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pickingOne = false
    @State private var pickingMany = false
    @State private var oneItem: PhotosPickerItem?
    @State private var manyItems: [PhotosPickerItem] = []
    @State private var making: StickerSource?
    @State private var chosen: StickerItem?
    @State private var giving: StickerItem?
    @State private var friends: [AlbumStore.StickerFriend] = []
    @State private var renaming: StickerItem?
    @State private var nameField = ""
    @State private var search = ""
    @State private var batch: (done: Int, total: Int)?
    @State private var toast: String?

    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 12)]

    private var shown: [StickerItem] {
        let key = search.trimmingCharacters(in: .whitespaces).lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ":"))
        guard !key.isEmpty else { return book.items }
        return book.items.filter { $0.name.contains(key) || ($0.from?.lowercased().contains(key) ?? false) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("あなた専用のシール帳です（iCloud に保存）。＋ から写真で作れます。シールを押すと、友だちにコピーをあげられます。")
                        .font(.footnote)
                        .foregroundStyle(Deck.print)
                    page
                }
                .padding(16)
            }
            .background(Deck.body.ignoresSafeArea())
            .searchable(text: $search, prompt: ":名前: で探す")
            .refreshable { await refresh() }
            .overlay(alignment: .bottom) { toastView }
            .navigationTitle("シール帳 \(book.items.count)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            pickingOne = true
                        } label: {
                            Label("写真から作る", systemImage: "scissors")
                        }
                        Button {
                            pickingMany = true
                        } label: {
                            Label("まとめて作る（自動で切り抜き）", systemImage: "square.stack.3d.up")
                        }
                        Button {
                            paste()
                        } label: {
                            Label("コピーした画像から作る", systemImage: "doc.on.clipboard")
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("シールを作る")
                    .disabled(batch != nil)
                }
            }
            .photosPicker(isPresented: $pickingOne, selection: $oneItem, matching: .images)
            .photosPicker(isPresented: $pickingMany, selection: $manyItems, maxSelectionCount: 20, matching: .images)
            .task { await refresh() }
            .onDisappear { book.markAllSeen() }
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
            .confirmationDialog(chosen.map { ":\($0.name):" } ?? "", isPresented: present($chosen),
                                titleVisibility: .visible, presenting: chosen) { item in
                Button("友だちにあげる") { chooseFriend(for: item) }
                Button("名前を変える") {
                    nameField = item.name
                    renaming = item
                }
                Button("シール帳から消す", role: .destructive) { book.remove(item) }
            } message: { item in
                if let from = item.from { Text("\(from)からもらったシール") }
            }
            .confirmationDialog("だれにあげますか？", isPresented: present($giving), titleVisibility: .visible,
                                presenting: giving) { item in
                ForEach(friends) { friend in
                    Button(friend.name) { give(item, to: friend) }
                }
            } message: { _ in
                Text(friends.isEmpty ? "共有アルバムに友だちがいると、あげられます。" : "コピーをあげます（自分の分も残ります）。")
            }
            .alert("名前", isPresented: present($renaming)) {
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
        }
    }

    // MARK: 台紙

    @ViewBuilder
    private var page: some View {
        if book.items.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "seal")
                    .font(.largeTitle)
                    .foregroundStyle(Deck.print.opacity(0.6))
                Text("まだシールがありません")
                    .font(.headline)
                    .foregroundStyle(Deck.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
            .background(sheetBackground)
        } else {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(shown) { item in
                    Button {
                        chosen = item
                    } label: {
                        cell(item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(sheetBackground)
        }
    }

    private var sheetBackground: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Deck.key)
            .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2)
    }

    private func cell(_ item: StickerItem) -> some View {
        VStack(spacing: 4) {
            Group {
                if let image = book.image(item) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Color.clear
                }
            }
            .frame(height: 84)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) {
                // もらったばかりのシールのランプ
                if item.isNew {
                    Circle().fill(Deck.orange).frame(width: 5, height: 5)
                }
            }
            Text(":\(item.name):")
                .font(.caption2.weight(.semibold).monospaced())
                .foregroundStyle(Deck.ink)
                .lineLimit(1)
                .truncationMode(.middle)
            if let from = item.from {
                Text("\(from)から")
                    .font(.caption2)
                    .foregroundStyle(Deck.print)
                    .lineLimit(1)
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private var toastView: some View {
        if let message = batch.map({ "シールを作っています \($0.done)/\($0.total)" }) ?? toast {
            Text(message)
                .font(.footnote.weight(.semibold).monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Capsule().fill(Deck.display))
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    // MARK: 動き

    private func refresh() async {
        await book.sync()
        await store.receiveStickers()
    }

    /// 選んだ写真を 1 枚ずつ自動で切り抜いて、どんどんシール帳に入れる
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
            show(missed == 0 ? "\(made) 枚のシールを作りました"
                 : "\(made) 枚作りました（\(missed) 枚は切り抜けませんでした）")
        }
    }

    /// 写真アプリで被写体を長押しして「コピー」した画像などから作る
    private func paste() {
        if let image = UIPasteboard.general.image {
            making = StickerSource(image: image)
        } else {
            show("コピーした画像がありません")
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
            show(done ? "\(friend.name)に :\(item.name): をあげました" : (store.status ?? "送れませんでした"))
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
