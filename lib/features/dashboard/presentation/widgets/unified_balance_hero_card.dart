import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/hero_doodle_painter.dart';
import '../../../analytics/domain/finance_metrics_calculator.dart';
import '../../../analytics/presentation/providers/analytics_providers.dart';
import '../../../analytics/presentation/widgets/monthly_budget_dialog.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';

/// Kartu Hero Nusantara Teal terpadu di Tab Beranda:
/// - Zona atas: `Total Saldo` + Eye Privacy Toggle + ringkasan `Masuk` / `Keluar` bulan ini.
/// - Zona bawah (di dalam kartu yang sama): tray frosted-white `Jatah Aman Hari Ini`
///   yang membuka dialog pengaturan anggaran saat diketuk.
class UnifiedBalanceHeroCard extends ConsumerWidget {
  const UnifiedBalanceHeroCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isVisible = ref.watch(balanceVisibilityProvider);
    final totalBalanceAsync = ref.watch(totalBalanceProvider);
    final cashflowAsync = ref.watch(currentMonthCashflowProvider);
    final safeToSpendAsync = ref.watch(currentMonthSafeToSpendProvider);

    final totalBalance = totalBalanceAsync.asData?.value;
    final cashflow = cashflowAsync.asData?.value ?? MonthlyCashflowSummary.zero;

