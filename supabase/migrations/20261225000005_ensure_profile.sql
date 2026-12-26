-- =====================================================================
-- Chat Them — a chat profile for an account created by another app on the same project
-- The chat and the booking app share the auth.users table. For anyone who signed up in the booking app,
-- the trigger does not create a chat profile, so we create one here when they first enter the chat.
-- =====================================================================
create or replace function public.chat_ensure_profile()
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  -- Temporary name from the first 8 characters of the id, the same way as chat_handle_new_user
  v_username text := 'user_' || substr(replace(auth.uid()::text, '-', ''), 1, 8);
begin
  if auth.uid() is null then
    raise exception 'not authenticated';
  end if;
  insert into public.chat_profiles (id, username, display_name)
  values (auth.uid(), v_username, v_username)
  -- The profile already exists (the normal case) => do nothing
  on conflict (id) do nothing;
end;
$$;

-- Only for signed-in users
revoke all on function public.chat_ensure_profile() from public, anon;
grant execute on function public.chat_ensure_profile() to authenticated;
