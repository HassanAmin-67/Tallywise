import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'common.dart';

Future<void> _push(BuildContext context, Widget page) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => page));

void openDebtsPage(BuildContext context) => _push(context, const DebtsPage());
void openDebtPage(BuildContext context, int id) => _push(context, DebtPage(id));

/// Asks what happened, then opens the right form. Paying back is a choice of
/// its own, so that it is not entered as a new loan in the other direction.
Future<void> showDebtChoices(BuildContext context, WidgetRef ref) async {
  final choice = await _sheet<(DebtKind, bool)>(context, null, [
    for (final (icon, title, hint, value) in const [
      (Icons.south_west, 'I borrowed', 'Someone gave me money', (DebtKind.borrowed, false)),
      (Icons.north_east, 'I lent', 'I gave someone money', (DebtKind.lent, false)),
      (
        Icons.assignment_turned_in_outlined,
        'I paid someone back',
        'Returning money I borrowed',
        (DebtKind.borrowed, true),
      ),
      (
        Icons.assignment_return_outlined,
        'Someone paid me back',
        'Getting back money I lent',
        (DebtKind.lent, true),
      ),
    ])
      Builder(
        builder: (context) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
          leading: CircleAvatar(radius: 24, child: Icon(icon)),
          title: Text(title, style: Theme.of(context).textTheme.titleMedium),
          subtitle: Text(hint),
          onTap: () => Navigator.pop(context, value),
        ),
      ),
  ]);
  if (choice == null || !context.mounted) return;
  final (kind, isPayment) = choice;
  if (!isPayment) {
    await _push(context, DebtForm(kind: kind));
    return;
  }

  final borrowed = kind == DebtKind.borrowed;
  final open = [
    for (final d in ref.read(debtsProvider).value ?? const <DebtSummary>[])
      if (d.debt.kind == kind && !d.isSettled) d,
  ];
  if (open.isEmpty) {
    showMessage(
      context,
      borrowed
          ? 'You do not owe anyone. Add the debt first with "I borrowed".'
          : 'Nobody owes you. Add the debt first with "I lent".',
    );
    return;
  }
  final debt = await _sheet<DebtSummary>(
    context,
    borrowed ? 'Who did you pay back?' : 'Who paid you back?',
    [
      for (final d in open)
        Builder(builder: (context) => _DebtTile(d, onTap: () => Navigator.pop(context, d))),
    ],
  );
  if (debt != null && context.mounted) await _push(context, PaymentForm(debt));
}

Future<T?> _sheet<T>(BuildContext context, String? title, List<Widget> children) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(title, style: Theme.of(context).textTheme.titleLarge),
                ),
              ...children,
            ],
          ),
        ),
      ),
    );

int? _firstActiveAccount(WidgetRef ref) =>
    ref.read(balancesProvider).value?.where((b) => !b.account.archived).firstOrNull?.account.id;

String _dueLabel(DebtSummary d) {
  if (d.isSettled) return d.forgiven > 0 ? 'Forgiven' : 'Settled';
  final due = d.debt.dueAt;
  if (due == null) return 'No due date';
  return '${d.isOverdue ? 'Overdue since' : 'Due'} ${DateFormat('d MMM y').format(due)}';
}

/// Everything the user owes and is owed.
class DebtsPage extends ConsumerWidget {
  const DebtsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(debtsProvider).value;
    final currency = ref.watch(currencyProvider);
    final text = Theme.of(context).textTheme;

