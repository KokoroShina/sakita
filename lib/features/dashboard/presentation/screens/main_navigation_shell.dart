import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../ai_parser/presentation/providers/ai_parser_providers.dart';
import '../../../analytics/presentation/screens/analytics_screen.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../../transactions/presentation/screens/transactions_screen.dart';
import '../../../wallets/presentation/screens/wallets_screen.dart';
import 'dashboard_screen.dart';

class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell> {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Activate offline queue connectivity watcher & native notification stream
      ref.read(offlineQueueRunnerProvider);
      ref.read(whitelistedPackagesProvider);
      ref.read(notificationBridgeServiceProvider).startListening();
      _checkFirstRunOnboarding();
    });
  }

  Future<void> _checkFirstRunOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    final completed =
        prefs.getBool(AppConstants.onboardingCompletedPrefKey) ?? false;
    if (completed || !mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.verified_user_rounded,
                    color: AppTheme.primaryEmerald,
                    size: 28,
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Selamat Datang di Sakita',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.inkPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Pencatat keuangan otomatis Offline-First. Seluruh data tersimpan lokal di SQLite (< 10 MB per 10.000 transaksi) dan dilindungi filter Anti-OTP sebelum menyentuh AI.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppTheme.inkSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              const _OnboardingStepTile(
                number: '1',
                title: 'Atur Dompet & Budget Bulanan',
                subtitle:
                    'Masukkan saldo awal Tunai/Bank/e-Wallet dan batas anggaran bulanan.',
              ),
              const _OnboardingStepTile(
                number: '2',
                title: 'Pasang Gemini API Key (BYOK)',
                subtitle:
                    'Tersimpan terenkripsi di perangkat untuk parsing teks santai & notifikasi.',
              ),
              const _OnboardingStepTile(
                number: '3',
                title: 'Aktifkan Izin Notifikasi & Bebas Hemat Baterai',
                subtitle:
                    'Agar mutasi QRIS (DANA, GoPay, BCA, Jago, SeaBank, Blu, ShopeePay) tercatat otomatis.',
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () async {
                        await prefs.setBool(
                          AppConstants.onboardingCompletedPrefKey,
                          true,
                        );
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                      },
                      child: const Text('Nanti Saja'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () async {
                        await prefs.setBool(
                          AppConstants.onboardingCompletedPrefKey,
                          true,
                        );
                        if (sheetContext.mounted) {
                          Navigator.of(sheetContext).pop();
                        }
                        if (mounted) {
                          setState(() => _selectedIndex = 4);
                        }
                      },
                      child: const Text('Buka Pengaturan'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  void _switchTab(int index) {
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final reviewCount =
        ref.watch(needsReviewTransactionsProvider).asData?.value.length ?? 0;

    final screens = <Widget>[
      DashboardScreen(
        onOpenTransactionsTab: () => _switchTab(1),
        onOpenWalletsTab: () => _switchTab(2),
        onOpenSettingsTab: () => _switchTab(4),
      ),
      const TransactionsScreen(),
      const WalletsScreen(),
      const AnalyticsScreen(),
      const SettingsScreen(),
    ];

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: _switchTab,
        destinations: [
          const NavigationDestination(
            icon: Icon(Icons.space_dashboard_outlined),
            selectedIcon: Icon(Icons.space_dashboard_rounded),
            label: 'Beranda',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: reviewCount > 0,
              label: Text('$reviewCount'),
              child: const Icon(Icons.receipt_long_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: reviewCount > 0,
              label: Text('$reviewCount'),
              child: const Icon(Icons.receipt_long_rounded),
            ),
            label: 'Transaksi',
          ),
          const NavigationDestination(
            icon: Icon(Icons.account_balance_wallet_outlined),
            selectedIcon: Icon(Icons.account_balance_wallet_rounded),
            label: 'Dompet',
          ),
          const NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded),
            label: 'Analisis',
          ),
          const NavigationDestination(
            icon: Icon(Icons.tune_outlined),
            selectedIcon: Icon(Icons.tune_rounded),
            label: 'Pengaturan',
          ),
        ],
      ),
    );
  }
}

class _OnboardingStepTile extends StatelessWidget {
  final String number;
  final String title;
  final String subtitle;

  const _OnboardingStepTile({
    required this.number,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 13,
            backgroundColor: AppTheme.primaryEmerald.withValues(alpha: 0.14),
            child: Text(
              number,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.primaryEmerald,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
