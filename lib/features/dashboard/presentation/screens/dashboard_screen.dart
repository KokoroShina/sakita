import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/sakita_section_header.dart';
import '../../../../core/widgets/wallet_brand_badge.dart';
import '../../../ai_parser/presentation/providers/ai_parser_providers.dart';
import '../../../analytics/presentation/analytics_formatters.dart';
import '../../../analytics/presentation/providers/analytics_providers.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../../transactions/presentation/screens/review_inbox_screen.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';
import '../../../wallets/presentation/widgets/wallet_form_sheet.dart';
import '../../../wallets/presentation/widgets/wallet_mutasi_sheet.dart';
import '../widgets/offline_queue_inspector_sheet.dart';
import '../widgets/paginated_recent_transactions_card.dart';
import '../widgets/unified_balance_hero_card.dart';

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

  void _openReviewInbox(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const ReviewInboxScreen()),
    );
  }

  void _handleStatusPillTap(
    BuildContext context, {
    required int reviewCount,
    required int pendingQueueCount,
  }) {
    if (reviewCount > 0 && pendingQueueCount > 0) {
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: AppTheme.cardSurface,
        builder: (sheetContext) => _DashboardStatusChoiceSheet(
          reviewCount: reviewCount,
          pendingQueueCount: pendingQueueCount,
          onOpenReview: () {
            Navigator.of(sheetContext).pop();
            if (context.mounted) _openReviewInbox(context);
          },
          onOpenQueue: () {
            Navigator.of(sheetContext).pop();
            if (context.mounted) showOfflineQueueInspectorSheet(context);
          },
        ),
      );
      return;
    }
    if (reviewCount > 0) {
      _openReviewInbox(context);
      return;
    }
    if (pendingQueueCount > 0) {
      showOfflineQueueInspectorSheet(context);
      return;
    }
    _openReviewInbox(context);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(analyticsClockProvider)();
    final monthLabel = '${AnalyticsFormatters.monthName(now.month)} ${now.year}';
    final walletsAsync = ref.watch(walletsListProvider);
    final isBalanceVisible = ref.watch(balanceVisibilityProvider);
    final needsReviewAsync = ref.watch(needsReviewTransactionsProvider);
    final offlineQueueAsync = ref.watch(pendingOfflineQueueProvider);

    final reviewCount = needsReviewAsync.asData?.value.length ?? 0;
    final pendingQueueCount =
        offlineQueueAsync.asData?.value
            .where((item) => item.status != 'processing')
            .length ??
        0;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 16,
        title: Row(
          children: [
            const Text('Sakita'),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.cardSurface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: AppTheme.coolBorder),
              ),
              child: Text(
                monthLabel,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.inkSecondary,
                  letterSpacing: 0,
                ),
              ),
            ),
          ],
        ),
        actions: [
          _AppBarStatusPill(
            reviewCount: reviewCount,
            pendingQueueCount: pendingQueueCount,
            onTap: () => _handleStatusPillTap(
              context,
              reviewCount: reviewCount,
              pendingQueueCount: pendingQueueCount,
            ),
          ),
          const SizedBox(width: 14),
        ],
      ),
      body: RefreshIndicator(
        color: AppTheme.primaryTeal,
        onRefresh: () async {
          ref.read(dbRevisionProvider.notifier).bump();
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
          children: [
            // 1. Unified Nusantara Teal Balance & Safe-to-Spend Hero Card
            const UnifiedBalanceHeroCard(),
            const SizedBox(height: 20),

            // 2. Dompet Horizontal Peeking Strip
            SakitaSectionHeader(
              title: 'Dompet',
              actionLabel: onOpenWalletsTab != null ? 'Kelola' : null,
              onActionTap: onOpenWalletsTab,
            ),
            const SizedBox(height: 12),
            _WalletsHorizontalStrip(
              walletsAsync: walletsAsync,
              isBalanceVisible: isBalanceVisible,
            ),
            const SizedBox(height: 20),

            // 3. Paginated Recent Transactions Card (4/page)
            SakitaSectionHeader(
              title: 'Transaksi Terbaru',
              actionLabel: onOpenTransactionsTab != null ? 'Lihat semua' : null,
              onActionTap: onOpenTransactionsTab,
            ),
            const SizedBox(height: 12),
            const PaginatedRecentTransactionsCard(),
          ],
        ),
      ),
    );
  }
}

class _AppBarStatusPill extends StatelessWidget {
  final int reviewCount;
  final int pendingQueueCount;
  final VoidCallback onTap;

