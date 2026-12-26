# دليل تشغيل Chat Them 🇪🇬

## المطلوب
- Flutter نسخة **3.47 أو أحدث**. لو عندك نسخة أقدم: `flutter upgrade`
- حساب Supabase مجاني

---

## 1) الداتابيز (5 دقايق)
1. اعمل مشروع جديد على [supabase.com](https://supabase.com)
2. من القايمة الشمال: **SQL Editor** ← **New query**
3. انسخ محتوى الملفات دي **بالترتيب**، وشغّل كل واحد لوحده (Run):
   - `supabase/migrations/20261206000001_schema.sql`
   - `supabase/migrations/20261206000002_security_and_rpc.sql`
   - `supabase/migrations/20261206000003_realtime_storage_push.sql`
   - `supabase/migrations/20261218000004_harden_function_grants.sql`
   - `supabase/migrations/20261225000005_ensure_profile.sql`
   - `supabase/migrations/20261226000006_language.sql`

   > كل الجداول والدوال بتبدأ بـ `chat_`، فينفع تشغّلهم جوه مشروع Supabase فيه تطبيق تاني من غير ما يتعارضوا.
4. (اختياري) لو عايز حسابات وشاتات التجربة: شغّل `supabase/seed_demo.sql` وبعده `supabase/seed_demo_messages.sql`
5. من **Authentication ← Sign In / Providers ← Email**: لو عايز تجرب بسرعة اقفل **Confirm email**

## 2) المفاتيح
1. من **Project Settings ← API** خد: `Project URL` و `anon public key`
2. في فولدر المشروع اعمل نسخة من `env.example.json` وسميها `env.json`، وحط فيها المفتاحين

> ملف `env.json` متضاف في `.gitignore` يعني مش هيترفع على GitHub.

## 3) التشغيل
```bash
flutter pub get
flutter run --dart-define-from-file=env.json
```
اعمل حسابين (على موبايلين أو موبايل + محاكي) وابدأ شات بينهم.

---

## حاجات اختيارية

### 🤖 فحص النبرة
```bash
supabase functions deploy tone-check
supabase secrets set ANTHROPIC_API_KEY=مفتاحك
```
من غيرها التطبيق شغال عادي والرسايل بتتبعت من غير فحص.

### 🔔 الإشعارات
1. `dart pub global activate flutterfire_cli` ثم `flutterfire configure` (بيضيف ملفات Firebase للمشروع)
2. من Firebase Console: **Project settings ← Service accounts ← Generate new private key** (ملف JSON)
3. ```bash
   supabase functions deploy push --no-verify-jwt
   supabase secrets set FCM_SERVICE_ACCOUNT="$(cat service-account.json)" PUSH_SECRET=سر-طويل-عشوائي
   ```
4. من **Database ← Extensions** فعّل `pg_net` و `pg_cron`
5. افتح `supabase/setup_push.sql` وغيّر الرابط والسر (نفس السر اللي فوق) وشغّله في SQL Editor

---

## شرح الميزات الحصرية بسرعة
| الميزة | إزاي تجربها |
|---|---|
| 📍 رسالة بمكان | زرار ➕ ← رسالة بمكان ← الصق لينك جوجل ماب أو دوس "موقعي" |
| ⏳ كبسولة زمنية | زرار ➕ ← كبسولة زمنية ← جرب "بعد ساعة" |
| ✍️ ورقة مشتركة | زرار ➕ ← ورقة مشتركة ← افتحها من الموبايلين واكتب في نفس الوقت |
| 👀 شوف وهو بيكتب | أيقونة العين فوق في الشات — لازم الاتنين يشغلوها |
| 🤖 فحص النبرة | اكتب رسالة عصبية وابعتها 😄 (بيتقفل من الإعدادات) |
| ⏰ ارد بعدين | دوس مطوّل على رسالة ← ارد بعدين |

## التستات
```bash
flutter test
```

## الـ CI على GitHub
الملف موجود في `.github/workflows/ci.yml`، فمع كل push هيتعمل تحليل للكود وتستات وتجربة الـ SQL على Postgres حقيقي.
