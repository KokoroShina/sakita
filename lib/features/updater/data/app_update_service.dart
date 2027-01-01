import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppUpdateException implements Exception {
  final String message;

  const AppUpdateException(this.message);

  @override
  String toString() => message;
}

class AppUpdateInfo {
  final String currentVersion;
  final String latestVersion;
  final String tagName;
  final String releaseNotes;
  final String? apkDownloadUrl;
  final String? apkFileName;
  final int? apkSizeBytes;
  final String? htmlUrl;

  const AppUpdateInfo({
    required this.currentVersion,
    required this.latestVersion,
    required this.tagName,
    required this.releaseNotes,
    required this.apkDownloadUrl,
    required this.apkFileName,
    required this.apkSizeBytes,
    required this.htmlUrl,
  });

  bool get hasUpdate =>
      AppUpdateService.compareSemver(latestVersion, currentVersion) > 0 &&
      apkDownloadUrl != null &&
      apkDownloadUrl!.isNotEmpty;

  String get formattedSize {
    final bytes = apkSizeBytes;
    if (bytes == null || bytes <= 0) return '';
    final mb = bytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} MB';
  }
}

class AppUpdateService {
  static const String githubOwner = 'KokoroShina';
  static const String githubRepo = 'sakita';
  static const String fallbackVersion = '1.0.0';
  static const String lastAutoCheckPrefKey = 'app_update_last_auto_check_ms_v1';
  static const Duration autoCheckInterval = Duration(hours: 24);

  static const MethodChannel _channel = MethodChannel(
    'com.example.sakita/app_updater',
  );

  final Dio _dio;
  final Future<String> Function()? versionReader;

