-- =====================================================================
-- Chat Them — الأمان (RLS) والدوال (RPC)
-- القاعدة: الموبايل مايعدلش الجداول الحساسة مباشرة،
-- بيكلم دوال على السيرفر بتتأكد من الصلاحيات الأول.
-- =====================================================================

-- ---------------------------------------------------------------------
-- دالة مساعدة: هل المستخدم الحالي عضو في المحادثة؟
-- security definer علشان تقرا جدول الأعضاء من غير ما تدخل في لوب RLS
-- ---------------------------------------------------------------------
create or replace function public.chat_is_member(p_conversation_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.chat_conversation_members
    where conversation_id = p_conversation_id
      and user_id = auth.uid()
  );
$$;

-- هل المستخدم الحالي أدمن أو مالك في المحادثة؟
create or replace function public.chat_is_admin(p_conversation_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.chat_conversation_members
    where conversation_id = p_conversation_id
      and user_id = auth.uid()
      and role in ('owner', 'admin')
  );
$$;

-- ---------------------------------------------------------------------
-- تفعيل RLS على كل الجداول
-- ---------------------------------------------------------------------
alter table public.chat_profiles             enable row level security;
alter table public.chat_conversations        enable row level security;
alter table public.chat_conversation_members enable row level security;
alter table public.chat_messages             enable row level security;
alter table public.chat_message_locks        enable row level security;
alter table public.chat_reactions            enable row level security;
alter table public.chat_note_ops             enable row level security;
alter table public.chat_reminders            enable row level security;

-- البروفايلات: أي حد مسجل يشوفها (علشان البحث)، وكل واحد يعدل بروفايله بس
drop policy if exists profiles_select on public.chat_profiles;
create policy profiles_select on public.chat_profiles
  for select to authenticated using (true);

drop policy if exists profiles_update on public.chat_profiles;
create policy profiles_update on public.chat_profiles
  for update to authenticated
  using (id = auth.uid()) with check (id = auth.uid());

-- المحادثات: تشوف بس اللي إنت عضو فيها
drop policy if exists conversations_select on public.chat_conversations;
create policy conversations_select on public.chat_conversations
  for select to authenticated using (public.chat_is_member(id));

-- الأعضاء: تشوف أعضاء المحادثات اللي إنت فيها (علشان علامات القراءة)
drop policy if exists members_select on public.chat_conversation_members;
create policy members_select on public.chat_conversation_members
  for select to authenticated using (public.chat_is_member(conversation_id));

-- الرسايل: تقرا رسايل محادثاتك، وتبعت باسمك إنت بس
drop policy if exists messages_select on public.chat_messages;
create policy messages_select on public.chat_messages
  for select to authenticated using (public.chat_is_member(conversation_id));

drop policy if exists messages_insert on public.chat_messages;
create policy messages_insert on public.chat_messages
  for insert to authenticated
  with check (
    sender_id = auth.uid()
    and public.chat_is_member(conversation_id)
    -- الرسايل المقفولة لازم تتبعت من دالة send_locked_message علشان المفتاح يتخزن معاها
    and kind not in ('geo_locked', 'time_capsule', 'system')
  );

-- message_locks: مفيش ولا policy => مقفول تمامًا إلا من الدوال

-- الرياكشنز
drop policy if exists reactions_select on public.chat_reactions;
create policy reactions_select on public.chat_reactions
  for select to authenticated
  using (exists (select 1 from public.chat_messages m where m.id = message_id and public.chat_is_member(m.conversation_id)));

drop policy if exists reactions_write on public.chat_reactions;
create policy reactions_write on public.chat_reactions
  for all to authenticated
  using (user_id = auth.uid())
  with check (
    user_id = auth.uid()
    and exists (select 1 from public.chat_messages m where m.id = message_id and public.chat_is_member(m.conversation_id))
  );

-- عمليات الورقة المشتركة
drop policy if exists note_ops_select on public.chat_note_ops;
create policy note_ops_select on public.chat_note_ops
  for select to authenticated using (public.chat_is_member(conversation_id));

drop policy if exists note_ops_insert on public.chat_note_ops;
create policy note_ops_insert on public.chat_note_ops
  for insert to authenticated
  with check (author_id = auth.uid() and public.chat_is_member(conversation_id));

-- التذكيرات: كل واحد تذكيراته بس
drop policy if exists reminders_all on public.chat_reminders;
create policy reminders_all on public.chat_reminders
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and public.chat_is_member(conversation_id));

