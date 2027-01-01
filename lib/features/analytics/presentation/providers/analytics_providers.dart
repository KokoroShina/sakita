import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/monthly_budget.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/providers/core_providers.dart';
import '../../domain/finance_metrics_calculator.dart';

/// Ringkasan arus kas bulanan (`income`, `expense`, `net`, `savingsRate` dalam %).
class MonthlyCashflowSummary {
  final int income;
  final int expense;
  final int net;

  /// Rasio tabungan dalam persen (`((income - expense) / income) * 100.0`).
  /// Bernilai `0.0` bila `income <= 0`.
  final double savingsRate;

  const MonthlyCashflowSummary({
    required this.income,
    required this.expense,
    required this.net,
    required this.savingsRate,
  });

  static const MonthlyCashflowSummary zero = MonthlyCashflowSummary(
    income: 0,
    expense: 0,
    net: 0,
    savingsRate: 0.0,
  );

  /// Menghitung ringkasan arus kas dari daftar transaksi pada bulan [referenceDate].
  /// Transaksi `'transfer'` diabaikan agar tidak menggandakan arus kas.
  factory MonthlyCashflowSummary.fromTransactions(
    List<TransactionItem> transactions, {
    required DateTime referenceDate,
  }) {
    var totalIncome = 0;
    var totalExpense = 0;

    for (final tx in transactions) {
      if (tx.type != 'income' && tx.type != 'expense') continue;
      final parsed = DateTime.tryParse(tx.transactionDate.trim());
      if (parsed == null) continue;
      final resolved = referenceDate.isUtc ? parsed.toUtc() : parsed.toLocal();
      if (resolved.year != referenceDate.year ||
          resolved.month != referenceDate.month) {
        continue;
      }
      if (tx.type == 'income') {
        totalIncome += tx.amount;
      } else {
        totalExpense += tx.amount;
      }
    }

    final net = totalIncome - totalExpense;
    final rate = totalIncome <= 0 ? 0.0 : (net / totalIncome) * 100.0;
    return MonthlyCashflowSummary(
      income: totalIncome,
      expense: totalExpense,
      net: net,
      savingsRate: rate,
    );
  }
}

/// Sumber waktu yang dapat di-override saat testing.
final analyticsClockProvider = Provider<DateTime Function()>((ref) {
  return DateTime.now;
});

/// Bulan yang sedang ditinjau pada Tab Analisis.
///
/// Nilai `null` berarti mengikuti bulan berjalan dari [analyticsClockProvider]
/// (menjaga determinisme seluruh test berbasis clock).
class SelectedAnalyticsMonthNotifier extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  DateTime get _clockNow => ref.read(analyticsClockProvider)();

  /// Memilih bulan tertentu; bila sama dengan bulan berjalan, kembali ke `null`.
  void selectMonth(DateTime month) {
    final now = _clockNow;
    if (month.year == now.year && month.month == now.month) {
      state = null;
    } else {
      state = DateTime(month.year, month.month, 1);
    }
  }

  /// Mundur 1 bulan dari bulan aktif saat ini.
  void previousMonth() {
    final active = state ?? _clockNow;
    selectMonth(DateTime(active.year, active.month - 1, 1));
  }

  /// Maju 1 bulan, maksimal sampai bulan berjalan.
  void nextMonth() {
    final now = _clockNow;
    final active = state ?? now;
    final candidate = DateTime(active.year, active.month + 1, 1);
    final currentMonthStart = DateTime(now.year, now.month, 1);
    if (candidate.isAfter(currentMonthStart)) {
      state = null;
      return;
    }
    selectMonth(candidate);
  }

  /// Kembali ke bulan berjalan.
  void resetToCurrentMonth() {
    state = null;
  }
}

final selectedAnalyticsMonthProvider =
    NotifierProvider<SelectedAnalyticsMonthNotifier, DateTime?>(
      SelectedAnalyticsMonthNotifier.new,
    );

