import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sakita/core/constants/app_constants.dart';
import 'package:sakita/core/database/database_helper.dart';
import 'package:sakita/core/models/category_model.dart';
import 'package:sakita/core/models/monthly_budget.dart';
import 'package:sakita/core/models/offline_queue_item.dart';
import 'package:sakita/core/models/transaction_item.dart';
import 'package:sakita/core/models/wallet.dart';
import 'package:sakita/core/providers/core_providers.dart';
import 'package:sakita/core/security/secure_storage_service.dart';
import 'package:sakita/core/theme/app_theme.dart';
import 'package:sakita/core/widgets/sakita_section_header.dart';
import 'package:sakita/core/widgets/wallet_brand_badge.dart';
import 'package:sakita/features/ai_parser/data/ai_parsing_service.dart';
import 'package:sakita/features/ai_parser/data/offline_queue_runner.dart';
import 'package:sakita/features/ai_parser/presentation/providers/ai_parser_providers.dart';
import 'package:sakita/features/analytics/presentation/providers/analytics_providers.dart';
import 'package:sakita/features/dashboard/presentation/screens/dashboard_screen.dart';
import 'package:sakita/features/dashboard/presentation/screens/main_navigation_shell.dart';
import 'package:sakita/features/notifications/data/notification_bridge_service.dart';
import 'package:sakita/features/notifications/domain/self_transfer_detector.dart';
import 'package:sakita/features/notifications/presentation/providers/notification_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakeDashboardDatabaseHelper extends DatabaseHelper {
  final List<Wallet> wallets;
  final List<CategoryModel> categories;
  final List<TransactionItem> transactions;
  final MonthlyBudget? budget;
  _FakeDashboardDatabaseHelper({
    required this.wallets,
    required this.categories,
    required this.transactions,
    this.budget,
  }) : super.custom(factory: databaseFactoryFfi);

  @override
  Future<List<Wallet>> getWallets() async => List<Wallet>.unmodifiable(wallets);

  @override
  Future<int> getTotalBalance() async =>
      wallets.fold<int>(0, (sum, w) => sum + w.balance);

  @override
  Future<List<CategoryModel>> getCategories({String? type}) async {
    if (type == null) return List<CategoryModel>.unmodifiable(categories);
    return categories.where((c) => c.type == type).toList(growable: false);
  }

  @override
  Future<List<TransactionItem>> getTransactions({
    int? walletId,
    bool? needsReview,
    String? type,
    String? startDateIso,
    String? endDateIso,
    int? limit,
  }) async {
    Iterable<TransactionItem> filtered = transactions;
    if (walletId != null) {
      filtered = filtered.where(
        (t) => t.walletId == walletId || t.targetWalletId == walletId,
      );
    }
    if (needsReview != null) {
      filtered = filtered.where((t) => t.needsReview == needsReview);
    }
    if (type != null) {
      filtered = filtered.where((t) => t.type == type);
    }
    if (startDateIso != null) {
      filtered = filtered.where(
        (t) => t.transactionDate.compareTo(startDateIso) >= 0,
      );
    }
    if (endDateIso != null) {
      filtered = filtered.where(
        (t) => t.transactionDate.compareTo(endDateIso) <= 0,
      );
    }
    final list = filtered.toList(growable: false);
    if (limit != null && list.length > limit) {
      return list.sublist(0, limit);
    }
    return list;
  }

  @override
  Future<List<OfflineQueueItem>> getOfflineQueueItems({String? status}) async =>
      const [];

  @override
  Future<MonthlyBudget?> getMonthlyBudget(String yearMonth) async {
    if (budget != null && budget!.yearMonth == yearMonth) {
      return budget;
    }
    return null;
  }

  @override
  Future<List<MonthlyBudget>> getAllMonthlyBudgets() async =>
      budget == null ? const [] : [budget!];
}

class _NoOpNotificationBridgeService extends NotificationBridgeService {
  _NoOpNotificationBridgeService({required super.offlineQueueRunner});

  @override
  void startListening() {}

  @override
  Future<int> flushPendingNotifications() async => 0;

  @override
  Future<void> dispose() async {}
}

List<Wallet> _sampleWallets() {
  const iso = '2026-12-01T00:00:00.000Z';
  return const [
    Wallet(
      id: 1,
      name: 'BCA Utama',
      type: 'bank',
      balance: 2500000,
      packageNameHint: 'com.bca',
      createdAt: iso,
      updatedAt: iso,
    ),
    Wallet(
      id: 2,
      name: 'GoPay',
      type: 'ewallet',
      balance: 450000,
      packageNameHint: 'com.gojek.app',
      createdAt: iso,
      updatedAt: iso,
    ),
    Wallet(
      id: 3,
      name: 'Tunai',
      type: 'cash',
      balance: 200000,
      createdAt: iso,
      updatedAt: iso,
    ),
  ];
}

