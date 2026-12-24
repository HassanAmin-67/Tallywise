import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/analytics.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../data/database.dart';
import '../providers.dart';
import 'common.dart';

class ChartsPage extends ConsumerStatefulWidget {
  const ChartsPage({super.key});

  @override
  ConsumerState<ChartsPage> createState() => _ChartsPageState();
}

class _ChartsPageState extends ConsumerState<ChartsPage> {
  ChartRange _range = ChartRange.containing(RangeKind.month, DateTime.now());
  EntryType _type = EntryType.expense;

  Future<void> _setKind(RangeKind kind) async {
    if (kind != RangeKind.custom) {
      setState(() => _range = ChartRange.containing(kind, DateTime.now()));
      return;
    }
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: now,
      initialDateRange: DateTimeRange(
        start: _range.start,
        end: _range.end.isAfter(now)
            ? now
            : DateTime(_range.end.year, _range.end.month, _range.end.day - 1),
      ),
    );
    if (picked == null) return;
    final last = picked.end;
    setState(
      () => _range = ChartRange(
        RangeKind.custom,
        picked.start,
        DateTime(last.year, last.month, last.day + 1),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(entriesProvider(const EntryFilter())).value;
    final accounts = ref.watch(balancesProvider).value;
    final now = DateTime.now();
    return Scaffold(
      appBar: AppBar(title: const Text('Charts')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 56),
        children: [
          Wrap(
            spacing: 8,
            children: [
              for (final (kind, label) in const [
                (RangeKind.week, 'Week'),
                (RangeKind.month, 'Month'),
                (RangeKind.year, 'Year'),
                (RangeKind.custom, 'Custom'),
              ])
                ChoiceChip(
                  label: Text(label),
                  showCheckmark: false,
                  selected: _range.kind == kind,
                  onSelected: (_) => _setKind(kind),
                ),
            ],
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Earlier',
                onPressed: () => setState(() => _range = _range.shift(-1)),
                icon: const Icon(Icons.chevron_left),
              ),
              Expanded(
                child: Text(
                  _range.label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Later',
                onPressed: _range.end.isAfter(now)
                    ? null
                    : () => setState(() => _range = _range.shift(1)),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (entries != null && accounts != null)
            if (entries.isEmpty)
              const Panel(
                child: Center(
                  child: EmptyState(
                    icon: Icons.bar_chart,
                    title: 'No figures yet',
                    message: 'Add an expense or income and its charts appear here.',
                  ),
                ),
              )
            else
              ..._charts(entries, accounts, now),
        ],
      ),
    );
  }

  List<Widget> _charts(List<EntryDetails> entries, List<AccountBalance> accounts, DateTime now) {
    final currency = ref.watch(currencyProvider);
    final spending = _type == EntryType.expense;
    final fill = spending ? context.expenseFill : context.incomeFill;
    final buckets = _range.buckets;
    final byDay = _range.days <= 92;
    final totals = [for (final b in buckets) sumOf(entries, _type, b)];
    String name(ChartRange b) => DateFormat(byDay ? 'EEE, d MMM' : 'MMM y').format(b.start);
    String tick(ChartRange b) => DateFormat(
      !byDay
          ? 'MMM'
          : buckets.length <= 7
          ? 'E'
          : _range.kind == RangeKind.month
          ? 'd'
          : 'd/M',
    ).format(b.start);

    final lastMonth = DateTime(_range.end.year, _range.end.month, _range.end.day - 1);
    final months = [
      for (var i = 5; i >= 0; i--)
        ChartRange.containing(RangeKind.month, DateTime(lastMonth.year, lastMonth.month - i)),
    ];
    final monthly = [
      for (final m in months)
        (sumOf(entries, EntryType.income, m), sumOf(entries, EntryType.expense, m)),
    ];
    final opening = accounts.fold(0, (sum, a) => sum + a.account.openingBalance);
    final balance = balancesOf(entries, opening, _range, now);

    return [
      SegmentedButton<EntryType>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: EntryType.expense, label: Text('Spending')),
          ButtonSegment(value: EntryType.income, label: Text('Income')),
        ],
        selected: {_type},
        onSelectionChanged: (s) => setState(() => _type = s.single),
      ),
      const SizedBox(height: 12),
      _Summary(Comparison(entries, _type, _range, now), _range.kind, currency),
      const SizedBox(height: 12),
      _CategoryBreakdown(byCategory(entries, _type, _range), spending, currency),
      const SizedBox(height: 12),
      _ChartPanel(
        title: spending ? 'Spending over time' : 'Income over time',
        header: [byDay ? 'Day' : 'Month', 'Amount'],
        rows: [
          for (final (i, b) in buckets.indexed)
            if (totals[i] > 0) [name(b), currency.format(totals[i])],
        ],
        child: _Bars(
          currency: currency,
          groups: [
            for (final t in totals) [t],
          ],
          colors: [fill],
          ticks: [for (final b in buckets) tick(b)],
          tooltip: (i, _) => '${name(buckets[i])}\n${currency.format(totals[i])}',
        ),
      ),
      const SizedBox(height: 12),
      _ChartPanel(
        title: 'Income and spending',
        subtitle: 'Six months',
        legend: [('Income', context.incomeFill), ('Spending', context.expenseFill)],
        header: const ['Month', 'Income', 'Spending'],
        rows: [
          for (final (i, m) in months.indexed)
            [
              DateFormat('MMM y').format(m.start),
              currency.format(monthly[i].$1),
              currency.format(monthly[i].$2),
            ],
        ],
        child: _Bars(
          currency: currency,
          groups: [
            for (final m in monthly) [m.$1, m.$2],
          ],
          colors: [context.incomeFill, context.expenseFill],
          ticks: [for (final m in months) DateFormat('MMM').format(m.start)],
          tooltip: (i, rod) =>
              '${rod == 0 ? 'Income' : 'Spending'}, ${DateFormat('MMM y').format(months[i].start)}\n'
              '${currency.format(rod == 0 ? monthly[i].$1 : monthly[i].$2)}',
        ),
      ),
      if (balance.length > 1) ...[
        const SizedBox(height: 12),
        _ChartPanel(
          title: 'Total balance',
          header: [byDay ? 'Day' : 'Month', 'Balance'],
          rows: [
            for (final (i, b) in balance.indexed)
              if (i == 0 || i == balance.length - 1 || b != balance[i - 1])
                [name(buckets[i]), currency.format(b)],
          ],
          child: _Line(
            currency: currency,
            values: balance,
            ticks: [for (final b in buckets.take(balance.length)) tick(b)],
            tooltip: (i) => '${name(buckets[i])}\n${currency.format(balance[i])}',
          ),
        ),
      ],
    ];
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.c, this.kind, this.currency);
  final Comparison c;
  final RangeKind kind;
  final Currency currency;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final unit = switch (kind) {
      RangeKind.week => 'last week',
      RangeKind.month => 'the month before',
      RangeKind.year => 'the year before',
      RangeKind.custom => 'the period before',
    };
    final than = c.inProgress ? 'the same days of $unit' : unit;
    final change = c.percentChange;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Total', style: text.bodySmall),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(currency.format(c.current), style: text.headlineMedium),
          ),
          const SizedBox(height: 4),
          Text('${currency.format(currency.roundToWhole(c.dailyAverage))} a day on average'),
          Text(switch (change) {
            null => 'Nothing to compare with from $than',
            0 => 'About the same as $than',
            > 0 => '$change% more than $than',
            _ => '${-change}% less than $than',
          }),
        ],
      ),
    );
  }
}