-- ---------------------------------------------------------------------
-- RPC: إنشاء (أو جلب) محادثة فردية — مش بتتكرر بين نفس الاتنين
-- ---------------------------------------------------------------------
create or replace function public.chat_create_direct_conversation(p_other_user uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_me   uuid := auth.uid();
  -- المفتاح بيتكون من الـ id الأصغر ثم الأكبر علشان يبقى نفسه مهما مين بدأ الشات
  v_key  text := least(v_me::text, p_other_user::text) || ':' || greatest(v_me::text, p_other_user::text);
  v_id   uuid;
begin
  if v_me is null then raise exception 'not authenticated'; end if;
  if v_me = p_other_user then raise exception 'cannot chat with yourself'; end if;

  select id into v_id from public.chat_conversations where direct_key = v_key;
  if v_id is not null then return v_id; end if;

  insert into public.chat_conversations (kind, direct_key, created_by)
  values ('direct', v_key, v_me)
  -- لو اتنين ضغطوا في نفس اللحظة: الـ unique بيمنع التكرار ونرجع الموجود
  on conflict (direct_key) do update set direct_key = excluded.direct_key
  returning id into v_id;

  insert into public.chat_conversation_members (conversation_id, user_id, role)
  values (v_id, v_me, 'member'), (v_id, p_other_user, 'member')
  on conflict do nothing;

  return v_id;
end;
$$;

-- ---------------------------------------------------------------------
-- RPC: إنشاء جروب — اللي عمله بيبقى owner
-- ---------------------------------------------------------------------
create or replace function public.chat_create_group(p_title text, p_member_ids uuid[])
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_me uuid := auth.uid();
  v_id uuid;
begin
  if v_me is null then raise exception 'not authenticated'; end if;
  if coalesce(trim(p_title), '') = '' then raise exception 'title required'; end if;

  insert into public.chat_conversations (kind, title, created_by)
  values ('group', trim(p_title), v_me)
  returning id into v_id;

  insert into public.chat_conversation_members (conversation_id, user_id, role)
  values (v_id, v_me, 'owner');

  -- بنضيف باقي الأعضاء ونشيل نفسي لو كنت مكتوب في القايمة
  insert into public.chat_conversation_members (conversation_id, user_id, role)
  select v_id, u, 'member' from unnest(p_member_ids) as u
  where u <> v_me
  on conflict do nothing;

  return v_id;
end;
$$;

-- RPC: إضافة أعضاء للجروب (أدمن بس)
create or replace function public.chat_add_group_members(p_conversation_id uuid, p_member_ids uuid[])
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.chat_is_admin(p_conversation_id) then raise exception 'admins only'; end if;
  insert into public.chat_conversation_members (conversation_id, user_id, role)
  select p_conversation_id, u, 'member' from unnest(p_member_ids) as u
  on conflict do nothing;
end;
$$;

-- RPC: شيل عضو (أدمن) أو اخرج من الجروب (لنفسك)
create or replace function public.chat_remove_group_member(p_conversation_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_user_id <> auth.uid() and not public.chat_is_admin(p_conversation_id) then
    raise exception 'admins only';
  end if;
  delete from public.chat_conversation_members
  where conversation_id = p_conversation_id and user_id = p_user_id and role <> 'owner';
end;
$$;

-- RPC: ترقية عضو لأدمن أو العكس
create or replace function public.chat_set_member_role(p_conversation_id uuid, p_user_id uuid, p_role text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.chat_is_admin(p_conversation_id) then raise exception 'admins only'; end if;
  if p_role not in ('admin', 'member') then raise exception 'bad role'; end if;
  update public.chat_conversation_members set role = p_role
  where conversation_id = p_conversation_id and user_id = p_user_id and role <> 'owner';
end;
$$;

-- ---------------------------------------------------------------------
-- RPC: علامات الوصول والقراءة
-- greatest() علشان العلامة متتحركش لورا أبدًا لو وصل طلب قديم متأخر
-- ---------------------------------------------------------------------
create or replace function public.chat_mark_delivered(p_conversation_id uuid, p_until timestamptz)
returns void
language sql
security definer
set search_path = public
as $$
  update public.chat_conversation_members
  set last_delivered_at = greatest(last_delivered_at, least(p_until, now()))
  where conversation_id = p_conversation_id and user_id = auth.uid();
$$;

create or replace function public.chat_mark_read(p_conversation_id uuid, p_until timestamptz)
returns void
language sql
security definer
set search_path = public
as $$
  -- القراءة معناها الوصول كمان، فبنحرك العلامتين
  -- least(p_until, now()) علشان محدش يبعت وقت في المستقبل ويعلّم رسايل لسه ماجتش
  update public.chat_conversation_members
  set last_read_at      = greatest(last_read_at, least(p_until, now())),
      last_delivered_at = greatest(last_delivered_at, least(p_until, now()))
  where conversation_id = p_conversation_id and user_id = auth.uid();
$$;

-- RPC: تشغيل/إيقاف "شوف وهو بيكتب" من ناحيتي
create or replace function public.chat_set_live_typing(p_conversation_id uuid, p_enabled boolean)
returns void
language sql
security definer
set search_path = public
as $$
  update public.chat_conversation_members set live_typing_opt_in = p_enabled
  where conversation_id = p_conversation_id and user_id = auth.uid();
$$;

-- RPC: كتم المحادثة لحد وقت معين (null = إلغاء الكتم)
create or replace function public.chat_set_mute(p_conversation_id uuid, p_until timestamptz)
returns void
language sql
security definer
set search_path = public
as $$
  update public.chat_conversation_members set muted_until = p_until
  where conversation_id = p_conversation_id and user_id = auth.uid();
$$;

-- RPC: حذف رسالة عند الكل (صاحبها بس) — بنمسح المحتوى ونسيب علامة "اتحذفت"
create or replace function public.chat_delete_message(p_message_id uuid)
returns void
language sql
security definer
set search_path = public
as $$
  update public.chat_messages
  set deleted_at = now(), ciphertext = null, keys = '{}'::jsonb, media_path = null
  where id = p_message_id and sender_id = auth.uid();
$$;

-- ---------------------------------------------------------------------
-- RPC: إرسال رسالة مقفولة (مكان أو كبسولة زمنية)
-- الرسالة ومفتاحها بيتخزنوا مع بعض في نفس العملية (يا الاتنين يا ولا حاجة)
-- p_lock_info:
--   للمكان:   {"lat": 30.04, "lng": 31.23, "radius_m": 150, "label": "الشغل"}
--   للكبسولة: {"unlock_at": "2027-01-01T00:00:00Z"}
-- ---------------------------------------------------------------------
create or replace function public.chat_send_locked_message(
  p_id uuid,
  p_conversation_id uuid,
  p_kind text,
  p_ciphertext text,
  p_content_key text,
  p_lock_info jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if not public.chat_is_member(p_conversation_id) then raise exception 'not a member'; end if;
  if p_kind not in ('geo_locked', 'time_capsule') then raise exception 'bad kind'; end if;

  -- التحقق من بيانات القفل
  if p_kind = 'geo_locked' then
    if (p_lock_info ->> 'lat') is null or (p_lock_info ->> 'lng') is null then
      raise exception 'lat/lng required';
    end if;
    -- نصف القطر بين 50 متر و 5 كيلو علشان يبقى منطقي
    if coalesce((p_lock_info ->> 'radius_m')::int, 0) not between 50 and 5000 then
      raise exception 'radius must be 50..5000 m';
    end if;
  else
    if (p_lock_info ->> 'unlock_at')::timestamptz <= now() then
      raise exception 'unlock_at must be in the future';
    end if;
  end if;

  insert into public.chat_messages (id, conversation_id, sender_id, kind, ciphertext, lock_info)
  values (p_id, p_conversation_id, auth.uid(), p_kind, p_ciphertext, p_lock_info);

  insert into public.chat_message_locks (message_id, content_key)
  values (p_id, p_content_key);
end;
$$;

-- ---------------------------------------------------------------------
-- RPC: فتح رسالة مقفولة — السيرفر هو الحَكَم
-- بيرجع مفتاح الرسالة لو الشرط اتحقق، وإلا بيرجع خطأ واضح
-- ---------------------------------------------------------------------
create or replace function public.chat_unlock_message(
  p_message_id uuid,
  p_lat double precision default null,
  p_lng double precision default null
)
returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_msg      public.chat_messages;
  v_key      text;
  v_lat      double precision;
  v_lng      double precision;
  v_radius   double precision;
  v_distance double precision;
begin
  select * into v_msg from public.chat_messages where id = p_message_id;
  if v_msg.id is null or not public.chat_is_member(v_msg.conversation_id) then
    raise exception 'not found';
  end if;

  select content_key into v_key from public.chat_message_locks where message_id = p_message_id;

  -- صاحب الرسالة يقدر يشوفها دايمًا
  if v_msg.sender_id = auth.uid() then return v_key; end if;

  if v_msg.kind = 'time_capsule' then
    -- الوقت هنا وقت السيرفر، مش وقت الموبايل => مفيش غش
    if now() < (v_msg.lock_info ->> 'unlock_at')::timestamptz then
      raise exception 'LOCKED_TIME';
    end if;
    return v_key;
  end if;

  if v_msg.kind = 'geo_locked' then
    if p_lat is null or p_lng is null then raise exception 'LOCATION_REQUIRED'; end if;
    v_lat    := (v_msg.lock_info ->> 'lat')::double precision;
    v_lng    := (v_msg.lock_info ->> 'lng')::double precision;
    v_radius := (v_msg.lock_info ->> 'radius_m')::double precision;

    -- معادلة Haversine: المسافة بين نقطتين على سطح الكرة الأرضية بالمتر
    -- 6371000 = نصف قطر الأرض بالمتر
    -- radians(...) بتحول الدرجات لراديان لأن sin و cos بيشتغلوا بالراديان
    v_distance := 2 * 6371000 * asin(sqrt(
        power(sin(radians(p_lat - v_lat) / 2), 2)
      + cos(radians(v_lat)) * cos(radians(p_lat))
      * power(sin(radians(p_lng - v_lng) / 2), 2)
    ));

    if v_distance > v_radius then
      -- بنرجع المسافة الباقية في رسالة الخطأ علشان الموبايل يعرضها
      raise exception 'LOCKED_DISTANCE:%', round(v_distance - v_radius);
    end if;
    return v_key;
  end if;

  raise exception 'not a locked message';
end;
$$;

-- ---------------------------------------------------------------------
-- تريجر: تحديث آخر رسالة في المحادثة (علشان ترتيب قايمة الشاتات)
-- ---------------------------------------------------------------------
create or replace function public.chat_touch_conversation()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.chat_conversations
  set last_message_at = new.created_at, last_message_id = new.id
  where id = new.conversation_id;
  -- اللي بعت الرسالة أكيد قراها
  update public.chat_conversation_members
  set last_read_at = greatest(last_read_at, new.created_at),
      last_delivered_at = greatest(last_delivered_at, new.created_at)
  where conversation_id = new.conversation_id and user_id = new.sender_id;
  return new;
end;
$$;

drop trigger if exists messages_touch_conversation on public.chat_messages;
create trigger messages_touch_conversation
  after insert on public.chat_messages
  for each row execute function public.chat_touch_conversation();

-- ---------------------------------------------------------------------
-- منع المستخدم من تعديل حاجات مش من حقه في بروفايله (زي id)
-- وتحديث last_seen
-- ---------------------------------------------------------------------
create or replace function public.chat_touch_last_seen()
returns void
language sql
security definer
set search_path = public
as $$
  update public.chat_profiles set last_seen_at = now() where id = auth.uid();
$$;

-- الصلاحيات: الدوال للمستخدمين المسجلين بس
revoke all on function public.chat_create_direct_conversation(uuid) from public, anon;
revoke all on function public.chat_create_group(text, uuid[]) from public, anon;
revoke all on function public.chat_add_group_members(uuid, uuid[]) from public, anon;
revoke all on function public.chat_remove_group_member(uuid, uuid) from public, anon;
revoke all on function public.chat_set_member_role(uuid, uuid, text) from public, anon;
revoke all on function public.chat_mark_delivered(uuid, timestamptz) from public, anon;
revoke all on function public.chat_mark_read(uuid, timestamptz) from public, anon;
revoke all on function public.chat_set_live_typing(uuid, boolean) from public, anon;
revoke all on function public.chat_set_mute(uuid, timestamptz) from public, anon;
revoke all on function public.chat_delete_message(uuid) from public, anon;
revoke all on function public.chat_send_locked_message(uuid, uuid, text, text, text, jsonb) from public, anon;
revoke all on function public.chat_unlock_message(uuid, double precision, double precision) from public, anon;
revoke all on function public.chat_touch_last_seen() from public, anon;
revoke all on function public.chat_handle_new_user() from public, anon, authenticated;
revoke all on function public.chat_touch_conversation() from public, anon, authenticated;

grant execute on function public.chat_create_direct_conversation(uuid) to authenticated;
grant execute on function public.chat_create_group(text, uuid[]) to authenticated;
grant execute on function public.chat_add_group_members(uuid, uuid[]) to authenticated;
grant execute on function public.chat_remove_group_member(uuid, uuid) to authenticated;
grant execute on function public.chat_set_member_role(uuid, uuid, text) to authenticated;
grant execute on function public.chat_mark_delivered(uuid, timestamptz) to authenticated;
grant execute on function public.chat_mark_read(uuid, timestamptz) to authenticated;
grant execute on function public.chat_set_live_typing(uuid, boolean) to authenticated;
grant execute on function public.chat_set_mute(uuid, timestamptz) to authenticated;
grant execute on function public.chat_delete_message(uuid) to authenticated;
grant execute on function public.chat_send_locked_message(uuid, uuid, text, text, text, jsonb) to authenticated;
grant execute on function public.chat_unlock_message(uuid, double precision, double precision) to authenticated;
grant execute on function public.chat_touch_last_seen() to authenticated;

-- ---------------------------------------------------------------------
-- RPC: هل اسم المستخدم متاح؟ (بتتنادى من شاشة التسجيل قبل الدخول)
-- بترجع true/false بس — مابتكشفش أي بيانات تانية
-- ---------------------------------------------------------------------
create or replace function public.chat_username_available(p_username text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select not exists (select 1 from public.chat_profiles where username = lower(trim(p_username)));
$$;

grant execute on function public.chat_username_available(text) to anon, authenticated;
