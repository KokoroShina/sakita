import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakita/features/updater/data/app_update_service.dart';

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

void main() {
  group('AppUpdateService.compareSemver', () {
    test('compares standard and v-prefixed semantic versions accurately', () {
      expect(AppUpdateService.compareSemver('v1.0.1', '1.0.0'), 1);
      expect(AppUpdateService.compareSemver('1.10.0', '1.2.0'), 1);
      expect(AppUpdateService.compareSemver('2.0.0', '1.9.9'), 1);
      expect(AppUpdateService.compareSemver('v1.0.0+1', '1.0.0'), 0);
      expect(AppUpdateService.compareSemver('1.0.0', 'v1.0.1'), -1);
      expect(AppUpdateService.compareSemver('v1.0.0-beta', '1.0.0'), 0);
    });
  });

  group('AppUpdateService.checkForUpdate', () {
    test('detects available APK update from GitHub latest release JSON', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        expect(options.uri.toString(), AppUpdateService.latestReleaseEndpoint);
        return ResponseBody.fromString(
          '''
          {
            "tag_name": "v1.1.0",
            "body": "- Fitur baru\\n- Perbaikan bug",
            "html_url": "https://github.com/KokoroShina/sakita/releases/tag/v1.1.0",
            "assets": [
              {
                "name": "sakita-v1.1.0.apk",
                "size": 68157440,
                "browser_download_url": "https://github.com/KokoroShina/sakita/releases/download/v1.1.0/sakita-v1.1.0.apk"
              }
            ]
          }
          ''',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = AppUpdateService(
        dio: dio,
        versionReader: () async => '1.0.0',
      );
      final info = await service.checkForUpdate();

      expect(info.hasUpdate, isTrue);
      expect(info.currentVersion, '1.0.0');
      expect(info.latestVersion, '1.1.0');
      expect(info.apkFileName, 'sakita-v1.1.0.apk');
      expect(info.formattedSize, '65.0 MB');
      expect(info.releaseNotes, contains('Fitur baru'));
    });

    test('returns hasUpdate=false when already on latest version', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        return ResponseBody.fromString(
          '''
          {
            "tag_name": "v1.0.0",
            "body": "Initial release",
            "assets": [
              {
                "name": "sakita-v1.0.0.apk",
                "size": 65000000,
                "browser_download_url": "https://example.com/sakita-v1.0.0.apk"
              }
            ]
          }
          ''',
          200,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = AppUpdateService(
        dio: dio,
        versionReader: () async => '1.0.0',
      );
      final info = await service.checkForUpdate();

      expect(info.hasUpdate, isFalse);
    });

    test('throws clear Indonesian error when no GitHub release exists (404)', () async {
      final dio = Dio();
      dio.httpClientAdapter = _StubAdapter((options) async {
        return ResponseBody.fromString(
          '{"message": "Not Found"}',
          404,
          headers: {
            Headers.contentTypeHeader: ['application/json'],
          },
        );
      });

      final service = AppUpdateService(
        dio: dio,
        versionReader: () async => '1.0.0',
      );

      await expectLater(
        service.checkForUpdate(),
        throwsA(
          isA<AppUpdateException>().having(
            (e) => e.message,
            'message',
            contains('Belum ada rilis APK'),
          ),
        ),
      );
    });
  });
}
