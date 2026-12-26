import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/providers.dart';
import '../../core/widgets.dart';
import '../../data/models.dart';
import '../../core/demo_accounts.dart';
import '../../core/language_switch.dart';
import '../../l10n/app_strings.dart';
import '../home/chat_list_controller.dart';

/// Settings: profile, language, privacy, tone check, sign out
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  Profile? _me;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final me = await ref.read(chatServiceProvider).fetchProfiles([ref.read(chatServiceProvider).myId], refresh: true);
    if (mounted) setState(() => _me = me.values.first);
  }

  /// The demo accounts are shared by all visitors, so their name and photo stay fixed
  bool _demoLocked() {
    if (!DemoAccounts.isDemo(ref.read(chatServiceProvider).myId)) return false;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.s.demoProfileFixed)));
    return true;
  }

  Future<void> _editField(String label, String column, String current) async {
    if (_demoLocked()) return;
    final c = TextEditingController(text: current);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: TextField(controller: c, autofocus: true, maxLength: column == 'about' ? 140 : 40),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(context.s.cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(context.s.save)),
        ],
      ),
    );
    if (v == null) return;
    await ref.read(chatServiceProvider).updateMyProfile({column: v});
    await _reload();
  }

  Future<void> _changeAvatar() async {
    if (_demoLocked()) return;
    final x =
        await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 512, maxHeight: 512, imageQuality: 85);
    if (x == null) return;
    final client = ref.read(supabaseProvider);
    final uid = client.auth.currentUser!.id;
    // A new file name every time so the old cache doesn't keep showing the old picture
    final path = '$uid/${DateTime.now().millisecondsSinceEpoch}.jpg';
    await client.storage.from('chat-avatars').uploadBinary(
          path,
          await x.readAsBytes(),
          fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true),
        );
    final url = client.storage.from('chat-avatars').getPublicUrl(path);
    await ref.read(chatServiceProvider).updateMyProfile({'avatar_url': url});
    await _reload();
  }

  Future<void> _logout() async {
    final uid = ref.read(chatServiceProvider).myId;
    await ref.read(pushServiceProvider).clearToken();
    // Close the channels and clear the current user's state so nothing leaks to the next account
    ref.invalidate(sessionReadyProvider(uid));
    ref.invalidate(chatListProvider);
    await ref.read(supabaseProvider).auth.signOut();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final me = _me;
    return Scaffold(
      appBar: AppBar(title: Text(context.s.settings)),
      body: me == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(children: [
              const SizedBox(height: 20),
              Center(
                child: GestureDetector(
                  onTap: _changeAvatar,
                  child: Stack(children: [
                    Avatar(name: me.name, url: me.avatarUrl, radius: 52),
                    const PositionedDirectional(
                      end: 0,
                      bottom: 0,
                      child: CircleAvatar(radius: 16, child: Icon(Icons.camera_alt_rounded, size: 16)),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              Center(child: Text(me.handle)),
              const SizedBox(height: 12),
              ListTile(
                leading: const Icon(Icons.person_outline),
                title: Text(context.s.name),
                subtitle: Text(me.name),
                onTap: () => _editField(context.s.name, 'display_name', me.displayName),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: Text(context.s.about),
                subtitle: Text(me.aboutText(context.s)),
                onTap: () => _editField(context.s.about, 'about', me.aboutText(context.s)),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.language_rounded),
                title: Text(context.s.language),
                trailing: const LanguageSwitch(),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.visibility_outlined),
                title: Text(context.s.showOnline),
                subtitle: Text(context.s.showOnlineHint),
                value: me.showLastSeen,
                onChanged: (v) async {
                  await ref.read(chatServiceProvider).updateMyProfile({'show_last_seen': v});
                  await ref.read(onlineProvider).start(announce: v);
                  await _reload();
                },
              ),
              SwitchListTile(
                secondary: const Text('🤖', style: TextStyle(fontSize: 22)),
                title: Text(context.s.toneCheck),
                subtitle: Text(context.s.toneCheckHint),
                value: settings.toneCheck,
                onChanged: settings.setToneCheck,
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.lock_outline_rounded),
                title: Text(context.s.encryption),
                subtitle: Text(context.s.encryptionHint),
              ),
              ListTile(
                leading: const Icon(Icons.logout_rounded, color: Colors.redAccent),
                title: Text(context.s.signOut, style: const TextStyle(color: Colors.redAccent)),
                onTap: _logout,
              ),
              const SizedBox(height: 24),
              const Center(child: Text('Chat Them v1.0.0', style: TextStyle(fontSize: 12))),
              const SizedBox(height: 24),
            ]),
    );
  }
}
