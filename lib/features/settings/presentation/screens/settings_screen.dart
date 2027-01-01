import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/models/llm_config.dart';
import '../../../../core/models/monthly_budget.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/widgets/sakita_pagination_bar.dart';
import '../../../ai_parser/data/ai_parsing_service.dart';
import '../../../ai_parser/presentation/providers/ai_parser_providers.dart';
import '../../../analytics/domain/finance_metrics_calculator.dart';
import '../../../analytics/presentation/analytics_formatters.dart';
import '../../../analytics/presentation/providers/analytics_providers.dart';
import '../../../analytics/presentation/widgets/monthly_budget_dialog.dart';
import '../../../dashboard/presentation/widgets/offline_queue_inspector_sheet.dart';
import '../../../notifications/data/notification_bridge_service.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../../updater/data/app_update_service.dart';
import '../../../updater/presentation/providers/app_update_providers.dart';
import '../../../updater/presentation/widgets/app_update_sheet.dart';
import '../../data/backup_service.dart';

/// Layar Pengaturan Sakita (3 Tab: Umum · AI Parser · Notifikasi):
/// - Segmented Tab Bar (Umum · AI Parser · Notifikasi)
/// - Tab Umum: Anggaran Bulanan, Optimasi Baterai OEM, Backup & Restore Mandiri
/// - Tab AI Parser: 3 kartu terpisah (Penyedia & Kunci API, Model & Auto-Fallback, Uji Koneksi AI)
/// - Tab Notifikasi: Otomatisasi Notifikasi, Whitelist Aplikasi (collapsible + paginated), Diagnostik
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const MethodChannel _channel = MethodChannel(
    AppConstants.notificationMethodChannel,
  );

  late final TabController _tabController;
  final TextEditingController _apiKeyController = TextEditingController();
  bool _loadingKey = true;
  bool _savingKey = false;
  bool _hasApiKey = false;
  bool _obscureApiKey = true;

  bool _fetchingModels = false;
  bool _testingConnection = false;
  LlmConnectionTestResult? _lastTestResult;
  LlmProviderFormat? _loadedKeyFormat;

  bool? _notificationAccessGranted;
  bool? _listenerConnected;
  bool? _ignoringBatteryOptimizations;
  String? _manufacturer;
  String? _brand;
  String? _model;
  bool _nativeSupported = true;
  bool _loadingNative = true;
  List<NotificationDiagnosticEntry> _diagnosticLogs = const [];

  bool _backupBusy = false;
  bool _checkingUpdate = false;
  String _installedVersion = AppUpdateService.fallbackVersion;
  AppUpdateInfo? _latestUpdateInfo;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    WidgetsBinding.instance.addObserver(this);
    _loadInitialData();
    _loadAppVersion();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabController.dispose();
    _apiKeyController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshNativeStatus();
    }
  }

  Future<void> _loadInitialData() async {
    await Future.wait([
      _loadApiKey(),
      _refreshNativeStatus(),
    ]);
  }

  Future<void> _loadApiKey({LlmProviderFormat? format}) async {
    try {
      final config = format != null
          ? LlmConfig(format: format)
          : await LlmConfig.loadFromPrefs();
      final key = await ref
          .read(secureStorageServiceProvider)
          .getApiKeyForFormat(config.format);
      if (!mounted) return;
      setState(() {
        _loadedKeyFormat = config.format;
        _hasApiKey = key != null && key.isNotEmpty;
        _apiKeyController.text = key ?? '';
        _loadingKey = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadingKey = false;
      });
    }
  }

  LlmConfig get _activeLlmConfig =>
      ref.read(llmConfigProvider).asData?.value ?? const LlmConfig();

  Future<void> _switchLlmFormat(LlmProviderFormat nextFormat) async {
    final current = _activeLlmConfig;
    if (current.format == nextFormat) return;

    final nextBaseUrl = nextFormat == LlmProviderFormat.gemini
        ? AppConstants.geminiBaseUrl
        : (current.baseUrl.isNotEmpty &&
                  current.baseUrl != AppConstants.geminiBaseUrl
              ? current.baseUrl
              : 'https://openrouter.ai/api/v1');
    final nextModel = nextFormat == LlmProviderFormat.gemini
        ? AppConstants.geminiDefaultModel
        : 'google/gemini-2.0-flash-exp:free';

    await ref
        .read(llmConfigProvider.notifier)
        .updateConfig(
          current.copyWith(
            format: nextFormat,
            baseUrl: nextBaseUrl,
            model: nextModel,
            cachedModels: const [],
          ),
        );
    if (!mounted) return;
    setState(() {
      _lastTestResult = null;
      _loadingKey = true;
    });
    await _loadApiKey(format: nextFormat);
  }

  Future<void> _applyPreset(LlmProviderPreset preset) async {
    final current = _activeLlmConfig;
    final formatChanged = current.format != preset.format;
    await ref
        .read(llmConfigProvider.notifier)
        .updateConfig(
          current.copyWith(
            format: preset.format,
            baseUrl: preset.baseUrl.isNotEmpty
                ? preset.baseUrl
                : current.baseUrl,
            model: preset.defaultModel.isNotEmpty
                ? preset.defaultModel
                : current.model,
            cachedModels: const [],
          ),
        );
    if (!mounted) return;
    setState(() => _lastTestResult = null);
    if (formatChanged) {
      setState(() => _loadingKey = true);
      await _loadApiKey(format: preset.format);
    }
    if (preset.baseUrl.isEmpty && mounted) {
      await _editBaseUrlDialog();
    }
  }

  Future<void> _editBaseUrlDialog() async {
    final current = _activeLlmConfig;
    final controller = TextEditingController(text: current.baseUrl);
    final updatedUrl = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            current.format == LlmProviderFormat.gemini
                ? 'Base URL Gemini / Proxy'
                : 'Base URL Custom Proxy (OpenAI)',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                current.format == LlmProviderFormat.gemini
                    ? 'Default Google: ${AppConstants.geminiBaseUrl}\nAtau isi URL reverse proxy Gemini kamu.'
                    : 'Contoh:\n• https://openrouter.ai/api/v1\n• https://api.groq.com/openai/v1\n• http://192.168.1.10:8317/v1',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.inkSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.url,
                decoration: const InputDecoration(
                  labelText: 'Base URL',
                  hintText: 'https://.../v1',
                ),
              ),
            ],
          ),
          actions: [
            if (current.format == LlmProviderFormat.gemini)
              TextButton(
                onPressed: () =>
                    Navigator.of(dialogContext).pop(AppConstants.geminiBaseUrl),
                child: const Text('Reset Default'),
              ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(controller.text.trim()),
              child: const Text('Simpan'),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (updatedUrl == null || !mounted) return;
    await ref
        .read(llmConfigProvider.notifier)
        .updateConfig(
          current.copyWith(baseUrl: updatedUrl, cachedModels: const []),
        );
    setState(() => _lastTestResult = null);
    _showSnackBar('Base URL LLM diperbarui.');
  }

  Future<void> _loadAppVersion() async {
    final version = await ref
        .read(appUpdateServiceProvider)
        .getInstalledVersion();
    if (!mounted) return;
    setState(() => _installedVersion = version);
  }

  Future<void> _checkForAppUpdate() async {
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    try {
      final service = ref.read(appUpdateServiceProvider);
      final info = await service.checkForUpdate();
      if (!mounted) return;
      setState(() {
        _installedVersion = info.currentVersion;
        _latestUpdateInfo = info;
      });
      if (info.hasUpdate) {
        await showAppUpdateSheet(context, info: info, service: service);
      } else {
        _showSnackBar(
          'Sakita v${info.currentVersion} sudah versi paling baru!',
        );
      }
    } on AppUpdateException catch (e) {
      if (mounted) _showSnackBar(e.message, isError: true);
    } catch (e) {
      if (mounted) _showSnackBar('Gagal cek update: $e', isError: true);
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
  }

  Future<void> _fetchModels() async {
    if (_fetchingModels) return;
    final current = _activeLlmConfig;
    final typedKey = _apiKeyController.text.trim();
    setState(() => _fetchingModels = true);
    try {
      final models = await ref
          .read(aiParsingServiceProvider)
          .fetchAvailableModels(
            overrideConfig: current,
            apiKeyOverride: typedKey.isNotEmpty ? typedKey : null,
          );
      if (models.isEmpty) {
        if (mounted) {
          _showSnackBar(
            'Daftar model kosong. Coba cek Base URL / API Key atau ketik manual.',
            isError: true,
          );
        }
        return;
      }
      final nextModel = models.contains(current.model)
          ? current.model
          : models.first;
      await ref
          .read(llmConfigProvider.notifier)
          .updateConfig(
            current.copyWith(model: nextModel, cachedModels: models),
          );
      if (!mounted) return;
      _showSnackBar('Ditemukan ${models.length} model. Aktif: $nextModel');
    } on AiParsingException catch (e) {
      if (mounted) _showSnackBar(e.message, isError: true);
    } catch (e) {
      if (mounted) _showSnackBar('Gagal memuat model: $e', isError: true);
    } finally {
      if (mounted) setState(() => _fetchingModels = false);
    }
  }

  Future<void> _showModelPickerSheet() async {
    final current = _activeLlmConfig;
    final manualController = TextEditingController(text: current.model);
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        final bottomInset = MediaQuery.of(sheetContext).viewInsets.bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pilih atau Ketik Model LLM',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                  color: AppTheme.inkPrimary,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Model ringan / free-tier diurutkan di atas. Kamu juga bisa ketik ID model secara manual.',
                style: TextStyle(fontSize: 12.5, color: AppTheme.inkSecondary),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: manualController,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Nama / ID Model',
                        hintText: 'cth: gemini-2.5-flash-lite',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () {
                      final val = manualController.text.trim();
                      if (val.isNotEmpty) {
                        Navigator.of(sheetContext).pop(val);
                      }
                    },
                    child: const Text('Pakai'),
                  ),
                ],
              ),
              if (current.cachedModels.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'TERSEDIA (${current.cachedModels.length} MODEL)',
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: AppTheme.inkSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: current.cachedModels.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final m = current.cachedModels[i];
                      final isSelected = m == current.model;
                      final isFreeHint =
                          m.toLowerCase().contains(':free') ||
                          m.toLowerCase().contains('flash-lite') ||
                          m.toLowerCase().contains('flash');
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          m,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: isSelected
                                ? AppTheme.primaryTeal
                                : AppTheme.inkPrimary,
                          ),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isFreeHint)
                              const _StatusPill(
                                label: 'Ringan/Free',
                                color: AppTheme.incomeGreen,
                              ),
                            if (isSelected) ...[
                              const SizedBox(width: 6),
                              const SolarIcon(
                                SolarIcons.checkCircle,
                                style: SolarIconStyle.boldDuotone,
                                size: 18,
                                color: AppTheme.primaryTeal,
                              ),
                            ],
                          ],
                        ),
                        onTap: () => Navigator.of(sheetContext).pop(m),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
    manualController.dispose();

    if (selected == null || selected.isEmpty || !mounted) return;
    await ref
        .read(llmConfigProvider.notifier)
        .updateConfig(current.copyWith(model: selected));
    setState(() => _lastTestResult = null);
    _showSnackBar('Model aktif diubah ke $selected');
  }

  Future<void> _testLlmConnection() async {
    if (_testingConnection) return;
    final current = _activeLlmConfig;
    final typedKey = _apiKeyController.text.trim();
    setState(() {
      _testingConnection = true;
      _lastTestResult = null;
    });
    try {
      final result = await ref
          .read(aiParsingServiceProvider)
          .testConnection(
            overrideConfig: current,
            apiKeyOverride: typedKey.isNotEmpty ? typedKey : null,
          );
      if (!mounted) return;
      setState(() => _lastTestResult = result);
      _showSnackBar(result.message, isError: !result.success);
    } finally {
      if (mounted) setState(() => _testingConnection = false);
    }
  }

  Future<void> _saveApiKey() async {
    final current = _activeLlmConfig;
    final trimmed = _apiKeyController.text.trim();
    if (trimmed.isEmpty && current.format == LlmProviderFormat.gemini) {
      _showSnackBar('Masukkan Gemini API Key terlebih dahulu.', isError: true);
      return;
    }

    setState(() => _savingKey = true);
    try {
      await ref
          .read(secureStorageServiceProvider)
          .saveApiKeyForFormat(current.format, trimmed);
      var processed = 0;
      final queuedItems = ref.read(pendingOfflineQueueProvider).asData?.value;
      if (queuedItems != null && queuedItems.isNotEmpty) {
        processed = await ref
            .read(offlineQueueRunnerProvider)
            .processPendingQueue();
      }
      if (!mounted) return;
      setState(() {
        _hasApiKey = trimmed.isNotEmpty;
        _savingKey = false;
      });
      _showSnackBar(
        processed > 0
            ? 'API Key tersimpan & $processed antrean notifikasi berhasil diproses.'
            : 'API Key berhasil disimpan terenkripsi.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingKey = false);
      _showSnackBar('Gagal menyimpan API Key: $e', isError: true);
    }
  }

  Future<void> _clearApiKey() async {
    final current = _activeLlmConfig;
    setState(() => _savingKey = true);
    try {
      await ref
          .read(secureStorageServiceProvider)
          .clearApiKeyForFormat(current.format);
      if (!mounted) return;
      _apiKeyController.clear();
      setState(() {
        _hasApiKey = false;
        _savingKey = false;
        _lastTestResult = null;
      });
      _showSnackBar('API Key telah dihapus.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingKey = false);
      _showSnackBar('Gagal menghapus API Key: $e', isError: true);
    }
  }

  Future<void> _showAddCustomPackageDialog() async {
    final controller = TextEditingController();
    final addedPackage = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Tambah Aplikasi Lain'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Masukkan Android Package ID aplikasi bank/e-wallet yang ingin dibaca notifikasinya (contoh: com.bankbjb.digi).',
                style: TextStyle(fontSize: 13, color: AppTheme.inkSecondary),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Package ID',
                  hintText: 'contoh: id.co.banklain.mobile',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final pkg = controller.text.trim();
                if (pkg.contains('.') && !pkg.contains(' ')) {
                  Navigator.of(dialogContext).pop(pkg);
                }
              },
              child: const Text('Tambahkan'),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (addedPackage == null || addedPackage.isEmpty) return;
    await ref
        .read(whitelistedPackagesProvider.notifier)
        .addCustomPackage(addedPackage);
    if (!mounted) return;
    _showSnackBar('Package $addedPackage ditambahkan ke whitelist.');
  }

  Future<void> _refreshNativeStatus() async {
    if (mounted) {
      setState(() => _loadingNative = true);
    }

    bool? notificationGranted;
    bool? listenerConnected;
    bool? batteryIgnored;
    String? manufacturer;
    String? brand;
    String? model;
    var nativeSupported = true;
    List<NotificationDiagnosticEntry> nativeLogs = const [];

    try {
      notificationGranted = await _channel.invokeMethod<bool>(
        'isNotificationAccessGranted',
      );
    } on MissingPluginException {
      nativeSupported = false;
    } on PlatformException {
      notificationGranted = null;
    }

    if (nativeSupported) {
      try {
        listenerConnected = await _channel.invokeMethod<bool>(
          'isListenerConnected',
        );
      } on MissingPluginException {
        listenerConnected = null;
      } on PlatformException {
        listenerConnected = null;
      }

      try {
        batteryIgnored = await _channel.invokeMethod<bool>(
          'isIgnoringBatteryOptimizations',
        );
      } on MissingPluginException {
        nativeSupported = false;
      } on PlatformException {
        batteryIgnored = null;
      }

      try {
        final rawInfo = await _channel.invokeMethod<dynamic>(
          'getDeviceManufacturer',
        );
        if (rawInfo is Map) {
          manufacturer = rawInfo['manufacturer']?.toString();
          brand = rawInfo['brand']?.toString();
          model = rawInfo['model']?.toString();
        } else if (rawInfo is String) {
          manufacturer = rawInfo;
        }
      } on MissingPluginException {
        nativeSupported = false;
      } on PlatformException {
        // Abaikan jika gagal membaca info perangkat.
      }

      try {
        final rawLogs = await _channel.invokeListMethod<dynamic>(
          'getNotificationDiagnostics',
        );
        if (rawLogs != null) {
          nativeLogs = rawLogs
              .whereType<Map<dynamic, dynamic>>()
              .map(NotificationDiagnosticEntry.fromMap)
              .toList();
        }
      } on MissingPluginException {
        nativeLogs = const [];
      } on PlatformException {
        nativeLogs = const [];
      }
    }

    if (!mounted) return;
    setState(() {
      _nativeSupported = nativeSupported;
      _notificationAccessGranted = notificationGranted;
      _listenerConnected = listenerConnected;
      _ignoringBatteryOptimizations = batteryIgnored;
      _manufacturer = manufacturer;
      _brand = brand;
      _model = model;
      _diagnosticLogs = nativeLogs;
      _loadingNative = false;
    });
  }

  Future<void> _requestRebindService() async {
    try {
      final ok = await _channel.invokeMethod<bool>('requestNotificationRebind');
      await _channel.invokeMethod<int>('flushPendingNotifications');
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await _refreshNativeStatus();
      if (!mounted) return;
      _showSnackBar(
        ok == true
            ? 'Permintaan rebind dikirim ke Android. Cek status Listener di atas.'
            : 'Rebind hanya tersedia di Android 7+.',
      );
    } on MissingPluginException {
      if (!mounted) return;
      _showSnackBar('Fitur rebind hanya tersedia di perangkat Android.');
    } on PlatformException catch (e) {
      if (!mounted) return;
      _showSnackBar('Gagal rebind: ${e.message}', isError: true);
    }
  }

  Future<void> _clearDiagnosticLogs() async {
    try {
      await _channel.invokeMethod<void>('clearNotificationDiagnostics');
    } on MissingPluginException {
      // Ignored on non-Android.
    } on PlatformException {
      // Ignored.
    }
    if (!mounted) return;
    setState(() => _diagnosticLogs = const []);
    _showSnackBar('Log diagnostik notifikasi dibersihkan.');
  }

  Future<void> _openNotificationAccessSettings() async {
    try {
      await _channel.invokeMethod<void>('openNotificationAccessSettings');
    } on MissingPluginException {
      if (!mounted) return;
      _showSnackBar(
        'Akses Notification Listener hanya tersedia di perangkat Android.',
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      _showSnackBar(
        'Gagal membuka pengaturan notifikasi: ${e.message}',
        isError: true,
      );
    }
  }

  Future<void> _requestIgnoreBatteryOptimizations() async {
    try {
      await _channel.invokeMethod<void>('requestIgnoreBatteryOptimizations');
    } on MissingPluginException {
      if (!mounted) return;
      _showSnackBar(
        'Pengaturan pengecualian baterai hanya tersedia di perangkat Android.',
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      _showSnackBar(
        'Gagal membuka pengaturan baterai: ${e.message}',
        isError: true,
      );
    }
  }

  Future<void> _configureBudget() async {
    final saved = await showMonthlyBudgetDialog(context, ref);
    if (saved && mounted) {
      _showSnackBar('Target anggaran bulanan berhasil diperbarui.');
    }
  }

  Future<void> _exportBackup({required bool asCsv}) async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final service = BackupService(ref.read(databaseHelperProvider));
      final path = await service.saveAndShareBackup(asCsv: asCsv);
      if (!mounted) return;
      _showSnackBar(
        asCsv
            ? 'Export CSV berhasil disimpan: $path'
            : 'Export JSON berhasil disimpan: $path',
      );
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Gagal mengekspor backup: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _backupBusy = false);
      }
    }
  }

  Future<void> _importBackup() async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    try {
      final service = BackupService(ref.read(databaseHelperProvider));
      final message = await service.pickAndImportBackup();
      if (!mounted) return;
      if (message != null) {
        ref.read(dbRevisionProvider.notifier).bump();
        _showSnackBar(message);
      }
    } on FormatException catch (e) {
      if (!mounted) return;
      _showSnackBar('Format file tidak valid: ${e.message}', isError: true);
    } on FileSystemException catch (e) {
      if (!mounted) return;
      _showSnackBar('Gagal membaca file: ${e.message}', isError: true);
    } catch (e) {
      if (!mounted) return;
      _showSnackBar('Gagal mengimpor backup: $e', isError: true);
    } finally {
      if (mounted) {
        setState(() => _backupBusy = false);
      }
    }
  }

  void _showSnackBar(String message, {bool isError = false}) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? AppTheme.expenseRed : AppTheme.inkPrimary,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(analyticsClockProvider)();
    final budgetAsync = ref.watch(currentMonthlyBudgetProvider);
    final llmConfig =
        ref.watch(llmConfigProvider).asData?.value ?? const LlmConfig();
    if (!_loadingKey &&
        _loadedKeyFormat != null &&
        _loadedKeyFormat != llmConfig.format) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadApiKey(format: llmConfig.format);
      });
    }
    final whitelistAsync = ref.watch(whitelistedPackagesProvider);
    final whitelistedPackages =
        whitelistAsync.asData?.value.toSet() ??
        AppConstants.defaultWhitelistedPackages.toSet();
    final loadingWhitelist = whitelistAsync.isLoading;

    final pendingQueueCount =
        ref
            .watch(pendingOfflineQueueProvider)
            .asData
            ?.value
            .where((item) => item.status != 'processing')
            .length ??
        0;

    final isOpenAi = llmConfig.format == LlmProviderFormat.openAiCompatible;
    final aiReady =
        _hasApiKey || (isOpenAi && llmConfig.normalizedBaseUrl.isNotEmpty);

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 3-Tab Segmented Bar (Umum · AI Parser · Notifikasi)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: _SettingsSegmentedTabBar(controller: _tabController),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                // Tab 0 — Umum
                _SettingsTabPage(
                  storageKey: 'settings_tab_umum',
                  children: [
                    _BudgetSection(
                      referenceDate: now,
                      budgetAsync: budgetAsync,
                      onConfigure: _configureBudget,
                    ),
                    const SizedBox(height: _kSettingsCardGap),
                    _BatteryOptimizationSection(
                      nativeSupported: _nativeSupported,
                      loadingNative: _loadingNative,
                      ignoringBatteryOptimizations:
                          _ignoringBatteryOptimizations,
                      manufacturer: _manufacturer,
                      brand: _brand,
                      model: _model,
                      onRequestIgnoreBattery:
                          _requestIgnoreBatteryOptimizations,
                    ),
                    const SizedBox(height: _kSettingsCardGap),
                    _BackupSection(
                      busy: _backupBusy,
                      onExportJson: () => _exportBackup(asCsv: false),
                      onExportCsv: () => _exportBackup(asCsv: true),
                      onImportBackup: _importBackup,
                    ),
                    const SizedBox(height: _kSettingsCardGap),
                    _AppUpdateSection(
                      installedVersion: _installedVersion,
                      checking: _checkingUpdate,
                      latestInfo: _latestUpdateInfo,
                      onCheckUpdate: _checkForAppUpdate,
                      onOpenUpdateSheet: () {
                        final info = _latestUpdateInfo;
                        if (info == null) return;
                        showAppUpdateSheet(
                          context,
                          info: info,
                          service: ref.read(appUpdateServiceProvider),
                        );
                      },
                    ),
                  ],
                ),

                // Tab 1 — AI Parser (3 kartu lega: Kunci → Model → Uji)
                _SettingsTabPage(
                  storageKey: 'settings_tab_ai_parser',
                  children: [
                    _AiProviderKeyCard(
                      config: llmConfig,
                      controller: _apiKeyController,
                      loading: _loadingKey,
                      saving: _savingKey,
                      hasApiKey: _hasApiKey,
                      isReady: aiReady,
                      obscureKey: _obscureApiKey,
                      onToggleObscure: () {
                        setState(() => _obscureApiKey = !_obscureApiKey);
                      },
                      onSwitchFormat: _switchLlmFormat,
                      onSave: _saveApiKey,
                      onClear: _clearApiKey,
                    ),
                    const SizedBox(height: _kSettingsCardGap),
                    _AiModelFallbackCard(
                      config: llmConfig,
                      fetchingModels: _fetchingModels,
                      onSelectPreset: _applyPreset,
                      onEditBaseUrl: _editBaseUrlDialog,
                      onFetchModels: _fetchModels,
                      onPickModel: _showModelPickerSheet,
                      onToggleAutoFallback: (enabled) {
                        ref
                            .read(llmConfigProvider.notifier)
                            .updateConfig(
                              llmConfig.copyWith(autoFallback: enabled),
                            );
                      },
                    ),
                    const SizedBox(height: _kSettingsCardGap),
                    _AiConnectionTestCard(
                      config: llmConfig,
                      testingConnection: _testingConnection,
                      lastTestResult: _lastTestResult,
                      onTestConnection: _testLlmConnection,
                    ),
                  ],
                ),

                // Tab 2 — Notifikasi
                _SettingsTabPage(
                  storageKey: 'settings_tab_notifikasi',
                  children: [
                    _NotificationWhitelistSection(
                      nativeSupported: _nativeSupported,
                      loadingNative: _loadingNative,
                      notificationAccessGranted: _notificationAccessGranted,
                      listenerConnected: _listenerConnected,
                      loadingWhitelist: loadingWhitelist,
                      whitelistedPackages: whitelistedPackages,
                      diagnosticLogs: _diagnosticLogs,
                      pendingQueueCount: pendingQueueCount,
                      onOpenNotificationSettings:
                          _openNotificationAccessSettings,
                      onRefreshStatus: _refreshNativeStatus,
                      onRequestRebind: _requestRebindService,
                      onClearDiagnostics: _clearDiagnosticLogs,
                      onOpenOfflineQueue: () =>
                          showOfflineQueueInspectorSheet(context),
                      onTogglePackage: (pkg, enabled) {
                        ref
                            .read(whitelistedPackagesProvider.notifier)
                            .togglePackage(pkg, enabled);
                      },
                      onAddWhitelistFromLog: (pkg) async {
                        await ref
                            .read(whitelistedPackagesProvider.notifier)
                            .addCustomPackage(pkg);
                        if (!mounted) return;
                        _showSnackBar('$pkg ditambahkan ke whitelist!');
                      },
                      onSelectAll: () {
                        ref
                            .read(whitelistedPackagesProvider.notifier)
                            .resetToDefaults();
                      },
                      onAddCustomPackage: _showAddCustomPackageDialog,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const double _kSettingsCardGap = 14;

class _SettingsSegmentedTabBar extends StatelessWidget {
  const _SettingsSegmentedTabBar({required this.controller});

  final TabController controller;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: AppTheme.tealTint,
        borderRadius: BorderRadius.circular(12),
      ),
      child: TabBar(
        key: const Key('settings_tab_bar'),
        controller: controller,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        dividerHeight: 0,
        indicator: BoxDecoration(
          color: AppTheme.cardSurface,
          borderRadius: BorderRadius.circular(9),
          boxShadow: const [
            BoxShadow(
              color: Color(0x1F10201E),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
        labelColor: AppTheme.primaryTeal,
        unselectedLabelColor: AppTheme.inkSecondary,
        labelStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        labelPadding: EdgeInsets.zero,
        splashBorderRadius: BorderRadius.circular(9),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        tabs: const [
          Tab(height: 36, text: 'Umum'),
          Tab(height: 36, text: 'AI Parser'),
          Tab(height: 36, text: 'Notifikasi'),
        ],
      ),
    );
  }
}

class _SettingsTabPage extends StatefulWidget {
  const _SettingsTabPage({required this.storageKey, required this.children});

  final String storageKey;
  final List<Widget> children;

  @override
  State<_SettingsTabPage> createState() => _SettingsTabPageState();
}

class _SettingsTabPageState extends State<_SettingsTabPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListView(
      key: ValueKey<String>(widget.storageKey),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
      children: widget.children,
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({required this.child, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: AppTheme.cardDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

class _SectionCardHeader extends StatelessWidget {
  const _SectionCardHeader({
    required this.iconName,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String iconName;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: AppTheme.tealTint,
            borderRadius: BorderRadius.circular(12),
          ),
          alignment: Alignment.center,
          child: SolarIcon(
            iconName,
            style: SolarIconStyle.boldDuotone,
            color: AppTheme.primaryTeal,
            size: 20,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: AppTheme.inkPrimary,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.inkSecondary,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Kartu 1 AI Parser — Penyedia & Kunci API (BYOK terenkripsi).
class _AiProviderKeyCard extends StatelessWidget {
  const _AiProviderKeyCard({
    required this.config,
    required this.controller,
    required this.loading,
    required this.saving,
    required this.hasApiKey,
    required this.isReady,
    required this.obscureKey,
    required this.onToggleObscure,
    required this.onSwitchFormat,
    required this.onSave,
    required this.onClear,
  });

  final LlmConfig config;
  final TextEditingController controller;
  final bool loading;
  final bool saving;
  final bool hasApiKey;
  final bool isReady;
  final bool obscureKey;
  final VoidCallback onToggleObscure;
  final ValueChanged<LlmProviderFormat> onSwitchFormat;
  final VoidCallback onSave;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final isOpenAi = config.format == LlmProviderFormat.openAiCompatible;

    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionCardHeader(
            iconName: SolarIcons.key,
            title: 'Gemini API Key (BYOK)',
            subtitle: 'Penyedia & Kunci API · disimpan terenkripsi di perangkat',
            trailing: _StatusPill(
              label: isReady ? 'Aktif' : 'Belum diatur',
              color: isReady ? AppTheme.incomeGreen : AppTheme.warningAmber,
            ),
          ),
          const SizedBox(height: 14),
          // Provider Format Segmented Switch
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: AppTheme.mutedSurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _ModeTabButton(
                    label: 'Gemini',
                    selected: !isOpenAi,
                    onTap: () => onSwitchFormat(LlmProviderFormat.gemini),
                  ),
                ),
                Expanded(
                  child: _ModeTabButton(
                    label: 'Custom Proxy',
                    selected: isOpenAi,
                    onTap: () =>
                        onSwitchFormat(LlmProviderFormat.openAiCompatible),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 14),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            TextField(
              controller: controller,
              enabled: !saving,
              obscureText: obscureKey,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                isDense: true,
                labelText: isOpenAi
                    ? 'API Key Proxy (opsional untuk lokal)'
                    : 'API Key Google Gemini',
                hintText: isOpenAi ? 'sk-... / or-...' : 'AIza...',
                suffixIcon: IconButton(
                  tooltip: obscureKey ? 'Tampilkan key' : 'Sembunyikan key',
                  icon: SolarIcon(
                    obscureKey ? SolarIcons.eye : SolarIcons.eyeClosed,
                    style: SolarIconStyle.linear,
                    size: 19,
                    color: AppTheme.inkSecondary,
                  ),
                  onPressed: onToggleObscure,
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: saving ? null : onSave,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                ),
                icon: const SolarIcon(
                  SolarIcons.shieldCheck,
                  style: SolarIconStyle.boldDuotone,
                  size: 18,
                  color: Colors.white,
                ),
                label: const Text('Simpan API Key'),
              ),
            ),
            if (hasApiKey) ...[
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: saving ? null : onClear,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.expenseRed,
                    side: BorderSide(
                      color: AppTheme.expenseRed.withValues(alpha: 0.35),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  icon: const SolarIcon(
                    SolarIcons.trashBinTrash,
                    style: SolarIconStyle.linear,
                    size: 16,
                    color: AppTheme.expenseRed,
                  ),
                  label: const Text('Hapus'),
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Kartu 2 AI Parser — Model aktif, Auto-Fallback, dan (mode Custom Proxy) Preset & Base URL.
class _AiModelFallbackCard extends StatelessWidget {
  const _AiModelFallbackCard({
    required this.config,
    required this.fetchingModels,
    required this.onSelectPreset,
    required this.onEditBaseUrl,
    required this.onFetchModels,
    required this.onPickModel,
    required this.onToggleAutoFallback,
  });

  final LlmConfig config;
  final bool fetchingModels;
  final ValueChanged<LlmProviderPreset> onSelectPreset;
  final VoidCallback onEditBaseUrl;
  final VoidCallback onFetchModels;
  final VoidCallback onPickModel;
  final ValueChanged<bool> onToggleAutoFallback;

  @override
  Widget build(BuildContext context) {
    final isOpenAi = config.format == LlmProviderFormat.openAiCompatible;

    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionCardHeader(
            iconName: SolarIcons.cpu,
            title: 'Model & Auto-Fallback',
            subtitle: isOpenAi
                ? 'Pilih model aktif, fallback otomatis, serta preset & Base URL proxy.'
                : 'Pilih model aktif & perpindahan otomatis saat kuota limit.',
          ),
          const SizedBox(height: 14),
          // Active Model Selector + Fetch Models Button
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: AppTheme.mistCanvas,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppTheme.coolBorder),
            ),
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: onPickModel,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Model Aktif${config.cachedModels.isNotEmpty ? ' (${config.cachedModels.length} tersedia)' : ''}',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkSecondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          config.model.isNotEmpty
                              ? config.model
                              : 'Ketuk untuk pilih / ketik model',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.primaryTeal,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: fetchingModels ? null : onFetchModels,
                  style: OutlinedButton.styleFrom(
                    backgroundColor: AppTheme.cardSurface,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  icon: fetchingModels
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const SolarIcon(
                          SolarIcons.cloudDownload,
                          style: SolarIconStyle.linear,
                          size: 16,
                          color: AppTheme.primaryTeal,
                        ),
                  label: Text(
                    fetchingModels ? 'Memuat...' : 'Muat Model',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            dense: true,
            activeTrackColor: AppTheme.primaryTeal,
            title: const Text(
              'Auto-Fallback Model',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppTheme.inkPrimary,
              ),
            ),
            subtitle: const Text(
              'Otomatis ganti ke model lain jika kena limit (429) atau 404.',
              style: TextStyle(fontSize: 11.5, color: AppTheme.inkSecondary),
            ),
            value: config.autoFallback,
            onChanged: onToggleAutoFallback,
          ),
          if (isOpenAi) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Divider(height: 1),
            ),
            const Text(
              'Preset Penyedia Proxy',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: AppTheme.inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final preset in LlmProviderPreset.all.where(
                  (p) => p.format == LlmProviderFormat.openAiCompatible,
                ))
                  ActionChip(
                    label: Text(
                      preset.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: preset.baseUrl.isNotEmpty &&
                                config.normalizedBaseUrl == preset.baseUrl
                            ? AppTheme.primaryTeal
                            : AppTheme.inkPrimary,
                      ),
                    ),
                    backgroundColor: preset.baseUrl.isNotEmpty &&
                            config.normalizedBaseUrl == preset.baseUrl
                        ? AppTheme.tealTint
                        : AppTheme.cardSurface,
                    side: BorderSide(
                      color: preset.baseUrl.isNotEmpty &&
                              config.normalizedBaseUrl == preset.baseUrl
                          ? AppTheme.primaryTeal
                          : AppTheme.coolBorder,
                    ),
                    onPressed: () => onSelectPreset(preset),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: onEditBaseUrl,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.mistCanvas,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.coolBorder),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.link_rounded,
                      size: 17,
                      color: AppTheme.primaryTeal,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Base URL Proxy (OpenAI-Compatible)',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkSecondary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            config.normalizedBaseUrl.isNotEmpty
                                ? config.normalizedBaseUrl
                                : 'Ketuk untuk masukkan URL proxy...',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.edit_outlined,
                      size: 16,
                      color: AppTheme.inkSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Kartu 3 AI Parser — Uji Koneksi AI (1 baris tombol Tes + status hasil).
class _AiConnectionTestCard extends StatelessWidget {
  const _AiConnectionTestCard({
    required this.config,
    required this.testingConnection,
    required this.lastTestResult,
    required this.onTestConnection,
  });

  final LlmConfig config;
  final bool testingConnection;
  final LlmConnectionTestResult? lastTestResult;
  final VoidCallback onTestConnection;

  @override
  Widget build(BuildContext context) {
    final isOpenAi = config.format == LlmProviderFormat.openAiCompatible;
    final endpointLabel = isOpenAi ? 'Custom Proxy' : 'Google Gemini';

    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionCardHeader(
            iconName: SolarIcons.bolt,
            title: 'Uji Koneksi AI',
            subtitle: 'Pastikan kunci API & model merespons dengan baik.',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      endpointLabel,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      config.model.isNotEmpty
                          ? config.model
                          : 'Model belum dipilih',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppTheme.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: testingConnection ? null : onTestConnection,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                ),
                icon: testingConnection
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const SolarIcon(
                        SolarIcons.bolt,
                        style: SolarIconStyle.boldDuotone,
                        size: 17,
                        color: AppTheme.primaryTeal,
                      ),
                label: Text(testingConnection ? 'Menguji...' : 'Tes'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (lastTestResult != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: lastTestResult!.success
                    ? AppTheme.incomeTint
                    : AppTheme.expenseTint,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                lastTestResult!.message,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: lastTestResult!.success
                      ? AppTheme.incomeGreen
                      : AppTheme.expenseRed,
                ),
              ),
            )
          else
            const Text(
              'Belum diuji sejak perubahan terakhir.',
              style: TextStyle(
                fontSize: 11.5,
                color: AppTheme.inkTertiary,
              ),
            ),
        ],
      ),
    );
  }
}

class _ModeTabButton extends StatelessWidget {
  const _ModeTabButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppTheme.cardSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
          border: selected ? Border.all(color: AppTheme.coolBorder) : null,
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? AppTheme.primaryTeal : AppTheme.inkSecondary,
          ),
        ),
      ),
    );
  }
}

