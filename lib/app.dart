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
import 'features/settings/settings_screen.dart';

/// بيخلي الراوتر يعيد حساب التحويل (redirect) لما حالة الدخول تتغير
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
      // التطبيق متصمم للموبايل، فعلى شاشة الكمبيوتر (نسخة الويب) بنخليه بعرض موبايل في النص
      // بدل ما الشات يتمط على الشاشة كلها. على الموبايل نفسه العرض أصلاً أقل من 480 فمفيش تأثير.
      builder: (context, child) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: child,
          ),
        ),
      ),
      // التطبيق عربي من اليمين للشمال
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: ref.watch(routerProvider),
    );
  }
}

/// بوابة الجلسة: بتستنى تجهيز المفاتيح والقنوات قبل ما تعرض الشاتات،
/// وبتراقب رجوع التطبيق من الخلفية علشان تفضي الطابور.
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

    return ready.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.wifi_off_rounded, size: 48),
              const SizedBox(height: 12),
              Text('حصلت مشكلة في الاتصال\n$e', textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => ref.invalidate(sessionReadyProvider(userId)),
                child: const Text('حاول تاني'),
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
        }
        return widget.child;
      },
    );
  }
}
