import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/category_icon_badge.dart';
import '../../../../core/widgets/doodle_empty_state.dart';
import '../../../../core/widgets/sakita_pagination_bar.dart';
import '../../../transactions/presentation/widgets/manual_transaction_sheet.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../analytics_formatters.dart';
import '../providers/analytics_providers.dart';
import '../widgets/cashflow_savings_card.dart';
import '../widgets/category_drilldown_sheet.dart';
import '../widgets/mom_comparison_card.dart';
import '../widgets/safe_to_spend_card.dart';

/// Layar tab Analisis: Interactive Month Switcher, Safe-to-Spend Hero,
/// Cashflow & Savings, Komparasi MoM, Donut Kategori + Drilldown, dan
/// Bocor Halus berpaginasi penuh.
class AnalyticsScreen extends ConsumerWidget {
  const AnalyticsScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(analyticsExpenseWindowProvider);
    ref.invalidate(selectedMonthlyBudgetProvider);
    ref.invalidate(currentMonthlyBudgetProvider);
    ref.invalidate(selectedMonthTransactionsProvider);
    ref.invalidate(categoriesProvider);
    try {
      await ref.read(safeToSpendProvider.future);
    } catch (_) {
      // Error ditampilkan oleh masing-masing kartu.
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final effectiveDate = ref.watch(effectiveAnalyticsDateProvider);
    final isCurrentMonth = ref.watch(isViewingCurrentAnalyticsMonthProvider);
    final monthLabel =
        '${AnalyticsFormatters.shortMonthName(effectiveDate.month)} ${effectiveDate.year}';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Analisis'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.cardSurface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: AppTheme.coolBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _AppBarArrowButton(
                      icon: SolarIcons.altArrowLeft,
                      tooltip: 'Bulan sebelumnya',
                      enabled: true,
                      onTap: () => ref
                          .read(selectedAnalyticsMonthProvider.notifier)
                          .previousMonth(),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Text(
                        monthLabel,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.inkPrimary,
                        ),
                      ),
                    ),
                    _AppBarArrowButton(
                      icon: SolarIcons.altArrowRight,
                      tooltip: 'Bulan berikutnya',
                      enabled: !isCurrentMonth,
                      onTap: isCurrentMonth
                          ? null
                          : () => ref
                                .read(selectedAnalyticsMonthProvider.notifier)
                                .nextMonth(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: AppTheme.primaryTeal,
        onRefresh: () => _refresh(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 36),
          children: const [
            SafeToSpendCard(),
            SizedBox(height: 16),
            CashflowSavingsCard(),
            SizedBox(height: 16),
            MomComparisonCard(),
            SizedBox(height: 16),
            _CategoryBreakdownCard(),
            SizedBox(height: 16),
            _MicroLeakCard(),
          ],
        ),
      ),
    );
  }
}

class _AppBarArrowButton extends StatelessWidget {
  final String icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback? onTap;

  const _AppBarArrowButton({
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: SolarIcon(
            icon,
            style: SolarIconStyle.linear,
            size: 16,
            color: enabled ? AppTheme.primaryTeal : AppTheme.inkTertiary,
          ),
        ),
      ),
    );
  }
}

/// Rincian pengeluaran per kategori dengan Donut Chart (`fl_chart` `PieChart`)
/// dan baris tappable yang membuka [CategoryDrilldownSheet].
class _CategoryBreakdownCard extends ConsumerWidget {
  const _CategoryBreakdownCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spendingAsync = ref.watch(categorySpendingProvider);
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final effectiveDate = ref.watch(effectiveAnalyticsDateProvider);
    final isBalanceVisible = ref.watch(balanceVisibilityProvider);

    final categoryById = <int, CategoryModel>{
      for (final c in categories)
        if (c.id != null) c.id!: c,
    };

