import 'package:flutter/material.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../constants/app_constants.dart';
import '../models/wallet.dart';
import '../theme/app_theme.dart';

/// Identitas visual merek dompet Indonesia (warna utama, tint lembut,
/// ikon Solar 2D, dan monogram singkat).
class WalletBrandSpec {
  final Color primaryColor;
  final Color tintColor;
  final String solarIconName;
  final String monogram;
  final String brandLabel;

  const WalletBrandSpec({
    required this.primaryColor,
    required this.tintColor,
    required this.solarIconName,
    required this.monogram,
    required this.brandLabel,
  });
}

/// Resolver merek dompet Indonesia & label aplikasi tertaut yang ramah manusia.
class WalletBrandHelper {
  WalletBrandHelper._();

  /// Mengubah raw Android `packageNameHint` (mis. `'com.gojek.gopay'`)
  /// menjadi nama aplikasi ramah manusia (mis. `'GoPay'`).
  static String? friendlyLinkedAppName(String? packageNameHint) {
    if (packageNameHint == null || packageNameHint.trim().isEmpty) {
      return null;
    }
    final app = AppConstants.findAppByPackage(packageNameHint);
    if (app != null) return app.displayName;

    final trimmed = packageNameHint.trim();
    final parts = trimmed.split('.');
    final tail = parts.isNotEmpty ? parts.last : trimmed;
    if (tail.isEmpty) return null;
    return tail[0].toUpperCase() + tail.substring(1);
  }

