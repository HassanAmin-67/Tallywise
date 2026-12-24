import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app_lock.dart';
import '../core/brand.dart';
import '../core/money.dart';
import '../data/database.dart';
import '../providers.dart';
import '../services.dart';
import 'account_page.dart';
import 'backup_page.dart';
import 'budget_page.dart';
import 'category_page.dart';
import 'common.dart';
import 'debt_page.dart';
import 'recurring_page.dart';
import 'setup_page.dart';

class MorePage extends ConsumerWidget {
  const MorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    void open(Widget page) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));
    Widget item(IconData icon, String title, Widget page) =>
        ListTile(leading: Icon(icon), title: Text(title), onTap: () => open(page));
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 48),
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            leading: const LogoTile(size: 56),
            title: Text(ref.watch(userNameProvider), style: Theme.of(context).textTheme.titleLarge),
            subtitle: const Text('$appName $appVersion'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => open(const NamePage()),
          ),
          item(Icons.handshake_outlined, 'Debts', const DebtsPage()),
          item(Icons.savings_outlined, 'Budgets', const BudgetsPage()),
          item(Icons.event_repeat, 'Repeating entries', const RecurringPage()),
          item(Icons.account_balance_wallet_outlined, 'Accounts', const AccountsPage()),
          item(Icons.category_outlined, 'Categories', const CategoriesPage()),
          const Divider(),
          item(Icons.cloud_upload_outlined, 'Backup and export', const BackupPage()),
          const _ReminderTile(),
          const _AppLockSwitch(),
          ListTile(
            leading: const Icon(Icons.currency_exchange),
            title: const Text('Currency'),
            subtitle: Text('${currency.name} (${currency.code})'),
            onTap: () => _pickCurrency(context, ref, currency),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCurrency(BuildContext context, WidgetRef ref, Currency current) async {
    final picked = await showModalBottomSheet<Currency>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('This changes the symbol only. Your amounts are not converted.'),
            ),
            // Stored amounts are whole minor units, so switching to a currency
            // with a different number of decimals would change their value.
            for (final c in Currency.all.where((c) => c.decimals == current.decimals))
              ListTile(
                title: Text('${c.name} (${c.code})'),
                trailing: c.code == current.code ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
      ),
    );
    if (picked != null) await ref.read(dbProvider).setSetting(AppDatabase.currencyKey, picked.code);
  }
}

class _AppLockSwitch extends ConsumerStatefulWidget {
  const _AppLockSwitch();

  @override
  ConsumerState<_AppLockSwitch> createState() => _AppLockSwitchState();
}

class _AppLockSwitchState extends ConsumerState<_AppLockSwitch> {
  bool? _on;

  @override
  void initState() {
    super.initState();
    ref.read(dbProvider).isAppLockOn().then((on) {
      if (mounted) setState(() => _on = on);
    });
  }

  /// Both directions need the owner: off, so nobody else can remove the lock;
  /// on, so it is known to work before it is relied on.
  Future<void> _change(bool on) async {
    final result = await ref.read(authenticatorProvider)(
      on ? 'Turn on the app lock' : 'Turn off the app lock',
    );
    if (!mounted || result == AuthResult.failed) return;
    if (on && result == AuthResult.unavailable) {
      showMessage(context, 'Set up a fingerprint or PIN in your phone settings first');
      return;
    }
    await ref.read(dbProvider).setAppLock(on);
    if (mounted) setState(() => _on = on);
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    secondary: const Icon(Icons.fingerprint),
    title: const Text('Fingerprint lock'),
    subtitle: const Text('Asks when you open the app. Your phone PIN also works.'),
    value: _on ?? true,
    onChanged: _on == null ? null : _change,
  );
}

/// Reminders: a switch, and a tap to change the time.
class _ReminderTile extends ConsumerWidget {
  const _ReminderTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(settingsProvider).value?[AppDatabase.reminderKey];
    final parts = (saved ?? '20:00').split(':');
    final time = TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
    Future<void> store(TimeOfDay? t) => ref
        .read(dbProvider)
        .setSetting(
          AppDatabase.reminderKey,
          t == null
              ? null
              : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}',
        );

    return ListTile(
      leading: const Icon(Icons.notifications_outlined),
      title: const Text('Reminders'),
      subtitle: Text(
        saved == null
            ? 'Off'
            : 'Daily around ${time.format(context)}, and when a debt is due. Tap to change.',
      ),
      onTap: saved == null
          ? null
          : () async {
              final picked = await showTimePicker(context: context, initialTime: time);
              if (picked != null) await store(picked);
            },
      trailing: Switch(
        value: saved != null,
        onChanged: (on) async {
          if (on && !await ref.read(reminderServiceProvider).askPermission()) {
            if (context.mounted) {
              showMessage(context, 'Allow notifications for $appName in your phone settings first');
            }
            return;
          }
          await store(on ? time : null);
        },
      ),
    );
  }
}
