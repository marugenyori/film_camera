import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// 辛口の AI 先生が、今日の一句を査定して添削する。
/// iPhone の中の AI（Apple Intelligence の Foundation Models、iOS 26 以降の対応機種）を使うので、
/// 句はネットに送らず、お金もかからない。実在の人の名前やなりきりは使わない（「辛口の AI 先生」）
enum HaikuTeacher {
    /// 使えないときの理由（使えるなら nil）
    static var unavailableReason: String? {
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
        case unavailable(String)
        case refused
        case unreadable

        var errorDescription: String? {
            switch self {
            case .unavailable(let reason): return reason
            case .refused: return "先生が答えられない句でした（iPhone の AI の安全装置に止められました）。言葉を変えてもう一度どうぞ"
            case .unreadable: return "先生の答えをうまく読み取れませんでした。もう一度どうぞ"
            }
        }
    }

    /// 句を査定する
    static func review(_ haiku: String) async throws -> AlbumStore.HaikuReview {
        if let reason = unavailableReason { throw Failure.unavailable(reason) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            // 「控えめすぎる」と言われたので（2026年12月12日）、テレビの辛口査定のように はっきり言わせ、大胆に直させる
            let instructions = """
            あなたは、毒舌で辛口、でも生徒への愛がある俳句の先生です。生徒が詠んだ句を査定し、赤ペンで添削します。
            遠慮やお世辞はいりません。ダメなところは「ここがダメ」とはっきり、ズバッと言い切ってください。
            査定は「才能あり」「凡人」「才能なし」のどれか一つ。甘くつけず、「才能あり」は本当に良い句だけにしてください。
            講評は 200 字以内。最初に一言で切り捨てるか褒め、そのあと直したところを「『元の言葉』→『直した言葉』」の形で具体的に挙げ、なぜ良くなるかを言ってください。季語があるか、何の季節かにも必ず触れてください。
            添削した句は、元の句の気持ちを残しつつ、言葉を大胆に入れ替えて見違えるほど良くし、五・七・五の 3 行にしてください。元の句とほとんど同じではいけません。
            下品な言葉や、人そのものを傷つける言い方はしないでください（けなすのは句だけ）。
            """
            do {
                let session = LanguageModelSession(instructions: instructions)
                let response = try await session.respond(to: "生徒の句：\n\(haiku)", generating: TeacherAnswer.self)
                let answer = response.content
                return AlbumStore.HaikuReview(rank: answer.rank, comment: answer.comment, revised: answer.revised)
            } catch let error as LanguageModelSession.GenerationError {
                DebugLog.add("AI 先生：1 回目が止められた \(error)")
                guard case .guardrailViolation = error else { throw error }
            }
            // 「恋」「愛してる」などで安全装置（ガードレール）が慎重すぎて止まることがある（2026年12月12日）。
            // 文章で答える形なら、入力を言い換える用の ゆるい設定（permissiveContentTransformations）が使えるので、決まった書式で答えさせて読み取る。
            // それでも止まるときは、指示の「毒舌」「傷つける」などの強い言葉が引っかかっている場合があるので、おだやかな指示でもう一度
            let gentle = """
            あなたは俳句の先生です。生徒の句を読んで、査定と講評と添削をします。
            査定は「才能あり」「凡人」「才能なし」のどれか一つで、甘くつけないでください。
            講評は 200 字以内で、直したところを「『元の言葉』→『直した言葉』」の形で具体的に挙げ、季語にも触れてください。
            添削した句は、言葉を大胆に入れ替えて良くし、五・七・五の 3 行にしてください。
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

    #if canImport(FoundationModels)
    /// ゆるい安全設定で、決まった書式の文章として答えさせる（読み取れなければ nil）
    @available(iOS 26.0, *)
    private static func plain(_ haiku: String, instructions: String) async throws -> AlbumStore.HaikuReview? {
        let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
        let session = LanguageModelSession(model: model, instructions: instructions + """

        答えは、次の書式だけで書いてください。
        査定：（才能あり・凡人・才能なしのどれか）
        講評：（200 字以内）
        添削：
        （五）
        （七）
        （五）
        """)
        let text = try await session.respond(to: "生徒の句：\n\(haiku)").content
        if let review = parse(text) { return review }
        DebugLog.add("AI 先生：書式が読めなかった \(text.prefix(200))")
        return nil
    }
    #endif

    /// 「査定：…／講評：…／添削：（3 行）」の文章から読み取る
    static func parse(_ text: String) -> AlbumStore.HaikuReview? {
        var rank = "", comment = "", revised: [String] = []
        var inRevised = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if let value = value(of: line, key: "査定") {
                rank = value; inRevised = false
            } else if let value = value(of: line, key: "講評") {
                comment = value; inRevised = false
            } else if let value = value(of: line, key: "添削") {
                inRevised = true
                if !value.isEmpty { revised.append(value) }
            } else if inRevised {
                revised.append(line)
            } else if !comment.isEmpty {
                comment += line
            }
        }
        for candidate in ["才能なし", "才能あり", "凡人"] where rank.contains(candidate) {
            rank = candidate
            break
        }
        guard !rank.isEmpty, !comment.isEmpty else { return nil }
        return AlbumStore.HaikuReview(rank: rank, comment: comment, revised: revised.prefix(3).joined(separator: "\n"))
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
    @Guide(description: "査定。「才能あり」「凡人」「才能なし」のどれか一つ")
    var rank: String
    @Guide(description: "講評。200 字以内。一言でズバッと言い切ってから、『元の言葉』→『直した言葉』の形で直したところと理由、季語について")
    var comment: String
    @Guide(description: "大胆に直した句。元の句とほとんど同じではいけない。五・七・五の 3 行を改行で区切る")
    var revised: String
}
#endif
