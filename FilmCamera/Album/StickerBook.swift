import CoreImage
import SwiftUI
import UIKit
import Vision

/// シール帳の 1 枚
struct StickerItem: Codable, Identifiable, Hashable {
    let id: String
    let createdAt: Date
    /// 友だちからもらったシールなら、くれた人の名前
    var from: String?
    /// もらったばかりで、まだシール帳で見ていない
    var isNew = false
}

/// シール帳：自分で作ったシールと、友だちにもらったシール（端末の中に PNG で取っておく）。
/// 「あげる」は共有アルバムに相手あての AlbumSticker レコードを置き、相手が受け取ってコピーを自分のシール帳に入れる
@MainActor
final class StickerBook: ObservableObject {
    static let shared = StickerBook()

    @Published private(set) var items: [StickerItem] = []
    private var images: [String: UIImage] = [:]
    private let folder: URL
    private static let importedKey = "stickerImportedRecords"

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        folder = base.appendingPathComponent("Stickers", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let saved = try? JSONDecoder().decode([StickerItem].self, from: data) {
            items = saved
        }
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }

    /// まだ見ていない、もらったシールの数（シール帳のキーのランプに使う）
    var unseen: Int { items.filter(\.isNew).count }

    func fileURL(_ item: StickerItem) -> URL { folder.appendingPathComponent(item.id + ".png") }

    func image(_ item: StickerItem) -> UIImage? {
        if let image = images[item.id] { return image }
        guard let image = UIImage(contentsOfFile: fileURL(item).path) else { return nil }
        images[item.id] = image
        return image
    }

    /// シールを入れる（いちばん前に）
    @discardableResult
    func add(_ image: UIImage, from: String? = nil, isNew: Bool = false) -> StickerItem? {
        let item = StickerItem(id: UUID().uuidString, createdAt: Date(), from: from, isNew: isNew)
        guard let data = image.pngData(), (try? data.write(to: fileURL(item))) != nil else { return nil }
        images[item.id] = image
        items.insert(item, at: 0)
        save()
        return item
    }

    func remove(_ item: StickerItem) {
        try? FileManager.default.removeItem(at: fileURL(item))
        images[item.id] = nil
        items.removeAll { $0.id == item.id }
        save()
    }

    func markAllSeen() {
        guard items.contains(where: \.isNew) else { return }
        for index in items.indices { items[index].isNew = false }
        save()
    }

    // MARK: もらったシール

    func hasReceived(_ recordName: String) -> Bool {
        (UserDefaults.standard.stringArray(forKey: Self.importedKey) ?? []).contains(recordName)
    }

    func receive(_ image: UIImage, from: String, record recordName: String) {
        var done = UserDefaults.standard.stringArray(forKey: Self.importedKey) ?? []
        guard !done.contains(recordName) else { return }
        guard add(image, from: from, isNew: true) != nil else { return }
        done.append(recordName)
        UserDefaults.standard.set(Array(done.suffix(500)), forKey: Self.importedKey)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: indexURL, options: .atomic) }
    }
}

/// 写真から、写っている人や物を切り抜いて、白いふちのダイカットシールにする（iOS 17 の被写体の切り抜き）
enum StickerMaker {
    enum Failure: LocalizedError {
        case noSubject
        var errorDescription: String? { "写っている人や物を見つけられませんでした" }
    }

    nonisolated static func make(from image: UIImage) async throws -> UIImage {
        try await Task.detached(priority: .userInitiated) {
            try cutout(image)
        }.value
    }

    nonisolated private static func cutout(_ source: UIImage) throws -> UIImage {
        // 向きを直しながら、処理しやすい大きさに縮める
        let upright = upright(source, maxPixel: 1400)
        guard let cgImage = upright.cgImage else { throw Failure.noSubject }
        let request = VNGenerateForegroundInstanceMaskRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up)
        try handler.perform([request])
        guard let result = request.results?.first, !result.allInstances.isEmpty else { throw Failure.noSubject }
        let buffer = try result.generateMaskedImage(ofInstances: result.allInstances, from: handler,
                                                    croppedToInstancesExtent: true)
        let subject = CIImage(cvPixelBuffer: buffer)
        let extent = subject.extent
        guard extent.width > 8, extent.height > 8 else { throw Failure.noSubject }

        // 白いふち：被写体の形を白で塗り、丸く太らせて下に敷く
        let edge = max(extent.width, extent.height) * 0.035
        let zero = CIVector(x: 0, y: 0, z: 0, w: 0)
        let white = subject.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": zero, "inputGVector": zero, "inputBVector": zero,
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 1, y: 1, z: 1, w: 0),
        ])
        let border = white
            .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: edge])
            .cropped(to: extent.insetBy(dx: -edge * 1.5, dy: -edge * 1.5))
        let sticker = subject.composited(over: border)
        let context = CIContext()
        guard let output = context.createCGImage(sticker, from: sticker.extent) else { throw Failure.noSubject }
        let made = UIImage(cgImage: output)
        return upright(made, maxPixel: 800)
    }

    /// 向きを上にそろえ、長い辺を maxPixel 以下に（透明はそのまま）
    nonisolated private static func upright(_ image: UIImage, maxPixel: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        let ratio = min(1, maxPixel / max(longest, 1))
        let size = CGSize(width: (image.size.width * ratio).rounded(), height: (image.size.height * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