/// Ranked bars. Each has its icon, name, amount and share next to it, so the
/// colours never have to be told apart.
class _CategoryBreakdown extends StatefulWidget {
  const _CategoryBreakdown(this.items, this.spending, this.currency);
  final List<(Category, int)> items;
  final bool spending;
  final Currency currency;

  @override
  State<_CategoryBreakdown> createState() => _CategoryBreakdownState();
}

class _CategoryBreakdownState extends State<_CategoryBreakdown> {
  static const _short = 6;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final items = widget.items;
    final total = items.fold(0, (sum, i) => sum + i.$2);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.spending ? 'Where it went' : 'Where it came from', style: text.titleMedium),
          const SizedBox(height: 12),
          if (items.isEmpty) const Text('Nothing in this period.'),
          for (final (category, amount) in _all ? items : items.take(_short))
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                children: [
                  CategoryAvatar(category, radius: 16),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(category.name, overflow: TextOverflow.ellipsis)),
                            const SizedBox(width: 8),
                            Text(widget.currency.format(amount), style: text.titleSmall),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: LinearProgressIndicator(
                                value: amount / items.first.$2,
                                minHeight: 6,
                                borderRadius: BorderRadius.circular(3),
                                color: Color(category.color),
                                backgroundColor: Colors.transparent,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(_percent(amount / total), style: text.bodySmall),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (items.length > _short)
            TextButton(
              onPressed: () => setState(() => _all = !_all),
              child: Text(_all ? 'Show fewer' : 'Show all ${items.length}'),
            ),
        ],
      ),
    );
  }

  static String _percent(double share) => share < .01 ? '<1%' : '${(share * 100).round()}%';
}

