import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../analytics_formatters.dart';
import '../providers/analytics_providers.dart';

/// Kartu komparasi pengeluaran Month-over-Month (apple-to-apple s/d tanggal X)
/// bergaya Nusantara Teal dengan kurva kumulatif `fl_chart`.
class MomComparisonCard extends ConsumerWidget {
  const MomComparisonCard({super.key});

  static const Color _greenColor = AppTheme.incomeGreen;
  static const Color _orangeColor = AppTheme.warningAmber;
  static const Color _redColor = AppTheme.expenseRed;
  static const Color _neutralColor = AppTheme.inkSecondary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncResult = ref.watch(momComparisonProvider);
    return Container(
      decoration: AppTheme.cardDecoration(radius: 18),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: asyncResult.when(
          data: (result) => _buildContent(context, result),
          loading: () => const SizedBox(
            height: 240,
            child: Center(
              child: CircularProgressIndicator(color: AppTheme.primaryTeal),
            ),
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
                icon: const SolarIcon(
                  SolarIcons.refresh,
                  style: SolarIconStyle.linear,
                  size: 16,
                  color: AppTheme.primaryTeal,
                ),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, MomComparisonResult result) {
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

    const currentColor = AppTheme.primaryTeal;
    const previousColor = AppTheme.inkTertiary;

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
                  const Row(
                    children: [
                      SolarIcon(
                        SolarIcons.chart2,
                        style: SolarIconStyle.boldDuotone,
                        size: 18,
                        color: AppTheme.primaryTeal,
                      ),
                      SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Komparasi Bulanan',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: AppTheme.inkPrimary,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '1–${result.referenceDay} $currentShort vs '
                    '1–${result.previousMonthCutoffDay} $previousShort',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            _DeltaBadge(result: result),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _SpendStat(
                label: '$currentShort (sd tgl ${result.referenceDay})',
                amount: result.currentMonthSpendToDayX,
                emphasized: true,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _SpendStat(
                label: '$previousShort (sd tgl ${result.previousMonthCutoffDay})',
                amount: result.previousMonthSpendToDayX,
                emphasized: false,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        SizedBox(
          height: 186,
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
              label: 'Periode ini ($currentShort)',
              dashed: false,
            ),
            _LegendItem(
              color: previousColor,
              label: 'Bulan lalu ($previousShort)',
              dashed: true,
            ),
          ],
        ),
      ],
    );
  }

  /// Warna & label badge delta MoM dengan copy ramah Gen Z.
  static ({Color color, IconData icon, String label}) deltaStyle(
    MomComparisonResult result,
  ) {
    final delta = result.deltaPercentage;
    if (delta == null) {
      return (
        color: AppTheme.primaryTeal,
        icon: Icons.auto_awesome_rounded,
        label: 'Baru mulai nih',
      );
    }
    if (delta < 0) {
      return (
        color: _greenColor,
        icon: Icons.south_east_rounded,
        label: 'Hemat ${AnalyticsFormatters.percent(delta)}!',
      );
    }
    if (delta > 0) {
      return (
        color: delta >= 10 ? _redColor : _orangeColor,
        icon: Icons.north_east_rounded,
        label: 'Naik ${AnalyticsFormatters.percent(delta)}',
      );
    }
    return (
      color: _neutralColor,
      icon: Icons.trending_flat_rounded,
      label: 'Stabil (0%)',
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
      constraints: const BoxConstraints(maxWidth: 156),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: style.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(style.icon, size: 14, color: style.color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              style.label,
              style: TextStyle(
                color: style.color,
                fontWeight: FontWeight.w700,
                fontSize: 11.5,
                fontFeatures: AppTheme.tabularFigures,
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
    required this.emphasized,
  });

  final String label;
  final int amount;
  final bool emphasized;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: emphasized
            ? AppTheme.tealTint.withValues(alpha: 0.6)
            : AppTheme.mutedSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: emphasized
              ? AppTheme.primaryTeal.withValues(alpha: 0.22)
              : AppTheme.coolBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppTheme.inkSecondary,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              CurrencyFormatter.formatRupiah(amount),
              style: AppTheme.numericStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w800,
                color: emphasized ? AppTheme.primaryTeal : AppTheme.inkSecondary,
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
          width: 20,
          height: 3,
          child: dashed
              ? Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: List.generate(
                    3,
                    (_) => Container(
                      width: 5,
                      height: 2.5,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                )
              : Container(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            color: AppTheme.inkSecondary,
          ),
        ),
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
    if (series.isEmpty) {
      return const Center(
        child: Text(
          'Belum ada data',
          style: TextStyle(color: AppTheme.inkSecondary, fontSize: 13),
        ),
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

    const labelStyle = TextStyle(
      color: AppTheme.inkTertiary,
      fontSize: 10,
      fontWeight: FontWeight.w500,
      fontFeatures: AppTheme.tabularFigures,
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
            barWidth: 1.8,
            isStrokeCapRound: true,
            dashArray: const [5, 4],
            dotData: const FlDotData(show: false),
          ),
          LineChartBarData(
            spots: currentSpots,
            isCurved: true,
            preventCurveOverShooting: true,
            color: currentColor,
            barWidth: 2.8,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  AppTheme.tealTint.withValues(alpha: 0.95),
                  AppTheme.tealTint.withValues(alpha: 0.0),
                ],
              ),
            ),
          ),
        ],
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          horizontalInterval: yInterval,
          getDrawingHorizontalLine: (value) => const FlLine(
            color: AppTheme.dividerColor,
            strokeWidth: 1,
            dashArray: [4, 4],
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
            tooltipBorderRadius: BorderRadius.circular(10),
            getTooltipColor: (_) => AppTheme.inkPrimary,
            getTooltipItems: (touchedSpots) {
              return touchedSpots.map((spot) {
                final isCurrent = spot.barIndex == 1;
                final label = isCurrent ? currentLabel : previousLabel;
                final prefix = isCurrent ? '' : 'Tgl ${spot.x.round()}\n';
                return LineTooltipItem(
                  '$prefix$label: '
                  '${CurrencyFormatter.formatRupiah(spot.y.round())}',
                  TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
                    fontFeatures: AppTheme.tabularFigures,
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
