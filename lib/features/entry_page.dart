import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/analytics.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'account_page.dart';
import 'category_page.dart';
import 'common.dart';

void openEntryPage(
  BuildContext context,
  EntryType type, {
  Entry? entry,
  RecurringItem? recurring,
  Frequency? repeat,
}) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (_) => EntryPage(type: type, entry: entry, recurring: recurring, repeat: repeat),
  ),
);

/// Adds or edits an expense, income or transfer, or a repeating one.
class EntryPage extends ConsumerStatefulWidget {
  const EntryPage({super.key, required this.type, this.entry, this.recurring, this.repeat});
  final EntryType type;
  final Entry? entry;
  final RecurringItem? recurring;

  /// Preselected interval for a new entry.
  final Frequency? repeat;

  @override
  ConsumerState<EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends ConsumerState<EntryPage> {
  final _form = GlobalKey<FormState>();
  late EntryType _type = widget.type;
  late final _amount = TextEditingController(
    text: _isNew
        ? ''
        : ref.read(currencyProvider).toInput(widget.entry?.amount ?? widget.recurring!.amount),
  );
  late final _note = TextEditingController(text: widget.entry?.note ?? widget.recurring?.note);
  late Frequency? _repeat = widget.recurring?.frequency ?? widget.repeat;
  late DateTime _when = widget.entry?.occurredAt ?? widget.recurring?.nextAt ?? DateTime.now();
  late int? _accountId =
      widget.entry?.accountId ??
      widget.recurring?.accountId ??
      _lastAccount[widget.type] ??
      _firstAccountId;
  late int? _toAccountId = widget.entry?.toAccountId ?? widget.recurring?.toAccountId;
  late int? _categoryId = widget.entry?.categoryId ?? widget.recurring?.categoryId;
  bool _categoryMissing = false;
  bool _saving = false;

  bool get _isNew => widget.entry == null && widget.recurring == null;

  /// The account used last time for the same type is most likely the one wanted now.
  static final _lastAccount = <EntryType, int>{};

  int? get _firstAccountId =>
      ref.read(balancesProvider).value?.where((b) => !b.account.archived).firstOrNull?.account.id;

  @override
  void initState() {
    super.initState();
    if (_isNew) {
      final active = (ref.read(balancesProvider).value ?? const []).where(
        (b) => !b.account.archived && b.account.id == _accountId,
      );
      if (active.isEmpty) _accountId = _firstAccountId;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _setType(EntryType type) => setState(() {
    _type = type;
    _categoryId = null; // Income and expense categories are separate lists.
    _categoryMissing = false;
  });

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when));
    if (t != null) {
      setState(() => _when = DateTime(_when.year, _when.month, _when.day, t.hour, t.minute));
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final needsCategory = _type != EntryType.transfer;
    setState(() => _categoryMissing = needsCategory && _categoryId == null);
    if (!_form.currentState!.validate() || _categoryMissing) return;
    setState(() => _saving = true);
    final db = ref.read(dbProvider);
    final amount = ref.read(currencyProvider).parse(_amount.text)!;
    final recurring = widget.recurring;
    try {
      if (recurring == null) {
        await db.saveEntry(
          id: widget.entry?.id,
          type: _type,
          amount: amount,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          categoryId: _categoryId,
          occurredAt: _when,
          note: _note.text,
          repeat: _repeat,
        );
      } else {
        await db.saveRecurring(
          id: recurring.id,
          type: _type,
          amount: amount,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          categoryId: _categoryId,
          note: _note.text,
          frequency: _repeat!,
          anchor: _when == recurring.nextAt ? recurring.anchor : _when,
          nextAt: _when,
        );
      }
      // A repeating entry that started in the past may already be due again.
      if (_repeat != null) await db.postDueRecurring(DateTime.now());
      _lastAccount[_type] = _accountId!;
      final warning = recurring == null ? await _budgetWarning(db) : null;
      if (!mounted) return;
      if (warning != null) showMessage(context, warning);
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, 'Could not save: $e');
    }
  }

  /// Speaks up when this expense brought a budget close to or over its limit.
  Future<String?> _budgetWarning(AppDatabase db) async {
    final month = currentMonthFilter();
    if (_type != EntryType.expense || _when.isBefore(month.start!)) return null;
    final currency = ref.read(currencyProvider);
    final statuses = budgetStatuses(
      await db.getBudgets(),
      ref.read(categoriesProvider).value ?? const [],
      await db.getEntries(month),
    );
    // The category's own budget says more than the overall one.
    for (final s in statuses.reversed) {
      if (s.category != null && s.category!.id != _categoryId) continue;
      final name = s.category?.name ?? 'Total';
      if (s.isOver) return '$name budget is over by ${currency.format(-s.left)}';
      if (s.isNear) return '$name budget: only ${currency.format(s.left)} left';
    }
    return null;
  }

