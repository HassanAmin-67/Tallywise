import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/brand.dart';
import '../core/money.dart';
import '../providers.dart';
import '../data/database.dart';
import 'backup_page.dart';
import 'common.dart';

/// Shown once, on first launch.
class SetupPage extends ConsumerStatefulWidget {
  const SetupPage({super.key});

  @override
  ConsumerState<SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends ConsumerState<SetupPage> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _cash = TextEditingController();
  final _bank = TextEditingController();
  Currency _currency = _guessCurrency();
  bool _saving = false;

  static Currency _guessCurrency() {
    try {
      final locale = PlatformDispatcher.instance.locale.toString();
      final code = NumberFormat.simpleCurrency(locale: locale).currencyName;
      return Currency.byCode(code) ?? Currency.all.first;
    } catch (_) {
      return Currency.all.first; // The phone's locale is unknown to intl.
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _cash.dispose();
    _bank.dispose();
    super.dispose();
  }

  Future<void> _finish() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(dbProvider)
          .completeSetup(
            name: _name.text,
            currencyCode: _currency.code,
            cash: _currency.parse(_cash.text) ?? 0,
            bank: _currency.parse(_bank.text) ?? 0,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Form(
        key: _form,
        child: FormBody(
          padding: 24,
          children: [
            const SizedBox(height: 24),
            const Align(alignment: Alignment.centerLeft, child: LogoTile(size: 64)),
            const SizedBox(height: 24),
            Text('Welcome to $appName', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 8),
            const Text(
              'Tell us who you are and what you have right now. '
              'Everything stays on this phone, and you can change it later.',
            ),
            const SizedBox(height: 24),
            NameField(_name),
            const SizedBox(height: 16),
            DropdownButtonFormField<Currency>(
              initialValue: _currency,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Currency'),
              items: [
                for (final c in Currency.all)
                  DropdownMenuItem(
                    value: c,
                    child: Text('${c.name} (${c.code})', overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (c) => setState(() => _currency = c!),
            ),
            const SizedBox(height: 16),
            AmountField(controller: _cash, currency: _currency, label: 'Cash in hand'),
            const SizedBox(height: 16),
            AmountField(controller: _bank, currency: _currency, label: 'Money in bank'),
            const SizedBox(height: 24),
            FilledButton(onPressed: _saving ? null : _finish, child: const Text('Get started')),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _saving ? null : () => restoreBackup(context, ref, replaces: false),
              child: const Text('I have a backup to restore'),
            ),
          ],
        ),
      ),
    ),
  );
}

class NameField extends StatelessWidget {
  const NameField(this.controller, {super.key, this.autofocus = false});
  final TextEditingController controller;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    maxLength: 40,
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.next,
    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
    decoration: const InputDecoration(labelText: 'Your name', counterText: ''),
    validator: (name) => name!.trim().isEmpty ? 'Enter your name' : null,
  );
}

/// Changes the name. Also shown once to people who set the app up before it
/// asked for one.
class NamePage extends ConsumerStatefulWidget {
  const NamePage({super.key});

  @override
  ConsumerState<NamePage> createState() => _NamePageState();
}

class _NamePageState extends ConsumerState<NamePage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: ref.read(userNameProvider));

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final navigator = Navigator.of(context);
    await ref.read(dbProvider).setSetting(AppDatabase.nameKey, _name.text.trim());
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) => FormScaffold(
    title: 'What should we call you?',
    formKey: _form,
    onSave: _save,
    children: [const SizedBox(height: 8), NameField(_name, autofocus: true)],
  );
}