    List<Widget> section(
      String title,
      Iterable<DebtSummary> debts, {
      bool showTotal = true,
      int Function(DebtSummary)? amount,
    }) => [
      if (debts.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          child: Row(
            children: [
              Expanded(child: Text(title, style: text.titleMedium)),
              if (showTotal)
                Text(
                  currency.format(
                    debts.fold(0, (sum, d) => sum + (amount?.call(d) ?? d.remaining)),
                  ),
                  style: text.titleMedium,
                ),
            ],
          ),
        ),
        Panel(
          padding: EdgeInsets.zero,
          child: Column(children: [for (final d in debts) _DebtTile(d)]),
        ),
      ],
    ];

    final open = (all ?? const <DebtSummary>[]).where((d) => !d.isSettled);
    final closed = (all ?? const <DebtSummary>[]).where((d) => d.isSettled);
    return Scaffold(
      appBar: AppBar(title: const Text('Debts')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showDebtChoices(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
        children: [
          if (all != null && all.isEmpty)
            const EmptyState(
              icon: Icons.handshake_outlined,
              title: 'No debts',
              message: 'Add money you borrowed from someone, or lent to them.',
            ),
          ...section('You owe', open.where((d) => d.debt.kind == DebtKind.borrowed)),
          ...section('Owed to you', open.where((d) => d.debt.kind == DebtKind.lent)),
          for (final (title, kind) in const [
            ('Gifts to you', DebtKind.borrowed),
            ('Gifts from you', DebtKind.lent),
          ])
            ...section(
              title,
              closed.where((d) => d.forgiven > 0 && d.debt.kind == kind),
              amount: (d) => d.forgiven,
            ),
          ...section('Settled', closed.where((d) => d.forgiven == 0), showTotal: false),
        ],
      ),
    );
  }
}

class _DebtTile extends ConsumerWidget {
  const _DebtTile(this.d, {this.onTap});
  final DebtSummary d;

  /// Opens the debt when not given.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    return ListTile(
      leading: CircleAvatar(child: Text(d.debt.person.characters.first.toUpperCase())),
      title: Text(d.debt.person, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        _dueLabel(d),
        style: d.isOverdue ? TextStyle(color: context.expenseColor) : null,
      ),
      trailing: Text(
        currency.format(
          !d.isSettled
              ? d.remaining
              : d.forgiven > 0
              ? d.forgiven
              : d.total,
        ),
        style: Theme.of(context).textTheme.titleMedium,
      ),
      onTap: onTap ?? () => openDebtPage(context, d.debt.id),
    );
  }
}

/// One debt with its payments.
class DebtPage extends ConsumerWidget {
  const DebtPage(this.id, {super.key});
  final int id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(debtsProvider).value?.where((d) => d.debt.id == id).firstOrNull;
    if (d == null) return Scaffold(appBar: AppBar());
    final borrowed = d.debt.kind == DebtKind.borrowed;
    final currency = ref.watch(currencyProvider);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final history = ref.watch(entriesProvider(EntryFilter(debtId: id))).value ?? const [];

