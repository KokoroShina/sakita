import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sakita/core/constants/app_constants.dart';
import 'package:sakita/core/database/database_helper.dart';
import 'package:sakita/core/models/monthly_budget.dart';
import 'package:sakita/core/models/offline_queue_item.dart';
import 'package:sakita/core/models/transaction_item.dart';
import 'package:sakita/core/models/wallet.dart';
import 'package:sakita/core/providers/core_providers.dart';
import 'package:sakita/core/security/secure_storage_service.dart';
import 'package:sakita/features/analytics/domain/finance_metrics_calculator.dart';
import 'package:sakita/features/analytics/presentation/providers/analytics_providers.dart';
import 'package:sakita/features/settings/data/backup_service.dart';
import 'package:sakita/features/settings/presentation/screens/settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

TransactionItem _tx({
  int? id,
  int walletId = 1,
  int? targetWalletId,
  int? categoryId = 1,
  String type = 'expense',
  required int amount,
  required DateTime dateUtc,
  String? merchantName,
  String? note,
  String source = 'manual',
  bool needsReview = false,
  String? rawPayload,
}) {
  final iso = dateUtc.toUtc().toIso8601String();
  return TransactionItem(
    id: id,
    walletId: walletId,
    targetWalletId: targetWalletId,
    categoryId: categoryId,
    type: type,
    amount: amount,
    merchantName: merchantName,
    note: note,
    source: source,
    needsReview: needsReview,
    transactionDate: iso,
    rawPayload: rawPayload,
    createdAt: iso,
  );
}

class _StubSettingsDatabaseHelper extends DatabaseHelper {
  _StubSettingsDatabaseHelper() : super.custom(factory: databaseFactoryFfi);

