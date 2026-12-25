import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/period.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import '../services.dart';
import 'charts_page.dart';
import 'common.dart';
import 'debt_page.dart';
import 'entry_page.dart';
import 'home_page.dart';
import 'more_page.dart';
import 'transactions_page.dart';

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  late final AppLifecycleListener _lifecycle;
  Period _thisMonth = Period.month(DateTime.now());

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refresh);
    _refresh();
    void sync() => ref
        .read(reminderServiceProvider)
        .sync(
          ref.read(settingsProvider).value?[AppDatabase.reminderKey],
          ref.read(debtsProvider).value ?? const [],
        );
    ref.listenManual(debtsProvider, (_, _) => sync());
    ref.listenManual(
      settingsProvider.select((s) => s.value?[AppDatabase.reminderKey]),
      (_, _) => sync(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Catches up with the calendar when the app opens or comes back.
  Future<void> _refresh() async {
    final now = DateTime.now();
    final month = Period.month(now);
    if (month != _thisMonth) {
      // The app stayed open into a new month: move on with it.
      if (ref.read(homePeriodProvider) == _thisMonth) {
        ref.read(homePeriodProvider.notifier).set(month);
      }
      setState(() => _thisMonth = month);
    }
    final added = await ref.read(dbProvider).postDueRecurring(now);
    if (added > 0 && mounted) {
      showMessage(
        context,
        added == 1 ? 'Added 1 repeating entry' : 'Added $added repeating entries',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(tabProvider);
    // Loaded up front so the entry form opens with its choices ready.
    ref.watch(categoriesProvider);
    ref.watch(balancesProvider);
    ref.watch(debtsProvider);
    ref.watch(budgetsProvider);
    return PopScope(
      canPop: tab == AppTab.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(tabProvider.notifier).go(AppTab.home);
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: switch (tab) {
          AppTab.home => const HomePage(),
          AppTab.transactions => const TransactionsPage(),
          AppTab.charts => const ChartsPage(),
          AppTab.more => const MorePage(),
        },
        floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
        floatingActionButton: FloatingActionButton(
          tooltip: 'Add',
          shape: const CircleBorder(),
          onPressed: () => _showAddSheet(context),
          child: const Icon(Icons.add, size: 30),
        ),
        bottomNavigationBar: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: const BottomAppBar(
            shape: CircularNotchedRectangle(),
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                _TabButton(AppTab.home, Icons.home_outlined, Icons.home, 'Home'),
                _TabButton(
                  AppTab.transactions,
                  Icons.receipt_long_outlined,
                  Icons.receipt_long,
                  'Transactions',
                ),
                SizedBox(width: 64),
                _TabButton(AppTab.charts, Icons.bar_chart_outlined, Icons.bar_chart, 'Charts'),
                _TabButton(AppTab.more, Icons.menu, Icons.menu, 'More'),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showAddSheet(BuildContext context) async {
    final scheme = Theme.of(context).colorScheme;
    final type = await showModalBottomSheet<EntryType>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (type, hint, color) in [
                (EntryType.expense, 'Money you spent', context.expenseColor),
                (EntryType.income, 'Money you earned', context.incomeColor),
                (EntryType.transfer, 'Move money between your own accounts', scheme.onSurface),
                (EntryType.debtIn, 'Money you borrowed or lent to someone', scheme.onSurface),
              ])
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
                  leading: CircleAvatar(
                    radius: 24,
                    backgroundColor: color.withValues(alpha: .12),
                    foregroundColor: color,
                    child: Icon(type.icon),
                  ),
                  title: Text(type.label, style: Theme.of(context).textTheme.titleMedium),
                  subtitle: Text(hint),
                  onTap: () => Navigator.pop(context, type),
                ),
            ],
          ),
        ),
      ),
    );
    if (type == null || !context.mounted) return;
    if (type == EntryType.debtIn) {
      await showDebtChoices(context, ref);
    } else {
      openEntryPage(context, type);
    }
  }
}

class _TabButton extends ConsumerWidget {
  const _TabButton(this.tab, this.icon, this.selectedIcon, this.label);
  final AppTab tab;
  final IconData icon;
  final IconData selectedIcon;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(tabProvider) == tab;
    final scheme = Theme.of(context).colorScheme;
    final color = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        child: InkResponse(
          onTap: () => ref.read(tabProvider.notifier).go(tab),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(selected ? selectedIcon : icon, color: color),
              FittedBox(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
