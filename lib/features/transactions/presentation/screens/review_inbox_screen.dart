import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import '../../../wallets/presentation/providers/wallet_providers.dart';
import '../providers/transaction_providers.dart';
import '../widgets/manual_transaction_sheet.dart';

class ReviewInboxScreen extends ConsumerStatefulWidget {
  const ReviewInboxScreen({super.key});

  @override
  ConsumerState<ReviewInboxScreen> createState() => _ReviewInboxScreenState();
}

class _ReviewInboxScreenState extends ConsumerState<ReviewInboxScreen> {
  static const int _pageSize = 10;

  int _currentPage = 1;
  bool _bulkConfirming = false;

  Future<void> _confirmAll(List<TransactionItem> items) async {
    if (items.isEmpty || _bulkConfirming) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Konfirmasi Semua?'),
        content: Text(
          'Semua ${items.length} transaksi pending akan ditandai valid dan masuk ke catatan final.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Konfirmasi Semua'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _bulkConfirming = true);
    try {
      final repo = ref.read(transactionRepositoryProvider);
      for (final tx in items) {
        await repo.markReviewed(tx);
      }
      ref.read(dbRevisionProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${items.length} transaksi berhasil dikonfirmasi!'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _bulkConfirming = false;
          _currentPage = 1;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final reviewAsync = ref.watch(needsReviewTransactionsProvider);
    final wallets = ref.watch(walletsListProvider).asData?.value ?? const [];
    final categories = ref.watch(categoriesProvider).asData?.value ?? const [];
    final pendingItems =
        reviewAsync.asData?.value ?? const <TransactionItem>[];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Perlu Cek'),
        actions: [
          if (pendingItems.length > 1)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: TextButton.icon(
                onPressed: _bulkConfirming
                    ? null
                    : () => _confirmAll(pendingItems),
                style: TextButton.styleFrom(
                  backgroundColor: AppTheme.tealTint,
                  foregroundColor: AppTheme.primaryTeal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                icon: _bulkConfirming
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.primaryTeal,
                        ),
                      )
                    : const SolarIcon(
                        SolarIcons.checkCircle,
                        style: SolarIconStyle.boldDuotone,
                        size: 16,
                        color: AppTheme.primaryTeal,
                      ),
                label: const Text(
                  'Konfirmasi Semua',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
      ),
      body: reviewAsync.when(
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppTheme.primaryTeal),
        ),
        error: (e, _) => Center(child: Text('Gagal memuat data: $e')),
        data: (items) {
          if (items.isEmpty) {
            return const DoodleEmptyState(
              assetName: 'empty_inbox.svg',
              title: 'Semua beres dicek!',
              subtitle: 'Notifikasi transaksi udah rapi semua, santai dulu.',
            );
          }

          final totalPages = (items.length + _pageSize - 1) ~/ _pageSize;
          final safePage = _currentPage.clamp(1, totalPages);
          final startIndex = (safePage - 1) * _pageSize;
          final endIndex = (startIndex + _pageSize).clamp(0, items.length);
          final pageItems = items.sublist(startIndex, endIndex);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              for (final tx in pageItems)
                _ReviewCard(
                  tx: tx,
                  wallets: wallets,
                  categories: categories,
                ),
              if (totalPages > 1) ...[
                const SizedBox(height: 4),
                Container(
                  decoration: AppTheme.cardDecoration(radius: 16),
                  child: SakitaPaginationBar(
                    currentPage: safePage,
                    totalPages: totalPages,
                    onPageChanged: (page) {
                      setState(() => _currentPage = page);
                    },
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _ReviewCard extends ConsumerWidget {
  final TransactionItem tx;
  final List<Wallet> wallets;
  final List<CategoryModel> categories;

  const _ReviewCard({
    required this.tx,
    required this.wallets,
    required this.categories,
  });

  String _walletName(int? id) {
    for (final w in wallets) {
      if (w.id == id) return w.name;
    }
    return '-';
  }

  CategoryModel? get _currentCategory {
    if (tx.type == 'transfer') return null;
    for (final c in categories) {
      if (c.id == tx.categoryId) return c;
    }
    return null;
  }

  String get _categoryName {
    if (tx.type == 'transfer') return 'Transfer';
    return _currentCategory?.name ?? 'Belum dikategorikan';
  }

  (String label, Color fg, Color bg) get _typeBadge {
    switch (tx.type) {
      case 'income':
        return ('Pemasukan', AppTheme.incomeGreen, AppTheme.incomeTint);
      case 'transfer':
        return ('Transfer', AppTheme.primaryTeal, AppTheme.tealTint);
      default:
        return ('Pengeluaran', AppTheme.expenseRed, AppTheme.expenseTint);
    }
  }

  Future<void> _confirm(
    BuildContext context,
    WidgetRef ref, {
    int? overrideCategoryId,
  }) async {
    await ref
        .read(transactionRepositoryProvider)
        .markReviewed(tx, categoryId: overrideCategoryId);
    ref.read(dbRevisionProvider.notifier).bump();
    if (!context.mounted) return;
    if (overrideCategoryId != null) {
      final catName = categories
          .where((c) => c.id == overrideCategoryId)
          .map((c) => c.name)
          .firstOrNull;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Dikonfirmasi sebagai ${catName ?? 'kategori pilihan'}.',
          ),
        ),
      );
    }
  }

  Future<void> _rejectAndDelete(BuildContext context, WidgetRef ref) async {
    if (tx.id == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tolak & Hapus Transaksi?'),
        content: Text(
          'Transaksi ${CurrencyFormatter.formatRupiah(tx.amount)} akan '
          'dihapus permanen (misalnya jika notifikasi bukan transaksi asli) dan saldo dompet dikembalikan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.expenseRed,
              foregroundColor: Colors.white,
            ),
            child: const Text('Tolak & Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await ref.read(transactionRepositoryProvider).deleteTransaction(tx.id!);
    ref.read(dbRevisionProvider.notifier).bump();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Transaksi ditolak & dihapus.')),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppTheme.inkSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppTheme.inkPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final merchant = (tx.merchantName == null || tx.merchantName!.isEmpty)
        ? '(tanpa merchant)'
        : tx.merchantName!;
    final walletLabel = tx.type == 'transfer'
        ? '${_walletName(tx.walletId)} → ${_walletName(tx.targetWalletId)}'
        : _walletName(tx.walletId);
    final badge = _typeBadge;
    final quickCategories = tx.type == 'transfer'
        ? const <CategoryModel>[]
        : categories.where((c) => c.type == tx.type && c.id != null).toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: AppTheme.cardDecoration(radius: 18),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CategoryIconBadge(
                  iconKey: tx.type == 'transfer'
                      ? 'transfer'
                      : (_currentCategory?.icon ?? 'more_horiz'),
                  colorHex: tx.type == 'transfer'
                      ? null
                      : _currentCategory?.colorHex,
                  accentColor: tx.type == 'transfer'
                      ? AppTheme.primaryTeal
                      : null,
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        merchant,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.inkPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: badge.$3,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badge.$1,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: badge.$2,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  CurrencyFormatter.formatRupiah(tx.amount),
                  style: AppTheme.numericStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    color: tx.type == 'income'
                        ? AppTheme.incomeGreen
                        : AppTheme.inkPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            _row('Dompet', walletLabel),
            _row('Kategori', _categoryName),
            if (tx.note != null && tx.note!.isNotEmpty)
              _row('Catatan', tx.note!),
            if (tx.rawPayload != null && tx.rawPayload!.isNotEmpty) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: AppTheme.mutedSurface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.coolBorder),
                ),
                child: Text(
                  tx.rawPayload!,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.inkSecondary,
                    height: 1.4,
                  ),
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            if (quickCategories.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Pilih kategori & konfirmasi 1 ketuk:',
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.inkSecondary,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final cat in quickCategories)
                    _QuickCategoryChip(
                      category: cat,
                      isCurrent: cat.id == tx.categoryId,
                      onTap: () =>
                          _confirm(context, ref, overrideCategoryId: cat.id),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: [
                OutlinedButton(
                  onPressed: () => _rejectAndDelete(context, ref),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.expenseRed,
                    backgroundColor: AppTheme.expenseTint.withValues(
                      alpha: 0.45,
                    ),
                    side: BorderSide(
                      color: AppTheme.expenseRed.withValues(alpha: 0.35),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SolarIcon(
                        SolarIcons.trashBinTrash,
                        style: SolarIconStyle.boldDuotone,
                        size: 16,
                        color: AppTheme.expenseRed,
                      ),
                      SizedBox(width: 5),
                      Text('Tolak', style: TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () =>
                      showManualTransactionSheet(context, existing: tx),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SolarIcon(
                        SolarIcons.penNewSquare,
                        style: SolarIconStyle.linear,
                        size: 16,
                        color: AppTheme.inkPrimary,
                      ),
                      SizedBox(width: 5),
                      Text('Ubah', style: TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _confirm(context, ref),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                    ),
                    icon: const SolarIcon(
                      SolarIcons.checkCircle,
                      style: SolarIconStyle.boldDuotone,
                      size: 17,
                      color: Colors.white,
                    ),
                    label: const Text(
                      'Konfirmasi',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickCategoryChip extends StatelessWidget {
  final CategoryModel category;
  final bool isCurrent;
  final VoidCallback onTap;

  const _QuickCategoryChip({
    required this.category,
    required this.isCurrent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: isCurrent ? AppTheme.tealTint : AppTheme.mutedSurface,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isCurrent ? AppTheme.primaryTeal : AppTheme.coolBorder,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CategoryIconBadge(
                iconKey: category.icon,
                colorHex: category.colorHex,
                size: 20,
                borderRadius: 6,
              ),
              const SizedBox(width: 6),
              Text(
                category.name,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w600,
                  color: isCurrent ? AppTheme.primaryTeal : AppTheme.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
