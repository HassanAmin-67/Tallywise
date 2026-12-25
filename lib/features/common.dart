import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/money.dart';
import '../core/period.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'debt_page.dart';
import 'entry_page.dart';

void showMessage(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Deletes an entry and offers to bring it back.
Future<void> deleteWithUndo(ScaffoldMessengerState messenger, AppDatabase db, Entry entry) async {
  final deleted = await db.deleteEntry(entry);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text('${entry.debtId == null ? entry.type.label : 'Payment'} deleted'),
        persist: false,
        duration: const Duration(seconds: 6),
        action: SnackBarAction(label: 'Undo', onPressed: () => db.restoreEntries(deleted)),
      ),
    );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// White rounded surface that groups related content.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerLowest,
    borderRadius: BorderRadius.circular(18),
    clipBehavior: Clip.antiAlias,
    child: Padding(padding: padding, child: child),
  );
}

class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar(this.category, {super.key, this.radius = 20});
  final Category category;
  final double radius;

  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor: Color(category.color),
    foregroundColor: Colors.white,
    child: Icon(categoryIcon(category.icon), size: radius * 1.1),
  );
}

class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.controller,
    required this.currency,
    required this.label,
    this.required = false,
    this.autofocus = false,
    this.style,
    this.check,
  });

  final TextEditingController controller;
  final Currency currency;
  final String label;

  /// When false, an empty field means zero.
  final bool required;
  final bool autofocus;
  final TextStyle? style;

  /// Extra rule for a valid amount; returns an error message or null.
  final String? Function(int amount)? check;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    autofocus: autofocus,
    style: style,
    keyboardType: TextInputType.numberWithOptions(decimal: currency.decimals > 0),
    inputFormatters: [currency.inputFormatter],
    autovalidateMode: AutovalidateMode.onUserInteractionIfError,
    decoration: InputDecoration(
      labelText: label,
      hintText: '0',
      prefixText: '${currency.symbol.trim()} ',
      prefixStyle: style,
    ),
    validator: (text) {
      if (!required && text!.trim().isEmpty) return null;
      final amount = currency.parse(text!);
      if (required && (amount ?? 0) == 0) return 'Enter an amount';
      if (amount == null) return 'Enter a valid amount';
      return check?.call(amount);
    },
  );
}

/// `<  December 2026  >`, with a menu to switch to all time.
class PeriodBar extends StatelessWidget {
  const PeriodBar({super.key, required this.period, required this.onChanged});
  final Period period;
  final ValueChanged<Period> onChanged;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      IconButton(
        tooltip: 'Previous month',
        onPressed: period.isAllTime ? null : () => onChanged(period.shift(-1)),
        icon: const Icon(Icons.chevron_left),
      ),
      Flexible(
        child: TextButton(
          onPressed: () => _pick(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: Text(period.label, style: Theme.of(context).textTheme.titleMedium)),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: 'Next month',
        onPressed: period.isAllTime || period.isCurrentOrLater
            ? null
            : () => onChanged(period.shift(1)),
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );

  Future<void> _pick(BuildContext context) async {
    final now = DateTime.now();
    final picked = await showModalBottomSheet<Period>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => _PeriodSheet(selected: period, year: period.month?.year ?? now.year),
    );
    if (picked != null) onChanged(picked);
  }
}

class _PeriodSheet extends StatefulWidget {
  const _PeriodSheet({required this.selected, required this.year});
  final Period selected;
  final int year;

  @override
  State<_PeriodSheet> createState() => _PeriodSheetState();
}

class _PeriodSheetState extends State<_PeriodSheet> {
  late int year = widget.year;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.paddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: 'Previous year',
                onPressed: year > 2000 ? () => setState(() => year--) : null,
                icon: const Icon(Icons.chevron_left),
              ),
              Text('$year', style: Theme.of(context).textTheme.titleLarge),
              IconButton(
                tooltip: 'Next year',
                onPressed: year < now.year ? () => setState(() => year++) : null,
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.center,
            children: [
              for (var m = 1; m <= 12; m++)
                ChoiceChip(
                  label: SizedBox(
                    width: 64,
                    child: Text(_months[m - 1], textAlign: TextAlign.center),
                  ),
                  showCheckmark: false,
                  selected: widget.selected == Period.month(DateTime(year, m)),
                  onSelected: DateTime(year, m).isAfter(now)
                      ? null
                      : (_) => Navigator.pop(context, Period.month(DateTime(year, m))),
                ),
            ],
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => Navigator.pop(context, const Period.allTime()),
            child: const Text('All time'),
          ),
        ],
      ),
    );
  }

  static const _months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
}

