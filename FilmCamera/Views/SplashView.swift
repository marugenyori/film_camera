import SwiftUI
import UIKit

/// 起動したときの画面（平成初期の携帯ゲーム機の電源を入れたときのように）。
/// バックライトの液晶（アプリの中の「画面」と同じ色）に、光るドットのロゴが上からカクカク下りてきて、止まると軽い手応え（振動）。音は鳴らさない（持ち主の希望）。
/// iOS の起動画面（Info.plist の UILaunchScreen）も同じ色（LaunchBackground）なので、つなぎ目が見えない。
struct SplashView: View {
    /// 終わったら呼ばれる
    var onFinish: () -> Void

    @State private var start = Date()
    @State private var chimed = false
    @State private var finished = false

    /// ロゴが下りてくる時間・止まってから終わるまで
    private static let drop = 1.25
    private static let duration = 2.05

    var body: some View {
        TimelineView(.animation) { timeline in
            let t = timeline.date.timeIntervalSince(start)
            // なめらかではなく、1 段ずつカクカク下りる
            let progress = min(1, max(0, t / Self.drop))
            let steps = (progress * 24).rounded(.down) / 24
            let landed = t >= Self.drop
            GeometryReader { geo in
                ZStack {
                    Retro.lcd.ignoresSafeArea()
                    VStack(spacing: 14) {
                        Text("FILM CAMERA")
                            .font(.retro(size: 34))
                            .tracking(2)
                            .lcdGlow()
                        Text("ふぃるむ かめら")
                            .font(.retro(size: 15))
                            .foregroundStyle(Retro.lcdText.opacity(0.55))
                            .opacity(landed ? 1 : 0)
                    }
                    .offset(y: -geo.size.height * 0.55 * (1 - steps))
                    VStack {
                        Spacer()
                        Text("© 2026 marugenyori")
                            .font(.retro(size: 12))
                            .foregroundStyle(Retro.lcdText.opacity(0.4))
                            .opacity(landed ? 1 : 0)
                            .padding(.bottom, 54)
                    }
                    LCDDots().ignoresSafeArea()
                    // ガラスの反射
                    LinearGradient(colors: [.white.opacity(0.06), .clear], startPoint: .topLeading, endPoint: .center)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
            .onChange(of: landed) { _, now in
                if now && !chimed {
                    chimed = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
                }
            }
            .onChange(of: t >= Self.duration) { _, reached in
                if reached && !finished {
                    finished = true
                    onFinish()
                }
            }
        }
        .onAppear { start = Date() }
    }
}
