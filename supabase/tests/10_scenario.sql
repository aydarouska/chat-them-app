-- سيناريو اختبار كامل: محادثة فردية، صلاحيات RLS، رسايل مقفولة بمكان وبوقت، جروب، تذكيرات
-- كل سطر فيه ON_ERROR_STOP 0 معناه إننا "متوقعين" خطأ (اختبار إن الحماية شغالة)
\set ON_ERROR_STOP 1
-- 3 مستخدمين
insert into auth.users values
 ('00000000-0000-0000-0000-00000000000a', '{"username":"alice","display_name":"Alice"}'),
 ('00000000-0000-0000-0000-00000000000b', '{"username":"bob"}'),
 ('00000000-0000-0000-0000-00000000000c', '{}');
select username, display_name from profiles order by username;

-- alice تفتح شات مع bob (مرتين => نفس المحادثة)
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000a';
select create_direct_conversation('00000000-0000-0000-0000-00000000000b') as conv \gset
select create_direct_conversation('00000000-0000-0000-0000-00000000000b') = :'conv' as same_conv;

-- رسالة عادية
insert into messages (id, conversation_id, sender_id, kind, ciphertext) values
 ('01900000-0000-7000-8000-000000000001', :'conv', '00000000-0000-0000-0000-00000000000a', 'text', 'xx');
-- ممنوع ابعت باسم حد تاني
\set ON_ERROR_STOP 0
insert into messages (id, conversation_id, sender_id, kind) values
 ('01900000-0000-7000-8000-000000000002', :'conv', '00000000-0000-0000-0000-00000000000b', 'text');
-- ممنوع ابعت مقفولة بالـ insert العادي
insert into messages (id, conversation_id, sender_id, kind) values
 ('01900000-0000-7000-8000-000000000003', :'conv', '00000000-0000-0000-0000-00000000000a', 'time_capsule');
\set ON_ERROR_STOP 1
-- idempotent upsert
insert into messages (id, conversation_id, sender_id, kind, ciphertext) values
 ('01900000-0000-7000-8000-000000000001', :'conv', '00000000-0000-0000-0000-00000000000a', 'text', 'xx') on conflict (id) do nothing;

-- مقفولة بمكان (الكعبة) + كبسولة
select send_locked_message('01900000-0000-7000-8000-0000000000a1', :'conv', 'geo_locked', 'cipher', 'KEY-GEO', '{"lat":21.4225,"lng":39.8262,"radius_m":200}');
select send_locked_message('01900000-0000-7000-8000-0000000000a2', :'conv', 'time_capsule', 'cipher', 'KEY-TIME', jsonb_build_object('unlock_at', now() + interval '1 hour'));
\set ON_ERROR_STOP 0
select send_locked_message('01900000-0000-7000-8000-0000000000a3', :'conv', 'time_capsule', 'c', 'k', jsonb_build_object('unlock_at', now() - interval '1 hour'));
select * from message_locks; -- ممنوع
\set ON_ERROR_STOP 1

-- carol (مش عضو) مش شايفة حاجة
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
select count(*) as carol_sees_messages from messages;
select count(*) as carol_sees_convs from conversations;
select can_access_topic('conv:' || :'conv') as carol_topic, can_access_topic('user:00000000-0000-0000-0000-00000000000c') as own_topic, can_access_topic('conv:garbage') as bad_topic;

-- bob
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000b';
select count(*) as bob_sees_messages from messages;
\set ON_ERROR_STOP 0
select unlock_message('01900000-0000-7000-8000-0000000000a2'); -- لسه
select unlock_message('01900000-0000-7000-8000-0000000000a1', 21.4325, 39.8262); -- ~1.1 كم بعيد
\set ON_ERROR_STOP 1
select unlock_message('01900000-0000-7000-8000-0000000000a1', 21.4230, 39.8265) as geo_key; -- ~60م
select mark_read(:'conv', now());
select last_read_at > 'epoch' as bob_read from conversation_members where user_id = auth.uid() and conversation_id = :'conv';

-- جروب
select create_group('الشلة', array['00000000-0000-0000-0000-00000000000a','00000000-0000-0000-0000-00000000000c']::uuid[]) as grp \gset
select user_id, role from conversation_members where conversation_id = :'grp' order by role;
set request.jwt.claim.sub = '00000000-0000-0000-0000-00000000000c';
\set ON_ERROR_STOP 0
select remove_group_member(:'grp', '00000000-0000-0000-0000-00000000000a'); -- مش أدمن
\set ON_ERROR_STOP 1
insert into note_ops (note_id, conversation_id, author_id, ciphertext)
  select '01900000-0000-7000-8000-000000000001', :'grp', auth.uid(), 'op' where false; -- syntax check
insert into reminders (user_id, message_id, conversation_id, remind_at) values
  (auth.uid(), '01900000-0000-7000-8000-000000000001', :'grp', now() - interval '1 minute');
reset role;
select dispatch_due_reminders() as dispatched;
select event, topic from realtime.sent order by event, topic;
select username_available('alice') as alice_free, username_available('newguy') as newguy_free;