  AppUpdateService({
    Dio? dio,
    this.versionReader,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 15),
               headers: const {
                 'Accept': 'application/vnd.github+json',
                 'User-Agent': 'Sakita-Android-App',
               },
             ),
           );

  static String get latestReleaseEndpoint =>
      'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  /// Strips leading 'v'/'V', '+build', and '-prerelease', returning numeric parts.
  static List<int> parseSemverParts(String raw) {
    var cleaned = raw.trim();
    if (cleaned.startsWith('v') || cleaned.startsWith('V')) {
      cleaned = cleaned.substring(1);
    }
    final plusIdx = cleaned.indexOf('+');
    if (plusIdx >= 0) cleaned = cleaned.substring(0, plusIdx);
    final dashIdx = cleaned.indexOf('-');
    if (dashIdx >= 0) cleaned = cleaned.substring(0, dashIdx);

    final parts = cleaned.split('.');
    return [
      for (var i = 0; i < 3; i++)
        i < parts.length ? (int.tryParse(parts[i].trim()) ?? 0) : 0,
    ];
  }

  /// Compares two semantic version strings (e.g. 'v1.2.0' vs '1.10.0').
  /// Returns 1 if a > b, -1 if a < b, 0 if equal.
  static int compareSemver(String a, String b) {
    final pa = parseSemverParts(a);
    final pb = parseSemverParts(b);
    for (var i = 0; i < 3; i++) {
      if (pa[i] != pb[i]) {
        return pa[i] > pb[i] ? 1 : -1;
      }
    }
    return 0;
  }

  Future<String> getInstalledVersion() async {
    if (versionReader != null) return versionReader!();
    try {
      final raw = await _channel.invokeMethod<dynamic>('getAppVersion');
      if (raw is Map) {
        final name = raw['versionName']?.toString().trim();
        if (name != null && name.isNotEmpty) return name;
      }
    } on MissingPluginException {
      // Running in unit/widget tests or unsupported platform.
    } on PlatformException {
      // Ignore and use fallback.
    }
    return fallbackVersion;
  }

  Future<AppUpdateInfo> checkForUpdate() async {
    final currentVersion = await getInstalledVersion();
    try {
      final response = await _dio.get<dynamic>(latestReleaseEndpoint);
      final data = response.data;
      if (data is! Map<String, dynamic>) {
        throw const AppUpdateException(
          'Respon server rilis GitHub tidak valid.',
        );
      }
      return parseReleasePayload(data, currentVersion: currentVersion);
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 404) {
        throw const AppUpdateException(
          'Belum ada rilis APK yang dipublikasikan di GitHub.',
        );
      }
      if (status == 403) {
        throw const AppUpdateException(
          'Batas permintaan GitHub tercapai. Coba lagi beberapa menit lagi.',
        );
      }
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout ||
          e.type == DioExceptionType.receiveTimeout) {
        throw const AppUpdateException(
          'Tidak dapat terhubung ke internet. Periksa koneksimu lalu coba lagi.',
        );
      }
      throw AppUpdateException(
        'Gagal mengecek pembaruan (${status ?? e.type.name}).',
      );
    }
  }

  static AppUpdateInfo parseReleasePayload(
    Map<String, dynamic> data, {
    required String currentVersion,
  }) {
    final tagName = (data['tag_name']?.toString() ?? '').trim();
    if (tagName.isEmpty) {
      throw const AppUpdateException('Tag versi rilis tidak ditemukan.');
    }
    final latestVersion = tagName.startsWith('v') || tagName.startsWith('V')
        ? tagName.substring(1)
        : tagName;
    final notes = (data['body']?.toString() ?? '').trim();
    final htmlUrl = data['html_url']?.toString();

    String? apkUrl;
    String? apkName;
    int? apkSize;
    final assets = data['assets'];
    if (assets is List) {
      for (final asset in assets) {
        if (asset is Map) {
          final name = asset['name']?.toString() ?? '';
          final url = asset['browser_download_url']?.toString() ?? '';
          if (name.toLowerCase().endsWith('.apk') && url.isNotEmpty) {
            apkName = name;
            apkUrl = url;
            final sizeVal = asset['size'];
            if (sizeVal is int) {
              apkSize = sizeVal;
            } else if (sizeVal is num) {
              apkSize = sizeVal.toInt();
            }
            break;
          }
        }
      }
    }

    return AppUpdateInfo(
      currentVersion: currentVersion,
      latestVersion: latestVersion,
      tagName: tagName,
      releaseNotes: notes,
      apkDownloadUrl: apkUrl,
      apkFileName: apkName,
      apkSizeBytes: apkSize,
      htmlUrl: htmlUrl,
    );
  }

  Future<bool> shouldRunAutoCheck() async {
    final prefs = await SharedPreferences.getInstance();
    final lastMs = prefs.getInt(lastAutoCheckPrefKey) ?? 0;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return (nowMs - lastMs) >= autoCheckInterval.inMilliseconds;
  }

  Future<void> markAutoCheckNow() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      lastAutoCheckPrefKey,
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<String> downloadApk(
    String downloadUrl, {
    required ValueChanged<double> onProgress,
    CancelToken? cancelToken,
  }) async {
    final cacheDir = await getTemporaryDirectory();
    final updatesDir = Directory('${cacheDir.path}/updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    }
    final targetPath = '${updatesDir.path}/sakita-update.apk';
    final targetFile = File(targetPath);
    if (await targetFile.exists()) {
      await targetFile.delete();
    }

    try {
      await _dio.download(
        downloadUrl,
        targetPath,
        cancelToken: cancelToken,
        options: Options(
          receiveTimeout: const Duration(minutes: 5),
          followRedirects: true,
          headers: const {'Accept': 'application/octet-stream'},
        ),
        onReceiveProgress: (received, total) {
          if (total > 0) {
            onProgress((received / total).clamp(0.0, 1.0));
          }
        },
      );
      return targetPath;
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) {
        throw const AppUpdateException('Unduhan dibatalkan.');
      }
      throw const AppUpdateException(
        'Gagal mengunduh file update. Periksa internetmu dan coba lagi.',
      );
    }
  }

  Future<bool> canRequestPackageInstalls() async {
    try {
      final allowed = await _channel.invokeMethod<bool>(
        'canRequestPackageInstalls',
      );
      return allowed ?? true;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> openUnknownAppSourcesSettings() async {
    try {
      await _channel.invokeMethod<bool>('openUnknownAppSourcesSettings');
    } on MissingPluginException {
      // No-op in non-Android test environments.
    }
  }

  Future<void> installApk(String filePath) async {
    try {
      await _channel.invokeMethod<bool>('installApk', {'path': filePath});
    } on MissingPluginException {
      throw const AppUpdateException(
        'Instalasi APK otomatis hanya tersedia di perangkat Android.',
      );
    } on PlatformException catch (e) {
      throw AppUpdateException(
        e.message ?? 'Gagal membuka installer Android.',
      );
    }
  }
}
