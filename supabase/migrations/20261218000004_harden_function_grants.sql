-- =====================================================================
-- Chat Them — lock down function permissions (after Supabase's security check)
-- In Postgres every new function is executable by public by default,
-- so it could be called through the API at /rest/v1/rpc/... even if it isn't meant to be.
-- =====================================================================

-- Trigger functions: they run on their own on insert/update, and nobody needs to call them from the API
-- (the trigger still runs without this permission, so nothing breaks)
revoke execute on function public.chat_broadcast_message()    from public, anon, authenticated;
revoke execute on function public.chat_broadcast_receipt()    from public, anon, authenticated;
revoke execute on function public.chat_broadcast_membership() from public, anon, authenticated;
revoke execute on function public.chat_broadcast_note_op()    from public, anon, authenticated;
revoke execute on function public.chat_broadcast_reaction()   from public, anon, authenticated;
revoke execute on function public.chat_notify_new_message()   from public, anon, authenticated;

-- The permission helpers are called from inside RLS as the signed-in user,
-- so authenticated must keep execute permission, but a visitor (anon) has no need for it
revoke execute on function public.chat_is_member(uuid)        from public, anon;
revoke execute on function public.chat_is_admin(uuid)         from public, anon;
revoke execute on function public.chat_can_access_topic(text) from public, anon;
grant  execute on function public.chat_is_member(uuid)        to authenticated;
grant  execute on function public.chat_is_admin(uuid)         to authenticated;
grant  execute on function public.chat_can_access_topic(text) to authenticated;
