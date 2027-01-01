import 'package:flutter_test/flutter_test.dart';
import 'package:sakita/core/database/database_helper.dart';
import 'package:sakita/core/models/transaction_item.dart';
import 'package:sakita/features/transactions/data/transaction_repository.dart';
import 'package:sakita/features/wallets/data/wallet_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

TransactionItem _tx({
  required int walletId,
  int? targetWalletId,
  int? categoryId,
  required String type,
  required int amount,
  String? merchantName,
  String source = 'manual',
  bool needsReview = false,
  String? rawPayload,
}) {
  final now = DateTime.now().toUtc().toIso8601String();
  return TransactionItem(
    walletId: walletId,
    targetWalletId: targetWalletId,
    categoryId: categoryId,
    type: type,
    amount: amount,
    merchantName: merchantName,
    source: source,
    needsReview: needsReview,
    transactionDate: now,
    rawPayload: rawPayload,
    createdAt: now,
  );
}

void main() {
  sqfliteFfiInit();

  late DatabaseHelper db;
  late WalletRepository walletRepo;
  late TransactionRepository txRepo;

  setUp(() {
    db = DatabaseHelper.custom(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    walletRepo = WalletRepository(db);
    txRepo = TransactionRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  Future<int> balanceOf(int walletId) async {
    return (await walletRepo.getWalletById(walletId))!.balance;
  }

  group('WalletRepository', () {
    test('CRUD dompet dan kalkulasi total saldo', () async {
      expect(await walletRepo.getAllWallets(), isEmpty);
      expect(await walletRepo.getTotalBalance(), 0);

      final bcaId = await walletRepo.createWallet(
        name: 'BCA Tahapan',
        type: 'bank',
        initialBalance: 1000000,
        packageNameHint: 'com.bca',
      );
      final cashId = await walletRepo.createWallet(
        name: 'Dompet Tunai',
        type: 'cash',
        initialBalance: 250000,
      );

      final all = await walletRepo.getAllWallets();
      expect(all.length, 2);
      expect(await walletRepo.getTotalBalance(), 1250000);

      final bca = (await walletRepo.getWalletById(bcaId))!;
      expect(bca.name, 'BCA Tahapan');
      expect(bca.type, 'bank');
      expect(bca.packageNameHint, 'com.bca');

      await walletRepo.updateWallet(
        bca.copyWith(
          name: 'BCA Utama',
          balance: 900000,
          clearPackageNameHint: true,
        ),
      );
      final updated = (await walletRepo.getWalletById(bcaId))!;
      expect(updated.name, 'BCA Utama');
      expect(updated.balance, 900000);
      expect(updated.packageNameHint, isNull);
      expect(await walletRepo.getTotalBalance(), 1150000);

      await walletRepo.deleteWallet(cashId);
      expect(await walletRepo.getWalletById(cashId), isNull);
      expect((await walletRepo.getAllWallets()).length, 1);
      expect(await walletRepo.getTotalBalance(), 900000);
    });
  });

  group('TransactionRepository', () {
    test('expense, income, transfer, edit & delete menjaga saldo akurat', () async {
      final a = await walletRepo.createWallet(
        name: 'A',
        type: 'bank',
        initialBalance: 100000,
      );
      final b = await walletRepo.createWallet(
        name: 'B',
        type: 'ewallet',
        initialBalance: 50000,
      );

      final expenseId = await txRepo.addTransaction(
        _tx(walletId: a, type: 'expense', amount: 30000, merchantName: 'Warung'),
      );
      expect(await balanceOf(a), 70000);

      final incomeId = await txRepo.addTransaction(
        _tx(walletId: a, type: 'income', amount: 20000),
      );
      expect(await balanceOf(a), 90000);

      final transferId = await txRepo.addTransaction(
        _tx(walletId: a, targetWalletId: b, type: 'transfer', amount: 10000),
      );
      expect(await balanceOf(a), 80000);
      expect(await balanceOf(b), 60000);
      expect(await walletRepo.getTotalBalance(), 140000);

      // Filters
      expect((await txRepo.getTransactions()).length, 3);
      expect((await txRepo.getTransactions(type: 'expense')).length, 1);
      expect((await txRepo.getTransactions(walletId: b)).length, 1);
      expect((await txRepo.getTransactions(limit: 2)).length, 2);

      // Edit nominal expense 30000 -> 10000
      var expense = (await txRepo.getTransactions(
        type: 'expense',
      )).firstWhere((t) => t.id == expenseId);
      await txRepo.updateTransaction(expense.copyWith(amount: 10000));
      expect(await balanceOf(a), 100000);
      expect(await balanceOf(b), 60000);

      // Edit dompet expense A -> B
      expense = (await txRepo.getTransactions(
        type: 'expense',
      )).firstWhere((t) => t.id == expenseId);
      await txRepo.updateTransaction(expense.copyWith(walletId: b));
      expect(await balanceOf(a), 110000);
      expect(await balanceOf(b), 50000);

      // Delete transfer
      await txRepo.deleteTransaction(transferId);
      expect(await balanceOf(a), 120000);
      expect(await balanceOf(b), 40000);

      // Delete income
      await txRepo.deleteTransaction(incomeId);
      expect(await balanceOf(a), 100000);

      // Delete expense
      await txRepo.deleteTransaction(expenseId);
      expect(await balanceOf(b), 50000);

      expect(await txRepo.getTransactions(), isEmpty);
      expect(await walletRepo.getTotalBalance(), 150000);
    });

    test('markReviewed mengubah needsReview dan menyesuaikan saldo', () async {
      final a = await walletRepo.createWallet(
        name: 'A',
        type: 'bank',
        initialBalance: 100000,
      );
      final b = await walletRepo.createWallet(
        name: 'B',
        type: 'ewallet',
        initialBalance: 100000,
      );

      await txRepo.addTransaction(
        _tx(
          walletId: a,
          type: 'expense',
          amount: 25000,
          source: 'notification',
          needsReview: true,
          rawPayload: 'Pembayaran Rp25.000 ke Kopi',
        ),
      );
      await txRepo.addTransaction(
        _tx(
          walletId: a,
          type: 'expense',
          amount: 5000,
          source: 'notification',
          needsReview: true,
        ),
      );
      expect(await balanceOf(a), 70000);

      var pending = await txRepo.getTransactions(needsReview: true);
      expect(pending.length, 2);

      // Konfirmasi 1 ketuk: saldo tidak berubah.
      final first = pending.firstWhere((t) => t.amount == 25000);
      await txRepo.markReviewed(first);
      expect(await balanceOf(a), 70000);
      pending = await txRepo.getTransactions(needsReview: true);
      expect(pending.length, 1);
      final confirmed = (await txRepo.getTransactions(
        needsReview: false,
      )).single;
      expect(confirmed.needsReview, isFalse);
      expect(confirmed.rawPayload, 'Pembayaran Rp25.000 ke Kopi');

      // Validasi dengan koreksi dompet & merchant: saldo berpindah dompet.
      await txRepo.markReviewed(
        pending.single,
        walletId: b,
        merchantName: 'Warung Baru',
        note: 'dikoreksi',
      );
      expect(await balanceOf(a), 75000);
      expect(await balanceOf(b), 95000);
      expect(await txRepo.getTransactions(needsReview: true), isEmpty);

      final corrected = (await txRepo.getTransactions(
        walletId: b,
      )).single;
      expect(corrected.merchantName, 'Warung Baru');
      expect(corrected.note, 'dikoreksi');
      expect(corrected.needsReview, isFalse);
    });
  });
}
