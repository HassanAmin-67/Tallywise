import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../data/backup.dart';
import '../data/database.dart';
import '../providers.dart';
import '../services.dart';
import 'common.dart';

String _stamp() => DateFormat('yyyy-MM-dd').format(DateTime.now());

Future<void> saveBackup(BuildContext context, WidgetRef ref) async {
  final db = ref.read(dbProvider);
  try {
    final saved = await ref
        .read(fileServiceProvider)
        .save('tallywise-backup-${_stamp()}.json', await exportBackup(db), 'application/json');
    if (!saved) return;
    await db.setSetting(AppDatabase.lastBackupKey, DateTime.now().toIso8601String());
    if (context.mounted) showMessage(context, 'Backup saved');
  } catch (e) {
    if (context.mounted) showMessage(context, 'Could not save the backup: $e');
  }
}

/// Lets the user pick a backup file and puts its data in place.
Future<void> restoreBackup(BuildContext context, WidgetRef ref, {required bool replaces}) async {
  final db = ref.read(dbProvider);
  final messenger = ScaffoldMessenger.of(context);
  void say(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  try {
    final text = await ref.read(fileServiceProvider).open();
    if (text == null || !context.mounted) return;
    if (replaces &&
        !await confirm(
          context,
          title: 'Replace all your data?',
          message:
              'Everything in the app now is replaced by the backup. '
              'This cannot be undone.',
          action: 'Replace',
        )) {
      return;
    }
    await importBackup(db, text);
    say('Backup restored');
  } on FormatException catch (e) {
    say(e.message);
  } catch (e) {
    say('Could not open the file: $e');
  }
}

class BackupPage extends ConsumerWidget {
  const BackupPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final last = DateTime.tryParse(
      ref.watch(settingsProvider).value?[AppDatabase.lastBackupKey] ?? '',
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Backup and export')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const Text(
            'Your data is only on this phone. Save a backup to Google Drive or another safe '
            'place, so you can get it back if you lose the phone or remove the app. '
            'Anyone with the file can read it.',
          ),
          const SizedBox(height: 16),
          Panel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.save_alt),
                  title: const Text('Save a backup'),
                  subtitle: Text(
                    last == null
                        ? 'No backup yet'
                        : 'Last backup: ${DateFormat('d MMM y').format(last)}',
                  ),
                  onTap: () => saveBackup(context, ref),
                ),
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: const Text('Restore a backup'),
                  subtitle: const Text('Replaces everything in the app'),
                  onTap: () => restoreBackup(context, ref, replaces: true),
                ),
                ListTile(
                  leading: const Icon(Icons.table_chart_outlined),
                  title: const Text('Export to Excel or Sheets'),
                  subtitle: const Text('All transactions as a CSV file'),
                  onTap: () => _exportCsv(context, ref),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) async {
    try {
      final entries = await ref.read(dbProvider).getEntries(const EntryFilter());
      final saved = await ref
          .read(fileServiceProvider)
          .save(
            'tallywise-transactions-${_stamp()}.csv',
            entriesCsv(entries, ref.read(currencyProvider)),
            'text/csv',
          );
      if (saved && context.mounted) showMessage(context, 'Transactions exported');
    } catch (e) {
      if (context.mounted) showMessage(context, 'Could not export: $e');
    }
  }
}
