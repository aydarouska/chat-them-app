// =====================================================================
// Edge Function: delete-account — removes the signed-in user's chat account for good
// The user can only delete themselves: the id comes from their verified token, never from the request.
// It runs here and not on the phone because removing files and sign-ins needs the service role key.
// =====================================================================
import { createClient } from "npm:@supabase/supabase-js@2";

const admin = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
);

// The web version calls this from another domain
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};
const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), { status, headers: { ...cors, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return reply(405, { error: "method not allowed" });

  const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
  const { data: { user } } = await admin.auth.getUser(token);
  if (!user) return reply(401, { error: "not signed in" });

  const { data, error } = await admin.rpc("chat_delete_account", { p_user_id: user.id });
  if (error) {
    console.error(error);
    return reply(500, { error: "could not delete the account" });
  }

  // The account is already gone at this point, so a problem with leftovers is logged and does not fail the request
  try {
    // Storage removes at most 1000 files per call
    const media = data.media as string[];
    for (let i = 0; i < media.length; i += 1000) {
      const { error } = await admin.storage.from("chat-media").remove(media.slice(i, i + 1000));
      if (error) console.error("media", error);
    }
    const { data: avatars } = await admin.storage.from("chat-avatars").list(user.id, { limit: 1000 });
    if (avatars?.length) {
      await admin.storage.from("chat-avatars").remove(avatars.map((f) => `${user.id}/${f.name}`));
    }
    if (data.delete_login) {
      const { error } = await admin.auth.admin.deleteUser(user.id);
      if (error) console.error("login", error);
    }
  } catch (e) {
    console.error(e);
  }
  return reply(200, { ok: true });
});
