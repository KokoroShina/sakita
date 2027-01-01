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
  static const String customLlmApiKeyStorageKey = 'custom_llm_api_key_byok';
  static const String llmConfigPrefKey = 'llm_provider_config_v1';
  static const String whitelistedPackagesPrefKey =
      'whitelisted_financial_packages';
  static const String whitelistVersionPrefKey =
      'whitelisted_financial_packages_version';
  static const int currentWhitelistVersion = 4;
  static const String onboardingCompletedPrefKey = 'onboarding_completed';
  static const String hideBalancePrefKey = 'hide_balance_privacy_v1';

  // Gemini REST API
  static const String geminiDefaultModel = 'gemini-2.5-flash-lite';
  static const String geminiBaseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models';

  // Pre-LLM Privacy Gate pattern (Anti-OTP, Anti-PIN, Anti-Promo)
  static const String privacyGatePattern =
      r'\b(otp|kode\s+verifikasi|rahasia|pin|password|promo|diskon|cashback\s+hingga|voucher|berhadiah)\b';

  // Self-Transfer rule thresholds
  static const int selfTransferMaxWindowSeconds = 300;
  static const int selfTransferMaxFeeDiff = 2500;

  // Legacy incorrect package IDs migrated automatically to verified Play Store IDs
  static const Map<String, String> legacyPackageMigrations = {
    'com.seabank.id': 'id.co.bankbkemobile.digitalbank',
    'com.btpn.jago': 'com.jago.digitalBanking',
    'com.bca.mybca': 'com.bca.mybca.omni.android',
    'id.co.bca.digital.blu': 'com.bcadigital.blu',
    'com.shopee.pay.id': 'com.shopeepay.id',
    'com.allobank.allobank': 'com.alloapp.yump',
  };

  // Verified Indonesian e-wallets, major banks, regional banks, and digital banks
  static const List<FinancialAppInfo> supportedFinancialApps = [
    // E-Wallets
    FinancialAppInfo(
      packageName: 'id.dana',
      displayName: 'DANA',
      walletHint: 'Dana',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.gojek.gopay',
      displayName: 'GoPay',
      walletHint: 'GoPay',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.gojek.gopaymerchant',
      displayName: 'GoPay Merchant',
      walletHint: 'GoPay',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.gojek.app',
      displayName: 'Gojek (GoPay)',
      walletHint: 'GoPay',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'ovo.id',
      displayName: 'OVO',
      walletHint: 'OVO',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.shopeepay.id',
      displayName: 'ShopeePay',
      walletHint: 'ShopeePay',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.shopee.id',
      displayName: 'Shopee (ShopeePay)',
      walletHint: 'ShopeePay',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.telkom.mwallet',
      displayName: 'LinkAja',
      walletHint: 'LinkAja',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'id.co.bankbjb.digicash',
      displayName: 'DigiCash by bank bjb',
      walletHint: 'DigiCash',
      defaultWalletType: 'ewallet',
    ),
    FinancialAppInfo(
      packageName: 'com.bjb.digicashmerchant',
      displayName: 'DigiCash Merchant bjb',
      walletHint: 'DigiCash',
      defaultWalletType: 'ewallet',
    ),
    // Bank Konvensional, BUMN & BPD
    FinancialAppInfo(
      packageName: 'com.bca',
      displayName: 'BCA mobile',
      walletHint: 'BCA',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.bca.mybca.omni.android',
      displayName: 'myBCA',
      walletHint: 'BCA',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.bmri.livin',
      displayName: "Livin' by Mandiri",
      walletHint: 'Mandiri',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.co.bri.brimo',
      displayName: 'BRImo (BRI)',
      walletHint: 'BRI',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.bni.wondr',
      displayName: 'wondr by BNI',
      walletHint: 'BNI',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'src.com.bni',
      displayName: 'BNI Mobile Banking',
      walletHint: 'BNI',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.co.bni.merchant',
      displayName: 'BNI Merchant',
      walletHint: 'BNI',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.co.bankbsi.byond',
      displayName: 'BYOND by BSI',
      walletHint: 'BSI',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.bsm.activity2',
      displayName: 'BSI Mobile',
      walletHint: 'BSI',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'gurilap.bjbmobile',
      displayName: 'DIGI bank bjb',
      walletHint: 'BJB',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.bjbsmb',
      displayName: 'bjb Syariah Mobile',
      walletHint: 'BJB Syariah',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.bankbjb.digi',
      displayName: 'DIGI bank bjb (legacy)',
      walletHint: 'BJB',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.co.bankbjb.digi',
      displayName: 'DIGI bank bjb (alt)',
      walletHint: 'BJB',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.cimbniaga.mobile.android',
      displayName: 'OCTO Mobile (CIMB Niaga)',
      walletHint: 'CIMB Niaga',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'net.myinfosys.PermataMobileX',
      displayName: 'Permata ME',
      walletHint: 'Permata',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.ocbcnisp.onemobileapp',
      displayName: 'OCBC mobile',
      walletHint: 'OCBC',
      defaultWalletType: 'bank',
    ),
    // Bank Digital
    FinancialAppInfo(
      packageName: 'id.co.bankbkemobile.digitalbank',
      displayName: 'SeaBank',
      walletHint: 'SeaBank',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.jago.digitalBanking',
      displayName: 'Bank Jago',
      walletHint: 'Jago',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.bcadigital.blu',
      displayName: 'blu by BCA Digital',
      walletHint: 'Blu',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.btpn.dc',
      displayName: 'Jenius (SMBC Indonesia)',
      walletHint: 'Jenius',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.bnc.finance',
      displayName: 'neobank (BNC)',
      walletHint: 'Neobank',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.co.superbank.mobile',
      displayName: 'Superbank',
      walletHint: 'Superbank',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.alloapp.yump',
      displayName: 'Allo Bank',
      walletHint: 'Allo Bank',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'com.bjj.banksaqu',
      displayName: 'Bank Saqu',
      walletHint: 'Bank Saqu',
      defaultWalletType: 'bank',
    ),
    FinancialAppInfo(
      packageName: 'id.co.krom.mobile',
      displayName: 'Krom Bank',
      walletHint: 'Krom',
      defaultWalletType: 'bank',
    ),
  ];

  static List<String> get defaultWhitelistedPackages =>
      supportedFinancialApps.map((app) => app.packageName).toList();

  static String normalizePackageName(String packageName) {
    final trimmed = packageName.trim();
    return legacyPackageMigrations[trimmed] ?? trimmed;
  }

  static FinancialAppInfo? findAppByPackage(String? packageName) {
    if (packageName == null || packageName.isEmpty) return null;
    final normalized = normalizePackageName(packageName);
    for (final app in supportedFinancialApps) {
      if (app.packageName == normalized) return app;
    }
    return null;
  }
}
