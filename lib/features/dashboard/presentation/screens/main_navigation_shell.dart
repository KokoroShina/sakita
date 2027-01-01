import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/add_transaction_action_sheet.dart';
import '../../../ai_parser/presentation/providers/ai_parser_providers.dart';
import '../../../analytics/presentation/screens/analytics_screen.dart';
import '../../../notifications/presentation/providers/notification_providers.dart';
import '../../../settings/presentation/screens/settings_screen.dart';
import '../../../transactions/presentation/providers/transaction_providers.dart';
import '../../../transactions/presentation/screens/transactions_screen.dart';
import '../../../updater/presentation/providers/app_update_providers.dart';
import '../../../updater/presentation/widgets/app_update_sheet.dart';
import '../../../wallets/presentation/screens/wallets_screen.dart';
import 'dashboard_screen.dart';

class MainNavigationShell extends ConsumerStatefulWidget {
  const MainNavigationShell({super.key});

  @override
  ConsumerState<MainNavigationShell> createState() =>
      _MainNavigationShellState();
}

class _MainNavigationShellState extends ConsumerState<MainNavigationShell>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Activate LLM config, offline queue connectivity watcher & native notification stream
      ref.read(llmConfigProvider);
      ref.read(offlineQueueRunnerProvider);
      ref.read(whitelistedPackagesProvider);
      ref.read(notificationBridgeServiceProvider).startListening();
      _checkFirstRunOnboarding();
      unawaited(_checkForAppUpdateSilently());
    });
  }

  Future<void> _checkForAppUpdateSilently() async {
    if (defaultTargetPlatform != TargetPlatform.android) return;
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
      return;
    }
    try {
      final service = ref.read(appUpdateServiceProvider);
      if (!await service.shouldRunAutoCheck()) return;
      await service.markAutoCheckNow();
      final info = await service.checkForUpdate();
      if (!mounted || !info.hasUpdate) return;
      await showAppUpdateSheet(context, info: info, service: service);
    } catch (_) {
      // Silent background check: ignore offline/404/network errors.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // Flush any notifications captured while app was backgrounded and retry offline queue
      unawaited(
        ref.read(notificationBridgeServiceProvider).flushPendingNotifications(),
      );
      unawaited(ref.read(offlineQueueRunnerProvider).processPendingQueue());
    }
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
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 6, 22, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.tealTint,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: const Text(
                  'OFFLINE-FIRST · PRIVACY-FIRST',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: AppTheme.primaryTeal,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Selamat Datang di Sakita',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: AppTheme.inkPrimary,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Catat keuangan otomatis langsung dari notifikasi bank & e-wallet tanpa server eksternal. Data tersimpan 100% lokal di perangkat dan disaring Anti-OTP sebelum ke AI.',
                style: TextStyle(
                  fontSize: 13.5,
                  color: AppTheme.inkSecondary,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 18),
              const _OnboardingStepTile(
                number: '1',
                title: 'Atur Dompet & Target Bulanan',
                subtitle:
                    'Masukkan saldo awal Tunai, Bank, atau e-Wallet serta batas anggaran.',
              ),
              const _OnboardingStepTile(
                number: '2',
                title: 'Pasang Gemini API Key (BYOK)',
                subtitle:
                    'Tersimpan terenkripsi di perangkat untuk parsing teks santai & notifikasi.',
              ),
              const _OnboardingStepTile(
                number: '3',
                title: 'Aktifkan Izin Notifikasi & Bebas Baterai',
                subtitle:
                    'Agar mutasi QRIS & transfer bank/e-wallet Indonesia tercatat otomatis.',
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
                  const SizedBox(width: 10),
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

    final showAddFab = _selectedIndex == 0 || _selectedIndex == 1;

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: screens),
      floatingActionButton: showAddFab
          ? _SakitaA2SquircleFab(
              onPressed: () => showAddTransactionActionSheet(context),
            )
          : null,
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: AppTheme.cardSurface,
          border: const Border(
            top: BorderSide(color: AppTheme.coolBorder, width: 1),
          ),
          boxShadow: [
            BoxShadow(
              color: AppTheme.inkPrimary.withValues(alpha: 0.06),
              blurRadius: 16,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: NavigationBar(
          selectedIndex: _selectedIndex,
          onDestinationSelected: _switchTab,
          backgroundColor: AppTheme.cardSurface,
          surfaceTintColor: Colors.transparent,
          indicatorColor: AppTheme.tealTint,
          destinations: [
            const NavigationDestination(
              icon: SolarIcon(
                SolarIcons.home2,
                style: SolarIconStyle.linear,
                size: 22,
                color: AppTheme.inkSecondary,
              ),
              selectedIcon: SolarIcon(
                SolarIcons.home2,
                style: SolarIconStyle.boldDuotone,
                size: 22,
                color: AppTheme.primaryTeal,
              ),
              label: 'Beranda',
            ),
            NavigationDestination(
              icon: Badge(
                isLabelVisible: reviewCount > 0,
                backgroundColor: AppTheme.amberAccent,
                textColor: Colors.white,
                label: Text('$reviewCount'),
                child: const SolarIcon(
                  SolarIcons.billList,
                  style: SolarIconStyle.linear,
                  size: 22,
                  color: AppTheme.inkSecondary,
                ),
              ),
              selectedIcon: Badge(
                isLabelVisible: reviewCount > 0,
                backgroundColor: AppTheme.amberAccent,
                textColor: Colors.white,
                label: Text('$reviewCount'),
                child: const SolarIcon(
                  SolarIcons.billList,
                  style: SolarIconStyle.boldDuotone,
                  size: 22,
                  color: AppTheme.primaryTeal,
                ),
              ),
              label: 'Transaksi',
            ),
            const NavigationDestination(
              icon: SolarIcon(
                SolarIcons.wallet2,
                style: SolarIconStyle.linear,
                size: 22,
                color: AppTheme.inkSecondary,
              ),
              selectedIcon: SolarIcon(
                SolarIcons.wallet2,
                style: SolarIconStyle.boldDuotone,
                size: 22,
                color: AppTheme.primaryTeal,
              ),
              label: 'Dompet',
            ),
            const NavigationDestination(
              icon: SolarIcon(
                SolarIcons.pieChart2,
                style: SolarIconStyle.linear,
                size: 22,
                color: AppTheme.inkSecondary,
              ),
              selectedIcon: SolarIcon(
                SolarIcons.pieChart2,
                style: SolarIconStyle.boldDuotone,
                size: 22,
                color: AppTheme.primaryTeal,
              ),
              label: 'Analisis',
            ),
            const NavigationDestination(
              icon: SolarIcon(
                SolarIcons.settings,
                style: SolarIconStyle.linear,
                size: 22,
                color: AppTheme.inkSecondary,
              ),
              selectedIcon: SolarIcon(
                SolarIcons.settings,
                style: SolarIconStyle.boldDuotone,
                size: 22,
                color: AppTheme.primaryTeal,
              ),
              label: 'Pengaturan',
            ),
          ],
        ),
      ),
    );
  }
}

/// A2 Squircle FAB (`56×56`, radius `18`, Nusantara Teal gradient & shadow)
/// tampil di Tab Beranda & Tab Transaksi untuk membuka sheet Catat Transaksi.
class _SakitaA2SquircleFab extends StatelessWidget {
  final VoidCallback onPressed;

  const _SakitaA2SquircleFab({required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Catat Transaksi',
      child: Semantics(
        button: true,
        label: 'Catat Transaksi',
        child: Container(
          key: const Key('sakita_a2_fab'),
          width: 56,
          height: 56,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [AppTheme.tealHeroStart, AppTheme.tealHeroEnd],
            ),
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primaryTeal.withValues(alpha: 0.34),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(18),
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onPressed,
              child: const Center(
                child: Icon(
                  Icons.add_rounded,
                  size: 28,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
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
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppTheme.tealTint,
              shape: BoxShape.circle,
            ),
            child: Text(
              number,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                color: AppTheme.primaryTeal,
              ),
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
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: AppTheme.inkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.inkSecondary,
                    height: 1.35,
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
