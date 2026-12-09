import AudioToolbox
import SwiftUI
import UIKit

/// 起動したときの画面（平成初期の携帯ゲーム機の電源を入れたときのように）。
/// 黄緑の液晶に、ドットのロゴが上からカクカク下りてきて、まんなかで止まると「ピコーン」と鳴る。
/// iOS の起動画面（Info.plist の UILaunchScreen）も同じ黄緑（LaunchBackground）なので、つなぎ目が見えない。
/// 音はマナーモードでは鳴らない（システムサウンドで鳴らす）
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
                    Retro.lcd0.ignoresSafeArea()
                    VStack(spacing: 14) {
                        Text("FILM CAMERA")
                            .font(.retro(size: 34))
                            .tracking(2)
                            .foregroundStyle(Retro.lcd3)
                        Text("ふぃるむ かめら")
                            .font(.retro(size: 15))
                            .foregroundStyle(Retro.lcd2)
                            .opacity(landed ? 1 : 0)
                    }
                    .offset(y: -geo.size.height * 0.55 * (1 - steps))
                    VStack {
                        Spacer()
                        Text("© 2026 marugenyori")
                            .font(.retro(size: 12))
                            .foregroundStyle(Retro.lcd2)
                            .opacity(landed ? 1 : 0)
                            .padding(.bottom, 54)
                    }
                    LCDGrid().ignoresSafeArea().allowsHitTesting(false)
                }
            }
            .onChange(of: landed) { _, now in
                if now && !chimed {
                    chimed = true
                    BootChime.play()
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

/// 液晶のドットのすき間のような、うすい格子
private struct LCDGrid: View {
    var body: some View {
        Canvas { context, size in
            let step: CGFloat = 3
            var path = Path()
            var x: CGFloat = 0
            while x < size.width {
                path.addRect(CGRect(x: x, y: 0, width: 0.5, height: size.height))
                x += step
            }
            var y: CGFloat = 0
            while y < size.height {
                path.addRect(CGRect(x: 0, y: y, width: size.width, height: 0.5))
                y += step
            }
            context.fill(path, with: .color(Retro.lcd3.opacity(0.06)))
        }
    }
}

/// 「ピコーン」：短い高い音のあと、さらに高い音がのびる（矩形波を少しやわらげた音）。
/// 小さな WAV を作ってシステムサウンドで鳴らすので、マナーモードのときは鳴らない
enum BootChime {
    private static var soundID: SystemSoundID = 0

    static func play() {
        if soundID == 0 {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("boot-chime.wav")
            guard (try? makeWAV().write(to: url)) != nil else { return }
            AudioServicesCreateSystemSoundID(url as CFURL, &soundID)
        }
        AudioServicesPlaySystemSound(soundID)
    }

    private static func makeWAV() -> Data {
        let rate = 44_100.0
        var samples: [Int16] = []
        // （音の高さ, 長さ, 消えていく速さ）
        for (frequency, length, decay) in [(988.0, 0.075, 6.0), (1976.0, 0.6, 5.5)] {
            let count = Int(rate * length)
            for i in 0..<count {
                let t = Double(i) / rate
                let phase = (t * frequency).truncatingRemainder(dividingBy: 1)
                // 矩形波に、角を少し丸めるための正弦波を混ぜる
                let square: Double = phase < 0.5 ? 1 : -1
                let value = square * 0.55 + sin(2 * .pi * phase) * 0.45
                let attack = min(1, t / 0.004)
                let envelope = attack * exp(-decay * t)
                samples.append(Int16(max(-1, min(1, value * envelope * 0.35)) * 32767))
            }
        }
        var data = Data()
        func append<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        let byteCount = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + byteCount).littleEndian)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16).littleEndian)
        append(UInt16(1).littleEndian); append(UInt16(1).littleEndian)
        append(UInt32(rate).littleEndian); append(UInt32(rate * 2).littleEndian)
        append(UInt16(2).littleEndian); append(UInt16(16).littleEndian)
        data.append(contentsOf: Array("data".utf8)); append(byteCount.littleEndian)
        for sample in samples { append(sample.littleEndian) }
        return data
    }
}