  @override
  Future<MonthlyBudget?> getMonthlyBudget(String yearMonth) async => null;
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('FinanceMetricsCalculator — Safe-to-Spend', () {
    test('mengembalikan hasBudget=false saat budget belum diatur', () {
      final ref = DateTime.utc(2026, 12, 12);
      final result = FinanceMetricsCalculator.calculateSafeToSpend(
        referenceDate: ref,
        budget: null,
        transactions: [
          _tx(amount: 75000, dateUtc: DateTime.utc(2026, 12, 5)),
          _tx(
            type: 'income',
            amount: 1000000,
            dateUtc: DateTime.utc(2026, 12, 6),
          ),
        ],
      );

      expect(result.hasBudget, isFalse);
      expect(result.currentMonthSpent, 75000);
      expect(result.remainingDisposableBudget, 0);
      expect(result.dailySafeToSpend, 0);
      expect(result.daysInMonth, 31);
      expect(result.remainingDaysInclusive, 20); // 12..31 inklusif
      expect(result.isOverBudget, isFalse);
    });

    test(
      'skenario normal pertengahan bulan dan mengabaikan income/transfer/bulan lain',
      () {
        final ref = DateTime.utc(2026, 11, 16); // November = 30 hari
        const budget = MonthlyBudget(
          yearMonth: '2026-11',
          totalLimit: 3000000,
          fixedExpenses: 1000000,
          createdAt: '2026-11-01T00:00:00.000Z',
        );
        final txs = [
          _tx(amount: 300000, dateUtc: DateTime.utc(2026, 11, 2)),
          _tx(amount: 200000, dateUtc: DateTime.utc(2026, 11, 15)),
          // Income & transfer tidak boleh mengurangi jatah belanja.
          _tx(
            type: 'income',
            amount: 5000000,
            dateUtc: DateTime.utc(2026, 11, 10),
          ),
          _tx(
            type: 'transfer',
            targetWalletId: 2,
            amount: 400000,
            dateUtc: DateTime.utc(2026, 11, 11),
          ),
          // Bulan sebelumnya tidak ikut dihitung.
          _tx(amount: 900000, dateUtc: DateTime.utc(2026, 10, 28)),
        ];

        final result = FinanceMetricsCalculator.calculateSafeToSpend(
          referenceDate: ref,
          budget: budget,
          transactions: txs,
        );

        expect(result.hasBudget, isTrue);
        expect(result.daysInMonth, 30);
        expect(result.remainingDaysInclusive, 15); // 16..30 inklusif
        expect(result.currentMonthSpent, 500000);
        expect(result.remainingDisposableBudget, 1500000); // 3jt - 1jt - 500rb
        expect(result.dailySafeToSpend, 100000); // 1.500.000 / 15
        expect(result.isOverBudget, isFalse);
        expect(result.spentRatio, closeTo(0.25, 0.0001));
      },
    );

    test('skenario hari terakhir bulan menghasilkan sisa 1 hari', () {
      final ref = DateTime.utc(2026, 12, 31);
      const budget = MonthlyBudget(
        yearMonth: '2026-12',
        totalLimit: 2000000,
        fixedExpenses: 500000,
        createdAt: '2026-12-01T00:00:00.000Z',
      );
      final result = FinanceMetricsCalculator.calculateSafeToSpend(
        referenceDate: ref,
        budget: budget,
        transactions: [
          _tx(amount: 1200000, dateUtc: DateTime.utc(2026, 12, 20)),
        ],
      );

      expect(result.daysInMonth, 31);
      expect(result.remainingDaysInclusive, 1);
      expect(result.remainingDisposableBudget, 300000);
      expect(result.dailySafeToSpend, 300000);
      expect(result.isOverBudget, isFalse);
    });

    test('skenario tahun kabisat 29 Februari (2028-02-20 -> sisa 10 hari)', () {
      final leapRef = DateTime.utc(2028, 2, 20);
      const leapBudget = MonthlyBudget(
        yearMonth: '2028-02',
        totalLimit: 2500000,
        fixedExpenses: 500000,
        createdAt: '2028-02-01T00:00:00.000Z',
      );
      final leapResult = FinanceMetricsCalculator.calculateSafeToSpend(
        referenceDate: leapRef,
        budget: leapBudget,
        transactions: [
          _tx(amount: 1000000, dateUtc: DateTime.utc(2028, 2, 10)),
        ],
      );

      expect(FinanceMetricsCalculator.daysInMonth(2028, 2), 29);
      expect(FinanceMetricsCalculator.daysInMonth(2026, 2), 28);
      expect(leapResult.daysInMonth, 29);
      expect(leapResult.remainingDaysInclusive, 10); // 20..29 inklusif
      expect(leapResult.remainingDisposableBudget, 1000000);
      expect(leapResult.dailySafeToSpend, 100000);

      // Pastikan tahun non-kabisat pada tanggal yang sama bersisa 9 hari.
      final nonLeapResult = FinanceMetricsCalculator.calculateSafeToSpend(
        referenceDate: DateTime.utc(2026, 2, 20),
        budget: leapBudget.copyWith(yearMonth: '2026-02'),
        transactions: [
          _tx(amount: 1000000, dateUtc: DateTime.utc(2026, 2, 10)),
        ],
      );
      expect(nonLeapResult.daysInMonth, 28);
      expect(nonLeapResult.remainingDaysInclusive, 9);
    });

    test('skenario over-budget (defisit)', () {
      final ref = DateTime.utc(2026, 12, 22); // 10 hari tersisa
      const budget = MonthlyBudget(
        yearMonth: '2026-12',
        totalLimit: 1500000,
        fixedExpenses: 500000,
        createdAt: '2026-12-01T00:00:00.000Z',
      );
      final result = FinanceMetricsCalculator.calculateSafeToSpend(
        referenceDate: ref,
        budget: budget,
        transactions: [
          _tx(amount: 1300000, dateUtc: DateTime.utc(2026, 12, 15)),
        ],
      );

      expect(result.isOverBudget, isTrue);
      expect(result.remainingDisposableBudget, -300000);
      expect(result.dailySafeToSpend, -30000);
      expect(result.spentRatio, 1.0);
    });
  });

