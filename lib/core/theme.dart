import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/database.dart';
import 'brand.dart';

// Every colour and shared style lives here, so the design can change later
// without touching the screens.

/// See-through status and navigation bars with readable icons.
SystemUiOverlayStyle systemBars(Brightness brightness) {
  final icons = brightness == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: icons,
    statusBarBrightness: brightness,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: icons,
    systemNavigationBarContrastEnforced: false,
  );
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: denim,
    brightness: brightness,
    primary: dark ? const Color(0xFFA6D0F2) : denim,
    onPrimary: dark ? const Color(0xFF0F2740) : Colors.white,
    primaryContainer: dark ? const Color(0xFF2A4766) : const Color(0xFFDBE8F5),
    onPrimaryContainer: dark ? const Color(0xFFDCEBF8) : const Color(0xFF16304F),
    secondaryContainer: dark ? const Color(0xFF2A4766) : const Color(0xFFDBE8F5),
    onSecondaryContainer: dark ? const Color(0xFFDCEBF8) : const Color(0xFF16304F),
    surface: dark ? const Color(0xFF0E1319) : const Color(0xFFF4F6F9),
    surfaceContainerLowest: dark ? const Color(0xFF171E27) : Colors.white,
    surfaceContainerLow: dark ? const Color(0xFF171E27) : Colors.white,
    surfaceContainer: dark ? const Color(0xFF171E27) : Colors.white,
    surfaceContainerHigh: dark ? const Color(0xFF212A35) : Colors.white,
    outlineVariant: dark ? const Color(0xFF323D4A) : const Color(0xFFDAE0E8),
  );
  final base = ThemeData(colorScheme: scheme);
  final text = base.textTheme;
  // Digits share one width, so amounts line up in lists.
  const digits = [FontFeature.tabularFigures()];
  TextStyle? heavy(TextStyle? s, FontWeight w) => s?.copyWith(fontWeight: w, fontFeatures: digits);
  final corners = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  OutlineInputBorder border(Color color, [double width = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(14),
    borderSide: BorderSide(color: color, width: width),
  );
  return base.copyWith(
    textTheme: text.copyWith(
      displaySmall: heavy(text.displaySmall, FontWeight.w700),
      headlineMedium: heavy(text.headlineMedium, FontWeight.w700),
      headlineSmall: heavy(text.headlineSmall, FontWeight.w700),
      titleLarge: heavy(text.titleLarge, FontWeight.w700),
      titleMedium: heavy(text.titleMedium, FontWeight.w600),
      titleSmall: heavy(text.titleSmall, FontWeight.w600),
      labelLarge: heavy(text.labelLarge, FontWeight.w600),
    ),
    appBarTheme: AppBarTheme(
      systemOverlayStyle: systemBars(brightness),
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: heavy(
        text.titleLarge,
        FontWeight.w700,
      )?.copyWith(color: scheme.onSurface, fontSize: 22),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLowest,
      border: border(scheme.outlineVariant),
      enabledBorder: border(scheme.outlineVariant),
      focusedBorder: border(scheme.primary, 2),
      errorBorder: border(scheme.error),
      focusedErrorBorder: border(scheme.error, 2),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 52), shape: corners),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: corners,
        backgroundColor: scheme.surfaceContainerLowest,
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: corners,
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: scheme.surfaceContainerLowest,
        selectedBackgroundColor: scheme.primary,
        selectedForegroundColor: scheme.onPrimary,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainerLowest,
      selectedColor: scheme.primaryContainer,
      side: BorderSide(color: scheme.outlineVariant),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: dark ? scheme.onPrimary : powder,
    ),
    bottomAppBarTheme: BottomAppBarThemeData(color: scheme.surfaceContainerLowest),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: scheme.surfaceContainerLowest),
    snackBarTheme: SnackBarThemeData(behavior: SnackBarBehavior.floating, shape: corners),
  );
}

