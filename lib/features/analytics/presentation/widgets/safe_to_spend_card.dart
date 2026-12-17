import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/currency_formatter.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../providers/analytics_providers.dart';
import 'monthly_budget_dialog.dart';

/// Kartu utama "Jatah Aman Jajan Hari Ini" (Safe-to-Spend).
class SafeToSpendCard extends ConsumerWidget {
  const SafeToSpendCard({super.key, this.onConfigureBudget});

  /// Callback opsional untuk mengatur anggaran. Bila `null`, kartu membuka
  /// dialog cepat Target Anggaran & Pengeluaran Tetap secara mandiri.
  final VoidCallback? onConfigureBudget;

  static const Color _safeColor = Color(0xFF10B981);
  static const Color _warningColor = Color(0xFFF59E0B);
  static const Color _dangerColor = Color(0xFFEF4444);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncResult = ref.watch(safeToSpendProvider);
    final VoidCallback configure =
        onConfigureBudget ??
        () {
          showMonthlyBudgetDialog(context, ref);
        };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: asyncResult.when(
          data: (result) => _buildContent(context, result, configure),
          loading: () => const SizedBox(
            height: 160,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (error, _) => _ErrorBody(
            message: 'Gagal menghitung jatah aman: $error',
            onRetry: () => ref.invalidate(safeToSpendProvider),
          ),
        ),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    SafeToSpendResult result,
    VoidCallback configure,
  ) {
    final theme = Theme.of(context);

    final header = Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            Icons.shield_moon_rounded,
            color: theme.colorScheme.primary,
            size: 20,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Jatah Aman Jajan Hari Ini',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        IconButton(
          tooltip: 'Atur target anggaran',
          icon: const Icon(Icons.tune_rounded),
          onPressed: configure,
        ),
      ],
    );

    if (!result.hasBudget) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          header,
          const SizedBox(height: 8),
          Text(
            'Atur Target Anggaran & Pengeluaran Tetap bulan ini supaya Sakita '
            'bisa menghitung jatah aman jajan harianmu.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 8),
          Text(
            'Belanja bulan ini: '
            '${CurrencyFormatter.formatRupiah(result.currentMonthSpent)}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: configure,
            icon: const Icon(Icons.flag_rounded),
            label: const Text('Atur Target Anggaran'),
          ),
        ],
      );
    }

    final status = _statusFor(result);
    final ratio = result.spentRatio;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  CurrencyFormatter.formatRupiah(result.dailySafeToSpend),
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: status.color,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            _StatusChip(label: status.label, color: status.color),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          result.isOverBudget
              ? 'Anggaran fleksibel sudah terlampaui. Kurangi belanja selama '
                    '${result.remainingDaysInclusive} hari ke depan.'
              : 'per hari untuk ${result.remainingDaysInclusive} hari tersisa '
                    '(termasuk hari ini) dari ${result.daysInMonth} hari.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 10,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
            valueColor: AlwaysStoppedAnimation<Color>(_progressColor(ratio)),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                '${(ratio * 100).toStringAsFixed(0)}% anggaran fleksibel terpakai',
                style: theme.textTheme.labelSmall,
              ),
            ),
            Text(
              'Sisa ${result.remainingDaysInclusive} hari',
              style: theme.textTheme.labelSmall,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _MetricRow(
          label: 'Target Anggaran',
          value: CurrencyFormatter.formatRupiah(result.totalLimit),
        ),
        _MetricRow(
          label: 'Pengeluaran Tetap',
          value: CurrencyFormatter.formatRupiah(result.fixedExpenses),
        ),
        _MetricRow(
          label: 'Sudah Dibelanjakan',
          value: CurrencyFormatter.formatRupiah(result.currentMonthSpent),
        ),
        const Divider(height: 16),
        _MetricRow(
          label: result.isOverBudget ? 'Defisit Anggaran' : 'Sisa Anggaran',
          value: CurrencyFormatter.formatRupiah(
            result.remainingDisposableBudget,
          ),
          valueColor: result.isOverBudget ? _dangerColor : _safeColor,
          bold: true,
        ),
      ],
    );
  }

  static ({String label, Color color}) _statusFor(SafeToSpendResult result) {
    if (result.isOverBudget) {
      return (label: 'Defisit', color: _dangerColor);
    }
    if (result.spentRatio >= 0.85) {
      return (label: 'Menipis', color: _warningColor);
    }
    return (label: 'Aman', color: _safeColor);
  }

  static Color _progressColor(double ratio) {
    if (ratio >= 1.0) return _dangerColor;
    if (ratio >= 0.75) return _warningColor;
    return _safeColor;
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            label == 'Defisit'
                ? Icons.warning_amber_rounded
                : label == 'Menipis'
                ? Icons.error_outline_rounded
                : Icons.check_circle_rounded,
            size: 14,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  const _MetricRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.bold = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: valueColor,
              fontWeight: bold ? FontWeight.bold : FontWeight.w500,
            ),
          ),
        ],
      ),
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
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: onRetry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Coba lagi'),
        ),
      ],
    );
  }
}
