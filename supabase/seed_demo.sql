-- =====================================================================
-- Chat Them — حسابات التجربة (للبورتفوليو)
-- بيعمل حسابين: أحمد وسارة، باسورد الاتنين Demo@12345
-- ويعمل بينهم محادثة فاضية + جروب صغير علشان اللي بيجرب يلاقي حاجة على طول.
--
-- ليه مفيش رسايل جاهزة؟ لأن الرسايل متشفرة طرف لطرف بمفاتيح بتتعمل على الموبايل
-- أول ما الحساب يدخل، فالسيرفر نفسه مايقدرش يكتب رسالة مقروءة. أول رسالة بتتبعت من التطبيق.
--
-- التشغيل: SQL Editor في Supabase ← الصق الملف ← Run (ينفع يتشغل أكتر من مرة عادي)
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
    -- الحساب نفسه في جدول الدخول بتاع Supabase
    -- crypt(..., gen_salt('bf')) = تشفير الباسورد بـ bcrypt زي ما Supabase بيعمل بالظبط
    -- email_confirmed_at = now() علشان الحساب يدخل على طول من غير إيميل تأكيد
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

    -- "هوية" الإيميل: من غيرها Supabase مش بيقبل الدخول بالإيميل والباسورد
    insert into auth.identities (id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
    values (
      gen_random_uuid(), v_user.id, v_user.id::text,
      jsonb_build_object('sub', v_user.id::text, 'email', v_user.email, 'email_verified', true),
      'email', now(), now(), now()
    ) on conflict do nothing;
  end loop;
  -- البروفايلين بيتعملوا لوحدهم من التريجر handle_new_user

  -- محادثة فردية بين أحمد وسارة (نفس شكل المفتاح اللي بتعمله create_direct_conversation)
  insert into public.chat_conversations (kind, direct_key, created_by)
  values ('direct', least(v_ahmed::text, v_sara::text) || ':' || greatest(v_ahmed::text, v_sara::text), v_ahmed)
  on conflict (direct_key) do update set direct_key = excluded.direct_key
  returning id into v_conv;
  insert into public.chat_conversation_members (conversation_id, user_id) values (v_conv, v_ahmed), (v_conv, v_sara)
  on conflict do nothing;

  -- جروب تجربة، أحمد مالكه وسارة عضو (بنتأكد إنه مش متعمل قبل كده)
  if not exists (select 1 from public.chat_conversations where kind = 'group' and title = 'فريق التجربة 👋' and created_by = v_ahmed) then
    insert into public.chat_conversations (kind, title, created_by) values ('group', 'فريق التجربة 👋', v_ahmed)
    returning id into v_conv;
    insert into public.chat_conversation_members (conversation_id, user_id, role)
    values (v_conv, v_ahmed, 'owner'), (v_conv, v_sara, 'member');
  end if;
end $$;