class _BudgetSection extends StatelessWidget {
  const _BudgetSection({
    required this.referenceDate,
    required this.budgetAsync,
    required this.onConfigure,
  });

  final DateTime referenceDate;
  final AsyncValue<MonthlyBudget?> budgetAsync;
  final VoidCallback onConfigure;

  @override
  Widget build(BuildContext context) {
    final yearMonth = FinanceMetricsCalculator.formatYearMonth(referenceDate);
    final monthLabel = AnalyticsFormatters.yearMonthLabel(yearMonth);

    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionCardHeader(
            iconName: SolarIcons.moneyBag,
            title: 'Anggaran Bulanan',
            subtitle: 'Periode $monthLabel untuk kalkulasi Safe-to-Spend',
          ),
          const SizedBox(height: 14),
          budgetAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (error, _) => Text('Gagal memuat anggaran: $error'),
            data: (budget) {
              if (budget == null) {
                return Text(
                  'Belum ada target anggaran untuk $monthLabel.',
                  style: const TextStyle(
                    fontSize: 13.5,
                    color: AppTheme.inkSecondary,
                  ),
                );
              }
              final flexible = budget.totalLimit - budget.fixedExpenses;
              return Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.mistCanvas,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.coolBorder),
                ),
                child: Column(
                  children: [
                    _KeyValueRow(
                      label: 'Target Anggaran',
                      value: CurrencyFormatter.formatRupiah(budget.totalLimit),
                    ),
                    _KeyValueRow(
                      label: 'Pengeluaran Tetap',
                      value: CurrencyFormatter.formatRupiah(
                        budget.fixedExpenses,
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 6),
                      child: Divider(height: 1),
                    ),
                    _KeyValueRow(
                      label: 'Anggaran Fleksibel',
                      value: CurrencyFormatter.formatRupiah(flexible),
                      bold: true,
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onConfigure,
              icon: const SolarIcon(
                SolarIcons.penNewSquare,
                style: SolarIconStyle.linear,
                size: 17,
                color: AppTheme.primaryTeal,
              ),
              label: const Text('Atur Target Anggaran'),
            ),
          ),
        ],
      ),
    );
  }
}

