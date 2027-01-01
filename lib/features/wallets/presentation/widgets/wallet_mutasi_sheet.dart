import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/category_icon_badge.dart';
import '../../../../core/widgets/doodle_empty_state.dart';
import '../../../../core/widgets/sakita_pagination_bar.dart';
import '../../../../core/widgets/wallet_brand_badge.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../../transactions/presentation/widgets/manual_transaction_sheet.dart';
import '../providers/wallet_providers.dart';
import 'wallet_form_sheet.dart';

/// Membuka bottom sheet mutasi khusus satu dompet (paginasi 8 item/halaman)
/// lengkap dengan tombol cepat `Pindah Saldo` & `Edit Dompet`.
Future<void> showWalletMutasiSheet(BuildContext context, Wallet wallet) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppTheme.cardSurface,
    builder: (_) => WalletMutasiSheet(wallet: wallet),
  );
}

class WalletMutasiSheet extends ConsumerStatefulWidget {
  final Wallet wallet;

  const WalletMutasiSheet({super.key, required this.wallet});

  @override
  ConsumerState<WalletMutasiSheet> createState() => _WalletMutasiSheetState();
}

class _WalletMutasiSheetState extends ConsumerState<WalletMutasiSheet> {
  static const int _pageSize = 8;
  int _currentPage = 1;

  String _typeLabel(String type) {
    switch (type) {
      case 'bank':
        return 'Rekening Bank';
      case 'ewallet':
        return 'E-Wallet';
      default:
        return 'Uang Tunai';
    }
  }

