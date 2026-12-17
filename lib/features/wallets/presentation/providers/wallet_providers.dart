import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../data/wallet_repository.dart';

final walletRepositoryProvider = Provider<WalletRepository>((ref) {
  return WalletRepository(ref.watch(databaseHelperProvider));
});

final walletsListProvider = FutureProvider<List<Wallet>>((ref) async {
  ref.watch(dbRevisionProvider);
  return ref.watch(walletRepositoryProvider).getAllWallets();
});

final totalBalanceProvider = FutureProvider<int>((ref) async {
  ref.watch(dbRevisionProvider);
  return ref.watch(walletRepositoryProvider).getTotalBalance();
});
