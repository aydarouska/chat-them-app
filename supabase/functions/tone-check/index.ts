// =====================================================================
// Edge Function: tone-check — "check the tone before sending"
// The phone sends the message text before encrypting it, and the function asks Claude:
// could this message come across as angry or hurtful? If so, suggest a calmer wording.
//
// Privacy: the feature is optional (the user turns it on in the settings),
// and the text is not stored anywhere — it goes to the AI and comes back.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

// These headers let the request work from anywhere (CORS)
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

// The shape of the reply sent back to the phone
type ToneResult = {
  verdict: "ok" | "harsh";
  reason: string;
  suggestion: string | null;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  try {
    // 1) Make sure the caller is a signed-in user (not just anyone)
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } },
    );
    const { data: { user } } = await supabase.auth.getUser();
    if (!user) return json({ error: "unauthorized" }, 401);

    const { text } = await req.json();
    // Very short messages aren't worth checking, and very long ones are trimmed to limit the cost
    if (typeof text !== "string" || text.trim().length < 4) {
      return json({ verdict: "ok", reason: "", suggestion: null } satisfies ToneResult);
    }
    const clipped = text.slice(0, 1500);

    const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
    if (!apiKey) return json({ verdict: "ok", reason: "tone check not configured", suggestion: null });

    // 2) Ask Claude and request a JSON-only reply
    const res = await fetch("https://api.anthropic.com/v1/messages", {
      method: "POST",
      headers: {
        "x-api-key": apiKey,
        "anthropic-version": "2023-06-01",
        "content-type": "application/json",
      },
      body: JSON.stringify({
        model: Deno.env.get("ANTHROPIC_MODEL") ?? "claude-haiku-5-5",
        max_tokens: 300,
        system:
          "You review chat messages before they are sent. Decide if the message is likely to read as " +
          "rude, aggressive, insulting or hurtful to the recipient. Normal directness, jokes between " +
          "friends and disagreement are OK. Reply ONLY with JSON: " +
          '{"verdict":"ok"|"harsh","reason":"<short reason in the message language>",' +
          '"suggestion":"<calmer rewrite in the same language and dialect, or null>"}',
        messages: [{ role: "user", content: clipped }],
      }),
    });

    if (!res.ok) {
      // If the AI is unavailable, don't block the user — let it through as if it were fine
      return json({ verdict: "ok", reason: "", suggestion: null } satisfies ToneResult);
    }

    const body = await res.json();
    const raw: string = body?.content?.[0]?.text ?? "{}";
    // The model sometimes puts the JSON inside ``` — take from the first { to the last }
    const jsonText = raw.slice(raw.indexOf("{"), raw.lastIndexOf("}") + 1);
    const parsed = JSON.parse(jsonText) as Partial<ToneResult>;

    return json({
      verdict: parsed.verdict === "harsh" ? "harsh" : "ok",
      reason: parsed.reason ?? "",
      suggestion: parsed.suggestion ?? null,
    } satisfies ToneResult);
  } catch (_e) {
    return json({ verdict: "ok", reason: "", suggestion: null } satisfies ToneResult);
  }
});

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}