    return Container(
      decoration: AppTheme.heroDecoration(radius: 22),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: CustomPaint(
          painter: const HeroDoodlePainter(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header: Total Saldo + Eye Privacy Toggle
                Row(
                  children: [
                    Text(
                      'Total Saldo',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.85),
                        letterSpacing: 0.1,
                      ),
                    ),
                    const Spacer(),
                    Tooltip(
                      message: isVisible
                          ? 'Sembunyikan saldo'
                          : 'Tampilkan saldo',
                      child: Material(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          key: const Key('hero_balance_visibility_toggle'),
                          borderRadius: BorderRadius.circular(999),
                          onTap: () => ref
                              .read(balanceVisibilityProvider.notifier)
                              .toggle(),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SolarIcon(
                                  isVisible
                                      ? SolarIcons.eye
                                      : SolarIcons.eyeClosed,
                                  style: SolarIconStyle.boldDuotone,
                                  size: 16,
                                  color: Colors.white,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  isVisible ? 'Tampil' : 'Sembunyi',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Main Balance Figure
                _HeroBalanceAmount(
                  totalBalance: totalBalance,
                  isLoading: totalBalanceAsync.isLoading && totalBalance == null,
                  isVisible: isVisible,
                ),
                const SizedBox(height: 14),

                // Monthly Masuk / Keluar compact strip
                Row(
                  children: [
                    Expanded(
                      child: _CashflowMiniPill(
                        label: 'Masuk',
                        amount: cashflow.income,
                        isVisible: isVisible,
                        icon: Icons.south_west_rounded,
                        iconColor: const Color(0xFF6EE7B7),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _CashflowMiniPill(
                        label: 'Keluar',
                        amount: cashflow.expense,
                        isVisible: isVisible,
                        icon: Icons.north_east_rounded,
                        iconColor: const Color(0xFFFCA5A5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Frosted-white Safe-to-Spend Tray inside the same card
                _SafeToSpendFrostedTray(
                  safeToSpendAsync: safeToSpendAsync,
                  onTap: () => showMonthlyBudgetDialog(context, ref),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _HeroBalanceAmount extends StatelessWidget {
  final int? totalBalance;
  final bool isLoading;
  final bool isVisible;

  const _HeroBalanceAmount({
    required this.totalBalance,
    required this.isLoading,
    required this.isVisible,
  });

  @override
  Widget build(BuildContext context) {
    if (!isVisible) {
      return Text(
        BalanceVisibilityNotifier.maskedBalanceText,
        style: AppTheme.numericStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          color: Colors.white,
          letterSpacing: 1.0,
        ),
      );
    }

    if (isLoading || totalBalance == null) {
      return Text(
        'Rp...',
        style: AppTheme.numericStyle(
          fontSize: 30,
          fontWeight: FontWeight.w800,
          color: Colors.white.withValues(alpha: 0.75),
        ),
      );
    }

    final formatted = CurrencyFormatter.formatRupiah(totalBalance!);
    final isNegative = totalBalance! < 0;
    final numericPart = formatted.replaceFirst('-Rp', '').replaceFirst('Rp', '');

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            isNegative ? '-Rp' : 'Rp',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 4),
          Text(
            numericPart,
            style: AppTheme.numericStyle(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.8,
            ),
          ),
        ],
      ),
    );
  }
}

class _CashflowMiniPill extends StatelessWidget {
  final String label;
  final int amount;
  final bool isVisible;
  final IconData icon;
  final Color iconColor;

  const _CashflowMiniPill({
    required this.label,
    required this.amount,
    required this.isVisible,
    required this.icon,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.11),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, size: 14, color: iconColor),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.76),
                  ),
                ),
                const SizedBox(height: 1),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    isVisible
                        ? CurrencyFormatter.formatRupiah(amount)
                        : '••••••',
                    style: AppTheme.numericStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SafeToSpendFrostedTray extends StatelessWidget {
  final AsyncValue<SafeToSpendResult> safeToSpendAsync;
  final VoidCallback onTap;

  const _SafeToSpendFrostedTray({
    required this.safeToSpendAsync,
    required this.onTap,
  });

  ({String label, Color bg, Color fg}) _statusBadge(SafeToSpendResult result) {
    if (result.isOverBudget) {
      return (
        label: 'Defisit',
        bg: const Color(0xFFFEE2E2),
        fg: const Color(0xFFB91C1C),
      );
    }
    if (result.spentRatio >= 0.8) {
      return (
        label: 'Menipis',
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFFB45309),
      );
    }
    return (
      label: 'Aman',
      bg: const Color(0xFFD1FAE5),
      fg: const Color(0xFF047857),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: const Key('hero_safe_to_spend_tray'),
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.18),
              width: 1,
            ),
          ),
          child: safeToSpendAsync.when(
            loading: () => Row(
              children: [
                Text(
                  'Jatah Aman Hari Ini',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Colors.white.withValues(alpha: 0.9),
                  ),
                ),
                const Spacer(),
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
            error: (_, _) => Row(
              children: [
                const Expanded(
                  child: Text(
                    'Jatah Aman Hari Ini',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                    ),
                  ),
                ),
                Text(
                  'Atur Target Anggaran ›',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withValues(alpha: 0.95),
                  ),
                ),
              ],
            ),
            data: (result) {
              if (!result.hasBudget) {
                return Row(
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: const SolarIcon(
                        SolarIcons.walletMoney,
                        style: SolarIconStyle.boldDuotone,
                        size: 16,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Jatah Aman Hari Ini',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withValues(alpha: 0.82),
                            ),
                          ),
                          const SizedBox(height: 1),
                          const Text(
                            'Atur Target Anggaran ›',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }

              final badge = _statusBadge(result);
              final progressColor = result.isOverBudget
                  ? const Color(0xFFFCA5A5)
                  : result.spentRatio >= 0.8
                  ? const Color(0xFFFDE68A)
                  : const Color(0xFF6EE7B7);

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Jatah Aman Hari Ini',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: badge.bg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badge.label,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: badge.fg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                CurrencyFormatter.formatRupiah(
                                  result.dailySafeToSpend,
                                ),
                                style: AppTheme.numericStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '/hari · ${result.remainingDaysInclusive} hari lagi',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                  color: Colors.white.withValues(alpha: 0.82),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: result.spentRatio,
                      minHeight: 4,
                      backgroundColor: Colors.white.withValues(alpha: 0.22),
                      valueColor: AlwaysStoppedAnimation<Color>(progressColor),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
