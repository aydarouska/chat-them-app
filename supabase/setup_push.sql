-- =====================================================================
-- تفعيل الإشعارات (مرة واحدة بعد نشر دالة push)
-- 1) فعّل إضافتي pg_net و pg_cron من: Database > Extensions
-- 2) غيّر القيم تحت وشغّل الملف ده في SQL Editor
-- 3) حط نفس السر في متغيرات الدالة: supabase secrets set PUSH_SECRET=...
-- =====================================================================
insert into chat_private.settings (key, value) values
  ('push_url', 'https://YOUR-PROJECT-REF.supabase.co/functions/v1/push'),
  ('push_secret', 'CHANGE-ME-TO-A-LONG-RANDOM-STRING')
on conflict (key) do update set value = excluded.value;

-- لو pg_cron ماكانش مفعل وقت الـ migration، اعمل الجدولة يدوي:
-- select cron.schedule('chat-them-reminders', '* * * * *', 'select public.chat_dispatch_due_reminders();');