extension MoneyColors on BuildContext {
  bool get _dark => Theme.of(this).brightness == Brightness.dark;
  Color get incomeColor => _dark ? const Color(0xFF7FD6A4) : const Color(0xFF0E7A4B);
  Color get expenseColor => _dark ? const Color(0xFFFF9A94) : const Color(0xFFC22F3D);

  /// Chart fills. Validated as a colour-blind safe pair on card surfaces when
  /// used with a legend; text keeps the colours above.
  Color get incomeFill => _dark ? const Color(0xFF4BB487) : const Color(0xFF0E8A5F);
  Color get expenseFill => _dark ? const Color(0xFFD9484F) : const Color(0xFFD6404A);
  Color get warningColor => _dark ? const Color(0xFFFFC266) : const Color(0xFF9A5B00);

  /// The balance card and other brand surfaces.
  Color get heroColor => _dark ? const Color(0xFF274F7D) : denim;
}

const categoryColors = [
  0xFFE8710A, 0xFFD93025, 0xFFD01884, 0xFF9334E6, 0xFF3F51B5, 0xFF1A73E8, //
  0xFF00838F, 0xFF188038, 0xFF827717, 0xFF795548, 0xFF5F6368,
];

const _categoryIcons = <String, IconData>{
  'restaurant': Icons.restaurant,
  'cafe': Icons.local_cafe,
  'cart': Icons.shopping_cart,
  'bag': Icons.shopping_bag,
  'bus': Icons.directions_bus,
  'car': Icons.directions_car,
  'fuel': Icons.local_gas_station,
  'flight': Icons.flight,
  'home': Icons.home,
  'receipt': Icons.receipt_long,
  'bolt': Icons.bolt,
  'phone': Icons.smartphone,
  'wifi': Icons.wifi,
  'health': Icons.medical_services,
  'fitness': Icons.fitness_center,
  'movie': Icons.movie,
  'game': Icons.sports_esports,
  'school': Icons.school,
  'book': Icons.menu_book,
  'child': Icons.child_care,
  'pets': Icons.pets,
  'beauty': Icons.content_cut,
  'clothes': Icons.checkroom,
  'repair': Icons.build,
  'gift': Icons.card_giftcard,
  'work': Icons.work,
  'store': Icons.storefront,
  'savings': Icons.savings,
  'trending': Icons.trending_up,
  'more': Icons.more_horiz,
};

Iterable<String> get categoryIconKeys => _categoryIcons.keys;

IconData categoryIcon(String key) => _categoryIcons[key] ?? Icons.more_horiz;

extension AccountTypeUi on AccountType {
  String get label => switch (this) {
    AccountType.cash => 'Cash',
    AccountType.bank => 'Bank',
    AccountType.card => 'Card',
    AccountType.wallet => 'Wallet',
  };
  IconData get icon => switch (this) {
    AccountType.cash => Icons.payments_outlined,
    AccountType.bank => Icons.account_balance_outlined,
    AccountType.card => Icons.credit_card,
    AccountType.wallet => Icons.account_balance_wallet_outlined,
  };
}

extension EntryTypeUi on EntryType {
  String get label => switch (this) {
    EntryType.expense => 'Expense',
    EntryType.income => 'Income',
    EntryType.transfer => 'Transfer',
    EntryType.debtIn || EntryType.debtOut => 'Debt',
  };
  IconData get icon => switch (this) {
    EntryType.expense => Icons.arrow_upward,
    EntryType.income => Icons.arrow_downward,
    EntryType.transfer => Icons.swap_horiz,
    EntryType.debtIn || EntryType.debtOut => Icons.handshake_outlined,
  };
}

extension FrequencyUi on Frequency {
  String get label => switch (this) {
    Frequency.daily => 'Every day',
    Frequency.weekly => 'Every week',
    Frequency.monthly => 'Every month',
    Frequency.yearly => 'Every year',
  };
}
