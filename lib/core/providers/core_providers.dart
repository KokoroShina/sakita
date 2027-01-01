import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_constants.dart';
import '../database/database_helper.dart';
import '../models/category_model.dart';
import '../security/secure_storage_service.dart';

final databaseHelperProvider = Provider<DatabaseHelper>((ref) {
  return DatabaseHelper.instance;
});

final secureStorageServiceProvider = Provider<SecureStorageService>((ref) {
  return const SecureStorageService();
});

/// Global revision counter incremented whenever any table (`wallets`,
/// `transactions`, `offline_queue`, `monthly_budgets`, `categories`) mutates,
/// so all dependent Riverpod 3.x providers auto-refresh seamlessly.
class DatabaseRevisionNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void bump() {
    state = state + 1;
  }
}

final dbRevisionProvider = NotifierProvider<DatabaseRevisionNotifier, int>(
  DatabaseRevisionNotifier.new,
);

/// Mengontrol privasi tampilan saldo lintas tab (Beranda & Dompet).
///
/// - `true` = saldo **terlihat** (default).
/// - `false` = saldo **disembunyikan** (tampilkan [maskedBalanceText], mis. `Rp••••••`).
///
/// Tersimpan di `SharedPreferences` melalui [AppConstants.hideBalancePrefKey].
class BalanceVisibilityNotifier extends Notifier<bool> {
  static const String maskedBalanceText = 'Rp••••••';

  bool _hasLocalOverride = false;

  @override
  bool build() {
    _hasLocalOverride = false;
    var disposed = false;
    ref.onDispose(() => disposed = true);
    _loadPersisted(() => disposed);
    return true;
  }

  Future<void> _loadPersisted(bool Function() isDisposed) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (isDisposed() || _hasLocalOverride) return;
      final isHidden = prefs.getBool(AppConstants.hideBalancePrefKey) ?? false;
      state = !isHidden;
    } catch (_) {
      // Aman untuk unit test tanpa SharedPreferences platform channel.
    }
  }

  Future<void> toggle() => setVisible(!state);

  Future<void> setVisible(bool visible) async {
    _hasLocalOverride = true;
    state = visible;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppConstants.hideBalancePrefKey, !visible);
    } catch (_) {
      // Abaikan kegagalan I/O preferensi di lingkungan test terisolasi.
    }
  }
}

/// Provider global visibilitas saldo (`true` = terlihat, `false` = tersembunyi).
final balanceVisibilityProvider =
    NotifierProvider<BalanceVisibilityNotifier, bool>(
      BalanceVisibilityNotifier.new,
    );

final categoriesProvider = FutureProvider<List<CategoryModel>>((ref) async {
  ref.watch(dbRevisionProvider);
  final db = ref.watch(databaseHelperProvider);
  return db.getCategories();
});
