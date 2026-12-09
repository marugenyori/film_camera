import PhotosUI
import SwiftUI

/// シールにする写真（シートを開くのに使う）
struct StickerSource: Identifiable {
    let id = UUID()
    let image: UIImage
}

/// シール帳：作ったシールと、もらったシールを台紙に並べる。押すとアルバムのメンバーにあげる・消す
struct StickerBookView: View {
    @ObservedObject var store: AlbumStore
    @ObservedObject private var book = StickerBook.shared
    @Environment(\.dismiss) private var dismiss
    @State private var pickerItem: PhotosPickerItem?
    @State private var making: StickerSource?
    @State private var chosen: StickerItem?
    @State private var toast: String?

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12),
                           GridItem(.flexible(), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("写真を開いて「シール」、または右上の ＋ から作れます。シールを押すと、アルバムのメンバーにコピーをあげられます。")
                        .font(.footnote)
                        .foregroundStyle(Deck.print)
                    page
                }
                .padding(16)
            }
            .background(Deck.body.ignoresSafeArea())
            .refreshable { await store.receiveStickers() }
            .overlay(alignment: .bottom) {
                if let toast {
                    Text(toast)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(Deck.display))
                        .padding(.bottom, 16)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle("シール帳")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Deck.body, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("写真からシールを作る")
                }
            }
            .task { await store.receiveStickers() }
            .onDisappear { book.markAllSeen() }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                pickerItem = nil
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        making = StickerSource(image: image)
                    }
                }
            }
            .sheet(item: $making) { source in
                StickerMakeSheet(source: source.image)
            }
            .confirmationDialog(chosen?.from.map { "\($0)からもらったシール" } ?? "シール",
                                isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } }),
                                titleVisibility: .visible, presenting: chosen) { item in
                ForEach(store.stickerFriends, id: \.id) { friend in
                    Button("\(friend.name)にあげる") { give(item, to: friend) }
                }
                Button("シール帳から消す", role: .destructive) { book.remove(item) }
            } message: { _ in
                if store.stickerFriends.isEmpty {
                    Text("友だちと共有しているアルバムを選んでおくと、そのメンバーにあげられます。")
                } else {
                    Text("「\(store.selected?.title ?? "アルバム")」のメンバーに、コピーをあげられます。")
                }
            }
        }
    }

    /// 台紙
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
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Deck.key)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        } else {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(book.items) { item in
                    Button {
                        chosen = item
                    } label: {
                        cell(item)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Deck.key)
                .shadow(color: .black.opacity(0.18), radius: 0, x: 0, y: 2))
        }
    }

    private func cell(_ item: StickerItem) -> some View {
        VStack(spacing: 6) {
            Group {
                if let image = book.image(item) {
                    Image(uiImage: image).resizable().scaledToFit()
                } else {
                    Color.clear
                }
            }
            .frame(height: 92)
            .frame(maxWidth: .infinity)
            .overlay(alignment: .topTrailing) {
                // もらったばかりのシールのランプ
                if item.isNew {
                    Circle().fill(Deck.orange).frame(width: 5, height: 5)
                }
            }
            Text(item.from.map { "\($0)から" } ?? " ")
                .font(.caption2)
                .foregroundStyle(Deck.print)
                .lineLimit(1)
        }
        .contentShape(Rectangle())
    }

    private func give(_ item: StickerItem, to friend: (id: String, name: String)) {
        Task {
            let done = await store.give(item, to: friend.id)
            show(done ? "\(friend.name)にあげました" : (store.status ?? "送れませんでした"))
        }
    }

    private func show(_ message: String) {
        withAnimation(.snappy) { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            withAnimation(.snappy) { if toast == message { toast = nil } }
        }
    }
}

/// 写真からシールを作る：写っている人や物を切り抜き、白いふちを付けて見せる。「シール帳に入れる」で保存
struct StickerMakeSheet: View {
    let source: UIImage
    @Environment(\.dismiss) private var dismiss
    @State private var sticker: UIImage?
    @State private var failure: String?

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Group {
                if let sticker {
                    Image(uiImage: sticker)
                        .resizable()
                        .scaledToFit()
                        .padding(24)
                } else if let failure {
                    Text(failure)
                        .font(.subheadline)
                        .foregroundStyle(Deck.print)
                        .multilineTextAlignment(.center)
                } else {
                    ProgressView("切り抜いています")
                        .font(.footnote)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: 420)
            Spacer()
            HStack(spacing: 12) {
                Button("やめる") { dismiss() }
                    .buttonStyle(SheetKeyStyle(lit: false))
                Button("シール帳に入れる") {
                    if let sticker { StickerBook.shared.add(sticker) }
                    dismiss()
                }
                .buttonStyle(SheetKeyStyle(lit: true))
                .disabled(sticker == nil)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .background(Deck.body.ignoresSafeArea())
        .presentationDetents([.large])
        .task {
            do {
                sticker = try await StickerMaker.make(from: source)
            } catch {
                failure = (error as? LocalizedError)?.errorDescription ?? "シールにできませんでした"
            }
        }
    }
}

/// カメラのキーと同じ、押すと沈む四角いキー（lit はオレンジ）
private struct SheetKeyStyle: ButtonStyle {
    let lit: Bool
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(.subheadline.weight(.bold))
            .foregroundStyle(lit ? Color.white : Deck.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(lit ? Deck.orange : Deck.key)
                .shadow(color: .black.opacity(pressed ? 0 : 0.22), radius: 0, x: 0, y: pressed ? 0 : 2))
            .offset(y: pressed ? 2 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.snappy(duration: 0.08), value: pressed)
    }
}
