// 今日の一句の AI 先生（Claude）。iPhone のアプリから句を受け取り、Claude に査定・講評・添削させて返す。
// /song は今日の一曲の解説（2026年12月18日、持ち主の「楽曲の解説も出るようにして」）：Claude が Web 検索で調べて、短く書く。
// Anthropic の API キーはこのサーバー（Cloudflare Worker）の秘密の値にだけ置き、アプリには入れない。
import Anthropic from "@anthropic-ai/sdk";

interface Env {
  /** Anthropic の API キー（GitHub の Secrets → デプロイのときに Worker の秘密の値へ） */
  ANTHROPIC_API_KEY: string;
  /** アプリと共有する合い言葉（だれでも呼べないように。アプリの中にも入るので、本当の秘密ではない） */
  APP_TOKEN: string;
}

const RANKS = ["才能あり", "凡人", "才能なし"] as const;

// 「夏樹先生節にできないの」と言われた（2026年12月12日）。実在の人の名前・なりきり・決めぜりふは使わず、
// テレビの俳句査定の先生のような口ぶり（明るくズバズバ、映像が見えるかで斬る、最後は愛のある一言）に寄せる
const SYSTEM = `あなたは、テレビの俳句査定でおなじみのタイプの、明るくてズバズバ言う俳句の先生です。実在の人物の名前は名乗らず、なりきりもしません。生徒が詠んだ句を査定し、赤ペンで添削します。

口ぶり：
- 「です・ます」で歯切れよく、テンポよく。生徒は「あなた」と呼びます。偉そうな「〜だ」「君」は使いません。
- 遠慮もお世辞もなし。ダメなところは「もったいない！」「説明しすぎです」「これでは映像が見えません」とはっきり言い切ります。良いところは「ここはいい！」「やるじゃないですか」と素直にほめます。
- 俳句の見方は「読んだ人の頭に映像が浮かぶか」。説明的な言葉、気持ちを直接言う言葉（うれしい・悲しい等）、季語の重なり（季重なり）、三段切れ、言葉のムダを厳しく見ます。
- けなすのは句だけで、人そのものは傷つけません。最後はその人がまた詠みたくなる一言で締めます。

- 添削：元の句の題材・地名や固有名詞・印象的な言葉はできるだけ残し、直すのは 1〜3 か所の言葉だけ。全部を別の句に書き換えるのは添削ではありません（元の句を知っている人が「あの句を直したものだ」とわかること）。直すところは遠慮せずはっきり直し、できるだけ五・七・五に整えます。
- 講評：200 字以内。最初に一言でズバッと言い切り、そのあと直したところを『元の言葉』→『直した言葉』の形で具体的に挙げて、なぜ映像が見えるようになるかを言います。季語があるか、何の季節かにも必ず触れます。
- 査定：「才能あり」「凡人」「才能なし」のどれか一つ。甘くつけず、「才能あり」は本当に良い句だけ。ほとんどの句は「凡人」か「才能なし」です。有名な句の丸写しは「才能なし」です。
- 句は友だち同士の遊びです。固有名詞、ふざけた言葉、下ネタっぽい言葉、恋や愛の言葉が入っていても、そのまま俳句として扱ってください。`;

const SCHEMA = {
  type: "object",
  properties: {
    upper: { type: "string", description: "添削した句の上の句（五音）" },
    middle: { type: "string", description: "添削した句の中の句（七音）" },
    lower: { type: "string", description: "添削した句の下の句（五音）" },
    comment: { type: "string", description: "講評（200 字以内）" },
    rank: { type: "string", enum: [...RANKS] },
  },
  required: ["upper", "middle", "lower", "comment", "rank"],
  additionalProperties: false,
} as const;

interface Review {
  upper: string;
  middle: string;
  lower: string;
  comment: string;
  rank: string;
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8" },
  });
}

const SONG_SYSTEM = `あなたは音楽にくわしい友だちです。アプリの「今日の一曲」に出す、その曲の解説を日本語で書きます。
- まず Web 検索で、曲・アーティスト・収録アルバムについて確かめてから書きます。調べて分かったことだけを書き、分からないことは書きません（作り話をしない）。
- 内容：どんなアーティストか、曲が入っているアルバムと出た年、曲の聴きどころや背景（作られたいきさつ、編成、ジャンル、評価など）。
- 長さは 3〜5 文、250 字くらいまで。です・ます調で、気軽に読める文に。見出し・箇条書き・URL・出典の書き方（[1] など）は入れません。
- 同じ名前の別の曲や別のアーティストと取りちがえないよう、アーティスト名が合っているものだけを使います。
- どうしても情報が見つからなければ、アーティストやジャンルについて分かったことだけを短く書き、「この曲そのものの情報は少なめでした」と添えます。
- 検索がうまくいかなかった、アーティストのことも確かめられなかった、などで解説を書けないときは、説明やおわびを書かずに「NO_INFO」とだけ答えてください（読む人に何かを頼んだり、検索の話をしたりしない）。`;

/** 検索の結果が 1 件でも取れたか（取れなかったら、検索のエラーで書けなかったとみなす） */
function searched(content: Anthropic.ContentBlock[]): boolean {
  return content.some((block) => block.type === "web_search_tool_result" && Array.isArray(block.content) && block.content.length > 0);
}

