import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'common.dart';
import 'entry_page.dart';

/// Entries that add themselves, such as rent or a salary.
class RecurringPage extends ConsumerWidget {
  const RecurringPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(recurringProvider).value;
    final currency = ref.watch(currencyProvider);
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Repeating entries')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openEntryPage(context, EntryType.expense, repeat: Frequency.monthly),
        icon: const Icon(Icons.add),
        label: const Text('New repeating entry'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          if (items != null && items.isEmpty)
            const EmptyState(
              icon: Icons.event_repeat,
              title: 'Nothing repeats yet',
              message: 'Rent, salary or subscriptions can add themselves on the right day.',
            )
          else
            Panel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final item in items ?? const <RecurringItem>[])
                    ListTile(
                      title: Text(
                        categories.where((c) => c.id == item.categoryId).firstOrNull?.name ??
                            item.type.label,
                      ),
                      subtitle: Text(
                        [
                          '${currency.format(item.amount)} ${item.frequency.label.toLowerCase()}',
                          item.paused
                              ? 'Paused'
                              : 'Next: ${DateFormat('d MMM y').format(item.nextAt)}',
                          if (item.note.isNotEmpty) item.note,
                        ].join(' · '),
                      ),
                      onTap: () => openEntryPage(context, item.type, recurring: item),
                      trailing: IconButton(
                        tooltip: item.paused ? 'Resume' : 'Pause',
                        icon: Icon(item.paused ? Icons.play_arrow : Icons.pause),
                        onPressed: () =>
                            ref.read(dbProvider).setRecurringPaused(item, !item.paused),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
