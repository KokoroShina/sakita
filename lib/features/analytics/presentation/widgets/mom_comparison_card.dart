import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../analytics_formatters.dart';
import '../providers/analytics_providers.dart';

/// Kartu komparasi pengeluaran Month-over-Month (apple-to-apple s/d tanggal X)
/// beserta grafik kurva kumulatif `fl_chart`.
class MomComparisonCard extends ConsumerWidget {
  const MomComparisonCard({super.key});

  static const Color _greenColor = Color(0xFF10B981);
  static const Color _orangeColor = Color(0xFFF59E0B);
  static const Color _redColor = Color(0xFFEF4444);
  static const Color _neutralColor = Color(0xFF64748B);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncResult = ref.watch(momComparisonProvider);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: asyncResult.when(
          data: (result) => _buildContent(context, result),
          loading: () => const SizedBox(
            height: 260,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Gagal memuat komparasi bulanan: $error',
                textAlign: TextAlign.center,
              ),
              TextButton.icon(
                onPressed: () => ref.invalidate(momComparisonProvider),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, MomComparisonResult result) {
    final theme = Theme.of(context);
    final currentMonth = AnalyticsFormatters.monthOf(result.currentYearMonth);
    final previousMonth = AnalyticsFormatters.monthOf(
      result.previousYearMonth,
    );
    final currentShort = currentMonth != null
        ? AnalyticsFormatters.shortMonthName(currentMonth)
        : result.currentYearMonth;
    final previousShort = previousMonth != null
        ? AnalyticsFormatters.shortMonthName(previousMonth)
        : result.previousYearMonth;

    final currentColor = theme.colorScheme.primary;
    final previousColor = _neutralColor;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Komparasi Bulan Lalu',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '1–${result.referenceDay} $currentShort vs '
                    '1–${result.previousMonthCutoffDay} $previousShort '
                    '(apple-to-apple)',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _DeltaBadge(result: result),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: _SpendStat(
                label: 'Bulan ini (sd tgl ${result.referenceDay})',
                amount: result.currentMonthSpendToDayX,
                color: currentColor,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _SpendStat(
                label:
                    'Bulan lalu (sd tgl ${result.previousMonthCutoffDay})',
                amount: result.previousMonthSpendToDayX,
                color: previousColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        SizedBox(
          height: 200,
          child: _CumulativeLineChart(
            series: result.cumulativeSeries,
            currentColor: currentColor,
            previousColor: previousColor,
            currentLabel: currentShort,
            previousLabel: previousShort,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            _LegendItem(
              color: currentColor,
              label: 'Bulan Ini ($currentShort)',
              dashed: false,
            ),
            _LegendItem(
              color: previousColor,
              label: 'Bulan Lalu ($previousShort)',
              dashed: true,
            ),
          ],
        ),
      ],
    );
  }

  /// Warna & label badge delta MoM.
  static ({Color color, IconData icon, String label}) deltaStyle(
    MomComparisonResult result,
  ) {
    final delta = result.deltaPercentage;
    if (delta == null) {
      return (
        color: _orangeColor,
        icon: Icons.fiber_new_rounded,
        label: 'Baru (bulan lalu Rp0)',
      );
    }
    if (delta < 0) {
      return (
        color: _greenColor,
        icon: Icons.trending_down_rounded,
        label: '${AnalyticsFormatters.percent(delta)} lebih hemat',
      );
    }
    if (delta > 0) {
      return (
        color: delta >= 10 ? _redColor : _orangeColor,
        icon: Icons.trending_up_rounded,
        label: '${AnalyticsFormatters.percent(delta)} lebih boros',
      );
    }
    return (
      color: _neutralColor,
      icon: Icons.trending_flat_rounded,
      label: 'Sama (0%)',
    );
  }
}

class _DeltaBadge extends StatelessWidget {
  const _DeltaBadge({required this.result});

  final MomComparisonResult result;

