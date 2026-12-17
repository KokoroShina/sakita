import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../ai_parser/presentation/providers/ai_parser_providers.dart';
import '../../../ai_parser/presentation/widgets/natural_text_input_sheet.dart';
import '../../../analytics/presentation/widgets/mom_comparison_card.dart';
import '../../../analytics/presentation/widgets/safe_to_spend_card.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../../transactions/presentation/screens/review_inbox_screen.dart';
import '../../../transactions/presentation/widgets/manual_transaction_sheet.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';
import '../../../wallets/presentation/widgets/wallet_form_sheet.dart';

class DashboardScreen extends ConsumerWidget {
  final VoidCallback? onOpenTransactionsTab;
  final VoidCallback? onOpenWalletsTab;
  final VoidCallback? onOpenSettingsTab;

  const DashboardScreen({
    super.key,
    this.onOpenTransactionsTab,
    this.onOpenWalletsTab,
    this.onOpenSettingsTab,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totalBalanceAsync = ref.watch(totalBalanceProvider);
    final walletsAsync = ref.watch(walletsListProvider);
    final needsReviewAsync = ref.watch(needsReviewTransactionsProvider);
    final offlineQueueAsync = ref.watch(pendingOfflineQueueProvider);
    final recentTxAsync = ref.watch(recentTransactionsProvider);
    final categoriesAsync = ref.watch(categoriesProvider);

    final reviewCount = needsReviewAsync.asData?.value.length ?? 0;
    final pendingQueueCount =
        offlineQueueAsync.asData?.value
            .where((item) => item.status != 'processing')
            .length ??
        0;

    return Scaffold(
      appBar: AppBar(
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sakita'),
            Text(
              'Keuangan Otomatis Offline-First',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: AppTheme.inkSecondary,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Kotak Masuk Perlu Cek',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const ReviewInboxScreen(),
                ),
              );
            },
            icon: Badge(
              isLabelVisible: reviewCount > 0,
              label: Text('$reviewCount'),
              child: const Icon(Icons.fact_check_outlined),
            ),
          ),
          if (onOpenSettingsTab != null)
            IconButton(
              tooltip: 'Pengaturan',
              onPressed: onOpenSettingsTab,
              icon: const Icon(Icons.settings_outlined),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.read(dbRevisionProvider.notifier).bump();
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            // Alert Banner: Needs Review ("Perlu Cek")
            if (reviewCount > 0) ...[
              _StatusBanner(
                icon: Icons.rate_review_rounded,
                color: AppTheme.warningAmber,
                title: '$reviewCount transaksi perlu dicek',
                subtitle: 'Konfirmasi merchant atau kategori 1-ketuk',
                actionLabel: 'Cek',
                onAction: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const ReviewInboxScreen(),
                    ),
                  );
                },
              ),
              const SizedBox(height: 12),
            ],

            // Alert Banner: Offline Queue pending items
            if (pendingQueueCount > 0) ...[
              _StatusBanner(
                icon: Icons.cloud_sync_rounded,
                color: AppTheme.primaryEmerald,
                title: '$pendingQueueCount antrean teks offline',
                subtitle: 'Otomatis diproses saat internet kembali aktif',
                actionLabel: 'Proses',
                onAction: () async {
                  final processed = await ref
                      .read(offlineQueueRunnerProvider)
                      .processPendingQueue();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          processed > 0
                              ? '$processed antrean berhasil diproses!'
                              : 'Belum ada antrean yang dapat diproses sekarang.',
                        ),
                      ),
                    );
                  }
                },
              ),
              const SizedBox(height: 12),
            ],

            // Priority #1 (53.8%): Jatah Aman Jajan Hari Ini (Safe-to-Spend)
            const SafeToSpendCard(),
            const SizedBox(height: 12),

            // Quick Actions: Natural Text AI (1-Tap) & Manual Transaction
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => showNaturalTextInputSheet(context),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('Ketik Santai AI'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => showManualTransactionSheet(context),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    icon: const Icon(Icons.edit_note_rounded, size: 20),
                    label: const Text('Input Manual'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Priority #3 (38.5%): Total Combined Balance & Quick Wallets Strip
            _TotalBalanceSection(
              totalBalanceAsync: totalBalanceAsync,
              walletsAsync: walletsAsync,
              onOpenWalletsTab: onOpenWalletsTab,
            ),
            const SizedBox(height: 16),

            // Priority #2 (46.2%): Month-over-Month Apple-to-Apple Comparison
            const MomComparisonCard(),
            const SizedBox(height: 16),

            // Recent Transactions
            _RecentTransactionsSection(
              recentTxAsync: recentTxAsync,
              wallets: walletsAsync.asData?.value ?? const [],
              categories: categoriesAsync.asData?.value ?? const [],
              onSeeAll: onOpenTransactionsTab,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final String actionLabel;
  final VoidCallback onAction;

  const _StatusBanner({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}

class _TotalBalanceSection extends StatelessWidget {
  final AsyncValue<int> totalBalanceAsync;
  final AsyncValue<List<Wallet>> walletsAsync;
  final VoidCallback? onOpenWalletsTab;

  const _TotalBalanceSection({
    required this.totalBalanceAsync,
    required this.walletsAsync,
    this.onOpenWalletsTab,
  });

  @override
  Widget build(BuildContext context) {
    final wallets = walletsAsync.asData?.value ?? const [];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.account_balance_wallet_rounded,
                  size: 18,
                  color: AppTheme.primaryEmerald,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Total Saldo Gabungan',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.inkSecondary,
                    ),
                  ),
                ),
                if (onOpenWalletsTab != null)
                  TextButton(
                    onPressed: onOpenWalletsTab,
                    child: const Text('Kelola Dompet'),
                  ),
              ],
            ),
            totalBalanceAsync.when(
              data: (total) => Text(
                CurrencyFormatter.formatRupiah(total),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  color: AppTheme.inkPrimary,
                  letterSpacing: -0.5,
                ),
              ),
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: LinearProgressIndicator(),
              ),
              error: (err, _) => Text('Gagal memuat saldo: $err'),
            ),
            const SizedBox(height: 12),
            if (wallets.isEmpty)
              OutlinedButton.icon(
                onPressed: () => showWalletFormSheet(context),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Tambah Dompet & Saldo Awal'),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: wallets.map((w) {
                  return Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppTheme.slateBackground,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      '${w.name}: ${CurrencyFormatter.formatRupiah(w.balance)}',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                  );
                }).toList(),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecentTransactionsSection extends StatelessWidget {
  final AsyncValue<List<TransactionItem>> recentTxAsync;
  final List<Wallet> wallets;
  final List<CategoryModel> categories;
  final VoidCallback? onSeeAll;

  const _RecentTransactionsSection({
    required this.recentTxAsync,
    required this.wallets,
    required this.categories,
    this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final walletMap = {for (final w in wallets) w.id: w};
    final categoryMap = {for (final c in categories) c.id: c};

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Transaksi Terakhir',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.inkPrimary,
                    ),
                  ),
                ),
                if (onSeeAll != null)
                  TextButton(
                    onPressed: onSeeAll,
                    child: const Text('Lihat Semua'),
                  ),
              ],
            ),
            recentTxAsync.when(
              data: (items) {
                if (items.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Text(
                      'Belum ada transaksi. Gunakan "Ketik Santai AI" untuk transaksi tunai atau aktifkan pembaca notifikasi di Pengaturan.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppTheme.inkSecondary,
                      ),
                    ),
                  );
                }
                return Column(
                  children: items.take(5).map((tx) {
                    final category = categoryMap[tx.categoryId];
                    final wallet = walletMap[tx.walletId];
                    final isExpense = tx.type == 'expense';
                    final isIncome = tx.type == 'income';
                    final amountColor = isExpense
                        ? AppTheme.expenseRed
                        : isIncome
                        ? AppTheme.incomeGreen
                        : AppTheme.inkPrimary;
                    final prefix = isExpense
                        ? '-'
                        : isIncome
                        ? '+'
                        : '';
                    final parsedDate = DateTime.tryParse(
                      tx.transactionDate,
                    )?.toLocal();
                    final dateStr = parsedDate != null
                        ? DateFormat('dd MMM, HH:mm').format(parsedDate)
                        : tx.transactionDate;

                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      onTap: () =>
                          showManualTransactionSheet(context, existing: tx),
                      leading: CircleAvatar(
                        backgroundColor: IconMapper.colorFromHex(
                          category?.colorHex,
                        ).withValues(alpha: 0.14),
                        child: Icon(
                          tx.type == 'transfer'
                              ? Icons.swap_horiz_rounded
                              : IconMapper.fromName(category?.icon),
                          color: IconMapper.colorFromHex(category?.colorHex),
                          size: 20,
                        ),
                      ),
                      title: Text(
                        tx.merchantName?.isNotEmpty == true
                            ? tx.merchantName!
                            : (category?.name ?? 'Transaksi'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      subtitle: Text(
                        '${wallet?.name ?? 'Dompet'} • $dateStr${tx.needsReview ? ' • Perlu Cek' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: tx.needsReview
                              ? AppTheme.warningAmber
                              : AppTheme.inkSecondary,
                        ),
                      ),
                      trailing: Text(
                        '$prefix${CurrencyFormatter.formatRupiah(tx.amount)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                          color: amountColor,
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) => Text('Gagal memuat transaksi: $err'),
            ),
          ],
        ),
      ),
    );
  }
}
