import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'theme.dart';

class SettingsAuditPage extends StatefulWidget {
  const SettingsAuditPage({super.key});

  @override
  State<SettingsAuditPage> createState() => _SettingsAuditPageState();
}

class _SettingsAuditPageState extends State<SettingsAuditPage> {
  bool _loading = true;
  bool _saving = false;
  String _role = 'supervisor';
  String _userName = '';
  bool _priceEnabled = true;
  final _bossWhatsapp = TextEditingController();

  List<ItemMap> _users = [];
  List<ItemMap> _auditLogs = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final uid = supabase.auth.currentUser!.id;
      final profile =
          await supabase.from('profiles').select().eq('id', uid).maybeSingle();
      final settings = await supabase.from('app_settings').select();

      final role = '${profile?['role'] ?? 'supervisor'}';
      final isOwner = role == 'owner';

      List<ItemMap> users = [];
      List<ItemMap> logs = [];

      if (isOwner) {
        final uRows = await supabase.from('profiles').select().order('full_name');
        users = List<ItemMap>.from(uRows);

        final aRows = await supabase
            .from('audit_log')
            .select()
            .order('changed_at', ascending: false)
            .limit(100);
        logs = List<ItemMap>.from(aRows);
      }

      String boss = '';
      bool priceOn = true;
      for (final s in settings) {
        if (s['key'] == 'boss_whatsapp' && s['value'] != null) {
          boss = s['value'].toString().replaceAll(RegExp(r'[^0-9]'), '');
        }
        if (s['key'] == 'price_enabled') {
          priceOn = s['value'] != false;
        }
      }

      if (!mounted) return;
      setState(() {
        _role = role;
        _userName = '${profile?['full_name'] ?? supabase.auth.currentUser?.email ?? ''}';
        _bossWhatsapp.text = boss;
        _priceEnabled = priceOn;
        _users = users;
        _auditLogs = logs;
      });
    } catch (_) {
      if (mounted) snack(context, "Couldn't load settings.", isError: true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveSettings() async {
    setState(() => _saving = true);
    try {
      final digits = _bossWhatsapp.text.replaceAll(RegExp(r'[^0-9]'), '');
      await supabase.from('app_settings').upsert({
        'key': 'boss_whatsapp',
        'value': digits,
      });
      await supabase.from('app_settings').upsert({
        'key': 'price_enabled',
        'value': _priceEnabled,
      });
      if (mounted) snack(context, 'Settings saved');
    } catch (_) {
      if (mounted) snack(context, "Couldn't save settings.", isError: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleUserActive(ItemMap user) async {
    final next = !(user['is_active'] == true);
    try {
      await supabase.from('profiles').update({'is_active': next}).eq('id', user['id']);
      if (mounted) snack(context, next ? 'User activated' : 'User deactivated');
      await _load();
    } catch (_) {
      if (mounted) snack(context, "Couldn't update user status.", isError: true);
    }
  }

  @override
  void dispose() {
    _bossWhatsapp.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = _role == 'owner';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        actions: [
          TextButton.icon(
            onPressed: () async {
              await supabase.auth.signOut();
              if (context.mounted) context.go('/login');
            },
            icon: const Icon(LucideIcons.logOut, size: 17, color: AppColors.danger),
            label: const Text('Sign out', style: TextStyle(color: AppColors.danger)),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppSpacing.maxContentWidth),
          child: _loading
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: SkeletonList(count: 4),
                )
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: ListTile(
                        leading: const Icon(LucideIcons.userCheck, color: AppColors.brand),
                        title: Text(_userName,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text('Role: ${_role.toUpperCase()}'),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('Company & Report Settings',
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 10),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextField(
                              controller: _bossWhatsapp,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Boss WhatsApp number (digits with country code, no +)',
                                hintText: 'e.g. 923001234567',
                                prefixIcon: Icon(LucideIcons.phone, size: 18),
                              ),
                            ),
                            const SizedBox(height: 12),
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Enable material rate / price field'),
                              subtitle: const Text(
                                'Turn off if supervisors only record quantities.',
                              ),
                              value: _priceEnabled,
                              onChanged: (v) => setState(() => _priceEnabled = v),
                            ),
                            const SizedBox(height: 12),
                            ElevatedButton(
                              onPressed: _saving ? null : _saveSettings,
                              child: _saving
                                  ? const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2, color: Colors.white),
                                    )
                                  : const Text('Save settings'),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (isOwner) ...[
                      const SizedBox(height: 24),
                      Text('Team Access (Owner)',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 10),
                      Card(
                        child: Column(
                          children: [
                            for (int i = 0; i < _users.length; i++) ...[
                              if (i > 0) const Divider(),
                              ListTile(
                                title: Text(
                                  '${_users[i]['full_name'] ?? _users[i]['email'] ?? 'User'}',
                                  style: const TextStyle(fontWeight: FontWeight.w600),
                                ),
                                subtitle: Text(
                                    'Role: ${'${_users[i]['role'] ?? 'supervisor'}'.toUpperCase()}'),
                                trailing: Switch(
                                  value: _users[i]['is_active'] == true,
                                  onChanged: '${_users[i]['id']}' ==
                                          supabase.auth.currentUser?.id
                                      ? null
                                      : (_) => _toggleUserActive(_users[i]),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Text('Audit Log (Owner Only)',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 10),
                      if (_auditLogs.isEmpty)
                        const EmptyStateView(
                          icon: LucideIcons.shieldCheck,
                          title: 'No audit records yet',
                          subtitle: 'All inserts, updates, and soft-deletes appear here.',
                        )
                      else
                        Card(
                          child: Column(
                            children: [
                              for (int i = 0; i < _auditLogs.length; i++) ...[
                                if (i > 0) const Divider(),
                                ListTile(
                                  dense: true,
                                  leading: const Icon(LucideIcons.fileClock, size: 18),
                                  title: Text(
                                    '${_auditLogs[i]['action']} on ${_auditLogs[i]['table_name']}',
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text('${_auditLogs[i]['changed_at'] ?? ''}'),
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
        ),
      ),
    );
  }
}
