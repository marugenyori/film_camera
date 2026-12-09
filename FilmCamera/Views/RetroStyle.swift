import SwiftUI

/// 平成の携帯ゲーム機の雰囲気。決まりごと：
/// - 本体はパールホワイト（つやのある白いプラスチック）。文字はふつうの書体で、すっきり読みやすく
/// - 「画面」（数字や状態を出す黒い窓）だけを、バックライトの液晶にする：ドットのすき間、うちがわの影、ガラスの反射。
///   ドットの文字（DotGothic16、SIL OFL。`Fonts/` に同梱、ライセンスは `Fonts/DotGothic16-OFL.txt`）は、この画面の中だけで使う
/// - 差し色はオレンジ 1 色（AccentColor）。液晶の文字はミントグリーンに光らせる
enum Retro {
    static let fontName = "DotGothic16-Regular"

    /// パールホワイトの本体（上が明るい）
    static let pearl = Color(red: 0.93, green: 0.93, blue: 0.935)
    static let pearlKey = Color(red: 0.985, green: 0.985, blue: 0.99)

    /// バックライトの液晶の地と、光る文字
    static let lcd = Color(red: 0.055, green: 0.082, blue: 0.075)
    static let lcdText = Color(red: 0.72, green: 0.98, blue: 0.82)
}

extension Font {
    /// 液晶の中のドットの文字
    static func retro(size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(Retro.fontName, size: size, relativeTo: style)
    }
}

/// バックライトの液晶の画面：黒っぽい緑の地、ドットのすき間、うちがわの影、左上からのガラスの反射、細いふち
struct LCDScreen: ViewModifier {
    var corner: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        content
            .background(
                ZStack {
                    shape.fill(Retro.lcd)
                    LCDDots().clipShape(shape)
                }
            )
            // うちがわの影（画面が本体より一段へこんでいるように）
            .overlay(shape.stroke(.black.opacity(0.55), lineWidth: 4).blur(radius: 3).clipShape(shape))
            // ガラスの反射
            .overlay(
                shape.fill(LinearGradient(colors: [.white.opacity(0.09), .clear], startPoint: .topLeading,
                                          endPoint: UnitPoint(x: 0.55, y: 0.45)))
                    .allowsHitTesting(false)
            )
            // 本体との境目の細いふち
            .overlay(shape.stroke(.black.opacity(0.35), lineWidth: 1))
            .shadow(color: .white.opacity(0.8), radius: 0, x: 0, y: 1)
    }
}

/// 液晶のドットのすき間（ごくうすい格子）
struct LCDDots: View {
    var step: CGFloat = 3
    var color: Color = .black.opacity(0.22)

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = 0
            while x < size.width {
                path.addRect(CGRect(x: x, y: 0, width: 0.6, height: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y < size.height {
                path.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.6))
                y += step
            }
            context.fill(path, with: .color(color))
        }
        .allowsHitTesting(false)
    }
}

extension View {
    func lcdScreen(corner: CGFloat = 14) -> some View { modifier(LCDScreen(corner: corner)) }

    /// 液晶の光る文字（ミントグリーンに、うっすらにじむ光）
    func lcdGlow(_ color: Color = Retro.lcdText) -> some View {
        foregroundStyle(color).shadow(color: color.opacity(0.55), radius: 3)
    }
}