/// Tanggal referensi efektif untuk Tab Analisis:
/// - Bulan berjalan (`selected == null` atau sama): tepat `analyticsClockProvider()`.
/// - Bulan lampau: akhir hari terakhir bulan tsb agar komparasi MoM & total penuh.
final effectiveAnalyticsDateProvider = Provider<DateTime>((ref) {
  final now = ref.watch(analyticsClockProvider)();
  final selected = ref.watch(selectedAnalyticsMonthProvider);
  if (selected == null ||
      (selected.year == now.year && selected.month == now.month)) {
    return now;
  }
  final currentMonthStart = DateTime(now.year, now.month, 1);
  final selectedStart = DateTime(selected.year, selected.month, 1);
  if (selectedStart.isBefore(currentMonthStart)) {
    final lastDay = FinanceMetricsCalculator.daysInMonth(
      selected.year,
      selected.month,
    );
    return DateTime(selected.year, selected.month, lastDay, 23, 59, 59);
  }
  return selectedStart;
});

/// `true` apabila Tab Analisis sedang menampilkan bulan berjalan.
final isViewingCurrentAnalyticsMonthProvider = Provider<bool>((ref) {
  final now = ref.watch(analyticsClockProvider)();
  final effective = ref.watch(effectiveAnalyticsDateProvider);
  return effective.year == now.year && effective.month == now.month;
});

Future<List<TransactionItem>> _fetchMonthTransactions(
  Ref ref,
  DateTime referenceDate,
) async {
  final db = ref.watch(databaseHelperProvider);
  final start = DateTime(
    referenceDate.year,
    referenceDate.month,
    1,
  ).subtract(const Duration(days: 1));
  final end = DateTime(
    referenceDate.year,
    referenceDate.month + 1,
    1,
  ).add(const Duration(days: 1));

  final rows = await db.getTransactions(
    startDateIso: start.toUtc().toIso8601String(),
    endDateIso: end.toUtc().toIso8601String(),
  );

  return rows.where((tx) {
    final parsed = DateTime.tryParse(tx.transactionDate.trim());
    if (parsed == null) return false;
    final resolved = referenceDate.isUtc ? parsed.toUtc() : parsed.toLocal();
    return resolved.year == referenceDate.year &&
        resolved.month == referenceDate.month;
  }).toList();
}

/// Seluruh transaksi `'expense'` pada jendela bulan sebelumnya s/d bulan terpilih
/// (default: bulan berjalan) dengan buffer 1 hari di kedua sisi.
final analyticsExpenseWindowProvider =
    FutureProvider<List<TransactionItem>>((ref) async {
      ref.watch(dbRevisionProvider);
      final db = ref.watch(databaseHelperProvider);
      final refDate = ref.watch(effectiveAnalyticsDateProvider);
      final start = DateTime(
        refDate.year,
        refDate.month - 1,
        1,
      ).subtract(const Duration(days: 1));
      final end = DateTime(
        refDate.year,
        refDate.month + 1,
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

/// Target anggaran untuk bulan terpilih di Tab Analisis (`null` bila belum diatur).
final selectedMonthlyBudgetProvider = FutureProvider<MonthlyBudget?>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final db = ref.watch(databaseHelperProvider);
  final refDate = ref.watch(effectiveAnalyticsDateProvider);
  return db.getMonthlyBudget(FinanceMetricsCalculator.formatYearMonth(refDate));
});

/// Metrik "Jatah Aman Jajan Hari Ini" khusus **bulan berjalan** (untuk Hero Beranda,
/// tidak terpengaruh perpindahan bulan di Tab Analisis).
final currentMonthSafeToSpendProvider = FutureProvider<SafeToSpendResult>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final now = ref.watch(analyticsClockProvider)();
  final budget = await ref.watch(currentMonthlyBudgetProvider.future);
  final transactions = await _fetchMonthTransactions(ref, now);
  return FinanceMetricsCalculator.calculateSafeToSpend(
    referenceDate: now,
    budget: budget,
    transactions: transactions,
  );
});