/// One income, expense or transfer in a list. Tap to edit.
class EntryTile extends ConsumerWidget {
  const EntryTile(this.details, {super.key, this.showDate = false});
  final EntryDetails details;
  final bool showDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entry = details.entry;
    final currency = ref.watch(currencyProvider);
    final category = details.category;
    final scheme = Theme.of(context).colorScheme;
    final place = entry.type == EntryType.transfer
        ? '${details.account.name} → ${details.toAccount?.name ?? ''}'
        : details.account.name;
    final when = showDate
        ? dayLabel(entry.occurredAt)
        : TimeOfDay.fromDateTime(entry.occurredAt).format(context);
    return ListTile(
      leading: category != null
          ? CategoryAvatar(category)
          : CircleAvatar(
              backgroundColor: scheme.secondaryContainer,
              foregroundColor: scheme.onSecondaryContainer,
              child: Icon(entry.type.icon, size: 20),
            ),
      title: Text(
        category?.name ?? _title(entry, details.debt),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [
          place,
          when,
          if (category != null && details.debt != null) details.debt!.person,
          if (entry.note.isNotEmpty) entry.note,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 150),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            switch (entry.type) {
              EntryType.expense => currency.format(-entry.amount),
              EntryType.income => currency.format(entry.amount, plus: true),
              EntryType.transfer => currency.format(entry.amount),
              EntryType.debtIn => currency.format(entry.amount, plus: true),
              EntryType.debtOut => currency.format(-entry.amount),
            },
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              color: switch (entry.type) {
                EntryType.expense => context.expenseColor,
                EntryType.income => context.incomeColor,
                _ => null,
              },
            ),
          ),
        ),
      ),
      onTap: () => entry.debtId == null
          ? openEntryPage(context, entry.type, entry: entry)
          : openDebtPage(context, entry.debtId!),
    );
  }

  static String _title(Entry entry, Debt? debt) => switch ((entry.type, debt?.kind)) {
    (EntryType.debtIn, DebtKind.borrowed) => 'Borrowed from ${debt!.person}',
    (EntryType.debtOut, DebtKind.borrowed) => 'Repaid ${debt!.person}',
    (EntryType.debtOut, DebtKind.lent) => 'Lent to ${debt!.person}',
    (EntryType.debtIn, DebtKind.lent) => 'Received from ${debt!.person}',
    _ => entry.type.label,
  };
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, required this.message});
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
        const SizedBox(height: 4),
        Text(message, textAlign: TextAlign.center),
      ],
    ),
  );
}

/// Scrolling form body that keeps every field alive. A ListView would drop
/// off-screen fields, and a dropped field is not validated.
class FormBody extends StatelessWidget {
  const FormBody({super.key, this.padding = 16, required this.children});
  final double padding;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.all(padding),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
  );
}

/// Account dropdown showing each balance.
class AccountField extends ConsumerWidget {
  const AccountField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.alsoShow = const {},
    this.notSameAs,
  });

  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;

  /// Archived accounts to offer anyway, because the entry already uses them.
  final Set<int?> alsoShow;
  final int? notSameAs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    final accounts = [
      for (final b in ref.watch(balancesProvider).value ?? const <AccountBalance>[])
        if (!b.account.archived || alsoShow.contains(b.account.id)) b,
    ];
    return DropdownButtonFormField<int>(
      // Rebuilt when an account is added so the new one shows as chosen.
      key: ValueKey((label, value, accounts.length)),
      initialValue: accounts.any((b) => b.account.id == value) ? value : null,
      isExpanded: true,
      autovalidateMode: AutovalidateMode.onUserInteractionIfError,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final b in accounts)
          DropdownMenuItem(
            value: b.account.id,
            child: Text(
              '${b.account.name}  (${currency.format(b.balance)})',
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged,
      validator: (id) {
        if (id == null) return 'Choose an account';
        if (id == notSameAs) return 'Choose a different account';
        return null;
      },
    );
  }
}

/// Button that shows a date and lets the user change it. The time of day of
/// [value] is kept.
class DateButton extends StatelessWidget {
  const DateButton({
    super.key,
    required this.value,
    required this.onChanged,
    this.placeholder = 'Pick a date',
    this.allowFuture = false,
  });

  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final String placeholder;
  final bool allowFuture;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    onPressed: () async {
      final now = DateTime.now();
      final initial = value ?? now;
      final last = allowFuture ? DateTime(now.year + 30) : now;
      final d = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: DateTime(2000),
        lastDate: initial.isAfter(last) ? initial : last,
      );
      if (d != null) {
        onChanged(DateTime(d.year, d.month, d.day, initial.hour, initial.minute));
      }
    },
    icon: const Icon(Icons.calendar_today, size: 18),
    label: Text(value == null ? placeholder : DateFormat('d MMM y').format(value!)),
  );
}

/// Form page layout: scrolling fields with the save button always in reach.
/// Leaving with unsaved changes asks first.
class FormScaffold extends StatefulWidget {
  const FormScaffold({
    super.key,
    required this.title,
    required this.formKey,
    required this.onSave,
    required this.children,
    this.actions,
  });

  final String title;
  final GlobalKey<FormState> formKey;
  final VoidCallback? onSave;
  final List<Widget> children;
  final List<Widget>? actions;

  @override
  State<FormScaffold> createState() => _FormScaffoldState();
}

class _FormScaffoldState extends State<FormScaffold> {
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    // A message from the page before would lie on top of the save button.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.of(context).hideCurrentSnackBar();
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_changed,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop) return;
      final navigator = Navigator.of(context);
      if (await confirm(
        context,
        title: 'Discard changes?',
        message: 'What you entered has not been saved.',
        action: 'Discard',
      )) {
        navigator.pop();
      }
    },
    child: Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: widget.actions),
      body: SafeArea(
        child: Form(
          key: widget.formKey,
          onChanged: () {
            if (!_changed) setState(() => _changed = true);
          },
          child: Column(
            children: [
              Expanded(child: FormBody(children: widget.children)),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: widget.onSave, child: const Text('Save')),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