  group('FinanceMetricsCalculator — Komparasi MoM Apple-to-Apple', () {
    test(
      'hanya menghitung transaksi 1..X bulan lalu dan mengabaikan tgl > X',
      () {
        final ref = DateTime.utc(2026, 12, 12);
        final txs = [
          // Bulan ini (Desember 2026) s/d tgl 12: 15rb + 24.999 + 160.001 = 200.000
          _tx(amount: 15000, dateUtc: DateTime.utc(2026, 12, 1)),
          _tx(amount: 24999, dateUtc: DateTime.utc(2026, 12, 5)),
          _tx(amount: 160001, dateUtc: DateTime.utc(2026, 12, 12)),
          // Batas tepat 25.000 bukan bocor halus
          _tx(amount: 25000, dateUtc: DateTime.utc(2026, 12, 10)),
          // Transaksi masa depan (tgl 15) harus diabaikan
          _tx(amount: 999000, dateUtc: DateTime.utc(2026, 12, 15)),

          // Bulan lalu (November 2026) 1..12: 100rb + 150rb = 250.000
          _tx(amount: 100000, dateUtc: DateTime.utc(2026, 11, 1)),
          _tx(amount: 150000, dateUtc: DateTime.utc(2026, 11, 12)),
          // Bulan lalu tgl 13..30 TIDAK BOLEH ikut dihitung!
          _tx(amount: 500000, dateUtc: DateTime.utc(2026, 11, 13)),
          _tx(amount: 1200000, dateUtc: DateTime.utc(2026, 11, 25)),
          _tx(amount: 300000, dateUtc: DateTime.utc(2026, 11, 30)),
        ];

        final mom = FinanceMetricsCalculator.calculateMomComparison(
          referenceDate: ref,
          transactions: txs,
        );

        expect(mom.referenceDay, 12);
        expect(mom.previousMonthCutoffDay, 12);
        expect(mom.currentYearMonth, '2026-12');
        expect(mom.previousYearMonth, '2026-11');
        expect(mom.currentMonthSpendToDayX, 225000);
        expect(mom.previousMonthSpendToDayX, 250000);
        expect(mom.deltaAmount, -25000);
        expect(mom.deltaPercentage, closeTo(-10.0, 0.001));
        expect(mom.isSpendingLower, isTrue);

        // Bocor halus strictly < 25.000 (15.000 + 24.999 = 39.999, 2 transaksi)
        expect(mom.microLeakCount, 2);
        expect(mom.microLeakTotal, 39999);

        // Seri kumulatif memiliki panjang 12 dan monotonically non-decreasing
        expect(mom.cumulativeSeries.length, 12);
        expect(mom.cumulativeSeries.first.day, 1);
        expect(mom.cumulativeSeries.first.currentMonthCumulative, 15000);
        expect(mom.cumulativeSeries.first.previousMonthCumulative, 100000);
        expect(mom.cumulativeSeries.last.day, 12);
        expect(mom.cumulativeSeries.last.currentMonthCumulative, 225000);
        expect(mom.cumulativeSeries.last.previousMonthCumulative, 250000);
      },
    );

    test('pergantian tahun: Januari membandingkan terhadap Desember tahun lalu', () {
      final ref = DateTime.utc(2027, 1, 10);
      final txs = [
        _tx(amount: 300000, dateUtc: DateTime.utc(2027, 1, 8)),
        _tx(amount: 200000, dateUtc: DateTime.utc(2026, 12, 5)),
        // Desember setelah tgl 10 diabaikan
        _tx(amount: 800000, dateUtc: DateTime.utc(2026, 12, 20)),
      ];

      final mom = FinanceMetricsCalculator.calculateMomComparison(
        referenceDate: ref,
        transactions: txs,
      );

      expect(mom.currentYearMonth, '2027-01');
      expect(mom.previousYearMonth, '2026-12');
      expect(mom.previousMonthCutoffDay, 10);
      expect(mom.currentMonthSpendToDayX, 300000);
      expect(mom.previousMonthSpendToDayX, 200000);
      expect(mom.deltaPercentage, closeTo(50.0, 0.001));
      expect(mom.isSpendingLower, isFalse);
    });

    test('tanggal 31 Maret dibatasi min(31, hariFebruari) untuk kabisat & non-kabisat', () {
      final nonLeap = FinanceMetricsCalculator.calculateMomComparison(
        referenceDate: DateTime.utc(2026, 3, 31),
        transactions: [
          _tx(amount: 100000, dateUtc: DateTime.utc(2026, 2, 28)),
        ],
      );
      expect(nonLeap.referenceDay, 31);
      expect(nonLeap.previousMonthCutoffDay, 28);
      expect(nonLeap.previousMonthSpendToDayX, 100000);

      final leap = FinanceMetricsCalculator.calculateMomComparison(
        referenceDate: DateTime.utc(2028, 3, 31),
        transactions: [
          _tx(amount: 120000, dateUtc: DateTime.utc(2028, 2, 29)),
        ],
      );
      expect(leap.referenceDay, 31);
      expect(leap.previousMonthCutoffDay, 29);
      expect(leap.previousMonthSpendToDayX, 120000);
      expect(leap.deltaPercentage, closeTo(-100.0, 0.001));
    });

    test('kasus batas deltaPercentage saat bulan lalu 0', () {
      final bothZero = FinanceMetricsCalculator.calculateMomComparison(
        referenceDate: DateTime.utc(2026, 12, 5),
        transactions: const [],
      );
      expect(bothZero.deltaPercentage, 0.0);

      final onlyCurrent = FinanceMetricsCalculator.calculateMomComparison(
        referenceDate: DateTime.utc(2026, 12, 5),
        transactions: [
          _tx(amount: 50000, dateUtc: DateTime.utc(2026, 12, 2)),
        ],
      );
      expect(onlyCurrent.deltaPercentage, isNull);
    });
  });

