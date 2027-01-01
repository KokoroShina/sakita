import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_constants.dart';
import '../../ai_parser/data/ai_parsing_service.dart';
import '../../ai_parser/data/offline_queue_runner.dart';
import '../domain/privacy_gate.dart';

class NotificationDiagnosticEntry {
  final int timestampMs;
  final String packageName;
  final String status;
  final String preview;

  const NotificationDiagnosticEntry({
    required this.timestampMs,
    required this.packageName,
    required this.status,
    required this.preview,
  });

  factory NotificationDiagnosticEntry.fromMap(Map<dynamic, dynamic> map) {
    return NotificationDiagnosticEntry(
      timestampMs: (map['timestamp'] as num?)?.toInt() ?? 0,
      packageName: map['packageName']?.toString() ?? '',
      status: map['status']?.toString() ?? '',
      preview: map['preview']?.toString() ?? '',
    );
  }
}

/// Platform bridge connecting Android's native `SakitaNotificationListenerService`
/// (`MethodChannel` + `EventChannel`) with Flutter's [OfflineQueueRunner].
class NotificationBridgeService {
  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;
  final OfflineQueueRunner offlineQueueRunner;

  StreamSubscription<dynamic>? _eventSubscription;
  final List<NotificationDiagnosticEntry> _dartPipelineLogs = [];

