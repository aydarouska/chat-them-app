// =====================================================================
// Edge Function: push — إرسال الإشعارات عن طريق Firebase Cloud Messaging (FCM v1)
// بتتنادى من الداتابيز بس (pg_net) ومعاها سر مشترك x-push-secret.
//
// ملحوظة تشفير: الإشعار مافيهوش نص الرسالة لأن السيرفر نفسه مايعرفش يقراها
// (تشفير طرف لطرف). بيظهر "رسالة جديدة من فلان" بس، زي Signal بالظبط.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5";

// عميل بصلاحيات كاملة (service role) علشان يقرا توكنات الأعضاء
const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

// وصف نوع الرسالة بالعربي (بدل المحتوى المشفر)
const kindLabel: Record<string, string> = {
  text: "رسالة جديدة",
  image: "📷 صورة",
  voice: "🎤 رسالة صوتية",
  file: "📎 ملف",
  geo_locked: "📍 رسالة مقفولة بمكان",
  time_capsule: "⏳ كبسولة زمنية",
  shared_note: "✍️ ورقة مشتركة",
};

Deno.serve(async (req) => {
  // الأمان: محدش يقدر ينادي الدالة غير الداتابيز اللي معاها السر
  if (req.headers.get("x-push-secret") !== Deno.env.get("PUSH_SECRET")) {
    return new Response("forbidden", { status: 403 });
  }

  const body = await req.json();
  try {
    if (body.type === "message") await handleMessage(body.message_id);
    if (body.type === "reminder") await handleReminder(body.reminder_id);
    return new Response("ok");
  } catch (e) {
    console.error(e);
    return new Response("error", { status: 500 });
  }
});

async function handleMessage(messageId: string) {
  const { data: msg } = await admin
    .from("chat_messages")
    .select("id, conversation_id, sender_id, kind")
    .eq("id", messageId)
    .single();
  if (!msg) return;

  const [{ data: sender }, { data: conv }, { data: members }] = await Promise.all([
    admin.from("chat_profiles").select("display_name").eq("id", msg.sender_id).single(),
    admin.from("chat_conversations").select("kind, title").eq("id", msg.conversation_id).single(),
    admin
      .from("chat_conversation_members")
      .select("user_id, muted_until, chat_profiles(fcm_token)")
      .eq("conversation_id", msg.conversation_id)
      .neq("user_id", msg.sender_id),
  ]);

  const now = Date.now();
  // في الجروب العنوان = اسم الجروب، وفي الفردي = اسم اللي بعت
  const title = conv?.kind === "group" ? `${conv.title}` : (sender?.display_name ?? "Chat Them");
  const text = conv?.kind === "group"
    ? `${sender?.display_name ?? ""}: ${kindLabel[msg.kind] ?? "رسالة جديدة"}`
    : (kindLabel[msg.kind] ?? "رسالة جديدة");

  // نشيل اللي كاتم المحادثة لسه (muted_until في المستقبل) واللي مالوش توكن
  // deno-lint-ignore no-explicit-any
  const tokens: string[] = (members ?? []).flatMap((m: any) => {
    const token = m.chat_profiles?.fcm_token as string | undefined;
    const muted = m.muted_until && new Date(m.muted_until).getTime() > now;
    return token && !muted ? [token] : [];
  });

  await Promise.all(tokens.map((t) =>
    sendFcm(t, title, text, { conversation_id: msg.conversation_id, message_id: msg.id })
  ));
}

async function handleReminder(reminderId: string) {
  const { data: r } = await admin
    .from("chat_reminders")
    .select("id, user_id, conversation_id, message_id, chat_profiles(fcm_token)")
    .eq("id", reminderId)
    .single();
  // deno-lint-ignore no-explicit-any
  const token = (r as any)?.chat_profiles?.fcm_token;
  if (!r || !token) return;
  await sendFcm(token, "⏰ ارد بعدين", "فيه رسالة كنت عايز ترد عليها", {
    conversation_id: r.conversation_id,
    message_id: r.message_id,
    reminder_id: r.id,
  });
}

// ---------------------------------------------------------------------
// FCM v1: لازم توكن OAuth من حساب الخدمة (Service Account)
// بنعمل JWT موقّع بالمفتاح الخاص ونبدله بتوكن من جوجل، ونحفظه ساعة إلا 5 دقايق
// ---------------------------------------------------------------------
let cachedToken: { value: string; expires: number } | null = null;

async function googleAccessToken(sa: { client_email: string; private_key: string }) {
  if (cachedToken && cachedToken.expires > Date.now()) return cachedToken.value;

  const key = await importPKCS8(sa.private_key, "RS256");
  const jwt = await new SignJWT({ scope: "https://www.googleapis.com/auth/firebase.messaging" })
    .setProtectedHeader({ alg: "RS256", typ: "JWT" })
    .setIssuer(sa.client_email)
    .setAudience("https://oauth2.googleapis.com/token")
    .setIssuedAt()
    .setExpirationTime("1h")
    .sign(key);

  const res = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: jwt,
    }),
  });
  const data = await res.json();
  // 55 دقيقة = 55 * 60 * 1000 ملي ثانية (أقل من الساعة بشوية للأمان)
  cachedToken = { value: data.access_token, expires: Date.now() + 55 * 60 * 1000 };
  return cachedToken.value;
}

async function sendFcm(token: string, title: string, body: string, data: Record<string, string>) {
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!raw) return; // Firebase مش متظبط لسه => مفيش إشعارات
  const sa = JSON.parse(raw);
  const accessToken = await googleAccessToken(sa);

  const res = await fetch(
    `https://fcm.googleapis.com/v1/projects/${sa.project_id}/messages:send`,
    {
      method: "POST",
      headers: { Authorization: `Bearer ${accessToken}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        message: {
          token,
          notification: { title, body },
          data,
          android: { priority: "high", notification: { channel_id: "messages" } },
          apns: { payload: { aps: { sound: "default" } } },
        },
      }),
    },
  );

  // التوكن مات (المستخدم مسح التطبيق) => نمسحه من البروفايل
  if (res.status === 404 || res.status === 400) {
    await admin.from("chat_profiles").update({ fcm_token: null }).eq("fcm_token", token);
  }
}
