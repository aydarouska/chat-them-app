-- Full test scenario: direct chat, RLS permissions, place- and time-locked messages, group, reminders
-- Lines under ON_ERROR_STOP 0 are "expected" to fail (they test that the protection works)
\set ON_ERROR_STOP 1
-- 3 users
insert into auth.users values
 ('00000000-0000-0000-0000-00000000000a', '{"username":"alice","display_name":"Alice"}'),
 ('00000000-0000-0000-0000-00000000000b', '{"username":"bob"}'),
 ('00000000-0000-0000-0000-00000000000c', '{"username":"carol"}'),
 -- A user from the booking app (no username): must not show up in the chat profiles
 ('00000000-0000-0000-0000-00000000000d', '{"full_name":"Booking user"}');
select username, display_name from chat_profiles order by username;

-- alice opens a chat with bob (twice => same conversation)
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select chat_create_direct_conversation('00000000-0000-0000-0000-00000000000b') as conv \gset
select chat_create_direct_conversation('00000000-0000-0000-0000-00000000000b') = :'conv' as same_conv;

-- Regular message
insert into chat_messages (id, conversation_id, sender_id, kind, ciphertext) values
 ('01900000-0000-7000-8000-000000000001', :'conv', '00000000-0000-0000-0000-00000000000a', 'text', 'xx');
-- Not allowed: sending as someone else
\set ON_ERROR_STOP 0
insert into chat_messages (id, conversation_id, sender_id, kind) values
 ('01900000-0000-7000-8000-000000000002', :'conv', '00000000-0000-0000-0000-00000000000b', 'text');
-- Not allowed: sending a locked message with a plain insert
insert into chat_messages (id, conversation_id, sender_id, kind) values
 ('01900000-0000-7000-8000-000000000003', :'conv', '00000000-0000-0000-0000-00000000000a', 'time_capsule');
\set ON_ERROR_STOP 1
-- idempotent upsert
insert into chat_messages (id, conversation_id, sender_id, kind, ciphertext) values
 ('01900000-0000-7000-8000-000000000001', :'conv', '00000000-0000-0000-0000-00000000000a', 'text', 'xx') on conflict (id) do nothing;

-- Locked to a place (the Kaaba) + a time capsule
select chat_send_locked_message('01900000-0000-7000-8000-0000000000a1', :'conv', 'geo_locked', 'cipher', 'KEY-GEO', '{"lat":21.4225,"lng":39.8262,"radius_m":200}');
select chat_send_locked_message('01900000-0000-7000-8000-0000000000a2', :'conv', 'time_capsule', 'cipher', 'KEY-TIME', jsonb_build_object('unlock_at', now() + interval '1 hour'));
\set ON_ERROR_STOP 0
select chat_send_locked_message('01900000-0000-7000-8000-0000000000a3', :'conv', 'time_capsule', 'c', 'k', jsonb_build_object('unlock_at', now() - interval '1 hour'));
select * from chat_message_locks; -- not allowed
\set ON_ERROR_STOP 1

-- carol (not a member) sees nothing
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select count(*) as carol_sees_messages from chat_messages;
select count(*) as carol_sees_convs from chat_conversations;
select chat_can_access_topic('conv:' || :'conv') as carol_topic, chat_can_access_topic('user:00000000-0000-0000-0000-00000000000c') as own_topic, chat_can_access_topic('conv:garbage') as bad_topic;

-- bob
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select count(*) as bob_sees_messages from chat_messages;
\set ON_ERROR_STOP 0
select chat_unlock_message('01900000-0000-7000-8000-0000000000a2'); -- not yet
select chat_unlock_message('01900000-0000-7000-8000-0000000000a1', 21.4325, 39.8262); -- ~1.1 km away
\set ON_ERROR_STOP 1
select chat_unlock_message('01900000-0000-7000-8000-0000000000a1', 21.4230, 39.8265) as geo_key; -- ~60 m
select chat_mark_read(:'conv', now());
select last_read_at > 'epoch' as bob_read from chat_conversation_members where user_id = auth.uid() and conversation_id = :'conv';

-- Group
select chat_create_group('Friends', array['00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000c']::uuid[]) as grp \gset
select user_id, role from chat_conversation_members where conversation_id = :'grp' order by role;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
\set ON_ERROR_STOP 0
select chat_remove_group_member(:'grp', '00000000-0000-0000-0000-00000000000a'); -- not an admin
\set ON_ERROR_STOP 1
insert into chat_note_ops (note_id, conversation_id, author_id, ciphertext)
  select '01900000-0000-7000-8000-000000000001', :'grp', auth.uid(), 'op' where false; -- syntax check
insert into chat_reminders (user_id, message_id, conversation_id, remind_at) values
  (auth.uid(), '01900000-0000-7000-8000-000000000001', :'grp', now() - interval '1 minute');
reset role;
select chat_dispatch_due_reminders() as dispatched;
select event, topic from realtime.sent order by event, topic;
select chat_username_available('alice') as alice_free, chat_username_available('newguy') as newguy_free;

-- A booking user gets a profile when they first enter the chat (twice => no error)
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000d';
select chat_ensure_profile();
select chat_ensure_profile();
select username as booking_user_profile from chat_profiles where id = auth.uid();
reset role;
