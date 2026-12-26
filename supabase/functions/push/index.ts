// =====================================================================
// Edge Function: push — sends notifications through Firebase Cloud Messaging (FCM v1)
// Only called by the database (pg_net), with the shared secret x-push-secret.
//
// Encryption note: the notification has no message text because the server itself cannot read it
// (end-to-end encryption). It only shows "New message from someone", just like Signal.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";
import { importPKCS8, SignJWT } from "npm:jose@5";

// Client with full access (service role) so it can read the members' tokens
const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

// Notification texts in the app's languages. kinds = a description of the message (instead of the encrypted content)
const texts = {
  en: {
    newMessage: "New message",
    kinds: {
      text: "New message",
      image: "📷 Photo",
      voice: "🎤 Voice message",
      file: "📎 File",
      geo_locked: "📍 Locked at a place",
      time_capsule: "⏳ Time capsule",
      shared_note: "✍️ Shared note",
    } as Record<string, string>,
    reminderTitle: "⏰ Reply later",
    reminderBody: "There is a message you wanted to reply to",
  },
  ar: {
    newMessage: "رسالة جديدة",
    kinds: {
      text: "رسالة جديدة",
      image: "📷 صورة",
      voice: "🎤 رسالة صوتية",
      file: "📎 ملف",
      geo_locked: "📍 رسالة مقفولة بمكان",
      time_capsule: "⏳ كبسولة زمنية",
      shared_note: "✍️ ورقة مشتركة",
    } as Record<string, string>,
    reminderTitle: "⏰ ارد بعدين",
    reminderBody: "فيه رسالة كنت عايز ترد عليها",
  },
};

/** The texts in the receiver's language (English when it is missing) */
const textsFor = (language?: string) => (language === "ar" ? texts.ar : texts.en);

Deno.serve(async (req) => {
  // Security: only the database, which holds the secret, can call this function
  const { data: allowed } = await admin.rpc("chat_push_secret_ok", {
    p_secret: req.headers.get("x-push-secret") ?? "",
  });
  if (allowed !== true) {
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
      .select("user_id, muted_until, chat_profiles(fcm_token, language)")
      .eq("conversation_id", msg.conversation_id)
      .neq("user_id", msg.sender_id),
  ]);

  // People who blocked the sender don't hear from them, in groups either
  const { data: blocks } = await admin.from("chat_blocks").select("blocker_id").eq("blocked_id", msg.sender_id);
  const blockedBy = new Set((blocks ?? []).map((b) => b.blocker_id));

  const now = Date.now();
  // In groups the title = the group name, in direct chats = the sender's name
  const title = conv?.kind === "group" ? `${conv.title}` : (sender?.display_name ?? "Chat Them");
  const prefix = conv?.kind === "group" ? `${sender?.display_name ?? ""}: ` : "";

  // Skip anyone who still has the conversation muted (muted_until in the future) or has no token
  // deno-lint-ignore no-explicit-any
  const receivers: { token: string; language?: string }[] = (members ?? []).flatMap((m: any) => {
    const token = m.chat_profiles?.fcm_token as string | undefined;
    const muted = m.muted_until && new Date(m.muted_until).getTime() > now;
    return token && !muted && !blockedBy.has(m.user_id) ? [{ token, language: m.chat_profiles?.language }] : [];
  });

  await Promise.all(receivers.map((r) => {
    const t = textsFor(r.language);
    return sendFcm(r.token, title, prefix + (t.kinds[msg.kind] ?? t.newMessage), {
      conversation_id: msg.conversation_id,
      message_id: msg.id,
    });
  }));
}

async function handleReminder(reminderId: string) {
  const { data: r } = await admin
    .from("chat_reminders")
    .select("id, user_id, conversation_id, message_id, chat_profiles(fcm_token, language)")
    .eq("id", reminderId)
    .single();
  // deno-lint-ignore no-explicit-any
  const profile = (r as any)?.chat_profiles;
  if (!r || !profile?.fcm_token) return;
  const t = textsFor(profile.language);
  await sendFcm(profile.fcm_token, t.reminderTitle, t.reminderBody, {
    conversation_id: r.conversation_id,
    message_id: r.message_id,
    reminder_id: r.id,
  });
}

// ---------------------------------------------------------------------
// FCM v1: needs an OAuth token from the service account
// Create a JWT signed with the private key, exchange it for a Google token, and keep it for an hour minus 5 minutes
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
  if (!data.access_token) throw new Error(`Google refused the service account: ${data.error}`);
  // 55 minutes = 55 * 60 * 1000 ms (a little under an hour, to be safe)
  cachedToken = { value: data.access_token, expires: Date.now() + 55 * 60 * 1000 };
  return cachedToken.value;
}

async function sendFcm(token: string, title: string, body: string, data: Record<string, string>) {
  const raw = Deno.env.get("FCM_SERVICE_ACCOUNT");
  if (!raw) return; // Firebase isn't set up yet => no notifications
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
  if (!res.ok) console.error("fcm", res.status, await res.text());

  // Dead token (the user uninstalled the app) => clear it from the profile
  if (res.status === 404 || res.status === 400) {
    await admin.from("chat_profiles").update({ fcm_token: null }).eq("fcm_token", token);
  }
}
