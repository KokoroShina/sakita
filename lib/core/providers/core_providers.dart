import 'package:flutter_riverpod/flutter_riverpod.dart';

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

final categoriesProvider = FutureProvider<List<CategoryModel>>((ref) async {
  ref.watch(dbRevisionProvider);
  final db = ref.watch(databaseHelperProvider);
  return db.getCategories();
});
