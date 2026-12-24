import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// A currency the user can pick. Amounts are always stored as whole minor
/// units (paise, cents), so [decimals] says how many digits those take up.
class Currency {
  const Currency(this.code, this.name, this.symbol, {this.decimals = 2, this.locale = 'en_US'});

  final String code;
  final String name;
  final String symbol;
  final int decimals;

  /// Controls digit grouping, e.g. 1,00,000 for `en_IN`.
  final String locale;

  static const all = [
    Currency('INR', 'Indian Rupee', '₹', locale: 'en_IN'),
    Currency('USD', 'US Dollar', r'$'),
    Currency('EUR', 'Euro', '€'),
    Currency('GBP', 'British Pound', '£'),
    Currency('AED', 'UAE Dirham', 'AED '),
    Currency('AUD', 'Australian Dollar', r'A$'),
    Currency('BDT', 'Bangladeshi Taka', '৳', locale: 'en_IN'),
    Currency('BRL', 'Brazilian Real', r'R$'),
    Currency('CAD', 'Canadian Dollar', r'C$'),
    Currency('CHF', 'Swiss Franc', 'CHF '),
    Currency('CNY', 'Chinese Yuan', 'CN¥'),
    Currency('IDR', 'Indonesian Rupiah', 'Rp '),
    Currency('JPY', 'Japanese Yen', '¥', decimals: 0),
    Currency('KRW', 'South Korean Won', '₩', decimals: 0),
    Currency('KWD', 'Kuwaiti Dinar', 'KWD ', decimals: 3),
    Currency('LKR', 'Sri Lankan Rupee', 'LKR '),
    Currency('MXN', 'Mexican Peso', r'MX$'),
    Currency('MYR', 'Malaysian Ringgit', 'RM '),
    Currency('NGN', 'Nigerian Naira', '₦'),
    Currency('NPR', 'Nepalese Rupee', 'NPR ', locale: 'en_IN'),
    Currency('PHP', 'Philippine Peso', '₱'),
    Currency('PKR', 'Pakistani Rupee', 'PKR ', locale: 'en_IN'),
    Currency('QAR', 'Qatari Riyal', 'QAR '),
    Currency('SAR', 'Saudi Riyal', 'SAR '),
    Currency('SGD', 'Singapore Dollar', r'S$'),
    Currency('THB', 'Thai Baht', '฿'),
    Currency('TRY', 'Turkish Lira', '₺'),
    Currency('ZAR', 'South African Rand', 'R '),
  ];

  static Currency? byCode(String? code) {
    for (final c in all) {
      if (c.code == code) return c;
    }
    return null;
  }

  int get _scale {
    var s = 1;
    for (var i = 0; i < decimals; i++) {
      s *= 10;
    }
    return s;
  }

  /// `-₹1,00,000.50`. Whole amounts drop the decimals: `₹500`.
  String format(int minor, {bool plus = false}) {
    final abs = minor.abs();
    final whole = NumberFormat.decimalPattern(locale).format(abs ~/ _scale);
    final fraction = abs % _scale;
    final tail = fraction == 0 ? '' : '.${fraction.toString().padLeft(decimals, '0')}';
    final sign = minor < 0 ? '-' : (plus && minor > 0 ? '+' : '');
    return '$sign$symbol$whole$tail';
  }

  /// [minor] rounded to whole units, for averages.
  int roundToWhole(int minor) => (minor / _scale).round() * _scale;

  /// Text for an amount field: no symbol or grouping.
  String toInput(int minor) {
    final abs = minor.abs();
    final fraction = abs % _scale;
    final tail = fraction == 0 ? '' : '.${fraction.toString().padLeft(decimals, '0')}';
    return '${abs ~/ _scale}$tail';
  }

  /// Reads an amount field without going through floating point.
  /// Returns null when the text is not a valid amount.
  int? parse(String text) {
    final m = RegExp(r'^(\d{0,12})(?:\.(\d*))?$').firstMatch(text.trim());
    if (m == null) return null;
    final whole = m.group(1)!;
    final fraction = m.group(2) ?? '';
    if (whole.isEmpty && fraction.isEmpty) return null;
    if (fraction.length > decimals) return null;
    final minor = fraction.padRight(decimals, '0');
    return (whole.isEmpty ? 0 : int.parse(whole)) * _scale + (minor.isEmpty ? 0 : int.parse(minor));
  }

  /// Blocks keystrokes that could not lead to a valid amount.
  TextInputFormatter get inputFormatter => TextInputFormatter.withFunction((oldValue, newValue) {
    // Some keyboards only offer a comma as the decimal key.
    final typedComma = newValue.text.length == oldValue.text.length + 1;
    final text = newValue.text.replaceAll(',', typedComma ? '.' : '');
    final pattern = decimals == 0 ? r'^\d{0,12}$' : '^\\d{0,12}(\\.\\d{0,$decimals})?\$';
    if (!RegExp(pattern).hasMatch(text)) return oldValue;
    if (text == newValue.text) return newValue;
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  });
}
