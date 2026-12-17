import '../../../core/database/database_helper.dart';
import '../../../core/models/transaction_item.dart';

class TransactionRepository {
  final DatabaseHelper _db;

  const TransactionRepository(this._db);

  Future<List<TransactionItem>> getTransactions({
    int? walletId,
    bool? needsReview,
    String? type,
    int? limit,
  }) {
    return _db.getTransactions(
      walletId: walletId,
      needsReview: needsReview,
      type: type,
      limit: limit,
    );
  }

  Future<int> addTransaction(TransactionItem item) {
    return _db.insertTransactionWithBalance(item);
  }

  Future<void> updateTransaction(TransactionItem item) {
    return _db.updateTransactionWithBalance(item);
  }

  Future<void> deleteTransaction(int id) {
    return _db.deleteTransactionWithBalance(id);
  }

  /// Marks a transaction as reviewed (`needsReview = false`), optionally
  /// overriding category, wallet, merchant and note. Wallet balances are
  /// reconciled atomically by the database layer.
  Future<void> markReviewed(
    TransactionItem item, {
    int? categoryId,
    int? walletId,
    String? merchantName,
    String? note,
  }) {
    return _db.updateTransactionWithBalance(
      item.copyWith(
        needsReview: false,
        categoryId: categoryId,
        walletId: walletId,
        merchantName: merchantName,
        note: note,
      ),
    );
  }
}
