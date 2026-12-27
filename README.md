<div align="center">

# <img src="assets/app_icon.png" width="44" alt=""> Chat Them

**A real-time, end-to-end encrypted messenger built with Flutter & Supabase —
with geo-locked messages, time capsules and a live shared note.**

![Flutter](https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter)
![Supabase](https://img.shields.io/badge/Supabase-Realtime%20%7C%20Postgres-3ECF8E?logo=supabase)
![E2EE](https://img.shields.io/badge/E2EE-X25519%20%2B%20AES--256--GCM-5B3CC4)
![Tests](https://img.shields.io/badge/tests-41%20passing-success)
![License](https://img.shields.io/badge/license-All%20rights%20reserved-lightgrey)

[English](#english) · [العربية](#arabic) · [Setup guide (Arabic)](SETUP_AR.md)

</div>

---

<a id="english"></a>

## 🚀 Live demo

| | |
|---|---|
| 🌐 **Demo page** | **[aydarouska.github.io/chat-them-app](https://aydarouska.github.io/chat-them-app/)** |
| 🖥️ Web version | [Open in the browser](https://aydarouska.github.io/chat-them-app/app/) |
| 📱 Android app | [Download APK](https://aydarouska.github.io/chat-them-app/download/chat-them.apk) |

### Ready-made chats: nothing to set up

**Demo accounts**

| Name | Email | Password |
|---|---|---|
| Adam | `adam@demo.app` | `Demo@12345` |
| Sara | `sara@demo.app` | `Demo@12345` |

Sign in as **Adam** or **Sara**, or just tap **Try as Adam** / **Try as Sara** on the sign-in screen. In the web version and in the APK you will find three chats waiting:

| Chat | What it is |
|---|---|
| 🇬🇧 **Sara / Adam** | A finished conversation in **English**, with replies, reactions and read receipts |
| 🇪🇸 **Viaje a Madrid** | A finished group conversation in **Spanish** |
| 🇪🇬 **جرّب بالعربي** | An **Arabic** group left open for you to write in |

**Try it yourself**
1. Open the app as Adam on your phone and as Sara in the browser, and write in any of the chats: messages, "typing…" and blue ticks arrive live.
2. Tap the ✏️ button to **add a new chat or group**. The demo people (Sara, Adam, Lucía, Omar) are listed right away.
3. Or create your own account from the same screen.

The ready-made messages are protected in the database, so they are always there for the next visitor.

> **About the demo keys:** a real account's private key is created on the device and never leaves it. The four demo accounts are the only exception: they share a fixed key ([`demo_accounts.dart`](lib/core/demo_accounts.dart)) so the ready-made chats open on every device.

> The demo backend shares one Supabase project with my [booking app](https://github.com/aydarouska/booking-app). Every chat table and function is prefixed with `chat_`, so the two apps stay separate.

## Overview

Chat Them is a mobile messenger that works offline, encrypts content end to end, and adds a few tools everyday chat apps usually don't bundle together.

## ✨ Features

### Messaging core
| | |
|---|---|
| ⚡ **Live messages** | Sub-second delivery over Supabase Realtime *Broadcast-from-Database* on private channels |
| 📷 **Photos** · 🎤 **Voice notes** · 📎 **Files** | Voice notes with recorded waveform + 1x / 1.5x / 2x playback |
| ✍️ **"typing…"** | Throttled broadcast (1 event / 2.5 s, not one per keystroke) |
| ✓ ✓✓ **Delivered / Read** | Watermark receipts — per-member `last_delivered_at` / `last_read_at` instead of a row per message |
| 👥 **Groups** | Owner / admin / member roles, add & remove, "read by" list |
| 🟢 **Online / last seen** | Realtime Presence + heartbeat, with a privacy switch |
| ↩️ Replies · ❤️ Reactions · 🗑️ Delete for everyone · 🔕 Mute · 🔔 Push (FCM v1) | |
| 🛡️ **Safety** | Block people (enforced by the database), report a person or a message, delete your account and everything in it from Settings |
| 🌍 **English & Arabic** | Switch from the sign-in screen or Settings; English is the default. Dates, layout direction (LTR / RTL) and notifications follow the language |
| 📴 **Offline-first** | SQLite cache + outbox queue: open chats instantly, write offline, auto-send when back online |

### 🚀 Signature features
| Feature | How it works |
|---|---|
| 📍 **Geo-locked message** | Opens only when the recipient physically reaches a place. The content key is held by the server and released by `unlock_message()` only after a **server-side Haversine check** — no client can bypass it. |
| ⏳ **Time capsule** | Arrives now, shows a live countdown, opens on a date. Unlock is checked against **server time**, so changing the phone clock doesn't work. |
| ✍️ **Live shared note** | A checklist inside the chat that everyone edits at the same time. Built on a **CRDT (LWW-Map + Hybrid Logical Clock)** — converges without conflicts, every op end-to-end encrypted. |
| 👀 **Live typing preview** | Opt-in by *both* people: see the text as it's being typed, encrypted with an X25519-derived key. |
| 🤖 **Tone check before send** | AI (Claude) flags messages that may read as harsh and suggests a calmer rewrite. Fails open after 3 s; the user always decides. |
| ⏰ **Reply later** | Snooze any message; a `pg_cron` job pushes the reminder at the right time — even if the app is closed. |

---

## 🔐 Security model

```
sender                                              recipients
──────                                              ──────────
K = random 256-bit content key
ciphertext = AES-256-GCM(K, payload)
for each member m:
  wrapKey_m = HKDF(X25519(my_priv, m_pub), "wrap")
  keys[m]   = AES-256-GCM(wrapKey_m, K)        ──►  K = unwrap(keys[me]) → decrypt
```

- The server stores **only ciphertext + wrapped keys**. It can't read messages, images, voice notes, shared-note ops or live drafts.
- Private keys live in the Keychain / Android Keystore (`flutter_secure_storage`), never on the server.
- One encryption per message regardless of group size; only the 32-byte key wrap is repeated per member.
- **Safety number** (60 digits) for verifying there's no man in the middle.
- Push notifications contain no message content ("📷 Photo from Adam").
- Postgres **RLS on every table**, private realtime channels authorised by `realtime.messages` policies, all sensitive writes behind `SECURITY DEFINER` RPCs.
- *Trade-off, by design:* geo-locked and time-capsule messages give their content key to the server so it can enforce the lock — that's what makes them cheat-proof.

---

## 🏗️ Architecture

```mermaid
flowchart LR
  subgraph App[Flutter app]
    UI[Screens] --> C[Controllers<br/>Riverpod]
    C --> S[ChatService]
    S --> E[E2EE<br/>X25519 + AES-GCM]
    S --> L[(SQLite<br/>cache + outbox)]
  end
  subgraph Supabase
    PG[(Postgres + RLS)]
    RT[Realtime<br/>private channels]
    ST[Storage<br/>encrypted blobs]
    EF[Edge Functions<br/>push · tone-check]
    CR[pg_cron]
  end
  S -- RPC / REST --> PG
  PG -- triggers: realtime.send --> RT
  RT -- conv:id / user:id / online --> C
  S -- encrypted upload --> ST
  PG -- pg_net --> EF
  CR --> PG
  EF -- FCM v1 --> Phones((📱))
  EF -- Claude API --> AI((🤖))
```

**Realtime topics**
| Topic | Events |
|---|---|
| `conv:<id>` | `message`, `message_update`, `receipt`, `reaction`, `note_op` (from DB triggers) · `typing`, `draft` (from clients) |
| `user:<id>` | `inbox` — refreshes the chat list & marks messages delivered even when the chat is closed |
| `online` | Presence |

**Why these choices**
- **Broadcast from Database** instead of Postgres Changes: authorisation is checked once on join, not per row per subscriber — scales far better.
- **Client-generated UUIDv7** IDs: optimistic UI, natural time ordering, and idempotent retries (`upsert … ignoreDuplicates`) so a lost response never duplicates a message.
- **Watermark receipts**: O(members) instead of O(messages × members) rows.

---

## 📁 Project structure

```
lib/
├── core/          env, theme, router-wide providers, UUIDv7, formatters, shared widgets
├── l10n/          every UI text: one abstract class, one file per language (a missing text = compile error)
├── crypto/        e2ee.dart (all cryptography) · key_store.dart (secure key storage)
├── data/          models, ChatService (sync, outbox, decrypt), LocalStore (SQLite),
│                  MediaService (encrypted media), OnlineService, PushService
└── features/
    ├── auth/      sign in / sign up
    ├── home/      chat list
    ├── contacts/  new chat, new group
    ├── chat/      chat screen, controller, bubbles, composer, voice player
    ├── group/     conversation info, members & roles, safety number
    ├── exclusive/ geo lock, time capsule, CRDT shared note, tone check, reply later
    └── settings/
supabase/
├── migrations/    schema · RLS + RPCs · realtime triggers, storage, push, cron
├── functions/     push (FCM v1) · delete-account · tone-check (Claude)
├── seed_demo.sql, seed_demo_messages.sql   demo people and the ready-made chats
└── tests/         Postgres stubs + permission scenario (runs in CI)
test/              E2EE · CRDT · SQLite outbox · UUIDv7 · parsers
tool/              build_demo_seed.dart writes the encrypted demo chats
load-test/         k6 realtime load test (200 virtual users, target p95 < 300 ms)
```

---

## 🚀 Getting started

**Requirements:** Flutter 3.47+ (`flutter upgrade`), a free Supabase project.

```bash
# 1. Database — run every file in supabase/migrations/ in order
#    (Supabase Dashboard → SQL Editor), or with the CLI:
supabase link --project-ref <ref> && supabase db push

# 2. Keys
cp env.example.json env.json      # fill SUPABASE_URL + SUPABASE_ANON_KEY

# 3. Run
flutter pub get
flutter run --dart-define-from-file=env.json
```

**Optional extras**
| Feature | Setup |
|---|---|
| 🤖 Tone check | `supabase functions deploy tone-check` · `supabase secrets set ANTHROPIC_API_KEY=...` |
| 🔔 Push | Create a Firebase project · put `google-services.json` in `android/app/` and the iOS values in `env.json` (both git-ignored) · deploy the `push` function with `--no-verify-jwt` · add the service account as the `FCM_SERVICE_ACCOUNT` secret · run `supabase/setup_push.sql` |
| 🗑️ Account deletion | Deploy the `delete-account` function |
| 🍎 iOS notifications | Needs an Apple developer account: upload an APNs key in Firebase → Cloud Messaging |
| ⏰ Reply-later push | Enable `pg_cron` + `pg_net` extensions (Dashboard → Database → Extensions) |

Everything else (chat, media, E2EE, groups, geo/time locks, shared notes, live typing) works with just step 1–3.

---

## 🧪 Tests

```bash
flutter test          # 41 tests: crypto, languages, CRDT convergence, outbox, UUIDv7, parsers
flutter analyze       # zero issues
```
CI (GitHub Actions — `.github/workflows/ci.yml`) also applies every migration to a real Postgres 16 and runs a permission scenario: non-members can't read, users can't impersonate, time capsules refuse early unlocks, geo locks refuse at 912 m and open at 60 m.

**Load test:** `k6 run -e SUPABASE_URL=... -e ANON_KEY=... -e ACCESS_TOKEN=... -e CONV_ID=... load-test/realtime_typing.js`

---

## 🗺️ Roadmap
- Multi-device keys (per-device identity + key fan-out)
- Voice & video calls (WebRTC / LiveKit)
- Disappearing messages
- Message search over the local encrypted cache

---

## 📄 License
All rights reserved. The code is public for portfolio and evaluation purposes only; see [LICENSE](LICENSE).

---

<a id="arabic"></a>

<div dir="rtl">

## 🇪🇬 بالعربي

### جرّبه أونلاين

- **صفحة التجربة:** [aydarouska.github.io/chat-them-app](https://aydarouska.github.io/chat-them-app/)
- **نسخة الويب:** [افتحها من المتصفح](https://aydarouska.github.io/chat-them-app/app/)
- **تطبيق أندرويد:** [حمّل الـ APK](https://aydarouska.github.io/chat-them-app/download/chat-them.apk)
- **شاتات جاهزة:** ادخل بحساب آدم أو سارة من الجدول اللي تحت، أو دوس **Try as Adam** أو **Try as Sara**، هتلاقي شات كامل بالإنجليزي، وجروب كامل بالأسباني، وجروب بالعربي مفتوح تجرّب فيه بنفسك. موجودين في الويب وفي الـ APK.
- **ضيف شات جديد:** من زرار ✏️ اختار أي حد من اللي ظاهرين أو اعمل جروب. افتح آدم على الموبايل وسارة من المتصفح، والرسايل هتوصل لايف.
- الرسايل الجاهزة محمية في الداتابيز، فبتفضل موجودة لكل اللي بيجرّب.
- الداتابيز موجودة جوه نفس مشروع Supabase بتاع [تطبيق الحجز](https://github.com/aydarouska/booking-app). كل جداول ودوال الشات بتبدأ بـ `chat_` علشان التطبيقين يفضلوا منفصلين.

**حسابات التجربة**

| الاسم | الإيميل | الباسورد |
|---|---|---|
| آدم | `adam@demo.app` | `Demo@12345` |
| سارة | `sara@demo.app` | `Demo@12345` |

### المشروع ده بتاع إيه؟

**Chat Them** تطبيق شات للموبايل زي واتساب، معمول بـ Flutter و Supabase. الرسايل متشفرة من الطرف للطرف، يعني السيرفر بيخزنها ومش بيقدر يقراها (ما عدا الرسالة اللي بمكان والكبسولة الزمنية، لأن السيرفر هو اللي بيفتحها في وقتها).

### فيه إيه؟

- رسايل لحظية، وصور، وفويس نوت، وملفات.
- جروبات بصلاحيات (مالك، أدمن، عضو).
- علامة وصلت واتقرت، و"بيكتب..."، وآخر ظهور.
- عربي وإنجليزي: الإنجليزي هو الافتراضي، وتقدر تغيّر اللغة من شاشة الدخول أو الإعدادات، والاتجاه والتواريخ والإشعارات بتتغير معاها.
- شغال من غير نت، والرسايل بتتبعت لوحدها أول ما النت يرجع.

### الحاجات المميزة

- 📍 **رسالة بمكان:** ماتتفتحش غير لما اللي مستلمها يوصل المكان.
- ⏳ **كبسولة زمنية:** بتوصل دلوقتي وتتفتح في معاد محدد.
- ✍️ **ورقة مشتركة:** قايمة جوه الشات الكل بيعدّل فيها في نفس الوقت.
- 👀 **شوف وهو بيكتب:** لازم الطرفين يوافقوا.
- 🤖 **فحص النبرة:** بينبهك لو رسالتك ممكن تتفهم إنها حادة.
- ⏰ **ارد بعدين:** بيفكّرك بالرسالة.

### إزاي تشغّله؟

</div>

```bash
cp env.example.json env.json      # حط رابط ومفتاح Supabase
flutter pub get
flutter run --dart-define-from-file=env.json
```

<div dir="rtl">

قبلها لازم تشغّل ملفات قاعدة البيانات. الخطوات كلها بالتفصيل في [SETUP_AR.md](SETUP_AR.md).

</div>
