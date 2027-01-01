import 'dart:math' as math;

import '../../../core/models/monthly_budget.dart';
import '../../../core/models/transaction_item.dart';

/// Hasil kalkulasi metrik "Jatah Aman Jajan Hari Ini" (Safe-to-Spend).
///
/// Formula (`docs/MVP Blueprint.md` §2.4):
/// `(Target Anggaran - Pengeluaran Tetap - Total Belanja Bulan Berjalan)
///   / Jumlah Hari Tersisa di Bulan Ini (termasuk hari ini)`.
class SafeToSpendResult {
  final bool hasBudget;
  final int totalLimit;
  final int fixedExpenses;
  final int currentMonthSpent;

  /// `totalLimit - fixedExpenses - currentMonthSpent` (0 bila belum ada budget).
  final int remainingDisposableBudget;

  /// Jumlah hari tersisa di bulan berjalan termasuk hari ini (minimal 1).
  final int remainingDaysInclusive;

  /// Jumlah total hari pada bulan referensi (28/29/30/31).
  final int daysInMonth;

  /// `remainingDisposableBudget ~/ remainingDaysInclusive`, atau 0 bila
  /// `!hasBudget`. Bernilai negatif bila defisit (over-budget).
  final int dailySafeToSpend;

  /// `true` bila `remainingDisposableBudget < 0`.
  final bool isOverBudget;

  const SafeToSpendResult({
    required this.hasBudget,
    required this.totalLimit,
    required this.fixedExpenses,
    required this.currentMonthSpent,
    required this.remainingDisposableBudget,
    required this.remainingDaysInclusive,
    required this.daysInMonth,
    required this.dailySafeToSpend,
    required this.isOverBudget,
  });

  /// Anggaran fleksibel bulanan (`totalLimit - fixedExpenses`).
  int get disposableBudget => totalLimit - fixedExpenses;

  /// Rasio belanja terhadap anggaran fleksibel (0.0 – 1.0) untuk progress bar.
  double get spentRatio {
    final disposable = disposableBudget;
    if (!hasBudget) return 0.0;
    if (disposable <= 0) return currentMonthSpent > 0 ? 1.0 : 0.0;
    return math.max(0.0, math.min(1.0, currentMonthSpent / disposable));
  }
}

/// Titik data kumulatif harian untuk grafik komparasi MoM.
class DailyCumulativePoint {
  /// Tanggal ke- (1..X).
  final int day;
  final int currentMonthCumulative;
  final int previousMonthCumulative;

  const DailyCumulativePoint({
    required this.day,
    required this.currentMonthCumulative,
    required this.previousMonthCumulative,
  });

  @override
  String toString() =>
      'DailyCumulativePoint(day: $day, current: $currentMonthCumulative, '
      'previous: $previousMonthCumulative)';
}

/// Hasil komparasi pengeluaran Month-over-Month (apple-to-apple s/d tanggal X).
class MomComparisonResult {
  /// Tanggal `X` pada tanggal referensi (hari ini).
  final int referenceDay;

  /// Batas tanggal pada bulan lalu: `min(X, jumlahHariBulanLalu)`.
  final int previousMonthCutoffDay;

  /// `'YYYY-MM'` bulan berjalan.
  final String currentYearMonth;

  /// `'YYYY-MM'` bulan sebelumnya.
  final String previousYearMonth;

  final int currentMonthSpendToDayX;
  final int previousMonthSpendToDayX;

  /// `((current - prev) / prev) * 100.0`; `null` bila `prev == 0` dan
  /// `current > 0`; `0.0` bila keduanya 0.
  final double? deltaPercentage;

  /// Kurva kumulatif hari 1 s/d `X`.
  final List<DailyCumulativePoint> cumulativeSeries;

  /// Jumlah transaksi "Bocor Halus" (`< Rp25.000`) bulan berjalan.
  final int microLeakCount;

  /// Total nominal transaksi "Bocor Halus" bulan berjalan.
  final int microLeakTotal;

  const MomComparisonResult({
    required this.referenceDay,
    required this.previousMonthCutoffDay,
    required this.currentYearMonth,
    required this.previousYearMonth,
    required this.currentMonthSpendToDayX,
    required this.previousMonthSpendToDayX,
    required this.deltaPercentage,
    required this.cumulativeSeries,
    required this.microLeakCount,
    required this.microLeakTotal,
  });