/// A chart with its title, legend and the same figures as a table.
class _ChartPanel extends StatefulWidget {
  const _ChartPanel({
    required this.title,
    this.subtitle,
    this.legend = const [],
    required this.header,
    required this.rows,
    required this.child,
  });

  final String title;
  final String? subtitle;
  final List<(String, Color)> legend;
  final List<String> header;
  final List<List<String>> rows;
  final Widget child;

  @override
  State<_ChartPanel> createState() => _ChartPanelState();
}

class _ChartPanelState extends State<_ChartPanel> {
  bool _table = false;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    Widget row(List<String> cells, TextStyle? style) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          for (final (i, c) in cells.indexed)
            Expanded(
              child: Text(c, style: style, textAlign: i == 0 ? TextAlign.start : TextAlign.end),
            ),
        ],
      ),
    );

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.title, style: text.titleMedium),
                    if (widget.subtitle != null) Text(widget.subtitle!, style: text.bodySmall),
                  ],
                ),
              ),
              IconButton(
                tooltip: _table ? 'Show chart' : 'Show figures',
                onPressed: () => setState(() => _table = !_table),
                icon: Icon(_table ? Icons.bar_chart : Icons.table_rows_outlined),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_table) ...[
            row(widget.header, text.bodySmall),
            if (widget.rows.isEmpty) const Text('Nothing in this period.'),
            for (final r in widget.rows) row(r, text.bodyMedium),
          ] else ...[
            if (widget.legend.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Wrap(
                  spacing: 16,
                  children: [
                    for (final (label, color) in widget.legend)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: color,
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(label, style: text.bodySmall),
                        ],
                      ),
                  ],
                ),
              ),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              child: SizedBox(height: 200, child: widget.child),
            ),
          ],
        ],
      ),
    );
  }
}

/// A round step that splits [span] into at most four parts.
double _niceStep(double span) {
  if (span <= 0) return 1;
  final raw = span / 4;
  final power = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final digit = raw / power;
  return power *
      (digit <= 1
          ? 1
          : digit <= 2
          ? 2
          : digit <= 2.5
          ? 2.5
          : digit <= 5
          ? 5
          : 10);
}

String _short(double minor, Currency currency) =>
    NumberFormat.compact(locale: currency.locale).format(minor / math.pow(10, currency.decimals));

FlTitlesData _titles(
  BuildContext context,
  Currency currency,
  List<String> ticks,
  double step, {
  required double min,
  required double max,
}) {
  final style = Theme.of(context).textTheme.bodySmall;
  final every = math.max(1, (ticks.length / 7).ceil());
  const none = AxisTitles();
  return FlTitlesData(
    topTitles: none,
    rightTitles: none,
    leftTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 48,
        interval: step,
        getTitlesWidget: (value, meta) => SideTitleWidget(
          meta: meta,
          child: Text(_short(value, currency), style: style, maxLines: 1),
        ),
      ),
    ),
    bottomTitles: AxisTitles(
      sideTitles: SideTitles(
        showTitles: true,
        reservedSize: 28,
        interval: 1,
        getTitlesWidget: (value, meta) {
          final i = value.round();
          if (value != i || i < 0 || i >= ticks.length || i % every != 0) {
            return const SizedBox();
          }
          return SideTitleWidget(
            meta: meta,
            child: Text(ticks[i], style: style),
          );
        },
      ),
    ),
  );
}

