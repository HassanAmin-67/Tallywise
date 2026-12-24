import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:intl/intl.dart';

import '../core/money.dart';
import 'database.dart';

const _format = 'tallywise-backup';

/// Only these settings travel with a backup; the rest belong to the phone.
const _sharedSettings = {AppDatabase.currencyKey, AppDatabase.nameKey};

/// Parents before children, so rows can be inserted in this order.
List<TableInfo> _tables(AppDatabase db) => [
  db.accounts,
  db.categories,
  db.debts,
  db.entries,
  db.budgets,
  db.recurringItems,
  db.settings,
];

/// Everything in the database as one JSON text.
Future<String> exportBackup(AppDatabase db) => db.transaction(() async {
  final data = <String, List<Map<String, Object?>>>{};
  for (final table in _tables(db)) {
    final rows = await db.customSelect('SELECT * FROM ${table.actualTableName}').get();
    data[table.actualTableName] = [
      for (final r in rows)
        if (table != db.settings || _sharedSettings.contains(r.data['key'])) r.data,
    ];
  }
  return jsonEncode({
    'format': _format,
    'version': db.schemaVersion,
    'createdAt': DateTime.now().toIso8601String(),
    'data': data,
  });
});

/// Replaces everything with the backup. Throws [FormatException], leaving the
/// current data untouched, if the backup is not usable.
Future<void> importBackup(AppDatabase db, String text) async {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    throw const FormatException('This is not a backup file.');
  }
  if (json is! Map || json['format'] != _format || json['data'] is! Map) {
    throw const FormatException('This is not a backup file.');
  }
  final version = json['version'];
  if (version is! int || version > db.schemaVersion) {
    throw const FormatException('This backup needs a newer version of the app.');
  }
  final data = json['data'] as Map;
  try {
    await db.transaction(() async {
      final tables = _tables(db);
      for (final table in tables.reversed) {
        await db.customUpdate(
          table == db.settings
              ? "DELETE FROM settings WHERE key IN ('${_sharedSettings.join("', '")}')"
              : 'DELETE FROM ${table.actualTableName}',
          updates: {table},
        );
      }
      for (final table in tables) {
        final columns = {for (final c in table.$columns) c.name};
        for (final row in (data[table.actualTableName] as List? ?? const [])) {
          final values = (row as Map).cast<String, Object?>();
          // Column names go into the statement, so accept only known ones.
          if (values.isEmpty || !columns.containsAll(values.keys)) {
            throw const FormatException();
          }
          if (table == db.settings && !_sharedSettings.contains(values['key'])) continue;
          await db.customInsert(
            'INSERT INTO ${table.actualTableName} '
            '(${values.keys.map((k) => '"$k"').join(', ')}) '
            'VALUES (${List.filled(values.length, '?').join(', ')})',
            variables: [for (final v in values.values) Variable(v)],
            updates: {table},
          );
        }
        // Reading each row back proves that its values make sense.
        await db.select(table).get();
      }
      final active = await (db.select(db.accounts)..where((a) => a.archived.equals(false))).get();
      final saved = {for (final s in await db.select(db.settings).get()) s.key: s.value};
      if (active.isEmpty || Currency.byCode(saved[AppDatabase.currencyKey]) == null) {
        throw const FormatException();
      }
    });
  } catch (_) {
    throw const FormatException('This backup is damaged. Nothing was changed.');
  }
}

/// All entries as CSV for Excel or Google Sheets.
String entriesCsv(List<EntryDetails> entries, Currency currency) {
  String cell(String text) {
    // A leading = + - or @ would make a spreadsheet run the text as a formula.
    final safe = RegExp(r'^[=+\-@\t\r]').hasMatch(text) ? "'$text" : text;
    return '"${safe.replaceAll('"', '""')}"';
  }

  final day = DateFormat('yyyy-MM-dd'), time = DateFormat('HH:mm');
  final lines = [
    'Date,Time,Type,Amount (${currency.code}),Account,To account,Category,Person,Note',
    for (final e in entries)
      [
        day.format(e.entry.occurredAt),
        time.format(e.entry.occurredAt),
        switch (e.entry.type) {
          EntryType.expense => 'Expense',
          EntryType.income => 'Income',
          EntryType.transfer => 'Transfer',
          EntryType.debtIn => 'Debt in',
          EntryType.debtOut => 'Debt out',
        },
        currency.toInput(e.entry.amount),
        cell(e.account.name),
        cell(e.toAccount?.name ?? ''),
        cell(e.category?.name ?? ''),
        cell(e.debt?.person ?? ''),
        cell(e.entry.note),
      ].join(','),
  ];
  // The byte order mark tells Excel that this is UTF-8.
  return '\uFEFF${lines.join('\r\n')}\r\n';
}
