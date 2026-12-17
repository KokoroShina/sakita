import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../ai_parser/presentation/providers/ai_parser_providers.dart';
import '../../data/notification_bridge_service.dart';
import '../../domain/self_transfer_detector.dart';

final selfTransferDetectorProvider = Provider<SelfTransferDetector>((ref) {
  final db = ref.watch(databaseHelperProvider);
  return SelfTransferDetector(
    db,
    onDatabaseChanged: () => ref.read(dbRevisionProvider.notifier).bump(),
  );
});

final notificationBridgeServiceProvider = Provider<NotificationBridgeService>((
  ref,
) {
  final offlineQueueRunner = ref.watch(offlineQueueRunnerProvider);
  final service = NotificationBridgeService(
    offlineQueueRunner: offlineQueueRunner,
  );
  ref.onDispose(service.dispose);
  return service;
});

class WhitelistedPackagesNotifier extends AsyncNotifier<List<String>> {
  @override
  Future<List<String>> build() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(AppConstants.whitelistedPackagesPrefKey);
    final packages = saved ?? AppConstants.defaultWhitelistedPackages;
    await ref
        .read(notificationBridgeServiceProvider)
        .syncWhitelistedPackages(packages);
    return packages;
  }

  Future<void> togglePackage(String packageName, bool enabled) async {
    final current = List<String>.from(switch (state) {
      AsyncData(:final value) => value,
      _ => AppConstants.defaultWhitelistedPackages,
    });
    if (enabled) {
      if (!current.contains(packageName)) {
        current.add(packageName);
      }
    } else {
      current.remove(packageName);
    }
    await setPackages(current);
  }

  Future<void> setPackages(List<String> packages) async {
    final unique = packages.toSet().toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(AppConstants.whitelistedPackagesPrefKey, unique);
    await ref
        .read(notificationBridgeServiceProvider)
        .syncWhitelistedPackages(unique);
    state = AsyncData(unique);
  }

  Future<void> resetToDefaults() async {
    await setPackages(AppConstants.defaultWhitelistedPackages);
  }
}

final whitelistedPackagesProvider =
    AsyncNotifierProvider<WhitelistedPackagesNotifier, List<String>>(
      WhitelistedPackagesNotifier.new,
    );
