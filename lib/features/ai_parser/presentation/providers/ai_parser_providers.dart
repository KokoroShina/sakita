import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/llm_config.dart';
import '../../../../core/models/offline_queue_item.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../data/ai_parsing_service.dart';
import '../../data/offline_queue_runner.dart';

class LlmConfigNotifier extends AsyncNotifier<LlmConfig> {
  @override
  Future<LlmConfig> build() async {
    return LlmConfig.loadFromPrefs();
  }

  Future<void> updateConfig(LlmConfig next) async {
    await LlmConfig.saveToPrefs(next);
    state = AsyncData(next);
  }
}

final llmConfigProvider = AsyncNotifierProvider<LlmConfigNotifier, LlmConfig>(
  LlmConfigNotifier.new,
);

final aiParsingServiceProvider = Provider<AiParsingService>((ref) {
  final secureStorage = ref.watch(secureStorageServiceProvider);
  return AiParsingService(
    secureStorage: secureStorage,
    configReader: () =>
        ref.read(llmConfigProvider).asData?.value ?? const LlmConfig(),
    onConfigUpdated: (updated) async {
      await ref.read(llmConfigProvider.notifier).updateConfig(updated);
    },
  );
});

final offlineQueueRunnerProvider = Provider<OfflineQueueRunner>((ref) {
  final db = ref.watch(databaseHelperProvider);
  final aiParsingService = ref.watch(aiParsingServiceProvider);
  final selfTransferDetector = ref.watch(selfTransferDetectorProvider);

  final runner = OfflineQueueRunner(
    db: db,
    aiParsingService: aiParsingService,
    selfTransferDetector: selfTransferDetector,
    onDatabaseChanged: () => ref.read(dbRevisionProvider.notifier).bump(),
  );
  runner.startConnectivityListener();
  ref.onDispose(runner.dispose);
  return runner;
});

final pendingOfflineQueueProvider = FutureProvider<List<OfflineQueueItem>>((
  ref,
) async {
  ref.watch(dbRevisionProvider);
  final db = ref.watch(databaseHelperProvider);
  return db.getOfflineQueueItems();
});