  group('BackupService — JSON & CSV Export/Import (sqflite_common_ffi)', () {
    Future<({DatabaseHelper source, DatabaseHelper target, Directory tempDir})>
    createIsolatedDatabases() async {
      final tempDir = await Directory.systemTemp.createTemp('sakita_backup_');
      final source = DatabaseHelper.custom(
        factory: databaseFactoryFfi,
        path: p.join(tempDir.path, 'source.db'),
      );
      final target = DatabaseHelper.custom(
        factory: databaseFactoryFfi,
        path: p.join(tempDir.path, 'target.db'),
      );
      addTearDown(() async {
        await source.close();
        await target.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });
      return (source: source, target: target, tempDir: tempDir);
    }

    Future<void> seedSampleDatabase(DatabaseHelper db) async {
      const now = '2026-12-12T08:00:00.000Z';
      final bcaId = await db.insertWallet(
        const Wallet(
          name: 'BCA Tahapan',
          type: 'bank',
          balance: 5000000,
          packageNameHint: 'com.bca',
          createdAt: now,
          updatedAt: now,
        ),
      );
      final gopayId = await db.insertWallet(
        const Wallet(
          name: 'GoPay',
          type: 'ewallet',
          balance: 250000,
          packageNameHint: 'com.gojek.app',
          createdAt: now,
          updatedAt: now,
        ),
      );

      final categories = await db.getCategories();
      final foodCat = categories.firstWhere(
        (c) => c.name == 'Makanan & Minuman',
      );
      final salaryCat = categories.firstWhere(
        (c) => c.name == 'Gaji & Pendapatan',
      );

      await db.upsertMonthlyBudget(
        const MonthlyBudget(
          yearMonth: '2026-12',
          totalLimit: 3500000,
          fixedExpenses: 1200000,
          createdAt: now,
        ),
      );

      await db.enqueueOfflineItem(
        const OfflineQueueItem(
          source: 'notification',
          rawText: 'Bayar QRIS Rp18.500 di Warung Mbak Yanti',
          packageName: 'id.dana',
          status: 'pending',
          retryCount: 2,
          createdAt: now,
        ),
      );

      // 1. Income
      await db.insertTransactionWithBalance(
        TransactionItem(
          walletId: bcaId,
          categoryId: salaryCat.id,
          type: 'income',
          amount: 2000000,
          merchantName: 'PT Sakita Nusantara',
          note: 'Bonus akhir tahun, divisi "Mobile"',
          source: 'manual',
          needsReview: false,
          transactionDate: '2026-12-01T09:00:00.000Z',
          createdAt: now,
        ),
      );
      // 2. Expense dengan koma, tanda kutip ganda, dan newline di note
      await db.insertTransactionWithBalance(
        TransactionItem(
          walletId: gopayId,
          categoryId: foodCat.id,
          type: 'expense',
          amount: 48000,
          merchantName: 'Kopi Kenangan, Cabang "Sudirman"',
          note: 'Kopi susu gula aren, roti\nPesan: "less sugar, extra shot"',
          source: 'notification',
          needsReview: true,
          transactionDate: '2026-12-05T13:30:00.000Z',
          rawPayload: 'Pembayaran Rp48.000 berhasil ke Kopi Kenangan',
          createdAt: now,
        ),
      );
      // 3. Self-transfer antar dompet
      await db.insertTransactionWithBalance(
        TransactionItem(
          walletId: bcaId,
          targetWalletId: gopayId,
          type: 'transfer',
          amount: 100000,
          merchantName: 'Top Up GoPay',
          note: 'Isi saldo e-wallet',
          source: 'manual',
          needsReview: false,
          transactionDate: '2026-12-07T10:15:00.000Z',
          createdAt: now,
        ),
      );
    }

    test('export JSON lalu import ke DB kosong memulihkan 100% data identik', () async {
      final dbs = await createIsolatedDatabases();
      await seedSampleDatabase(dbs.source);

      final sourceBackup = BackupService(dbs.source);
      final jsonString = await sourceBackup.exportToJsonString();

      final decoded = jsonDecode(jsonString) as Map<String, dynamic>;
      expect(decoded['format'], BackupService.backupFormatId);
      expect(decoded['backup_version'], BackupService.backupFormatVersion);
      expect(decoded['record_counts']['wallets'], 2);
      expect(decoded['record_counts']['transactions'], 3);
      expect(decoded['record_counts']['offline_queue'], 1);
      expect(decoded['record_counts']['monthly_budgets'], 1);

      final targetBackup = BackupService(dbs.target);
      await targetBackup.importFromJsonString(jsonString);

      final srcWallets = await dbs.source.getWallets();
      final dstWallets = await dbs.target.getWallets();
      expect(dstWallets.length, srcWallets.length);
      for (var i = 0; i < srcWallets.length; i++) {
        expect(dstWallets[i].toMap(), srcWallets[i].toMap());
      }

      final srcCategories = await dbs.source.getCategories();
      final dstCategories = await dbs.target.getCategories();
      expect(dstCategories.length, srcCategories.length);
      for (var i = 0; i < srcCategories.length; i++) {
        expect(dstCategories[i].toMap(), srcCategories[i].toMap());
      }

      final srcBudgets = await dbs.source.getAllMonthlyBudgets();
      final dstBudgets = await dbs.target.getAllMonthlyBudgets();
      expect(dstBudgets.length, srcBudgets.length);
      expect(dstBudgets.first.toMap(), srcBudgets.first.toMap());

      final srcQueue = await dbs.source.getOfflineQueueItems();
      final dstQueue = await dbs.target.getOfflineQueueItems();
      expect(dstQueue.length, srcQueue.length);
      expect(dstQueue.first.toMap(), srcQueue.first.toMap());

      final srcTxs = await dbs.source.getTransactions();
      final dstTxs = await dbs.target.getTransactions();
      expect(dstTxs.length, srcTxs.length);
      for (var i = 0; i < srcTxs.length; i++) {
        expect(dstTxs[i].toMap(), srcTxs[i].toMap());
      }
    });

    test('export CSV lalu import ke DB bersih memulihkan transaksi ber-koma, kutip, saldo & anti-duplikat', () async {
      final dbs = await createIsolatedDatabases();
      await seedSampleDatabase(dbs.source);

      final sourceBackup = BackupService(dbs.source);
      final csvString = await sourceBackup.exportTransactionsToCsvString();

      // Pastikan karakter spesial ter-escape dengan benar menurut RFC 4180.
      final parsedRows = BackupService.parseCsv(csvString);
      expect(parsedRows.length, 4); // 1 header + 3 transaksi

      final targetBackup = BackupService(dbs.target);
      final importedCount = await targetBackup.importTransactionsFromCsvString(
        csvString,
      );
      expect(importedCount, 3);

      // Verifikasi seluruh dompet & saldo identik.
      final srcWallets = await dbs.source.getWallets();
      final dstWallets = await dbs.target.getWallets();
      expect(dstWallets.length, srcWallets.length);
      for (final srcWallet in srcWallets) {
        final match = dstWallets.firstWhere((w) => w.name == srcWallet.name);
        expect(match.type, srcWallet.type);
        expect(match.balance, srcWallet.balance);
        expect(match.packageNameHint, srcWallet.packageNameHint);
      }

      // Verifikasi seluruh transaksi & note yang memuat koma, tanda kutip, newline.
      final dstTxs = await dbs.target.getTransactions();
      expect(dstTxs.length, 3);
      final coffeeTx = dstTxs.firstWhere((t) => t.amount == 48000);
      expect(coffeeTx.merchantName, 'Kopi Kenangan, Cabang "Sudirman"');
      expect(
        coffeeTx.note,
        'Kopi susu gula aren, roti\nPesan: "less sugar, extra shot"',
      );
      expect(coffeeTx.needsReview, isTrue);
      expect(coffeeTx.source, 'notification');
      expect(
        coffeeTx.rawPayload,
        'Pembayaran Rp48.000 berhasil ke Kopi Kenangan',
      );

      final transferTx = dstTxs.firstWhere((t) => t.type == 'transfer');
      expect(transferTx.amount, 100000);
      expect(transferTx.targetWalletId, isNotNull);

      // Import CSV yang sama kedua kalinya harus mendeteksi duplikat (0 baris baru).
      final secondImportCount = await targetBackup
          .importTransactionsFromCsvString(csvString);
      expect(secondImportCount, 0);
      expect((await dbs.target.getTransactions()).length, 3);
    });

    test('validasi error untuk JSON dan CSV korup', () async {
      final dbs = await createIsolatedDatabases();
      final backup = BackupService(dbs.source);

      await expectLater(
        backup.importFromJsonString('{"format": "asing", "data": {}}'),
        throwsFormatException,
      );
      await expectLater(
        backup.importFromJsonString('bukan-json'),
        throwsFormatException,
      );
      await expectLater(
        backup.importTransactionsFromCsvString('id,note\n1,"tidak ditutup'),
        throwsFormatException,
      );
      await expectLater(
        backup.importTransactionsFromCsvString('merchant_name,note\nWarung,Tes'),
        throwsFormatException,
      );
    });
  });

