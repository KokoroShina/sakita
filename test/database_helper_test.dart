import 'package:flutter_test/flutter_test.dart';
import 'package:sakita/core/database/database_helper.dart';
import 'package:sakita/core/models/monthly_budget.dart';
import 'package:sakita/core/models/offline_queue_item.dart';
import 'package:sakita/core/models/transaction_item.dart';
import 'package:sakita/core/models/wallet.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late DatabaseHelper db;

  setUp(() async {
    db = DatabaseHelper.custom(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('seeds 9 default categories across expense and income', () async {
    final all = await db.getCategories();
    expect(all.length, 9);

    final expenses = await db.getCategories(type: 'expense');
    final incomes = await db.getCategories(type: 'income');
    expect(expenses.length, 6);
    expect(incomes.length, 3);
    expect(expenses.first.name, 'Makanan & Minuman');
  });

  test('atomic balance updates on insert, update, delete, and transfer', () async {
    final now = DateTime.utc(2026, 12, 12).toIso8601String();
    final bcaId = await db.insertWallet(
      Wallet(
        name: 'BCA Tahapan',
        type: 'bank',
        balance: 1000000,
        packageNameHint: 'com.bca',
        createdAt: now,
        updatedAt: now,
      ),
    );
    final gopayId = await db.insertWallet(
      Wallet(
        name: 'GoPay',
        type: 'ewallet',
        balance: 100000,
        packageNameHint: 'com.gojek.app',
        createdAt: now,
        updatedAt: now,
      ),
    );

    final foodCat = await db.findCategoryByHint('Makanan');
    final txId = await db.insertTransactionWithBalance(
      TransactionItem(
        walletId: gopayId,
        categoryId: foodCat?.id,
        type: 'expense',
        amount: 25000,
        merchantName: 'Warung Kopi',
        note: 'Kopi susu',
        source: 'natural_text',
        transactionDate: now,
        createdAt: now,
      ),
    );

    expect((await db.getWalletById(gopayId))!.balance, 75000);
    expect(await db.getTotalBalance(), 1075000);

    // Update expense amount from 25.000 -> 40.000
    final saved = (await db.getTransactionById(txId))!;
    await db.updateTransactionWithBalance(saved.copyWith(amount: 40000));
    expect((await db.getWalletById(gopayId))!.balance, 60000);

    // Transfer 200.000 from BCA -> GoPay
    final transferId = await db.insertTransactionWithBalance(
      TransactionItem(
        walletId: bcaId,
        targetWalletId: gopayId,
        type: 'transfer',
        amount: 200000,
        merchantName: 'Topup GoPay',
        source: 'manual',
        transactionDate: now,
        createdAt: now,
      ),
    );
    expect((await db.getWalletById(bcaId))!.balance, 800000);
    expect((await db.getWalletById(gopayId))!.balance, 260000);

    // Delete transfer -> restores both balances
    await db.deleteTransactionWithBalance(transferId);
    expect((await db.getWalletById(bcaId))!.balance, 1000000);
    expect((await db.getWalletById(gopayId))!.balance, 60000);
  });

  test('offline_queue, monthly_budgets, and full database export/import', () async {
    final now = DateTime.utc(2026, 12, 12).toIso8601String();
    final qId = await db.enqueueOfflineItem(
      OfflineQueueItem(
        source: 'notification',
        rawText: 'Pembayaran QRIS Rp15.000 berhasil',
        packageName: 'id.dana',
        createdAt: now,
      ),
    );
    expect((await db.getOfflineQueueItems(status: 'pending')).length, 1);

    await db.updateOfflineQueueStatus(qId, status: 'processing', retryCount: 1);
    expect((await db.getOfflineQueueItems(status: 'processing')).first.retryCount, 1);

    await db.upsertMonthlyBudget(
      MonthlyBudget(
        yearMonth: '2026-12',
        totalLimit: 3000000,
        fixedExpenses: 1000000,
        createdAt: now,
      ),
    );
    final budget = await db.getMonthlyBudget('2026-12');
    expect(budget?.totalLimit, 3000000);
    expect(budget?.fixedExpenses, 1000000);

    final snapshot = await db.exportFullDatabase();
    final db2 = DatabaseHelper.custom(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    await db2.importFullDatabase(snapshot);
    expect((await db2.getMonthlyBudget('2026-12'))?.totalLimit, 3000000);
    expect((await db2.getOfflineQueueItems()).length, 1);
    await db2.close();
  });
}
