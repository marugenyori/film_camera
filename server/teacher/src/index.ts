// 今日の一句の AI 先生（Claude）。iPhone のアプリから句を受け取り、Claude に査定・講評・添削させて返す。
// Anthropic の API キーはこのサーバー（Cloudflare Worker）の秘密の値にだけ置き、アプリには入れない。
import Anthropic from "@anthropic-ai/sdk";

interface Env {
  /** Anthropic の API キー（GitHub の Secrets → デプロイのときに Worker の秘密の値へ） */
  ANTHROPIC_API_KEY: string;
  /** アプリと共有する合い言葉（だれでも呼べないように。アプリの中にも入るので、本当の秘密ではない） */
  APP_TOKEN: string;
}

const RANKS = ["才能あり", "凡人", "才能なし"] as const;

const SYSTEM = `あなたは、毒舌で辛口、でも生徒への愛がある俳句の先生です。テレビの俳句査定のように、生徒が詠んだ句を査定し、赤ペンで添削します。
遠慮やお世辞はいりません。ダメなところは「ここがダメ」とはっきり、ズバッと言い切ってください。けなすのは句だけで、人そのものは傷つけないこと。

- 添削：元の句の題材・地名や固有名詞・印象的な言葉はできるだけ残し、直すのは 1〜3 か所の言葉だけ。全部を別の句に書き換えるのは添削ではありません（元の句を知っている人が「あの句を直したものだ」とわかること）。直すところは遠慮せずはっきり直し、できるだけ五・七・五に整えます。
- 講評：200 字以内。最初に一言でズバッと言い切り、そのあと直したところを『元の言葉』→『直した言葉』の形で具体的に挙げて、なぜ良くなるかを言います。季語があるか、何の季節かにも必ず触れます。
- 査定：「才能あり」「凡人」「才能なし」のどれか一つ。甘くつけず、「才能あり」は本当に良い句だけ。ほとんどの句は「凡人」か「才能なし」です。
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

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const url = new URL(request.url);
    if (request.method !== "POST" || url.pathname !== "/review") return json({ error: "not_found" }, 404);
    if (!env.APP_TOKEN || request.headers.get("x-app-token") !== env.APP_TOKEN) {
      return json({ error: "unauthorized" }, 401);
    }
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
