import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/app_update_service.dart';

final appUpdateServiceProvider = Provider<AppUpdateService>((ref) {
  return AppUpdateService();
});

final installedAppVersionProvider = FutureProvider<String>((ref) {
  return ref.read(appUpdateServiceProvider).getInstalledVersion();
});
