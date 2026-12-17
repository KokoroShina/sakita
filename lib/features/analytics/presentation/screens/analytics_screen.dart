import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../analytics_formatters.dart';
import '../providers/analytics_providers.dart';
import '../widgets/mom_comparison_card.dart';
import '../widgets/safe_to_spend_card.dart';

/// Layar tab Analisis: Safe-to-Spend, Komparasi MoM, Bocor Halus, dan
/// rincian pengeluaran per kategori bulan berjalan.
class AnalyticsScreen extends ConsumerWidget {
  const AnalyticsScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(analyticsExpenseWindowProvider);
    ref.invalidate(currentMonthlyBudgetProvider);
    ref.invalidate(categoriesProvider);
    try {
      await ref.read(safeToSpendProvider.future);
    } catch (_) {
      // Error ditampilkan oleh masing-masing kartu.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(analyticsClockProvider)();
    final monthLabel = '${AnalyticsFormatters.monthName(now.month)} ${now.year}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Analisis'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                monthLabel,
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _refresh(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: const [
            SafeToSpendCard(),
            SizedBox(height: 12),
            MomComparisonCard(),
            SizedBox(height: 12),
            _MicroLeakCard(),
            SizedBox(height: 12),
            _CategoryBreakdownCard(),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.subtitle,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = color ?? theme.colorScheme.primary;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: accent, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (subtitle != null)
                Text(subtitle!, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
      ],
    );
  }
}

/// Ringkasan deteksi "Bocor Halus" (< Rp25.000) bulan berjalan.
class _MicroLeakCard extends ConsumerWidget {
  const _MicroLeakCard();

  static const Color _leakColor = Color(0xFFF97316);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final momAsync = ref.watch(momComparisonProvider);
    final microItems =
        ref.watch(microLeakTransactionsProvider).value ??
        const <TransactionItem>[];
    final latestMicro = microItems.take(5).toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionHeader(
              icon: Icons.water_drop_rounded,
              title: 'Bocor Halus (< Rp25.000)',
              subtitle: 'Transaksi receh yang diam-diam menggerus saldo',
              color: _leakColor,
            ),
            const SizedBox(height: 16),
            momAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (error, _) => Text('Gagal memuat data: $error'),
              data: (mom) {
                final total = mom.currentMonthSpendToDayX;
                final share = total > 0
                    ? (mom.microLeakTotal / total) * 100.0
                    : 0.0;
                final average = mom.microLeakCount > 0
                    ? mom.microLeakTotal ~/ mom.microLeakCount
                    : 0;
                if (mom.microLeakCount == 0) {
                  return Text(
                    'Belum ada transaksi receh bulan ini. Mantap, dompet aman!',
                    style: theme.textTheme.bodyMedium,
                  );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _MiniStat(
                            label: 'Total bocor',
                            value: CurrencyFormatter.formatRupiah(
                              mom.microLeakTotal,
                            ),
                            color: _leakColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MiniStat(
                            label: 'Jumlah transaksi',
                            value: '${mom.microLeakCount}x',
                            color: _leakColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MiniStat(
                            label: 'Rata-rata',
                            value: CurrencyFormatter.formatRupiah(average),
                            color: _leakColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Setara ${AnalyticsFormatters.percent(share)} dari total '
                      'pengeluaranmu bulan ini.',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                );
              },
            ),
            if (latestMicro.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Terbaru', style: theme.textTheme.labelLarge),
              const SizedBox(height: 4),
              for (final tx in latestMicro) _MicroLeakTile(tx: tx),
            ],
          ],
        ),
      ),
    );
  }
}

class _MicroLeakTile extends StatelessWidget {
  const _MicroLeakTile({required this.tx});

  final TransactionItem tx;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final title = (tx.merchantName?.trim().isNotEmpty ?? false)
        ? tx.merchantName!.trim()
        : (tx.note?.trim().isNotEmpty ?? false)
        ? tx.note!.trim()
        : 'Pengeluaran';
    final date = DateTime.tryParse(tx.transactionDate)?.toLocal();
    final dateLabel = date == null
        ? ''
        : '${date.day} ${AnalyticsFormatters.shortMonthName(date.month)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium,
            ),
          ),
          if (dateLabel.isNotEmpty) ...[
            Text(dateLabel, style: theme.textTheme.bodySmall),
            const SizedBox(width: 12),
          ],
          Text(
            CurrencyFormatter.formatRupiah(tx.amount),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelSmall),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: theme.textTheme.titleSmall?.copyWith(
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

/// Rincian pengeluaran per kategori bulan berjalan.
class _CategoryBreakdownCard extends ConsumerWidget {
  const _CategoryBreakdownCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final spendingAsync = ref.watch(categorySpendingProvider);
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final categoryById = <int, CategoryModel>{
      for (final c in categories)
        if (c.id != null) c.id!: c,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionHeader(
              icon: Icons.pie_chart_rounded,
              title: 'Pengeluaran per Kategori',
              subtitle: 'Rincian belanja bulan ini',
            ),
            const SizedBox(height: 16),
            spendingAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (error, _) => Text('Gagal memuat rincian: $error'),
              data: (items) {
                if (items.isEmpty) {
                  return Text(
                    'Belum ada pengeluaran bulan ini.',
                    style: theme.textTheme.bodyMedium,
                  );
                }
                final grandTotal = items.fold<int>(
                  0,
                  (sum, item) => sum + item.totalAmount,
                );
                return Column(
                  children: [
                    for (final item in items)
                      _CategoryRow(
                        item: item,
                        category: item.categoryId == null
                            ? null
                            : categoryById[item.categoryId],
                        grandTotal: grandTotal,
                      ),
                    const Divider(height: 20),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Total pengeluaran',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          CurrencyFormatter.formatRupiah(grandTotal),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.item,
    required this.category,
    required this.grandTotal,
  });

  final CategorySpending item;
  final CategoryModel? category;
  final int grandTotal;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = category != null
        ? IconMapper.colorFromHex(category!.colorHex)
        : const Color(0xFF94A3B8);
    final icon = category != null
        ? IconMapper.fromName(category!.icon)
        : Icons.help_outline_rounded;
    final name = category?.name ?? 'Tanpa Kategori';
    final ratio = grandTotal > 0 ? item.totalAmount / grandTotal : 0.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          CircleAvatar(
            radius: 18,
            backgroundColor: color.withValues(alpha: 0.15),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Text(
                      CurrencyFormatter.formatRupiah(item.totalAmount),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    backgroundColor:
                        theme.colorScheme.surfaceContainerHighest,
                    valueColor: AlwaysStoppedAnimation<Color>(color),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.transactionCount} transaksi • '
                  '${AnalyticsFormatters.percent(ratio * 100)}',
                  style: theme.textTheme.labelSmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
