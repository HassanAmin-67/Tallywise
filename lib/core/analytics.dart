import 'package:intl/intl.dart';

import '../data/database.dart';
import 'period.dart';

enum RangeKind { week, month, year, custom }

/// The stretch of time shown on Charts. [end] is exclusive.
class ChartRange {
  const ChartRange(this.kind, this.start, this.end);

  factory ChartRange.containing(RangeKind kind, DateTime day) => switch (kind) {
    RangeKind.week => ChartRange(
      kind,
      DateTime(day.year, day.month, day.day - day.weekday + 1),
      DateTime(day.year, day.month, day.day - day.weekday + 8),
    ),
    RangeKind.month || RangeKind.custom => ChartRange(
      kind,
      DateTime(day.year, day.month),
      DateTime(day.year, day.month + 1),
    ),
    RangeKind.year => ChartRange(kind, DateTime(day.year), DateTime(day.year + 1)),
  };

  final RangeKind kind;
  final DateTime start;
  final DateTime end;

  int get days => _daysBetween(start, end);

  ChartRange shift(int by) => switch (kind) {
    RangeKind.week => ChartRange(kind, _plus(start, 7 * by), _plus(end, 7 * by)),
    RangeKind.month => ChartRange(
      kind,
      DateTime(start.year, start.month + by),
      DateTime(start.year, start.month + by + 1),
    ),
    RangeKind.year => ChartRange(kind, DateTime(start.year + by), DateTime(start.year + by + 1)),
    RangeKind.custom => ChartRange(kind, _plus(start, days * by), _plus(end, days * by)),
  };

  bool contains(DateTime d) => !d.isBefore(start) && d.isBefore(end);

  String get label {
    final last = _plus(end, -1);
    return switch (kind) {
      RangeKind.month => DateFormat.yMMMM().format(start),
      RangeKind.year => '${start.year}',
      _ => '${DateFormat('d MMM').format(start)} – ${DateFormat('d MMM y').format(last)}',
    };
  }

  /// Days up to one quarter, months beyond that.
  List<ChartRange> get buckets {
    final byDay = days <= 92;
    final result = <ChartRange>[];
    var from = start;
    while (from.isBefore(end)) {
      final next = byDay ? _plus(from, 1) : DateTime(from.year, from.month + 1);
      final to = next.isAfter(end) ? end : next;
      result.add(ChartRange(RangeKind.custom, from, to));
      from = to;
    }
    return result;
  }
}

DateTime _plus(DateTime d, int days) => DateTime(d.year, d.month, d.day + days);

// Through UTC, because a local day can be 23 or 25 hours long.
int _daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

int sumOf(Iterable<EntryDetails> entries, EntryType type, ChartRange range) => entries
    .where((e) => e.entry.type == type && range.contains(e.entry.occurredAt))
    .fold(0, (sum, e) => sum + e.entry.amount);

/// Totals per category, largest first.
List<(Category, int)> byCategory(Iterable<EntryDetails> entries, EntryType type, ChartRange range) {
  final totals = <Category, int>{};
  for (final e in entries) {
    if (e.entry.type != type || !range.contains(e.entry.occurredAt)) continue;
    totals.update(e.category!, (v) => v + e.entry.amount, ifAbsent: () => e.entry.amount);
  }
  return [for (final e in totals.entries) (e.key, e.value)]..sort((a, b) => b.$2.compareTo(a.$2));
}

/// The total balance at the end of each bucket, up to today.
List<int> balancesOf(Iterable<EntryDetails> entries, int opening, ChartRange range, DateTime now) {
  int effect(Entry e) => switch (e.type) {
    EntryType.income || EntryType.debtIn => e.amount,
    EntryType.expense || EntryType.debtOut => -e.amount,
    EntryType.transfer => 0,
  };
  final buckets = range.buckets.where((b) => !b.start.isAfter(now)).toList();
  final changes = List.filled(buckets.length, 0);
  var balance = opening;
  for (final e in entries) {
    final at = e.entry.occurredAt;
    if (at.isBefore(range.start)) {
      balance += effect(e.entry);
    } else {
      final i = buckets.indexWhere((b) => b.contains(at));
      if (i >= 0) changes[i] += effect(e.entry);
    }
  }
  return [for (final c in changes) balance += c];
}

/// Compares like with like: a period still in progress is measured against the
/// same number of days of the one before it.
class Comparison {
  Comparison(Iterable<EntryDetails> entries, EntryType type, ChartRange range, DateTime now)
    : inProgress = range.contains(now),
      days = range.contains(now) ? _daysBetween(range.start, now) + 1 : range.days,
      current = sumOf(entries, type, range) {
    final before = range.shift(-1);
    final sameLength = _plus(before.start, days);
    final end = inProgress && sameLength.isBefore(before.end) ? sameLength : before.end;
    previous = sumOf(entries, type, ChartRange(RangeKind.custom, before.start, end));
  }

  final bool inProgress;

  /// Days that have passed in the current period.
  final int days;
  final int current;
  late final int previous;

  int get dailyAverage => current ~/ days;

  /// Null when there is nothing to compare with.
  int? get percentChange => previous == 0 ? null : ((current - previous) * 100 / previous).round();
}

/// How much of one monthly budget is used.
class BudgetStatus {
  const BudgetStatus(this.budget, this.category, this.spent);
  final Budget budget;
  final Category? category;
  final int spent;

  int get left => budget.amount - spent;
  double get share => spent / budget.amount;
  bool get isOver => spent > budget.amount;
  bool get isNear => !isOver && share >= .8;
}

/// The overall budget first, then the fullest.
List<BudgetStatus> budgetStatuses(
  List<Budget> budgets,
  List<Category> categories,
  Iterable<EntryDetails> monthEntries,
) {
  final month = monthEntries.where((e) => e.entry.type == EntryType.expense);
  return [
    for (final b in budgets)
      BudgetStatus(
        b,
        categories.where((c) => c.id == b.categoryId).firstOrNull,
        month
            .where((e) => b.categoryId == null || e.entry.categoryId == b.categoryId)
            .fold(0, (sum, e) => sum + e.entry.amount),
      ),
  ]..sort((a, b) {
    if ((a.category == null) != (b.category == null)) return a.category == null ? -1 : 1;
    return b.share.compareTo(a.share);
  });
}

EntryFilter currentMonthFilter() {
  final month = Period.month(DateTime.now());
  return EntryFilter(start: month.start, end: month.end);
}
