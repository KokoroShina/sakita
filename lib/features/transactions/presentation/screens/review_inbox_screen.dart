import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';
import '../providers/transaction_providers.dart';
import '../widgets/manual_transaction_sheet.dart';

class ReviewInboxScreen extends ConsumerWidget {
  const ReviewInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviewAsync = ref.watch(needsReviewTransactionsProvider);
    final wallets = ref.watch(walletsListProvider).asData?.value ?? const [];
    final categories = ref.watch(categoriesProvider).asData?.value ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('Perlu Cek')),
      body: reviewAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat data: $e')),
        data: (items) {
          if (items.isEmpty) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.verified_rounded, size: 56, color: Colors.green),
                  SizedBox(height: 12),
                  Text('Semua transaksi sudah terverifikasi 🎉'),
                ],
              ),
            );
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (context, i) => _ReviewCard(
              tx: items[i],
              wallets: wallets,
              categories: categories,
            ),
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

  String get _categoryName {
    if (tx.type == 'transfer') return 'Transfer';
    for (final c in categories) {
      if (c.id == tx.categoryId) return c.name;
    }
    return 'Belum dikategorikan';
  }

  String get _typeLabel {
    switch (tx.type) {
      case 'income':
        return 'Pemasukan';
      case 'transfer':
        return 'Transfer';
      default:
        return 'Pengeluaran';
    }
  }

  Future<void> _confirm(WidgetRef ref) async {
    await ref.read(transactionRepositoryProvider).markReviewed(tx);
    ref.read(dbRevisionProvider.notifier).bump();
  }

  Widget _row(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 80,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final merchant = (tx.merchantName == null || tx.merchantName!.isEmpty)
        ? '(tanpa merchant)'
        : tx.merchantName!;
    final walletLabel = tx.type == 'transfer'
        ? '${_walletName(tx.walletId)} → ${_walletName(tx.targetWalletId)}'
        : _walletName(tx.walletId);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    merchant,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Text(
                  CurrencyFormatter.formatRupiah(tx.amount),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _row(theme, 'Tipe', _typeLabel),
            _row(theme, 'Dompet', walletLabel),
            _row(theme, 'Kategori', _categoryName),
            if (tx.note != null && tx.note!.isNotEmpty)
              _row(theme, 'Catatan', tx.note!),
            if (tx.rawPayload != null && tx.rawPayload!.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  tx.rawPayload!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontStyle: FontStyle.italic,
                  ),
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () =>
                        showManualTransactionSheet(context, existing: tx),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Ubah & Validasi'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _confirm(ref),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Konfirmasi Valid'),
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
