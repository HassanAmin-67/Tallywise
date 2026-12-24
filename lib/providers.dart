import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/analytics.dart';
import 'core/money.dart';
import 'core/period.dart';
import 'data/database.dart';

final dbProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final settingsProvider = StreamProvider<Map<String, String>>(
  (ref) => ref.watch(dbProvider).watchSettings(),
);

final currencyProvider = Provider<Currency>(
  (ref) =>
      Currency.byCode(ref.watch(settingsProvider).value?[AppDatabase.currencyKey]) ??
      Currency.all.first,
);

/// The name of the person using the app, as they entered it.
final userNameProvider = Provider<String>(
  (ref) => ref.watch(settingsProvider).value?[AppDatabase.nameKey] ?? '',
);

final budgetsProvider = StreamProvider<List<Budget>>((ref) => ref.watch(dbProvider).watchBudgets());

final recurringProvider = StreamProvider<List<RecurringItem>>(
  (ref) => ref.watch(dbProvider).watchRecurring(),
);

/// This month's budgets with what has been spent.
final budgetStatusesProvider = Provider.autoDispose<List<BudgetStatus>>((ref) {
  final budgets = ref.watch(budgetsProvider).value ?? const [];
  if (budgets.isEmpty) return const [];
  return budgetStatuses(
    budgets,
    ref.watch(categoriesProvider).value ?? const [],
    ref.watch(entriesProvider(currentMonthFilter())).value ?? const [],
  );
});

final balancesProvider = StreamProvider<List<AccountBalance>>(
  (ref) => ref.watch(dbProvider).watchBalances(),
);

final categoriesProvider = StreamProvider<List<Category>>(
  (ref) => ref.watch(dbProvider).watchCategories(),
);

final debtsProvider = StreamProvider<List<DebtSummary>>(
  (ref) => ref.watch(dbProvider).watchDebts(),
);

final totalsProvider = StreamProvider.autoDispose.family<Totals, Period>(
  (ref, p) => ref.watch(dbProvider).watchTotals(start: p.start, end: p.end),
);

final entriesProvider = StreamProvider.autoDispose.family<List<EntryDetails>, EntryFilter>(
  (ref, f) => ref.watch(dbProvider).watchEntries(f),
);

enum AppTab { home, transactions, charts, more }

class TabNotifier extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.home;
  void go(AppTab tab) => state = tab;
}

final tabProvider = NotifierProvider<TabNotifier, AppTab>(TabNotifier.new);

/// The month (or all time) shown on Home.
class HomePeriodNotifier extends Notifier<Period> {
  @override
  Period build() => Period.month(DateTime.now());
  void set(Period p) => state = p;
}

final homePeriodProvider = NotifierProvider<HomePeriodNotifier, Period>(HomePeriodNotifier.new);

class TransactionsView {
  const TransactionsView({
    required this.period,
    this.type,
    this.accountId,
    this.categoryId,
    this.search = '',
  });

  final Period period;
  final EntryType? type;
  final int? accountId;
  final int? categoryId;
  final String search;

  bool get isFiltered =>
      type != null || accountId != null || categoryId != null || search.trim().isNotEmpty;

  EntryFilter get filter => EntryFilter(
    start: period.start,
    end: period.end,
    type: type,
    accountId: accountId,
    categoryId: categoryId,
    search: search,
  );
}

class TransactionsNotifier extends Notifier<TransactionsView> {
  @override
  TransactionsView build() => TransactionsView(period: Period.month(DateTime.now()));

  /// Starts over with only the given filters.
  void open(Period period, {int? accountId}) =>
      state = TransactionsView(period: period, accountId: accountId);

  void setPeriod(Period p) => state = TransactionsView(
    period: p,
    type: state.type,
    accountId: state.accountId,
    categoryId: state.categoryId,
    search: state.search,
  );

  void setSearch(String s) => state = TransactionsView(
    period: state.period,
    type: state.type,
    accountId: state.accountId,
    categoryId: state.categoryId,
    search: s,
  );

  void setFilters({EntryType? type, int? accountId, int? categoryId}) => state = TransactionsView(
    period: state.period,
    type: type,
    accountId: accountId,
    categoryId: categoryId,
    search: state.search,
  );
}

final transactionsProvider = NotifierProvider<TransactionsNotifier, TransactionsView>(
  TransactionsNotifier.new,
);
