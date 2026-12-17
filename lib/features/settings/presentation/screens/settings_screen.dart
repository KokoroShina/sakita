import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/models/monthly_budget.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../analytics/domain/finance_metrics_calculator.dart';
import '../../../analytics/presentation/analytics_formatters.dart';
import '../../../analytics/presentation/providers/analytics_providers.dart';
import '../../../analytics/presentation/widgets/monthly_budget_dialog.dart';
import '../../data/backup_service.dart';

/// Layar Pengaturan MVP Sakita:
/// 1. Gemini API Key (BYOK terenkripsi)
/// 2. Target Anggaran & Pengeluaran Tetap Bulanan
/// 3. Otomatisasi Notifikasi & Whitelist Aplikasi Keuangan
/// 4. Mitigasi Penghemat Baterai OEM
/// 5. Backup & Restore Mandiri (JSON & CSV)
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _channel = MethodChannel(
    AppConstants.notificationMethodChannel,
  );

  final TextEditingController _apiKeyController = TextEditingController();
  bool _loadingKey = true;
  bool _savingKey = false;
  bool _hasApiKey = false;
  bool _obscureApiKey = true;

  Set<String> _whitelistedPackages = AppConstants.defaultWhitelistedPackages
      .toSet();
  bool _loadingWhitelist = true;

  bool? _notificationAccessGranted;
  bool? _ignoringBatteryOptimizations;
  String? _manufacturer;
  String? _brand;
  String? _model;
  bool _nativeSupported = true;
  bool _loadingNative = true;

  bool _backupBusy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadInitialData();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
      _loadWhitelistedPackages(),
      _refreshNativeStatus(),
    ]);
  }

  Future<void> _loadApiKey() async {
    try {
      final key = await ref.read(secureStorageServiceProvider).getGeminiApiKey();
      if (!mounted) return;
      setState(() {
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

  Future<void> _saveApiKey() async {
    final trimmed = _apiKeyController.text.trim();
    if (trimmed.isEmpty) {
      _showSnackBar('Masukkan Gemini API Key terlebih dahulu.', isError: true);
      return;
    }

    setState(() => _savingKey = true);
    try {
      await ref.read(secureStorageServiceProvider).saveGeminiApiKey(trimmed);
      if (!mounted) return;
      setState(() {
        _hasApiKey = true;
        _savingKey = false;
      });
      _showSnackBar('Gemini API Key berhasil disimpan terenkripsi.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingKey = false);
      _showSnackBar('Gagal menyimpan API Key: $e', isError: true);
    }
  }

  Future<void> _clearApiKey() async {
    setState(() => _savingKey = true);
    try {
      await ref.read(secureStorageServiceProvider).clearGeminiApiKey();
      if (!mounted) return;
      _apiKeyController.clear();
      setState(() {
        _hasApiKey = false;
        _savingKey = false;
      });
      _showSnackBar('Gemini API Key telah dihapus.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _savingKey = false);
      _showSnackBar('Gagal menghapus API Key: $e', isError: true);
    }
  }

  Future<void> _loadWhitelistedPackages() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getStringList(AppConstants.whitelistedPackagesPrefKey);
      final packages = saved != null
          ? saved.toSet()
          : AppConstants.defaultWhitelistedPackages.toSet();
      if (!mounted) return;
      setState(() {
        _whitelistedPackages = packages;
        _loadingWhitelist = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingWhitelist = false);
    }
  }

  Future<void> _saveWhitelistedPackages(Set<String> updated) async {
    setState(() => _whitelistedPackages = updated);
    final ordered = [
      for (final app in AppConstants.supportedFinancialApps)
        if (updated.contains(app.packageName)) app.packageName,
    ];

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
        AppConstants.whitelistedPackagesPrefKey,
        ordered,
      );
    } catch (e) {
      if (mounted) {
        _showSnackBar('Gagal menyimpan preferensi whitelist: $e', isError: true);
      }
      return;
    }

    try {
      await _channel.invokeMethod<void>('setWhitelistedPackages', {
        'packages': ordered,
      });
    } on MissingPluginException {
      // Aman di non-Android/desktop/test.
    } on PlatformException catch (e) {
      if (mounted) {
        _showSnackBar(
          'Whitelist tersimpan lokal, gagal sinkron native: ${e.message}',
        );
      }
    }
  }

  Future<void> _refreshNativeStatus() async {
    if (mounted) {
      setState(() => _loadingNative = true);
    }

    bool? notificationGranted;
    bool? batteryIgnored;
    String? manufacturer;
    String? brand;
    String? model;
    var nativeSupported = true;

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
        batteryIgnored = await _channel.invokeMethod<bool>(
          'isIgnoringBatteryOptimizations',
        );
      } on MissingPluginException {
        nativeSupported = false;
      } on PlatformException {
        batteryIgnored = null;
      }
    }

    if (nativeSupported) {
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
    }

    if (!mounted) return;
    setState(() {
      _nativeSupported = nativeSupported;
      _notificationAccessGranted = notificationGranted;
      _ignoringBatteryOptimizations = batteryIgnored;
      _manufacturer = manufacturer;
      _brand = brand;
      _model = model;
      _loadingNative = false;
    });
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
          backgroundColor: isError ? Theme.of(context).colorScheme.error : null,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final now = ref.watch(analyticsClockProvider)();
    final budgetAsync = ref.watch(currentMonthlyBudgetProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          _ApiKeySection(
            controller: _apiKeyController,
            loading: _loadingKey,
            saving: _savingKey,
            hasApiKey: _hasApiKey,
            obscureKey: _obscureApiKey,
            onToggleObscure: () {
              setState(() => _obscureApiKey = !_obscureApiKey);
            },
            onSave: _saveApiKey,
            onClear: _clearApiKey,
          ),
          const SizedBox(height: 12),
          _BudgetSection(
            referenceDate: now,
            budgetAsync: budgetAsync,
            onConfigure: _configureBudget,
          ),
          const SizedBox(height: 12),
          _NotificationWhitelistSection(
            nativeSupported: _nativeSupported,
            loadingNative: _loadingNative,
            notificationAccessGranted: _notificationAccessGranted,
            loadingWhitelist: _loadingWhitelist,
            whitelistedPackages: _whitelistedPackages,
            onOpenNotificationSettings: _openNotificationAccessSettings,
            onRefreshStatus: _refreshNativeStatus,
            onTogglePackage: (pkg, enabled) {
              final next = Set<String>.from(_whitelistedPackages);
              if (enabled) {
                next.add(pkg);
              } else {
                next.remove(pkg);
              }
              _saveWhitelistedPackages(next);
            },
            onSelectAll: () {
              _saveWhitelistedPackages(
                AppConstants.defaultWhitelistedPackages.toSet(),
              );
            },
          ),
          const SizedBox(height: 12),
          _BatteryOptimizationSection(
            nativeSupported: _nativeSupported,
            loadingNative: _loadingNative,
            ignoringBatteryOptimizations: _ignoringBatteryOptimizations,
            manufacturer: _manufacturer,
            brand: _brand,
            model: _model,
            onRequestIgnoreBattery: _requestIgnoreBatteryOptimizations,
          ),
          const SizedBox(height: 12),
          _BackupSection(
            busy: _backupBusy,
            onExportJson: () => _exportBackup(asCsv: false),
            onExportCsv: () => _exportBackup(asCsv: true),
            onImportBackup: _importBackup,
          ),
        ],
      ),
    );
  }
}

