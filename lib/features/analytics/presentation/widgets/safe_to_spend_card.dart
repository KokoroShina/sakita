import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/hero_doodle_painter.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../analytics_formatters.dart';
import '../providers/analytics_providers.dart';
import 'monthly_budget_dialog.dart';

/// Kartu Hero utama "Jatah Aman Hari Ini" (Safe-to-Spend)
/// bergaya Nusantara Teal dengan pola sudut [HeroDoodlePainter].
class SafeToSpendCard extends ConsumerWidget {
  const SafeToSpendCard({super.key, this.onConfigureBudget});

  final VoidCallback? onConfigureBudget;

  static const Color _safeProgress = Color(0xFF6EE7B7);
  static const Color _warningProgress = Color(0xFFFBBF24);
  static const Color _dangerProgress = Color(0xFFF87171);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncResult = ref.watch(safeToSpendProvider);
    final isCurrentMonth = ref.watch(isViewingCurrentAnalyticsMonthProvider);
    final effectiveDate = ref.watch(effectiveAnalyticsDateProvider);
    final isBalanceVisible = ref.watch(balanceVisibilityProvider);

    final VoidCallback configure =
        onConfigureBudget ??
        () {
          showMonthlyBudgetDialog(
            context,
            ref,
            referenceDate: effectiveDate,
          );
        };