  group('SettingsScreen Widget Tests', () {
    testWidgets(
      'merender 3 tab pengaturan (Umum, AI Parser, Notifikasi), menyimpan/menghapus API Key, dan mengubah whitelist',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final secureStorage = SecureStorageService.inMemory();
        final stubDb = _StubSettingsDatabaseHelper();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              databaseHelperProvider.overrideWithValue(stubDb),
              secureStorageServiceProvider.overrideWithValue(secureStorage),
              analyticsClockProvider.overrideWithValue(
                () => DateTime.utc(2026, 12, 12),
              ),
            ],
            child: const MaterialApp(home: SettingsScreen()),
          ),
        );
        await tester.pumpAndSettle();

        final tabBar = find.byKey(const Key('settings_tab_bar'));
        expect(tabBar, findsOneWidget);
        expect(
          find.descendant(of: tabBar, matching: find.text('Umum')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tabBar, matching: find.text('AI Parser')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: tabBar, matching: find.text('Notifikasi')),
          findsOneWidget,
        );

        // Tab default: Umum — Anggaran, Baterai OEM, Backup & Restore, Footer
        expect(find.text('Anggaran Bulanan'), findsOneWidget);

        final umumScrollable = find
            .descendant(
              of: find.byKey(const ValueKey<String>('settings_tab_umum')),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Backup & Restore Mandiri'),
          250,
          scrollable: umumScrollable,
        );
        await tester.pumpAndSettle();
        expect(find.text('Optimasi Baterai OEM'), findsOneWidget);
        expect(find.text('Export JSON'), findsOneWidget);
        expect(find.text('Export CSV'), findsOneWidget);
        expect(find.text('Import Backup (JSON / CSV)'), findsOneWidget);

