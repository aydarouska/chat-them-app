-- =====================================================================
-- Chat Them — demo accounts (for the portfolio)
-- Creates four people, all with the password Demo@12345: Adam and Sara (the two sign-in buttons),
-- plus Lucía and Omar as contacts, and three chats between them: English, Spanish and Arabic.
-- The messages themselves are encrypted, so they are in seed_demo_messages.sql (run it right after this file).
--
-- Run with: SQL Editor in Supabase → paste the file → Run (safe to run more than once)
-- =====================================================================

do $$
declare
  v_adam  uuid := 'a0000000-0000-4000-8000-000000000001';
  v_sara  uuid := 'a0000000-0000-4000-8000-000000000002';
  v_lucia uuid := 'a0000000-0000-4000-8000-000000000003';
  v_omar  uuid := 'a0000000-0000-4000-8000-000000000004';
  -- The same ids as in lib/core/demo_accounts.dart
  v_english uuid := '49f72d64-4674-4865-ae55-6f2ce17131af';
  v_spanish uuid := 'a0000000-0000-4000-8000-0000000000e5';
  v_arabic  uuid := 'dffd756b-7585-44f4-ba51-a9ab31cc9150';
  v_user  record;
begin
  for v_user in
    select * from (values
      (v_adam,  'adam@demo.app',  'adam',  'Adam'),
      (v_sara,  'sara@demo.app',  'sara',  'Sara'),
      (v_lucia, 'lucia@demo.app', 'lucia', 'Lucía'),
      (v_omar,  'omar@demo.app',  'omar',  'Omar')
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
  -- The profiles are created automatically by the chat_handle_new_user trigger

  -- The names shown in the app (also fixes a demo account that already existed with another name)
  update public.chat_profiles p set username = d.username, display_name = d.display_name
  from (values
    (v_adam, 'adam', 'Adam'), (v_sara, 'sara', 'Sara'), (v_lucia, 'lucia', 'Lucía'), (v_omar, 'omar', 'Omar')
  ) as d(id, username, display_name)
  where p.id = d.id;

  -- 1) English: direct chat between Adam and Sara (same key format as chat_create_direct_conversation)
  insert into public.chat_conversations (id, kind, direct_key, created_by)
  values (v_english, 'direct', v_adam::text || ':' || v_sara::text, v_adam)
  on conflict do nothing;
  -- 2) Spanish: a group with Lucía   3) Arabic: a group with Omar, for visitors to try writing in Arabic
  insert into public.chat_conversations (id, kind, title, created_by) values
    (v_spanish, 'group', 'Viaje a Madrid 🇪🇸', v_lucia),
    (v_arabic,  'group', 'جرّب بالعربي ✍️', v_omar)
  on conflict (id) do update set title = excluded.title, created_by = excluded.created_by;

  -- Lucía and Omar own the groups, so visitors signed in as Adam or Sara cannot remove anyone
  insert into public.chat_conversation_members (conversation_id, user_id, role) values
    (v_english, v_adam, 'member'),  (v_english, v_sara, 'member'),
    (v_spanish, v_lucia, 'owner'),  (v_spanish, v_adam, 'member'), (v_spanish, v_sara, 'member'),
    (v_arabic,  v_omar,  'owner'),  (v_arabic,  v_adam, 'member'), (v_arabic,  v_sara, 'member')
  on conflict (conversation_id, user_id) do update set role = excluded.role;
end $$;
