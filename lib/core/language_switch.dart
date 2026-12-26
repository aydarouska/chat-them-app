import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_strings.dart';
import 'providers.dart';

/// English / العربية buttons — used on the sign-in screen and in the settings.
/// Each language is written in its own name, so people find theirs whatever the current language is
class LanguageSwitch extends ConsumerWidget {
  const LanguageSwitch({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(settingsProvider.select((s) => s.locale.languageCode));
    return SegmentedButton<String>(
      showSelectedIcon: false,
      style: const ButtonStyle(visualDensity: VisualDensity.compact),
      segments: [
        for (final s in AppStrings.supported) ButtonSegment(value: s.localeName, label: Text(s.nativeName)),
      ],
      selected: {current},
      onSelectionChanged: (picked) => ref.read(settingsProvider).setLanguage(picked.first),
    );
  }
}
