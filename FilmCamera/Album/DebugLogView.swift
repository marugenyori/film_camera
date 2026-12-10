import SwiftUI

/// デバッグの記録を見る・送る（アルバムの「…」→「デバッグの記録」）。
/// 不具合があったとき、この記録を LINE などで送ってもらうと、何が起きたか調べられる
struct DebugLogView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var fileURL: URL?

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    Text(text.isEmpty ? "まだ記録がありません" : text)
                        .font(.caption2.monospaced())
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                    Color.clear.frame(height: 1).id("end")
                }
                .onAppear { proxy.scrollTo("end", anchor: .bottom) }
            }
            .navigationTitle("デバッグの記録")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる") { dismiss() }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    if let fileURL {
                        ShareLink(item: fileURL) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("記録を送る")
                    }
                    Menu {
                        Button(role: .destructive) {
                            DebugLog.clear()
                            DebugLog.add("記録を消した")
                            load()
                        } label: {
                            Label("記録を消す", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .onAppear(perform: load)
    }

    /// 端末の情報を先頭に付けて、送れるファイルにも書き出す
    private func load() {
        let all = DebugLog.header + "\n" + DebugLog.read()
        // 画面には新しい方の 2000 行まで
        let lines = all.split(separator: "\n", omittingEmptySubsequences: false)
        text = lines.suffix(2000).joined(separator: "\n")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("filmcamera-debug.txt")
        if (try? all.write(to: url, atomically: true, encoding: .utf8)) != nil { fileURL = url }
    }
}