  String _walletName(List<Wallet> wallets, int? id) {
    if (id == null) return 'Dompet';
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
    final wallets = ref.watch(walletsListProvider).asData?.value ?? const [];
    final liveWallet = wallets.cast<Wallet?>().firstWhere(
      (w) => w?.id == widget.wallet.id,
      orElse: () => widget.wallet,
    )!;
    final isVisible = ref.watch(balanceVisibilityProvider);
    final categories = ref.watch(categoriesProvider).asData?.value ?? const [];
    final friendlyApp = WalletBrandHelper.friendlyLinkedAppName(
      liveWallet.packageNameHint,
    );

    final walletId = liveWallet.id;
    final txAsync = walletId != null
        ? ref.watch(walletTransactionsProvider(walletId))
        : const AsyncData<List<TransactionItem>>([]);

    final maxHeight = MediaQuery.of(context).size.height * 0.84;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Wallet Identity Header
            Row(
              children: [
                WalletBrandBadge.fromWallet(liveWallet, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        liveWallet.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: AppTheme.inkPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            _typeLabel(liveWallet.type),
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.inkSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (friendlyApp != null)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.tealTint,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                'Auto: $friendlyApp',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.primaryTeal,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Balance & Quick Actions Panel
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppTheme.mistCanvas,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.coolBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Saldo Saat Ini',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkSecondary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isVisible
                        ? CurrencyFormatter.formatRupiah(liveWallet.balance)
                        : BalanceVisibilityNotifier.maskedBalanceText,
                    style: AppTheme.numericStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      color: liveWallet.balance < 0 && isVisible
                          ? AppTheme.expenseRed
                          : AppTheme.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            showManualTransactionSheet(
                              context,
                              initialType: 'transfer',
                              initialWalletId: liveWallet.id,
                            );
                          },
                          style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                          ),
                          icon: const SolarIcon(
                            SolarIcons.transferHorizontal,
                            style: SolarIconStyle.boldDuotone,
                            size: 17,
                            color: Colors.white,
                          ),
                          label: const Text('Pindah Saldo'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => showWalletFormSheet(
                            context,
                            existing: liveWallet,
                          ),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 11,
                            ),
                          ),
                          icon: const SolarIcon(
                            SolarIcons.penNewSquare,
                            style: SolarIconStyle.linear,
                            size: 17,
                            color: AppTheme.inkPrimary,
                          ),
                          label: const Text('Edit Dompet'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // Mutasi Header
            const Text(
              'Riwayat Mutasi',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppTheme.inkPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 10),

            // Paginated Mutasi List
            Flexible(
              child: txAsync.when(
                loading: () => const SizedBox(
                  height: 160,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('Gagal memuat mutasi: $e'),
                ),
                data: (items) {
                  if (items.isEmpty) {
                    return const DoodleEmptyState(
                      assetName: 'empty_transactions.svg',
                      title: 'Belum ada mutasi',
                      subtitle:
                          'Transaksi masuk, keluar, atau pindah saldo di dompet ini bakal muncul di sini.',
                      illustrationHeight: 112,
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 18,
                      ),
                    );
                  }

                  final totalPages = (items.length / _pageSize).ceil().clamp(
                    1,
                    999,
                  );
                  final safePage = _currentPage.clamp(1, totalPages);
                  final start = (safePage - 1) * _pageSize;
                  final end = (start + _pageSize).clamp(0, items.length);
                  final pageItems = items.sublist(start, end);

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Container(
                          decoration: AppTheme.cardDecoration(radius: 16),
                          clipBehavior: Clip.antiAlias,
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: pageItems.length,
                            separatorBuilder: (_, _) => const Divider(
                              height: 1,
                              indent: 64,
                              endIndent: 14,
                            ),
                            itemBuilder: (context, index) {
                              final tx = pageItems[index];
                              return _WalletMutasiRow(
                                tx: tx,
                                currentWalletId: liveWallet.id,
                                category: _categoryById(
                                  categories,
                                  tx.categoryId,
                                ),
                                sourceWalletName: _walletName(
                                  wallets,
                                  tx.walletId,
                                ),
                                targetWalletName: _walletName(
                                  wallets,
                                  tx.targetWalletId,
                                ),
                                onTap: () => showManualTransactionSheet(
                                  context,
                                  existing: tx,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      if (totalPages > 1) ...[
                        const SizedBox(height: 8),
                        SakitaPaginationBar(
                          currentPage: safePage,
                          totalPages: totalPages,
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          onPageChanged: (p) =>
                              setState(() => _currentPage = p),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WalletMutasiRow extends StatelessWidget {
  final TransactionItem tx;
  final int? currentWalletId;
  final CategoryModel? category;
  final String sourceWalletName;
  final String targetWalletName;
  final VoidCallback onTap;

  const _WalletMutasiRow({
    required this.tx,
    required this.currentWalletId,
    required this.category,
    required this.sourceWalletName,
    required this.targetWalletName,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isTransfer = tx.type == 'transfer';
    final isTransferIn =
        isTransfer && currentWalletId != null && tx.targetWalletId == currentWalletId;
    final isPositive = tx.type == 'income' || isTransferIn;

    final amountColor = isPositive
        ? AppTheme.incomeGreen
        : isTransfer
        ? AppTheme.skyAccent
        : AppTheme.inkPrimary;
    final prefix = isPositive ? '+' : '-';

    final title = (tx.merchantName != null && tx.merchantName!.isNotEmpty)
        ? tx.merchantName!
        : (tx.note != null && tx.note!.isNotEmpty)
        ? tx.note!
        : (category?.name ?? (isTransfer ? 'Pindah Saldo' : 'Transaksi'));

    final parsedDate = DateTime.tryParse(tx.transactionDate)?.toLocal();
    final timeStr = parsedDate != null
        ? DateFormat('d MMM, HH:mm').format(parsedDate)
        : '';

    final subtitle = isTransfer
        ? (isTransferIn
              ? 'Dari $sourceWalletName · $timeStr'
              : 'Ke $targetWalletName · $timeStr')
        : (category != null ? '${category!.name} · $timeStr' : timeStr);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          child: Row(
            children: [
              CategoryIconBadge(
                iconKey: isTransfer ? 'transfer' : category?.icon,
                colorHex: isTransfer ? null : category?.colorHex,
                accentColor: isTransfer ? AppTheme.primaryTeal : null,
                size: 38,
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
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkPrimary,
                            ),
                          ),
                        ),
                        if (tx.needsReview) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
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
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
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
                '$prefix${CurrencyFormatter.formatRupiah(tx.amount)}',
                style: AppTheme.numericStyle(
                  fontSize: 13.5,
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
