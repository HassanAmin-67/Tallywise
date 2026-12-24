import 'package:intl/intl.dart';

/// Either one calendar month or all time.
class Period {
  Period.month(DateTime day) : month = DateTime(day.year, day.month);
  const Period.allTime() : month = null;

  final DateTime? month;

  bool get isAllTime => month == null;

  /// Inclusive start.
  DateTime? get start => month;

  /// Exclusive end.
  DateTime? get end => month == null ? null : DateTime(month!.year, month!.month + 1);

  Period shift(int months) =>
      month == null ? this : Period.month(DateTime(month!.year, month!.month + months));

  bool get isCurrentOrLater {
    final now = DateTime.now();
    return month != null && !month!.isBefore(DateTime(now.year, now.month));
  }

  String get label => month == null ? 'All time' : DateFormat.yMMMM().format(month!);

  @override
  bool operator ==(Object other) => other is Period && other.month == month;

  @override
  int get hashCode => month.hashCode;
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

String dayLabel(DateTime day) {
  final now = DateTime.now();
  if (dayOf(day) == dayOf(now)) return 'Today';
  if (dayOf(day) == DateTime(now.year, now.month, now.day - 1)) return 'Yesterday';
  return DateFormat(day.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM y').format(day);
}
