import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../providers/wallet_providers.dart';
import '../widgets/wallet_form_sheet.dart';

class WalletsScreen extends ConsumerWidget {
  const WalletsScreen({super.key});

  static const _groups = <(String, String, IconData)>[
    ('bank', 'Bank', Icons.account_balance_rounded),
    ('ewallet', 'e-Wallet', Icons.account_balance_wallet_rounded),
    ('cash', 'Tunai', Icons.payments_outlined),
  ];

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Wallet wallet,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Dompet?'),
        content: Text(
          'Dompet "${wallet.name}" beserta seluruh riwayat transaksinya akan '
          'dihapus permanen. Tindakan ini tidak dapat dibatalkan.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true || wallet.id == null) return;
    await ref.read(walletRepositoryProvider).deleteWallet(wallet.id!);
    ref.read(dbRevisionProvider.notifier).bump();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final walletsAsync = ref.watch(walletsListProvider);
    final totalAsync = ref.watch(totalBalanceProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Dompet')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showWalletFormSheet(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Tambah Dompet'),
      ),
      body: walletsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat dompet: $e')),
        data: (wallets) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Card(
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total Saldo Gabungan',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        totalAsync.when(
                          data: CurrencyFormatter.formatRupiah,
                          loading: () => '...',
                          error: (_, _) => '-',
                        ),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${wallets.length} dompet',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer
                              .withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (wallets.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  child: Column(
                    children: [
                      Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 56,
                        color: theme.colorScheme.outline,
                      ),
                      const SizedBox(height: 12),
                      const Text('Belum ada dompet. Tambahkan dompet pertamamu!'),
                    ],
                  ),
                ),
              for (final group in _groups)
                ..._buildGroup(context, ref, wallets, group),
            ],
          );
        },
      ),
    );
  }

  List<Widget> _buildGroup(
    BuildContext context,
    WidgetRef ref,
    List<Wallet> wallets,
    (String, String, IconData) group,
  ) {
    final items = wallets.where((w) => w.type == group.$1).toList();
    if (items.isEmpty) return const [];
    final theme = Theme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
        child: Row(
          children: [
            Icon(group.$3, size: 18, color: theme.colorScheme.primary),
            const SizedBox(width: 8),
            Text(
              group.$2,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
      for (final w in items)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.secondaryContainer,
              child: Icon(
                group.$3,
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
            title: Text(w.name),
            subtitle: Text(
              CurrencyFormatter.formatRupiah(w.balance),
              style: theme.textTheme.bodyLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: w.balance < 0 ? theme.colorScheme.error : null,
              ),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => showWalletFormSheet(context, existing: w),
                ),
                IconButton(
                  tooltip: 'Hapus',
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: theme.colorScheme.error,
                  ),
                  onPressed: () => _confirmDelete(context, ref, w),
                ),
              ],
            ),
            onTap: () => showWalletFormSheet(context, existing: w),
          ),
        ),
    ];
  }
}