class _SectionCardHeader extends StatelessWidget {
  const _SectionCardHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: theme.colorScheme.primary, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: theme.textTheme.bodySmall),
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
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ApiKeySection extends StatelessWidget {
  const _ApiKeySection({
    required this.controller,
    required this.loading,
    required this.saving,
    required this.hasApiKey,
    required this.obscureKey,
    required this.onToggleObscure,
    required this.onSave,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool loading;
  final bool saving;
  final bool hasApiKey;
  final bool obscureKey;
  final VoidCallback onToggleObscure;
  final VoidCallback onSave;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    const activeColor = Color(0xFF10B981);
    const missingColor = Color(0xFFF59E0B);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionCardHeader(
              icon: Icons.key_rounded,
              title: 'Gemini API Key (BYOK)',
              subtitle:
                  'Disimpan terenkripsi di perangkat untuk parsing AI teks & notifikasi.',
              trailing: _StatusPill(
                label: hasApiKey ? 'Aktif' : 'Belum diatur',
                color: hasApiKey ? activeColor : missingColor,
              ),
            ),
            const SizedBox(height: 14),
            if (loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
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
                  labelText: 'API Key Google Gemini',
                  hintText: 'AIza...',
                  border: const OutlineInputBorder(),
                  suffixIcon: IconButton(
                    tooltip: obscureKey ? 'Tampilkan key' : 'Sembunyikan key',
                    icon: Icon(
                      obscureKey
                          ? Icons.visibility_rounded
                          : Icons.visibility_off_rounded,
                    ),
                    onPressed: onToggleObscure,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: saving ? null : onSave,
                      icon: const Icon(Icons.save_rounded),
                      label: const Text('Simpan API Key'),
                    ),
                  ),
                  if (hasApiKey) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: saving ? null : onClear,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Hapus'),
                    ),
                  ],
                ],
              ),
            ],
          ],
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
    final theme = Theme.of(context);
    final yearMonth = FinanceMetricsCalculator.formatYearMonth(referenceDate);
    final monthLabel = AnalyticsFormatters.yearMonthLabel(yearMonth);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionCardHeader(
              icon: Icons.flag_rounded,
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
                    style: theme.textTheme.bodyMedium,
                  );
                }
                final flexible = budget.totalLimit - budget.fixedExpenses;
                return Column(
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
                    _KeyValueRow(
                      label: 'Anggaran Fleksibel',
                      value: CurrencyFormatter.formatRupiah(flexible),
                      bold: true,
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: onConfigure,
                icon: const Icon(Icons.tune_rounded),
                label: const Text('Atur Target Anggaran'),
              ),
            ),
          ],
        ),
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
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _NotificationWhitelistSection extends StatelessWidget {
  const _NotificationWhitelistSection({
    required this.nativeSupported,
    required this.loadingNative,
    required this.notificationAccessGranted,
    required this.loadingWhitelist,
    required this.whitelistedPackages,
    required this.onOpenNotificationSettings,
    required this.onRefreshStatus,
    required this.onTogglePackage,
    required this.onSelectAll,
  });

  final bool nativeSupported;
  final bool loadingNative;
  final bool? notificationAccessGranted;
  final bool loadingWhitelist;
  final Set<String> whitelistedPackages;
  final VoidCallback onOpenNotificationSettings;
  final VoidCallback onRefreshStatus;
  final void Function(String packageName, bool enabled) onTogglePackage;
  final VoidCallback onSelectAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const activeColor = Color(0xFF10B981);
    const warningColor = Color(0xFFF59E0B);
    const neutralColor = Color(0xFF64748B);

    final String statusLabel;
    final Color statusColor;
    if (loadingNative) {
      statusLabel = 'Memeriksa...';
      statusColor = neutralColor;
    } else if (!nativeSupported || notificationAccessGranted == null) {
      statusLabel = 'Khusus Android';
      statusColor = neutralColor;
    } else if (notificationAccessGranted!) {
      statusLabel = 'Izin Aktif';
      statusColor = activeColor;
    } else {
      statusLabel = 'Belum Diizinkan';
      statusColor = warningColor;
    }

    final activeCount = AppConstants.supportedFinancialApps
        .where((app) => whitelistedPackages.contains(app.packageName))
        .length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionCardHeader(
              icon: Icons.notifications_active_rounded,
              title: 'Otomatisasi Notifikasi',
              subtitle:
                  'Hanya membaca notifikasi dari aplikasi finansial yang dicentang.',
              trailing: _StatusPill(label: statusLabel, color: statusColor),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: onOpenNotificationSettings,
                    icon: const Icon(Icons.settings_applications_rounded),
                    label: Text(
                      notificationAccessGranted == true
                          ? 'Kelola Akses Notifikasi'
                          : 'Aktifkan Akses Notifikasi',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Periksa ulang status izin',
                  onPressed: onRefreshStatus,
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
            const Divider(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Whitelist Aplikasi ($activeCount/${AppConstants.supportedFinancialApps.length})',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (activeCount < AppConstants.supportedFinancialApps.length)
                  TextButton(
                    onPressed: onSelectAll,
                    child: const Text('Aktifkan Semua'),
                  ),
              ],
            ),
            if (loadingWhitelist)
              const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              )
            else
              for (final app in AppConstants.supportedFinancialApps)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(app.displayName),
                  subtitle: Text(
                    app.packageName,
                    style: theme.textTheme.labelSmall,
                  ),
                  value: whitelistedPackages.contains(app.packageName),
                  onChanged: (enabled) =>
                      onTogglePackage(app.packageName, enabled),
                ),
          ],
        ),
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
    final theme = Theme.of(context);
    const activeColor = Color(0xFF10B981);
    const warningColor = Color(0xFFF59E0B);
    const neutralColor = Color(0xFF64748B);

    final info = _oemGuidance();
    final deviceLabel = [
      if (manufacturer?.isNotEmpty == true) manufacturer!,
      if (model?.isNotEmpty == true) model!,
    ].join(' ');

    final String statusLabel;
    final Color statusColor;
    if (loadingNative) {
      statusLabel = 'Memeriksa...';
      statusColor = neutralColor;
    } else if (!nativeSupported || ignoringBatteryOptimizations == null) {
      statusLabel = 'Khusus Android';
      statusColor = neutralColor;
    } else if (ignoringBatteryOptimizations!) {
      statusLabel = 'Dikecualikan';
      statusColor = activeColor;
    } else {
      statusLabel = 'Dibatasi';
      statusColor = warningColor;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _SectionCardHeader(
              icon: Icons.battery_saver_rounded,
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
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.5,
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Panduan ${info.oemName}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(info.guidance, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: onRequestIgnoreBattery,
                icon: const Icon(Icons.bolt_rounded),
                label: Text(
                  ignoringBatteryOptimizations == true
                      ? 'Pengoptimalan Baterai Sudah Nonaktif'
                      : 'Matikan Pembatasan Baterai',
                ),
              ),
            ),
          ],
        ),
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _SectionCardHeader(
              icon: Icons.backup_rounded,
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
                    icon: const Icon(Icons.data_object_rounded),
                    label: const Text('Export JSON'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton.tonalIcon(
                    onPressed: busy ? null : onExportCsv,
                    icon: const Icon(Icons.table_chart_rounded),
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
                icon: const Icon(Icons.restore_rounded),
                label: const Text('Import Backup (JSON / CSV)'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
