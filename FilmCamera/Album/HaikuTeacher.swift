import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 辛口の AI 先生が、今日の一句を査定して添削する。実在の人の名前やなりきりは使わない（「辛口の AI 先生」）。
/// 中継サーバー（server/teacher、Cloudflare Workers）があれば Claude に頼む（API キーはサーバーにだけ置く）。
/// 無いとき・つながらないときは iPhone の中の AI（Apple Intelligence の Foundation Models、iOS 26 以降の対応機種）
enum HaikuTeacher {
    /// Claude の先生（中継サーバー）。GitHub の Secrets の TEACHER_URL / TEACHER_APP_TOKEN がビルドで Info.plist に入る
    static var cloud: (url: URL, token: String)? {
        let info = Bundle.main.infoDictionary ?? [:]
        // Secrets にコピーで入った前後の空白・改行は取る（サーバー側も同じように取っている）
        guard let text = (info["TeacherURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              text.hasPrefix("https://"), let url = URL(string: text),
              let token = (info["TeacherToken"] as? String)?.filter({ !$0.isWhitespace }),
              !token.isEmpty, !token.hasPrefix("$(") else { return nil }
        return (url, token)
    }

    /// 使えないときの理由（使えるなら nil）
    static var unavailableReason: String? {
        if cloud != nil { return nil }
        return onDeviceUnavailableReason
    }

    /// iPhone の中の AI（Apple Intelligence）が使えない理由
    static var onDeviceUnavailableReason: String? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return nil
            case .unavailable(.deviceNotEligible):
                return "この iPhone は Apple Intelligence に対応していないので、先生を呼べません"
            case .unavailable(.appleIntelligenceNotEnabled):
                return "「設定」→「Apple Intelligence と Siri」で Apple Intelligence をオンにすると、先生を呼べます"
            case .unavailable(.modelNotReady):
                return "先生の準備中です（AI のデータを読み込んでいます）。しばらくしてからもう一度"
            case .unavailable:
                return "いまは先生を呼べません"
            }
        }
        #endif
        return "先生を呼ぶには iOS 26 以降が必要です"
    }

    enum Failure: LocalizedError {
        case server(String)
        case unavailable(String)
        case refused
        case unreadable

        var errorDescription: String? {
            switch self {
            case .unavailable(let reason): return reason
            case .server(let reason): return reason
            case .refused: return "先生が答えられない句でした（iPhone の AI の安全装置に止められました）。言葉を変えてもう一度どうぞ"
            case .unreadable: return "先生の答えをうまく読み取れませんでした。もう一度どうぞ"
            }
        }
    }

    /// 句を査定する
    static func review(_ haiku: String) async throws -> AlbumStore.HaikuReview {
        // Claude の先生が使えれば、まずそちら（持ち主の希望。iPhone の中の AI は小さく、添削が句になっていなかった）
        if let cloud {
            do {
                return try await askClaude(haiku, url: cloud.url, token: cloud.token)
            } catch {
                DebugLog.add("AI 先生：Claude に頼めなかった \(error)")
                // iPhone の中の AI が使えれば、そちらで続ける
                guard onDeviceUnavailableReason == nil else { throw error }
            }
        }
        if let reason = onDeviceUnavailableReason { throw Failure.unavailable(reason) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            // 「控えめすぎる」と言われたので（2026年12月12日）、テレビの辛口査定のように はっきり言わせる。
            // ただし「大胆に」と言うと全部別の句に書き換えてしまい「これ添削されている？」と言われたので、元の言葉を残して一部だけ直させる
            let instructions = """
            あなたは、毒舌で辛口、でも生徒への愛がある俳句の先生です。生徒が詠んだ句を査定し、赤ペンで添削します。
            遠慮やお世辞はいりません。ダメなところは「ここがダメ」とはっきり、ズバッと言い切ってください。
            査定は「才能あり」「凡人」「才能なし」のどれか一つ。甘くつけず、「才能あり」は本当に良い句だけにしてください。ほとんどの句は「凡人」か「才能なし」です。
            講評は 200 字以内。最初に一言で切り捨てるか褒め、そのあと直したところを「『元の言葉』→『直した言葉』」の形で具体的に挙げ、なぜ良くなるかを言ってください。季語があるか、何の季節かにも必ず触れてください。
            添削した句は、元の句の題材・地名や固有名詞・印象的な言葉はできるだけ残し、直すのは 1〜3 か所の言葉だけにして、五・七・五の 3 行にしてください。全部を別の句に書き換えるのは添削ではありません（元の句を知っている人が「あの句を直したものだ」とわかること）。ただし、直すところは遠慮せずはっきり直してください。
            下品な言葉や、人そのものを傷つける言い方はしないでください（けなすのは句だけ）。
            """
            do {
                let session = LanguageModelSession(instructions: instructions)
                let response = try await session.respond(to: "生徒の句：\n\(haiku)", generating: TeacherAnswer.self)
                let answer = response.content
                let revised = clean([answer.upper, answer.middle, answer.lower].joined(separator: "\n"))
                if isHaiku(revised) {
                    return AlbumStore.HaikuReview(rank: answer.rank, comment: answer.comment, revised: revised)
                }
                DebugLog.add("AI 先生：1 回目の添削が句になっていない \(revised.replacingOccurrences(of: "\n", with: "／"))")
            } catch let error as LanguageModelSession.GenerationError {
                DebugLog.add("AI 先生：1 回目が止められた \(error)")
                guard case .guardrailViolation = error else { throw error }
            }
            // 「恋」「愛してる」などで安全装置（ガードレール）が慎重すぎて止まることがある（2026年12月12日）。
            // 文章で答える形なら、入力を言い換える用の ゆるい設定（permissiveContentTransformations）が使えるので、決まった書式で答えさせて読み取る。
            // それでも止まるときは、指示の「毒舌」「傷つける」などの強い言葉が引っかかっている場合があるので、おだやかな指示でもう一度
            let gentle = """
            あなたは俳句の先生です。生徒の句を読んで、査定と講評と添削をします。
            査定は「才能あり」「凡人」「才能なし」のどれか一つで、甘くつけないでください。ほとんどの句は「凡人」か「才能なし」です。
            講評は 200 字以内で、直したところを「『元の言葉』→『直した言葉』」の形で具体的に挙げ、季語にも触れてください。
            添削した句は、元の句の題材・地名や固有名詞・印象的な言葉はできるだけ残し、直すのは 1〜3 か所の言葉だけにして、五・七・五の 3 行にしてください。全部を別の句に書き換えるのは添削ではありません（元の句を知っている人が「あの句を直したものだ」とわかること）。
            """
            var lastError: Error = Failure.refused
            for (index, base) in [instructions, gentle].enumerated() {
                do {
                    if let review = try await plain(haiku, instructions: base) { return review }
                    lastError = Failure.unreadable
                } catch let error as LanguageModelSession.GenerationError {
                    DebugLog.add("AI 先生：\(index + 2) 回目も止められた \(error)")
                    guard case .guardrailViolation = error else { throw error }
                    lastError = Failure.refused
                }
            }
            throw lastError
        }
        #endif
        throw Failure.unavailable("先生を呼ぶには iOS 26 以降が必要です")
    }

    /// Claude の先生に頼む（中継サーバーへ句を送り、査定・講評・添削を受け取る）
    private static func askClaude(_ haiku: String, url: URL, token: String) async throws -> AlbumStore.HaikuReview {
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.setValue(token, forHTTPHeaderField: "x-app-token")
        request.httpBody = try JSONEncoder().encode(["haiku": haiku])
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        struct Answer: Decodable { let rank: String?; let comment: String?; let revised: String?; let error: String? }
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        guard status == 200, let rank = answer?.rank, let comment = answer?.comment, let revised = answer?.revised else {
            switch answer?.error {
            case "refused": throw Failure.refused
            case "busy": throw Failure.server("先生がいそがしいみたい。少ししてからもう一度どうぞ")
            default: throw Failure.server("先生のサーバーにつながりませんでした（\(status) \(answer?.error ?? "")）")
            }
        }
        return AlbumStore.HaikuReview(rank: rank, comment: comment, revised: clean(revised))
    }

    #if canImport(FoundationModels)
    /// ゆるい安全設定で、決まった書式の文章として答えさせる（読み取れなければ nil）
    @available(iOS 26.0, *)
    private static func plain(_ haiku: String, instructions: String) async throws -> AlbumStore.HaikuReview? {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions + """

        答えは、次の例と同じ 5 行の書式だけで書いてください。上の句・中の句・下の句には、添削した句の言葉そのものを書きます。

        例（生徒の句が「朝の駅／人がいっぱい／眠いなあ」のとき）
        上の句：冬の駅
        中の句：人いっぱいの
        下の句：息白し
        講評：「眠いなあ」は気持ちを言っただけで景色が見えない。『朝の駅』→『冬の駅』、『眠いなあ』→『息白し』に直して、季語「息白し」で冬の朝の寒さと人いきれが見えるようにした。
        査定：凡人
        """)
        let text = try await session.respond(to: "生徒の句：\n\(haiku)").content
        if let review = parse(text), isHaiku(review.revised) { return review }
        DebugLog.add("AI 先生：書式が読めなかった \(text.prefix(200))")
        return nil
    }
    #endif

    /// 「査定：…／講評：…／添削：（3 行）」の文章から読み取る。
    /// 小さい AI は書式をよく崩す（「査定：」を書かずにいきなり「才能あり」、「（五）」をそのまま書く、句の後ろに説明を足す）ので、ゆるく読む
    static func parse(_ text: String) -> AlbumStore.HaikuReview? {
        var rank = "", comment = "", revised: [String] = [], after: [String] = []
        var section = ""
        for raw in text.components(separatedBy: .newlines) {
            var line = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "*", with: "")
            if line.isEmpty { continue }
            if let value = value(of: line, key: "査定") {
                rank = value; section = "rank"; continue
            }
            if let value = value(of: line, key: "講評") {
                comment = value; section = "comment"; continue
            }
            if let value = value(of: line, key: "添削") {
                section = "revised"
                line = value
                if line.isEmpty { continue }
            }
            // 「添削1：」「上の句：」「（五）」「(七)」などの見出しを外す
            for key in ["添削1", "添削2", "添削3", "一行目", "二行目", "三行目", "上の句", "中の句", "下の句"] {
                if let value = value(of: line, key: key) { line = value; section = "revised" }
            }
            for mark in ["（五）", "（七）", "(五)", "(七)", "［五］", "［七］"] where line.hasPrefix(mark) {
                line = String(line.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
            }
            if line.isEmpty { continue }
            switch section {
            case "revised" where revised.count < 3:
                revised.append(line)
            case "revised":
                after.append(line)
            case "comment":
                comment += line
            case "":
                // 「査定：」なしで、いきなり査定を書いたとき
                if rank.isEmpty { rank = line; section = "rank" }
            default:
                break
            }
        }
        var found = ""
        for candidate in ["才能なし", "才能あり", "凡人"] where rank.contains(candidate) || (rank.isEmpty && text.contains(candidate)) {
            found = candidate
            break
        }
        // 句の後ろに書いた説明は、講評の続きにする
        if !after.isEmpty { comment += (comment.isEmpty ? "" : "\n") + after.joined() }
        guard !found.isEmpty, !comment.isEmpty, revised.count >= 2 else { return nil }
        return AlbumStore.HaikuReview(rank: found, comment: comment, revised: revised.joined(separator: "\n"))
    }

    /// 添削した句から「（五）」「(七)」「添削1：」などの見出しを外す（AI がよく書き写す。保存済みの古い査定にも使う）
    static func clean(_ revised: String) -> String {
        revised.components(separatedBy: .newlines).compactMap { raw -> String? in
            var line = raw.trimmingCharacters(in: .whitespaces)
            for key in ["添削1", "添削2", "添削3", "上の句", "中の句", "下の句"] {
                if let value = value(of: line, key: key) { line = value }
            }
            // AI がよく付ける かぎかっこを外す（「ひらり」→ ひらり）
            line = line.trimmingCharacters(in: CharacterSet(charactersIn: "「」『』\"“”"))
            var changed = true
            while changed {
                changed = false
                for mark in ["（五）", "（七）", "(五)", "(七)", "［五］", "［七］", "【五】", "【七】"] where line.hasPrefix(mark) {
                    line = String(line.dropFirst(mark.count)).trimmingCharacters(in: .whitespaces)
                    changed = true
                }
            }
            return line.isEmpty ? nil : line
        }
        .joined(separator: "\n")
    }

    /// 添削した句が句になっているか（3 行・それぞれ 2〜15 字・「長音」「五音」などの説明の書き写しではない）。
    /// 2026年12月12日、「ひらり／風の音／春の息」のような単語だけや、「長音／長音／短音」が返ってきた
    static func isHaiku(_ revised: String) -> Bool {
        let lines = revised.components(separatedBy: "\n").filter { !$0.isEmpty }
        let placeholders = ["長音", "短音", "五音", "七音", "上の句", "中の句", "下の句"]
        guard lines.count == 3 else { return false }
        for line in lines {
            let count = line.filter { !$0.isWhitespace }.count
            guard (2...15).contains(count), !placeholders.contains(where: line.contains) else { return false }
        }
        return lines.reduce(0) { $0 + $1.count } >= 9
    }

    private static func value(of line: String, key: String) -> String? {
        let stripped = line.replacingOccurrences(of: "*", with: "")
        for separator in ["：", ":"] where stripped.hasPrefix(key + separator) {
            return String(stripped.dropFirst(key.count + 1)).trimmingCharacters(in: .whitespaces)
        }
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct TeacherAnswer {
    // 書く順番に並べる：先に添削した句、それを説明する講評、最後に査定（講評と査定が食い違わないように）
    @Guide(description: "添削した句の上の句（五音）。元の句の言葉をできるだけ残す。例：冬の駅")
    var upper: String
    @Guide(description: "添削した句の中の句（七音）。元の句の言葉をできるだけ残す。例：人いっぱいの")
    var middle: String
    @Guide(description: "添削した句の下の句（五音）。元の句の言葉をできるだけ残す。例：息白し")
    var lower: String
    @Guide(description: "講評。200 字以内。一言でズバッと言い切ってから、『元の言葉』→『直した言葉』の形で、上の添削で直したところと理由、季語について")
    var comment: String
    @Guide(description: "査定", .anyOf(["才能あり", "凡人", "才能なし"]))
    var rank: String
}
#endif