  @override
  Widget build(BuildContext context) {
    final style = MomComparisonCard.deltaStyle(result);
    return Container(
      constraints: const BoxConstraints(maxWidth: 170),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: style.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 16, color: style.color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              style.label,
              style: TextStyle(
                color: style.color,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

class _SpendStat extends StatelessWidget {
  const _SpendStat({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelSmall),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              CurrencyFormatter.formatRupiah(amount),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({
    required this.color,
    required this.label,
    required this.dashed,
  });

  final Color color;
  final String label;
  final bool dashed;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 22,
          height: 3,
          child: dashed
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(
                    3,
                    (_) => Container(width: 5, height: 3, color: color),
                  ),
                )
              : Container(color: color),
        ),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}

class _CumulativeLineChart extends StatelessWidget {
  const _CumulativeLineChart({
    required this.series,
    required this.currentColor,
    required this.previousColor,
    required this.currentLabel,
    required this.previousLabel,
  });

  final List<DailyCumulativePoint> series;
  final Color currentColor;
  final Color previousColor;
  final String currentLabel;
  final String previousLabel;

  /// Interval "cantik" (1, 2, 2.5, 5 × 10^n) untuk sumbu Y.
  static double _niceInterval(double rawInterval) {
    if (rawInterval <= 0) return 1;
    final exponent = (math.log(rawInterval) / math.ln10).floor();
    final magnitude = math.pow(10, exponent).toDouble();
    final normalized = rawInterval / magnitude;
    double nice;
    if (normalized <= 1) {
      nice = 1;
    } else if (normalized <= 2) {
      nice = 2;
    } else if (normalized <= 2.5) {
      nice = 2.5;
    } else if (normalized <= 5) {
      nice = 5;
    } else {
      nice = 10;
    }
    return nice * magnitude;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (series.isEmpty) {
      return Center(
        child: Text('Belum ada data', style: theme.textTheme.bodySmall),
      );
    }

    final lastDay = series.last.day;
    var maxValue = 0;
    for (final p in series) {
      maxValue = math.max(
        maxValue,
        math.max(p.currentMonthCumulative, p.previousMonthCumulative),
      );
    }

    final yInterval = maxValue <= 0
        ? 25000.0
        : _niceInterval(maxValue / 4);
    final maxY = maxValue <= 0
        ? yInterval * 4
        : (maxValue / yInterval).ceil() * yInterval;
    final maxX = math.max(lastDay, 2).toDouble();
    final xInterval = lastDay <= 7
        ? 1.0
        : lastDay <= 15
        ? 2.0
        : 5.0;

    final currentSpots = [
      for (final p in series)
        FlSpot(p.day.toDouble(), p.currentMonthCumulative.toDouble()),
    ];
    final previousSpots = [
      for (final p in series)
        FlSpot(p.day.toDouble(), p.previousMonthCumulative.toDouble()),
    ];

    final labelStyle = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontSize: 10,
    );

    return LineChart(
      LineChartData(
        minX: 1,
        maxX: maxX,
        minY: 0,
        maxY: maxY,
        lineBarsData: [
          LineChartBarData(
            spots: previousSpots,
            isCurved: true,
            preventCurveOverShooting: true,
            color: previousColor,
            barWidth: 2,
            isStrokeCapRound: true,
            dashArray: const [6, 4],
            dotData: const FlDotData(show: false),
          ),
          LineChartBarData(
            spots: currentSpots,
            isCurved: true,
            preventCurveOverShooting: true,
            color: currentColor,
            barWidth: 3,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: currentColor.withValues(alpha: 0.12),
            ),
          ),
        ],
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: yInterval,
          getDrawingHorizontalLine: (value) => FlLine(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            strokeWidth: 1,
          ),
        ),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 44,
              interval: yInterval,
              getTitlesWidget: (value, meta) {
                final remainder = value % yInterval;
                final aligned =
                    remainder < 0.001 || (yInterval - remainder) < 0.001;
                if (!aligned) return const SizedBox.shrink();
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Text(
                    AnalyticsFormatters.compactRupiah(value),
                    style: labelStyle,
                    textAlign: TextAlign.right,
                  ),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 24,
              interval: xInterval,
              getTitlesWidget: (value, meta) {
                final day = value.round();
                if ((value - day).abs() > 0.001 || day < 1 || day > lastDay) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('$day', style: labelStyle),
                );
              },
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) => theme.colorScheme.inverseSurface,
            getTooltipItems: (touchedSpots) {
              return touchedSpots.map((spot) {
                final isCurrent = spot.barIndex == 1;
                final label = isCurrent ? currentLabel : previousLabel;
                final prefix = isCurrent ? '' : 'Tgl ${spot.x.round()}\n';
                return LineTooltipItem(
                  '$prefix$label: '
                  '${CurrencyFormatter.formatRupiah(spot.y.round())}',
                  TextStyle(
                    color: theme.colorScheme.onInverseSurface,
                    fontSize: 11,
                    fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                  ),
                );
              }).toList();
            },
          ),
        ),
      ),
    );
  }
}
