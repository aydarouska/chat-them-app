-- =====================================================================
-- Safety: blocking, reporting, and deleting your own account
-- Both app stores require these three in any app where people write to each other.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Blocks: one row = "blocker does not want to hear from blocked"
-- ---------------------------------------------------------------------
create table if not exists public.chat_blocks (
  blocker_id  uuid not null default auth.uid() references public.chat_profiles(id) on delete cascade,
  blocked_id  uuid not null references public.chat_profiles(id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);
create index if not exists chat_blocks_blocked_idx on public.chat_blocks(blocked_id);
alter table public.chat_blocks enable row level security;

-- Only the blocker sees their list; the blocked person is never told
drop policy if exists blocks_own on public.chat_blocks;
create policy blocks_own on public.chat_blocks
  for all to authenticated
  using (blocker_id = auth.uid()) with check (blocker_id = auth.uid());

-- ---------------------------------------------------------------------
-- Reports: users can only add one. They are read by the team in the Supabase dashboard.
-- message_text is the only place a message reaches the server unencrypted, and only because
-- the person who received it chose to send it with the report.
-- ---------------------------------------------------------------------
create table if not exists public.chat_reports (
  id                uuid primary key default gen_random_uuid(),
  reporter_id       uuid references public.chat_profiles(id) on delete set null,
  reported_user_id  uuid references public.chat_profiles(id) on delete set null,
  conversation_id   uuid references public.chat_conversations(id) on delete set null,
  message_id        uuid references public.chat_messages(id) on delete set null,
  reason            text not null check (reason in ('spam', 'abuse', 'illegal', 'other')),
  message_text      text check (char_length(message_text) <= 4000),
  status            text not null default 'open' check (status in ('open', 'closed')),
  created_at        timestamptz not null default now()
);
create index if not exists chat_reports_open_idx on public.chat_reports(created_at) where status = 'open';
-- No policy at all => closed except through the function below
alter table public.chat_reports enable row level security;

create or replace function public.chat_report(
  p_user_id uuid,
  p_reason text,
  p_conversation_id uuid default null,
  p_message_id uuid default null,
  p_message_text text default null
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  if p_conversation_id is not null and not public.chat_is_member(p_conversation_id) then
    raise exception 'not a member';
  end if;
  -- The message must really be from that person in that conversation
  if p_message_id is not null and not exists (
    select 1 from public.chat_messages
    where id = p_message_id and sender_id = p_user_id and conversation_id = p_conversation_id
  ) then
    raise exception 'message not found';
  end if;
  -- A limit per person per day so the reports themselves can't be used as spam
  if (select count(*) from public.chat_reports
      where reporter_id = auth.uid() and created_at > now() - interval '1 day') >= 20 then
    raise exception 'too many reports';
  end if;
  insert into public.chat_reports (reporter_id, reported_user_id, conversation_id, message_id, reason, message_text)
  values (auth.uid(), p_user_id, p_conversation_id, p_message_id, p_reason, left(p_message_text, 4000));
end;
$$;

-- ---------------------------------------------------------------------
-- Enforce the block on the server, so a modified app can't get around it
-- ---------------------------------------------------------------------

-- Direct chats: nobody can write while either side has blocked the other.
-- Groups keep working for everyone; the app hides the blocked person's messages from the blocker.
create or replace function public.chat_refuse_blocked_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if exists (
    select 1
    from public.chat_conversations c
    join public.chat_conversation_members m on m.conversation_id = c.id and m.user_id <> new.sender_id
    join public.chat_blocks b on (b.blocker_id = m.user_id and b.blocked_id = new.sender_id)
                              or (b.blocker_id = new.sender_id and b.blocked_id = m.user_id)
    where c.id = new.conversation_id and c.kind = 'direct'
  ) then
    raise exception 'BLOCKED';
  end if;
  return new;
end;
$$;
drop trigger if exists messages_refuse_blocked on public.chat_messages;
create trigger messages_refuse_blocked
  before insert on public.chat_messages
  for each row execute function public.chat_refuse_blocked_message();

-- A blocked person can't open a new chat with the blocker or add them to a group
create or replace function public.chat_refuse_blocked_member()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if exists (select 1 from public.chat_blocks where blocker_id = new.user_id and blocked_id = auth.uid()) then
    if (select kind from public.chat_conversations where id = new.conversation_id) = 'direct' then
      raise exception 'BLOCKED';
    end if;
    return null; -- In a group: skip this member and add the rest
  end if;
  return new;
end;
$$;
drop trigger if exists members_refuse_blocked on public.chat_conversation_members;
create trigger members_refuse_blocked
  before insert on public.chat_conversation_members
  for each row execute function public.chat_refuse_blocked_member();

-- ---------------------------------------------------------------------
-- Delete an account: everything the person wrote goes with it.
-- Called only by the delete-account Edge Function, after it has checked who is asking.
-- Returns the files to remove from Storage, and whether the sign-in itself can be removed too.
-- ---------------------------------------------------------------------
create or replace function public.chat_delete_account(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_media     jsonb;
  v_groups    uuid[];
  v_group     uuid;
  v_own_login boolean;
  v_used      boolean := false;
begin
  -- The files of the messages that are about to go: the person's own, and everything in their direct chats
  select coalesce(jsonb_agg(media_path), '[]'::jsonb) into v_media
  from public.chat_messages
  where media_path is not null
    and (sender_id = p_user_id or conversation_id in (
      select c.id from public.chat_conversations c
      join public.chat_conversation_members m on m.conversation_id = c.id
      where m.user_id = p_user_id and c.kind = 'direct'));

  select coalesce(array_agg(c.id), '{}') into v_groups
  from public.chat_conversations c
  join public.chat_conversation_members m on m.conversation_id = c.id
  where m.user_id = p_user_id and c.kind = 'group';

  -- Direct chats make no sense with one person left
  delete from public.chat_conversations
  where kind = 'direct'
    and id in (select conversation_id from public.chat_conversation_members where user_id = p_user_id);

  -- The foreign keys remove their messages, memberships, reactions, reminders and blocks
  delete from public.chat_profiles where id = p_user_id;

  foreach v_group in array v_groups loop
    if not exists (select 1 from public.chat_conversation_members where conversation_id = v_group) then
      delete from public.chat_conversations where id = v_group;
      continue;
    end if;
    -- A group must not stay without an owner: pick an admin, otherwise the member who joined first
    if not exists (select 1 from public.chat_conversation_members where conversation_id = v_group and role = 'owner') then
      update public.chat_conversation_members set role = 'owner'
      where conversation_id = v_group and user_id = (
        select user_id from public.chat_conversation_members
        where conversation_id = v_group order by (role = 'admin') desc, joined_at, user_id limit 1);
    end if;
    -- The preview in the chat list must not point at a deleted message
    update public.chat_conversations c
    set (last_message_id, last_message_at) = (
      select m.id, m.created_at from public.chat_messages m
      where m.conversation_id = v_group order by m.created_at desc limit 1)
    where c.id = v_group;
  end loop;

  -- auth.users is shared with the booking app. The sign-in is only removed if it was created here
  -- (only the chat sign-up saves a username) and the person never used the booking app.
  select nullif(raw_user_meta_data ->> 'username', '') is not null into v_own_login
  from auth.users where id = p_user_id;
  if to_regclass('public.bookings') is not null then
    execute 'select exists (select 1 from public.bookings where customer_id = $1)' into v_used using p_user_id;
  end if;
  if not v_used and to_regclass('public.businesses') is not null then
    execute 'select exists (select 1 from public.businesses where owner_id = $1)' into v_used using p_user_id;
  end if;

  return jsonb_build_object('media', v_media, 'delete_login', coalesce(v_own_login, false) and not v_used);
end;
$$;

-- Permissions
revoke all on public.chat_reports from anon, authenticated;
revoke all on public.chat_blocks from anon;
grant select, insert, delete on public.chat_blocks to authenticated;
revoke all on function public.chat_report(uuid, text, uuid, uuid, text) from public, anon;
grant execute on function public.chat_report(uuid, text, uuid, uuid, text) to authenticated;
revoke all on function public.chat_refuse_blocked_message() from public, anon, authenticated;
revoke all on function public.chat_refuse_blocked_member() from public, anon, authenticated;
revoke all on function public.chat_delete_account(uuid) from public, anon, authenticated;
grant execute on function public.chat_delete_account(uuid) to service_role;
