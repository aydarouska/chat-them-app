-- =====================================================================
-- Chat Them — demo accounts (for the portfolio)
-- Creates two accounts, Ahmed and Sara, both with the password Demo@12345,
-- with an empty conversation between them + a small group, so visitors find something right away.
--
-- Why no ready-made messages? Because messages are end-to-end encrypted with keys created on the phone
-- when the account signs in, so the server itself cannot write a readable message. The first one is sent from the app.
--
-- Run with: SQL Editor in Supabase → paste the file → Run (safe to run more than once)
-- =====================================================================

do $$
declare
  v_ahmed uuid := 'a0000000-0000-4000-8000-000000000001';
  v_sara  uuid := 'a0000000-0000-4000-8000-000000000002';
  v_user  record;
  v_conv  uuid;
begin
  for v_user in
    select * from (values
      (v_ahmed, 'ahmed@demo.app', 'ahmed', 'أحمد (تجربة)'),
      (v_sara,  'sara@demo.app',  'sara',  'سارة (تجربة)')
    ) as t(id, email, username, display_name)
  loop
    -- The account itself in Supabase's auth table
    -- crypt(..., gen_salt('bf')) = hashes the password with bcrypt exactly as Supabase does
    -- email_confirmed_at = now() so the account can sign in right away without a confirmation email
    insert into auth.users (
      instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
      raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
      confirmation_token, recovery_token, email_change_token_new, email_change
    ) values (
      '00000000-0000-0000-0000-000000000000', v_user.id, 'authenticated', 'authenticated',
      v_user.email, crypt('Demo@12345', gen_salt('bf')), now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      jsonb_build_object('username', v_user.username, 'display_name', v_user.display_name),
      now(), now(), '', '', '', ''
    ) on conflict (id) do nothing;

    -- The email "identity": without it Supabase refuses email and password sign-in
    insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (
      gen_random_uuid(), v_user.id, v_user.id::text,
      jsonb_build_object('sub', v_user.id::text, 'email', v_user.email, 'email_verified', true),
      'email', now(), now(), now()
    ) on conflict do nothing;
  end loop;
  -- Both profiles are created automatically by the chat_handle_new_user trigger

  -- Direct conversation between Ahmed and Sara (same key format as chat_create_direct_conversation)
  insert into public.chat_conversations (kind, direct_key, created_by)
  values ('direct', least(v_ahmed::text, v_sara::text) || ':' || greatest(v_ahmed::text, v_sara::text), v_ahmed)
  on conflict (direct_key) do update set direct_key = excluded.direct_key
  returning id into v_conv;
  insert into public.chat_conversation_members (conversation_id, user_id) values (v_conv, v_ahmed), (v_conv, v_sara)
  on conflict do nothing;

  -- Demo group owned by Ahmed with Sara as a member (first check that it doesn't already exist)
  if not exists (select 1 from public.chat_conversations where kind = 'group' and title = 'فريق التجربة 👋' and created_by = v_ahmed) then
    insert into public.chat_conversations (kind, title, created_by) values ('group', 'فريق التجربة 👋', v_ahmed)
    returning id into v_conv;
    insert into public.chat_conversation_members (conversation_id, user_id, role)
    values (v_conv, v_ahmed, 'owner'), (v_conv, v_sara, 'member');
  end if;
end $$;
