import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'common.dart';

void openAccountPage(BuildContext context, {Account? account}) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AccountPage(account: account)));

class AccountPage extends ConsumerStatefulWidget {
  const AccountPage({super.key, this.account});
  final Account? account;

  @override
  ConsumerState<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends ConsumerState<AccountPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.account?.name);
  late final _opening = TextEditingController(
    text: (widget.account?.openingBalance ?? 0) == 0
        ? ''
        : ref.read(currencyProvider).toInput(widget.account!.openingBalance),
  );
  late AccountType _type = widget.account?.type ?? AccountType.bank;
  late bool _owed = (widget.account?.openingBalance ?? 0) < 0;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _opening.dispose();
    super.dispose();
  }

  String? _validateName(String? text) {
    final name = text!.trim().toLowerCase();
    if (name.isEmpty) return 'Enter a name';
    final taken = (ref.read(balancesProvider).value ?? const <AccountBalance>[]).any(
      (b) => b.account.id != widget.account?.id && b.account.name.toLowerCase() == name,
    );
    return taken ? 'You already have an account with this name' : null;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final opening = ref.read(currencyProvider).parse(_opening.text) ?? 0;
    try {
      await ref
          .read(dbProvider)
          .saveAccount(
            id: widget.account?.id,
            name: _name.text,
            type: _type,
            openingBalance: _owed ? -opening : opening,
          );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.account == null ? 'New account' : 'Edit account')),
    body: SafeArea(
      child: Form(
        key: _form,
        child: FormBody(
          children: [
            TextFormField(
              controller: _name,
              autofocus: widget.account == null,
              maxLength: 40,
              textCapitalization: TextCapitalization.words,
              autovalidateMode: AutovalidateMode.onUserInteractionIfError,
              decoration: const InputDecoration(labelText: 'Name', counterText: ''),
              validator: _validateName,
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final t in AccountType.values)
                  ChoiceChip(
                    avatar: Icon(t.icon),
                    showCheckmark: false,
                    label: Text(t.label),
                    selected: t == _type,
                    onSelected: (_) => setState(() => _type = t),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            AmountField(
              controller: _opening,
              currency: ref.watch(currencyProvider),
              label: 'Starting balance',
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('I owe this amount'),
              subtitle: const Text('For a credit card or overdraft'),
              value: _owed,
              onChanged: (v) => setState(() => _owed = v),
            ),
            const SizedBox(height: 16),
            FilledButton(onPressed: _saving ? null : _save, child: const Text('Save')),
          ],
        ),
      ),
    ),
  );
}

/// All accounts, reached from More.
class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  Future<void> _remove(BuildContext context, WidgetRef ref, Account a) async {
    final result = await ref.read(dbProvider).removeAccount(a.id);
    if (!context.mounted) return;
    showMessage(context, switch (result) {
      RemoveResult.deleted => '${a.name} deleted',
      RemoveResult.archived => '${a.name} archived. Its past transactions are kept.',
      RemoveResult.hasBalance => 'Transfer the money out of ${a.name} first',
      RemoveResult.lastOne => 'Keep at least one account',
      RemoveResult.repeats => 'A repeating entry uses ${a.name}. Change that first.',
    });
  }

  /// An unused account is deleted for good, taking its starting balance along.
  Future<bool> _confirm(BuildContext context, Account a) => confirm(
    context,
    title: 'Remove ${a.name}?',
    message:
        'If it has transactions it is archived and they are kept. '
        'Otherwise it is deleted along with its starting balance.',
    action: 'Remove',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(balancesProvider).value ?? const <AccountBalance>[];
    final currency = ref.watch(currencyProvider);
    final archived = all.where((b) => b.account.archived);
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openAccountPage(context),
        icon: const Icon(Icons.add),
        label: const Text('New account'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          for (final b in all.where((b) => !b.account.archived))
            ListTile(
              leading: Icon(b.account.type.icon),
              title: Text(b.account.name),
              subtitle: Text(currency.format(b.balance)),
              onTap: () => openAccountPage(context, account: b.account),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Edit ${b.account.name}',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => openAccountPage(context, account: b.account),
                  ),
                  IconButton(
                    tooltip: 'Remove ${b.account.name}',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      if (await _confirm(context, b.account) && context.mounted) {
                        await _remove(context, ref, b.account);
                      }
                    },
                  ),
                ],
              ),
            ),
          if (archived.isNotEmpty) const ListTile(title: Text('Archived')),
          for (final b in archived)
            ListTile(
              leading: Icon(b.account.type.icon),
              title: Text(b.account.name),
              subtitle: Text(currency.format(b.balance)),
              trailing: TextButton(
                onPressed: () => ref.read(dbProvider).setAccountArchived(b.account.id, false),
                child: const Text('Restore'),
              ),
            ),
        ],
      ),
    );
  }
}