List<CategoryModel> _sampleCategories() {
  return const [
    CategoryModel(
      id: 1,
      name: 'Makanan & Minuman',
      type: 'expense',
      icon: 'restaurant',
      colorHex: '#EF4444',
      isDefault: true,
    ),
    CategoryModel(
      id: 2,
      name: 'Gaji & Pendapatan',
      type: 'income',
      icon: 'payments',
      colorHex: '#10B981',
      isDefault: true,
    ),
  ];
}

List<TransactionItem> _sampleTenTransactions() {
  return List.generate(10, (index) {
    final num = index + 1;
    final day = (12 - index).clamp(1, 28);
    final iso = DateTime.utc(2026, 12, day, 9, 0).toIso8601String();
    return TransactionItem(
      id: num,
      walletId: (index % 2) + 1,
      categoryId: 1,
      type: 'expense',
      amount: 15000 * num,
      merchantName: 'Merchant #$num',
      note: 'Catatan #$num',
      source: 'manual',
      needsReview: false,
      transactionDate: iso,
      createdAt: iso,
    );
  });
}

List<dynamic> _buildOverrides({
  required _FakeDashboardDatabaseHelper db,
  required SecureStorageService secureStorage,
}) {
  final aiService = AiParsingService(secureStorage: secureStorage);
  final runner = OfflineQueueRunner(
    db: db,
    aiParsingService: aiService,
    selfTransferDetector: SelfTransferDetector(db),
    isOnlineCheck: () async => true,
  );
  final bridge = _NoOpNotificationBridgeService(offlineQueueRunner: runner);

  return [
    databaseHelperProvider.overrideWithValue(db),
    secureStorageServiceProvider.overrideWithValue(secureStorage),
    analyticsClockProvider.overrideWithValue(
      () => DateTime.utc(2026, 12, 12, 10, 0),
    ),
    offlineQueueRunnerProvider.overrideWithValue(runner),
    notificationBridgeServiceProvider.overrideWithValue(bridge),
  ];
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  group('DashboardScreen — Nusantara Teal Hero, Dompet & Paginated Recent', () {
    testWidgets(
      'merender Unified Balance Hero, Eye Privacy Toggle (Rp••••••), dan Jatah Aman Hari Ini',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          AppConstants.onboardingCompletedPrefKey: true,
        });
        final db = _FakeDashboardDatabaseHelper(
          wallets: _sampleWallets(),
          categories: _sampleCategories(),
          transactions: _sampleTenTransactions(),
          budget: const MonthlyBudget(
            yearMonth: '2026-12',
            totalLimit: 4000000,
            fixedExpenses: 1000000,
            createdAt: '2026-12-01T00:00:00.000Z',
          ),
        );
        final secureStorage = SecureStorageService.inMemory();

        await tester.pumpWidget(
          ProviderScope(
            overrides: _buildOverrides(
              db: db,
              secureStorage: secureStorage,
            ).cast(),
            child: MaterialApp(
              theme: AppTheme.lightTheme(),
              home: DashboardScreen(
                onOpenWalletsTab: () {},
                onOpenTransactionsTab: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Unified Balance Hero + Jatah Aman Hari Ini tray
        expect(find.text('Total Saldo'), findsOneWidget);
        expect(find.text('3.150.000'), findsOneWidget);
        expect(find.text('Jatah Aman Hari Ini'), findsOneWidget);
        expect(find.byKey(const Key('hero_safe_to_spend_tray')), findsOneWidget);
        expect(find.text('Aman'), findsOneWidget);

        // 2. Eye Privacy Toggle: visible -> hidden (Rp••••••) -> visible
        final eyeToggle = find.byKey(
          const Key('hero_balance_visibility_toggle'),
        );
        expect(eyeToggle, findsOneWidget);
        expect(find.text(BalanceVisibilityNotifier.maskedBalanceText), findsNothing);

        await tester.tap(eyeToggle);
        await tester.pumpAndSettle();

        expect(
          find.text(BalanceVisibilityNotifier.maskedBalanceText),
          findsWidgets,
        );
        expect(find.text('3.150.000'), findsNothing);

        await tester.tap(eyeToggle);
        await tester.pumpAndSettle();

        expect(find.text('3.150.000'), findsOneWidget);
        expect(find.text(BalanceVisibilityNotifier.maskedBalanceText), findsNothing);

        // 3. Consistent SakitaSectionHeader & brand-tinted Dompet cards
        expect(find.byType(SakitaSectionHeader), findsNWidgets(2));
        expect(find.text('Dompet'), findsOneWidget);
        expect(find.text('Kelola'), findsOneWidget);
        expect(find.text('Transaksi Terbaru'), findsOneWidget);
        expect(find.text('Lihat semua'), findsOneWidget);
        expect(find.byType(WalletBrandBadge), findsAtLeastNWidgets(2));
        expect(find.text('BCA Utama'), findsOneWidget);
        expect(find.text('GoPay'), findsOneWidget);
      },
    );

    testWidgets(
      'mempaginasi 10 transaksi terbaru (Hal 1 / 3 -> Berikutnya -> Hal 2 / 3 -> Sebelumnya -> Hal 1 / 3)',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          AppConstants.onboardingCompletedPrefKey: true,
        });
        final db = _FakeDashboardDatabaseHelper(
          wallets: _sampleWallets(),
          categories: _sampleCategories(),
          transactions: _sampleTenTransactions(),
        );
        final secureStorage = SecureStorageService.inMemory();

        await tester.pumpWidget(
          ProviderScope(
            overrides: _buildOverrides(
              db: db,
              secureStorage: secureStorage,
            ).cast(),
            child: MaterialApp(
              theme: AppTheme.lightTheme(),
              home: DashboardScreen(
                onOpenWalletsTab: () {},
                onOpenTransactionsTab: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Scroll sampai bar paginasi terlihat
        await tester.scrollUntilVisible(
          find.text('Hal 1 / 3'),
          250,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();

        // Halaman 1: item 1..4
        expect(find.text('Hal 1 / 3'), findsOneWidget);
        expect(find.text('Merchant #1'), findsOneWidget);
        expect(find.text('Merchant #4'), findsOneWidget);
        expect(find.text('Merchant #5'), findsNothing);

        // Ketuk Berikutnya -> Halaman 2: item 5..8
        await tester.tap(find.text('Berikutnya'));
        await tester.pumpAndSettle();

        expect(find.text('Hal 2 / 3'), findsOneWidget);
        expect(find.text('Merchant #5'), findsOneWidget);
        expect(find.text('Merchant #8'), findsOneWidget);
        expect(find.text('Merchant #1'), findsNothing);

        // Ketuk Sebelumnya -> kembali ke Halaman 1
        await tester.tap(find.text('Sebelumnya'));
        await tester.pumpAndSettle();

        expect(find.text('Hal 1 / 3'), findsOneWidget);
        expect(find.text('Merchant #1'), findsOneWidget);
        expect(find.text('Merchant #5'), findsNothing);
      },
    );
  });

  group('MainNavigationShell — A2 Squircle FAB & Visibility per Tab', () {
    testWidgets(
      'FAB A2 tampil di Tab Beranda & Transaksi, membuka sheet Catat Transaksi, dan tersembunyi di Tab 2, 3, 4',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          AppConstants.onboardingCompletedPrefKey: true,
        });
        final db = _FakeDashboardDatabaseHelper(
          wallets: _sampleWallets(),
          categories: _sampleCategories(),
          transactions: _sampleTenTransactions(),
        );
        final secureStorage = SecureStorageService.inMemory();

        await tester.pumpWidget(
          ProviderScope(
            overrides: _buildOverrides(
              db: db,
              secureStorage: secureStorage,
            ).cast(),
            child: MaterialApp(
              theme: AppTheme.lightTheme(),
              home: const MainNavigationShell(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fabFinder = find.byKey(const Key('sakita_a2_fab'));
        final navBar = find.byType(NavigationBar);

        // Tab 0 (Beranda): FAB terlihat & membuka sheet Catat Transaksi
        expect(fabFinder, findsOneWidget);
        await tester.tap(fabFinder);
        await tester.pumpAndSettle();

        expect(find.text('Catat Transaksi'), findsOneWidget);
        expect(find.text('Ketik Santai AI'), findsOneWidget);
        expect(find.text('Input Manual'), findsOneWidget);

        // Tutup bottom sheet
        Navigator.of(tester.element(find.text('Catat Transaksi'))).pop();
        await tester.pumpAndSettle();
        expect(find.text('Ketik Santai AI'), findsNothing);

        // Tab 1 (Transaksi): FAB tetap terlihat
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Transaksi')),
        );
        await tester.pumpAndSettle();
        expect(fabFinder, findsOneWidget);

        // Tab 2 (Dompet): FAB tersembunyi
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Dompet')),
        );
        await tester.pumpAndSettle();
        expect(fabFinder, findsNothing);

        // Tab 3 (Analisis): FAB tersembunyi
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Analisis')),
        );
        await tester.pumpAndSettle();
        expect(fabFinder, findsNothing);

        // Tab 4 (Pengaturan): FAB tersembunyi
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Pengaturan')),
        );
        await tester.pumpAndSettle();
        expect(fabFinder, findsNothing);

        // Kembali ke Tab 0 (Beranda): FAB muncul kembali
        await tester.tap(
          find.descendant(of: navBar, matching: find.text('Beranda')),
        );
        await tester.pumpAndSettle();
        expect(fabFinder, findsOneWidget);
      },
    );
  });
}
