import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/category_icon_badge.dart';
import '../../../../core/widgets/doodle_empty_state.dart';
import '../../../../core/widgets/sakita_pagination_bar.dart';
import '../../../transactions/presentation/widgets/manual_transaction_sheet.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../analytics_formatters.dart';
import '../providers/analytics_providers.dart';

/// Membuka bottom sheet rincian seluruh transaksi dalam satu kategori pada
/// bulan terpilih di Tab Analisis dengan paginasi 8 item/halaman.
Future<void> showCategoryDrilldownSheet(
  BuildContext context, {
  required CategorySpending spending,
  required CategoryModel? category,
  required DateTime monthDate,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CategoryDrilldownSheet(
      spending: spending,
      category: category,
      monthDate: monthDate,
    ),
  );
}

class CategoryDrilldownSheet extends ConsumerStatefulWidget {
  final CategorySpending spending;
  final CategoryModel? category;
  final DateTime monthDate;

  const CategoryDrilldownSheet({
    super.key,
    required this.spending,
    required this.category,
    required this.monthDate,
  });

  @override
  ConsumerState<CategoryDrilldownSheet> createState() =>
      _CategoryDrilldownSheetState();
}

class _CategoryDrilldownSheetState
    extends ConsumerState<CategoryDrilldownSheet> {
  static const int _pageSize = 8;

  int _currentPage = 1;

  String _walletName(List<Wallet> wallets, int? id) {
    for (final w in wallets) {
      if (w.id == id) return w.name;
    }
    return 'Dompet';
  }

  @override
  Widget build(BuildContext context) {
    final expensesAsync = ref.watch(currentMonthExpensesProvider);
    final wallets = ref.watch(walletsListProvider).asData?.value ?? const [];
    final isBalanceVisible = ref.watch(balanceVisibilityProvider);
    final categoryName = widget.category?.name ?? 'Tanpa Kategori';
    final monthLabel =
        '${AnalyticsFormatters.monthName(widget.monthDate.month)} ${widget.monthDate.year}';

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.82,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: expensesAsync.when(
          loading: () => const SizedBox(
            height: 200,
            child: Center(
              child: CircularProgressIndicator(color: AppTheme.primaryTeal),
            ),
          ),
          error: (e, _) => SizedBox(
            height: 200,
            child: Center(child: Text('Gagal memuat transaksi: $e')),
          ),
          data: (allExpenses) {
            final items = allExpenses
                .where((tx) => tx.categoryId == widget.spending.categoryId)
                .toList();
            final liveTotal = items.fold<int>(0, (sum, tx) => sum + tx.amount);

            final totalPages = items.isEmpty
                ? 1
                : (items.length + _pageSize - 1) ~/ _pageSize;
            final safePage = _currentPage.clamp(1, totalPages);
            final startIndex = (safePage - 1) * _pageSize;
            final endIndex = (startIndex + _pageSize).clamp(0, items.length);
            final pageItems = items.isEmpty
                ? const <TransactionItem>[]
                : items.sublist(startIndex, endIndex);

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    CategoryIconBadge(
                      iconKey: widget.category?.icon ?? 'more_horiz',
                      colorHex: widget.category?.colorHex,
                      size: 44,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            categoryName,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: AppTheme.inkPrimary,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            '$monthLabel · ${items.length} transaksi',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      isBalanceVisible
                          ? CurrencyFormatter.formatRupiah(liveTotal)
                          : BalanceVisibilityNotifier.maskedBalanceText,
                      style: AppTheme.numericStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.primaryTeal,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Divider(height: 1),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  const DoodleEmptyState(
                    assetName: 'empty_transactions.svg',
                    title: 'Kategori ini sudah kosong',
                    subtitle: 'Semua transaksi di kategori ini sudah dipindah atau dihapus.',
                    illustrationHeight: 110,
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                  )
                else ...[
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: pageItems.length,
                      separatorBuilder: (_, _) => const Divider(
                        height: 1,
                        indent: 52,
                      ),
                      itemBuilder: (context, index) {
                        final tx = pageItems[index];
                        final title =
                            (tx.merchantName?.trim().isNotEmpty ?? false)
                            ? tx.merchantName!.trim()
                            : (tx.note?.trim().isNotEmpty ?? false)
                            ? tx.note!.trim()
                            : categoryName;
                        final dt = DateTime.tryParse(
                          tx.transactionDate,
                        )?.toLocal();
                        final dateStr = dt == null
                            ? ''
                            : '${dt.day} ${AnalyticsFormatters.shortMonthName(dt.month)} · ${DateFormat('HH:mm').format(dt)}';
                        final wallet = _walletName(wallets, tx.walletId);

                        return InkWell(
                          onTap: () => showManualTransactionSheet(
                            context,
                            existing: tx,
                          ),
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: 11,
                              horizontal: 4,
                            ),
                            child: Row(
                              children: [
                                CategoryIconBadge(
                                  iconKey:
                                      widget.category?.icon ?? 'more_horiz',
                                  colorHex: widget.category?.colorHex,
                                  size: 38,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: AppTheme.inkPrimary,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        '$wallet${dateStr.isNotEmpty ? ' · $dateStr' : ''}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          color: AppTheme.inkSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  isBalanceVisible
                                      ? CurrencyFormatter.formatRupiah(
                                          tx.amount,
                                        )
                                      : BalanceVisibilityNotifier
                                            .maskedBalanceText,
                                  style: AppTheme.numericStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  if (totalPages > 1) ...[
                    const SizedBox(height: 8),
                    SakitaPaginationBar(
                      currentPage: safePage,
                      totalPages: totalPages,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      onPageChanged: (page) {
                        setState(() => _currentPage = page);
                      },
                    ),
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
