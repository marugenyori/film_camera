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

        var errorDescription: String? {
            switch self {
            case .unavailable(let reason): return reason
            case .refused: return "先生が答えられない句でした。言葉を変えてもう一度どうぞ"
            }
        }
    }

    /// 句を査定する
    static func review(_ haiku: String) async throws -> AlbumStore.HaikuReview {
        if let reason = unavailableReason { throw Failure.unavailable(reason) }
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = LanguageModelSession(instructions: """
            あなたは、辛口だけれど愛のある俳句の先生です。生徒が詠んだ句を査定します。
            査定は「才能あり」「凡人」「才能なし」のどれか一つです。
            講評は 120 字以内で、良いところと直すところを具体的に。季語があるか、何の季節かにも触れてください。
            添削した句は、元の句の気持ちを残して、五・七・五の 3 行にしてください。
            下品な言葉や、人を傷つける言い方はしないでください。
            """)
            do {
                let response = try await session.respond(to: "生徒の句：\n\(haiku)", generating: TeacherAnswer.self)
                let answer = response.content
                return AlbumStore.HaikuReview(rank: answer.rank, comment: answer.comment, revised: answer.revised)
            } catch let error as LanguageModelSession.GenerationError {
                if case .guardrailViolation = error { throw Failure.refused }
                throw error
            }
        }
        #endif
        throw Failure.unavailable("先生を呼ぶには iOS 26 以降が必要です")
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct TeacherAnswer {
    @Guide(description: "査定。「才能あり」「凡人」「才能なし」のどれか一つ")
    var rank: String
    @Guide(description: "講評。120 字以内。良いところと直すところ、季語について")
    var comment: String
    @Guide(description: "添削した句。五・七・五の 3 行を改行で区切る")
    var revised: String
}
#endif
