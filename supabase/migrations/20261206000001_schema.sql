-- =====================================================================
-- Chat Them — المرحلة 1: الجداول الأساسية
-- الفكرة العامة: كل محتوى الرسايل بيتخزن "مشفّر" (ciphertext)،
-- والسيرفر مايعرفش يقرا أي رسالة. السيرفر بيخزن بس المعلومات اللازمة
-- للتوصيل والترتيب (مين بعت لمين وإمتى).
-- =====================================================================

-- إضافة uuid و التشفير (موجودة في Supabase افتراضيًا بس بنتأكد)
create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- البروفايلات: صف لكل مستخدم مربوط بجدول auth.users
-- ---------------------------------------------------------------------
create table if not exists public.profiles (
  id                  uuid primary key references auth.users(id) on delete cascade,
  username            text unique not null
                      -- اسم المستخدم: حروف إنجليزي صغيرة وأرقام و _ من 3 لـ 24 حرف
                      check (username ~ '^[a-z0-9_]{3,24}$'),
  display_name        text not null default '',
  about               text not null default 'متاح على Chat Them',
  avatar_url          text,
  -- المفتاح العام X25519 (Base64) — بيستخدمه الآخرين علشان يشفروا مفتاح الرسالة ليك
  public_key          text,
  -- توكن Firebase للإشعارات
  fcm_token           text,
  -- هل المستخدم بيسمح بإظهار "آخر ظهور"
  show_last_seen      boolean not null default true,
  last_seen_at        timestamptz,
  created_at          timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- المحادثات: فردية (direct) أو جروب (group)
-- ---------------------------------------------------------------------
create table if not exists public.conversations (
  id               uuid primary key default gen_random_uuid(),
  kind             text not null check (kind in ('direct', 'group')),
  title            text,                       -- اسم الجروب (null في الفردي)
  avatar_url       text,
  -- مفتاح فريد للمحادثة الفردية = الـ id الأصغر + الـ id الأكبر
  -- علشان مايتعملش أكتر من شات فردي بين نفس الاتنين
  direct_key       text unique,
  created_by       uuid references public.profiles(id) on delete set null,
  created_at       timestamptz not null default now(),
  last_message_at  timestamptz,                -- بنرتب بيه قايمة الشاتات
  last_message_id  uuid
);

-- ---------------------------------------------------------------------
-- أعضاء المحادثة
-- فكرة "العلامة المائية" (watermark): بدل ما نخزن صف لكل رسالة لكل عضو
-- (ملايين الصفوف)، بنخزن لكل عضو "آخر وقت وصله" و"آخر وقت قراه".
-- أي رسالة وقتها أقل من أو يساوي last_read_at يبقى اتقرت.
-- ده نفس الأسلوب اللي بتستخدمه التطبيقات الكبيرة علشان يستحمل الضغط.
-- ---------------------------------------------------------------------
create table if not exists public.conversation_members (
  conversation_id     uuid not null references public.conversations(id) on delete cascade,
  user_id             uuid not null references public.profiles(id) on delete cascade,
  role                text not null default 'member' check (role in ('owner', 'admin', 'member')),
  joined_at           timestamptz not null default now(),
  last_delivered_at   timestamptz not null default 'epoch',
  last_read_at        timestamptz not null default 'epoch',
  muted_until         timestamptz,
  -- ميزة "شوف وهو بيكتب": لازم الطرفين يوافقوا
  live_typing_opt_in  boolean not null default false,
  primary key (conversation_id, user_id)
);
create index if not exists conversation_members_user_idx on public.conversation_members(user_id);

-- ---------------------------------------------------------------------
-- الرسايل
-- id بيتولد على الموبايل (UUIDv7) علشان:
--   1) الرسالة تظهر فورًا قبل ما السيرفر يرد (Optimistic UI)
--   2) لو اتبعتت مرتين بسبب النت، الـ primary key يمنع التكرار
-- ---------------------------------------------------------------------
create table if not exists public.messages (
  id               uuid primary key,
  conversation_id  uuid not null references public.conversations(id) on delete cascade,
  sender_id        uuid not null references public.profiles(id) on delete cascade,
  kind             text not null check (kind in
                   ('text', 'image', 'voice', 'file', 'geo_locked', 'time_capsule', 'shared_note', 'system')),
  -- المحتوى المشفّر (Base64 من nonce + cipher + mac)
  ciphertext       text,
  -- مفتاح الرسالة متشفر لكل عضو: { "user_id": "wrapped_key_base64" }
  keys             jsonb not null default '{}'::jsonb,
  -- مسار الملف في Storage (الملف نفسه متشفر برضه)
  media_path       text,
  -- معلومات غير حساسة: مدة الفويس، شكل الموجة، أبعاد الصورة...
  media_meta       jsonb not null default '{}'::jsonb,
  -- معلومات القفل المعلنة (المكان ونصف القطر / ميعاد الفتح) — المفتاح نفسه في message_locks
  lock_info        jsonb,
  reply_to         uuid references public.messages(id) on delete set null,
  created_at       timestamptz not null default now(),
  deleted_at       timestamptz
);
create index if not exists messages_conv_created_idx on public.messages(conversation_id, created_at desc);