  /// Mendeteksi spesifikasi warna & ikon merek dari nama dompet,
  /// `packageNameHint`, serta `walletType` (`'bank'`, `'ewallet'`, `'cash'`).
  static WalletBrandSpec resolve({
    required String walletName,
    String? walletType,
    String? packageNameHint,
  }) {
    final linkedApp = AppConstants.findAppByPackage(packageNameHint);
    final probe =
        '${walletName.toLowerCase()} ${(linkedApp?.walletHint ?? '').toLowerCase()} ${(linkedApp?.displayName ?? '').toLowerCase()} ${(packageNameHint ?? '').toLowerCase()}';

    if (probe.contains('blu') || probe.contains('bcadigital')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF0099C6),
        tintColor: Color(0xFFE0F6FD),
        solarIconName: SolarIcons.card2,
        monogram: 'BLU',
        brandLabel: 'blu by BCA',
      );
    }
    if (probe.contains('bca')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF005DAA),
        tintColor: Color(0xFFE3F0FB),
        solarIconName: SolarIcons.bank,
        monogram: 'BCA',
        brandLabel: 'BCA',
      );
    }
    if (probe.contains('gopay') || probe.contains('gojek')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF00AED6),
        tintColor: Color(0xFFE0F7FC),
        solarIconName: SolarIcons.walletMoney,
        monogram: 'GP',
        brandLabel: 'GoPay',
      );
    }
    if (probe.contains('dana')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF118EEA),
        tintColor: Color(0xFFE3F3FE),
        solarIconName: SolarIcons.walletMoney,
        monogram: 'DN',
        brandLabel: 'DANA',
      );
    }
    if (probe.contains('ovo')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF4C3494),
        tintColor: Color(0xFFEEEAF9),
        solarIconName: SolarIcons.walletMoney,
        monogram: 'OVO',
        brandLabel: 'OVO',
      );
    }
    if (probe.contains('shopee')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFFEE4D2D),
        tintColor: Color(0xFFFDECE8),
        solarIconName: SolarIcons.walletMoney,
        monogram: 'SP',
        brandLabel: 'ShopeePay',
      );
    }
    if (probe.contains('seabank') || probe.contains('bankbkemobile')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFFF37021),
        tintColor: Color(0xFFFEF0E6),
        solarIconName: SolarIcons.bank,
        monogram: 'SB',
        brandLabel: 'SeaBank',
      );
    }
    if (probe.contains('jago')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFFD97706),
        tintColor: Color(0xFFFEF3C7),
        solarIconName: SolarIcons.card2,
        monogram: 'JG',
        brandLabel: 'Bank Jago',
      );
    }
    if (probe.contains('mandiri') || probe.contains('livin')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF003D79),
        tintColor: Color(0xFFE4EEF8),
        solarIconName: SolarIcons.bank,
        monogram: 'MDR',
        brandLabel: 'Mandiri',
      );
    }
    if (probe.contains('bri') || probe.contains('brimo')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF00529C),
        tintColor: Color(0xFFE3EFFA),
        solarIconName: SolarIcons.bank,
        monogram: 'BRI',
        brandLabel: 'BRI',
      );
    }
    if (probe.contains('bni') || probe.contains('wondr')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFFE85D04),
        tintColor: Color(0xFFFDEDE4),
        solarIconName: SolarIcons.bank,
        monogram: 'BNI',
        brandLabel: 'BNI',
      );
    }
    if (probe.contains('bsi') || probe.contains('byond')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF00A39D),
        tintColor: Color(0xFFE0F6F5),
        solarIconName: SolarIcons.bank,
        monogram: 'BSI',
        brandLabel: 'BSI',
      );
    }
    if (probe.contains('bjb') || probe.contains('digicash')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF005BAA),
        tintColor: Color(0xFFE3F0FB),
        solarIconName: SolarIcons.bank,
        monogram: 'BJB',
        brandLabel: 'bank bjb',
      );
    }
    if (probe.contains('allo')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF7C3AED),
        tintColor: Color(0xFFF2EBFE),
        solarIconName: SolarIcons.card2,
        monogram: 'ALO',
        brandLabel: 'Allo Bank',
      );
    }
    if (probe.contains('linkaja') || probe.contains('mwallet')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFFE11D48),
        tintColor: Color(0xFFFDE8ED),
        solarIconName: SolarIcons.walletMoney,
        monogram: 'LA',
        brandLabel: 'LinkAja',
      );
    }
    if (probe.contains('jenius') || probe.contains('btpn')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF009FDA),
        tintColor: Color(0xFFE0F5FD),
        solarIconName: SolarIcons.card2,
        monogram: 'JN',
        brandLabel: 'Jenius',
      );
    }
    if (probe.contains('cimb') || probe.contains('octo')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFFB91C1C),
        tintColor: Color(0xFFFDECEC),
        solarIconName: SolarIcons.bank,
        monogram: 'CMB',
        brandLabel: 'CIMB Niaga',
      );
    }
    if (probe.contains('permata')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFF15803D),
        tintColor: Color(0xFFE6F8ED),
        solarIconName: SolarIcons.bank,
        monogram: 'PRM',
        brandLabel: 'Permata',
      );
    }
    if (probe.contains('ocbc')) {
      return const WalletBrandSpec(
        primaryColor: Color(0xFFDC2626),
        tintColor: Color(0xFFFDECEC),
        solarIconName: SolarIcons.bank,
        monogram: 'OCB',
        brandLabel: 'OCBC',
      );
    }
    if (probe.contains('tunai') ||
        probe.contains('cash') ||
        probe.contains('dompet fisik') ||
        walletType == 'cash') {
      return const WalletBrandSpec(
        primaryColor: AppTheme.incomeGreen,
        tintColor: AppTheme.incomeTint,
        solarIconName: SolarIcons.banknote2,
        monogram: 'RP',
        brandLabel: 'Tunai',
      );
    }
    if (walletType == 'ewallet') {
      return const WalletBrandSpec(
        primaryColor: AppTheme.skyAccent,
        tintColor: AppTheme.infoTint,
        solarIconName: SolarIcons.walletMoney,
        monogram: 'EW',
        brandLabel: 'E-Wallet',
      );
    }
    if (walletType == 'bank') {
      return const WalletBrandSpec(
        primaryColor: AppTheme.infoBlue,
        tintColor: AppTheme.infoTint,
        solarIconName: SolarIcons.bank,
        monogram: 'BNK',
        brandLabel: 'Bank',
      );
    }
    return const WalletBrandSpec(
      primaryColor: AppTheme.primaryTeal,
      tintColor: AppTheme.tealTint,
      solarIconName: SolarIcons.wallet2,
      monogram: 'SK',
      brandLabel: 'Dompet',
    );
  }
}

/// Lencana merek dompet Indonesia dengan wadah tint lembut dan ikon Solar 2D.
class WalletBrandBadge extends StatelessWidget {
  final String walletName;
  final String? walletType;
  final String? packageNameHint;
  final double size;
  final double? borderRadius;

  const WalletBrandBadge({
    super.key,
    required this.walletName,
    this.walletType,
    this.packageNameHint,
    this.size = 40,
    this.borderRadius,
  });

  factory WalletBrandBadge.fromWallet(
    Wallet wallet, {
    Key? key,
    double size = 40,
    double? borderRadius,
  }) {
    return WalletBrandBadge(
      key: key,
      walletName: wallet.name,
      walletType: wallet.type,
      packageNameHint: wallet.packageNameHint,
      size: size,
      borderRadius: borderRadius,
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = WalletBrandHelper.resolve(
      walletName: walletName,
      walletType: walletType,
      packageNameHint: packageNameHint,
    );
    final radius = borderRadius ?? (size * 0.30);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: spec.tintColor,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: spec.primaryColor.withValues(alpha: 0.16),
          width: 1,
        ),
      ),
      alignment: Alignment.center,
      child: SolarIcon(
        spec.solarIconName,
        style: SolarIconStyle.boldDuotone,
        size: size * 0.54,
        color: spec.primaryColor,
      ),
    );
  }
}
