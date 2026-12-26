-- =====================================================================
-- Chat Them — phase 1: the core tables
-- The general idea: all message content is stored encrypted (ciphertext),
-- and the server cannot read any message. It only stores what it needs
-- for delivery and ordering (who sent to whom, and when).
-- =====================================================================

-- uuid and encryption extension (present in Supabase by default, this just makes sure)
create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- Profiles: one row per user, linked to auth.users
-- ---------------------------------------------------------------------
create table if not exists public.chat_profiles (
  id                  uuid primary key references auth.users(id) on delete cascade,
  username            text unique not null
                      -- Username: lowercase English letters, digits and _, 3 to 24 characters
                      check (username ~ '^[a-z0-9_]{3,24}$'),
  display_name        text not null default '',
  about               text not null default 'متاح على Chat Them',
  avatar_url          text,
  -- X25519 public key (Base64) — others use it to encrypt the message key for you
  public_key          text,
  -- Firebase token for notifications
  fcm_token           text,
  -- Does the user allow their "last seen" to be shown
  show_last_seen      boolean not null default true,
  last_seen_at        timestamptz,
  created_at          timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- Conversations: direct or group
-- ---------------------------------------------------------------------
create table if not exists public.chat_conversations (
  id               uuid primary key default gen_random_uuid(),
  kind             text not null check (kind in ('direct', 'group')),
  title            text,                       -- Group name (null for direct chats)
  avatar_url       text,
  -- Unique key of a direct conversation = the smaller id + the larger id,
  -- so the same two people can never have more than one direct chat
  direct_key       text unique,
  created_by       uuid references public.chat_profiles(id) on delete set null,
  created_at       timestamptz not null default now(),
  last_message_at  timestamptz,                -- Used to sort the chat list
  last_message_id  uuid
);

-- ---------------------------------------------------------------------
-- Conversation members
-- The "watermark" idea: instead of storing a row per message per member
-- (millions of rows), we store each member's "last delivered" and "last read" times.
-- Any message with a time less than or equal to last_read_at has been read.
-- This is the approach large apps use to handle the load.
-- ---------------------------------------------------------------------
create table if not exists public.chat_conversation_members (
  conversation_id     uuid not null references public.chat_conversations(id) on delete cascade,
  user_id             uuid not null references public.chat_profiles(id) on delete cascade,
  role                text not null default 'member' check (role in ('owner', 'admin', 'member')),
  joined_at           timestamptz not null default now(),
  last_delivered_at   timestamptz not null default 'epoch',
  last_read_at        timestamptz not null default 'epoch',
  muted_until         timestamptz,
  -- "Watch them type" feature: both sides must agree
  live_typing_opt_in  boolean not null default false,
  primary key (conversation_id, user_id)
);
create index if not exists chat_conversation_members_user_idx on public.chat_conversation_members(user_id);

-- ---------------------------------------------------------------------
-- Messages
-- id is generated on the phone (UUIDv7) so that:
--   1) The message shows right away, before the server replies (optimistic UI)
--   2) If it is sent twice because of the network, the primary key prevents a duplicate
-- ---------------------------------------------------------------------
create table if not exists public.chat_messages (
  id               uuid primary key,
  conversation_id  uuid not null references public.chat_conversations(id) on delete cascade,
  sender_id        uuid not null references public.chat_profiles(id) on delete cascade,
  kind             text not null check (kind in
                   ('text', 'image', 'voice', 'file', 'geo_locked', 'time_capsule', 'shared_note', 'system')),
  -- The encrypted content (Base64 of nonce + cipher + mac)
  ciphertext       text,
  -- The message key encrypted for each member: { "user_id": "wrapped_key_base64" }
  keys             jsonb not null default '{}'::jsonb,
  -- File path in Storage (the file itself is encrypted too)
  media_path       text,
  -- Non-sensitive details: voice note duration, waveform, image dimensions...
  media_meta       jsonb not null default '{}'::jsonb,
  -- Public lock details (place and radius / opening time) — the key itself is in chat_message_locks
  lock_info        jsonb,
  reply_to         uuid references public.chat_messages(id) on delete set null,
  created_at       timestamptz not null default now(),
  deleted_at       timestamptz
);
create index if not exists chat_messages_conv_created_idx on public.chat_messages(conversation_id, created_at desc);

