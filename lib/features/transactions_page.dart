import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/period.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'common.dart';

class TransactionsPage extends ConsumerStatefulWidget {
  const TransactionsPage({super.key});

  @override
  ConsumerState<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends ConsumerState<TransactionsPage> {
  late final _search = TextEditingController(text: ref.read(transactionsProvider).search);

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = ref.watch(transactionsProvider);
    final notifier = ref.read(transactionsProvider.notifier);
    final entries = ref.watch(entriesProvider(view.filter));
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(title: const Text('Transactions')),
      body: Column(
        children: [
          PeriodBar(period: view.period, onChanged: notifier.setPeriod),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              onChanged: notifier.setSearch,
              textInputAction: TextInputAction.search,
              onTapOutside: (_) => FocusScope.of(context).unfocus(),
              decoration: InputDecoration(
                hintText: 'Search note, person, category…',
                isDense: true,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: view.search.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _search.clear();
                          notifier.setSearch('');
                        },
                      ),
              ),
            ),
          ),
          _FilterRow(view),
          Expanded(
            child: entries.when(
              skipLoadingOnReload: true,
              loading: () => const SizedBox(),
              error: (e, _) => Center(child: Text('Could not load transactions: $e')),
              data: (list) => list.isEmpty
                  ? SingleChildScrollView(
                      child: Center(
                        child: Column(
                          children: [
                            EmptyState(
                              icon: Icons.search_off,
                              title: view.isFiltered ? 'No matches' : 'No transactions',
                              message: view.period.isAllTime
                                  ? 'Nothing fits these filters.'
                                  : 'Nothing in ${view.period.label}.',
                            ),
                            if (!view.period.isAllTime)
                              OutlinedButton(
                                onPressed: () => notifier.setPeriod(const Period.allTime()),
                                child: const Text('Look in all time'),
                              ),
                          ],
                        ),
                      ),
                    )
                  : _EntryList(list),
            ),
          ),
        ],
      ),
    );
  }
}

class _EntryList extends ConsumerWidget {
  const _EntryList(this.entries);
  final List<EntryDetails> entries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currency = ref.watch(currencyProvider);
    // Flattened into day headers and entries so long lists stay lazy.
    final rows = <Object>[];
    final nets = <DateTime, int>{};
    for (final e in entries) {
      final day = dayOf(e.entry.occurredAt);
      if (!nets.containsKey(day)) {
        rows.add(day);
        nets[day] = 0;
      }
      nets[day] =
          nets[day]! +
          switch (e.entry.type) {
            EntryType.income => e.entry.amount,
            EntryType.expense => -e.entry.amount,
            _ => 0,
          };
      rows.add(e);
    }
    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 48),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        if (row is DateTime) {
          final style = Theme.of(context).textTheme.labelLarge;
          return Container(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Row(
              children: [
                Expanded(child: Text(dayLabel(row), style: style)),
                Text(currency.format(nets[row]!), style: style),
              ],
            ),
          );
        }
        final details = row as EntryDetails;
        return Dismissible(
          key: ValueKey(details.entry),
          // Debt movements are managed from their debt, which a tap opens.
          direction: details.entry.debtId == null
              ? DismissDirection.endToStart
              : DismissDirection.none,
          background: Container(
            color: Theme.of(context).colorScheme.errorContainer,
            alignment: Alignment.centerRight,
            padding: const EdgeInsets.only(right: 24),
            child: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.onErrorContainer,
            ),
          ),
          // The database stream removes the row, so the widget never has to
          // disagree with the data.
          confirmDismiss: (_) async {
            await deleteWithUndo(
              ScaffoldMessenger.of(context),
              ref.read(dbProvider),
              details.entry,
            );
            return false;
          },
          child: EntryTile(details),
        );
      },
    );
  }
}

class _FilterRow extends ConsumerWidget {
  const _FilterRow(this.view);
  final TransactionsView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = [for (final b in ref.watch(balancesProvider).value ?? const []) b.account];
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    void set({EntryType? type, int? accountId, int? categoryId}) => ref
        .read(transactionsProvider.notifier)
        .setFilters(type: type, accountId: accountId, categoryId: categoryId);

    String? nameOf(int? id, Iterable<dynamic> items) =>
        id == null ? null : items.where((x) => x.id == id).firstOrNull?.name as String?;

    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          spacing: 8,
          children: [
            _FilterChip<EntryType>(
              label: 'Type',
              selected: view.type?.label,
              options: [
                for (final t in EntryType.values)
                  if (t != EntryType.debtOut) (t, t.label),
              ],
              onChanged: (t) => set(
                type: t,
                accountId: view.accountId,
                categoryId: t == EntryType.transfer || t == EntryType.debtIn
                    ? null
                    : view.categoryId,
              ),
            ),
            _FilterChip<int>(
              label: 'Account',
              selected: nameOf(view.accountId, accounts),
              options: [for (final a in accounts) (a.id, a.name)],
              onChanged: (id) => set(type: view.type, accountId: id, categoryId: view.categoryId),
            ),
            _FilterChip<int>(
              label: 'Category',
              selected: nameOf(view.categoryId, categories),
              options: [
                for (final c in categories)
                  (c.id, '${c.name} (${c.kind == CategoryKind.income ? 'income' : 'expense'})'),
              ],
              // A category belongs to one type, so an old type filter could
              // only hide everything.
              onChanged: (id) => set(
                type: id == null ? view.type : null,
                accountId: view.accountId,
                categoryId: id,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChip<T> extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String? selected;
  final List<(T, String)> options;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) => InputChip(
    label: Text(selected ?? label),
    selected: selected != null,
    showCheckmark: false,
    onDeleted: selected == null ? null : () => onChanged(null),
    deleteButtonTooltipMessage: 'Clear',
    onPressed: () async {
      final picked = await showModalBottomSheet<(T, String)>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (context) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final o in options)
                ListTile(title: Text(o.$2), onTap: () => Navigator.pop(context, o)),
            ],
          ),
        ),
      );
      if (picked != null) onChanged(picked.$1);
    },
  );
}
