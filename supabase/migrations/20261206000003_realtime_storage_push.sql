-- =====================================================================
-- Chat Them — realtime, storage and notifications
--
-- Why broadcast from the database instead of Postgres Changes?
--   Postgres Changes checks permission for every message and every subscriber (slow at large scale).
--   Broadcast from the database: the trigger sends the event once on a private channel,
--   and permission is checked once, at subscription time.
--   This is the approach Supabase recommends for large apps.
--
-- Channel names:
--   conv:<conversation_id>  => events of one conversation (messages, reads, typing, shared note)
--   user:<user_id>          => events private to the user (chat list updates)
--   online                  => who is online now (Presence)
-- =====================================================================

-- ---------------------------------------------------------------------
-- Can the current user join this channel?
-- The exception handler stops a channel name with an invalid uuid from breaking the query
-- ---------------------------------------------------------------------
create or replace function public.chat_can_access_topic(p_topic text)
returns boolean
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if p_topic = 'online' then
    return auth.uid() is not null;
  end if;
  if p_topic = 'user:' || auth.uid()::text then
    return true;
  end if;
  if split_part(p_topic, ':', 1) = 'conv' then
    -- split_part(..., 2) = the part after "conv:", which is the conversation id
    return public.chat_is_member(split_part(p_topic, ':', 2)::uuid);
  end if;
  return false;
exception when others then
  return false;
end;
$$;

-- Permission to receive from private channels
drop policy if exists chat_them_realtime_select on realtime.messages;
create policy chat_them_realtime_select on realtime.messages
  for select to authenticated
  using (public.chat_can_access_topic(realtime.topic()));

-- Permission to send from the phone (typing indicator, live draft, presence)
-- The phone may only send on channels it can join: its own user: channel, its conversations and online
drop policy if exists chat_them_realtime_insert on realtime.messages;
create policy chat_them_realtime_insert on realtime.messages
  for insert to authenticated
  with check (
    public.chat_can_access_topic(realtime.topic())
    and realtime.messages.extension in ('broadcast', 'presence')
  );

-- ---------------------------------------------------------------------
-- Trigger: when a new message is saved => send it to everyone who has the conversation open
-- + notify each member on their private channel so the chat list updates
-- ---------------------------------------------------------------------
create or replace function public.chat_broadcast_message()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_member uuid;
  v_event  text := case when tg_op = 'INSERT' then 'message' else 'message_update' end;
begin
  perform realtime.send(to_jsonb(new), v_event, 'conv:' || new.conversation_id::text, true);

  if tg_op = 'INSERT' then
    for v_member in
      select user_id from public.chat_conversation_members where conversation_id = new.conversation_id
    loop
      perform realtime.send(
        jsonb_build_object('conversation_id', new.conversation_id, 'message_id', new.id,
                           'sender_id', new.sender_id, 'created_at', new.created_at),
        'inbox', 'user:' || v_member::text, true);
    end loop;
  end if;
  return new;
exception when others then
  -- If Realtime fails for any reason, the message itself must still be saved
  raise warning 'broadcast_message failed: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists messages_broadcast on public.chat_messages;
create trigger messages_broadcast
  after insert or update on public.chat_messages
  for each row execute function public.chat_broadcast_message();

-- Trigger: delivery/read marks changed => send them (so the blue ticks show live)
create or replace function public.chat_broadcast_receipt()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Only send if the marks actually moved (not on other changes such as muting)
  if new.last_read_at is distinct from old.last_read_at
     or new.last_delivered_at is distinct from old.last_delivered_at
     or new.live_typing_opt_in is distinct from old.live_typing_opt_in then
    perform realtime.send(
      jsonb_build_object(
        'user_id', new.user_id,
        'last_delivered_at', new.last_delivered_at,
        'last_read_at', new.last_read_at,
        'live_typing_opt_in', new.live_typing_opt_in),
      'receipt', 'conv:' || new.conversation_id::text, true);
  end if;
  return new;
exception when others then
  raise warning 'broadcast_receipt failed: %', sqlerrm;
  return new;
end;
$$;

drop trigger if exists members_broadcast_receipt on public.chat_conversation_members;
create trigger members_broadcast_receipt
  after update on public.chat_conversation_members
  for each row execute function public.chat_broadcast_receipt();

-- Trigger: a member was added => notify them on their channel so the group shows up right away
create or replace function public.chat_broadcast_membership()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform realtime.send(
    jsonb_build_object('conversation_id', new.conversation_id),
    'inbox', 'user:' || new.user_id::text, true);
  return new;
exception when others then
  return new;
end;
$$;

drop trigger if exists members_broadcast_insert on public.chat_conversation_members;
create trigger members_broadcast_insert
  after insert on public.chat_conversation_members
  for each row execute function public.chat_broadcast_membership();

-- Trigger: new operation on the shared note
create or replace function public.chat_broadcast_note_op()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  perform realtime.send(to_jsonb(new), 'note_op', 'conv:' || new.conversation_id::text, true);
  return new;
exception when others then
  return new;
end;
$$;

