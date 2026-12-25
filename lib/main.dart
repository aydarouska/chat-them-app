import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app.dart';
import 'core/env.dart';
import 'core/providers.dart';
import 'data/local_store.dart';

/// نقطة البداية:
/// 1) تجهيز تنسيق التواريخ بالعربي
/// 2) تشغيل Supabase (لو المفاتيح موجودة)
/// 3) فتح الداتابيز المحلية
/// 4) تشغيل التطبيق
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar');

  if (!Env.isConfigured) {
    runApp(const _MissingEnvApp());
    return;
  }

  await Supabase.initialize(
    url: Env.supabaseUrl,
    anonKey: Env.supabaseAnonKey,
    // تطبيق الحجز على نفس مشروع Supabase ونفس الدومين (github.io)، والاسم الافتراضي لمكان حفظ الدخول
    // بيتعمل من اسم المشروع، يعني التطبيقين هيقروا نفس الجلسة واللي داخل الحجز يلاقي نفسه داخل الشات بحسابه.
    // فبندي الشات اسم خاص بيه علشان كل تطبيق يفضل بدخوله لوحده
    authOptions: FlutterAuthClientOptions(
      localStorage: SharedPreferencesLocalStorage(persistSessionKey: 'chat_them_session'),
    ),
  );
  // على الويب (نسخة التجربة في البورتفوليو) مفيش SQLite جوه المتصفح،
  // فبنستخدم نسخة SQLite متحولة لـ WebAssembly (ملفي sqlite3.wasm و sqflite_sw.js في فولدر web)
  // ونديها اسم ملف بس من غير مسار، لأن المتصفح مالوش فولدرات
  final local = kIsWeb
      ? await LocalStore.open(path: 'chat_them.db', factory: databaseFactoryFfiWeb)
      : await LocalStore.open();

  runApp(ProviderScope(
    overrides: [localStoreProvider.overrideWithValue(local)],
    child: const ChatThemApp(),
  ));
}

/// شاشة بتظهر للمطور لو نسي يحط ملف env.json
class _MissingEnvApp extends StatelessWidget {
  const _MissingEnvApp();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'مفاتيح Supabase مش موجودة.\n\n'
                'اعمل نسخة من env.example.json باسم env.json وحط فيها المفاتيح، وشغّل:\n'
                'flutter run --dart-define-from-file=env.json',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