  NotificationBridgeService({
    required this.offlineQueueRunner,
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel(AppConstants.notificationMethodChannel),
       _eventChannel =
           eventChannel ??
           const EventChannel(AppConstants.notificationEventChannel);

  bool get isListening => _eventSubscription != null;

  List<NotificationDiagnosticEntry> get dartPipelineLogs =>
      List.unmodifiable(_dartPipelineLogs);

  void _recordDartLog({
    required String packageName,
    required String status,
    String preview = '',
  }) {
    _dartPipelineLogs.insert(
      0,
      NotificationDiagnosticEntry(
        timestampMs: DateTime.now().millisecondsSinceEpoch,
        packageName: packageName,
        status: status,
        preview: preview.length > 90 ? preview.substring(0, 90) : preview,
      ),
    );
    if (_dartPipelineLogs.length > 20) {
      _dartPipelineLogs.removeRange(20, _dartPipelineLogs.length);
    }
  }

  /// Checks whether the user has granted Android Notification Listener access.
  Future<bool> isNotificationAccessGranted() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'isNotificationAccessGranted',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Checks whether Android OS has actively bound `SakitaNotificationListenerService`.
  Future<bool> isListenerConnected() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'isListenerConnected',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Asks Android (API 24+) to rebind the `NotificationListenerService`.
  Future<bool> requestNotificationRebind() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'requestNotificationRebind',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Flushes any notifications buffered natively while the app was closed.
  Future<int> flushPendingNotifications() async {
    try {
      final result = await _methodChannel.invokeMethod<int>(
        'flushPendingNotifications',
      );
      return result ?? 0;
    } on MissingPluginException {
      return 0;
    } on PlatformException {
      return 0;
    }
  }

  /// Fetches recent native diagnostic logs (newest first).
  Future<List<NotificationDiagnosticEntry>> getNotificationDiagnostics() async {
    try {
      final raw = await _methodChannel.invokeListMethod<dynamic>(
        'getNotificationDiagnostics',
      );
      if (raw == null) return const [];
      return raw
          .whereType<Map<dynamic, dynamic>>()
          .map(NotificationDiagnosticEntry.fromMap)
          .toList();
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Clears both native and Dart-side diagnostic logs.
  Future<void> clearNotificationDiagnostics() async {
    _dartPipelineLogs.clear();
    try {
      await _methodChannel.invokeMethod<void>('clearNotificationDiagnostics');
    } on MissingPluginException {
      // Ignored on non-Android platforms.
    } on PlatformException {
      // Ignored.
    }
  }

  /// Opens the Android system Notification Listener Settings screen.
  Future<void> openNotificationAccessSettings() async {
    try {
      await _methodChannel.invokeMethod<void>('openNotificationAccessSettings');
    } on MissingPluginException {
      // Ignored on non-Android platforms.
    } on PlatformException {
      // Ignored if system activity is unavailable.
    }
  }

  /// Checks whether Sakita is whitelisted from Android Doze / Battery Optimization.
  Future<bool> isIgnoringBatteryOptimizations() async {
    try {
      final result = await _methodChannel.invokeMethod<bool>(
        'isIgnoringBatteryOptimizations',
      );
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Launches the `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` intent.
  Future<void> requestIgnoreBatteryOptimizations() async {
    try {
      await _methodChannel.invokeMethod<void>(
        'requestIgnoreBatteryOptimizations',
      );
    } on MissingPluginException {
      // Ignored on non-Android platforms.
    } on PlatformException {
      // Ignored if system activity is unavailable.
    }
  }

  /// Returns device `manufacturer`, `brand`, and `model` for OEM battery tips.
  Future<Map<String, String>> getDeviceManufacturer() async {
    try {
      final result = await _methodChannel.invokeMapMethod<String, dynamic>(
        'getDeviceManufacturer',
      );
      if (result == null) return const {};
      return result.map((key, value) => MapEntry(key, value?.toString() ?? ''));
    } on MissingPluginException {
      return const {};
    } on PlatformException {
      return const {};
    }
  }

  /// Syncs the financial app package whitelist to native SharedPreferences so
  /// Kotlin's `SakitaNotificationListenerService` can read it anytime.
  Future<void> syncWhitelistedPackages(List<String> packages) async {
    try {
      await _methodChannel.invokeMethod<void>('setWhitelistedPackages', {
        'packages': packages,
      });
    } on MissingPluginException {
      // Ignored on non-Android platforms / tests.
    } on PlatformException {
      // Ignored if native side is unavailable.
    }
  }

  /// Subscribes to native Android notification events and forwards sanitized
  /// payloads into [OfflineQueueRunner.ingestRawInput].
  void startListening() {
    if (_eventSubscription != null) return;
    try {
      _eventSubscription = _eventChannel.receiveBroadcastStream().listen(
        (dynamic event) {
          unawaited(_handleIncomingEvent(event));
        },
        onError: (Object error) {
          debugPrint('NotificationBridgeService stream error: $error');
        },
      );
    } on MissingPluginException {
      // Ignored on non-Android platforms / unit tests.
    }
  }

  Future<void> _handleIncomingEvent(dynamic event) async {
    if (event is! Map) return;

    final packageName = event['packageName']?.toString().trim() ?? '';
    final rawText = _extractCombinedText(event);
    if (rawText.isEmpty) return;

    // Defense-in-depth Dart-side Privacy Gate check
    if (PrivacyGate.shouldBlock(rawText)) {
      _recordDartLog(packageName: packageName, status: 'DART_BLOCKED_PRIVACY');
      return;
    }

    String? transactionDateIso;
    final rawTimestamp = event['timestamp'];
    if (rawTimestamp is num && rawTimestamp > 0) {
      transactionDateIso = DateTime.fromMillisecondsSinceEpoch(
        rawTimestamp.toInt(),
        isUtc: true,
      ).toIso8601String();
    }

    try {
      final txId = await offlineQueueRunner.ingestRawInput(
        rawText: rawText,
        source: 'notification',
        packageName: packageName.isEmpty ? null : packageName,
        transactionDateIso: transactionDateIso,
      );
      if (txId != null) {
        _recordDartLog(
          packageName: packageName,
          status: 'AI_SAVED (#$txId)',
          preview: rawText,
        );
      } else {
        _recordDartLog(
          packageName: packageName,
          status: 'AI_NON_FINANCIAL_OR_QUEUED',
          preview: rawText,
        );
      }
    } on AiParsingException catch (e) {
      debugPrint('NotificationBridgeService AI error, queueing offline: $e');
      _recordDartLog(
        packageName: packageName,
        status: 'AI_ERROR_QUEUED',
        preview: e.message,
      );
      await offlineQueueRunner.enqueueForLater(
        rawText: rawText,
        source: 'notification',
        packageName: packageName.isEmpty ? null : packageName,
      );
    } catch (e) {
      debugPrint('NotificationBridgeService ingest error: $e');
      _recordDartLog(
        packageName: packageName,
        status: 'INGEST_ERROR',
        preview: e.toString(),
      );
    }
  }

  String _extractCombinedText(Map<dynamic, dynamic> event) {
    final direct = event['rawText']?.toString().trim();
    if (direct != null && direct.isNotEmpty) return direct;

    final parts = <String>[
      if (event['title'] != null && event['title'].toString().trim().isNotEmpty)
        event['title'].toString().trim(),
      if (event['bigText'] != null &&
          event['bigText'].toString().trim().isNotEmpty)
        event['bigText'].toString().trim()
      else if (event['text'] != null &&
          event['text'].toString().trim().isNotEmpty)
        event['text'].toString().trim(),
    ];
    return parts.join(' - ').trim();
  }

  Future<void> stopListening() async {
    await _eventSubscription?.cancel();
    _eventSubscription = null;
  }

  Future<void> dispose() async {
    await stopListening();
  }
}
