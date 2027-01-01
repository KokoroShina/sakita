import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/transaction_item.dart';
import '../../../../core/providers/core_providers.dart';
import '../../data/transaction_repository.dart';

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(ref.watch(databaseHelperProvider));
});

final transactionsListProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  return ref.watch(transactionRepositoryProvider).getTransactions();
});

/// 20 transaksi terbaru untuk kartu terpaginasi di Beranda (5 halaman × 4 baris).
final recentTransactionsProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  return ref.watch(transactionRepositoryProvider).getTransactions(limit: 20);
});

/// Mutasi khusus satu dompet (baik sebagai dompet asal maupun tujuan transfer).
final walletTransactionsProvider =
    FutureProvider.family<List<TransactionItem>, int>((ref, walletId) async {
      ref.watch(dbRevisionProvider);
      return ref
          .watch(transactionRepositoryProvider)
          .getTransactions(walletId: walletId);
    });

/// Seluruh transaksi pada bulan lokal yang diwakili [month] (`year` & `month`).
///
/// Gunakan `DateTime(year, month)` agar cache key Riverpod `.family` stabil.
final transactionsByMonthProvider =
    FutureProvider.family<List<TransactionItem>, DateTime>((ref, month) async {
      ref.watch(dbRevisionProvider);
      final db = ref.watch(databaseHelperProvider);
      final start = DateTime(
        month.year,
        month.month,
        1,
      ).subtract(const Duration(days: 1));
      final end = DateTime(
        month.year,
        month.month + 1,
        1,
      ).add(const Duration(days: 1));

      final candidates = await db.getTransactions(
        startDateIso: start.toUtc().toIso8601String(),
        endDateIso: end.toUtc().toIso8601String(),
      );

      return candidates.where((tx) {
        final parsed = DateTime.tryParse(tx.transactionDate.trim());
        if (parsed == null) return false;
        final local = parsed.toLocal();
        return local.year == month.year && local.month == month.month;
      }).toList();
    });

final needsReviewTransactionsProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  return ref
      .watch(transactionRepositoryProvider)
      .getTransactions(needsReview: true);
});
