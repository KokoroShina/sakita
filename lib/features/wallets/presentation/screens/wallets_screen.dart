import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/doodle_empty_state.dart';
import '../../../../core/widgets/hero_doodle_painter.dart';
import '../../../../core/widgets/wallet_brand_badge.dart';
import '../../../transactions/presentation/widgets/manual_transaction_sheet.dart';
import '../providers/wallet_providers.dart';
import '../widgets/wallet_form_sheet.dart';
import '../widgets/wallet_mutasi_sheet.dart';

class WalletsScreen extends ConsumerWidget {
  const WalletsScreen({super.key});

  static const _groups = <(String, String)>[
    ('bank', 'Rekening Bank'),
    ('ewallet', 'E-Wallet'),
    ('cash', 'Uang Tunai'),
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
              backgroundColor: AppTheme.expenseRed,
              foregroundColor: Colors.white,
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

  int _sumType(List<Wallet> wallets, String type) {
    var total = 0;
    for (final w in wallets) {
      if (w.type == type) total += w.balance;
    }
    return total;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final walletsAsync = ref.watch(walletsListProvider);
    final totalAsync = ref.watch(totalBalanceProvider);
    final isVisible = ref.watch(balanceVisibilityProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Dompet')),
      body: walletsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat dompet: $e')),
        data: (wallets) {
          final totalBalance = totalAsync.asData?.value;
          final bankTotal = _sumType(wallets, 'bank');
          final ewalletTotal = _sumType(wallets, 'ewallet');
          final cashTotal = _sumType(wallets, 'cash');

          return RefreshIndicator(
            color: AppTheme.primaryTeal,
            onRefresh: () async {
              ref.read(dbRevisionProvider.notifier).bump();
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
              children: [
                // Nusantara Teal Net Worth Hero Card
                _NetWorthHeroCard(
                  totalBalance: totalBalance,
                  walletCount: wallets.length,
                  bankTotal: bankTotal,
                  ewalletTotal: ewalletTotal,
                  cashTotal: cashTotal,
                  isVisible: isVisible,
                  onToggleVisibility: () => ref
                      .read(balanceVisibilityProvider.notifier)
                      .toggle(),
                  onTransfer: () => showManualTransactionSheet(
                    context,
                    initialType: 'transfer',
                  ),
                  onAddWallet: () => showWalletFormSheet(context),
                ),

                if (wallets.isEmpty) ...[
                  const SizedBox(height: 18),
                  Container(
                    decoration: AppTheme.cardDecoration(),
                    child: DoodleEmptyState(
                      assetName: 'empty_wallets.svg',
                      title: 'Dompetmu masih kosong',
                      subtitle:
                          'Tambahkan rekening bank, e-wallet, atau uang tunai biar semua saldomu rapi di satu tempat.',
                      ctaLabel: 'Tambah Dompet',
                      ctaIcon: Icons.add_rounded,
                      onCtaTap: () => showWalletFormSheet(context),
                    ),
                  ),
                ],

                for (final group in _groups)
                  ..._buildGroup(
                    context,
                    ref,
                    wallets,
                    group,
                    isVisible: isVisible,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _buildGroup(
    BuildContext context,
    WidgetRef ref,
    List<Wallet> wallets,
    (String, String) group, {
    required bool isVisible,
  }) {
    final items = wallets.where((w) => w.type == group.$1).toList();
    if (items.isEmpty) return const [];

    var groupSubtotal = 0;
    for (final w in items) {
      groupSubtotal += w.balance;
    }

    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(2, 22, 2, 10),
        child: Row(
          children: [
            Expanded(
              child: Text(
                group.$2,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.25,
                  color: AppTheme.inkPrimary,
                ),
              ),
            ),
            Text(
              isVisible
                  ? CurrencyFormatter.formatRupiah(groupSubtotal)
                  : BalanceVisibilityNotifier.maskedBalanceText,
              style: AppTheme.numericStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.inkSecondary,
              ),
            ),
          ],
        ),
      ),
      Container(
        decoration: AppTheme.cardDecoration(),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            for (var i = 0; i < items.length; i++) ...[
              _WalletListRow(
                wallet: items[i],
                isVisible: isVisible,
                onTap: () => showWalletMutasiSheet(context, items[i]),
                onEdit: () => showWalletFormSheet(context, existing: items[i]),
                onDelete: () => _confirmDelete(context, ref, items[i]),
              ),
              if (i < items.length - 1)
                const Divider(height: 1, indent: 68, endIndent: 16),
            ],
          ],
        ),
      ),
    ];
  }
}

class _NetWorthHeroCard extends StatelessWidget {
  final int? totalBalance;
  final int walletCount;
  final int bankTotal;
  final int ewalletTotal;
  final int cashTotal;
  final bool isVisible;
  final VoidCallback onToggleVisibility;
  final VoidCallback onTransfer;
  final VoidCallback onAddWallet;

  const _NetWorthHeroCard({
    required this.totalBalance,
    required this.walletCount,
    required this.bankTotal,
    required this.ewalletTotal,
    required this.cashTotal,
    required this.isVisible,
    required this.onToggleVisibility,
    required this.onTransfer,
    required this.onAddWallet,
  });

  @override
  Widget build(BuildContext context) {
    final formatted = totalBalance != null
        ? CurrencyFormatter.formatRupiah(totalBalance!)
        : null;
    final numericPart = formatted?.replaceFirst('-Rp', '').replaceFirst('Rp', '');
    final isNegative = (totalBalance ?? 0) < 0;

    return Container(
      decoration: AppTheme.heroDecoration(radius: 22),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: CustomPaint(
          painter: const HeroDoodlePainter(),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header Row
                Row(
                  children: [
                    Text(
                      'Total Kekayaan',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$walletCount dompet',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Tooltip(
                      message: isVisible
                          ? 'Sembunyikan saldo'
                          : 'Tampilkan saldo',
                      child: Material(
                        color: Colors.white.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(999),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(999),
                          onTap: onToggleVisibility,
                          child: Padding(
                            padding: const EdgeInsets.all(7),
                            child: SolarIcon(
                              isVisible
                                  ? SolarIcons.eye
                                  : SolarIcons.eyeClosed,
                              style: SolarIconStyle.boldDuotone,
                              size: 16,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Main Amount
                if (!isVisible)
                  Text(
                    BalanceVisibilityNotifier.maskedBalanceText,
                    style: AppTheme.numericStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: 1.0,
                    ),
                  )
                else if (numericPart != null)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          isNegative ? '-Rp' : 'Rp',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          numericPart,
                          style: AppTheme.numericStyle(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.8,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const Text(
                    'Rp...',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                const SizedBox(height: 14),

                // 3-Column Frosted Breakdown (Bank · E-Wallet · Tunai)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.16),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _BreakdownColumn(
                          label: 'Bank',
                          amount: bankTotal,
                          isVisible: isVisible,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 28,
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                      Expanded(
                        child: _BreakdownColumn(
                          label: 'E-Wallet',
                          amount: ewalletTotal,
                          isVisible: isVisible,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 28,
                        color: Colors.white.withValues(alpha: 0.2),
                      ),
                      Expanded(
                        child: _BreakdownColumn(
                          label: 'Tunai',
                          amount: cashTotal,
                          isVisible: isVisible,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 2 Quick-Action Pills
                Row(
                  children: [
                    Expanded(
                      child: _HeroActionPill(
                        label: 'Pindah Saldo',
                        iconName: SolarIcons.transferHorizontal,
                        filled: false,
                        onTap: onTransfer,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _HeroActionPill(
                        label: '+ Dompet',
                        iconName: SolarIcons.addCircle,
                        filled: true,
                        onTap: onAddWallet,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BreakdownColumn extends StatelessWidget {
  final String label;
  final int amount;
  final bool isVisible;

  const _BreakdownColumn({
    required this.label,
    required this.amount,
    required this.isVisible,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: Colors.white.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              isVisible ? CurrencyFormatter.formatRupiah(amount) : '••••••',
              style: AppTheme.numericStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroActionPill extends StatelessWidget {
  final String label;
  final String iconName;
  final bool filled;
  final VoidCallback onTap;

  const _HeroActionPill({
    required this.label,
    required this.iconName,
    required this.filled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? Colors.white : Colors.white.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(13),
      child: InkWell(
        borderRadius: BorderRadius.circular(13),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(13),
            border: filled
                ? null
                : Border.all(color: Colors.white.withValues(alpha: 0.25)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SolarIcon(
                iconName,
                style: SolarIconStyle.boldDuotone,
                size: 16,
                color: filled ? AppTheme.primaryTeal : Colors.white,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: filled ? AppTheme.primaryTeal : Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletListRow extends StatelessWidget {
  final Wallet wallet;
  final bool isVisible;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  const _WalletListRow({
    required this.wallet,
    required this.isVisible,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final friendlyApp = WalletBrandHelper.friendlyLinkedAppName(
      wallet.packageNameHint,
    );

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              WalletBrandBadge.fromWallet(wallet, size: 42),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      wallet.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkPrimary,
                        letterSpacing: -0.1,
                      ),
                    ),
                    if (friendlyApp != null) ...[
                      const SizedBox(height: 3),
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
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryTeal,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isVisible
                    ? CurrencyFormatter.formatRupiah(wallet.balance)
                    : BalanceVisibilityNotifier.maskedBalanceText,
                style: AppTheme.numericStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w700,
                  color: wallet.balance < 0 && isVisible
                      ? AppTheme.expenseRed
                      : AppTheme.inkPrimary,
                ),
              ),
              PopupMenuButton<String>(
                icon: const Icon(
                  Icons.more_vert_rounded,
                  size: 19,
                  color: AppTheme.inkSecondary,
                ),
                onSelected: (action) {
                  if (action == 'mutasi') {
                    onTap();
                  } else if (action == 'edit') {
                    onEdit();
                  } else if (action == 'delete') {
                    onDelete();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'mutasi',
                    child: Text('Lihat mutasi'),
                  ),
                  PopupMenuItem(
                    value: 'edit',
                    child: Text('Edit dompet'),
                  ),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(
                      'Hapus dompet',
                      style: TextStyle(color: AppTheme.expenseRed),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
