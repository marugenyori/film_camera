import Foundation

// このファイルは AA のテンプレート（持ち主の「AAのテンプレートたくさんおいておいて」「2chで有名なやつをたくさんね」、2026年12月28日）。
// 2 行以上のものは `AAText` のます目（半角 1・全角 2、ギリシャ・キリル・記号は 2、´ などラテン 1 は 1）でそろうように組んである。
// 2ch の元の AA は MS P ゴシック（字ごとに幅が違う）向けなので、そのままでは iPhone でずれる。ここではます目に合わせて組み直した

struct AATemplate: Hashable {
    /// 名前（1 行のものは空）
    let name: String
    let text: String
}

enum AATemplates {
    struct Category: Hashable {
        let title: String
        let items: [AATemplate]
    }

    static let categories: [Category] = [
        Category(title: "2ch の AA", items: [
            AATemplate(name: "モナー（オマエモナー）", text: "　 ∧＿∧　　 ／￣￣￣￣￣￣\n　（ ´∀｀）＜　オマエモナー\n　（　　　 ）　＼＿＿＿＿＿＿\n　｜ ｜　｜\n　（＿＿）＿）"),
            AATemplate(name: "ギコ猫（ゴルァ）", text: "　 ∧ ∧　　 ／￣￣￣￣\n　（ ﾟДﾟ）＜　ゴルァ！\n　 /　 |　　 ＼＿＿＿＿\n～（＿＿ﾉ"),
            AATemplate(name: "しぃ", text: "　 ∧ ∧\n　（*ﾟーﾟ）\n　 /　 |\n～（＿＿ﾉ"),
            AATemplate(name: "モララー（ｲｲ!!）", text: "　 ∧＿∧\n　（ ・∀・）　ｲｲ!!\n　（　　　 ）\n　｜ ｜　｜\n　（＿＿）＿）"),
            AATemplate(name: "ショボーン", text: "　 ∧＿∧\n（´・ω・｀）　ｼｮﾎﾞｰﾝ"),
            AATemplate(name: "ブーン", text: "⊂二二二（　＾ω＾）二⊃\n　　　　 ｜　　　/　　ﾌﾞｰﾝ\n　　　　（　 ヽノ\n　　　　 ﾉ>ノ\n　 三　 レﾚ"),
            AATemplate(name: "やる夫", text: "　　＿＿＿＿＿\n　／　　　　　＼\n／ ─　　　 ─ ＼\n｜（●）　（●）｜\n｜　（__人__）　｜\n＼　 ｀ ⌒´　 ／"),
            AATemplate(name: "クマー", text: "　∩＿＿＿＿＿∩\n　｜ノ　　　　ヽ｜\n　/ 　●　　● 　|\n｜　　（_●_）　ミ\n彡､　　|∪|　　､＼\n　　　　ヽノ　 クマー！"),
            AATemplate(name: "ぬるぽ → ｶﾞｯ", text: "　 ∧＿∧\n　（ ・∀・）　 ∧ ∧ ＜ ぬるぽ\n　（　⊃ ⌒＊（ ﾟДﾟ）\n　 ｕ― ｕ 　 ｶﾞｯ"),
            AATemplate(name: "ポカーン", text: "　 ∧＿∧\n　（ ﾟдﾟ）　ﾎﾟｶｰﾝ\n　 /　　|\n　（＿＿ﾉ"),
            AATemplate(name: "ウマー", text: "　 ∧＿∧\n　（ ﾟдﾟ）　ｳﾏｰ\n　 ｃ　　ｃ"),
            AATemplate(name: "おにぎり（ワッショイ）", text: "　　 ／＼\n　 ／ ﾟ∀ﾟ＼\n　 ￣￣￣￣　ﾜｯｼｮｲ!!"),
            AATemplate(name: "ぃょぅ", text: "　 ∧∧\n　（=ﾟωﾟ）ﾉ　ぃょぅ"),
            AATemplate(name: "orz", text: "　 ○\n＿|￣|"),
            AATemplate(name: "1さん（流石だよな）", text: "　∧＿∧　 ∧＿∧\n（ ´_ゝ`）（´<_` ）\n　流石だよな俺ら"),
            AATemplate(name: "キター", text: "　　　　 ∧＿∧\nｷﾀ━━━━（ ﾟ∀ﾟ ）━━━━!!"),
            AATemplate(name: "ワッショイ", text: "　∧∧　　∧∧　　∧∧\n（ ﾟ∀ﾟ）（ ﾟ∀ﾟ）（ ﾟ∀ﾟ）\n ﾜｯｼｮｲ!!　ﾜｯｼｮｲ!!　ﾜｯｼｮｲ!!"),
        ]),
        Category(title: "2ch の顔文字", items: [
            AATemplate(name: "", text: "(´・ω・`)"),
            AATemplate(name: "", text: "(´・ω・`)ｼｮﾎﾞｰﾝ"),
            AATemplate(name: "", text: "( ´∀｀)"),
            AATemplate(name: "", text: "( ´∀｀)＜ｵﾏｴﾓﾅｰ"),
            AATemplate(name: "", text: "(・∀・)ｲｲ!!"),
            AATemplate(name: "", text: "(・∀・)ｶｴﾚ!!"),
            AATemplate(name: "", text: "(ﾟДﾟ)ｺﾞﾙｧ"),
            AATemplate(name: "", text: "(ﾟДﾟ)ﾊｧ?"),
            AATemplate(name: "", text: "( ﾟдﾟ)ﾎﾟｶｰﾝ"),
            AATemplate(name: "", text: "(ﾟдﾟ)ｳﾏｰ"),
            AATemplate(name: "", text: "(*ﾟーﾟ)"),
            AATemplate(name: "", text: "(=ﾟωﾟ)ﾉ ぃょぅ"),
            AATemplate(name: "", text: "( ´_ゝ`)ﾌｰﾝ"),
            AATemplate(name: "", text: "(´<_｀ )流石だな"),
            AATemplate(name: "", text: "( ´,_ゝ`)ﾌﾟｯ"),
            AATemplate(name: "", text: "(ﾟ∀ﾟ)ｱﾋｬ"),
            AATemplate(name: "", text: "( ﾟ∀ﾟ)ｱﾊﾊ八八ﾉヽﾉヽﾉヽ"),
            AATemplate(name: "", text: "(・3・)ｱﾙｪｰ"),
            AATemplate(name: "", text: "( ´ー｀)y-~~"),
            AATemplate(name: "", text: "(´；ω；`)ﾌﾞﾜｯ"),
            AATemplate(name: "", text: "(ﾉ∀`)ｱﾁｬｰ"),
            AATemplate(name: "", text: "(・∀・)ﾆﾔﾆﾔ"),
            AATemplate(name: "", text: "Σ(ﾟДﾟ)"),
            AATemplate(name: "", text: "(;ﾟДﾟ)"),
            AATemplate(name: "", text: "(つд⊂)ｺﾞｼｺﾞｼ"),
            AATemplate(name: "", text: "(*´∀`*)"),
            AATemplate(name: "", text: "ヽ(´ー`)ノ"),
            AATemplate(name: "", text: "(｀・ω・´)ｼｬｷｰﾝ"),
            AATemplate(name: "", text: "(´-ω-`)"),
            AATemplate(name: "", text: "┐(´д`)┌ﾔﾚﾔﾚ"),
            AATemplate(name: "", text: "(￣ー￣)ﾆﾔﾘ"),
            AATemplate(name: "", text: "( ˘ω˘ )ｽﾔｧ"),
            AATemplate(name: "", text: "(っ´ω`c)"),
            AATemplate(name: "", text: "＼(^o^)／ｵﾜﾀ"),
            AATemplate(name: "", text: "m9(^Д^)ﾌﾟｷﾞｬｰ"),
            AATemplate(name: "", text: "ｷﾀ━━━━(ﾟ∀ﾟ)━━━━!!"),
            AATemplate(name: "", text: "ｷﾀ━━━(・∀・)━━━!!"),
            AATemplate(name: "", text: "ｷﾀ━━━━━━(ﾟ∀ﾟ)━━━━━━ !!!!!"),
            AATemplate(name: "", text: "ﾓｳﾀﾞﾒﾎﾟ…"),
            AATemplate(name: "", text: "ぬるぽ"),
            AATemplate(name: "", text: "ｶﾞｯ"),
            AATemplate(name: "", text: "orz"),
            AATemplate(name: "", text: "_|￣|○"),
            AATemplate(name: "", text: "(((( ；ﾟДﾟ)))ｶﾞｸｶﾞｸﾌﾞﾙﾌﾞﾙ"),
            AATemplate(name: "", text: "ｴｴｪｪｪ(ﾟДﾟ;)ｪｪｪ!!"),
            AATemplate(name: "", text: "( ´∀｀)σ)∀`)ﾌﾟﾆﾌﾟﾆ"),
            AATemplate(name: "", text: "⊂二二二（ ＾ω＾）二⊃ﾌﾞｰﾝ"),
            AATemplate(name: "", text: "( ^ω^)ｵｯｵｯ"),
        ]),
        Category(title: "ニコニコ", items: [
            AATemplate(name: "", text: "ｗｗｗｗｗｗｗ"),
            AATemplate(name: "", text: "ｗｗｗｗｗｗｗｗｗｗｗｗｗｗ"),
            AATemplate(name: "", text: "大草原不可避"),
            AATemplate(name: "", text: "88888888"),
            AATemplate(name: "", text: "うぽつ"),
            AATemplate(name: "", text: "わこつ"),
            AATemplate(name: "", text: "神回"),
            AATemplate(name: "", text: "ここすき"),
            AATemplate(name: "", text: "職人乙"),
            AATemplate(name: "", text: "おつ"),
            AATemplate(name: "", text: "初見"),
            AATemplate(name: "", text: "いい写真だ"),
            AATemplate(name: "", text: "なんだこれｗ"),
            AATemplate(name: "", text: "てぇてぇ"),
            AATemplate(name: "", text: "えぇ…"),
            AATemplate(name: "", text: "腹筋崩壊"),
            AATemplate(name: "", text: "わかる"),
            AATemplate(name: "", text: "知ってた"),
            AATemplate(name: "", text: "鳥肌"),
            AATemplate(name: "", text: "ｷﾀｰ!!"),
            AATemplate(name: "", text: "＼ｷﾀｰ／"),
            AATemplate(name: "", text: "（震え声）"),
            AATemplate(name: "", text: "※個人の感想です"),
            AATemplate(name: "", text: "弾幕職人"),
            AATemplate(name: "", text: "画面が見えない"),
            AATemplate(name: "", text: "ｱｯｰ"),
            AATemplate(name: "", text: "ﾌﾞﾌｫｯ"),
            AATemplate(name: "", text: "( ﾟ∀ﾟ)o彡ﾟ"),
            AATemplate(name: "", text: "∩( ・ω・)∩"),
        ]),
        Category(title: "ニコニコの AA", items: [
            AATemplate(name: "大草原", text: "ｗｗｗｗｗｗｗｗｗ\nｗｗｗｗｗｗｗｗｗｗｗ\nｗｗｗｗｗｗｗｗｗ"),
            AATemplate(name: "拍手", text: "８８８８８８８８８\n８８８８８８８８８"),
            AATemplate(name: "突然の死", text: "＿人人人人人人＿\n＞　突然の死　＜\n￣Y^Y^Y^Y^Y^Y ￣"),
            AATemplate(name: "神回", text: "＿人人人人＿\n＞　神回　＜\n￣Y^Y^Y^Y ￣"),
            AATemplate(name: "優勝", text: "＿人人人人＿\n＞　優勝　＜\n￣Y^Y^Y^Y ￣"),
            AATemplate(name: "尊い", text: "＿人人人人＿\n＞　尊い　＜\n￣Y^Y^Y^Y ￣"),
            AATemplate(name: "最高", text: "＿人人人人＿\n＞　最高　＜\n￣Y^Y^Y^Y ￣"),
            AATemplate(name: "おめでとう", text: "┏━━━━━━━┓\n┃　おめでとう　┃\n┗━━━━━━━┛"),
            AATemplate(name: "ありがとう", text: "┏━━━━━━━┓\n┃　ありがとう　┃\n┗━━━━━━━┛"),
            AATemplate(name: "さすが", text: "┏━━━━━┓\n┃　さすが　┃\n┗━━━━━┛"),
        ]),
        Category(title: "うごき", items: [
            AATemplate(name: "", text: "(ﾉ`Д´)ﾉ彡┻━┻"),
            AATemplate(name: "", text: "┬─┬ノ( º _ ºノ)"),
            AATemplate(name: "", text: "ε≡≡ﾍ( ´∀`)ﾉ"),
            AATemplate(name: "", text: "ヽ(・∀・)ﾉ"),
            AATemplate(name: "", text: "♪┏(・o･)┛♪┗ ( ･o･) ┓♪"),
            AATemplate(name: "", text: "(ﾉ･ω･)ﾉ⌒●"),
            AATemplate(name: "", text: "(*ﾉωﾉ)"),
            AATemplate(name: "", text: "( ・∀・)つ〃∩ ﾍｪｰﾍｪｰ"),
            AATemplate(name: "", text: "ｶﾞﾀｯ(ﾟдﾟ)ｶﾞﾀｯ"),
            AATemplate(name: "", text: "(・∀・)ﾉｼ ﾏﾀﾈ"),
            AATemplate(name: "", text: "(｀・ω・´)ゞ"),
            AATemplate(name: "", text: "ﾍ(ﾟ∀ﾟﾍ)ｱﾋｬ"),
            AATemplate(name: "", text: "三( ﾟ∀ﾟ)ﾆｹﾞﾛ"),
            AATemplate(name: "", text: "(*´ω｀*)ﾉ♡"),
            AATemplate(name: "", text: "♪～(´ε｀ )"),
        ]),
        Category(title: "どうぶつ・きごう", items: [
            AATemplate(name: "ねこ", text: "　∧＿∧\n（＝・ω・＝）"),
            AATemplate(name: "いぬ", text: "　∩＿∩\n（ ・ω・）"),
            AATemplate(name: "うさぎ", text: " (\\_/)\n ( ・_・)\n / >♥"),
            AATemplate(name: "ねこ（洋）", text: " /\\_/\\\n( o.o )\n > ^ <"),
            AATemplate(name: "ハート", text: "　♥♥　♥♥\n♥♥♥♥♥♥♥\n　♥♥♥♥♥\n　　♥♥♥\n　　　♥"),
            AATemplate(name: "カメラ", text: "　＿[■]＿＿\n｜（◎）　｜\n｜＿＿＿＿｜"),
            AATemplate(name: "", text: "ʕ・ᴥ・ʔ"),
            AATemplate(name: "", text: "U・ｪ・U"),
            AATemplate(name: "", text: "(=^・ω・^=)"),
            AATemplate(name: "", text: "><(((('>"),
            AATemplate(name: "", text: "( ・(ｴ)・)"),
            AATemplate(name: "", text: "(´(oo)`)"),
            AATemplate(name: "", text: "☆彡"),
            AATemplate(name: "", text: "Ｖ(ﾟ∀ﾟ)Ｖ"),
        ]),
    ]

    /// 写真の画面のワンタップのコメント（押すとすぐ流れる）
    static let commentQuick: [String] = [
        "ｗｗｗｗｗ", "8888888", "ｷﾀ━━━━(ﾟ∀ﾟ)━━━━!!", "いいね！", "かわいい", "神回", "ここすき", "草",
        "うぽつ", "てぇてぇ", "わかる", "えぇ…", "(´・ω・`)", "( ﾟ∀ﾟ)o彡ﾟ", "(・∀・)ｲｲ!!",
    ]

    /// トレイにすぐ出す、よく使いそうなもの
    static let quick: [String] = [
        "ｷﾀ━━━━(ﾟ∀ﾟ)━━━━!!", "ｗｗｗｗｗｗｗ", "88888888", "(´・ω・`)", "( ﾟ∀ﾟ)o彡ﾟ", "うぽつ", "神回"
    ]
}