  Future<void> _delete() async {
    final recurring = widget.recurring;
    if (recurring != null) {
      if (!await confirm(
        context,
        title: 'Stop repeating?',
        message: 'No more are added. The ones already in your transactions stay.',
        action: 'Stop',
      )) {
        return;
      }
      await ref.read(dbProvider).deleteRecurring(recurring.id);
      if (mounted) Navigator.pop(context);
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    await deleteWithUndo(messenger, ref.read(dbProvider), widget.entry!);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final currency = ref.watch(currencyProvider);
    final isTransfer = _type == EntryType.transfer;
    final activeAccounts = (ref.watch(balancesProvider).value ?? const <AccountBalance>[]).where(
      (b) => !b.account.archived,
    );
    final alsoShow = {widget.entry?.accountId, widget.entry?.toAccountId};
    final recurring = widget.recurring;

    return FormScaffold(
      title: recurring != null
          ? 'Edit repeating entry'
          : '${_isNew ? 'Add' : 'Edit'} ${_type.label.toLowerCase()}',
      formKey: _form,
      onSave: _saving ? null : _save,
      actions: [
        if (!_isNew)
          IconButton(tooltip: 'Delete', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
      ],
      children: [
        SegmentedButton<EntryType>(
          showSelectedIcon: false,
          segments: [
            for (final t in const [EntryType.expense, EntryType.income, EntryType.transfer])
              ButtonSegment(value: t, label: Text(t.label)),
          ],
          selected: {_type},
          onSelectionChanged: (s) => _setType(s.single),
        ),
        const SizedBox(height: 16),
        AmountField(
          controller: _amount,
          currency: currency,
          label: 'Amount',
          required: true,
          autofocus: _isNew,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 16),
        if (!isTransfer) ...[
          _CategoryPicker(
            kind: _type == EntryType.income ? CategoryKind.income : CategoryKind.expense,
            selectedId: _categoryId,
            showError: _categoryMissing,
            onSelected: (id) => setState(() {
              _categoryId = id;
              _categoryMissing = false;
            }),
          ),
          const SizedBox(height: 16),
        ],
        AccountField(
          label: isTransfer ? 'From' : 'Account',
          value: _accountId,
          alsoShow: alsoShow,
          onChanged: (id) => setState(() => _accountId = id),
        ),
        if (isTransfer) ...[
          const SizedBox(height: 16),
          AccountField(
            label: 'To',
            value: _toAccountId,
            alsoShow: alsoShow,
            onChanged: (id) => setState(() => _toAccountId = id),
            notSameAs: _accountId,
          ),
          if (activeAccounts.length < 2)
            TextButton.icon(
              onPressed: () => openAccountPage(context),
              icon: const Icon(Icons.add),
              label: const Text('Add another account'),
            ),
        ],
        const SizedBox(height: 16),
        if (recurring != null) ...[
          Text('Next date', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              flex: 3,
              child: DateButton(
                value: _when,
                allowFuture: recurring != null,
                onChanged: (d) => setState(() => _when = d),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 2,
              child: OutlinedButton.icon(
                onPressed: _pickTime,
                icon: const Icon(Icons.schedule, size: 18),
                label: Text(TimeOfDay.fromDateTime(_when).format(context)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (widget.entry == null) ...[
          DropdownButtonFormField<Frequency?>(
            initialValue: _repeat,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Repeat'),
            items: [
              if (recurring == null)
                const DropdownMenuItem(value: null, child: Text('Does not repeat')),
              for (final f in Frequency.values) DropdownMenuItem(value: f, child: Text(f.label)),
            ],
            onChanged: (f) => setState(() => _repeat = f),
          ),
          const SizedBox(height: 16),
        ],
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

class _CategoryPicker extends ConsumerWidget {
  const _CategoryPicker({
    required this.kind,
    required this.selectedId,
    required this.showError,
    required this.onSelected,
  });

  final CategoryKind kind;
  final int? selectedId;
  final bool showError;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = (ref.watch(categoriesProvider).value ?? const <Category>[]).where(
      (c) => c.kind == kind && (!c.archived || c.id == selectedId),
    );
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('Category', style: theme.textTheme.titleSmall),
            TextButton.icon(
              onPressed: () => openCategoriesPage(context, kind),
              icon: const Icon(Icons.edit_outlined, size: 18),
              label: const Text('Edit categories'),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final c in categories)
              ChoiceChip(
                avatar: CategoryAvatar(c, radius: 12),
                showCheckmark: false,
                label: Text(c.name),
                selected: c.id == selectedId,
                onSelected: (_) => onSelected(c.id),
              ),
            ActionChip(
              avatar: const Icon(Icons.add),
              label: const Text('New'),
              onPressed: () async {
                final id = await openCategoryPage(context, kind);
                if (id != null) onSelected(id);
              },
            ),
          ],
        ),
        if (showError)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Choose a category',
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}