-- ---------------------------------------------------------------------
-- مفاتيح الرسايل المقفولة (مكان / كبسولة زمنية)
-- مفيش أي policy للقراءة => محدش يقدر يقراها مباشرة.
-- الطريقة الوحيدة: دالة unlock_message اللي بتتأكد من الشرط على السيرفر
-- (يعني مينفعش حد يغير ساعة موبايله ويفتح الكبسولة بدري).
-- ---------------------------------------------------------------------
create table if not exists public.message_locks (
  message_id   uuid primary key references public.messages(id) on delete cascade,
  content_key  text not null
);

-- ---------------------------------------------------------------------
-- الرياكشنز: رياكشن واحد لكل شخص على كل رسالة
-- ---------------------------------------------------------------------
create table if not exists public.reactions (
  message_id  uuid not null references public.messages(id) on delete cascade,
  user_id     uuid not null references public.profiles(id) on delete cascade,
  emoji       text not null check (char_length(emoji) <= 16),
  created_at  timestamptz not null default now(),
  primary key (message_id, user_id)
);

-- ---------------------------------------------------------------------
-- عمليات الورقة المشتركة (CRDT)
-- كل تعديل بيتخزن كـ "عملية" مشفرة، وكل موبايل بيدمج العمليات بنفسه.
-- الترتيب بالـ id (bigserial) مش مهم للدمج — الـ CRDT بيدي نفس النتيجة بأي ترتيب.
-- ---------------------------------------------------------------------
create table if not exists public.note_ops (
  id               bigserial primary key,
  note_id          uuid not null references public.messages(id) on delete cascade,
  conversation_id  uuid not null references public.conversations(id) on delete cascade,
  author_id        uuid not null references public.profiles(id) on delete cascade,
  ciphertext       text not null,
  created_at       timestamptz not null default now()
);
create index if not exists note_ops_note_idx on public.note_ops(note_id, id);

-- ---------------------------------------------------------------------
-- "ارد بعدين": تذكيرات المستخدم برسايل عايز يرد عليها
-- ---------------------------------------------------------------------
create table if not exists public.reminders (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references public.profiles(id) on delete cascade,
  message_id       uuid not null references public.messages(id) on delete cascade,
  conversation_id  uuid not null references public.conversations(id) on delete cascade,
  remind_at        timestamptz not null,
  done             boolean not null default false,
  notified         boolean not null default false,
  created_at       timestamptz not null default now(),
  unique (user_id, message_id)
);
create index if not exists reminders_due_idx on public.reminders(remind_at) where not notified and not done;

-- ---------------------------------------------------------------------
-- إعدادات سرية للسيرفر (رابط دالة الإشعارات + السر المشترك)
-- في schema منفصلة مش ظاهرة في الـ API
-- ---------------------------------------------------------------------
create schema if not exists private;
create table if not exists private.settings (
  key    text primary key,
  value  text not null
);

-- ---------------------------------------------------------------------
-- إنشاء بروفايل تلقائي أول ما حد يسجل
-- ---------------------------------------------------------------------
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  -- بناخد اسم المستخدم من بيانات التسجيل، ولو مش موجود بنعمل واحد من أول 8 حروف من الـ id
  v_username text := coalesce(
    nullif(lower(new.raw_user_meta_data ->> 'username'), ''),
    'user_' || substr(replace(new.id::text, '-', ''), 1, 8)
  );
begin
  insert into public.profiles (id, username, display_name)
  values (new.id, v_username, coalesce(new.raw_user_meta_data ->> 'display_name', v_username));
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();
