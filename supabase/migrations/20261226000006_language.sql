-- =====================================================================
-- App language (English / Arabic)
-- =====================================================================

-- The language each user picked in the app. The server needs it for one thing only:
-- writing the notification text in that person's language.
alter table public.chat_profiles
  add column if not exists language text not null default 'en' check (language in ('en', 'ar'));

-- English is the app's default language, so the default "about" of new accounts is English too.
-- Older accounts keep the Arabic default; the app recognises both and shows it in the current language.
alter table public.chat_profiles alter column about set default 'Available on Chat Them';
