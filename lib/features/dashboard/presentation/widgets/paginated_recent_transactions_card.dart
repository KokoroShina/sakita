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
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../../transactions/presentation/widgets/manual_transaction_sheet.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';

/// Kartu putih micro-shadow terpaginasi untuk daftar Transaksi Terbaru di Beranda.
/// Menampilkan 4 transaksi per halaman (hingga 5 halaman dari 20 transaksi terbaru)
/// dengan ikon kategori Streamline Plump 2D, chip `Cek`, dan `SakitaPaginationBar`.
class PaginatedRecentTransactionsCard extends ConsumerStatefulWidget {
  static const int pageSize = 4;

  const PaginatedRecentTransactionsCard({super.key});

  @override
  ConsumerState<PaginatedRecentTransactionsCard> createState() =>
      _PaginatedRecentTransactionsCardState();
}

class _PaginatedRecentTransactionsCardState
    extends ConsumerState<PaginatedRecentTransactionsCard> {
  int _currentPage = 1;

  String _walletName(List<Wallet> wallets, int id) {
    for (final w in wallets) {
      if (w.id == id) return w.name;
    }
    return 'Dompet';
  }

  CategoryModel? _categoryById(List<CategoryModel> categories, int? id) {
    if (id == null) return null;
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final recentTxAsync = ref.watch(recentTransactionsProvider);
    final wallets = ref.watch(walletsListProvider).asData?.value ?? const [];
    final categories = ref.watch(categoriesProvider).asData?.value ?? const [];

    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: recentTxAsync.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(28),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (e, _) => Padding(
          padding: const EdgeInsets.all(18),
          child: Text(
            'Gagal memuat transaksi: $e',
            style: const TextStyle(color: AppTheme.inkSecondary),
          ),
        ),
        data: (items) {
          if (items.isEmpty) {
            return const DoodleEmptyState(
              assetName: 'empty_transactions.svg',
              title: 'Belum ada transaksi nih',
              subtitle:
                  'Ketuk tombol + di kanan bawah buat catat santai pakai AI atau input manual.',
              illustrationHeight: 118,
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            );
          }

          final totalPages = (items.length / PaginatedRecentTransactionsCard.pageSize)
              .ceil()
              .clamp(1, 999);
          final safePage = _currentPage.clamp(1, totalPages);
          final start = (safePage - 1) * PaginatedRecentTransactionsCard.pageSize;
          final end = (start + PaginatedRecentTransactionsCard.pageSize)
              .clamp(0, items.length);
          final pageItems = items.sublist(start, end);

          return Column(
            children: [
              for (var i = 0; i < pageItems.length; i++) ...[
                _RecentTransactionRow(
                  tx: pageItems[i],
                  walletLabel: pageItems[i].type == 'transfer' &&
                          pageItems[i].targetWalletId != null
                      ? '${_walletName(wallets, pageItems[i].walletId)} → ${_walletName(wallets, pageItems[i].targetWalletId!)}'
                      : _walletName(wallets, pageItems[i].walletId),
                  category: _categoryById(categories, pageItems[i].categoryId),
                  onTap: () => showManualTransactionSheet(
                    context,
                    existing: pageItems[i],
                  ),
                ),
                if (i < pageItems.length - 1)
                  const Divider(height: 1, indent: 68, endIndent: 16),
              ],
              if (totalPages > 1) ...[
                const Divider(height: 1),
                SakitaPaginationBar(
                  currentPage: safePage,
                  totalPages: totalPages,
                  onPageChanged: (nextPage) {
                    setState(() => _currentPage = nextPage);
                  },
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _RecentTransactionRow extends StatelessWidget {
  final TransactionItem tx;
  final String walletLabel;
  final CategoryModel? category;
  final VoidCallback onTap;

  const _RecentTransactionRow({
    required this.tx,
    required this.walletLabel,
    required this.category,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isExpense = tx.type == 'expense';
    final isIncome = tx.type == 'income';
    final isTransfer = tx.type == 'transfer';

    final amountColor = isIncome
        ? AppTheme.incomeGreen
        : isTransfer
        ? AppTheme.skyAccent
        : AppTheme.inkPrimary;
    final prefix = isExpense
        ? '-'
        : isIncome
        ? '+'
        : '';

    final title = (tx.merchantName != null && tx.merchantName!.isNotEmpty)
        ? tx.merchantName!
        : (tx.note != null && tx.note!.isNotEmpty)
        ? tx.note!
        : (category?.name ?? (isTransfer ? 'Pindah Saldo' : 'Transaksi'));

    final parsedDate = DateTime.tryParse(tx.transactionDate)?.toLocal();
    final timeStr = parsedDate == null
        ? ''
        : DateFormat('d MMM, HH:mm').format(parsedDate);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              CategoryIconBadge(
                iconKey: isTransfer ? 'transfer' : category?.icon,
                colorHex: isTransfer ? null : category?.colorHex,
                accentColor: isTransfer ? AppTheme.primaryTeal : null,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkPrimary,
                              letterSpacing: -0.1,
                            ),
                          ),
                        ),
                        if (tx.needsReview) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6.5,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppTheme.warningTint,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: const Text(
                              'Cek',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.warningAmber,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      timeStr.isEmpty ? walletLabel : '$walletLabel · $timeStr',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '$prefix${CurrencyFormatter.formatRupiah(tx.amount)}',
                style: AppTheme.numericStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: amountColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