class _KeyValueRow extends StatelessWidget {
  const _KeyValueRow({
    required this.label,
    required this.value,
    this.bold = false,
  });

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
                color: bold ? AppTheme.inkPrimary : AppTheme.inkSecondary,
              ),
            ),
          ),
          Text(
            value,
            style: AppTheme.numericStyle(
              fontSize: 13.5,
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
              color: bold ? AppTheme.primaryTeal : AppTheme.inkPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _NotificationWhitelistSection extends StatefulWidget {
  const _NotificationWhitelistSection({
    required this.nativeSupported,
    required this.loadingNative,
    required this.notificationAccessGranted,
    required this.listenerConnected,
    required this.loadingWhitelist,
    required this.whitelistedPackages,
    required this.diagnosticLogs,
    required this.pendingQueueCount,
    required this.onOpenNotificationSettings,
    required this.onRefreshStatus,
    required this.onRequestRebind,
    required this.onClearDiagnostics,
    required this.onOpenOfflineQueue,
    required this.onTogglePackage,
    required this.onAddWhitelistFromLog,
    required this.onSelectAll,
    required this.onAddCustomPackage,
  });

  final bool nativeSupported;
  final bool loadingNative;
  final bool? notificationAccessGranted;
  final bool? listenerConnected;
  final bool loadingWhitelist;
  final Set<String> whitelistedPackages;
  final List<NotificationDiagnosticEntry> diagnosticLogs;
  final int pendingQueueCount;
  final VoidCallback onOpenNotificationSettings;
  final VoidCallback onRefreshStatus;
  final VoidCallback onRequestRebind;
  final VoidCallback onClearDiagnostics;
  final VoidCallback onOpenOfflineQueue;
  final void Function(String packageName, bool enabled) onTogglePackage;
  final Future<void> Function(String packageName) onAddWhitelistFromLog;
  final VoidCallback onSelectAll;
  final VoidCallback onAddCustomPackage;

  @override
  State<_NotificationWhitelistSection> createState() =>
      _NotificationWhitelistSectionState();
}

class _NotificationWhitelistSectionState
    extends State<_NotificationWhitelistSection> {
  static const int _pageSize = 8;
  static const Set<String> _digitalBankPackages = {
    'id.co.bankbkemobile.digitalbank',
    'com.jago.digitalBanking',
    'com.bcadigital.blu',
    'com.btpn.dc',
    'com.bnc.finance',
    'id.co.superbank.mobile',
    'com.alloapp.yump',
    'com.bjj.banksaqu',
    'id.co.krom.mobile',
  };

  bool _whitelistExpanded = false;
  String _selectedCategory = 'Semua';
  String _searchQuery = '';
  int _currentPage = 1;
  final TextEditingController _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<({String packageName, String displayName, bool isCustom})>
  _filteredEntries(List<String> customPackages) {
    final query = _searchQuery.trim().toLowerCase();
    final entries =
        <({String packageName, String displayName, bool isCustom})>[];

    for (final app in AppConstants.supportedFinancialApps) {
      final matchesCategory = switch (_selectedCategory) {
        'E-Wallet' => app.defaultWalletType == 'ewallet',
        'Digital' => _digitalBankPackages.contains(app.packageName),
        'Bank' =>
          app.defaultWalletType == 'bank' &&
              !_digitalBankPackages.contains(app.packageName),
        _ => true,
      };
      if (!matchesCategory) continue;
      if (query.isNotEmpty &&
          !app.displayName.toLowerCase().contains(query) &&
          !app.packageName.toLowerCase().contains(query)) {
        continue;
      }
      entries.add((
        packageName: app.packageName,
        displayName: app.displayName,
        isCustom: false,
      ));
    }

    if (_selectedCategory == 'Semua') {
      for (final pkg in customPackages) {
        if (query.isNotEmpty && !pkg.toLowerCase().contains(query)) continue;
        entries.add((packageName: pkg, displayName: pkg, isCustom: true));
      }
    }

    return entries;
  }

  @override
  Widget build(BuildContext context) {
    final String statusLabel;
    final Color statusColor;
    if (widget.loadingNative) {
      statusLabel = 'Memeriksa...';
      statusColor = AppTheme.inkSecondary;
    } else if (!widget.nativeSupported ||
        widget.notificationAccessGranted == null) {
      statusLabel = 'Khusus Android';
      statusColor = AppTheme.inkSecondary;
    } else if (widget.notificationAccessGranted!) {
      statusLabel = 'Izin Aktif';
      statusColor = AppTheme.incomeGreen;
    } else {
      statusLabel = 'Belum Diizinkan';
      statusColor = AppTheme.warningAmber;
    }

    final supportedSet = AppConstants.defaultWhitelistedPackages.toSet();
    final customPackages =
        widget.whitelistedPackages
            .where((pkg) => !supportedSet.contains(pkg))
            .toList()
          ..sort();
    final activeBuiltInCount = AppConstants.supportedFinancialApps
        .where((app) => widget.whitelistedPackages.contains(app.packageName))
        .length;

    final filtered = _filteredEntries(customPackages);
    final totalPages = (filtered.length / _pageSize).ceil().clamp(1, 999);
    final safePage = _currentPage.clamp(1, totalPages);
    final start = (safePage - 1) * _pageSize;
    final end = (start + _pageSize).clamp(0, filtered.length);
    final pageItems = filtered.isEmpty
        ? const <({String packageName, String displayName, bool isCustom})>[]
        : filtered.sublist(start, end);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Card 1: Otomatisasi Notifikasi (Izin, Listener + Rebind, Antrean Offline)
        _SettingsCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _SectionCardHeader(
                iconName: SolarIcons.bellRing,
                title: 'Otomatisasi Notifikasi',
                subtitle:
                    'Hanya membaca notifikasi dari aplikasi finansial yang dicentang.',
                trailing: _StatusPill(label: statusLabel, color: statusColor),
              ),
              if (widget.nativeSupported &&
                  widget.notificationAccessGranted == true) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.mistCanvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppTheme.coolBorder),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: widget.listenerConnected == true
                              ? AppTheme.incomeGreen
                              : AppTheme.warningAmber,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.listenerConnected == true
                              ? 'Service Listener: Terhubung & Aktif'
                              : 'Service Listener: Belum Terhubung (coba Rebind)',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: widget.onRequestRebind,
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        child: const Text('Rebind'),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: widget.onOpenNotificationSettings,
                      icon: const SolarIcon(
                        SolarIcons.bell,
                        style: SolarIconStyle.boldDuotone,
                        size: 18,
                        color: Colors.white,
                      ),
                      label: Text(
                        widget.notificationAccessGranted == true
                            ? 'Kelola Akses Notifikasi'
                            : 'Aktifkan Akses Notifikasi',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton(
                    tooltip: 'Periksa ulang status izin',
                    onPressed: widget.onRefreshStatus,
                    icon: const SolarIcon(
                      SolarIcons.refresh,
                      style: SolarIconStyle.linear,
                      size: 20,
                      color: AppTheme.primaryTeal,
                    ),
                  ),
                ],
              ),
              if (widget.pendingQueueCount > 0) ...[
                const SizedBox(height: 10),
                Material(
                  color: AppTheme.tealTint,
                  borderRadius: BorderRadius.circular(12),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: widget.onOpenOfflineQueue,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          const SolarIcon(
                            SolarIcons.clockCircle,
                            style: SolarIconStyle.boldDuotone,
                            size: 18,
                            color: AppTheme.primaryTeal,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '${widget.pendingQueueCount} antrean teks offline tertunda',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.primaryTeal,
                              ),
                            ),
                          ),
                          const Text(
                            'Inspeksi ›',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.primaryTeal,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              if (widget.nativeSupported &&
                  widget.notificationAccessGranted != true) ...[
                const SizedBox(height: 10),
                const Text(
                  'Tips Android 13+: Jika tombol akses notifikasi terkunci (abu-abu), buka Info Aplikasi Sakita -> menu titik tiga kanan atas -> "Izinkan setelan terbatas".',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.warningAmber,
                    height: 1.35,
                  ),
                ),
              ],
            ],
          ),
        ),

        // Card 2: Collapsible Paginated App Whitelist
        const SizedBox(height: _kSettingsCardGap),
        _SettingsCard(
          padding: EdgeInsets.zero,
          child: Theme(
            data: Theme.of(context).copyWith(
              dividerColor: Colors.transparent,
            ),
            child: ExpansionTile(
              key: const Key('whitelist_expansion_tile'),
              initiallyExpanded: _whitelistExpanded,
              onExpansionChanged: (expanded) {
                setState(() => _whitelistExpanded = expanded);
              },
              leading: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: AppTheme.tealTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                alignment: Alignment.center,
                child: const SolarIcon(
                  SolarIcons.checklist,
                  style: SolarIconStyle.boldDuotone,
                  color: AppTheme.primaryTeal,
                  size: 20,
                ),
              ),
              tilePadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 6,
              ),
              childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              title: const Text(
                'Whitelist Aplikasi',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
                  color: AppTheme.inkPrimary,
                ),
              ),
              subtitle: Text(
                '$activeBuiltInCount/${AppConstants.supportedFinancialApps.length} aktif${customPackages.isNotEmpty ? ' · +${customPackages.length} kustom' : ''}',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppTheme.inkSecondary,
                ),
              ),
              children: [
                if (_whitelistExpanded) ...[
                  // Category Filter Chips
                  Align(
                    alignment: Alignment.centerLeft,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final cat in const [
                            'Semua',
                            'E-Wallet',
                            'Bank',
                            'Digital',
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(cat),
                                selected: _selectedCategory == cat,
                                selectedColor: AppTheme.tealTint,
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: _selectedCategory == cat
                                      ? AppTheme.primaryTeal
                                      : AppTheme.inkSecondary,
                                ),
                                side: BorderSide(
                                  color: _selectedCategory == cat
                                      ? AppTheme.primaryTeal
                                      : AppTheme.coolBorder,
                                ),
                                onSelected: (_) {
                                  setState(() {
                                    _selectedCategory = cat;
                                    _currentPage = 1;
                                  });
                                },
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // Search field — ONLY mounted when expanded
                  TextField(
                    key: const Key('whitelist_search_field'),
                    controller: _searchController,
                    onChanged: (value) {
                      setState(() {
                        _searchQuery = value;
                        _currentPage = 1;
                      });
                    },
                    decoration: InputDecoration(
                      hintText: 'Cari bank atau e-wallet...',
                      isDense: true,
                      fillColor: AppTheme.mistCanvas,
                      prefixIcon: const Padding(
                        padding: EdgeInsets.all(11),
                        child: SolarIcon(
                          SolarIcons.magnifier,
                          style: SolarIconStyle.linear,
                          size: 16,
                          color: AppTheme.inkSecondary,
                        ),
                      ),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 17),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                  _currentPage = 1;
                                });
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 8),

                  if (widget.loadingWhitelist)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (pageItems.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 14),
                      child: Text(
                        'Aplikasi tidak ditemukan.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.inkSecondary,
                        ),
                      ),
                    )
                  else ...[
                    for (final item in pageItems)
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        activeTrackColor: AppTheme.primaryTeal,
                        title: Text(
                          item.displayName,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                        subtitle: Text(
                          item.isCustom
                              ? 'Aplikasi kustom'
                              : item.packageName,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppTheme.inkTertiary,
                          ),
                        ),
                        value: widget.whitelistedPackages.contains(
                          item.packageName,
                        ),
                        onChanged: (enabled) => widget.onTogglePackage(
                          item.packageName,
                          enabled,
                        ),
                      ),
                    if (totalPages > 1)
                      SakitaPaginationBar(
                        currentPage: safePage,
                        totalPages: totalPages,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        onPageChanged: (p) => setState(() => _currentPage = p),
                      ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      if (activeBuiltInCount <
                          AppConstants.supportedFinancialApps.length) ...[
                        TextButton(
                          onPressed: widget.onSelectAll,
                          child: const Text('Aktifkan Semua'),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: widget.onAddCustomPackage,
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                          ),
                          icon: const Icon(Icons.add_rounded, size: 17),
                          label: const Text(
                            'Tambah Package Aplikasi Lain',
                            style: TextStyle(fontSize: 12.5),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),

        // Card 3: Collapsible Live Diagnostics Panel
        if (widget.nativeSupported) ...[
          const SizedBox(height: _kSettingsCardGap),
          _SettingsCard(
            padding: EdgeInsets.zero,
            child: Theme(
              data: Theme.of(context).copyWith(
                dividerColor: Colors.transparent,
              ),
              child: ExpansionTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppTheme.tealTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: const SolarIcon(
                    SolarIcons.bugMinimalistic,
                    style: SolarIconStyle.boldDuotone,
                    color: AppTheme.primaryTeal,
                    size: 20,
                  ),
                ),
                tilePadding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                title: Text(
                  'Diagnostik Notifikasi (${widget.diagnosticLogs.length})',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                subtitle: const Text(
                  'Cek package ID asli & status tangkapan notifikasi terakhir',
                  style: TextStyle(
                    fontSize: 12,
                    color: AppTheme.inkSecondary,
                  ),
                ),
                children: [
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: widget.onRefreshStatus,
                        icon: const Icon(Icons.refresh_rounded, size: 15),
                        label: const Text('Muat Ulang'),
                      ),
                      const Spacer(),
                      if (widget.diagnosticLogs.isNotEmpty)
                        TextButton(
                          onPressed: widget.onClearDiagnostics,
                          child: const Text('Bersihkan'),
                        ),
                    ],
                  ),
                  if (widget.diagnosticLogs.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Belum ada notifikasi yang masuk ke listener. Jika baru update APK, matikan lalu nyalakan ulang Akses Notifikasi atau tekan Rebind.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.inkSecondary,
                          height: 1.4,
                        ),
                      ),
                    )
                  else
                    for (final entry in widget.diagnosticLogs.take(12))
                      _DiagnosticLogTile(
                        entry: entry,
                        alreadyWhitelisted: widget.whitelistedPackages.contains(
                          entry.packageName,
                        ),
                        onAddWhitelist: () =>
                            widget.onAddWhitelistFromLog(entry.packageName),
                      ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DiagnosticLogTile extends StatelessWidget {
  const _DiagnosticLogTile({
    required this.entry,
    required this.alreadyWhitelisted,
    required this.onAddWhitelist,
  });

  final NotificationDiagnosticEntry entry;
  final bool alreadyWhitelisted;
  final VoidCallback onAddWhitelist;

  Color get _statusColor {
    switch (entry.status) {
      case 'DISPATCHED':
      case 'QUEUED_BG':
        return AppTheme.incomeGreen;
      case 'NOT_WHITELISTED':
        return AppTheme.warningAmber;
      case 'BLOCKED_PRIVACY':
        return AppTheme.expenseRed;
      default:
        return AppTheme.inkSecondary;
    }
  }

  String get _statusLabel {
    switch (entry.status) {
      case 'DISPATCHED':
        return 'Dikirim ke AI';
      case 'QUEUED_BG':
        return 'Antre BG';
      case 'NOT_WHITELISTED':
        return 'Bukan Whitelist';
      case 'BLOCKED_PRIVACY':
        return 'Blokir Privasi';
      case 'SKIPPED_SUMMARY':
        return 'Group Summary';
      case 'SKIPPED_EMPTY':
        return 'Teks Kosong';
      default:
        return entry.status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final timeStr = entry.timestampMs > 0
        ? DateFormat('HH:mm:ss').format(
            DateTime.fromMillisecondsSinceEpoch(entry.timestampMs),
          )
        : '';

    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.cardSurface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.coolBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  entry.packageName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.inkPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                timeStr,
                style: const TextStyle(
                  fontSize: 10.5,
                  color: AppTheme.inkTertiary,
                  fontFeatures: AppTheme.tabularFigures,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              _StatusPill(label: _statusLabel, color: _statusColor),
              const Spacer(),
              if (entry.status == 'NOT_WHITELISTED' && !alreadyWhitelisted)
                TextButton(
                  onPressed: onAddWhitelist,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    '+ Whitelist',
                    style: TextStyle(fontSize: 11.5),
                  ),
                ),
            ],
          ),
          if (entry.preview.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              entry.preview,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 11,
                color: AppTheme.inkSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BatteryOptimizationSection extends StatelessWidget {
  const _BatteryOptimizationSection({
    required this.nativeSupported,
    required this.loadingNative,
    required this.ignoringBatteryOptimizations,
    required this.manufacturer,
    required this.brand,
    required this.model,
    required this.onRequestIgnoreBattery,
  });

  final bool nativeSupported;
  final bool loadingNative;
  final bool? ignoringBatteryOptimizations;
  final String? manufacturer;
  final String? brand;
  final String? model;
  final VoidCallback onRequestIgnoreBattery;

  ({String oemName, String guidance}) _oemGuidance() {
    final combined = '${manufacturer ?? ''} ${brand ?? ''}'.toLowerCase();
    if (combined.contains('xiaomi') ||
        combined.contains('redmi') ||
        combined.contains('poco')) {
      return (
        oemName: 'Xiaomi / MIUI / HyperOS',
        guidance:
            '1. Buka Info Aplikasi Sakita -> Penghemat Baterai -> pilih "Tanpa pembatasan".\n'
            '2. Aktifkan "Autostart / Mulai otomatis" agar listener tidak mati saat layar terkunci.\n'
            '3. Kunci Sakita di layar Recent Apps (ikon gembok).',
      );
    }
    if (combined.contains('oppo') || combined.contains('realme')) {
      return (
        oemName: 'OPPO / Realme (ColorOS)',
        guidance:
            '1. Buka Info Aplikasi Sakita -> Penggunaan Baterai -> aktifkan "Izinkan aktivitas latar belakang" & "Izinkan peluncuran otomatis".\n'
            '2. Kunci Sakita di layar Recent Apps.',
      );
    }
    if (combined.contains('vivo') || combined.contains('iqoo')) {
      return (
        oemName: 'Vivo / iQOO (Funtouch OS)',
        guidance:
            '1. Buka Pengaturan -> Baterai -> Konsumsi daya latar belakang tinggi -> izinkan Sakita.\n'
            '2. Buka iManager -> Pengelola Aplikasi -> Autostart -> aktifkan Sakita.',
      );
    }
    return (
      oemName: manufacturer?.isNotEmpty == true
          ? manufacturer!
          : 'Android Standar',
      guidance:
          'Kecualikan Sakita dari pengoptimalan baterai sistem agar Android tidak mematikan Notification Listener saat Doze Mode.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = _oemGuidance();
    final deviceLabel = [
      if (manufacturer?.isNotEmpty == true) manufacturer!,
      if (model?.isNotEmpty == true) model!,
    ].join(' ');

    final String statusLabel;
    final Color statusColor;
    if (loadingNative) {
      statusLabel = 'Memeriksa...';
      statusColor = AppTheme.inkSecondary;
    } else if (!nativeSupported || ignoringBatteryOptimizations == null) {
      statusLabel = 'Khusus Android';
      statusColor = AppTheme.inkSecondary;
    } else if (ignoringBatteryOptimizations!) {
      statusLabel = 'Dikecualikan';
      statusColor = AppTheme.incomeGreen;
    } else {
      statusLabel = 'Dibatasi';
      statusColor = AppTheme.warningAmber;
    }

    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionCardHeader(
            iconName: SolarIcons.batteryCharge,
            title: 'Optimasi Baterai OEM',
            subtitle: deviceLabel.isNotEmpty
                ? 'Perangkat terdeteksi: $deviceLabel'
                : 'Menjaga listener notifikasi tetap aktif di latar belakang.',
            trailing: _StatusPill(label: statusLabel, color: statusColor),
          ),
          const SizedBox(height: 12),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppTheme.mistCanvas,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.coolBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Panduan ${info.oemName}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  info.guidance,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppTheme.inkSecondary,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: onRequestIgnoreBattery,
              icon: const SolarIcon(
                SolarIcons.bolt,
                style: SolarIconStyle.boldDuotone,
                size: 17,
                color: AppTheme.primaryTeal,
              ),
              label: Text(
                ignoringBatteryOptimizations == true
                    ? 'Pengoptimalan Baterai Sudah Nonaktif'
                    : 'Matikan Pembatasan Baterai',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BackupSection extends StatelessWidget {
  const _BackupSection({
    required this.busy,
    required this.onExportJson,
    required this.onExportCsv,
    required this.onImportBackup,
  });

  final bool busy;
  final VoidCallback onExportJson;
  final VoidCallback onExportCsv;
  final VoidCallback onImportBackup;

  @override
  Widget build(BuildContext context) {
    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionCardHeader(
            iconName: SolarIcons.cloudUpload,
            title: 'Backup & Restore Mandiri',
            subtitle:
                'Ekspor snapshot penuh (JSON) atau riwayat transaksi (CSV) secara lokal.',
          ),
          const SizedBox(height: 14),
          if (busy)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(),
            ),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : onExportJson,
                  icon: const SolarIcon(
                    SolarIcons.download,
                    style: SolarIconStyle.boldDuotone,
                    size: 17,
                    color: Colors.white,
                  ),
                  label: const Text('Export JSON'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: busy ? null : onExportCsv,
                  icon: const SolarIcon(
                    SolarIcons.download,
                    style: SolarIconStyle.linear,
                    size: 17,
                    color: AppTheme.primaryTeal,
                  ),
                  label: const Text('Export CSV'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: busy ? null : onImportBackup,
              icon: const SolarIcon(
                SolarIcons.upload,
                style: SolarIconStyle.linear,
                size: 17,
                color: AppTheme.primaryTeal,
              ),
              label: const Text('Import Backup (JSON / CSV)'),
            ),
          ),
        ],
      ),
    );
  }
}

class _AppUpdateSection extends StatelessWidget {
  const _AppUpdateSection({
    required this.installedVersion,
    required this.checking,
    required this.latestInfo,
    required this.onCheckUpdate,
    required this.onOpenUpdateSheet,
  });

  final String installedVersion;
  final bool checking;
  final AppUpdateInfo? latestInfo;
  final VoidCallback onCheckUpdate;
  final VoidCallback onOpenUpdateSheet;

  @override
  Widget build(BuildContext context) {
    final hasUpdate = latestInfo?.hasUpdate ?? false;
    return _SettingsCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _SectionCardHeader(
            iconName: SolarIcons.cloudDownload,
            title: 'Pembaruan Aplikasi',
            subtitle: hasUpdate
                ? 'Versi v${latestInfo!.latestVersion} tersedia untuk diunduh.'
                : 'Versi terpasang v$installedVersion · Cek rilis terbaru dari GitHub.',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: hasUpdate ? AppTheme.warningTint : AppTheme.tealTint,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                hasUpdate ? 'Baru' : 'v$installedVersion',
                style: AppTheme.numericStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: hasUpdate
                      ? AppTheme.warningAmber
                      : AppTheme.primaryTeal,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          if (hasUpdate)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: onOpenUpdateSheet,
                icon: const SolarIcon(
                  SolarIcons.download,
                  style: SolarIconStyle.boldDuotone,
                  size: 18,
                  color: Colors.white,
                ),
                label: Text('Update ke v${latestInfo!.latestVersion}'),
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: checking ? null : onCheckUpdate,
                icon: checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const SolarIcon(
                        SolarIcons.refresh,
                        style: SolarIconStyle.linear,
                        size: 17,
                        color: AppTheme.primaryTeal,
                      ),
                label: Text(checking ? 'Memeriksa...' : 'Cek Update'),
              ),
            ),
        ],
      ),
    );
  }
}
