import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/monthly_budget.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/providers/core_providers.dart';
import '../../domain/finance_metrics_calculator.dart';

/// Sumber waktu yang dapat di-override saat testing.
final analyticsClockProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// Seluruh transaksi `'expense'` pada jendela bulan lalu s/d bulan berjalan
/// (dengan buffer 1 hari di kedua sisi agar aman terhadap selisih zona waktu;
/// pemfilteran presisi dilakukan oleh [FinanceMetricsCalculator]).
final analyticsExpenseWindowProvider =
    FutureProvider<List<TransactionItem>>((ref) async {
      ref.watch(dbRevisionProvider);
      final db = ref.watch(databaseHelperProvider);
      final now = ref.watch(analyticsClockProvider)();
      final start = DateTime(
        now.year,
        now.month - 1,
        1,
      ).subtract(const Duration(days: 1));
      final end = DateTime(
        now.year,
        now.month + 1,
        1,
      ).add(const Duration(days: 1));
      return db.getTransactions(
        type: 'expense',
        startDateIso: start.toUtc().toIso8601String(),
        endDateIso: end.toUtc().toIso8601String(),
      );
    });

/// Target anggaran bulan berjalan (`monthly_budgets`), `null` bila belum diatur.
final currentMonthlyBudgetProvider = FutureProvider<MonthlyBudget?>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final db = ref.watch(databaseHelperProvider);
  final now = ref.watch(analyticsClockProvider)();
  return db.getMonthlyBudget(FinanceMetricsCalculator.formatYearMonth(now));
});

/// Metrik "Jatah Aman Jajan Hari Ini".
final safeToSpendProvider = FutureProvider<SafeToSpendResult>((ref) async {
  ref.watch(dbRevisionProvider);
  final now = ref.watch(analyticsClockProvider)();
  final budget = await ref.watch(currentMonthlyBudgetProvider.future);
  final transactions = await ref.watch(analyticsExpenseWindowProvider.future);
  return FinanceMetricsCalculator.calculateSafeToSpend(
    referenceDate: now,
    budget: budget,
    transactions: transactions,
  );
});

/// Komparasi Month-over-Month apple-to-apple s/d tanggal X.
final momComparisonProvider = FutureProvider<MomComparisonResult>((ref) async {
  ref.watch(dbRevisionProvider);
  final now = ref.watch(analyticsClockProvider)();
  final transactions = await ref.watch(analyticsExpenseWindowProvider.future);
  return FinanceMetricsCalculator.calculateMomComparison(
    referenceDate: now,
    transactions: transactions,
  );
});

/// Transaksi pengeluaran bulan berjalan (terbaru dulu).
final currentMonthExpensesProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final now = ref.watch(analyticsClockProvider)();
  final transactions = await ref.watch(analyticsExpenseWindowProvider.future);
  return FinanceMetricsCalculator.filterMonthExpenses(
    referenceDate: now,
    transactions: transactions,
  );
});

/// Transaksi "Bocor Halus" (< Rp25.000) bulan berjalan (terbaru dulu).
final microLeakTransactionsProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  final expenses = await ref.watch(currentMonthExpensesProvider.future);
  return expenses
      .where((tx) => tx.amount < FinanceMetricsCalculator.microLeakThreshold)
      .toList();
});

/// Rincian pengeluaran per kategori bulan berjalan.
final categorySpendingProvider = FutureProvider<List<CategorySpending>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final now = ref.watch(analyticsClockProvider)();
  final transactions = await ref.watch(analyticsExpenseWindowProvider.future);
  return FinanceMetricsCalculator.calculateCategoryBreakdown(
    referenceDate: now,
    transactions: transactions,
  );
});
