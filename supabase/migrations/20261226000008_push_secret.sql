-- =====================================================================
-- Notifications: one secret, kept only in the database
-- The push function used to need its own copy (PUSH_SECRET), typed by hand in two places.
-- Now the database creates it, and the function asks the database if what it received is right.
-- =====================================================================
insert into chat_private.settings (key, value)
values ('push_secret', replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''))
on conflict (key) do nothing;

create or replace function public.chat_push_secret_ok(p_secret text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from chat_private.settings where key = 'push_secret' and value = p_secret);
$$;

-- Only the function's service role may ask
revoke all on function public.chat_push_secret_ok(text) from public, anon, authenticated;
grant execute on function public.chat_push_secret_ok(text) to service_role;