        // Pindah ke Tab AI Parser (3 kartu: Kunci API, Model & Auto-Fallback, Uji Koneksi)
        await tester.tap(
          find.descendant(of: tabBar, matching: find.text('AI Parser')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Gemini API Key (BYOK)'), findsOneWidget);
        expect(find.text('Gemini'), findsOneWidget);
        expect(find.text('Custom Proxy'), findsOneWidget);
        expect(find.text('Belum diatur'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);

        // Simpan Gemini API Key
        await tester.enterText(find.byType(TextField), 'AIzaTestKey12345');
        await tester.tap(find.text('Simpan API Key'));
        await tester.pumpAndSettle();

        expect(await secureStorage.getGeminiApiKey(), 'AIzaTestKey12345');
        expect(find.text('Aktif'), findsOneWidget);

        // Hapus Gemini API Key
        await tester.tap(find.text('Hapus'));
        await tester.pumpAndSettle();

        expect(await secureStorage.getGeminiApiKey(), isNull);
        expect(find.text('Belum diatur'), findsOneWidget);

        // Scroll di Tab AI Parser untuk memverifikasi Model & Auto-Fallback + Uji Koneksi
        final aiScrollable = find
            .descendant(
              of: find.byKey(
                const ValueKey<String>('settings_tab_ai_parser'),
              ),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Auto-Fallback Model'),
          200,
          scrollable: aiScrollable,
        );
        expect(find.text('Auto-Fallback Model'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.text('Uji Koneksi AI'),
          200,
          scrollable: aiScrollable,
        );
        expect(find.text('Uji Koneksi AI'), findsOneWidget);
        expect(find.text('Tes'), findsOneWidget);

        // Pindah ke Tab Notifikasi
        await tester.tap(
          find.descendant(of: tabBar, matching: find.text('Notifikasi')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Otomatisasi Notifikasi'), findsOneWidget);

        // Buka ExpansionTile Whitelist Aplikasi lalu toggle salah satu aplikasi (DANA)
        final notifScrollable = find
            .descendant(
              of: find.byKey(
                const ValueKey<String>('settings_tab_notifikasi'),
              ),
              matching: find.byType(Scrollable),
            )
            .first;
        final whitelistTile = find.byKey(const Key('whitelist_expansion_tile'));
        await tester.scrollUntilVisible(
          whitelistTile,
          200,
          scrollable: notifScrollable,
        );
        await tester.ensureVisible(whitelistTile);
        await tester.pumpAndSettle();
        await tester.tap(whitelistTile);
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('whitelist_search_field')),
          findsOneWidget,
        );

        await tester.scrollUntilVisible(
          find.text('DANA'),
          200,
          scrollable: notifScrollable,
        );
        await tester.ensureVisible(find.text('DANA'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('DANA'));
        await tester.pumpAndSettle();

        final prefs = await SharedPreferences.getInstance();
        final savedWhitelist = prefs.getStringList(
          AppConstants.whitelistedPackagesPrefKey,
        );
        expect(savedWhitelist, isNotNull);
        expect(savedWhitelist, isNot(contains('id.dana')));
        expect(savedWhitelist, contains('com.gojek.app'));
      },
    );
  });
}