FlGridData _grid(BuildContext context, double step) => FlGridData(
  drawVerticalLine: false,
  horizontalInterval: step,
  getDrawingHorizontalLine: (_) =>
      FlLine(color: Theme.of(context).colorScheme.outlineVariant, strokeWidth: 1),
);

TextStyle _tooltipStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall!
        .copyWith(color: Theme.of(context).colorScheme.onInverseSurface);

class _Bars extends StatelessWidget {
  const _Bars({
    required this.currency,
    required this.groups,
    required this.colors,
    required this.ticks,
    required this.tooltip,
  });

  final Currency currency;
  final List<List<int>> groups;
  final List<Color> colors;
  final List<String> ticks;
  final String Function(int group, int rod) tooltip;

  @override
  Widget build(BuildContext context) {
    final top = groups.expand((g) => g).fold(0, math.max).toDouble();
    if (top == 0) return const Center(child: Text('Nothing in this period.'));
    final step = _niceStep(top);
    final max = (top / step).ceil() * step;
    return LayoutBuilder(
      builder: (context, box) {
        final slot = (box.maxWidth - 48) / groups.length / colors.length;
        final width = (slot * .65).clamp(1.5, 24).toDouble();
        return BarChart(
          duration: Duration.zero,
          BarChartData(
            maxY: max,
            minY: 0,
            alignment: BarChartAlignment.spaceAround,
            borderData: FlBorderData(show: false),
            gridData: _grid(context, step),
            titlesData: _titles(context, currency, ticks, step, min: 0, max: max),
            barTouchData: BarTouchData(
              touchExtraThreshold: const EdgeInsets.symmetric(horizontal: 8, vertical: 200),
              touchTooltipData: BarTouchTooltipData(
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
                getTooltipItem: (_, group, _, rod) =>
                    BarTooltipItem(tooltip(group, rod), _tooltipStyle(context)),
              ),
            ),
            barGroups: [
              for (final (i, g) in groups.indexed)
                BarChartGroupData(
                  x: i,
                  barsSpace: 2,
                  barRods: [
                    for (final (j, v) in g.indexed)
                      BarChartRodData(
                        toY: v.toDouble(),
                        color: colors[j],
                        width: width,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(math.min(4, width / 2)),
                        ),
                      ),
                  ],
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({
    required this.currency,
    required this.values,
    required this.ticks,
    required this.tooltip,
  });

  final Currency currency;
  final List<int> values;
  final List<String> ticks;
  final String Function(int index) tooltip;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final low = values.reduce(math.min).toDouble();
    final high = values.reduce(math.max).toDouble();
    // A flat line still needs some height around it.
    final step = _niceStep(high == low ? math.max(high.abs(), 4) : high - low);
    final min = (low / step).floor() * step - (high == low ? step : 0);
    final max = (high / step).ceil() * step + (high == low ? step : 0);
    return LineChart(
      duration: Duration.zero,
      LineChartData(
        minY: min,
        maxY: max,
        borderData: FlBorderData(show: false),
        gridData: _grid(context, step),
        titlesData: _titles(context, currency, ticks, step, min: min, max: max),
        lineTouchData: LineTouchData(
          touchSpotThreshold: 40,
          touchTooltipData: LineTouchTooltipData(
            fitInsideHorizontally: true,
            fitInsideVertically: true,
            getTooltipColor: (_) => Theme.of(context).colorScheme.inverseSurface,
            getTooltipItems: (spots) => [
              for (final s in spots) LineTooltipItem(tooltip(s.x.round()), _tooltipStyle(context)),
            ],
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [for (final (i, v) in values.indexed) FlSpot(i.toDouble(), v.toDouble())],
            color: color,
            barWidth: 2,
            dotData: const FlDotData(show: false),
          ),
        ],
      ),
    );
  }
}
