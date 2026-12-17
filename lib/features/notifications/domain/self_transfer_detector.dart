import 'package:flutter/foundation.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/database_helper.dart';
import '../../../core/models/transaction_item.dart';

/// Rule engine that detects internal balance movements ("Pindah Kantong" /
/// Self-Transfer) between two distinct user wallets and merges the paired
/// expense + income rows into a single `transfer` transaction.
class SelfTransferDetector {
  final DatabaseHelper _db;
  final VoidCallback? onDatabaseChanged;

  const SelfTransferDetector(this._db, {this.onDatabaseChanged});

  /// Checks whether [newTransactionId] has a matching opposite-side transaction
  /// in another wallet within [AppConstants.selfTransferMaxWindowSeconds] (300s)
  /// and with a fee difference between Rp0 and
  /// [AppConstants.selfTransferMaxFeeDiff] (Rp2.500).
  ///
  /// Returns the newly created merged `'transfer'` transaction ID if merged,
  /// or `null` if no valid pair was found.
  Future<int?> checkAndMergeForTransaction(int newTransactionId) async {
    final tx = await _db.getTransactionById(newTransactionId);
    if (tx == null) return null;
    if (tx.type != 'expense' && tx.type != 'income') return null;
    if (tx.amount <= 0) return null;

    final txDate = DateTime.tryParse(tx.transactionDate)?.toUtc();
    if (txDate == null) return null;

    final oppositeType = tx.type == 'expense' ? 'income' : 'expense';
    final candidates = await _db.getTransactions(type: oppositeType);

    TransactionItem? bestExpense;
    TransactionItem? bestIncome;
    int? bestFeeDiff;
    int? bestSecondsDiff;

    for (final candidate in candidates) {
      if (candidate.id == null || candidate.id == tx.id) continue;
      if (candidate.walletId == tx.walletId) continue;
      if (candidate.amount <= 0) continue;

      final candidateDate = DateTime.tryParse(
        candidate.transactionDate,
      )?.toUtc();
      if (candidateDate == null) continue;

      final secondsDiff = candidateDate.difference(txDate).inSeconds.abs();
      if (secondsDiff > AppConstants.selfTransferMaxWindowSeconds) continue;

      final expenseTx = tx.type == 'expense' ? tx : candidate;
      final incomeTx = tx.type == 'income' ? tx : candidate;

      final feeDiff = expenseTx.amount - incomeTx.amount;
      if (feeDiff < 0 || feeDiff > AppConstants.selfTransferMaxFeeDiff) {
        continue;
      }

      final isBetter =
          bestFeeDiff == null ||
          feeDiff < bestFeeDiff ||
          (feeDiff == bestFeeDiff && secondsDiff < (bestSecondsDiff ?? 999999));

      if (isBetter) {
        bestExpense = expenseTx;
        bestIncome = incomeTx;
        bestFeeDiff = feeDiff;
        bestSecondsDiff = secondsDiff;
      }
    }

    if (bestExpense == null || bestIncome == null) {
      return null;
    }

    final mergedTransferId = await _db.mergePairIntoSelfTransfer(
      expenseTx: bestExpense,
      incomeTx: bestIncome,
    );
    onDatabaseChanged?.call();
    return mergedTransferId;
  }
}
