import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/demo_accounts.dart';
import '../../core/env.dart';
import '../../core/language_switch.dart';
import '../../l10n/app_strings.dart';

/// Sign-in and sign-up screen (email + password)
class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _username = TextEditingController();
  final _name = TextEditingController();
  bool _signUp = false;
  bool _busy = false;
  bool _obscure = true;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _username.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final auth = ref.read(supabaseProvider).auth;
    try {
      if (_signUp) {
        final username = _username.text.trim().toLowerCase();
        final available =
            await ref.read(supabaseProvider).rpc('chat_username_available', params: {'p_username': username}) as bool;
        if (!available) {
          _snack((s) => s.usernameTaken);
          return;
        }
        final res = await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          // The chat_handle_new_user trigger reads this data and creates the profile from it
          data: {'username': username, 'display_name': _name.text.trim()},
        );
        if (res.session == null) {
          _snack((s) => s.confirmationSent);
          setState(() => _signUp = false);
        }
      } else {
        await auth.signInWithPassword(email: _email.text.trim(), password: _password.text);
      }
    } on AuthException catch (e) {
      _snack((s) => _translate(e.message, s));
    } catch (e) {
      _snack((s) => s.somethingWentWrong(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// One-tap sign-in with a demo account — so people trying the app from the portfolio
  /// don't need to create an account and confirm an email. Both accounts (Adam and Sara) are created in the database
  /// by supabase/seed_demo.sql, and their password is published on purpose on the demo page and in the README.
  /// The idea: open the app twice (e.g. phone + browser), sign in with one account in each, and chat between them.
  Future<void> _demoLogin({required bool second}) async {
    _email.text = (second ? DemoAccounts.sara : DemoAccounts.adam).email;
    _password.text = DemoAccounts.password;
    // If the form is in sign-up mode, switch it back to sign-in so _submit calls signIn rather than signUp
    setState(() => _signUp = false);
    await _submit();
  }

  /// Turn the most common server errors into a clear message in the app's language
  String _translate(String m, AppStrings s) {
    if (m.contains('Invalid login')) return s.wrongCredentials;
    if (m.contains('already registered')) return s.alreadyRegistered;
    if (m.contains('Email not confirmed')) return s.emailNotConfirmed;
    return m;
  }

  /// Short message at the bottom of the screen; [text] picks it from the current language's texts
  void _snack(String Function(AppStrings s) text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text(context.s))));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Center(child: LanguageSwitch()),
                    const SizedBox(height: 24),
                    Container(
                      width: 84,
                      height: 84,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(colors: [AppTheme.seed, AppTheme.accent]),
                        boxShadow: [BoxShadow(color: AppTheme.seed.withValues(alpha: 0.35), blurRadius: 24)],
                      ),
                      child: const Icon(Icons.forum_rounded, color: Colors.white, size: 42),
                    ),
                    const SizedBox(height: 16),
                    Text('Chat Them',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(context.s.tagline,
                        textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 32),
                    if (_signUp) ...[
                      TextFormField(
                        controller: _name,
                        decoration: InputDecoration(
                            labelText: context.s.yourName, prefixIcon: const Icon(Icons.person_outline)),
                        validator: (v) => (v ?? '').trim().isEmpty ? context.s.enterYourName : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _username,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                            labelText: context.s.usernameLabel, prefixIcon: const Icon(Icons.alternate_email)),
                        // Same rule as the database: lowercase letters, digits and _, 3 to 24 characters
                        validator: (v) => RegExp(r'^[a-z0-9_]{3,24}$').hasMatch((v ?? '').trim().toLowerCase())
                            ? null
                            : context.s.usernameRule,
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      decoration:
                          InputDecoration(labelText: context.s.email, prefixIcon: const Icon(Icons.mail_outline)),
                      validator: (v) => (v ?? '').contains('@') ? null : context.s.invalidEmail,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: context.s.password,
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v ?? '').length >= 8 ? null : context.s.passwordRule,
                      onFieldSubmitted: (_) => _submit(),
                    ),
                    if (_signUp) ...[
                      const SizedBox(height: 12),
                      Text(context.s.agreeToTerms,
                          textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
                      TextButton(
                        onPressed: () => launchUrl(Uri.parse(Env.privacyUrl), mode: LaunchMode.externalApplication),
                        child: Text(context.s.privacyPolicy),
                      ),
                    ],
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_signUp ? context.s.createAccount : context.s.signIn),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy ? null : () => setState(() => _signUp = !_signUp),
                      child: Text(_signUp ? context.s.haveAccount : context.s.noAccount),
                    ),
                    const SizedBox(height: 8),
                    const Divider(),
                    Text(context.s.demoHint, textAlign: TextAlign.center, style: TextStyle(color: scheme.outline)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : () => _demoLogin(second: false),
                          icon: const Icon(Icons.person),
                          label: Text(context.s.tryAsAdam),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : () => _demoLogin(second: true),
                          icon: const Icon(Icons.person_outline),
                          label: Text(context.s.tryAsSara),
                        ),
                      ),
                    ]),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