    return Container(
      decoration: AppTheme.cardDecoration(radius: 18),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                SolarIcon(
                  SolarIcons.pieChart2,
                  style: SolarIconStyle.boldDuotone,
                  size: 18,
                  color: AppTheme.primaryTeal,
                ),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Pengeluaran per Kategori',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            const Text(
              'Ketuk kategori untuk lihat daftar transaksinya',
              style: TextStyle(fontSize: 12, color: AppTheme.inkSecondary),
            ),
            const SizedBox(height: 16),
            spendingAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(color: AppTheme.primaryTeal),
                ),
              ),
              error: (error, _) => Text('Gagal memuat rincian: $error'),
              data: (items) {
                if (items.isEmpty) {
                  return const DoodleEmptyState(
                    assetName: 'empty_transactions.svg',
                    title: 'Belum ada pengeluaran nih',
                    subtitle:
                        'Begitu kamu catat jajan di bulan ini, rincian kategorinya langsung muncul di sini.',
                    illustrationHeight: 108,
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                  );
                }
                final grandTotal = items.fold<int>(
                  0,
                  (sum, item) => sum + item.totalAmount,
                );
                final totalTxCount = items.fold<int>(
                  0,
                  (sum, item) => sum + item.transactionCount,
                );

                return Column(
                  children: [
                    // Compact Donut Chart
                    SizedBox(
                      height: 168,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          PieChart(
                            PieChartData(
                              sectionsSpace: 2.5,
                              centerSpaceRadius: 50,
                              startDegreeOffset: -90,
                              pieTouchData: PieTouchData(enabled: false),
                              sections: [
                                for (final item in items)
                                  PieChartSectionData(
                                    value: item.totalAmount.toDouble(),
                                    color: _categoryColor(
                                      item.categoryId == null
                                          ? null
                                          : categoryById[item.categoryId],
                                    ),
                                    radius: 26,
                                    showTitle: false,
                                  ),
                              ],
                            ),
                          ),
                          Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Text(
                                'Total',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: AppTheme.inkSecondary,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Text(
                                isBalanceVisible
                                    ? AnalyticsFormatters.compactRupiah(
                                        grandTotal,
                                      )
                                    : '••••',
                                style: AppTheme.numericStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: AppTheme.inkPrimary,
                                ),
                              ),
                              Text(
                                '$totalTxCount trx',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: AppTheme.inkTertiary,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    for (final item in items)
                      _CategoryRow(
                        item: item,
                        category: item.categoryId == null
                            ? null
                            : categoryById[item.categoryId],
                        grandTotal: grandTotal,
                        isBalanceVisible: isBalanceVisible,
                        onTap: () => showCategoryDrilldownSheet(
                          context,
                          spending: item,
                          category: item.categoryId == null
                              ? null
                              : categoryById[item.categoryId],
                          monthDate: effectiveDate,
                        ),
                      ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Divider(height: 1),
                    ),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Total pengeluaran',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkSecondary,
                            ),
                          ),
                        ),
                        Text(
                          isBalanceVisible
                              ? CurrencyFormatter.formatRupiah(grandTotal)
                              : BalanceVisibilityNotifier.maskedBalanceText,
                          style: AppTheme.numericStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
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

  static Color _categoryColor(CategoryModel? category) {
    if (category != null && category.colorHex.isNotEmpty) {
      return IconMapper.colorFromHex(category.colorHex);
    }
    return AppTheme.inkTertiary;
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({
    required this.item,
    required this.category,
    required this.grandTotal,
    required this.isBalanceVisible,
    required this.onTap,
  });

  final CategorySpending item;
  final CategoryModel? category;
  final int grandTotal;
  final bool isBalanceVisible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = category != null
        ? IconMapper.colorFromHex(category!.colorHex)
        : AppTheme.inkSecondary;
    final name = category?.name ?? 'Tanpa Kategori';
    final ratio = grandTotal > 0 ? item.totalAmount / grandTotal : 0.0;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            CategoryIconBadge(
              iconKey: category?.icon ?? 'more_horiz',
              colorHex: category?.colorHex,
              size: 38,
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
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isBalanceVisible
                            ? CurrencyFormatter.formatRupiah(item.totalAmount)
                            : BalanceVisibilityNotifier.maskedBalanceText,
                        style: AppTheme.numericStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 6,
                      backgroundColor: AppTheme.mutedSurface,
                      valueColor: AlwaysStoppedAnimation<Color>(color),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${item.transactionCount} transaksi · '
                    '${AnalyticsFormatters.percent(ratio * 100)}',
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppTheme.inkTertiary,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            const SolarIcon(
              SolarIcons.altArrowRight,
              style: SolarIconStyle.linear,
              size: 16,
              color: AppTheme.inkTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

/// Ringkasan deteksi "Bocor Halus" (< Rp25.000) dengan paginasi penuh (6/halaman)
/// dan setiap baris bisa diketuk untuk edit transaksi.
class _MicroLeakCard extends ConsumerStatefulWidget {
  const _MicroLeakCard();

  @override
  ConsumerState<_MicroLeakCard> createState() => _MicroLeakCardState();
}

class _MicroLeakCardState extends ConsumerState<_MicroLeakCard> {
  static const int _pageSize = 6;
  static const Color _leakColor = AppTheme.warningAmber;

  int _currentPage = 1;
  String? _lastMonthKey;

  @override
  Widget build(BuildContext context) {
    final effectiveDate = ref.watch(effectiveAnalyticsDateProvider);
    final monthKey = FinanceMetricsCalculator.formatYearMonth(effectiveDate);
    if (_lastMonthKey != monthKey) {
      _lastMonthKey = monthKey;
      _currentPage = 1;
    }

    final momAsync = ref.watch(momComparisonProvider);
    final microItems =
        ref.watch(microLeakTransactionsProvider).value ??
        const <TransactionItem>[];
    final categories = ref.watch(categoriesProvider).value ?? const [];
    final isBalanceVisible = ref.watch(balanceVisibilityProvider);

    final categoryById = <int, CategoryModel>{
      for (final c in categories)
        if (c.id != null) c.id!: c,
    };

    final totalPages = microItems.isEmpty
        ? 1
        : (microItems.length + _pageSize - 1) ~/ _pageSize;
    final safePage = _currentPage.clamp(1, totalPages);
    final startIndex = (safePage - 1) * _pageSize;
    final endIndex = (startIndex + _pageSize).clamp(0, microItems.length);
    final pageItems = microItems.isEmpty
        ? const <TransactionItem>[]
        : microItems.sublist(startIndex, endIndex);

    return Container(
      decoration: AppTheme.cardDecoration(radius: 18),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                SolarIcon(
                  SolarIcons.bolt,
                  style: SolarIconStyle.boldDuotone,
                  size: 18,
                  color: AppTheme.warningAmber,
                ),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Bocor Halus (< Rp25.000)',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            const Text(
              'Jajan receh yang sering nggak kerasa tapi numpuk',
              style: TextStyle(fontSize: 12, color: AppTheme.inkSecondary),
            ),
            const SizedBox(height: 14),
            momAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: CircularProgressIndicator(color: AppTheme.primaryTeal),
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
                if (mom.microLeakCount == 0 && microItems.isEmpty) {
                  return const DoodleEmptyState(
                    assetName: 'empty_microleak.svg',
                    title: 'Aman dari bocor halus!',
                    subtitle:
                        'Nggak ada transaksi receh di bawah Rp25.000 pada bulan ini. Pertahankan ya!',
                    illustrationHeight: 112,
                    padding: EdgeInsets.symmetric(horizontal: 12, vertical: 14),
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
                            value: isBalanceVisible
                                ? CurrencyFormatter.formatRupiah(
                                    mom.microLeakTotal,
                                  )
                                : BalanceVisibilityNotifier.maskedBalanceText,
                            accentColor: _leakColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MiniStat(
                            label: 'Frekuensi',
                            value: '${mom.microLeakCount}x',
                            accentColor: AppTheme.inkPrimary,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _MiniStat(
                            label: 'Rata-rata',
                            value: isBalanceVisible
                                ? CurrencyFormatter.formatRupiah(average)
                                : BalanceVisibilityNotifier.maskedBalanceText,
                            accentColor: AppTheme.inkPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Menyumbang ${AnalyticsFormatters.percent(share)} dari total pengeluaran bulan ini.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.inkSecondary,
                      ),
                    ),
                  ],
                );
              },
            ),
            if (pageItems.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1),
              ),
              for (final tx in pageItems)
                _MicroLeakTile(
                  tx: tx,
                  category: tx.categoryId == null
                      ? null
                      : categoryById[tx.categoryId],
                  isBalanceVisible: isBalanceVisible,
                  onTap: () => showManualTransactionSheet(
                    context,
                    existing: tx,
                  ),
                ),
              if (totalPages > 1) ...[
                const SizedBox(height: 8),
                SakitaPaginationBar(
                  currentPage: safePage,
                  totalPages: totalPages,
                  padding: const EdgeInsets.only(top: 4),
                  onPageChanged: (page) {
                    setState(() => _currentPage = page);
                  },
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _MicroLeakTile extends StatelessWidget {
  const _MicroLeakTile({
    required this.tx,
    required this.category,
    required this.isBalanceVisible,
    required this.onTap,
  });

  final TransactionItem tx;
  final CategoryModel? category;
  final bool isBalanceVisible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = (tx.merchantName?.trim().isNotEmpty ?? false)
        ? tx.merchantName!.trim()
        : (tx.note?.trim().isNotEmpty ?? false)
        ? tx.note!.trim()
        : category?.name ?? 'Pengeluaran';
    final date = DateTime.tryParse(tx.transactionDate)?.toLocal();
    final dateLabel = date == null
        ? ''
        : '${date.day} ${AnalyticsFormatters.shortMonthName(date.month)}';

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Row(
          children: [
            CategoryIconBadge(
              iconKey: category?.icon ?? 'more_horiz',
              colorHex: category?.colorHex,
              size: 32,
              borderRadius: 10,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                  if (dateLabel.isNotEmpty)
                    Text(
                      dateLabel,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppTheme.inkTertiary,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              isBalanceVisible
                  ? CurrencyFormatter.formatRupiah(tx.amount)
                  : BalanceVisibilityNotifier.maskedBalanceText,
              style: AppTheme.numericStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
    required this.label,
    required this.value,
    required this.accentColor,
  });

  final String label;
  final String value;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
      decoration: BoxDecoration(
        color: AppTheme.mutedSurface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.coolBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w500,
              color: AppTheme.inkSecondary,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: AppTheme.numericStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: accentColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
