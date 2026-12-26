-- =====================================================================
-- Turn notifications on (once, after deploying the push function)
-- 1) Enable the pg_net and pg_cron extensions from: Database > Extensions
-- 2) Change the project ref below and run this file in the SQL Editor
-- 3) Add the Firebase service account to the function: Edge Functions > Secrets > FCM_SERVICE_ACCOUNT
-- =====================================================================
insert into chat_private.settings (key, value)
values ('push_url', 'https://YOUR-PROJECT-REF.supabase.co/functions/v1/push')
on conflict (key) do update set value = excluded.value;

-- If pg_cron wasn't enabled when the migration ran, create the schedule manually:
-- select cron.schedule('chat-them-reminders', '* * * * *', 'select public.chat_dispatch_due_reminders();');
