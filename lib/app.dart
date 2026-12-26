import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/providers.dart';
import 'core/theme.dart';
import 'features/auth/auth_screen.dart';
import 'features/chat/chat_screen.dart';
import 'features/contacts/new_chat_screen.dart';
import 'features/contacts/new_group_screen.dart';
import 'features/exclusive/reply_later_screen.dart';
import 'features/exclusive/shared_note_screen.dart';
import 'features/group/conversation_info_screen.dart';
import 'features/home/home_screen.dart';
import 'features/safety/blocked_people_screen.dart';
import 'features/settings/settings_screen.dart';
import 'l10n/app_strings.dart';

/// Makes the router re-evaluate its redirect when the auth state changes
class _AuthListenable extends ChangeNotifier {
  _AuthListenable(Stream<AuthState> stream) {
    _sub = stream.listen((_) => notifyListeners());
  }
  late final StreamSubscription<AuthState> _sub;

  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final routerProvider = Provider<GoRouter>((ref) {
  final client = ref.watch(supabaseProvider);
  final refresh = _AuthListenable(client.auth.onAuthStateChange);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/',
    refreshListenable: refresh,
    redirect: (context, state) {
      final loggedIn = client.auth.currentSession != null;
      final atAuth = state.matchedLocation == '/auth';
      if (!loggedIn) return atAuth ? null : '/auth';
      if (atAuth) return '/';
      return null;
    },
    routes: [
      GoRoute(path: '/auth', builder: (_, __) => const AuthScreen()),
      GoRoute(
        path: '/',
        builder: (_, __) => const SessionGate(child: HomeScreen()),
        routes: [
          GoRoute(path: 'new-chat', builder: (_, __) => const NewChatScreen()),
          GoRoute(path: 'new-group', builder: (_, __) => const NewGroupScreen()),
          GoRoute(path: 'settings', builder: (_, __) => const SettingsScreen()),
          GoRoute(path: 'blocked', builder: (_, __) => const BlockedPeopleScreen()),
          GoRoute(path: 'reply-later', builder: (_, __) => const ReplyLaterScreen()),
          GoRoute(
            path: 'chat/:id',
            builder: (_, s) => ChatScreen(conversationId: s.pathParameters['id']!),
            routes: [
              GoRoute(
                path: 'info',
                builder: (_, s) => ConversationInfoScreen(conversationId: s.pathParameters['id']!),
              ),
              GoRoute(
                path: 'note/:noteId',
                builder: (_, s) => SharedNoteScreen(
                  conversationId: s.pathParameters['id']!,
                  noteId: s.pathParameters['noteId']!,
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

class ChatThemApp extends ConsumerWidget {
  const ChatThemApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Chat Them',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ThemeMode.system,
      // The app is designed for phones, so on a desktop screen (web build) we keep it phone-width and centered
      // instead of stretching the chat across the whole screen. Phones are narrower than 480 anyway, so nothing changes there.
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: child,
          ),
        ),
      ),
      // The language the user picked (English by default); the layout direction follows it on its own
      locale: ref.watch(settingsProvider.select((s) => s.locale)),
      supportedLocales: [for (final s in AppStrings.supported) Locale(s.localeName)],
      localizationsDelegates: const [
        AppStrings.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: ref.watch(routerProvider),
    );
  }
}

/// Session gate: waits for the keys and channels to be ready before showing the chats,
/// and watches for the app returning from the background to flush the outbox.
class SessionGate extends ConsumerStatefulWidget {
  const SessionGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<SessionGate> createState() => _SessionGateState();
}

class _SessionGateState extends ConsumerState<SessionGate> with WidgetsBindingObserver {
  bool _pushStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(chatServiceProvider).flushOutbox());
    }
  }

  @override
  Widget build(BuildContext context) {
    final userId = ref.watch(supabaseProvider).auth.currentUser?.id;
    if (userId == null) return const SizedBox.shrink();
    final ready = ref.watch(sessionReadyProvider(userId));
    // Notifications are written by the server, so it has to know when the language changes
    ref.listen(settingsProvider.select((s) => s.locale.languageCode), (_, code) {
      unawaited(ref.read(pushServiceProvider).saveLanguage(code));
    });

    return ready.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.wifi_off_rounded, size: 48),
              const SizedBox(height: 12),
              Text(context.s.connectionProblem(e), textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(sessionReadyProvider(userId)),
                child: Text(context.s.tryAgain),
              ),
            ]),
          ),
        ),
      ),
      data: (_) {
        if (!_pushStarted) {
          _pushStarted = true;
          final router = GoRouter.of(context);
          unawaited(ref.read(pushServiceProvider).init(onOpenConversation: (id) => router.go('/chat/$id')));
          unawaited(ref.read(pushServiceProvider).saveLanguage(ref.read(settingsProvider).locale.languageCode));
        }
        return widget.child;
      },
    );
  }
}