    return Scaffold(
      appBar: AppBar(
        title: Text(borrowed ? 'You borrowed' : 'You lent'),
        actions: [
          IconButton(
            tooltip: 'Edit debt',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () async {
              final principal = await ref.read(dbProvider).debtPrincipal(d.debt);
              if (context.mounted) {
                await _push(context, DebtForm(existing: d, accountId: principal?.accountId));
              }
            },
          ),
          PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              if (!d.isSettled && !borrowed)
                PopupMenuItem(
                  value: () => _writeOff(context, ref, d),
                  child: const Text('Will not be repaid'),
                ),
              PopupMenuItem(
                value: () => _delete(context, ref, d),
                child: const Text('Delete debt'),
              ),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(d.debt.person, style: text.titleLarge),
                const SizedBox(height: 12),
                FittedBox(child: Text(currency.format(d.remaining), style: text.displaySmall)),
                Text(
                  d.isSettled
                      ? (d.forgiven == 0
                            ? 'Fully settled'
                            : borrowed
                            ? 'Forgiven by ${d.debt.person}'
                            : 'You let ${d.debt.person} keep it')
                      : borrowed
                      ? 'left for you to repay'
                      : 'left for them to repay',
                ),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: d.total == 0
                      ? 0
                      : ((d.settled + d.forgiven) / d.total).clamp(0, 1).toDouble(),
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                  color: context.incomeColor,
                  backgroundColor: scheme.outlineVariant,
                ),
                const SizedBox(height: 8),
                Text('${currency.format(d.settled)} of ${currency.format(d.total)} repaid'),
                if (d.forgiven > 0) Text('${currency.format(d.forgiven)} was a gift'),
                Text(
                  _dueLabel(d),
                  style: d.isOverdue ? TextStyle(color: context.expenseColor) : null,
                ),
                if (d.debt.note.isNotEmpty) ...[const SizedBox(height: 8), Text(d.debt.note)],
              ],
            ),
          ),
          if (!d.isSettled) ...[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => _push(context, PaymentForm(d)),
              child: Text(borrowed ? 'Record a repayment' : 'Record money received'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _closeAsGift(context, ref, d),
              icon: const Icon(Icons.card_giftcard, size: 20),
              label: Text(borrowed ? 'They let me keep it' : 'Let them keep it'),
            ),
          ],
          const SizedBox(height: 24),
          Text('History', style: text.titleMedium),
          const SizedBox(height: 8),
          if (history.isEmpty && d.forgiven == 0)
            const Text('Payments will appear here.')
          else
            Panel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  if (d.forgiven > 0)
                    ListTile(
                      title: Text('Gift ${borrowed ? 'from' : 'to'} ${d.debt.person}'),
                      subtitle: Text(
                        'No longer owed'
                        '${d.debt.forgivenAt == null ? '' : ' · ${dayText(d.debt.forgivenAt!)}'}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(currency.format(d.forgiven), style: text.titleMedium),
                          IconButton(
                            tooltip: borrowed ? 'I owe this again' : 'They owe this again',
                            icon: const Icon(Icons.undo),
                            onPressed: () => ref.read(dbProvider).unforgiveDebt(id),
                          ),
                        ],
                      ),
                    ),
                  for (final h in history)
                    ListTile(
                      title: Text(_historyTitle(h, borrowed)),
                      subtitle: Text('${h.account.name} · ${dayText(h.entry.occurredAt)}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(currency.format(h.entry.amount), style: text.titleMedium),
                          if (h.entry.type != AppDatabase.principalType(d.debt.kind))
                            IconButton(
                              tooltip: 'Delete payment',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => deleteWithUndo(
                                ScaffoldMessenger.of(context),
                                ref.read(dbProvider),
                                h.entry,
                              ),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  static String dayText(DateTime d) => DateFormat('d MMM y').format(d);

  static String _historyTitle(EntryDetails h, bool borrowed) => switch (h.entry.type) {
    EntryType.debtIn => borrowed ? 'Borrowed' : 'Received',
    EntryType.debtOut => borrowed ? 'Repaid' : 'Lent',
    _ => h.category?.name ?? h.entry.type.label,
  };

  Future<void> _closeAsGift(BuildContext context, WidgetRef ref, DebtSummary d) async {
    final amount = ref.read(currencyProvider).format(d.remaining);
    final person = d.debt.person;
    final borrowed = d.debt.kind == DebtKind.borrowed;
    final ok = await confirm(
      context,
      title: borrowed ? 'Keep $amount as a gift?' : 'Give $person $amount as a gift?',
      message: borrowed
          ? 'Choose this if $person does not want the money back. The debt closes as forgiven. '
                'Your balance stays the same, and it is not counted as income.'
          : 'Choose this if you do not want the money back. The debt closes as forgiven. '
                'Your balance stays the same, and it is not counted as an expense.',
      action: 'It is a gift',
    );
    if (!ok) return;
    await ref.read(dbProvider).forgiveDebt(d.debt.id, DateTime.now());
    if (context.mounted) {
      showMessage(context, '$amount is now a gift ${borrowed ? 'from' : 'to'} $person');
    }
  }

  Future<void> _writeOff(BuildContext context, WidgetRef ref, DebtSummary d) async {
    final amount = ref.read(currencyProvider).format(d.remaining);
    final ok = await confirm(
      context,
      title: 'Close this debt?',
      message:
          '$amount will count as an expense, because you are not getting it back. '
          'Your balance does not change.',
      action: 'Close debt',
    );
    if (ok) await ref.read(dbProvider).writeOffDebt(d.debt.id);
  }

  Future<void> _delete(BuildContext context, WidgetRef ref, DebtSummary d) async {
    final ok = await confirm(
      context,
      title: 'Delete this debt?',
      message:
          'The debt with ${d.debt.person}, its payments and interest are removed, and your '
          'balances go back to what they were without it. This cannot be undone.',
      action: 'Delete',
    );
    if (!ok || !context.mounted) return;
    Navigator.pop(context);
    await ref.read(dbProvider).deleteDebt(d.debt.id);
  }
}

/// Adds or edits a debt.
class DebtForm extends ConsumerStatefulWidget {
  const DebtForm({super.key, this.existing, this.accountId, this.kind = DebtKind.borrowed});
  final DebtSummary? existing;

  /// Preselected for a new debt.
  final DebtKind kind;

  /// The account the existing debt's money moved through, if any.
  final int? accountId;

  @override
  ConsumerState<DebtForm> createState() => _DebtFormState();
}

class _DebtFormState extends ConsumerState<DebtForm> {
  final _form = GlobalKey<FormState>();
  late final Debt? _old = widget.existing?.debt;
  late DebtKind _kind = _old?.kind ?? widget.kind;
  late final _person = TextEditingController(text: _old?.person);
  late final _amount = TextEditingController(
    text: widget.existing == null ? '' : ref.read(currencyProvider).toInput(widget.existing!.total),
  );
  late final _note = TextEditingController(text: _old?.note);
  late bool _moves = _old == null || widget.accountId != null;
  late int? _accountId = widget.accountId ?? _firstActiveAccount(ref);
  late DateTime _startedAt = _old?.startedAt ?? DateTime.now();
  late DateTime? _dueAt = _old?.dueAt;
  bool _saving = false;

  @override
  void dispose() {
    _person.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  /// An open debt with the same person in the other direction: this may really
  /// be a repayment of it.
  DebtSummary? get _opposite {
    final name = _person.text.trim().toLowerCase();
    return (ref.read(debtsProvider).value ?? const <DebtSummary>[])
        .where(
          (d) => !d.isSettled && d.debt.kind != _kind && d.debt.person.trim().toLowerCase() == name,
        )
        .firstOrNull;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final opposite = _old == null ? _opposite : null;
    if (opposite != null) {
      final isRepayment = await _askIfRepayment(opposite);
      if (isRepayment == null || !mounted) return;
      if (isRepayment) {
        await Navigator.pushReplacement(
          context,
          MaterialPageRoute<void>(
            builder: (_) => PaymentForm(
              opposite,
              amount: _amount.text,
              accountId: _moves ? _accountId : null,
              when: _startedAt,
              note: _note.text,
            ),
          ),
        );
        return;
      }
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(dbProvider)
          .saveDebt(
            id: _old?.id,
            kind: _kind,
            person: _person.text,
            amount: ref.read(currencyProvider).parse(_amount.text)!,
            accountId: _moves ? _accountId : null,
            startedAt: _startedAt,
            dueAt: _dueAt,
            note: _note.text,
          );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
    }
  }

  /// Null when the user wants to keep editing.
  Future<bool?> _askIfRepayment(DebtSummary d) {
    final person = d.debt.person;
    final left = ref.read(currencyProvider).format(d.remaining);
    final iOwe = d.debt.kind == DebtKind.borrowed;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Is this a repayment?'),
        content: Text(
          iOwe
              ? 'You still owe $person $left. Are you paying that back, or lending new money?'
              : '$person still owes you $left. Are they paying that back, or lending you new money?',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('New debt')),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Repayment'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final borrowed = _kind == DebtKind.borrowed;
    final settled = (widget.existing?.settled ?? 0) + (widget.existing?.forgiven ?? 0);
    final text = Theme.of(context).textTheme;
    return FormScaffold(
      title: _old == null ? 'Add debt' : 'Edit debt',
      formKey: _form,
      onSave: _saving ? null : _save,
      children: [
        if (_old == null) ...[
          SegmentedButton<DebtKind>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: DebtKind.borrowed, label: Text('I borrowed')),
              ButtonSegment(value: DebtKind.lent, label: Text('I lent')),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.single),
          ),
          const SizedBox(height: 16),
        ],
        AmountField(
          controller: _amount,
          currency: currency,
          label: 'Amount',
          required: true,
          autofocus: _old == null,
          style: text.headlineSmall,
          check: (amount) =>
              amount < settled ? '${currency.format(settled)} is already covered' : null,
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _person,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          autovalidateMode: AutovalidateMode.onUserInteractionIfError,
          decoration: InputDecoration(
            labelText: borrowed ? 'Borrowed from' : 'Lent to',
            counterText: '',
          ),
          validator: (name) => name!.trim().isEmpty ? 'Enter a name' : null,
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(borrowed ? 'Add to my balance' : 'Take from my balance'),
          subtitle: const Text('Turn off for an old debt your balance already includes'),
          value: _moves,
          onChanged: (v) => setState(() => _moves = v),
        ),
        if (_moves) ...[
          const SizedBox(height: 8),
          AccountField(
            label: borrowed ? 'Money went into' : 'Money came from',
            value: _accountId,
            alsoShow: {widget.accountId},
            onChanged: (id) => setState(() => _accountId = id),
          ),
        ],
        const SizedBox(height: 16),
        Text(borrowed ? 'Borrowed on' : 'Lent on', style: text.titleSmall),
        const SizedBox(height: 8),
        DateButton(value: _startedAt, onChanged: (d) => setState(() => _startedAt = d)),
        const SizedBox(height: 16),
        Text('Due date (optional)', style: text.titleSmall),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: DateButton(
                value: _dueAt,
                allowFuture: true,
                placeholder: 'No due date',
                onChanged: (d) => setState(() => _dueAt = d),
              ),
            ),
            if (_dueAt != null)
              IconButton(
                tooltip: 'Remove due date',
                onPressed: () => setState(() => _dueAt = null),
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _note,
          maxLength: 200,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Note (optional)', counterText: ''),
        ),
      ],
    );
  }
}

