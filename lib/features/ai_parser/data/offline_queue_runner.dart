import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';

import '../../../core/database/database_helper.dart';
import '../../../core/models/offline_queue_item.dart';
import '../../../core/models/transaction_item.dart';
import '../../notifications/domain/privacy_gate.dart';
import '../../notifications/domain/self_transfer_detector.dart';
import '../domain/parsed_transaction_draft.dart';
import 'ai_parsing_service.dart';

/// Coordinates real-time ingestion of raw financial text (from notifications or
/// natural text input), persists failed/offline items into SQLite
/// `offline_queue`, and automatically retries queued items when connectivity
/// is restored via `connectivity_plus`.
class OfflineQueueRunner {
  static const int maxRetryCount = 5;

  final DatabaseHelper db;
  final AiParsingService aiParsingService;
  final SelfTransferDetector selfTransferDetector;
  final Connectivity? connectivity;
  final Future<bool> Function()? isOnlineCheck;
  final VoidCallback? onDatabaseChanged;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySubscription;
  bool _isProcessingQueue = false;

  OfflineQueueRunner({
    required this.db,
    required this.aiParsingService,
    required this.selfTransferDetector,
    this.connectivity,
    this.isOnlineCheck,
    this.onDatabaseChanged,
  });

  static bool hasActiveConnection(List<ConnectivityResult> results) {
    return results.any((result) => result != ConnectivityResult.none);
  }

