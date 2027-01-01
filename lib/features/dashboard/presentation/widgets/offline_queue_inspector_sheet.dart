import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/offline_queue_item.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/doodle_empty_state.dart';
import '../../../../core/widgets/sakita_pagination_bar.dart';
import '../../../../core/widgets/wallet_brand_badge.dart';
import '../../../ai_parser/data/offline_queue_runner.dart';
import '../../../ai_parser/presentation/providers/ai_parser_providers.dart';

/// Membuka bottom sheet inspeksi antrean teks/notifikasi offline.
Future<void> showOfflineQueueInspectorSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppTheme.cardSurface,
    builder: (_) => const OfflineQueueInspectorSheet(),
  );
}

class OfflineQueueInspectorSheet extends ConsumerStatefulWidget {
  const OfflineQueueInspectorSheet({super.key});

  @override
  ConsumerState<OfflineQueueInspectorSheet> createState() =>
      _OfflineQueueInspectorSheetState();
}

class _OfflineQueueInspectorSheetState
    extends ConsumerState<OfflineQueueInspectorSheet> {
  static const int _pageSize = 6;
  int _currentPage = 1;
  bool _retryingAll = false;
  int? _busyItemId;

  Future<void> _retryAll() async {
    if (_retryingAll) return;
    setState(() => _retryingAll = true);
    try {
      final db = ref.read(databaseHelperProvider);
      final items = await db.getOfflineQueueItems();
      for (final item in items) {
        if (item.id != null && item.status == 'failed') {
          await db.updateOfflineQueueStatus(
            item.id!,
            status: 'pending',
            retryCount: 0,
          );
        }
      }
      final processed = await ref
          .read(offlineQueueRunnerProvider)
          .processPendingQueue();
      ref.read(dbRevisionProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            processed > 0
                ? '$processed antrean berhasil diproses!'
                : 'Belum ada antrean yang dapat diproses. Cek internet & API Key.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _retryingAll = false);
    }
  }

  Future<void> _retrySingle(OfflineQueueItem item) async {
    final id = item.id;
    if (id == null || _busyItemId != null) return;
    setState(() => _busyItemId = id);
    try {
      final db = ref.read(databaseHelperProvider);
      await db.updateOfflineQueueStatus(id, status: 'pending', retryCount: 0);
      final processed = await ref
          .read(offlineQueueRunnerProvider)
          .processPendingQueue();
      ref.read(dbRevisionProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            processed > 0
                ? 'Antrean berhasil diproses!'
                : 'Masih tertunda. Pastikan internet & API Key aktif.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busyItemId = null);
    }
  }

  Future<void> _deleteItem(OfflineQueueItem item) async {
    final id = item.id;
    if (id == null || _busyItemId != null) return;
    setState(() => _busyItemId = id);
    try {
      await ref.read(databaseHelperProvider).deleteOfflineQueueItem(id);
      ref.read(dbRevisionProvider.notifier).bump();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Item antrean dihapus.')),
      );
    } finally {
      if (mounted) setState(() => _busyItemId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final queueAsync = ref.watch(pendingOfflineQueueProvider);
    final maxHeight = MediaQuery.of(context).size.height * 0.78;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: queueAsync.when(
          loading: () => const SizedBox(
            height: 200,
            child: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('Gagal memuat antrean: $e'),
          ),
          data: (items) {
            final totalPages = (items.length / _pageSize).ceil().clamp(1, 999);
            final safePage = _currentPage.clamp(1, totalPages);
            final start = (safePage - 1) * _pageSize;
            final end = (start + _pageSize).clamp(0, items.length);
            final pageItems = items.isEmpty
                ? const <OfflineQueueItem>[]
                : items.sublist(start, end);

            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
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
                        SolarIcons.clockCircle,
                        style: SolarIconStyle.boldDuotone,
                        size: 21,
                        color: AppTheme.primaryTeal,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Antrean Offline',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.3,
                              color: AppTheme.inkPrimary,
                            ),
                          ),
                          Text(
                            items.isEmpty
                                ? 'Tidak ada teks atau notifikasi tertunda'
                                : '${items.length} item menunggu diproses AI',
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (items.isNotEmpty)
                      FilledButton.icon(
                        onPressed: _retryingAll ? null : _retryAll,
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        icon: _retryingAll
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const SolarIcon(
                                SolarIcons.refresh,
                                style: SolarIconStyle.linear,
                                size: 15,
                                color: Colors.white,
                              ),
                        label: const Text('Coba Semua'),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                if (items.isEmpty)
                  const DoodleEmptyState(
                    assetName: 'empty_inbox.svg',
                    title: 'Antrean offline bersih!',
                    subtitle:
                        'Semua notifikasi dan catatan santai kamu sudah selesai diproses.',
                    illustrationHeight: 120,
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 20),
                  )
                else ...[
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: pageItems.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = pageItems[index];
                        final isBusy = _busyItemId == item.id;
                        return _OfflineQueueItemCard(
                          item: item,
                          busy: isBusy || _retryingAll,
                          onRetry: () => _retrySingle(item),
                          onDelete: () => _deleteItem(item),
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
                      onPageChanged: (p) => setState(() => _currentPage = p),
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

class _OfflineQueueItemCard extends StatelessWidget {
  final OfflineQueueItem item;
  final bool busy;
  final VoidCallback onRetry;
  final VoidCallback onDelete;

  const _OfflineQueueItemCard({
    required this.item,
    required this.busy,
    required this.onRetry,
    required this.onDelete,
  });

  ({String label, Color bg, Color fg}) get _statusMeta {
    switch (item.status) {
      case 'processing':
        return (
          label: 'Memproses',
          bg: AppTheme.infoTint,
          fg: AppTheme.infoBlue,
        );
      case 'failed':
        return (
          label: 'Gagal',
          bg: AppTheme.expenseTint,
          fg: AppTheme.expenseRed,
        );
      default:
        return (
          label: 'Menunggu',
          bg: AppTheme.warningTint,
          fg: AppTheme.warningAmber,
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _statusMeta;
    final parsed = DateTime.tryParse(item.createdAt)?.toLocal();
    final timeStr = parsed != null
        ? DateFormat('d MMM, HH:mm').format(parsed)
        : '';
    final sourceLabel =
        WalletBrandHelper.friendlyLinkedAppName(item.packageName) ??
        (item.source == 'notification' ? 'Notifikasi' : 'Ketik Santai');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.cardDecoration(
        radius: 16,
        color: AppTheme.mistCanvas,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: status.bg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  status.label,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: status.fg,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sourceLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.inkPrimary,
                  ),
                ),
              ),
              if (timeStr.isNotEmpty)
                Text(
                  timeStr,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.inkTertiary,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            item.rawText,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12.5,
              color: AppTheme.inkSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (item.retryCount > 0)
                Text(
                  'Percobaan ${item.retryCount}/${OfflineQueueRunner.maxRetryCount}',
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppTheme.inkTertiary,
                  ),
                ),
              const Spacer(),
              TextButton.icon(
                onPressed: busy ? null : onDelete,
                style: TextButton.styleFrom(
                  foregroundColor: AppTheme.expenseRed,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const SolarIcon(
                  SolarIcons.trashBinTrash,
                  style: SolarIconStyle.linear,
                  size: 15,
                  color: AppTheme.expenseRed,
                ),
                label: const Text('Hapus', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(width: 6),
              FilledButton.tonalIcon(
                onPressed: busy ? null : onRetry,
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.tealTint,
                  foregroundColor: AppTheme.primaryTeal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const SolarIcon(
                  SolarIcons.refresh,
                  style: SolarIconStyle.linear,
                  size: 14,
                  color: AppTheme.primaryTeal,
                ),
                label: const Text(
                  'Coba Ulang',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
