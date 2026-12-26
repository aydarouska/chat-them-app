import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import '../../core/theme.dart';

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
          _snack('اسم المستخدم ده محجوز، جرب اسم تاني');
          return;
        }
        final res = await auth.signUp(
          email: _email.text.trim(),
          password: _password.text,
          // The chat_handle_new_user trigger reads this data and creates the profile from it
          data: {'username': username, 'display_name': _name.text.trim()},
        );
        if (res.session == null) {
          _snack('بعتنالك إيميل تأكيد — أكّد وبعدين ادخل 📩');
          setState(() => _signUp = false);
        }
      } else {
        await auth.signInWithPassword(email: _email.text.trim(), password: _password.text);
      }
    } on AuthException catch (e) {
      _snack(_translate(e.message));
    } catch (e) {
      _snack('حصلت مشكلة: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// One-tap sign-in with a demo account — so people trying the app from the portfolio
  /// don't need to create an account and confirm an email. Both accounts (Ahmed and Sara) are created in the database
  /// by supabase/seed_demo.sql, and their password is published on purpose on the demo page and in the README.
  /// The idea: open the app twice (e.g. phone + browser), sign in with one account in each, and chat between them.
  Future<void> _demoLogin({required bool second}) async {
    _email.text = second ? 'sara@demo.app' : 'ahmed@demo.app';
    _password.text = 'Demo@12345';
    // If the form is in sign-up mode, switch it back to sign-in so _submit calls signIn rather than signUp
    setState(() => _signUp = false);
    await _submit();
  }

  /// Translate the most common error messages to Egyptian Arabic
  String _translate(String m) {
    if (m.contains('Invalid login')) return 'الإيميل أو الباسورد غلط';
    if (m.contains('already registered')) return 'الإيميل ده عنده حساب بالفعل';
    if (m.contains('Email not confirmed')) return 'أكّد الإيميل الأول';
    return m;
  }

  void _snack(String m) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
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
                    Text('شات لحظي متشفر من طرف لطرف 🔒',
                        textAlign: TextAlign.center, style: TextStyle(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 32),
                    if (_signUp) ...[
                      TextFormField(
                        controller: _name,
                        decoration: const InputDecoration(labelText: 'اسمك', prefixIcon: Icon(Icons.person_outline)),
                        validator: (v) => (v ?? '').trim().isEmpty ? 'اكتب اسمك' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _username,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                            labelText: 'اسم المستخدم (إنجليزي)', prefixIcon: Icon(Icons.alternate_email)),
                        // Same rule as the database: lowercase letters, digits and _, 3 to 24 characters
                        validator: (v) => RegExp(r'^[a-z0-9_]{3,24}$').hasMatch((v ?? '').trim().toLowerCase())
                            ? null
                            : 'من 3 لـ 24 حرف: إنجليزي صغير وأرقام و _',
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      textDirection: TextDirection.ltr,
                      decoration: const InputDecoration(labelText: 'الإيميل', prefixIcon: Icon(Icons.mail_outline)),
                      validator: (v) => (v ?? '').contains('@') ? null : 'إيميل مش صحيح',
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      obscureText: _obscure,
                      textDirection: TextDirection.ltr,
                      decoration: InputDecoration(
                        labelText: 'الباسورد',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_obscure ? Icons.visibility_off : Icons.visibility),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      validator: (v) => (v ?? '').length >= 8 ? null : '8 حروف على الأقل',
                      onFieldSubmitted: (_) => _submit(),
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_signUp ? 'اعمل حساب' : 'ادخل'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy ? null : () => setState(() => _signUp = !_signUp),
                      child: Text(_signUp ? 'عندك حساب؟ ادخل' : 'جديد هنا؟ اعمل حساب'),
                    ),
                    const SizedBox(height: 8),
                    const Divider(),
                    Text('أو جرّب على طول بحساب تجريبي (افتح حساب في جهاز والتاني في جهاز تاني واتكلموا)',
                        textAlign: TextAlign.center, style: TextStyle(color: scheme.outline)),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : () => _demoLogin(second: false),
                          icon: const Icon(Icons.person),
                          label: const Text('جرّب كـ أحمد'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : () => _demoLogin(second: true),
                          icon: const Icon(Icons.person_outline),
                          label: const Text('جرّب كـ سارة'),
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
