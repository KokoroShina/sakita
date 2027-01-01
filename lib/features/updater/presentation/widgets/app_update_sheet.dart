import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/app_update_service.dart';

Future<void> showAppUpdateSheet(
  BuildContext context, {
  required AppUpdateInfo info,
  required AppUpdateService service,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => _AppUpdateSheetBody(
      info: info,
      service: service,
    ),
  );
}

class _AppUpdateSheetBody extends StatefulWidget {
  const _AppUpdateSheetBody({
    required this.info,
    required this.service,
  });

  final AppUpdateInfo info;
  final AppUpdateService service;

  @override
  State<_AppUpdateSheetBody> createState() => _AppUpdateSheetBodyState();
}

class _AppUpdateSheetBodyState extends State<_AppUpdateSheetBody> {
  bool _downloading = false;
  bool _needsInstallPermission = false;
  double _progress = 0;
  String? _downloadedPath;
  String? _errorMessage;
  CancelToken? _cancelToken;

  @override
  void dispose() {
    _cancelToken?.cancel('sheet_closed');
    super.dispose();
  }

  Future<void> _startDownloadAndInstall() async {
    final url = widget.info.apkDownloadUrl;
    if (url == null || url.isEmpty) {
      setState(() => _errorMessage = 'File APK tidak ditemukan pada rilis ini.');
      return;
    }

    if (_downloadedPath != null) {
      await _triggerInstall(_downloadedPath!);
      return;
    }

    final token = CancelToken();
    setState(() {
      _downloading = true;
      _progress = 0;
      _errorMessage = null;
      _needsInstallPermission = false;
      _cancelToken = token;
    });

    try {
      final path = await widget.service.downloadApk(
        url,
        cancelToken: token,
        onProgress: (value) {
          if (mounted) {
            setState(() => _progress = value);
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _progress = 1.0;
        _downloadedPath = path;
      });
      await _triggerInstall(path);
    } on AppUpdateException catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _errorMessage = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _errorMessage = 'Gagal mengunduh update: $e';
      });
    }
  }

  Future<void> _triggerInstall(String path) async {
    final allowed = await widget.service.canRequestPackageInstalls();
    if (!mounted) return;
    if (!allowed) {
      setState(() {
        _needsInstallPermission = true;
        _errorMessage =
            'Aktifkan izin "Install aplikasi tak dikenal" untuk Sakita sekali saja, lalu ketuk Pasang Update.';
      });
      return;
    }

    try {
      setState(() {
        _needsInstallPermission = false;
        _errorMessage = null;
      });
      await widget.service.installApk(path);
    } on AppUpdateException catch (e) {
      if (!mounted) return;
      setState(() => _errorMessage = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.info;
    final notes = info.releaseNotes.isEmpty
        ? 'Perbaikan stabilitas, performa, dan tampilan terbaru untuk Sakita.'
        : info.releaseNotes;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppTheme.tealTint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Center(
                  child: SolarIcon(
                    SolarIcons.cloudDownload,
                    style: SolarIconStyle.boldDuotone,
                    size: 24,
                    color: AppTheme.primaryTeal,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Pembaruan Tersedia',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'v${info.currentVersion} → v${info.latestVersion}'
                      '${info.formattedSize.isNotEmpty ? ' · ${info.formattedSize}' : ''}',
                      style: AppTheme.numericStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.primaryTeal,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 190),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppTheme.mutedSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.coolBorder),
            ),
            child: SingleChildScrollView(
              child: Text(
                notes,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: AppTheme.inkPrimary,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'Data saldo, dompet, transaksi, dan API Key tetap aman tersimpan saat update.',
            style: TextStyle(
              fontSize: 12,
              color: AppTheme.inkSecondary,
            ),
          ),
          if (_downloading) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: _progress > 0 ? _progress : null,
                minHeight: 8,
                backgroundColor: AppTheme.tealTint,
                valueColor: const AlwaysStoppedAnimation<Color>(
                  AppTheme.primaryTeal,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _progress > 0
                      ? 'Mengunduh APK... ${(_progress * 100).toStringAsFixed(0)}%'
                      : 'Menyiapkan unduhan...',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                TextButton(
                  onPressed: () {
                    _cancelToken?.cancel('user_cancelled');
                  },
                  child: const Text('Batal'),
                ),
              ],
            ),
          ],
          if (_errorMessage != null) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _needsInstallPermission
                    ? AppTheme.warningTint
                    : AppTheme.expenseTint,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _errorMessage!,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: _needsInstallPermission
                      ? AppTheme.warningAmber
                      : AppTheme.expenseRed,
                ),
              ),
            ),
          ],
          const SizedBox(height: 18),
          if (_needsInstallPermission) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  await widget.service.openUnknownAppSourcesSettings();
                },
                icon: const SolarIcon(
                  SolarIcons.settings,
                  style: SolarIconStyle.boldDuotone,
                  size: 18,
                  color: AppTheme.primaryTeal,
                ),
                label: const Text('Izinkan Install Aplikasi'),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _downloading
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: const Text('Nanti'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: _downloading ? null : _startDownloadAndInstall,
                  icon: const SolarIcon(
                    SolarIcons.download,
                    style: SolarIconStyle.boldDuotone,
                    size: 18,
                    color: Colors.white,
                  ),
                  label: Text(
                    _downloadedPath != null
                        ? 'Pasang Update'
                        : 'Download & Update',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
