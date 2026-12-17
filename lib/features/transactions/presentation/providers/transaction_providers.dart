import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/transaction_item.dart';
import '../../../../core/providers/core_providers.dart';
import '../../data/transaction_repository.dart';

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(ref.watch(databaseHelperProvider));
});

final transactionsListProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  return ref.watch(transactionRepositoryProvider).getTransactions();
});

final recentTransactionsProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  return ref.watch(transactionRepositoryProvider).getTransactions(limit: 10);
});

final needsReviewTransactionsProvider = FutureProvider<List<TransactionItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  return ref
      .watch(transactionRepositoryProvider)
      .getTransactions(needsReview: true);
});
