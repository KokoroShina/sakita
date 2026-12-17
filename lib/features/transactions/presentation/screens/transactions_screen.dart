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

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  static const _filters = <(String?, String)>[
    (null, 'Semua'),
    ('expense', 'Pengeluaran'),
    ('income', 'Pemasukan'),
    ('transfer', 'Transfer'),
  ];

  String? _filterType;

  Future<void> _confirmDelete(TransactionItem tx) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Transaksi?'),
        content: Text(
          'Transaksi ${CurrencyFormatter.formatRupiah(tx.amount)} akan '
          'dihapus dan saldo dompet dikembalikan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true || tx.id == null) return;
    await ref.read(transactionRepositoryProvider).deleteTransaction(tx.id!);
    ref.read(dbRevisionProvider.notifier).bump();
  }

  @override
  Widget build(BuildContext context) {
    final txAsync = ref.watch(transactionsListProvider);
    final wallets = ref.watch(walletsListProvider).asData?.value ?? const [];
    final categories = ref.watch(categoriesProvider).asData?.value ?? const [];

    return Scaffold(
      appBar: AppBar(title: const Text('Transaksi')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showManualTransactionSheet(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Catat Manual'),
      ),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              itemCount: _filters.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) {
                final f = _filters[i];
                return ChoiceChip(
                  label: Text(f.$2),
                  selected: _filterType == f.$1,
                  onSelected: (_) => setState(() => _filterType = f.$1),
                );
              },
            ),
          ),
          Expanded(
            child: txAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Gagal memuat transaksi: $e')),
              data: (all) {
                final items = _filterType == null
                    ? all
                    : all.where((t) => t.type == _filterType).toList();
                if (items.isEmpty) {
                  return const Center(child: Text('Belum ada transaksi.'));
                }
                return ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 96),
                  itemCount: items.length,
                  itemBuilder: (context, i) => _TransactionTile(
                    tx: items[i],
                    wallets: wallets,
                    categories: categories,
                    onTap: () =>
                        showManualTransactionSheet(context, existing: items[i]),
                    onDelete: () => _confirmDelete(items[i]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _TransactionTile extends StatelessWidget {
  final TransactionItem tx;
  final List<Wallet> wallets;
  final List<CategoryModel> categories;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  const _TransactionTile({
    required this.tx,
    required this.wallets,
    required this.categories,
    required this.onTap,
    required this.onDelete,
  });

  String _walletName(int? id) {
    for (final w in wallets) {
      if (w.id == id) return w.name;
    }
    return '-';
  }

  CategoryModel? get _category {
    for (final c in categories) {
      if (c.id == tx.categoryId) return c;
    }
    return null;
  }

  String _formatDate(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return iso;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isExpense = tx.type == 'expense';
    final isIncome = tx.type == 'income';
    final amountColor = isExpense
        ? theme.colorScheme.error
        : (isIncome ? Colors.green.shade700 : theme.colorScheme.primary);
    final amountText = isExpense
        ? '-${CurrencyFormatter.formatRupiah(tx.amount)}'
        : (isIncome
              ? CurrencyFormatter.formatRupiah(tx.amount, showPlusForPositive: true)
              : CurrencyFormatter.formatRupiah(tx.amount));

    final category = _category;
    final iconData = tx.type == 'transfer'
        ? Icons.swap_horiz_rounded
        : IconMapper.fromName(category?.icon);
    final iconColor = tx.type == 'transfer'
        ? theme.colorScheme.primary
        : IconMapper.colorFromHex(category?.colorHex);

    final title = (tx.merchantName != null && tx.merchantName!.isNotEmpty)
        ? tx.merchantName!
        : (tx.type == 'transfer'
              ? 'Transfer'
              : (category?.name ?? (isExpense ? 'Pengeluaran' : 'Pemasukan')));
    final walletLabel = tx.type == 'transfer'
        ? '${_walletName(tx.walletId)} → ${_walletName(tx.targetWalletId)}'
        : _walletName(tx.walletId);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: iconColor.withValues(alpha: 0.15),
          child: Icon(iconData, color: iconColor),
        ),
        title: Row(
          children: [
            Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
            if (tx.needsReview) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  'Perlu Cek',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.orange.shade900,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: Text('$walletLabel • ${_formatDate(tx.transactionDate)}'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              amountText,
              style: theme.textTheme.titleSmall?.copyWith(
                color: amountColor,
                fontWeight: FontWeight.bold,
              ),
            ),
            IconButton(
              tooltip: 'Hapus',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}