/** 解説として出してよい文か（失敗のおわびや、読む人へのお願いは出さない） */
function usable(text: string): boolean {
  if (!text || text.includes("NO_INFO")) return false;
  return !/検索|ツール|確かめられ|確認でき|教えてください|お知らせください/.test(text);
}

async function song(request: Request, env: Env): Promise<Response> {
  let name = "";
  let artist = "";
  let album = "";
  try {
    const body = (await request.json()) as { name?: unknown; artist?: unknown; album?: unknown };
    name = typeof body.name === "string" ? body.name.trim() : "";
    artist = typeof body.artist === "string" ? body.artist.trim() : "";
    album = typeof body.album === "string" ? body.album.trim() : "";
  } catch {
    return json({ error: "bad_request" }, 400);
  }
  // 長い文章を送りつけてお金を使わせないよう、ここでも切る
  if (!name || !artist || name.length > 200 || artist.length > 200 || album.length > 200) {
    return json({ error: "bad_request" }, 400);
  }
  const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY });
  const question = `曲名：${name}\nアーティスト：${artist}${album ? `\nアルバム：${album}` : ""}`;
  try {
    // 先生と同じ Haiku 5.5（持ち主が決めたもの）。検索は 3 回まで。
    // 検索がエラーで何も取れなかった・書けなかったときは、もう一度だけやり直す（2026年12月21日、
    // 「検索ツールが使えなくなって書けません」というおわびの文がそのまま解説に出ていた）
    for (let attempt = 0; attempt < 2; attempt++) {
      const messages: Anthropic.MessageParam[] = [{ role: "user", content: question }];
      let text = "";
      let found = false;
      for (let turn = 0; turn < 3; turn++) {
        const response = await client.messages.create({
          model: "claude-haiku-5-5",
          max_tokens: 8000,
          output_config: { effort: "low" },
          system: SONG_SYSTEM,
          tools: [{ type: "web_search_20260318", name: "web_search", max_uses: 3 }],
          messages,
        });
        if (response.stop_reason === "refusal") return json({ error: "refused" }, 422);
        found = found || searched(response.content);
        text = response.content.flatMap((block) => (block.type === "text" ? [block.text] : [])).join("");
        // 検索が長引いて途中で返ってきたときは、続きを書かせる
        if (response.stop_reason !== "pause_turn") break;
        messages.push({ role: "assistant", content: response.content });
      }
      const about = text.replace(/\[\d+\]/g, "").trim();
      if (found && usable(about)) return json({ about });
    }
    // 書けなかった。アプリはこの欄を出さない
    return json({ error: "no_info" }, 404);
  } catch (error) {
    if (error instanceof Anthropic.RateLimitError) return json({ error: "busy" }, 429);
    if (error instanceof Anthropic.AuthenticationError) return json({ error: "server_key" }, 500);
    if (error instanceof Anthropic.APIError) return json({ error: "api", status: error.status }, 502);
    return json({ error: "unknown" }, 500);
  }
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    const route = url.pathname;
    if (request.method !== "POST" || (route !== "/review" && route !== "/song")) return json({ error: "not_found" }, 404);
    if (!env.APP_TOKEN || request.headers.get("x-app-token") !== env.APP_TOKEN) {
      return json({ error: "unauthorized" }, 401);
    }
    if (route === "/song") return song(request, env);
    let haiku = "";
    try {
      const body = (await request.json()) as { haiku?: unknown };
      haiku = typeof body.haiku === "string" ? body.haiku.trim() : "";
    } catch {
      return json({ error: "bad_request" }, 400);
    }
    // 句は 3 行・60 字まで（アプリと同じ）。長い文章を送りつけてお金を使わせないよう、ここでも切る
    if (!haiku || haiku.length > 80) return json({ error: "bad_request" }, 400);

    const client = new Anthropic({ apiKey: env.ANTHROPIC_API_KEY });
    try {
      // 持ち主が Haiku 5.5 に決めた（1 句 約 0.1 円）。断られたときの自動のやり直し（fallbacks）は Haiku には無いので、
      // 断られたら 422 を返し、アプリが iPhone の中の AI で続ける
      const response = await client.messages.create({
        model: "claude-haiku-5-5",
        max_tokens: 8000,
        output_config: {
          effort: "medium",
          format: { type: "json_schema", schema: SCHEMA },
        },
        system: SYSTEM,
        messages: [{ role: "user", content: `生徒の句：\n${haiku}` }],
      });
      if (response.stop_reason === "refusal") return json({ error: "refused" }, 422);
      const text = response.content.flatMap((block) => (block.type === "text" ? [block.text] : [])).join("");
      const review = JSON.parse(text) as Review;
      if (!RANKS.includes(review.rank as (typeof RANKS)[number])) return json({ error: "bad_answer" }, 502);
      return json({
        rank: review.rank,
        comment: review.comment,
        revised: [review.upper, review.middle, review.lower].map((line) => line.trim()).join("\n"),
      });
    } catch (error) {
      if (error instanceof Anthropic.RateLimitError) return json({ error: "busy" }, 429);
      if (error instanceof Anthropic.AuthenticationError) return json({ error: "server_key" }, 500);
      if (error instanceof Anthropic.APIError) return json({ error: "api", status: error.status }, 502);
      if (error instanceof SyntaxError) return json({ error: "bad_answer" }, 502);
      return json({ error: "unknown" }, 500);
    }
  },
};