/// Records a full or partial repayment.
class PaymentForm extends ConsumerStatefulWidget {
  const PaymentForm(
    this.debt, {
    super.key,
    this.amount = '',
    this.accountId,
    this.when,
    this.note = '',
  });
  final DebtSummary debt;

  // Carried over when the repayment was first entered as a new debt.
  final String amount;
  final int? accountId;
  final DateTime? when;
  final String note;

  @override
  ConsumerState<PaymentForm> createState() => _PaymentFormState();
}

class _PaymentFormState extends ConsumerState<PaymentForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: widget.amount);
  final _interest = TextEditingController();
  late int? _accountId = widget.accountId ?? _firstActiveAccount(ref);
  late DateTime _when = widget.when ?? DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _interest.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final currency = ref.read(currencyProvider);
    try {
      await ref
          .read(dbProvider)
          .payDebt(
            debtId: widget.debt.debt.id,
            amount: currency.parse(_amount.text)!,
            interest: currency.parse(_interest.text) ?? 0,
            accountId: _accountId!,
            occurredAt: _when,
            note: widget.note,
          );
      if (!mounted) return;
      final left = widget.debt.remaining - currency.parse(_amount.text)!;
      final person = widget.debt.debt.person;
      showMessage(
        context,
        left == 0 ? 'Settled with $person' : 'Saved. ${currency.format(left)} left with $person',
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final borrowed = widget.debt.debt.kind == DebtKind.borrowed;
    final remaining = widget.debt.remaining;
    return FormScaffold(
      title: borrowed
          ? 'Repay ${widget.debt.debt.person}'
          : 'Received from ${widget.debt.debt.person}',
      formKey: _form,
      onSave: _saving ? null : _save,
      children: [
        const SizedBox(height: 8),
        AmountField(
          controller: _amount,
          currency: currency,
          label: 'Amount',
          required: true,
          autofocus: true,
          style: Theme.of(context).textTheme.headlineSmall,
          check: (amount) => amount > remaining
              ? 'Only ${currency.format(remaining)} is left. Put any extra in interest.'
              : null,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => _amount.text = currency.toInput(remaining),
            child: Text('Full amount: ${currency.format(remaining)}'),
          ),
        ),
        const SizedBox(height: 8),
        AmountField(controller: _interest, currency: currency, label: 'Interest (optional)'),
        const SizedBox(height: 4),
        Text(
          borrowed
              ? 'Interest is extra and counts as an expense.'
              : 'Interest is extra and counts as income.',
        ),
        const SizedBox(height: 16),
        AccountField(
          label: borrowed ? 'Paid from' : 'Received into',
          value: _accountId,
          onChanged: (id) => setState(() => _accountId = id),
        ),
        const SizedBox(height: 16),
        DateButton(value: _when, onChanged: (d) => setState(() => _when = d)),
      ],
    );
  }
}
