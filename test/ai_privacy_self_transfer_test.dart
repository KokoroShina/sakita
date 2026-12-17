import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakita/core/constants/app_constants.dart';
import 'package:sakita/core/database/database_helper.dart';
import 'package:sakita/core/models/transaction_item.dart';
import 'package:sakita/core/models/wallet.dart';
import 'package:sakita/core/security/secure_storage_service.dart';
import 'package:sakita/features/ai_parser/data/ai_parsing_service.dart';
import 'package:sakita/features/ai_parser/data/offline_queue_runner.dart';
import 'package:sakita/features/notifications/domain/privacy_gate.dart';
import 'package:sakita/features/notifications/domain/self_transfer_detector.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('PrivacyGate', () {
    test('blocks 100% of OTP, security, and promo variations', () {
      const blockedSamples = <String>[
        '',
        '    ',
        'Kode OTP Anda adalah 482910. Jangan berikan ke siapapun.',
        'Masukkan otp: 991234 untuk login DANA',
        'KODE VERIFIKASI GoPay Anda 551122',
        'Berikut kode   verifikasi\nuntuk akun SeaBank Anda: 778899',
        'Jangan bagikan kode RAHASIA ini kepada siapa pun',
        'Masukkan PIN m-BCA Anda untuk konfirmasi',
        'Jangan sebarkan PIN-mu ke orang lain',
        'Reset Password akun myBCA berhasil diminta',
        'PROMO gajian! Makan hemat pakai QRIS',
        'Dapatkan Diskon 50% di merchant pilihan hari ini',
        'Nikmati CASHBACK HINGGA 90% bayar pakai ShopeePay',
        'Cashback   hingga Rp50.000 khusus transaksi pertama',
        'Klaim Voucher belanja Rp25.000 sebelum hangus!',
        'Ikuti undian BERHADIAH smartphone setiap minggu',
      ];

      for (final sample in blockedSamples) {
        expect(
          PrivacyGate.shouldBlock(sample),
          isTrue,
          reason: 'Expected PrivacyGate to block: "$sample"',
        );
        expect(
          PrivacyGate.sanitizeOrDrop(sample),
          isNull,
          reason: 'Expected sanitizeOrDrop to return null for: "$sample"',
        );
      }
    });

    test('allows valid financial transaction notifications', () {
      const validSamples = <String>[
        'Pembayaran QRIS Rp25.000 di Warung Kopi Kenangan berhasil',
        'Transaksi Debit BCA sebesar Rp100.000 ke GoPay sukses',
        'Kamu menerima transfer Rp500.000 dari Budi Santoso di SeaBank',
        'Pembayaran GoPay Rp 18.500 di Indomaret berhasil',
        'Pindah saldo Rp200.000 dari Bank Jago ke blu berhasil',
        'nasi padang 24rb tunai',
      ];

      for (final sample in validSamples) {
        expect(
          PrivacyGate.shouldBlock(sample),
          isFalse,
          reason: 'Expected PrivacyGate to allow: "$sample"',
        );
        expect(
          PrivacyGate.sanitizeOrDrop(sample),
          isNotNull,
          reason: 'Expected sanitizeOrDrop to preserve: "$sample"',
        );
      }
    });

    test('normalizes excessive whitespace on allowed strings', () {
      final sanitized = PrivacyGate.sanitizeOrDrop(
        '  Pembayaran   QRIS\nRp25.000\tdi Warung Kopi  ',
      );
      expect(sanitized, 'Pembayaran QRIS Rp25.000 di Warung Kopi');
    });
  });

  group('AiParsingService', () {
    late AiParsingService service;
    late SecureStorageService storage;

    setUp(() {
      storage = SecureStorageService.inMemory({
        AppConstants.geminiApiKeyStorageKey: 'test-gemini-key',
      });
      service = AiParsingService(secureStorage: storage);
    });

    test('parseIndonesianSlangAmount parses Indonesian slang & suffixes', () {
      expect(AiParsingService.parseIndonesianSlangAmount('24rb'), 24000);
      expect(AiParsingService.parseIndonesianSlangAmount('1.5jt'), 1500000);
      expect(AiParsingService.parseIndonesianSlangAmount('1,5jt'), 1500000);
      expect(AiParsingService.parseIndonesianSlangAmount('goceng'), 5000);
      expect(AiParsingService.parseIndonesianSlangAmount('ceban'), 10000);
      expect(AiParsingService.parseIndonesianSlangAmount('pego'), 150000);
      expect(AiParsingService.parseIndonesianSlangAmount('seceng'), 1000);
      expect(AiParsingService.parseIndonesianSlangAmount('50k'), 50000);
      expect(
        AiParsingService.parseIndonesianSlangAmount('nasi padang 24rb tunai'),
        24000,
      );
      expect(
        AiParsingService.parseIndonesianSlangAmount('kopi susu goceng gopay'),
        5000,
      );
      expect(AiParsingService.parseIndonesianSlangAmount('Rp125.000'), 125000);
      expect(AiParsingService.parseIndonesianSlangAmount('tanpa angka'), isNull);
    });

    test('parseStrictJson parses pure JSON accurately', () {
      const rawJson = '''
{
  "is_financial_transaction": true,
  "type": "expense",
  "amount": 25000,
  "wallet_hint": "GoPay",
  "category_hint": "Makanan & Minuman",
  "merchant": "Warung Kopi",
  "note": "Beli kopi",
  "needs_review": false
}
''';

      final draft = service.parseStrictJson(rawJson);
      expect(draft.isFinancialTransaction, isTrue);
      expect(draft.type, 'expense');
      expect(draft.amount, 25000);
      expect(draft.walletHint, 'GoPay');
      expect(draft.categoryHint, 'Makanan & Minuman');
      expect(draft.merchant, 'Warung Kopi');
      expect(draft.note, 'Beli kopi');
      expect(draft.needsReview, isFalse);
    });

    test('parseStrictJson strips markdown code fences and handles string amounts', () {
      const fencedJson = '''
```json
{
  "is_financial_transaction": true,
  "type": "expense",
  "amount": "24rb",
  "wallet_hint": "Tunai",
  "category_hint": "Makanan & Minuman",
  "merchant": "RM Sederhana",
  "note": "nasi padang",
  "needs_review": false
}
```''';

      final draft = service.parseStrictJson(fencedJson);
      expect(draft.isFinancialTransaction, isTrue);
      expect(draft.type, 'expense');
      expect(draft.amount, 24000);
      expect(draft.walletHint, 'Tunai');
      expect(draft.merchant, 'RM Sederhana');
    });

    test('parseStrictJson throws AiParsingException on invalid JSON/schema', () {
      expect(
        () => service.parseStrictJson('bukan json sama sekali'),
        throwsA(isA<AiParsingException>()),
      );
      expect(
        () => service.parseStrictJson('{"amount": 10000}'),
        throwsA(isA<AiParsingException>()),
      );
    });

    test('parseText blocks OTP/promo via PrivacyGate without touching HTTP client', () async {
      var httpCallCount = 0;
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            httpCallCount++;
            handler.reject(
              DioException.connectionError(
                requestOptions: options,
                reason: 'HTTP client should never be invoked for blocked text',
              ),
            );
          },
        ),
      );

      final guardedService = AiParsingService(
        dio: dio,
        secureStorage: SecureStorageService.inMemory(),
      );

      final draft = await guardedService.parseText(
        'Kode OTP rahasia BCA Anda adalah 123456',
      );
      expect(draft.isFinancialTransaction, isFalse);
      expect(httpCallCount, 0);
    });

    test('parseText throws non-retryable exception when API key is missing', () async {
      final emptyKeyService = AiParsingService(
        secureStorage: SecureStorageService.inMemory(),
      );

      await expectLater(
        () => emptyKeyService.parseText('nasi padang 24rb tunai'),
        throwsA(
          isA<AiParsingException>().having(
            (e) => e.isRetryableOffline,
            'isRetryableOffline',
            isFalse,
          ),
        ),
      );
    });
  });

  group('SelfTransferDetector', () {
    late DatabaseHelper db;
    late SelfTransferDetector detector;
    late int bcaId;
    late int gopayId;
    late int seabankId;

    setUp(() async {
      db = DatabaseHelper.custom(factory: databaseFactoryFfi);
      detector = SelfTransferDetector(db);
      final now = DateTime.utc(2026, 12, 12, 10, 0, 0).toIso8601String();

      bcaId = await db.insertWallet(
        Wallet(
          name: 'BCA Tahapan',
          type: 'bank',
          balance: 1000000,
          packageNameHint: 'com.bca',
          createdAt: now,
          updatedAt: now,
        ),
      );
      gopayId = await db.insertWallet(
        Wallet(
          name: 'GoPay',
          type: 'ewallet',
          balance: 50000,
          packageNameHint: 'com.gojek.app',
          createdAt: now,
          updatedAt: now,
        ),
      );
      seabankId = await db.insertWallet(
        Wallet(
          name: 'SeaBank',
          type: 'bank',
          balance: 50000,
          packageNameHint: 'com.seabank.id',
          createdAt: now,
          updatedAt: now,
        ),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'merges Rp100.000 BCA expense + Rp100.000 GoPay income within 45s into transfer with accurate balances',
      () async {
        final t1 = DateTime.utc(2026, 12, 12, 10, 0, 0);
        final t2 = t1.add(const Duration(seconds: 45));

        await db.insertTransactionWithBalance(
          TransactionItem(
            walletId: bcaId,
            type: 'expense',
            amount: 100000,
            merchantName: 'Topup GoPay',
            source: 'notification',
            transactionDate: t1.toIso8601String(),
            rawPayload: 'Debit BCA Rp100.000 ke GoPay',
            createdAt: t1.toIso8601String(),
          ),
        );

        final incomeId = await db.insertTransactionWithBalance(
          TransactionItem(
            walletId: gopayId,
            type: 'income',
            amount: 100000,
            merchantName: 'Topup dari BCA',
            source: 'notification',
            transactionDate: t2.toIso8601String(),
            rawPayload: 'Saldo GoPay bertambah Rp100.000',
            createdAt: t2.toIso8601String(),
          ),
        );

        final mergedId = await detector.checkAndMergeForTransaction(incomeId);
        expect(mergedId, isNotNull);

        final allTx = await db.getTransactions();
        expect(allTx.length, 1);
        expect(allTx.first.id, mergedId);
        expect(allTx.first.type, 'transfer');
        expect(allTx.first.walletId, bcaId);
        expect(allTx.first.targetWalletId, gopayId);
        expect(allTx.first.amount, 100000);

        final bca = await db.getWalletById(bcaId);
        final gopay = await db.getWalletById(gopayId);
        expect(bca?.balance, 900000);
        expect(gopay?.balance, 150000);
      },
    );

    test(
      'merges Rp102.500 BCA expense + Rp100.000 SeaBank income within 180s with Rp2.500 admin fee',
      () async {
        final t1 = DateTime.utc(2026, 12, 12, 11, 0, 0);
        final t2 = t1.add(const Duration(seconds: 180));

        await db.insertTransactionWithBalance(
          TransactionItem(
            walletId: bcaId,
            type: 'expense',
            amount: 102500,
            merchantName: 'Transfer BI-FAST',
            source: 'notification',
            transactionDate: t1.toIso8601String(),
            rawPayload: 'Transfer BCA Rp102.500 (termasuk biaya admin)',
            createdAt: t1.toIso8601String(),
          ),
        );

        final incomeId = await db.insertTransactionWithBalance(
          TransactionItem(
            walletId: seabankId,
            type: 'income',
            amount: 100000,
            merchantName: 'Transfer Masuk',
            source: 'notification',
            transactionDate: t2.toIso8601String(),
            rawPayload: 'SeaBank menerima Rp100.000',
            createdAt: t2.toIso8601String(),
          ),
        );

        final mergedId = await detector.checkAndMergeForTransaction(incomeId);
        expect(mergedId, isNotNull);

        final allTx = await db.getTransactions();
        expect(allTx.length, 2);

        final transferTx = allTx.firstWhere((t) => t.type == 'transfer');
        final feeTx = allTx.firstWhere((t) => t.type == 'expense');

        expect(transferTx.id, mergedId);
        expect(transferTx.walletId, bcaId);
        expect(transferTx.targetWalletId, seabankId);
        expect(transferTx.amount, 100000);

        expect(feeTx.walletId, bcaId);
        expect(feeTx.amount, 2500);
        expect(feeTx.merchantName, 'Biaya Admin Transfer');

        final bca = await db.getWalletById(bcaId);
        final seabank = await db.getWalletById(seabankId);
        expect(bca?.balance, 897500);
        expect(seabank?.balance, 150000);
      },
    );

    test('does NOT merge when time gap exceeds 300 seconds (400s)', () async {
      final t1 = DateTime.utc(2026, 12, 12, 12, 0, 0);
      final t2 = t1.add(const Duration(seconds: 400));

      await db.insertTransactionWithBalance(
        TransactionItem(
          walletId: bcaId,
          type: 'expense',
          amount: 100000,
          source: 'notification',
          transactionDate: t1.toIso8601String(),
          createdAt: t1.toIso8601String(),
        ),
      );

      final incomeId = await db.insertTransactionWithBalance(
        TransactionItem(
          walletId: gopayId,
          type: 'income',
          amount: 100000,
          source: 'notification',
          transactionDate: t2.toIso8601String(),
          createdAt: t2.toIso8601String(),
        ),
      );

      final mergedId = await detector.checkAndMergeForTransaction(incomeId);
      expect(mergedId, isNull);

      final allTx = await db.getTransactions();
      expect(allTx.length, 2);
      expect(allTx.where((t) => t.type == 'transfer'), isEmpty);
    });

    test('does NOT merge when amount difference exceeds Rp2.500 (Rp10.000)', () async {
      final t1 = DateTime.utc(2026, 12, 12, 13, 0, 0);
      final t2 = t1.add(const Duration(seconds: 60));

      await db.insertTransactionWithBalance(
        TransactionItem(
          walletId: bcaId,
          type: 'expense',
          amount: 110000,
          source: 'notification',
          transactionDate: t1.toIso8601String(),
          createdAt: t1.toIso8601String(),
        ),
      );

      final incomeId = await db.insertTransactionWithBalance(
        TransactionItem(
          walletId: gopayId,
          type: 'income',
          amount: 100000,
          source: 'notification',
          transactionDate: t2.toIso8601String(),
          createdAt: t2.toIso8601String(),
        ),
      );

      final mergedId = await detector.checkAndMergeForTransaction(incomeId);
      expect(mergedId, isNull);

      final allTx = await db.getTransactions();
      expect(allTx.length, 2);
      expect(allTx.where((t) => t.type == 'transfer'), isEmpty);
    });
  });

  group('OfflineQueueRunner', () {
    late DatabaseHelper db;
    late int gopayId;

    setUp(() async {
      db = DatabaseHelper.custom(factory: databaseFactoryFfi);
      final now = DateTime.utc(2026, 12, 12, 14, 0, 0).toIso8601String();
      gopayId = await db.insertWallet(
        Wallet(
          name: 'GoPay',
          type: 'ewallet',
          balance: 200000,
          packageNameHint: 'com.gojek.app',
          createdAt: now,
          updatedAt: now,
        ),
      );
    });

    tearDown(() async {
      await db.close();
    });

    test(
      'enqueues retryable HTTP failures into offline_queue and processes them on recovery',
      () async {
        var shouldFailNetwork = true;
        final dio = Dio();
        dio.interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              if (shouldFailNetwork) {
                handler.reject(
                  DioException.connectionError(
                    requestOptions: options,
                    reason: 'Simulated airplane mode',
                  ),
                );
                return;
              }
              handler.resolve(
                Response<dynamic>(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'candidates': [
                      {
                        'content': {
                          'parts': [
                            {
                              'text': jsonEncode({
                                'is_financial_transaction': true,
                                'type': 'expense',
                                'amount': 25000,
                                'wallet_hint': 'GoPay',
                                'category_hint': 'Makanan & Minuman',
                                'merchant': 'Warung Kopi',
                                'note': 'Beli kopi QRIS',
                                'needs_review': false,
                              }),
                            },
                          ],
                        },
                      },
                    ],
                  },
                ),
              );
            },
          ),
        );

        final storage = SecureStorageService.inMemory({
          AppConstants.geminiApiKeyStorageKey: 'test-gemini-key',
        });
        final aiService = AiParsingService(dio: dio, secureStorage: storage);
        final detector = SelfTransferDetector(db);
        var dbChangeCount = 0;

        final runner = OfflineQueueRunner(
          db: db,
          aiParsingService: aiService,
          selfTransferDetector: detector,
          isOnlineCheck: () async => true,
          onDatabaseChanged: () => dbChangeCount++,
        );

        // Phase 1: Network fails with retryable DioException -> goes to offline_queue
        final initialTxId = await runner.ingestRawInput(
          rawText: 'Pembayaran QRIS GoPay Rp25.000 di Warung Kopi berhasil',
          source: 'notification',
          packageName: 'com.gojek.app',
        );
        expect(initialTxId, isNull);

        final queuedBefore = await db.getOfflineQueueItems();
        expect(queuedBefore.length, 1);
        expect(queuedBefore.first.status, 'pending');
        expect(queuedBefore.first.packageName, 'com.gojek.app');
        expect(await db.getTransactions(), isEmpty);

        // Phase 2: Network recovers -> processPendingQueue parses, inserts tx, clears queue
        shouldFailNetwork = false;
        final processed = await runner.processPendingQueue();
        expect(processed, 1);

        final queuedAfter = await db.getOfflineQueueItems();
        expect(queuedAfter, isEmpty);

        final txs = await db.getTransactions();
        expect(txs.length, 1);
        expect(txs.first.walletId, gopayId);
        expect(txs.first.type, 'expense');
        expect(txs.first.amount, 25000);
        expect(txs.first.merchantName, 'Warung Kopi');
        expect(txs.first.source, 'notification');

        final updatedGopay = await db.getWalletById(gopayId);
        expect(updatedGopay?.balance, 175000);
        expect(dbChangeCount, greaterThan(0));
      },
    );

    test(
      'never enqueues OTP/promo strings into offline_queue even when offline',
      () async {
        final storage = SecureStorageService.inMemory({
          AppConstants.geminiApiKeyStorageKey: 'test-gemini-key',
        });
        final runner = OfflineQueueRunner(
          db: db,
          aiParsingService: AiParsingService(secureStorage: storage),
          selfTransferDetector: SelfTransferDetector(db),
          isOnlineCheck: () async => false,
        );

        final res = await runner.ingestRawInput(
          rawText: 'Kode verifikasi OTP DANA Anda: 901234',
          source: 'notification',
          packageName: 'id.dana',
        );

        expect(res, isNull);
        expect(await db.getOfflineQueueItems(), isEmpty);
        expect(await db.getTransactions(), isEmpty);
      },
    );
  });
}
