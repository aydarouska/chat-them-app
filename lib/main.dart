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
import 'l10n/app_strings.dart';

/// Entry point:
/// 1) Set up date formatting for every supported language
/// 2) Start Supabase (if the keys are present)
/// 3) Open the local database
/// 4) Load the saved settings, so the first frame is already in the user's language
/// 5) Run the app
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  for (final s in AppStrings.supported) {
    await initializeDateFormatting(s.localeName);
  }

  if (!Env.isConfigured) {
    runApp(const _MissingEnvApp());
    return;
  }

  await Supabase.initialize(
    url: Env.supabaseUrl,
    anonKey: Env.supabaseAnonKey,
    // The booking app is on the same Supabase project and the same domain (github.io), and the default name
    // of the session storage comes from the project, so both apps would share one session and sign each other in.
    // Giving the chat its own name keeps each app's sign-in separate
    authOptions: FlutterAuthClientOptions(
      localStorage: SharedPreferencesLocalStorage(persistSessionKey: 'chat_them_session'),
    ),
  );
  // On the web (the portfolio demo) there is no SQLite in the browser,
  // so we use a SQLite build compiled to WebAssembly (sqlite3.wasm and sqflite_sw.js in the web folder)
  // and give it just a file name with no path, because the browser has no folders
  final local =
      kIsWeb ? await LocalStore.open(path: 'chat_them.db', factory: databaseFactoryFfiWeb) : await LocalStore.open();

  final settings = SettingsController();
  await settings.load();

  runApp(ProviderScope(
    overrides: [
      localStoreProvider.overrideWithValue(local),
      settingsProvider.overrideWith((_) => settings),
    ],
    child: const ChatThemApp(),
  ));
}

/// Shown to the developer if they forgot to add env.json
class _MissingEnvApp extends StatelessWidget {
  const _MissingEnvApp();

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'The Supabase keys are missing.\n\n'
              'Copy env.example.json to env.json, add your keys, then run:\n'
              'flutter run --dart-define-from-file=env.json',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}