  const _AppBarStatusPill({
    required this.reviewCount,
    required this.pendingQueueCount,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final hasReview = reviewCount > 0;
    final hasQueue = pendingQueueCount > 0;

    if (!hasReview && !hasQueue) {
      return Tooltip(
        message: 'Kotak Masuk Perlu Cek',
        child: Material(
          color: AppTheme.cardSurface,
          shape: const CircleBorder(
            side: BorderSide(color: AppTheme.coolBorder),
          ),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: const Padding(
              padding: EdgeInsets.all(9),
              child: SolarIcon(
                SolarIcons.inbox,
                style: SolarIconStyle.linear,
                size: 19,
                color: AppTheme.inkPrimary,
              ),
            ),
          ),
        ),
      );
    }

    final bgColor = hasReview ? AppTheme.warningTint : AppTheme.tealTint;
    final fgColor = hasReview ? AppTheme.warningAmber : AppTheme.primaryTeal;
    final iconName = hasReview ? SolarIcons.bellRing : SolarIcons.clockCircle;
    final label = (hasReview && hasQueue)
        ? '$reviewCount cek · $pendingQueueCount antre'
        : hasReview
        ? '$reviewCount perlu cek'
        : '$pendingQueueCount antrean';

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        key: const Key('dashboard_status_pill'),
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: fgColor.withValues(alpha: 0.28)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SolarIcon(
                iconName,
                style: SolarIconStyle.boldDuotone,
                size: 15,
                color: fgColor,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: fgColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardStatusChoiceSheet extends StatelessWidget {
  final int reviewCount;
  final int pendingQueueCount;
  final VoidCallback onOpenReview;
  final VoidCallback onOpenQueue;

  const _DashboardStatusChoiceSheet({
    required this.reviewCount,
    required this.pendingQueueCount,
    required this.onOpenReview,
    required this.onOpenQueue,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Perlu Perhatian',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w800,
              color: AppTheme.inkPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 14),
          _StatusChoiceCard(
            iconName: SolarIcons.inbox,
            accentColor: AppTheme.warningAmber,
            tintColor: AppTheme.warningTint,
            title: '$reviewCount transaksi perlu dicek',
            subtitle: 'Konfirmasi merchant atau kategori 1-ketuk di Kotak Masuk',
            onTap: onOpenReview,
          ),
          const SizedBox(height: 10),
          _StatusChoiceCard(
            iconName: SolarIcons.clockCircle,
            accentColor: AppTheme.primaryTeal,
            tintColor: AppTheme.tealTint,
            title: '$pendingQueueCount antrean teks offline',
            subtitle: 'Lihat, coba ulang, atau hapus antrean yang tertunda',
            onTap: onOpenQueue,
          ),
        ],
      ),
    );
  }
}

class _StatusChoiceCard extends StatelessWidget {
  final String iconName;
  final Color accentColor;
  final Color tintColor;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _StatusChoiceCard({
    required this.iconName,
    required this.accentColor,
    required this.tintColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.mistCanvas,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.coolBorder),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: tintColor,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: SolarIcon(
                  iconName,
                  style: SolarIconStyle.boldDuotone,
                  size: 20,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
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
              const Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: AppTheme.inkSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WalletsHorizontalStrip extends StatelessWidget {
  final AsyncValue<List<Wallet>> walletsAsync;
  final bool isBalanceVisible;

  const _WalletsHorizontalStrip({
    required this.walletsAsync,
    required this.isBalanceVisible,
  });

  @override
  Widget build(BuildContext context) {
    final wallets = walletsAsync.asData?.value ?? const <Wallet>[];

    if (walletsAsync.isLoading && wallets.isEmpty) {
      return const SizedBox(
        height: 92,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (wallets.isEmpty) {
      return Container(
        decoration: AppTheme.cardDecoration(radius: 16),
        child: Material(
          color: Colors.transparent,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => showWalletFormSheet(context),
            child: Padding(
              padding: const EdgeInsets.all(15),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppTheme.tealTint,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: const SolarIcon(
                      SolarIcons.addCircle,
                      style: SolarIconStyle.boldDuotone,
                      size: 20,
                      color: AppTheme.primaryTeal,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tambah dompet pertama',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                        SizedBox(height: 2),
                        Text(
                          'BCA, GoPay, DANA, OVO, SeaBank, atau Tunai',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppTheme.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppTheme.primaryTeal,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 100,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        itemCount: wallets.length + 1,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (context, index) {
          if (index == wallets.length) {
            return Container(
              width: 78,
              decoration: BoxDecoration(
                color: AppTheme.mutedSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.coolBorder),
              ),
              child: Material(
                color: Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => showWalletFormSheet(context),
                  child: const Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SolarIcon(
                        SolarIcons.addCircle,
                        style: SolarIconStyle.boldDuotone,
                        size: 22,
                        color: AppTheme.primaryTeal,
                      ),
                      SizedBox(height: 5),
                      Text(
                        'Tambah',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.primaryTeal,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          final wallet = wallets[index];
          return _DashboardWalletCard(
            wallet: wallet,
            isBalanceVisible: isBalanceVisible,
            onTap: () => showWalletMutasiSheet(context, wallet),
          );
        },
      ),
    );
  }
}

class _DashboardWalletCard extends StatelessWidget {
  final Wallet wallet;
  final bool isBalanceVisible;
  final VoidCallback onTap;

  const _DashboardWalletCard({
    required this.wallet,
    required this.isBalanceVisible,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final friendlyApp = WalletBrandHelper.friendlyLinkedAppName(
      wallet.packageNameHint,
    );
    return Container(
      width: 158,
      decoration: AppTheme.cardDecoration(radius: 16),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    WalletBrandBadge.fromWallet(wallet, size: 32),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            wallet.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.inkPrimary,
                              letterSpacing: -0.1,
                            ),
                          ),
                          if (friendlyApp != null)
                            Text(
                              friendlyApp,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 10.5,
                                color: AppTheme.inkTertiary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    isBalanceVisible
                        ? CurrencyFormatter.formatRupiah(wallet.balance)
                        : BalanceVisibilityNotifier.maskedBalanceText,
                    style: AppTheme.numericStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      color: wallet.balance < 0 && isBalanceVisible
                          ? AppTheme.expenseRed
                          : AppTheme.inkPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