drop trigger if exists note_ops_broadcast on public.chat_note_ops;
create trigger note_ops_broadcast
  after insert on public.chat_note_ops
  for each row execute function public.chat_broadcast_note_op();

-- Trigger: a reaction was added/removed
create or replace function public.chat_broadcast_reaction()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_row  public.chat_reactions;
  v_conv uuid;
begin
  -- On delete NEW is empty, so take OLD
  if tg_op = 'DELETE' then v_row := old; else v_row := new; end if;
  select conversation_id into v_conv from public.chat_messages where id = v_row.message_id;
  perform realtime.send(
    jsonb_build_object('op', tg_op, 'message_id', v_row.message_id,
                       'user_id', v_row.user_id, 'emoji', v_row.emoji),
    'reaction', 'conv:' || v_conv::text, true);
  return null;
exception when others then
  return null;
end;
$$;

drop trigger if exists reactions_broadcast on public.chat_reactions;
create trigger reactions_broadcast
  after insert or update or delete on public.chat_reactions
  for each row execute function public.chat_broadcast_reaction();

-- ---------------------------------------------------------------------
-- Storage: a private bucket for media (the files are encrypted before upload)
-- Path: <conversation_id>/<file_id>
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit)
values ('chat-media', 'chat-media', false, 52428800)  -- 50 MB maximum per file
on conflict (id) do nothing;

drop policy if exists chat_media_select on storage.objects;
create policy chat_media_select on storage.objects
  for select to authenticated
  using (
    bucket_id = 'chat-media'
    -- (storage.foldername(name))[1] = the first folder in the path = the conversation id
    and public.chat_can_access_topic('conv:' || (storage.foldername(name))[1])
  );

drop policy if exists chat_media_insert on storage.objects;
create policy chat_media_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'chat-media'
    and public.chat_can_access_topic('conv:' || (storage.foldername(name))[1])
  );

-- Public bucket for profile pictures
insert into storage.buckets (id, name, public, file_size_limit)
values ('chat-avatars', 'chat-avatars', true, 5242880)
on conflict (id) do nothing;

drop policy if exists chat_avatars_insert on storage.objects;
create policy chat_avatars_insert on storage.objects
  for insert to authenticated
  with check (bucket_id = 'chat-avatars' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists chat_avatars_update on storage.objects;
create policy chat_avatars_update on storage.objects
  for update to authenticated
  using (bucket_id = 'chat-avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- ---------------------------------------------------------------------
-- Notifications: the database calls an Edge Function named push
-- This needs pg_net (to send HTTP) and pg_cron (for the every-minute reminders)
-- Everything here is wrapped in an exception handler so the project works even if the extensions are not enabled
-- ---------------------------------------------------------------------
do $$
begin
  create extension if not exists pg_net;
exception when others then
  raise notice 'pg_net not available — push disabled until you enable it';
end $$;

-- Helper: call the push function
create or replace function chat_private.call_push(p_body jsonb)
returns void
language plpgsql
security definer
set search_path = public, chat_private
as $$
declare
  v_url    text := (select value from chat_private.settings where key = 'push_url');
  v_secret text := (select value from chat_private.settings where key = 'push_secret');
begin
  -- If the settings are not there yet => no notifications (without stopping anything)
  if v_url is null or v_secret is null then return; end if;
  perform net.http_post(
    url     := v_url,
    body    := p_body,
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secret', v_secret)
  );
exception when others then
  raise warning 'call_push failed: %', sqlerrm;
end;
$$;

create or replace function public.chat_notify_new_message()
returns trigger
language plpgsql
security definer
set search_path = public, chat_private
as $$
begin
  if new.kind <> 'system' then
    perform chat_private.call_push(jsonb_build_object('type', 'message', 'message_id', new.id));
  end if;
  return new;
end;
$$;

drop trigger if exists messages_push on public.chat_messages;
create trigger messages_push
  after insert on public.chat_messages
  for each row execute function public.chat_notify_new_message();

-- ---------------------------------------------------------------------
-- "Reply later": every minute, look for reminders that are due and send a notification
-- ---------------------------------------------------------------------
create or replace function public.chat_dispatch_due_reminders()
returns integer
language plpgsql
security definer
set search_path = public, chat_private
as $$
declare
  v_row   public.chat_reminders;
  v_count integer := 0;
begin
  for v_row in
    select * from public.chat_reminders
    where not notified and not done and remind_at <= now()
    order by remind_at
    limit 500                     -- A cap per run so we don't overload the server
    for update skip locked        -- If two runs overlap, neither takes the same reminder
  loop
    perform chat_private.call_push(jsonb_build_object('type', 'reminder', 'reminder_id', v_row.id));
    update public.chat_reminders set notified = true where id = v_row.id;
    v_count := v_count + 1;
  end loop;
  return v_count;
end;
$$;

revoke all on function public.chat_dispatch_due_reminders() from public, anon, authenticated;

do $$
begin
  create extension if not exists pg_cron;
  perform cron.schedule('chat-them-reminders', '* * * * *', 'select public.chat_dispatch_due_reminders();');
exception when others then
  raise notice 'pg_cron not available — reminders will only show inside the app';
end $$;