/// Metrik "Jatah Aman Jajan Hari Ini" (mengikuti [selectedAnalyticsMonthProvider],
/// default bulan berjalan sesuai [analyticsClockProvider]).
final safeToSpendProvider = FutureProvider<SafeToSpendResult>((ref) async {
  ref.watch(dbRevisionProvider);
  final refDate = ref.watch(effectiveAnalyticsDateProvider);
  final budget = await ref.watch(selectedMonthlyBudgetProvider.future);
  final transactions = await ref.watch(analyticsExpenseWindowProvider.future);
  return FinanceMetricsCalculator.calculateSafeToSpend(
    referenceDate: refDate,
    budget: budget,
    transactions: transactions,
  );
});

/// Komparasi Month-over-Month apple-to-apple s/d tanggal X
/// (mengikuti [selectedAnalyticsMonthProvider]).
final momComparisonProvider = FutureProvider<MomComparisonResult>((ref) async {
  ref.watch(dbRevisionProvider);
  final refDate = ref.watch(effectiveAnalyticsDateProvider);
  final transactions = await ref.watch(analyticsExpenseWindowProvider.future);
  return FinanceMetricsCalculator.calculateMomComparison(
    referenceDate: refDate,
    transactions: transactions,
  );
});

/// Transaksi pengeluaran pada bulan terpilih (default bulan berjalan, terbaru dulu).
final currentMonthExpensesProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final refDate = ref.watch(effectiveAnalyticsDateProvider);
  final transactions = await ref.watch(analyticsExpenseWindowProvider.future);
  return FinanceMetricsCalculator.filterMonthExpenses(
    referenceDate: refDate,
    transactions: transactions,
  );
});

/// Transaksi "Bocor Halus" (< Rp25.000) pada bulan terpilih (terbaru dulu).
final microLeakTransactionsProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  final expenses = await ref.watch(currentMonthExpensesProvider.future);
  return expenses
      .where((tx) => tx.amount < FinanceMetricsCalculator.microLeakThreshold)
      .toList();
});

/// Rincian pengeluaran per kategori pada bulan terpilih.
final categorySpendingProvider = FutureProvider<List<CategorySpending>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final refDate = ref.watch(effectiveAnalyticsDateProvider);
  final transactions = await ref.watch(analyticsExpenseWindowProvider.future);
  return FinanceMetricsCalculator.calculateCategoryBreakdown(
    referenceDate: refDate,
    transactions: transactions,
  );
});

/// Ringkasan arus kas **bulan berjalan** (`Masuk` / `Keluar` / `Net` / `Savings Rate`)
/// untuk kartu Hero Beranda (tidak terpengaruh month switcher Tab Analisis).
final currentMonthCashflowProvider = FutureProvider<MonthlyCashflowSummary>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final now = ref.watch(analyticsClockProvider)();
  final transactions = await _fetchMonthTransactions(ref, now);
  return MonthlyCashflowSummary.fromTransactions(
    transactions,
    referenceDate: now,
  );
});

/// Seluruh transaksi pada bulan terpilih di Tab Analisis.
final selectedMonthTransactionsProvider =
    FutureProvider<List<TransactionItem>>((ref) async {
      ref.watch(dbRevisionProvider);
      final refDate = ref.watch(effectiveAnalyticsDateProvider);
      return _fetchMonthTransactions(ref, refDate);
    });

/// Ringkasan arus kas untuk bulan terpilih di Tab Analisis (`CashflowSavingsCard`).
final selectedMonthCashflowProvider = FutureProvider<MonthlyCashflowSummary>((
  ref,
) async {
  final refDate = ref.watch(effectiveAnalyticsDateProvider);
  final transactions = await ref.watch(
    selectedMonthTransactionsProvider.future,
  );
  return MonthlyCashflowSummary.fromTransactions(
    transactions,
    referenceDate: refDate,
  );
});