  /// Selisih nominal absolut (bulan ini - bulan lalu).
  int get deltaAmount => currentMonthSpendToDayX - previousMonthSpendToDayX;

  /// `true` bila pengeluaran bulan ini lebih hemat dibanding bulan lalu.
  bool get isSpendingLower =>
      currentMonthSpendToDayX < previousMonthSpendToDayX;
}

/// Agregasi pengeluaran per kategori pada bulan berjalan.
class CategorySpending {
  /// `null` = transaksi tanpa kategori.
  final int? categoryId;
  final int totalAmount;
  final int transactionCount;

  const CategorySpending({
    required this.categoryId,
    required this.totalAmount,
    required this.transactionCount,
  });
}

/// Mesin kalkulasi metrik finansial murni (tanpa I/O) agar mudah diuji.
class FinanceMetricsCalculator {
  FinanceMetricsCalculator._();

  /// Ambang batas transaksi "Bocor Halus" (strictly kurang dari Rp25.000).
  static const int microLeakThreshold = 25000;

  /// Format `'YYYY-MM'` (contoh: `2026-12`).
  static String formatYearMonth(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    return '$y-$m';
  }

  /// Jumlah hari pada bulan tertentu (akurat untuk Februari tahun kabisat).
  static int daysInMonth(int year, int month) {
    return DateTime(year, month + 1, 0).day;
  }

  /// Mengonversi `transactionDate` (ISO-8601) ke zona waktu yang konsisten
  /// dengan [reference]: lokal bila `reference` lokal, UTC bila `reference` UTC.
  static DateTime? _resolveDate(String iso, DateTime reference) {
    final parsed = DateTime.tryParse(iso.trim());
    if (parsed == null) return null;
    return reference.isUtc ? parsed.toUtc() : parsed.toLocal();
  }

  static bool _isSameMonth(DateTime a, int year, int month) {
    return a.year == year && a.month == month;
  }

  /// Menghitung metrik Safe-to-Spend harian untuk bulan [referenceDate].
  ///
  /// Hanya transaksi bertipe `'expense'` pada bulan & tahun [referenceDate]
  /// yang dihitung. Transaksi `'income'` dan `'transfer'` diabaikan.
  static SafeToSpendResult calculateSafeToSpend({
    required DateTime referenceDate,
    required MonthlyBudget? budget,
    required List<TransactionItem> transactions,
  }) {
    final year = referenceDate.year;
    final month = referenceDate.month;
    final totalDays = daysInMonth(year, month);
    final remainingDays = math.max(1, totalDays - referenceDate.day + 1);

    var spent = 0;
    for (final tx in transactions) {
      if (tx.type != 'expense') continue;
      final date = _resolveDate(tx.transactionDate, referenceDate);
      if (date == null) continue;
      if (_isSameMonth(date, year, month)) {
        spent += tx.amount;
      }
    }

    if (budget == null || budget.totalLimit <= 0) {
      return SafeToSpendResult(
        hasBudget: false,
        totalLimit: 0,
        fixedExpenses: 0,
        currentMonthSpent: spent,
        remainingDisposableBudget: 0,
        remainingDaysInclusive: remainingDays,
        daysInMonth: totalDays,
        dailySafeToSpend: 0,
        isOverBudget: false,
      );
    }

    final remaining = budget.totalLimit - budget.fixedExpenses - spent;
    return SafeToSpendResult(
      hasBudget: true,
      totalLimit: budget.totalLimit,
      fixedExpenses: budget.fixedExpenses,
      currentMonthSpent: spent,
      remainingDisposableBudget: remaining,
      remainingDaysInclusive: remainingDays,
      daysInMonth: totalDays,
      dailySafeToSpend: remaining ~/ remainingDays,
      isOverBudget: remaining < 0,
    );
  }

