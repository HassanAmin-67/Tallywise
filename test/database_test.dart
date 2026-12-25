import 'package:drift/native.dart';

import 'dart:convert';

import 'package:expense_tracker/core/analytics.dart';
import 'package:expense_tracker/core/money.dart';
import 'package:expense_tracker/core/period.dart';
import 'package:expense_tracker/data/backup.dart';
import 'package:expense_tracker/data/database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' show sqlite3;

void main() {
  late AppDatabase db;
  late int cash, bank, food, salary;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db.completeSetup(name: 'Sam', currencyCode: 'INR', cash: 1000, bank: 5000);
    final b = await db.watchBalances().first;
    cash = b[0].account.id;
    bank = b[1].account.id;
    final c = await db.watchCategories().first;
    food = c.firstWhere((c) => c.name == 'Food').id;
    salary = c.firstWhere((c) => c.name == 'Salary').id;
  });
  tearDown(() => db.close());

  Future<List<int>> balances() async =>
      (await db.watchBalances().first).map((b) => b.balance).toList();

  Future<void> expense(int amount, DateTime at, {String note = ''}) => db.saveEntry(
    type: EntryType.expense,
    amount: amount,
    accountId: cash,
    categoryId: food,
    occurredAt: at,
    note: note,
  );

  Future<void> transfer(int amount) => db.saveEntry(
    type: EntryType.transfer,
    amount: amount,
    accountId: bank,
    toAccountId: cash,
    occurredAt: DateTime(2026, 1, 5),
  );

  test('balances follow income, expenses and transfers', () async {
    expect(await balances(), [1000, 5000]);
    await db.saveEntry(
      type: EntryType.income,
      amount: 2000,
      accountId: bank,
      categoryId: salary,
      occurredAt: DateTime(2026, 1, 1),
    );
    await expense(300, DateTime(2026, 1, 2));
    await transfer(700);
    expect(await balances(), [1400, 6300]);
    final t = await db.watchTotals().first;
    expect((t.income, t.expense, t.net), (2000, 300, 1700), reason: 'transfers are not counted');
  });

  test('month totals include the first instant and exclude the next month', () async {
    final jan = Period.month(DateTime(2026, 1, 15));
    await expense(1, DateTime(2025, 12, 31, 23, 59, 59));
    await expense(10, DateTime(2026, 1, 1));
    await expense(100, DateTime(2026, 1, 31, 23, 59, 59));
    await expense(1000, DateTime(2026, 2, 1));
    expect((await db.watchTotals(start: jan.start, end: jan.end).first).expense, 110);
    expect(jan.shift(-1).label, 'December 2025');
  });

  test('edit, delete and undo keep balances right', () async {
    await expense(300, DateTime(2026, 1, 2));
    final e = (await db.watchEntries(const EntryFilter()).first).single.entry;
    await db.saveEntry(
      id: e.id,
      type: EntryType.transfer,
      amount: 500,
      accountId: cash,
      toAccountId: bank,
      categoryId: food,
      occurredAt: e.occurredAt,
    );
    expect(await balances(), [500, 5500]);
    final edited = (await db.watchEntries(const EntryFilter()).first).single.entry;
    expect(edited.categoryId, isNull);
    final deleted = await db.deleteEntry(edited);
    expect(await balances(), [1000, 5000]);
    await db.restoreEntries(deleted);
    expect(await balances(), [500, 5500]);
  });

  test('invalid entries are rejected', () async {
    expect(() => expense(0, DateTime(2026)), throwsArgumentError);
    expect(
      () => db.saveEntry(
        type: EntryType.transfer,
        amount: 5,
        accountId: cash,
        toAccountId: cash,
        occurredAt: DateTime(2026),
      ),
      throwsArgumentError,
    );
    expect(
      () => db.saveEntry(
        type: EntryType.expense,
        amount: 5,
        accountId: 999,
        categoryId: food,
        occurredAt: DateTime(2026),
      ),
      throwsA(anything),
      reason: 'foreign keys are enforced',
    );
  });

  test('filters and search', () async {
    await expense(10, DateTime(2026, 1, 1), note: '50% off Lunch');
    await expense(20, DateTime(2026, 1, 3), note: 'taxi');
    await transfer(30);
    Future<List<int>> find(EntryFilter f) async =>
        (await db.watchEntries(f).first).map((e) => e.entry.amount).toList();
    expect(await find(const EntryFilter()), [30, 20, 10]);
    expect(await find(const EntryFilter(limit: 2)), [30, 20]);
    expect(await find(const EntryFilter(search: 'lunch')), [10]);
    expect(await find(const EntryFilter(search: '%')), [10]);
    expect(await find(const EntryFilter(search: 'food')), [20, 10]);
    expect(await find(const EntryFilter(search: 'BANK')), [30]);
    expect(await find(EntryFilter(accountId: cash)), [30, 20, 10]);
    expect(await find(EntryFilter(accountId: bank)), [30]);
    expect(await find(const EntryFilter(type: EntryType.transfer)), [30]);
  });

  test('used accounts are archived only at zero balance; unused are deleted', () async {
    await expense(300, DateTime(2026, 1, 2));
    expect(await db.removeAccount(cash), RemoveResult.hasBalance);
    await expense(700, DateTime(2026, 1, 2));
    expect(await db.removeAccount(cash), RemoveResult.archived);
    expect(await db.removeAccount(bank), RemoveResult.lastOne);
    await db.setAccountArchived(cash, false);
    expect(await db.removeAccount(bank), RemoveResult.deleted);
  });

  test('used categories are archived; unused are deleted', () async {
    await expense(300, DateTime(2026, 1, 2));
    final c = await db.watchCategories().first;
    expect(await db.removeCategory(c.firstWhere((c) => c.id == food)), RemoveResult.archived);
    expect(await db.removeCategory(c.firstWhere((c) => c.name == 'Rent')), RemoveResult.deleted);
    expect((await db.watchEntries(const EntryFilter()).first).single.category!.name, 'Food');
  });

  Future<DebtSummary> debt(int id) async =>
      (await db.watchDebts().first).firstWhere((d) => d.debt.id == id);
  Future<(int, int)> totals() async {
    final t = await db.watchTotals().first;
    return (t.income, t.expense);
  }

  test('borrowing and repaying move the balance but are not income or expense', () async {
    final at = DateTime(2026, 1, 1);
    final id = await db.saveDebt(
      kind: DebtKind.borrowed,
      person: 'Ali',
      amount: 10000,
      accountId: cash,
      startedAt: at,
    );
    expect(await balances(), [11000, 5000]);
    expect(await totals(), (0, 0));
    await db.payDebt(debtId: id, amount: 4000, interest: 200, accountId: bank, occurredAt: at);
    expect(await balances(), [11000, 800]);
    expect(await totals(), (0, 200), reason: 'only interest is an expense');
    expect((await debt(id)).remaining, 6000);
    await expectLater(
      db.payDebt(debtId: id, amount: 6001, accountId: bank, occurredAt: at),
      throwsArgumentError,
    );

    // Deleting a payment takes its interest with it, and undo restores both.
    final interest =
        (await db.watchEntries(const EntryFilter(type: EntryType.expense)).first).single.entry;
    final deleted = await db.deleteEntry(interest);
    expect(deleted, hasLength(2));
    expect((await debt(id)).remaining, 10000);
    await db.restoreEntries(deleted);
    expect((await debt(id)).remaining, 6000);

    await db.payDebt(debtId: id, amount: 6000, accountId: cash, occurredAt: at);
    expect((await debt(id)).isSettled, isTrue);
    await db.deleteDebt(id);
    expect(await balances(), [1000, 5000]);
    expect(await totals(), (0, 0));
  });

  test('lending, writing off and editing a debt', () async {
    final at = DateTime(2026, 1, 1);
    final id = await db.saveDebt(
      kind: DebtKind.lent,
      person: 'Sara',
      amount: 800,
      accountId: cash,
      startedAt: at,
    );
    expect(await balances(), [200, 5000]);
    await db.payDebt(debtId: id, amount: 300, accountId: cash, occurredAt: at);
    Future<int> edit(int amount, int? account) => db.saveDebt(
      id: id,
      kind: DebtKind.lent,
      person: 'Sara K',
      amount: amount,
      accountId: account,
      startedAt: at,
    );
    await expectLater(edit(299, cash), throwsArgumentError);
    await edit(900, bank);
    expect(await balances(), [1300, 4100]);
    await db.writeOffDebt(id);
    expect(await balances(), [1300, 4100], reason: 'the money had already left');
    expect(await totals(), (0, 600));
    expect((await debt(id)).isSettled, isTrue);
    await edit(900, null);
    expect((await debt(id)).total, 900);
    expect(await balances(), [1300, 5000]);
  });

  test('an old debt already in the balances changes no account', () async {
    final id = await db.saveDebt(
      kind: DebtKind.borrowed,
      person: 'Ali',
      amount: 500,
      startedAt: DateTime(2025),
    );
    expect(await balances(), [1000, 5000]);
    expect((await debt(id)).remaining, 500);
  });

  test('upgrading a version 1 database keeps everything', () async {
    final old = AppDatabase(
      NativeDatabase.memory(
        setup: (raw) {
          raw.execute('''
CREATE TABLE accounts (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, type TEXT NOT NULL, opening_balance INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0 CHECK (archived IN (0, 1)));
CREATE TABLE categories (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, kind TEXT NOT NULL, icon TEXT NOT NULL, color INTEGER NOT NULL, archived INTEGER NOT NULL DEFAULT 0 CHECK (archived IN (0, 1)));
CREATE TABLE entries (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, type TEXT NOT NULL, amount INTEGER NOT NULL CHECK(amount > 0), account_id INTEGER NOT NULL REFERENCES accounts (id), to_account_id INTEGER NULL REFERENCES accounts (id), category_id INTEGER NULL REFERENCES categories (id), occurred_at INTEGER NOT NULL, note TEXT NOT NULL DEFAULT '');
CREATE TABLE settings ("key" TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY ("key"));
INSERT INTO accounts (name, type, opening_balance) VALUES ('Cash', 'cash', 1000);
INSERT INTO categories (name, kind, icon, color) VALUES ('Tea', 'expense', 'cafe', 1);
INSERT INTO entries (type, amount, account_id, category_id, occurred_at, note) VALUES ('expense', 250, 1, 1, 1767225600, 'chai');
INSERT INTO settings VALUES ('currency', 'INR');
PRAGMA user_version = 1;
''');
        },
      ),
    );
    addTearDown(old.close);
    expect((await old.watchBalances().first).single.balance, 750);
    final e = (await old.watchEntries(const EntryFilter()).first).single;
    expect((e.category!.name, e.entry.note, e.debt), ('Tea', 'chai', null));
    expect(await old.watchSettings().first, {'currency': 'INR'});
    expect(await old.watchBudgets().first, isEmpty);
    await old.saveDebt(
      kind: DebtKind.borrowed,
      person: 'Ali',
      amount: 50,
      accountId: 1,
      startedAt: DateTime(2026),
    );
    expect((await old.watchBalances().first).single.balance, 800);
  });

  test('forgiven money is a gift: no balance change, no income, and undoable', () async {
    final at = DateTime(2026, 1, 1);
    final id = await db.saveDebt(
      kind: DebtKind.borrowed,
      person: 'Dania',
      amount: 5000,
      accountId: cash,
      startedAt: at,
    );
    await db.payDebt(debtId: id, amount: 2000, accountId: cash, occurredAt: at);
    final before = await balances();
    await db.forgiveDebt(id, DateTime(2026, 2, 3));
    var d = await debt(id);
    expect((d.remaining, d.settled, d.forgiven, d.isSettled), (0, 2000, 3000, true));
    expect(d.debt.forgivenAt, DateTime(2026, 2, 3));
    expect(await balances(), before);
    expect(await totals(), (0, 0));
    await expectLater(
      db.payDebt(debtId: id, amount: 1, accountId: cash, occurredAt: at),
      throwsArgumentError,
    );

    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);
    await importBackup(other, await exportBackup(db));
    expect((await other.watchDebts().first).single.forgiven, 3000);

    await db.unforgiveDebt(id);
    d = await debt(id);
    expect((d.remaining, d.forgiven), (3000, 0));

    final lent = await db.saveDebt(
      kind: DebtKind.lent,
      person: 'Ali',
      amount: 500,
      accountId: cash,
      startedAt: at,
    );
    final lentBefore = await balances();
    await db.payDebt(debtId: lent, amount: 200, accountId: cash, occurredAt: at);
    await db.forgiveDebt(lent, at);
    expect(((await debt(lent)).remaining, (await debt(lent)).forgiven), (0, 300));
    expect(await balances(), [lentBefore[0] + 200, lentBefore[1]]);
    expect(await totals(), (0, 0));
  });

  test('upgrading a version 3 database keeps its debts', () async {
    // Version 3 is version 4 without the two gift columns.
    final raw = sqlite3.openInMemory();
    final v4 = AppDatabase(NativeDatabase.opened(raw, closeUnderlyingOnClose: false));
    await v4.completeSetup(name: 'Sam', currencyCode: 'INR', cash: 1000, bank: 0);
    final account = (await v4.watchBalances().first).first.account.id;
    final id = await v4.saveDebt(
      kind: DebtKind.borrowed,
      person: 'Dania',
      amount: 500,
      accountId: account,
      startedAt: DateTime(2026),
    );
    await v4.close();
    raw.execute('ALTER TABLE debts DROP COLUMN forgiven_amount');
    raw.execute('ALTER TABLE debts DROP COLUMN forgiven_at');
    raw.execute('PRAGMA user_version = 3');

    final upgraded = AppDatabase(NativeDatabase.opened(raw));
    addTearDown(upgraded.close);
    expect((await upgraded.watchDebts().first).single.remaining, 500);
    expect((await upgraded.watchBalances().first).first.balance, 1500);
    await upgraded.forgiveDebt(id, DateTime(2026));
    expect((await upgraded.watchDebts().first).single.isSettled, isTrue);
  });

  test('repeating entries keep their day and catch up once', () async {
    final jan31 = DateTime(2026, 1, 31, 9);
    await db.saveEntry(
      type: EntryType.expense,
      amount: 100,
      accountId: cash,
      categoryId: food,
      occurredAt: jan31,
      repeat: Frequency.monthly,
    );
    expect(await db.postDueRecurring(DateTime(2026, 4, 30, 10)), 3);
    expect(await db.postDueRecurring(DateTime(2026, 4, 30, 10)), 0);
    final days = (await db.watchEntries(const EntryFilter()).first)
        .map((e) => (e.entry.occurredAt.month, e.entry.occurredAt.day))
        .toList();
    expect(days, [(4, 30), (3, 31), (2, 28), (1, 31)]);
    expect((await balances()).first, 600);

    final item = (await db.watchRecurring().first).single;
    expect(item.nextAt, DateTime(2026, 5, 31, 9));
    expect(await db.removeAccount(cash), RemoveResult.repeats);
    await db.setRecurringPaused(item, true);
    expect(await db.postDueRecurring(DateTime(2026, 9)), 0);
    await db.deleteRecurring(item.id);
    expect(await db.removeAccount(cash), RemoveResult.hasBalance);
  });

  test('other repeat intervals', () {
    final leap = DateTime(2024, 2, 29);
    expect(nextOccurrence(leap, leap, Frequency.yearly), DateTime(2025, 2, 28));
    expect(
      nextOccurrence(leap, DateTime(2027, 2, 28), Frequency.yearly),
      leap.copyWith(year: 2028),
    );
    expect(nextOccurrence(leap, leap, Frequency.weekly), DateTime(2024, 3, 7));
    expect(nextOccurrence(leap, leap, Frequency.daily), DateTime(2024, 3, 1));
  });

  test('budgets count only spending in their category', () async {
    await db.setBudget(null, 1000);
    await db.setBudget(food, 100);
    await db.setBudget(food, 200);
    await expense(170, DateTime(2026, 1, 2));
    await transfer(500);
    final s = budgetStatuses(
      await db.watchBudgets().first,
      await db.watchCategories().first,
      await db.watchEntries(const EntryFilter()).first,
    );
    expect(s.map((b) => (b.category?.name, b.spent, b.budget.amount)), [
      (null, 170, 1000),
      ('Food', 170, 200),
    ]);
    expect(s.last.isNear, isTrue);
    await db.setBudget(null, null);
    expect(await db.watchBudgets().first, hasLength(1));
  });

  test('backup restores everything into another database', () async {
    await expense(300, DateTime(2026, 1, 2), note: 'Tea "special"');
    final id = await db.saveDebt(
      kind: DebtKind.borrowed,
      person: 'Ali',
      amount: 500,
      accountId: cash,
      startedAt: DateTime(2026),
      dueAt: DateTime(2026, 6),
    );
    await db.payDebt(
      debtId: id,
      amount: 100,
      interest: 5,
      accountId: bank,
      occurredAt: DateTime(2026, 2),
    );
    await db.setBudget(food, 900);
    await db.setAppLock(false);
    final backup = await exportBackup(db);

    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);
    await importBackup(other, backup);
    expect((await other.watchBalances().first).map((b) => b.balance), await balances());
    expect((await other.watchDebts().first).single.remaining, 400);
    expect((await other.watchDebts().first).single.debt.dueAt, DateTime(2026, 6));
    expect((await other.watchBudgets().first).single.amount, 900);
    expect(await other.watchSettings().first, {'name': 'Sam', 'currency': 'INR'});
    expect(await other.isAppLockOn(), isTrue, reason: 'the lock belongs to the phone');
    expect(jsonDecode(await exportBackup(other))['data'], jsonDecode(backup)['data']);
  });

  test('a bad backup changes nothing', () async {
    await expense(300, DateTime(2026, 1, 2));
    final before = await balances();
    final good = jsonDecode(await exportBackup(db)) as Map<String, dynamic>;
    String broken(void Function(Map<String, dynamic> json) damage) {
      final copy = jsonDecode(jsonEncode(good)) as Map<String, dynamic>;
      damage(copy);
      return jsonEncode(copy);
    }

    for (final text in [
      'hello',
      '{}',
      broken((j) => j['version'] = 99),
      broken((j) => j['data']['entries'][0]['type'] = 'nonsense'),
      broken((j) => j['data']['entries'][0]['account_id'] = 99),
      broken((j) => j['data']['entries'][0]['amount'] = -5),
      broken((j) => j['data']['entries'][0]['x") --'] = 1),
      broken((j) => j['data']['accounts'] = <Object>[]),
      broken((j) => j['data']['settings'] = <Object>[]),
    ]) {
      await expectLater(importBackup(db, text), throwsFormatException, reason: text);
      expect(await balances(), before);
    }
  });

  test('CSV is quoted and cannot run formulas', () async {
    await expense(30050, DateTime(2026, 1, 2, 9, 5), note: '=1+1, "x"');
    final csv = entriesCsv(
      await db.watchEntries(const EntryFilter()).first,
      Currency.byCode('INR')!,
    );
    expect(csv, contains('2026-01-02,09:05,Expense,300.50,"Cash","","Food","","\'=1+1, ""x"""'));
  });

  test('chart figures', () async {
    await expense(100, DateTime(2026, 1, 5));
    await expense(900, DateTime(2026, 1, 25));
    await expense(150, DateTime(2026, 2, 3));
    await transfer(50);
    final all = await db.watchEntries(const EntryFilter()).first;
    final feb = ChartRange.containing(RangeKind.month, DateTime(2026, 2, 10));
    final now = DateTime(2026, 2, 10, 12);
    final c = Comparison(all, EntryType.expense, feb, now);
    expect(
      (c.days, c.current, c.previous, c.percentChange, c.dailyAverage),
      (10, 150, 100, 50, 15),
    );
    final finished = Comparison(all, EntryType.expense, feb, DateTime(2026, 3, 5));
    expect((finished.days, finished.previous), (28, 1000));
    expect(byCategory(all, EntryType.expense, feb).single.$2, 150);
    final b = balancesOf(all, 6000, feb, now);
    expect((b.length, b.first, b.last), (10, 5000, 4850));
    final week = ChartRange.containing(RangeKind.week, DateTime(2026, 1, 1));
    expect(
      (week.start, week.end, week.buckets.length),
      (DateTime(2025, 12, 29), DateTime(2026, 1, 5), 7),
    );
    expect(ChartRange.containing(RangeKind.year, now).buckets, hasLength(12));
  });

  test('money formats and parses exactly', () {
    final inr = Currency.byCode('INR')!,
        jpy = Currency.byCode('JPY')!,
        kwd = Currency.byCode('KWD')!;
    expect(inr.format(10000050), '₹1,00,000.50');
    expect(inr.format(-50000), '-₹500');
    expect(inr.format(5, plus: true), '+₹0.05');
    expect(jpy.format(1234), '¥1,234');
    expect(inr.parse('0.1'), 10);
    expect(inr.parse('1234.56'), 123456);
    expect(inr.parse('.5'), 50);
    expect(inr.parse('1.234'), isNull);
    expect(inr.parse('.'), isNull);
    expect(inr.parse(''), isNull);
    expect(jpy.parse('12'), 12);
    expect(kwd.parse('1.5'), 1500);
    expect(inr.parse('999999999999.99'), 99999999999999);
    expect(inr.parse(inr.toInput(123405)), 123405);
  });

  test('amount field accepts a comma decimal and pasted grouping', () {
    final f = Currency.byCode('INR')!.inputFormatter;
    TextEditingValue v(String s) => TextEditingValue(text: s);
    expect(f.formatEditUpdate(v('12'), v('12,')).text, '12.');
    expect(f.formatEditUpdate(v(''), v('1,234.50')).text, '1234.50');
    expect(f.formatEditUpdate(v('1.25'), v('1.256')).text, '1.25');
    expect(f.formatEditUpdate(v('1'), v('1a')).text, '1');
  });
}