  /// Checks whether the device currently has an active network interface.
  Future<bool> isOnline() async {
    final check = isOnlineCheck;
    if (check != null) {
      return check();
    }
    try {
      final results = await (connectivity ?? Connectivity())
          .checkConnectivity();
      return hasActiveConnection(results);
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  /// Starts listening to `connectivity_plus` changes and triggers
  /// [processPendingQueue] whenever internet connectivity returns.
  void startConnectivityListener() {
    if (_connectivitySubscription != null) return;
    try {
      final activeConnectivity = connectivity ?? Connectivity();
      _connectivitySubscription = activeConnectivity.onConnectivityChanged
          .listen((results) {
            if (hasActiveConnection(results)) {
              unawaited(processPendingQueue());
            }
          }, onError: (_) {});
    } on MissingPluginException {
      // Ignored in non-platform unit test environments.
    }
  }

  Future<void> dispose() async {
    await _connectivitySubscription?.cancel();
    _connectivitySubscription = null;
  }

  /// Ingests raw text from `'notification'` or `'natural_text'`.
  ///
  /// 1. Runs [PrivacyGate] immediately; blocked payloads are discarded (`null`).
  /// 2. If offline or if [AiParsingService] fails with a retryable error
  ///    (network error, timeout, HTTP 429/503), stores payload in
  ///    `offline_queue` with `status = 'pending'` and returns `null`.
  /// 3. If parsed as a valid financial transaction, saves to SQLite with
  ///    atomic wallet balance adjustment and runs [SelfTransferDetector].
  Future<int?> ingestRawInput({
    required String rawText,
    required String source,
    String? packageName,
    String? transactionDateIso,
  }) async {
    if (PrivacyGate.shouldBlock(rawText)) {
      return null;
    }
    final sanitized = PrivacyGate.sanitizeOrDrop(rawText);
    if (sanitized == null) {
      return null;
    }

    final online = await isOnline();
    if (!online) {
      await enqueueForLater(
        rawText: sanitized,
        source: source,
        packageName: packageName,
      );
      return null;
    }

    try {
      final draft = await aiParsingService.parseText(
        sanitized,
        packageNameHint: packageName,
      );
      if (!draft.isFinancialTransaction) {
        return null;
      }
      return await saveParsedDraft(
        draft: draft,
        rawText: sanitized,
        source: source,
        packageName: packageName,
        transactionDateIso: transactionDateIso,
      );
    } on AiParsingException catch (e) {
      if (e.isRetryableOffline) {
        await enqueueForLater(
          rawText: sanitized,
          source: source,
          packageName: packageName,
        );
        return null;
      }
      rethrow;
    }
  }

  /// Explicitly inserts a sanitized raw text payload into `offline_queue`.
  Future<int?> enqueueForLater({
    required String rawText,
    required String source,
    String? packageName,
    String? imagePath,
  }) async {
    final sanitized = PrivacyGate.sanitizeOrDrop(rawText);
    if (sanitized == null) return null;

    final queueSource = source == 'notification'
        ? 'notification'
        : 'natural_text';
    final now = DateTime.now().toUtc().toIso8601String();
    final id = await db.enqueueOfflineItem(
      OfflineQueueItem(
        source: queueSource,
        rawText: sanitized,
        imagePath: imagePath,
        packageName: packageName,
        status: 'pending',
        retryCount: 0,
        createdAt: now,
      ),
    );
    onDatabaseChanged?.call();
    return id;
  }

  /// Persists a parsed [ParsedTransactionDraft] into `transactions` with
  /// wallet/category resolution, balance update, and self-transfer detection.
  Future<int> saveParsedDraft({
    required ParsedTransactionDraft draft,
    required String rawText,
    required String source,
    String? packageName,
    String? transactionDateIso,
    int? overrideWalletId,
    int? overrideCategoryId,
    bool? overrideNeedsReview,
  }) async {
    final wallet = overrideWalletId != null
        ? await db.getWalletById(overrideWalletId)
        : null;
    final resolvedWallet =
        wallet ??
        await db.findWalletByHintOrPackage(
          walletHint: draft.walletHint,
          packageName: packageName,
        ) ??
        await db.ensureDefaultCashWallet();

    int? resolvedCategoryId = overrideCategoryId;
    if (resolvedCategoryId == null && draft.type != 'transfer') {
      final categoryType = draft.type == 'income' ? 'income' : 'expense';
      final category = await db.findCategoryByHint(
        draft.categoryHint,
        type: categoryType,
      );
      resolvedCategoryId = category?.id;
    }

    final normalizedSource =
        (source == 'notification' ||
            source == 'natural_text' ||
            source == 'manual')
        ? source
        : 'natural_text';

    final now = DateTime.now().toUtc().toIso8601String();
    final tx = TransactionItem(
      walletId: resolvedWallet.id!,
      categoryId: draft.type == 'transfer' ? null : resolvedCategoryId,
      type: draft.type,
      amount: draft.amount,
      merchantName: draft.merchant,
      note: draft.note,
      source: normalizedSource,
      needsReview:
          overrideNeedsReview ?? (draft.needsReview || draft.amount <= 0),
      transactionDate: transactionDateIso ?? now,
      rawPayload: rawText,
      createdAt: now,
    );

    final txId = await db.insertTransactionWithBalance(tx);
    final mergedTransferId = await selfTransferDetector
        .checkAndMergeForTransaction(txId);
    onDatabaseChanged?.call();
    return mergedTransferId ?? txId;
  }

  /// Processes all `pending` items and retryable `failed` items
  /// (`retryCount < 5`) from `offline_queue`.
  ///
  /// Returns the number of queued items successfully converted into
  /// transactions (or resolved as non-financial and cleared).
  Future<int> processPendingQueue() async {
    if (_isProcessingQueue) return 0;
    if (!await isOnline()) return 0;

    _isProcessingQueue = true;
    var processedCount = 0;

    try {
      final pending = await db.getOfflineQueueItems(status: 'pending');
      final failedRetryable = (await db.getOfflineQueueItems(
        status: 'failed',
      )).where((item) => item.retryCount < maxRetryCount).toList();

      final items = <OfflineQueueItem>[...pending, ...failedRetryable]
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

      for (final item in items) {
        final itemId = item.id;
        if (itemId == null) continue;

        final sanitized = PrivacyGate.sanitizeOrDrop(item.rawText);
        if (sanitized == null) {
          await db.deleteOfflineQueueItem(itemId);
          onDatabaseChanged?.call();
          continue;
        }

        await db.updateOfflineQueueStatus(itemId, status: 'processing');

        try {
          final draft = await aiParsingService.parseText(
            sanitized,
            packageNameHint: item.packageName,
          );
          if (draft.isFinancialTransaction) {
            await saveParsedDraft(
              draft: draft,
              rawText: sanitized,
              source: item.source,
              packageName: item.packageName,
              transactionDateIso: item.createdAt,
            );
          }
          await db.deleteOfflineQueueItem(itemId);
          onDatabaseChanged?.call();
          processedCount++;
        } on AiParsingException catch (e) {
          final nextRetry = item.retryCount + 1;
          final nextStatus =
              (!e.isRetryableOffline || nextRetry >= maxRetryCount)
              ? 'failed'
              : 'pending';
          await db.updateOfflineQueueStatus(
            itemId,
            status: nextStatus,
            retryCount: nextRetry,
          );
          onDatabaseChanged?.call();
        } catch (_) {
          final nextRetry = item.retryCount + 1;
          final nextStatus = nextRetry >= maxRetryCount ? 'failed' : 'pending';
          await db.updateOfflineQueueStatus(
            itemId,
            status: nextStatus,
            retryCount: nextRetry,
          );
          onDatabaseChanged?.call();
        }
      }
    } finally {
      _isProcessingQueue = false;
    }

    return processedCount;
  }
}
