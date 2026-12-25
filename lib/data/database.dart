import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'database.g.dart';

enum AccountType { cash, bank, card, wallet }

enum CategoryKind { expense, income }

/// [debtIn] and [debtOut] are money moving because of a debt: borrowing,
/// lending and repayments. They change balances but are never counted as
/// income or expense.
enum EntryType { expense, income, transfer, debtIn, debtOut }

enum DebtKind { borrowed, lent }

class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 40)();
  TextColumn get type => textEnum<AccountType>()();

  /// Minor units. Negative when money was already owed, e.g. on a card.
  IntColumn get openingBalance => integer().withDefault(const Constant(0))();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

@DataClassName('Category')
class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text().withLength(min: 1, max: 40)();
  TextColumn get kind => textEnum<CategoryKind>()();
  TextColumn get icon => text()();
  IntColumn get color => integer()();
  BoolColumn get archived => boolean().withDefault(const Constant(false))();
}

@DataClassName('Entry')
@TableIndex(name: 'entries_occurred_at', columns: {#occurredAt})
@TableIndex(name: 'entries_account', columns: {#accountId})
@TableIndex(name: 'entries_to_account', columns: {#toAccountId})
@TableIndex(name: 'entries_category', columns: {#categoryId})
@TableIndex(name: 'entries_debt', columns: {#debtId})
class Entries extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get type => textEnum<EntryType>()();

  /// Minor units, always positive. [type] decides the direction.
  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
  IntColumn get accountId => integer().references(Accounts, #id)();

  /// Transfers only.
  @ReferenceName('incomingTransfers')
  IntColumn get toAccountId => integer().nullable().references(Accounts, #id)();

  /// Income and expenses only.
  IntColumn get categoryId => integer().nullable().references(Categories, #id)();
  DateTimeColumn get occurredAt => dateTime()();
  TextColumn get note => text().withDefault(const Constant(''))();

  /// Set on everything a debt created, including its interest.
  IntColumn get debtId => integer().nullable().references(Debts, #id)();

  /// Entries saved together, e.g. a repayment and its interest, share a group
  /// and are deleted together.
  IntColumn get groupId => integer().nullable()();
}

class Debts extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kind => textEnum<DebtKind>()();
  TextColumn get person => text().withLength(min: 1, max: 60)();

  /// Amount for a debt whose money is already part of the balances, so it has
  /// no entry of its own. Zero otherwise.
  IntColumn get openingAmount => integer().withDefault(const Constant(0))();
  DateTimeColumn get startedAt => dateTime()();
  DateTimeColumn get dueAt => dateTime().nullable()();
  TextColumn get note => text().withDefault(const Constant(''))();

  /// What the lender let the user keep. No money moves when that happens, so
  /// it has no entry and is neither a payment nor income.
  IntColumn get forgivenAmount => integer().withDefault(const Constant(0))();
  DateTimeColumn get forgivenAt => dateTime().nullable()();
}

/// A monthly spending limit. Without a category it covers all spending.
class Budgets extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get categoryId => integer().nullable().unique().references(Categories, #id)();

  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
}

enum Frequency { daily, weekly, monthly, yearly }

/// An income, expense or transfer that adds itself on schedule.
@DataClassName('RecurringItem')
class RecurringItems extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get type => textEnum<EntryType>()();

  // ignore: recursive_getters
  IntColumn get amount => integer().check(amount.isBiggerThanValue(0))();
  IntColumn get accountId => integer().references(Accounts, #id)();
  @ReferenceName('recurringTransfers')
  IntColumn get toAccountId => integer().nullable().references(Accounts, #id)();
  IntColumn get categoryId => integer().nullable().references(Categories, #id)();
  TextColumn get note => text().withDefault(const Constant(''))();
  TextColumn get frequency => textEnum<Frequency>()();

  /// Keeps the wanted day, e.g. the 31st, through shorter months.
  DateTimeColumn get anchor => dateTime()();
  DateTimeColumn get nextAt => dateTime()();
  BoolColumn get paused => boolean().withDefault(const Constant(false))();
}

/// The occurrence after [current], which is itself an occurrence.
DateTime nextOccurrence(DateTime anchor, DateTime current, Frequency frequency) {
  DateTime onDay(int year, int month) {
    final lastDay = DateTime(year, month + 1, 0).day;
    final day = anchor.day > lastDay ? lastDay : anchor.day;
    return DateTime(year, month, day, anchor.hour, anchor.minute);
  }

  DateTime plusDays(int days) =>
      DateTime(current.year, current.month, current.day + days, anchor.hour, anchor.minute);

  return switch (frequency) {
    Frequency.daily => plusDays(1),
    Frequency.weekly => plusDays(7),
    Frequency.monthly => onDay(current.year, current.month + 1),
    Frequency.yearly => onDay(current.year + 1, anchor.month),
  };
}

class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

class AccountBalance {
  const AccountBalance(this.account, this.balance);
  final Account account;
  final int balance;
}

class Totals {
  const Totals({this.income = 0, this.expense = 0});
  final int income;
  final int expense;
  int get net => income - expense;
}

class DebtSummary {
  const DebtSummary(this.debt, {required this.total, required this.settled});
  final Debt debt;
  final int total;
  final int settled;
  int get forgiven => debt.forgivenAmount;
  int get remaining => total - settled - forgiven;
  bool get isSettled => remaining <= 0;

  bool get isOverdue {
    final now = DateTime.now();
    return !isSettled &&
        debt.dueAt != null &&
        debt.dueAt!.isBefore(DateTime(now.year, now.month, now.day));
  }
}

class EntryDetails {
  const EntryDetails(this.entry, this.account, this.toAccount, this.category, this.debt);
  final Entry entry;
  final Account account;
  final Account? toAccount;
  final Category? category;
  final Debt? debt;
}

class EntryFilter {
  const EntryFilter({
    this.start,
    this.end,
    this.type,
    this.accountId,
    this.categoryId,
    this.debtId,
    this.search = '',
    this.limit,
  });

  final DateTime? start;
  final DateTime? end;

  /// [EntryType.debtIn] matches debt movements in both directions.
  final EntryType? type;
  final int? accountId;
  final int? categoryId;
  final int? debtId;
  final String search;
  final int? limit;

  @override
  bool operator ==(Object other) =>
      other is EntryFilter &&
      other.start == start &&
      other.end == end &&
      other.type == type &&
      other.accountId == accountId &&
      other.categoryId == categoryId &&
      other.debtId == debtId &&
      other.search == search &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(start, end, type, accountId, categoryId, debtId, search, limit);
}

/// What happened when the user asked to remove an account or category.
enum RemoveResult { deleted, archived, hasBalance, lastOne, repeats }

@DriftDatabase(tables: [Accounts, Categories, Entries, Debts, Budgets, RecurringItems, Settings])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'expense_tracker'));

  static const currencyKey = 'currency';
  static const appLockKey = 'app_lock';
  static const nameKey = 'name';

  /// Reminder time as `HH:mm`, absent when reminders are off.
  static const reminderKey = 'reminder';
  static const lastBackupKey = 'last_backup';

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await batch((b) => b.insertAll(categories, _defaultCategories));
    },
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(debts);
        await m.addColumn(entries, entries.debtId);
        await m.addColumn(entries, entries.groupId);
        await m.createIndex(entriesDebt);
      }
      if (from < 3) {
        await m.createTable(budgets);
        await m.createTable(recurringItems);
      }
      // Before version 2 the table was only just created, with these columns.
      if (from >= 2 && from < 4) {
        await m.addColumn(debts, debts.forgivenAmount);
        await m.addColumn(debts, debts.forgivenAt);
      }
    },
    beforeOpen: (_) => customStatement('PRAGMA foreign_keys = ON'),
  );

  // ---- Settings -----------------------------------------------------------

  Stream<Map<String, String>> watchSettings() =>
      select(settings).watch().map((rows) => {for (final r in rows) r.key: r.value});

  Future<void> setSetting(String key, String? value) => value == null
      ? (delete(settings)..where((s) => s.key.equals(key))).go()
      : into(settings).insertOnConflictUpdate(SettingsCompanion.insert(key: key, value: value));

  Future<bool> isSetUp() async =>
      await (select(settings)..where((s) => s.key.equals(currencyKey))).getSingleOrNull() != null;

  /// On unless the user turned it off.
  Future<bool> isAppLockOn() async =>
      (await (select(settings)..where((s) => s.key.equals(appLockKey))).getSingleOrNull())?.value !=
      'off';

  Future<void> setAppLock(bool on) => setSetting(appLockKey, on ? 'on' : 'off');

  Future<void> completeSetup({
    required String name,
    required String currencyCode,
    required int cash,
    required int bank,
  }) => transaction(() async {
    await batch(
      (b) => b.insertAll(accounts, [
        AccountsCompanion.insert(name: 'Cash', type: AccountType.cash, openingBalance: Value(cash)),
        AccountsCompanion.insert(name: 'Bank', type: AccountType.bank, openingBalance: Value(bank)),
      ]),
    );
    await setSetting(nameKey, name.trim());
    await setSetting(currencyKey, currencyCode);
  });

  // ---- Balances and totals ------------------------------------------------

  /// Every account, archived ones included, so that their sum is always the
  /// true total balance.
  Stream<List<AccountBalance>> watchBalances() => _balances().watch();

  Selectable<AccountBalance> _balances() => customSelect(
    '''
    SELECT a.*, a.opening_balance + COALESCE((
      SELECT SUM(CASE
        WHEN e.account_id = a.id AND e.to_account_id = a.id THEN 0
        WHEN e.to_account_id = a.id THEN e.amount
        WHEN e.type IN ('income', 'debtIn') THEN e.amount
        ELSE -e.amount END)
      FROM entries e WHERE e.account_id = a.id OR e.to_account_id = a.id
    ), 0) AS balance
    FROM accounts a ORDER BY a.id
    ''',
    readsFrom: {accounts, entries},
  ).map((r) => AccountBalance(accounts.map(r.data), r.read<int>('balance')));

  /// Income and expenses in [start, end). Transfers and debts are not counted.
  Stream<Totals> watchTotals({DateTime? start, DateTime? end}) {
    final sum = entries.amount.sum();
    final q = selectOnly(entries)
      ..addColumns([entries.type, sum])
      ..groupBy([entries.type]);
    if (start != null) q.where(entries.occurredAt.isBiggerOrEqualValue(start));
    if (end != null) q.where(entries.occurredAt.isSmallerThanValue(end));
    return q.watch().map((rows) {
      int of(EntryType t) {
        for (final r in rows) {
          if (r.readWithConverter(entries.type) == t) return r.read(sum) ?? 0;
        }
        return 0;
      }

      return Totals(income: of(EntryType.income), expense: of(EntryType.expense));
    });
  }

  // ---- Entries ------------------------------------------------------------

  /// Newest first.
  Stream<List<EntryDetails>> watchEntries(EntryFilter f) => _entries(f).watch();

  Future<List<EntryDetails>> getEntries(EntryFilter f) => _entries(f).get();

  Selectable<EntryDetails> _entries(EntryFilter f) {
    final to = alias(accounts, 'to_account');
    final q = select(entries).join([
      innerJoin(accounts, accounts.id.equalsExp(entries.accountId)),
      leftOuterJoin(to, to.id.equalsExp(entries.toAccountId)),
      leftOuterJoin(categories, categories.id.equalsExp(entries.categoryId)),
      leftOuterJoin(debts, debts.id.equalsExp(entries.debtId)),
    ]);
    if (f.start != null) q.where(entries.occurredAt.isBiggerOrEqualValue(f.start!));
    if (f.end != null) q.where(entries.occurredAt.isSmallerThanValue(f.end!));
    if (f.type == EntryType.debtIn) {
      q.where(
        entries.type.equalsValue(EntryType.debtIn) | entries.type.equalsValue(EntryType.debtOut),
      );
    } else if (f.type != null) {
      q.where(entries.type.equalsValue(f.type!));
    }
    if (f.debtId != null) q.where(entries.debtId.equals(f.debtId!));
    if (f.categoryId != null) q.where(entries.categoryId.equals(f.categoryId!));
    if (f.accountId != null) {
      q.where(entries.accountId.equals(f.accountId!) | entries.toAccountId.equals(f.accountId!));
    }
    final search = f.search.trim();
    if (search.isNotEmpty) {
      // instr() rather than LIKE, so % and _ are matched literally.
      Expression<bool> has(Expression<String> column) => FunctionCallExpression<int>('instr', [
        column.lower(),
        Variable.withString(search).lower(),
      ]).isBiggerThanValue(0);
      q.where(
        has(entries.note) |
            coalesce([has(categories.name), const Constant(false)]) |
            coalesce([has(debts.person), const Constant(false)]) |
            has(accounts.name) |
            coalesce([has(to.name), const Constant(false)]),
      );
    }
    q.orderBy([OrderingTerm.desc(entries.occurredAt), OrderingTerm.desc(entries.id)]);
    if (f.limit != null) q.limit(f.limit!);
    return q.map(
      (r) => EntryDetails(
        r.readTable(entries),
        r.readTable(accounts),
        r.readTableOrNull(to),
        r.readTableOrNull(categories),
        r.readTableOrNull(debts),
      ),
    );
  }

  /// Adds an entry, or replaces the one with [id].
  Future<void> saveEntry({
    int? id,
    required EntryType type,
    required int amount,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    required DateTime occurredAt,
    String note = '',
    Frequency? repeat,
  }) => transaction(() async {
    _check(type, amount, accountId, toAccountId, categoryId);
    final isTransfer = type == EntryType.transfer;
    if (repeat != null) {
      await saveRecurring(
        type: type,
        amount: amount,
        accountId: accountId,
        toAccountId: toAccountId,
        categoryId: categoryId,
        note: note,
        frequency: repeat,
        anchor: occurredAt,
        nextAt: nextOccurrence(occurredAt, occurredAt, repeat),
      );
    }
    final row = EntriesCompanion(
      id: id == null ? const Value.absent() : Value(id),
      type: Value(type),
      amount: Value(amount),
      accountId: Value(accountId),
      toAccountId: Value(isTransfer ? toAccountId : null),
      categoryId: Value(isTransfer ? null : categoryId),
      occurredAt: Value(occurredAt),
      note: Value(note.trim()),
    );
    if (id == null) {
      await into(entries).insert(row);
    } else {
      await update(entries).replace(row);
    }
  });

  static void _check(EntryType type, int amount, int accountId, int? toAccountId, int? categoryId) {
    if (amount <= 0) throw ArgumentError('Amount must be more than zero');
    if (type == EntryType.debtIn || type == EntryType.debtOut) {
      throw ArgumentError('Debt entries are saved through their debt');
    }
    final isTransfer = type == EntryType.transfer;
    if (isTransfer && (toAccountId == null || toAccountId == accountId)) {
      throw ArgumentError('A transfer needs two different accounts');
    }
    if (!isTransfer && categoryId == null) throw ArgumentError('A category is required');
  }

  // ---- Repeating entries --------------------------------------------------

  Stream<List<RecurringItem>> watchRecurring() =>
      (select(recurringItems)..orderBy([(r) => OrderingTerm.asc(r.nextAt)])).watch();

  /// [anchor] and [nextAt] are the same when the user picks a new next date.
  Future<void> saveRecurring({
    int? id,
    required EntryType type,
    required int amount,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    String note = '',
    required Frequency frequency,
    required DateTime anchor,
    required DateTime nextAt,
  }) async {
    _check(type, amount, accountId, toAccountId, categoryId);
    final isTransfer = type == EntryType.transfer;
    final row = RecurringItemsCompanion(
      type: Value(type),
      amount: Value(amount),
      accountId: Value(accountId),
      toAccountId: Value(isTransfer ? toAccountId : null),
      categoryId: Value(isTransfer ? null : categoryId),
      note: Value(note.trim()),
      frequency: Value(frequency),
      anchor: Value(anchor),
      nextAt: Value(nextAt),
    );
    if (id == null) {
      await into(recurringItems).insert(row);
    } else {
      await (update(recurringItems)..where((r) => r.id.equals(id))).write(row);
    }
  }

  Future<void> deleteRecurring(int id) =>
      (delete(recurringItems)..where((r) => r.id.equals(id))).go();

  /// Dates missed while paused are skipped, not added afterwards.
  Future<void> setRecurringPaused(RecurringItem item, bool paused) {
    var next = item.nextAt;
    if (!paused) {
      final now = DateTime.now();
      while (!next.isAfter(now)) {
        next = nextOccurrence(item.anchor, next, item.frequency);
      }
    }
    return (update(recurringItems)..where((r) => r.id.equals(item.id))).write(
      RecurringItemsCompanion(paused: Value(paused), nextAt: Value(next)),
    );
  }

  /// Adds every repeating entry that has come due. Returns how many.
  Future<int> postDueRecurring(DateTime now) => transaction(() async {
    final due = await (select(
      recurringItems,
    )..where((r) => r.paused.equals(false) & r.nextAt.isSmallerOrEqualValue(now))).get();
    var count = 0;
    for (final item in due) {
      var next = item.nextAt;
      while (!next.isAfter(now)) {
        await into(entries).insert(
          EntriesCompanion.insert(
            type: item.type,
            amount: item.amount,
            accountId: item.accountId,
            toAccountId: Value(item.toAccountId),
            categoryId: Value(item.categoryId),
            occurredAt: next,
            note: Value(item.note),
          ),
        );
        count++;
        next = nextOccurrence(item.anchor, next, item.frequency);
      }
      await (update(
        recurringItems,
      )..where((r) => r.id.equals(item.id))).write(RecurringItemsCompanion(nextAt: Value(next)));
    }
    return count;
  });

  Future<bool> _repeats(Expression<bool> where) async =>
      (await (select(recurringItems)..where((_) => where)).get()).isNotEmpty;

  // ---- Budgets ------------------------------------------------------------

  Stream<List<Budget>> watchBudgets() => select(budgets).watch();

  Future<List<Budget>> getBudgets() => select(budgets).get();

  /// Null [amount] removes the budget; null [categoryId] is the overall one.
  Future<void> setBudget(int? categoryId, int? amount) => transaction(() async {
    await (delete(budgets)..where(
          (b) => categoryId == null ? b.categoryId.isNull() : b.categoryId.equals(categoryId),
        ))
        .go();
    if (amount != null) {
      await into(budgets)
          .insert(BudgetsCompanion.insert(categoryId: Value(categoryId), amount: amount));
    }
  });

  /// Deletes an entry and anything saved together with it. Returns what was
  /// deleted, for [restoreEntries].
  Future<List<Entry>> deleteEntry(Entry entry) => transaction(() async {
    final group = entry.groupId;
    final doomed = await (select(
      entries,
    )..where((e) => group == null ? e.id.equals(entry.id) : e.groupId.equals(group))).get();
    await (delete(entries)..where((e) => e.id.isIn(doomed.map((d) => d.id)))).go();
    return doomed;
  });

  /// Undo for [deleteEntry].
  Future<void> restoreEntries(List<Entry> deleted) => batch((b) => b.insertAll(entries, deleted));

  // ---- Debts --------------------------------------------------------------

  /// Unsettled first, then by due date.
  Stream<List<DebtSummary>> watchDebts() => _debts().watch();

  Selectable<DebtSummary> _debts() =>
      customSelect(
        '''
    SELECT d.*,
      d.opening_amount + COALESCE(SUM(CASE
        WHEN e.type = CASE d.kind WHEN 'borrowed' THEN 'debtIn' ELSE 'debtOut' END
        THEN e.amount END), 0) AS total,
      COALESCE(SUM(CASE
        WHEN e.type = CASE d.kind WHEN 'borrowed' THEN 'debtOut' ELSE 'debtIn' END
        THEN e.amount END), 0) AS settled
    FROM debts d LEFT JOIN entries e ON e.debt_id = d.id
    GROUP BY d.id
    ORDER BY total <= settled + d.forgiven_amount, d.due_at IS NULL, d.due_at, d.id
    ''',
        readsFrom: {debts, entries},
      ).map(
        (r) => DebtSummary(
          debts.map(r.data),
          total: r.read<int>('total'),
          settled: r.read<int>('settled'),
        ),
      );

  Future<DebtSummary> _debt(int id) async =>
      (await _debts().get()).firstWhere((d) => d.debt.id == id);

  static EntryType principalType(DebtKind kind) =>
      kind == DebtKind.borrowed ? EntryType.debtIn : EntryType.debtOut;

  static EntryType paymentType(DebtKind kind) =>
      kind == DebtKind.borrowed ? EntryType.debtOut : EntryType.debtIn;

  /// The entry that moved the original amount, if the debt has one.
  Future<Entry?> debtPrincipal(Debt debt) =>
      (select(entries)
            ..where((e) => e.debtId.equals(debt.id) & e.type.equalsValue(principalType(debt.kind))))
          .getSingleOrNull();

  /// Adds a debt, or updates the one with [id]. Without an [accountId] the
  /// money is taken to be in the balances already and no account changes.
  Future<int> saveDebt({
    int? id,
    required DebtKind kind,
    required String person,
    required int amount,
    int? accountId,
    required DateTime startedAt,
    DateTime? dueAt,
    String note = '',
  }) => transaction(() async {
    if (amount <= 0) throw ArgumentError('Amount must be more than zero');
    final row = DebtsCompanion(
      kind: Value(kind),
      person: Value(person.trim()),
      openingAmount: Value(accountId == null ? amount : 0),
      startedAt: Value(startedAt),
      dueAt: Value(dueAt),
      note: Value(note.trim()),
    );
    final int debtId;
    if (id == null) {
      debtId = await into(debts).insert(row);
    } else {
      debtId = id;
      final old = await _debt(id);
      if (old.debt.kind != kind) throw ArgumentError('The kind of a debt cannot change');
      if (amount < old.settled + old.forgiven) {
        throw ArgumentError('More than this is already covered');
      }
      await (update(debts)..where((d) => d.id.equals(id))).write(row);
      await (delete(
        entries,
      )..where((e) => e.debtId.equals(id) & e.type.equalsValue(principalType(kind)))).go();
    }
    if (accountId != null) {
      await into(entries).insert(
        EntriesCompanion.insert(
          type: principalType(kind),
          amount: amount,
          accountId: accountId,
          occurredAt: startedAt,
          note: Value(note.trim()),
          debtId: Value(debtId),
        ),
      );
    }
    return debtId;
  });

  /// Records a full or partial repayment. [interest] is on top of [amount] and
  /// is a real expense (or income, when the user is the lender).
  Future<void> payDebt({
    required int debtId,
    required int amount,
    int interest = 0,
    required int accountId,
    required DateTime occurredAt,
    String note = '',
  }) => transaction(() async {
    final d = await _debt(debtId);
    if (amount < 0 || interest < 0 || amount + interest == 0) {
      throw ArgumentError('Amount must be more than zero');
    }
    if (amount > d.remaining) throw ArgumentError('This is more than what is left');
    final borrowed = d.debt.kind == DebtKind.borrowed;
    final group = DateTime.now().microsecondsSinceEpoch;
    EntriesCompanion entry(EntryType type, int amount, {int? categoryId}) =>
        EntriesCompanion.insert(
          type: type,
          amount: amount,
          accountId: accountId,
          occurredAt: occurredAt,
          note: Value(note.trim()),
          categoryId: Value(categoryId),
          debtId: Value(debtId),
          groupId: Value(group),
        );
    if (amount > 0) await into(entries).insert(entry(paymentType(d.debt.kind), amount));
    if (interest > 0) {
      final category = await _ensureCategory(
        'Interest',
        borrowed ? CategoryKind.expense : CategoryKind.income,
        'savings',
      );
      await into(entries).insert(
        entry(borrowed ? EntryType.expense : EntryType.income, interest, categoryId: category),
      );
    }
  });

  /// Closes a debt that will not be repaid. The two entries cancel out in the
  /// account, leaving the loss as an expense (or the gain as income).
  Future<void> writeOffDebt(int debtId) => transaction(() async {
    final d = await _debt(debtId);
    if (d.isSettled) return;
    final borrowed = d.debt.kind == DebtKind.borrowed;
    final accountId =
        (await debtPrincipal(d.debt))?.accountId ??
        (await (select(accounts)
                  ..where((a) => a.archived.equals(false))
                  ..limit(1))
                .getSingle())
            .id;
    final category = await _ensureCategory(
      'Debt written off',
      borrowed ? CategoryKind.income : CategoryKind.expense,
      'more',
    );
    final now = DateTime.now();
    for (final (type, categoryId) in [
      (paymentType(d.debt.kind), null),
      (borrowed ? EntryType.income : EntryType.expense, category),
    ]) {
      await into(entries).insert(
        EntriesCompanion.insert(
          type: type,
          amount: d.remaining,
          accountId: accountId,
          occurredAt: now,
          note: const Value('Written off'),
          categoryId: Value(categoryId),
          debtId: Value(debtId),
          groupId: Value(now.microsecondsSinceEpoch),
        ),
      );
    }
  });

  /// The lender lets the user keep what is left. Balances stay as they are.
  Future<void> forgiveDebt(int debtId, DateTime at) => transaction(() async {
    final d = await _debt(debtId);
    if (d.debt.kind != DebtKind.borrowed) {
      throw ArgumentError('Only borrowed money can become a gift to the user');
    }
    if (d.isSettled) return;
    await _setForgiven(debtId, d.forgiven + d.remaining, at);
  });

  /// Undo for [forgiveDebt]: the amount is owed again.
  Future<void> unforgiveDebt(int debtId) => _setForgiven(debtId, 0, null);

  Future<void> _setForgiven(int debtId, int amount, DateTime? at) =>
      (update(debts)..where((d) => d.id.equals(debtId))).write(
        DebtsCompanion(forgivenAmount: Value(amount), forgivenAt: Value(at)),
      );

  /// Removes a debt and every movement it caused.
  Future<void> deleteDebt(int id) => transaction(() async {
    await (delete(entries)..where((e) => e.debtId.equals(id))).go();
    await (delete(debts)..where((d) => d.id.equals(id))).go();
  });

  Future<int> _ensureCategory(String name, CategoryKind kind, String icon) async {
    final found =
        await (select(categories)
              ..where((c) => c.name.equals(name) & c.kind.equalsValue(kind))
              ..limit(1))
            .getSingleOrNull();
    return found?.id ?? await saveCategory(name: name, kind: kind, icon: icon, color: 0xFF5F6368);
  }

  Future<bool> _isUsed(Expression<bool> where) async =>
      await (select(entries)
            ..where((_) => where)
            ..limit(1))
          .getSingleOrNull() !=
      null;

  // ---- Accounts -----------------------------------------------------------

  Future<int> saveAccount({
    int? id,
    required String name,
    required AccountType type,
    required int openingBalance,
  }) async {
    final row = AccountsCompanion(
      name: Value(name.trim()),
      type: Value(type),
      openingBalance: Value(openingBalance),
    );
    if (id == null) return into(accounts).insert(row);
    await (update(accounts)..where((a) => a.id.equals(id))).write(row);
    return id;
  }

  /// Deletes an unused account. One with history is archived instead, once its
  /// balance is zero, so past entries and the total balance stay correct.
  Future<RemoveResult> removeAccount(int id) => transaction(() async {
    final active = await (select(accounts)..where((a) => a.archived.equals(false))).get();
    if (active.length == 1 && active.single.id == id) return RemoveResult.lastOne;
    if (await _repeats(
      recurringItems.accountId.equals(id) | recurringItems.toAccountId.equals(id),
    )) {
      return RemoveResult.repeats;
    }
    if (!await _isUsed(entries.accountId.equals(id) | entries.toAccountId.equals(id))) {
      await (delete(accounts)..where((a) => a.id.equals(id))).go();
      return RemoveResult.deleted;
    }
    final balances = await _balances().get();
    if (balances.firstWhere((b) => b.account.id == id).balance != 0) {
      return RemoveResult.hasBalance;
    }
    await setAccountArchived(id, true);
    return RemoveResult.archived;
  });

  Future<void> setAccountArchived(int id, bool archived) => (update(
    accounts,
  )..where((a) => a.id.equals(id))).write(AccountsCompanion(archived: Value(archived)));

  // ---- Categories ---------------------------------------------------------

  Stream<List<Category>> watchCategories() =>
      (select(categories)..orderBy([(c) => OrderingTerm.asc(c.id)])).watch();

  Future<int> saveCategory({
    int? id,
    required String name,
    required CategoryKind kind,
    required String icon,
    required int color,
  }) async {
    final row = CategoriesCompanion(
      name: Value(name.trim()),
      kind: Value(kind),
      icon: Value(icon),
      color: Value(color),
    );
    if (id == null) return into(categories).insert(row);
    await (update(categories)..where((c) => c.id.equals(id))).write(row);
    return id;
  }

  /// Deletes an unused category and archives one that has entries.
  Future<RemoveResult> removeCategory(Category category) => transaction(() async {
    final active = await (select(
      categories,
    )..where((c) => c.archived.equals(false) & c.kind.equalsValue(category.kind))).get();
    if (active.length == 1 && active.single.id == category.id) return RemoveResult.lastOne;
    if (await _repeats(recurringItems.categoryId.equals(category.id))) return RemoveResult.repeats;
    await setBudget(category.id, null);
    if (!await _isUsed(entries.categoryId.equals(category.id))) {
      await (delete(categories)..where((c) => c.id.equals(category.id))).go();
      return RemoveResult.deleted;
    }
    await setCategoryArchived(category.id, true);
    return RemoveResult.archived;
  });

  Future<void> setCategoryArchived(int id, bool archived) => (update(
    categories,
  )..where((c) => c.id.equals(id))).write(CategoriesCompanion(archived: Value(archived)));
}

CategoriesCompanion _category(CategoryKind kind, String name, String icon, int color) =>
    CategoriesCompanion.insert(name: name, kind: kind, icon: icon, color: color);

final _defaultCategories = [
  _category(CategoryKind.expense, 'Food', 'restaurant', 0xFFE8710A),
  _category(CategoryKind.expense, 'Groceries', 'cart', 0xFF188038),
  _category(CategoryKind.expense, 'Transport', 'bus', 0xFF1A73E8),
  _category(CategoryKind.expense, 'Shopping', 'bag', 0xFFD01884),
  _category(CategoryKind.expense, 'Bills', 'receipt', 0xFF9334E6),
  _category(CategoryKind.expense, 'Rent', 'home', 0xFF795548),
  _category(CategoryKind.expense, 'Health', 'health', 0xFFD93025),
  _category(CategoryKind.expense, 'Entertainment', 'movie', 0xFF3F51B5),
  _category(CategoryKind.expense, 'Education', 'school', 0xFF00838F),
  _category(CategoryKind.expense, 'Other', 'more', 0xFF5F6368),
  _category(CategoryKind.income, 'Salary', 'work', 0xFF188038),
  _category(CategoryKind.income, 'Business', 'store', 0xFF1A73E8),
  _category(CategoryKind.income, 'Gift', 'gift', 0xFFD01884),
  _category(CategoryKind.income, 'Interest', 'savings', 0xFF00838F),
  _category(CategoryKind.income, 'Other', 'more', 0xFF5F6368),
];
