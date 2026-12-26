import 'package:chat_them/core/language_switch.dart';
import 'package:chat_them/core/providers.dart';
import 'package:chat_them/data/models.dart';
import 'package:chat_them/l10n/app_strings.dart';
import 'package:chat_them/l10n/strings_ar.dart';
import 'package:chat_them/l10n/strings_en.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // The language names are always written in their own language
  final arabic = find.text('العربية');

  Widget app() => ProviderScope(
        child: Consumer(
          builder: (_, ref, __) => MaterialApp(
            locale: ref.watch(settingsProvider).locale,
            supportedLocales: [for (final s in AppStrings.supported) Locale(s.localeName)],
            localizationsDelegates: const [
              AppStrings.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(children: [
                  const LanguageSwitch(),
                  Text(context.s.signIn),
                  Text(Directionality.of(context).name),
                ]),
              ),
            ),
          ),
        ),
      );

  testWidgets('starts in English, and switching to Arabic flips the layout and is remembered', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('Sign in'), findsOneWidget);
    expect(find.text('ltr'), findsOneWidget);

    await tester.tap(arabic);
    await tester.pumpAndSettle();
    expect(find.text(const StringsAr().signIn), findsOneWidget);
    expect(find.text('rtl'), findsOneWidget);

    // A new start of the app reads the saved language
    final reopened = SettingsController();
    await reopened.load();
    expect(reopened.locale, const Locale('ar'));
  });

  test('an unknown saved language falls back to English', () {
    expect(AppStrings.forCode('fr'), isA<StringsEn>());
    expect(AppStrings.forCode(null), isA<StringsEn>());
  });

  test('the default "about" follows the language, a custom one stays as written', () {
    const en = StringsEn();
    const ar = StringsAr();
    Profile withAbout(String about) => Profile(id: '1', username: 'u', displayName: 'U', about: about);
    expect(withAbout(ar.defaultAbout).aboutText(en), en.defaultAbout);
    expect(withAbout(en.defaultAbout).aboutText(ar), ar.defaultAbout);
    expect(withAbout('At work').aboutText(ar), 'At work');
  });
}
