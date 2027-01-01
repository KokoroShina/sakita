import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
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
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(
        AppConstants.whitelistedPackagesPrefKey,
      );
      final savedVersion =
          prefs.getInt(AppConstants.whitelistVersionPrefKey) ?? 1;

      List<String> packages;
      if (saved == null) {
        packages = AppConstants.defaultWhitelistedPackages;
      } else {
        final normalized = saved
            .map(AppConstants.normalizePackageName)
            .where((pkg) => pkg.isNotEmpty)
            .toSet();
        if (savedVersion < AppConstants.currentWhitelistVersion) {
          normalized.addAll(AppConstants.defaultWhitelistedPackages);
        }
        packages = _orderedPackages(normalized);
      }

      if (saved == null || savedVersion < AppConstants.currentWhitelistVersion) {
        await prefs.setStringList(
          AppConstants.whitelistedPackagesPrefKey,
          packages,
        );
        await prefs.setInt(
          AppConstants.whitelistVersionPrefKey,
          AppConstants.currentWhitelistVersion,
        );
      }

      unawaited(_syncToNative(packages));
      return packages;
    } catch (e) {
      debugPrint('WhitelistedPackagesNotifier build error: $e');
      return AppConstants.defaultWhitelistedPackages;
    }
  }

  Future<void> _syncToNative(List<String> packages) async {
    const channel = MethodChannel(AppConstants.notificationMethodChannel);
    try {
      await channel.invokeMethod<void>('setWhitelistedPackages', {
        'packages': packages,
      });
    } on MissingPluginException {
      // Ignored on non-Android platforms / tests.
    } on PlatformException {
      // Ignored if native side is unavailable.
    }
  }

  List<String> _orderedPackages(Set<String> source) {
    final known = [
      for (final app in AppConstants.supportedFinancialApps)
        if (source.contains(app.packageName)) app.packageName,
    ];
    final knownSet = known.toSet();
    final custom =
        source.where((pkg) => !knownSet.contains(pkg)).toList()..sort();
    return [...known, ...custom];
  }

  Future<void> togglePackage(String packageName, bool enabled) async {
    final normalized = AppConstants.normalizePackageName(packageName);
    final current = Set<String>.from(switch (state) {
      AsyncData(:final value) => value,
      _ => AppConstants.defaultWhitelistedPackages,
    });
    if (enabled) {
      current.add(normalized);
    } else {
      current.remove(normalized);
    }
    await setPackages(current.toList());
  }

  Future<void> addCustomPackage(String packageName) async {
    final normalized = AppConstants.normalizePackageName(packageName);
    if (normalized.isEmpty) return;
    final current = Set<String>.from(switch (state) {
      AsyncData(:final value) => value,
      _ => AppConstants.defaultWhitelistedPackages,
    });
    current.add(normalized);
    await setPackages(current.toList());
  }

  Future<void> setPackages(List<String> packages) async {
    final normalized = packages
        .map(AppConstants.normalizePackageName)
        .where((pkg) => pkg.isNotEmpty)
        .toSet();
    final ordered = _orderedPackages(normalized);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(AppConstants.whitelistedPackagesPrefKey, ordered);
    await prefs.setInt(
      AppConstants.whitelistVersionPrefKey,
      AppConstants.currentWhitelistVersion,
    );
    state = AsyncData(ordered);
    unawaited(_syncToNative(ordered));
  }

  Future<void> resetToDefaults() async {
    final current = Set<String>.from(switch (state) {
      AsyncData(:final value) => value,
      _ => const <String>[],
    });
    final supportedSet = AppConstants.defaultWhitelistedPackages.toSet();
    final custom = current.where((pkg) => !supportedSet.contains(pkg));
    await setPackages([...AppConstants.defaultWhitelistedPackages, ...custom]);
  }
}

final whitelistedPackagesProvider =
    AsyncNotifierProvider<WhitelistedPackagesNotifier, List<String>>(
      WhitelistedPackagesNotifier.new,
    );
