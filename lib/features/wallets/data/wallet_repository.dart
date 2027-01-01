import '../../../core/database/database_helper.dart';
import '../../../core/models/wallet.dart';

class WalletRepository {
  final DatabaseHelper _db;

  const WalletRepository(this._db);

  Future<List<Wallet>> getAllWallets() => _db.getWallets();

  Future<Wallet?> getWalletById(int id) => _db.getWalletById(id);

  Future<int> getTotalBalance() => _db.getTotalBalance();

  Future<int> createWallet({
    required String name,
    required String type,
    required int initialBalance,
    String? packageNameHint,
  }) {
    final now = DateTime.now().toUtc().toIso8601String();
    return _db.insertWallet(
      Wallet(
        name: name.trim(),
        type: type,
        balance: initialBalance,
        packageNameHint: packageNameHint,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  Future<void> updateWallet(Wallet wallet) async {
    final updated = wallet.copyWith(
      updatedAt: DateTime.now().toUtc().toIso8601String(),
    );
    await _db.updateWallet(updated);
  }

  Future<void> deleteWallet(int id) async {
    await _db.deleteWallet(id);
  }
}
