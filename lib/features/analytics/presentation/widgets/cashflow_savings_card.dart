import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../providers/analytics_providers.dart';

/// Kartu Pemasukan vs Pengeluaran, Selisih Bersih, batang proporsi ganda,
/// dan lencana Savings Rate Gen Z untuk bulan terpilih di Tab Analisis.
class CashflowSavingsCard extends ConsumerWidget {
  const CashflowSavingsCard({super.key});

  String _fmt(int amount, bool isVisible, {bool showPlus = false}) {
    if (!isVisible) return BalanceVisibilityNotifier.maskedBalanceText;
    final formatted = CurrencyFormatter.formatRupiah(amount);
    if (showPlus && amount > 0) return '+$formatted';
    return formatted;
  }

  static ({String label, Color fg, Color bg}) _savingsBadge(
    MonthlyCashflowSummary summary,
  ) {
    if (summary.income == 0 && summary.expense == 0) {
      return (
        label: 'Belum ada data',
        fg: AppTheme.inkSecondary,
        bg: AppTheme.mutedSurface,
      );
    }
    if (summary.net > 0 && summary.income > 0) {
      final rateRounded = summary.savingsRate.round();
      return (
        label: 'Nabung $rateRounded%',
        fg: AppTheme.incomeGreen,
        bg: AppTheme.incomeTint,
      );
    }
    if (summary.net == 0) {
      return (
        label: 'Impas',
        fg: AppTheme.warningAmber,
        bg: AppTheme.warningTint,
      );
    }
    return (
      label: 'Defisit',
      fg: AppTheme.expenseRed,
      bg: AppTheme.expenseTint,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cashflowAsync = ref.watch(selectedMonthCashflowProvider);
    final isBalanceVisible = ref.watch(balanceVisibilityProvider);

    return Container(
      decoration: AppTheme.cardDecoration(radius: 18),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: cashflowAsync.when(
          loading: () => const SizedBox(
            height: 120,
            child: Center(
              child: CircularProgressIndicator(color: AppTheme.primaryTeal),
            ),
          ),
          error: (e, _) => Text('Gagal memuat arus kas: $e'),
          data: (summary) {
            final badge = _savingsBadge(summary);
            final totalFlow = summary.income + summary.expense;
            final incomeFlex = totalFlow > 0
                ? ((summary.income / totalFlow) * 1000).round()
                : 1;
            final expenseFlex = totalFlow > 0
                ? ((summary.expense / totalFlow) * 1000).round()
                : 1;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const SolarIcon(
                      SolarIcons.moneyBag,
                      style: SolarIconStyle.boldDuotone,
                      size: 18,
                      color: AppTheme.primaryTeal,
                    ),
                    const SizedBox(width: 6),
                    const Expanded(
                      child: Text(
                        'Arus Kas & Tabungan',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: AppTheme.inkPrimary,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: badge.bg,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badge.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: badge.fg,
                          fontFeatures: AppTheme.tabularFigures,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: _FlowMetricBox(
                        label: 'Pemasukan',
                        value: _fmt(summary.income, isBalanceVisible),
                        dotColor: AppTheme.incomeGreen,
                        valueColor: AppTheme.incomeGreen,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _FlowMetricBox(
                        label: 'Pengeluaran',
                        value: _fmt(summary.expense, isBalanceVisible),
                        dotColor: AppTheme.expenseRed,
                        valueColor: AppTheme.inkPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // Clean dual proportion bar
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: SizedBox(
                    height: 9,
                    child: totalFlow == 0
                        ? Container(color: AppTheme.mutedSurface)
                        : Row(
                            children: [
                              if (incomeFlex > 0)
                                Expanded(
                                  flex: incomeFlex,
                                  child: Container(color: AppTheme.incomeGreen),
                                ),
                              if (incomeFlex > 0 && expenseFlex > 0)
                                const SizedBox(width: 3),
                              if (expenseFlex > 0)
                                Expanded(
                                  flex: expenseFlex,
                                  child: Container(color: AppTheme.expenseRed),
                                ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.mutedSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Selisih Bersih',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkSecondary,
                          ),
                        ),
                      ),
                      Text(
                        _fmt(summary.net, isBalanceVisible, showPlus: true),
                        style: AppTheme.numericStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: summary.net > 0
                              ? AppTheme.incomeGreen
                              : summary.net < 0
                              ? AppTheme.expenseRed
                              : AppTheme.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FlowMetricBox extends StatelessWidget {
  final String label;
  final String value;
  final Color dotColor;
  final Color valueColor;

  const _FlowMetricBox({
    required this.label,
    required this.value,
    required this.dotColor,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: AppTheme.mutedSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.coolBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: AppTheme.inkSecondary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTheme.numericStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
