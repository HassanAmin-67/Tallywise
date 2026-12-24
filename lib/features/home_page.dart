import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/brand.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'budget_page.dart';
import 'common.dart';
import 'debt_page.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final period = ref.watch(homePeriodProvider);
    final currency = ref.watch(currencyProvider);
    final balances = ref.watch(balancesProvider).value;
    final totals = ref.watch(totalsProvider(period)).value;
    final debts = ref.watch(debtsProvider).value;
    final recent = ref
        .watch(entriesProvider(EntryFilter(start: period.start, end: period.end, limit: 8)))
        .value;
    final budgets = ref.watch(budgetStatusesProvider);
    final text = Theme.of(context).textTheme;
    String money(int? v) => v == null ? '–' : currency.format(v);
    int? left(DebtKind kind) => debts
        ?.where((d) => d.debt.kind == kind && !d.isSettled)
        .fold<int>(0, (sum, d) => sum + d.remaining);

    void openTransactions({int? accountId}) {
      ref.read(transactionsProvider.notifier).open(period, accountId: accountId);
      ref.read(tabProvider.notifier).go(AppTab.transactions);
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 56),
          children: [
            Row(
              children: [
                const LogoTile(size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Hi, ${ref.watch(userNameProvider)}',
                        style: text.titleLarge,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(appName, style: text.bodySmall),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            _BalanceCard(money(balances?.fold<int>(0, (sum, b) => sum + b.balance))),
            const SizedBox(height: 8),
            PeriodBar(period: period, onChanged: ref.read(homePeriodProvider.notifier).set),
            const SizedBox(height: 8),
            _PeriodSummary(totals, money),
            const SizedBox(height: 12),
            Row(
              children: [
                _DebtTotal('You owe', money(left(DebtKind.borrowed))),
                const SizedBox(width: 12),
                _DebtTotal('Owed to you', money(left(DebtKind.lent))),
              ],
            ),
            if (budgets.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('Budgets this month', style: text.titleMedium),
              const SizedBox(height: 8),
              Panel(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (final b in budgets.take(3))
                      BudgetRow(b, onTap: () => openBudgetsPage(context)),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 24),
            Text('Accounts', style: text.titleMedium),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final b in balances ?? const <AccountBalance>[])
                    if (!b.account.archived)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: Icon(b.account.type.icon),
                          label: Text('${b.account.name}  ${currency.format(b.balance)}'),
                          onPressed: () => openTransactions(accountId: b.account.id),
                        ),
                      ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(child: Text('Recent transactions', style: text.titleMedium)),
                TextButton(onPressed: openTransactions, child: const Text('See all')),
              ],
            ),
            if (recent != null)
              Panel(
                padding: EdgeInsets.zero,
                child: recent.isEmpty
                    ? const Center(
                        child: EmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: 'Nothing here yet',
                          message: 'Tap + to add an expense or income.',
                        ),
                      )
                    : Column(children: [for (final e in recent) EntryTile(e, showDate: true)]),
              ),
          ],
        ),
      ),
    );
  }
}

class _BalanceCard extends StatelessWidget {
  const _BalanceCard(this.balance);
  final String balance;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: ColoredBox(
        color: context.heroColor,
        child: Stack(
          children: [
            // The mark, oversized and cropped by the card's edge.
            Positioned(
              right: -50,
              top: -34,
              child: SizedBox.square(
                dimension: 220,
                child: CustomPaint(
                  painter: LogoPainter(
                    stem: Colors.white.withValues(alpha: .12),
                    bar: powder.withValues(alpha: .9),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Total balance', style: text.titleSmall?.copyWith(color: Colors.white70)),
                  const SizedBox(height: 4),
                  Padding(
                    // Keeps long balances clear of the mark.
                    padding: const EdgeInsets.only(right: 120),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(balance, style: text.displaySmall?.copyWith(color: Colors.white)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Income, expenses and what is left of the income.
class _PeriodSummary extends StatelessWidget {
  const _PeriodSummary(this.totals, this.money);
  final Totals? totals;
  final String Function(int?) money;

  @override
  Widget build(BuildContext context) {
    final t = totals ?? const Totals();
    final text = Theme.of(context).textTheme;
    final spent = t.income == 0 ? (t.expense == 0 ? 0.0 : 1.0) : t.expense / t.income;

    Widget figure(String label, int? value, Color? color) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.bodySmall),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(money(value), style: text.titleMedium?.copyWith(color: color)),
          ),
        ],
      ),
    );

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              figure('Income', totals?.income, context.incomeColor),
              const SizedBox(width: 12),
              figure('Expense', totals?.expense, context.expenseColor),
              const SizedBox(width: 12),
              figure('Saved', totals?.net, null),
            ],
          ),
          if (t.income > 0 || t.expense > 0) ...[
            const SizedBox(height: 14),
            LinearProgressIndicator(
              value: spent.clamp(0, 1).toDouble(),
              minHeight: 8,
              borderRadius: BorderRadius.circular(4),
              color: context.expenseColor,
              backgroundColor: t.income > 0
                  ? context.incomeColor
                  : Theme.of(context).colorScheme.outlineVariant,
            ),
            const SizedBox(height: 8),
            Text(switch (spent) {
              _ when t.income == 0 => 'No income recorded for this period',
              > 1 => 'You spent ${money(-t.net)} more than you earned',
              _ => 'You spent ${_percent(spent)} of your income',
            }, style: text.bodySmall),
          ],
        ],
      ),
    );
  }

  static String _percent(double share) =>
      share > 0 && share < .01 ? 'less than 1%' : '${(share * 100).floor()}%';
}

class _DebtTotal extends StatelessWidget {
  const _DebtTotal(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Panel(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => openDebtsPage(context),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(value, style: Theme.of(context).textTheme.titleMedium),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
