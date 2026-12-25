import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:expense_tracker/app_lock.dart';
import 'package:expense_tracker/data/database.dart';
import 'package:expense_tracker/main.dart';
import 'package:expense_tracker/providers.dart';
import 'package:expense_tracker/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeFiles implements FileService {
  String? file;

  @override
  Future<bool> save(String name, String text, String mimeType) async {
    file = text;
    return true;
  }

  @override
  Future<String?> open() async => file;
}

class FakeReminders implements ReminderService {
  String? time;
  int debts = 0;

  @override
  Future<bool> askPermission() async => true;

  @override
  Future<void> sync(String? time, List<DebtSummary> debts) async {
    this.time = time;
    this.debts = debts.length;
  }
}

void main() {
  late AppDatabase db;
  final files = FakeFiles();
  final reminders = FakeReminders();
  var auth = AuthResult.ok;
  setUp(() => auth = AuthResult.ok);

  /// Database replies do not schedule frames, so give them a few extra turns.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester, {double textScale = 1, bool setUp = true}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625; // Pixel 7
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    db = AppDatabase(DatabaseConnection(NativeDatabase.memory(), closeStreamsSynchronously: true));
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          dbProvider.overrideWith((ref) {
            ref.onDispose(db.close);
            return db;
          }),
          authenticatorProvider.overrideWithValue((_) async => auth),
          fileServiceProvider.overrideWithValue(files),
          reminderServiceProvider.overrideWithValue(reminders),
        ],
        child: const ExpenseTrackerApp(),
      ),
    );
    await settle(tester);
    if (!setUp) return;
    await tester.enterText(find.widgetWithText(TextFormField, 'Your name'), 'Sam');
    await tester.enterText(find.widgetWithText(TextFormField, 'Cash in hand'), '1000');
    await tester.enterText(find.widgetWithText(TextFormField, 'Money in bank'), '5000');
    await tester.ensureVisible(find.text('Get started'));
    await tester.tap(find.text('Get started'));
    await settle(tester);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await settle(tester);
    await tester.tap(find.text(text).last);
    await settle(tester);
  }

  Future<void> openAdd(WidgetTester tester, String type) async {
    await tester.tap(find.byTooltip('Add'));
    await settle(tester);
    await tapText(tester, type);
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  }

  testWidgets('set up, add with a new category, edit, delete and undo', (tester) async {
    await start(tester);
    expect(find.text(r'$6,000'), findsOneWidget);

    await openAdd(tester, 'Expense');
    await tapText(tester, 'Save');
    expect(find.text('Enter an amount'), findsOneWidget);
    expect(find.text('Choose a category'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '250.50');
    await tapText(tester, 'New');
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Coffee');
    await tapText(tester, 'Save');
    await tapText(tester, 'Save');
    expect(find.text('Coffee'), findsOneWidget);
    expect(find.text(r'$5,749.50'), findsOneWidget);
    expect(find.text(r'$250.50'), findsOneWidget);

    await openAdd(tester, 'Transfer');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '100');
    await tester.tap(find.byType(DropdownButtonFormField<int>).last);
    await settle(tester);
    await tester.tap(find.textContaining('Bank').last);
    await settle(tester);
    await tapText(tester, 'Save');
    expect(find.text(r'$5,749.50'), findsOneWidget);
    expect(find.text(r'Bank  $5,100'), findsOneWidget);

    await tapText(tester, 'Transactions');
    expect(find.text('Today'), findsOneWidget);
    await tapText(tester, 'Coffee');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '300');
    await tapText(tester, 'Save');
    expect(find.text(r'-$300'), findsNWidgets(2));

    await tester.drag(find.text('Coffee'), const Offset(-400, 0));
    await settle(tester);
    expect(find.text('Coffee'), findsNothing);
    await tapText(tester, 'Undo');
    expect(find.text('Coffee'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzz');
    await settle(tester);
    expect(find.text('No matches'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('edit a category from the entry form', (tester) async {
    await start(tester);
    await openAdd(tester, 'Expense');
    await tapText(tester, 'Edit categories');
    await tester.tap(find.byTooltip('Edit Food'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Eating out');
    await tapText(tester, 'Save');
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Eating out'), findsOneWidget);
    expect(find.text('Food'), findsNothing);
    await finish(tester);
  });

  testWidgets('borrow, repay part with interest, and see it on Home', (tester) async {
    await start(tester);
    await openAdd(tester, 'Debt');
    await tapText(tester, 'I borrowed');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '500');
    await tester.enterText(find.widgetWithText(TextFormField, 'Borrowed from'), 'Ali');
    await tapText(tester, 'Save');
    expect(find.text(r'$6,500'), findsOneWidget);
    expect(find.text(r'$500'), findsOneWidget);
    await tapText(tester, 'Borrowed from Ali');
    await tapText(tester, 'Record a repayment');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '501');
    await tapText(tester, 'Save');
    expect(find.textContaining('is left. Put any extra'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '200');
    await tester.enterText(find.widgetWithText(TextFormField, 'Interest (optional)'), '10');
    await tapText(tester, 'Save');
    expect(find.text(r'$200 of $500 repaid'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    expect(find.text(r'$6,290'), findsOneWidget);
    expect(find.text(r'$300'), findsOneWidget);
    expect(find.text(r'$10'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('paying someone back settles the debt, however it is entered', (tester) async {
    await start(tester);
    Finder field(String label) => find.widgetWithText(TextFormField, label);

    await openAdd(tester, 'Debt');
    await tapText(tester, 'I paid someone back');
    expect(find.textContaining('You do not owe anyone'), findsOneWidget);

    await openAdd(tester, 'Debt');
    await tapText(tester, 'I borrowed');
    await tester.enterText(field('Amount'), '500');
    await tester.enterText(field('Borrowed from'), 'Dania');
    await tapText(tester, 'Save');

    // The direct way, for part of it.
    await openAdd(tester, 'Debt');
    await tapText(tester, 'I paid someone back');
    expect(find.text('Who did you pay back?'), findsOneWidget);
    await tapText(tester, 'Dania');
    await tester.enterText(field('Amount'), '200');
    await tapText(tester, 'Save');
    expect(find.text(r'Saved. $300 left with Dania'), findsOneWidget);

    // The mix-up: entered as lending, recognised as a repayment.
    await openAdd(tester, 'Debt');
    await tapText(tester, 'I lent');
    await tester.enterText(field('Amount'), '300');
    await tester.enterText(field('Lent to'), ' dania ');
    await tapText(tester, 'Save');
    expect(find.textContaining(r'You still owe Dania $300'), findsOneWidget);
    await tapText(tester, 'Repayment');
    expect(find.text('Repay Dania'), findsOneWidget);
    await tapText(tester, 'Save');
    expect(find.text('Settled with Dania'), findsOneWidget);
    expect(find.text(r'$6,000'), findsOneWidget);
    var debts = await db.watchDebts().first;
    expect(debts.single.isSettled, isTrue);

    // Really new money is still possible, and a settled debt does not ask.
    await openAdd(tester, 'Debt');
    await tapText(tester, 'I lent');
    await tester.enterText(field('Amount'), '50');
    await tester.enterText(field('Lent to'), 'Dania');
    await tapText(tester, 'Save');
    await openAdd(tester, 'Debt');
    await tapText(tester, 'I borrowed');
    await tester.enterText(field('Amount'), '20');
    await tester.enterText(field('Borrowed from'), 'Dania');
    await tapText(tester, 'Save');
    await tapText(tester, 'New debt');
    debts = await db.watchDebts().first;
    expect(debts.where((d) => !d.isSettled).map((d) => d.remaining).toSet(), {5000, 2000});
    await finish(tester);
  });

  testWidgets('a lender lets you keep the money', (tester) async {
    await start(tester);
    await openAdd(tester, 'Debt');
    await tapText(tester, 'I borrowed');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '500');
    await tester.enterText(find.widgetWithText(TextFormField, 'Borrowed from'), 'Dania');
    await tapText(tester, 'Save');
    await tapText(tester, 'You owe');
    await tapText(tester, 'Dania');
    await tapText(tester, 'They let me keep it');
    await tapText(tester, 'It is a gift');
    expect(find.text('Forgiven by Dania'), findsOneWidget);
    expect(find.text('Gift from Dania'), findsOneWidget);
    expect(find.text('Record a repayment'), findsNothing);
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Gifts to you'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    expect(find.text(r'$6,500'), findsOneWidget);
    await tapText(tester, 'You owe');
    await tapText(tester, 'Dania');
    await tester.tap(find.byTooltip('I owe this again'));
    await settle(tester);
    expect(find.text('left for you to repay'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('you let a borrower keep the money', (tester) async {
    await start(tester);
    await openAdd(tester, 'Debt');
    await tapText(tester, 'I lent');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '500');
    await tester.enterText(find.widgetWithText(TextFormField, 'Lent to'), 'Dania');
    await tapText(tester, 'Save');
    expect(find.text(r'$5,500'), findsOneWidget);
    await tapText(tester, 'Owed to you');
    await tapText(tester, 'Dania');
    await tapText(tester, 'Let them keep it');
    expect(find.textContaining('not counted as an expense'), findsOneWidget);
    await tapText(tester, 'It is a gift');
    expect(find.text('You let Dania keep it'), findsOneWidget);
    expect(find.text('Gift to Dania'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Gifts from you'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    expect(find.text(r'$5,500'), findsOneWidget);
    await tapText(tester, 'Owed to you');
    await tapText(tester, 'Dania');
    await tester.tap(find.byTooltip('They owe this again'));
    await settle(tester);
    expect(find.text('left for them to repay'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('locks after time away and stays locked until unlocked', (tester) async {
    await start(tester);
    expect(find.text('Unlock'), findsNothing);
    auth = AuthResult.failed;
    AppLock.grace = Duration.zero;
    addTearDown(() => AppLock.grace = const Duration(seconds: 30));
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(tester);
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(tester);
    expect(find.text('Unlock').hitTestable(), findsOneWidget);
    auth = AuthResult.ok;
    await tapText(tester, 'Unlock');
    expect(find.text('Unlock'), findsNothing);
    await finish(tester);
  });

  testWidgets('asks for a name, greets with it, and lets it change', (tester) async {
    await start(tester, setUp: false);
    await tapText(tester, 'Get started');
    expect(find.text('Enter your name'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Your name'), ' Sara ');
    await tapText(tester, 'Get started');
    expect(find.text('Hi, Sara'), findsOneWidget);
    await tapText(tester, 'More');
    await tapText(tester, 'Sara');
    await tester.enterText(find.widgetWithText(TextFormField, 'Your name'), 'Sara K');
    await tapText(tester, 'Save');
    await tapText(tester, 'Home');
    expect(find.text('Hi, Sara K'), findsOneWidget);
    // Someone who set the app up before it asked for a name.
    await db.setSetting(AppDatabase.nameKey, null);
    await settle(tester);
    expect(find.text('What should we call you?'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Your name'), 'Bo');
    await tapText(tester, 'Save');
    expect(find.text('Hi, Bo'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('leaving a form with changes asks first', (tester) async {
    await start(tester);
    await openAdd(tester, 'Expense');
    await tester.pageBack();
    await settle(tester);
    expect(find.text('Hi, Sam'), findsOneWidget);
    await openAdd(tester, 'Expense');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '5');
    await settle(tester);
    await tester.pageBack();
    await settle(tester);
    await tapText(tester, 'Cancel');
    expect(find.text('Add expense'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    await tapText(tester, 'Discard');
    expect(find.text('Hi, Sam'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('budget warns, repeat is listed, charts show the figures', (tester) async {
    await start(tester);
    await tapText(tester, 'More');
    await tapText(tester, 'Budgets');
    await tapText(tester, 'New budget');
    await tester.enterText(find.widgetWithText(TextFormField, 'Monthly limit'), '100');
    await tapText(tester, 'Save');
    expect(find.text(r'$100 left of $100'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    await tapText(tester, 'Home');

    await openAdd(tester, 'Expense');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '90');
    await tapText(tester, 'Food');
    await tapText(tester, 'Does not repeat');
    await tapText(tester, 'Every month');
    await tapText(tester, 'Save');
    expect(find.text(r'Total budget: only $10 left'), findsOneWidget);
    expect(find.text(r'$10 left of $100'), findsOneWidget);

    await tapText(tester, 'Charts');
    expect(find.text(r'$90'), findsNWidgets(2));
    expect(find.text('100%'), findsOneWidget);
    await tester.tap(find.text('Income').first);
    await settle(tester);
    expect(find.text('Nothing in this period.'), findsWidgets);
    for (final kind in ['Week', 'Year', 'Month']) {
      await tapText(tester, kind);
      await tester.drag(find.byType(ListView), const Offset(0, -1500));
      await settle(tester);
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView), const Offset(0, 3000));
      await settle(tester);
    }

    await tapText(tester, 'More');
    await tapText(tester, 'Repeating entries');
    expect(find.textContaining(r'$90 every month · Next:'), findsOneWidget);
    await tapText(tester, 'Food');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '95');
    await tapText(tester, 'Save');
    expect(find.textContaining(r'$95 every month'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('backup from one phone restores on a new one', (tester) async {
    await start(tester);
    await openAdd(tester, 'Expense');
    await tester.enterText(find.widgetWithText(TextFormField, 'Amount'), '250');
    await tapText(tester, 'Food');
    await tapText(tester, 'Save');
    await tapText(tester, 'More');
    await tester.tap(find.byType(Switch).first);
    await settle(tester);
    expect(reminders.time, '20:00');
    await tapText(tester, 'Backup and export');
    expect(find.text('No backup yet'), findsOneWidget);
    await tapText(tester, 'Save a backup');
    expect(find.textContaining('Last backup:'), findsOneWidget);
    await finish(tester);

    await start(tester, setUp: false);
    await tapText(tester, 'I have a backup to restore');
    expect(find.text('Hi, Sam'), findsOneWidget);
    expect(find.text(r'$5,750'), findsOneWidget);
    files.file = 'junk';
    await tapText(tester, 'More');
    await tapText(tester, 'Backup and export');
    await tapText(tester, 'Restore a backup');
    await tapText(tester, 'Replace');
    expect(find.text('This is not a backup file.'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('every screen fits with very large text', (tester) async {
    await start(tester, textScale: 2);
    for (final type in ['Expense', 'Income', 'Transfer', 'Debt']) {
      await openAdd(tester, type);
      if (type == 'Debt') await tapText(tester, 'I lent');
      await tester.pageBack();
      await settle(tester);
    }
    await tapText(tester, 'Transactions');
    await tapText(tester, 'Charts');
    for (final page in [
      'Sam',
      'Debts',
      'Budgets',
      'Repeating entries',
      'Accounts',
      'Categories',
      'Backup and export',
    ]) {
      await tapText(tester, 'More');
      await tapText(tester, page);
      await tester.pageBack();
      await settle(tester);
    }
    await finish(tester);
  });
}