  /// Komparasi pengeluaran Month-over-Month secara apple-to-apple:
  /// tanggal 1 s/d `X` bulan ini vs tanggal 1 s/d `min(X, hariBulanLalu)`
  /// bulan lalu (`docs/MVP Blueprint.md` §2.4).
  static MomComparisonResult calculateMomComparison({
    required DateTime referenceDate,
    required List<TransactionItem> transactions,
  }) {
    final year = referenceDate.year;
    final month = referenceDate.month;
    final dayX = referenceDate.day;

    // DateTime menormalkan bulan 0 → Desember tahun sebelumnya.
    final prevAnchor = DateTime(year, month - 1, 1);
    final prevYear = prevAnchor.year;
    final prevMonth = prevAnchor.month;
    final prevDays = daysInMonth(prevYear, prevMonth);
    final prevCutoff = math.min(dayX, prevDays);

    // Index 1..31 berisi total pengeluaran per tanggal.
    final currentDaily = List<int>.filled(32, 0);
    final previousDaily = List<int>.filled(32, 0);
    var microCount = 0;
    var microTotal = 0;

    for (final tx in transactions) {
      if (tx.type != 'expense') continue;
      final date = _resolveDate(tx.transactionDate, referenceDate);
      if (date == null) continue;

      if (_isSameMonth(date, year, month)) {
        if (date.day <= dayX) {
          currentDaily[date.day] += tx.amount;
          if (tx.amount < microLeakThreshold) {
            microCount++;
            microTotal += tx.amount;
          }
        }
      } else if (_isSameMonth(date, prevYear, prevMonth)) {
        if (date.day <= prevCutoff) {
          previousDaily[date.day] += tx.amount;
        }
      }
    }

    final series = <DailyCumulativePoint>[];
    var runningCurrent = 0;
    var runningPrevious = 0;
    for (var day = 1; day <= dayX; day++) {
      runningCurrent += currentDaily[day];
      if (day <= prevCutoff) {
        runningPrevious += previousDaily[day];
      }
      series.add(
        DailyCumulativePoint(
          day: day,
          currentMonthCumulative: runningCurrent,
          previousMonthCumulative: runningPrevious,
        ),
      );
    }

    final current = runningCurrent;
    final previous = runningPrevious;

    double? delta;
    if (previous == 0) {
      delta = current == 0 ? 0.0 : null;
    } else {
      delta = ((current - previous) / previous) * 100.0;
    }

    return MomComparisonResult(
      referenceDay: dayX,
      previousMonthCutoffDay: prevCutoff,
      currentYearMonth: formatYearMonth(referenceDate),
      previousYearMonth: formatYearMonth(prevAnchor),
      currentMonthSpendToDayX: current,
      previousMonthSpendToDayX: previous,
      deltaPercentage: delta,
      cumulativeSeries: List<DailyCumulativePoint>.unmodifiable(series),
      microLeakCount: microCount,
      microLeakTotal: microTotal,
    );
  }

  /// Filter transaksi `'expense'` pada bulan [referenceDate].
  static List<TransactionItem> filterMonthExpenses({
    required DateTime referenceDate,
    required List<TransactionItem> transactions,
  }) {
    final result = <TransactionItem>[];
    for (final tx in transactions) {
      if (tx.type != 'expense') continue;
      final date = _resolveDate(tx.transactionDate, referenceDate);
      if (date == null) continue;
      if (_isSameMonth(date, referenceDate.year, referenceDate.month)) {
        result.add(tx);
      }
    }
    return result;
  }

  /// Rincian pengeluaran per kategori bulan berjalan (urut terbesar dulu).
  static List<CategorySpending> calculateCategoryBreakdown({
    required DateTime referenceDate,
    required List<TransactionItem> transactions,
  }) {
    final totals = <int?, int>{};
    final counts = <int?, int>{};
    for (final tx in filterMonthExpenses(
      referenceDate: referenceDate,
      transactions: transactions,
    )) {
      totals[tx.categoryId] = (totals[tx.categoryId] ?? 0) + tx.amount;
      counts[tx.categoryId] = (counts[tx.categoryId] ?? 0) + 1;
    }
    final list = [
      for (final entry in totals.entries)
        CategorySpending(
          categoryId: entry.key,
          totalAmount: entry.value,
          transactionCount: counts[entry.key] ?? 0,
        ),
    ];
    list.sort((a, b) => b.totalAmount.compareTo(a.totalAmount));
    return list;
  }
}
