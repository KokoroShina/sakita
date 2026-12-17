class FinancialAppInfo {
  final String packageName;
  final String displayName;
  final String walletHint;
  final String defaultWalletType;

  const FinancialAppInfo({
    required this.packageName,
    required this.displayName,
    required this.walletHint,
    required this.defaultWalletType,
  });
}

class AppConstants {
  AppConstants._();

  static const String appName = 'Sakita';
  static const String dbName = 'sakita_finance.db';
  static const int dbVersion = 1;

  // Platform channels for Native Android NotificationListenerService
  static const String notificationMethodChannel =
      'com.example.sakita/notifications_method';
  static const String notificationEventChannel =
      'com.example.sakita/notifications_events';

  // Secure storage & SharedPreferences keys
  static const String geminiApiKeyStorageKey = 'gemini_api_key_byok';
  static const String whitelistedPackagesPrefKey =
      'whitelisted_financial_packages';
  static const String onboardingCompletedPrefKey = 'onboarding_completed';

  // Gemini REST API
  static const String geminiDefaultModel = 'gemini-2.5-flash';
  static const String geminiBaseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';

  // Pre-LLM Privacy Gate pattern (Anti-OTP, Anti-PIN, Anti-Promo)
  static const String privacyGatePattern =
      r'\b(otp|kode\s+verifikasi|rahasia|pin|password|promo|diskon|cashback\s+hingga|voucher|berhadiah)\b';

  // Self-Transfer rule thresholds
  static const int selfTransferMaxWindowSeconds = 300;
  static const int selfTransferMaxFeeDiff = 2500;

  // Supported Indonesian financial apps whitelist
  static const List<FinancialAppInfo> supportedFinancialApps = [
    FinancialAppInfo(
      packageName: 'id.dana',
      displayName: 'DANA',
      walletHint: 'Dana',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.gojek.app',
      displayName: 'GoPay (Gojek)',
      walletHint: 'GoPay',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.bca',
      displayName: 'BCA mobile',
      walletHint: 'BCA',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.bca.mybca',
      displayName: 'myBCA',
      walletHint: 'BCA',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.seabank.id',
      displayName: 'SeaBank',
      walletHint: 'SeaBank',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.btpn.jago',
      displayName: 'Bank Jago',
      walletHint: 'Jago',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.co.bca.digital.blu',
      displayName: 'blu by BCA Digital',
      walletHint: 'Blu',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.shopee.id',
      displayName: 'ShopeePay (Shopee)',
      walletHint: 'ShopeePay',
      defaultWalletType: 'ewallet',
    ),
  ];

  static List<String> get defaultWhitelistedPackages =>
      supportedFinancialApps.map((app) => app.packageName).toList();

  static FinancialAppInfo? findAppByPackage(String? packageName) {
    if (packageName == null || packageName.isEmpty) return null;
    for (final app in supportedFinancialApps) {
      if (app.packageName == packageName) return app;
    }
    return null;
  }
}