    return Container(
      decoration: AppTheme.heroDecoration(radius: 22),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          const Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(painter: HeroDoodlePainter()),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: asyncResult.when(
              data: (result) => _buildContent(
                context,
                result,
                configure,
                isCurrentMonth: isCurrentMonth,
                effectiveDate: effectiveDate,
                isBalanceVisible: isBalanceVisible,
              ),
              loading: () => const SizedBox(
                height: 168,
                child: Center(
                  child: CircularProgressIndicator(
                    color: Colors.white,
                    strokeWidth: 2.5,
                  ),
                ),
              ),
              error: (error, _) => _ErrorBody(
                message: 'Gagal menghitung jatah aman: $error',
                onRetry: () => ref.invalidate(safeToSpendProvider),
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _fmtRp(int amount, bool isVisible) {
    if (!isVisible) return BalanceVisibilityNotifier.maskedBalanceText;
    return CurrencyFormatter.formatRupiah(amount);
  }

  Widget _buildContent(
    BuildContext context,
    SafeToSpendResult result,
    VoidCallback configure, {
    required bool isCurrentMonth,
    required DateTime effectiveDate,
    required bool isBalanceVisible,
  }) {
    final monthName = AnalyticsFormatters.monthName(effectiveDate.month);

    final header = Row(
      children: [
        const SolarIcon(
          SolarIcons.walletMoney,
          style: SolarIconStyle.boldDuotone,
          size: 16,
          color: Colors.white,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            isCurrentMonth
                ? 'Jatah Aman Hari Ini'
                : 'Ringkasan Anggaran $monthName',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.88),
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.1,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (result.hasBudget)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.16),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              isCurrentMonth
                  ? 'Sisa ${result.remainingDaysInclusive} hari'
                  : 'Arsip ${AnalyticsFormatters.shortMonthName(effectiveDate.month)}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        const SizedBox(width: 6),
        Material(
          color: Colors.white.withValues(alpha: 0.15),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: configure,
            child: const Padding(
              padding: EdgeInsets.all(7),
              child: SolarIcon(
                SolarIcons.settings,
                style: SolarIconStyle.linear,
                color: Colors.white,
                size: 16,
              ),
            ),
          ),
        ),
      ],
    );

    if (!result.hasBudget) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 14),
          Text(
            isCurrentMonth
                ? 'Atur Target Bulanan'
                : 'Anggaran $monthName Belum Diatur',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 21,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            isCurrentMonth
                ? 'Masukkan anggaran & biaya tetap agar Sakita menghitung jatah aman jajan harianmu secara otomatis.'
                : 'Atur target anggaran bulan $monthName kalau ingin meninjau ulang performa belanjamu di periode tersebut.',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '${isCurrentMonth ? 'Terpakai bulan ini' : 'Total belanja $monthName'}: '
            '${_fmtRp(result.currentMonthSpent, isBalanceVisible)}',
            style: AppTheme.numericStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppTheme.tealTint,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: configure,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: AppTheme.primaryTeal,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            icon: const SolarIcon(
              SolarIcons.addCircle,
              style: SolarIconStyle.boldDuotone,
              size: 18,
              color: AppTheme.primaryTeal,
            ),
            label: const Text('Atur Target Anggaran'),
          ),
        ],
      );
    }

    final status = _statusFor(result);
    final ratio = result.spentRatio.clamp(0.0, 1.0);
    final heroAmount = isCurrentMonth
        ? result.dailySafeToSpend
        : result.remainingDisposableBudget;
    final formattedHero = CurrencyFormatter.formatRupiah(heroAmount);
    final amountWithoutPrefix = formattedHero
        .replaceFirst('-Rp', '')
        .replaceFirst('Rp', '');
    final isNegative = heroAmount < 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: !isBalanceVisible
                    ? Text(
                        BalanceVisibilityNotifier.maskedBalanceText,
                        style: AppTheme.numericStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                          letterSpacing: -0.8,
                        ),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            isNegative ? '-Rp' : 'Rp',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.72),
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            amountWithoutPrefix,
                            style: AppTheme.numericStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w800,
                              color: result.isOverBudget
                                  ? const Color(0xFFFECACA)
                                  : Colors.white,
                              letterSpacing: -1.0,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
            const SizedBox(width: 10),
            _StatusChip(
              label: status.label,
              bgColor: status.bgColor,
              fgColor: status.fgColor,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          _subtitleFor(
            result,
            isCurrentMonth: isCurrentMonth,
            monthName: monthName,
          ),
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.8),
            fontSize: 12.5,
          ),
        ),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 7,
            backgroundColor: Colors.white.withValues(alpha: 0.20),
            valueColor: AlwaysStoppedAnimation<Color>(_progressColor(ratio)),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                '${(result.spentRatio * 100).toStringAsFixed(0)}% anggaran fleksibel terpakai',
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.8),
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            Text(
              result.isOverBudget
                  ? 'Defisit ${_fmtRp(result.remainingDisposableBudget.abs(), isBalanceVisible)}'
                  : 'Sisa ${_fmtRp(result.remainingDisposableBudget, isBalanceVisible)}',
              style: AppTheme.numericStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: result.isOverBudget
                    ? const Color(0xFFFECACA)
                    : AppTheme.tealTint,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: _HeroMiniMetric(
                  label: 'Target',
                  value: _fmtRp(result.totalLimit, isBalanceVisible),
                ),
              ),
              Container(
                width: 1,
                height: 26,
                color: Colors.white.withValues(alpha: 0.20),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: _HeroMiniMetric(
                    label: 'Tetap',
                    value: _fmtRp(result.fixedExpenses, isBalanceVisible),
                  ),
                ),
              ),
              Container(
                width: 1,
                height: 26,
                color: Colors.white.withValues(alpha: 0.20),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: _HeroMiniMetric(
                    label: 'Terpakai',
                    value: _fmtRp(result.currentMonthSpent, isBalanceVisible),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _subtitleFor(
    SafeToSpendResult result, {
    required bool isCurrentMonth,
    required String monthName,
  }) {
    if (!isCurrentMonth) {
      if (result.isOverBudget) {
        return 'Anggaran fleksibel $monthName terlampaui (tinjauan bulan lampau)';
      }
      return 'Sisa akhir anggaran fleksibel $monthName (${result.daysInMonth} hari)';
    }
    if (result.isOverBudget) {
      return 'Anggaran fleksibel terlampaui untuk ${result.remainingDaysInclusive} hari tersisa';
    }
    return 'per hari · ${result.remainingDaysInclusive} dari ${result.daysInMonth} hari tersisa';
  }

  static ({String label, Color bgColor, Color fgColor}) _statusFor(
    SafeToSpendResult result,
  ) {
    if (result.isOverBudget) {
      return (
        label: 'Defisit',
        bgColor: AppTheme.expenseTint,
        fgColor: AppTheme.expenseRed,
      );
    }
    if (result.spentRatio >= 0.85) {
      return (
        label: 'Menipis',
        bgColor: AppTheme.warningTint,
        fgColor: AppTheme.warningAmber,
      );
    }
    return (
      label: 'Aman',
      bgColor: Colors.white,
      fgColor: AppTheme.primaryTeal,
    );
  }

  static Color _progressColor(double ratio) {
    if (ratio >= 1.0) return _dangerProgress;
    if (ratio >= 0.75) return _warningProgress;
    return _safeProgress;
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.bgColor,
    required this.fgColor,
  });

  final String label;
  final Color bgColor;
  final Color fgColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fgColor,
          fontWeight: FontWeight.w700,
          fontSize: 11.5,
          letterSpacing: -0.1,
        ),
      ),
    );
  }
}

class _HeroMiniMetric extends StatelessWidget {
  const _HeroMiniMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.74),
            fontSize: 10.5,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: AppTheme.numericStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: onRetry,
          style: TextButton.styleFrom(foregroundColor: AppTheme.tealTint),
          icon: const SolarIcon(
            SolarIcons.refresh,
            style: SolarIconStyle.linear,
            size: 16,
            color: AppTheme.tealTint,
          ),
          label: const Text('Coba lagi'),
        ),
      ],
    );
  }
}
