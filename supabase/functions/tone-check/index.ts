// =====================================================================
// Edge Function: tone-check — "فحص النبرة قبل الإرسال"
// الموبايل بيبعت نص الرسالة قبل ما يشفرها، والدالة بتسأل Claude:
// هل الرسالة دي ممكن تتفهم إنها عصبية أو جارحة؟ ولو آه، اقترح صياغة أهدى.
//
// خصوصية: الميزة اختيارية (المستخدم بيشغلها من الإعدادات)،
// والنص مابيتخزنش في أي مكان — بيتبعت للـ AI ويرجع.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

// الهيدرز دي علشان الطلب يشتغل من أي مكان (CORS)
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

// شكل الرد اللي بنرجعه للموبايل
type ToneResult = {
  verdict: "ok" | "harsh";
  reason: string;
  suggestion: string | null;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });

  try {
    // 1) نتأكد إن اللي بيكلم الدالة مستخدم مسجل (مش أي حد من بره)
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } } },
    );
    const { data: { user } } = await supabase.auth.getUser();
    if (!user) return json({ error: "unauthorized" }, 401);

    const { text } = await req.json();
    // رسايل قصيرة جدًا مالهاش لازمة نفحصها، والطويلة جدًا بنقصها علشان التكلفة
    if (typeof text !== "string" || text.trim().length < 4) {
      return json({ verdict: "ok", reason: "", suggestion: null } satisfies ToneResult);
    }
    const clipped = text.slice(0, 1500);

    const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
    if (!apiKey) return json({ verdict: "ok", reason: "tone check not configured", suggestion: null });

    // 2) نسأل Claude ونطلب منه يرد JSON بس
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
      // لو الـ AI مش متاح، مانوقفش المستخدم — نعديها كأنها تمام
      return json({ verdict: "ok", reason: "", suggestion: null } satisfies ToneResult);
    }

    const body = await res.json();
    const raw: string = body?.content?.[0]?.text ?? "{}";
    // أحيانًا الموديل بيحط الـ JSON جوه ``` — بناخد من أول { لآخر }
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
