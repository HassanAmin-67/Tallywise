import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_lock.dart';
import 'core/brand.dart';
import 'core/theme.dart';
import 'data/database.dart';
import 'features/setup_page.dart';
import 'features/shell.dart';
import 'providers.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  runApp(const ProviderScope(child: ExpenseTrackerApp()));
}

class ExpenseTrackerApp extends ConsumerWidget {
  const ExpenseTrackerApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    title: appName,
    debugShowCheckedModeBanner: false,
    theme: buildTheme(Brightness.light),
    darkTheme: buildTheme(Brightness.dark),
    builder: (context, child) => AnnotatedRegion(
      value: systemBars(Theme.of(context).brightness),
      child: AppLock(child: child!),
    ),
    home: ref
        .watch(settingsProvider)
        .when(
          data: (settings) => settings[AppDatabase.currencyKey] == null
              ? const SetupPage()
              : settings[AppDatabase.nameKey] == null
              ? const NamePage()
              : const Shell(),
          loading: () => const Scaffold(),
          error: (e, _) => Scaffold(
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Center(child: Text('Could not open your data.\n\n$e')),
              ),
            ),
          ),
        ),
  );
}