-- ---------------------------------------------------------------------
-- Keys of the locked messages (place / time capsule)
-- There is no read policy => nobody can read it directly.
-- The only way: the chat_unlock_message function, which checks the condition on the server
-- (so nobody can change their phone's clock and open the capsule early).
-- ---------------------------------------------------------------------
create table if not exists public.chat_message_locks (
  message_id   uuid primary key references public.chat_messages(id) on delete cascade,
  content_key  text not null
);

-- ---------------------------------------------------------------------
-- Reactions: one reaction per person per message
-- ---------------------------------------------------------------------
create table if not exists public.chat_reactions (
  message_id  uuid not null references public.chat_messages(id) on delete cascade,
  user_id     uuid not null references public.chat_profiles(id) on delete cascade,
  emoji       text not null check (char_length(emoji) <= 16),
  created_at  timestamptz not null default now(),
  primary key (message_id, user_id)
);

-- ---------------------------------------------------------------------
-- Shared note operations (CRDT)
-- Every edit is stored as an encrypted "operation", and every phone merges the operations itself.
-- The id order (bigserial) doesn't matter for merging — the CRDT gives the same result in any order.
-- ---------------------------------------------------------------------
create table if not exists public.chat_note_ops (
  id               bigserial primary key,
  note_id          uuid not null references public.chat_messages(id) on delete cascade,
  conversation_id  uuid not null references public.chat_conversations(id) on delete cascade,
  author_id        uuid not null references public.chat_profiles(id) on delete cascade,
  ciphertext       text not null,
  created_at       timestamptz not null default now()
);
create index if not exists chat_note_ops_note_idx on public.chat_note_ops(note_id, id);

-- ---------------------------------------------------------------------
-- "Reply later": the user's reminders about messages they want to answer
-- ---------------------------------------------------------------------
create table if not exists public.chat_reminders (
  id               uuid primary key default gen_random_uuid(),
  user_id          uuid not null references public.chat_profiles(id) on delete cascade,
  message_id       uuid not null references public.chat_messages(id) on delete cascade,
  conversation_id  uuid not null references public.chat_conversations(id) on delete cascade,
  remind_at        timestamptz not null,
  done             boolean not null default false,
  notified         boolean not null default false,
  created_at       timestamptz not null default now(),
  unique (user_id, message_id)
);
create index if not exists chat_reminders_due_idx on public.chat_reminders(remind_at) where not notified and not done;

-- ---------------------------------------------------------------------
-- Private server settings (push function URL + shared secret)
-- In a separate schema that is not exposed through the API
-- ---------------------------------------------------------------------
create schema if not exists chat_private;
create table if not exists chat_private.settings (
  key    text primary key,
  value  text not null
);

-- ---------------------------------------------------------------------
-- Automatically create a profile when someone signs up
-- ---------------------------------------------------------------------
create or replace function public.chat_handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  -- Take the username from the sign-up data, or build one from the first 8 characters of the id if it is missing
  v_username text := coalesce(
    nullif(lower(new.raw_user_meta_data ->> 'username'), ''),
    'user_' || substr(replace(new.id::text, '-', ''), 1, 8)
  );
begin
  -- The chat shares one Supabase project with the booking app, so both use the same auth.users table.
  -- Only the chat sign-up screen sends a username, so if it is missing the sign-up came from the booking app and we leave it alone.
  if nullif(new.raw_user_meta_data ->> 'username', '') is null then
    return new;
  end if;
  -- This trigger must never break a sign-up because of a taken or invalid name: we try a fallback name
  begin
    insert into public.chat_profiles (id, username, display_name)
    values (new.id, v_username, coalesce(new.raw_user_meta_data ->> 'display_name', v_username));
  exception
    when unique_violation or check_violation then
      insert into public.chat_profiles (id, username, display_name)
      values (new.id, 'user_' || substr(replace(new.id::text, '-', ''), 1, 8),
              coalesce(new.raw_user_meta_data ->> 'display_name', v_username))
      on conflict (id) do nothing;
    when others then
      raise warning 'chat_handle_new_user skipped: %', sqlerrm;
  end;
  return new;
end;
$$;

drop trigger if exists chat_on_auth_user_created on auth.users;
create trigger chat_on_auth_user_created
  after insert on auth.users
  for each row execute function public.chat_handle_new_user();
