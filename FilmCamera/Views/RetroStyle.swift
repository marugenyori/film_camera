import SwiftUI

/// 平成初期の携帯ゲーム機・ゲームの雰囲気（持ち主の希望）。
/// 文字はドットのフォント（DotGothic16、SIL OFL。`Fonts/` に同梱し、ライセンスは `Fonts/DotGothic16-OFL.txt`）、
/// 色はゲームボーイの液晶の 4 色の緑と、RPG のメッセージウィンドウ（黒地に白い二重のふち）
enum Retro {
    static let fontName = "DotGothic16-Regular"

    /// ゲームボーイの液晶の 4 色（明るい順）
    static let lcd0 = Color(red: 0.608, green: 0.737, blue: 0.059)
    static let lcd1 = Color(red: 0.545, green: 0.675, blue: 0.059)
    static let lcd2 = Color(red: 0.188, green: 0.384, blue: 0.188)
    static let lcd3 = Color(red: 0.059, green: 0.220, blue: 0.059)

    /// RPG のメッセージウィンドウの地の色
    static let window = Color(red: 0.04, green: 0.04, blue: 0.10)
}

extension Font {
    /// ドットの文字。文字の大きさの設定（アクセシビリティ）に合わせて大きくなる
    static func retro(_ style: Font.TextStyle) -> Font {
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline: size = 17
        case .body: size = 17
        case .callout: size = 16
        case .subheadline: size = 15
        case .footnote: size = 13
        case .caption: size = 12
        case .caption2: size = 11
        @unknown default: size = 17
        }
        return .custom(Retro.fontName, size: size, relativeTo: style)
    }

    static func retro(size: CGFloat) -> Font { .custom(Retro.fontName, size: size) }
}

/// RPG のメッセージウィンドウのような囲み（黒地に白い二重のふち、角は少し丸い）
struct RetroWindow: ViewModifier {
    var fill: Color = Retro.window
    var corner: CGFloat = 10

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: corner, style: .continuous).fill(fill))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(.white, lineWidth: 2.5).padding(3))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).stroke(Color(white: 0.55), lineWidth: 1))
    }
}

extension View {
    func retroWindow(fill: Color = Retro.window, corner: CGFloat = 10) -> some View {
        modifier(RetroWindow(fill: fill, corner: corner))
    }
}

/// 点滅する「▶」のカーソル（RPG で選んでいるものの印）
struct RetroCursor: View {
    var color: Color = .white
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.45)) { timeline in
            let on = Int(timeline.date.timeIntervalSinceReferenceDate / 0.45) % 2 == 0
            Text("▶").font(.retro(.caption)).foregroundStyle(color).opacity(on ? 1 : 0.15)
        }
    }
}
