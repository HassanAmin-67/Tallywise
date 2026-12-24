import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/analytics.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'common.dart';

void openBudgetsPage(BuildContext context) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const BudgetsPage()));

void _openForm(BuildContext context, [BudgetStatus? existing]) =>
    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BudgetForm(existing)));

/// One budget: name, bar and what is left.
class BudgetRow extends ConsumerWidget {
  const BudgetRow(this.status, {super.key, this.onTap});
  final BudgetStatus status;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    final text = Theme.of(context).textTheme;
    final color = status.isOver
        ? context.expenseColor
        : status.isNear
        ? context.warningColor
        : null;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(status.category?.name ?? 'All spending', style: text.titleSmall),
                ),
                if (status.isOver || status.isNear)
                  Icon(Icons.warning_amber_rounded, size: 18, color: color),
              ],
            ),
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: status.share.clamp(0, 1).toDouble(),
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: color ?? Theme.of(context).colorScheme.primary,
              backgroundColor: Theme.of(context).colorScheme.outlineVariant,
            ),
            const SizedBox(height: 6),
            Text(
              status.isOver
                  ? '${currency.format(-status.left)} over ${currency.format(status.budget.amount)}'
                  : '${currency.format(status.left)} left of '
                        '${currency.format(status.budget.amount)}',
              style: text.bodySmall?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class BudgetsPage extends ConsumerWidget {
  const BudgetsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statuses = ref.watch(budgetStatusesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Budgets')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context),
        icon: const Icon(Icons.add),
        label: const Text('New budget'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          if (statuses.isEmpty)
            const EmptyState(
              icon: Icons.savings_outlined,
              title: 'No budgets',
              message: 'Set a monthly limit for all spending or for one category.',
            )
          else ...[
            const Text('This month'),
            const SizedBox(height: 8),
            Panel(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  for (final s in statuses) BudgetRow(s, onTap: () => _openForm(context, s)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class BudgetForm extends ConsumerStatefulWidget {
  const BudgetForm(this.existing, {super.key});
  final BudgetStatus? existing;

  @override
  ConsumerState<BudgetForm> createState() => _BudgetFormState();
}

class _BudgetFormState extends ConsumerState<BudgetForm> {
  final _form = GlobalKey<FormState>();
  late final _amount = TextEditingController(
    text: widget.existing == null
        ? ''
        : ref.read(currencyProvider).toInput(widget.existing!.budget.amount),
  );

  /// Null means all spending.
  int? _categoryId;
  bool _saving = false;

  late final Set<int?> _taken = {
    for (final b in ref.read(budgetsProvider).value ?? const <Budget>[]) b.categoryId,
  };
  late final List<Category> _free = [
    for (final c in ref.read(categoriesProvider).value ?? const <Category>[])
      if (c.kind == CategoryKind.expense && !c.archived && !_taken.contains(c.id)) c,
  ];

  @override
  void initState() {
    super.initState();
    _categoryId = widget.existing != null
        ? widget.existing!.budget.categoryId
        : _taken.contains(null)
        ? _free.firstOrNull?.id
        : null;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    await ref
        .read(dbProvider)
        .setBudget(_categoryId, ref.read(currencyProvider).parse(_amount.text)!);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    final nothingLeft = existing == null && _taken.contains(null) && _free.isEmpty;
    return FormScaffold(
      title: existing == null ? 'New budget' : existing.category?.name ?? 'All spending',
      formKey: _form,
      onSave: _saving || nothingLeft ? null : _save,
      actions: [
        if (existing != null)
          IconButton(
            tooltip: 'Delete budget',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              await ref.read(dbProvider).setBudget(existing.budget.categoryId, null);
              if (context.mounted) Navigator.pop(context);
            },
          ),
      ],
      children: [
        const SizedBox(height: 8),
        if (nothingLeft) const Text('Every category already has a budget.'),
        if (existing == null && !nothingLeft) ...[
          DropdownButtonFormField<int?>(
            initialValue: _categoryId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Budget for'),
            items: [
              if (!_taken.contains(null))
                const DropdownMenuItem(value: null, child: Text('All spending')),
              for (final c in _free) DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (id) => setState(() => _categoryId = id),
          ),
          const SizedBox(height: 16),
        ],
        AmountField(
          controller: _amount,
          currency: ref.watch(currencyProvider),
          label: 'Monthly limit',
          required: true,
          autofocus: true,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 12),
        const Text('You get a warning when 80% is used.'),
      ],
    );
  }
}
