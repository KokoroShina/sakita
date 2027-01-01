import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_theme.dart';
import '../utils/currency_formatter.dart';

/// Lencana ikon kategori 2D (Streamline Plump Color SVG lokal) di dalam wadah
/// tint lembut `40px` berbentuk squircle/lingkaran, dengan fallback otomatis
/// ke [IconMapper.fromName] bila key ikon tidak tersedia sebagai aset SVG.
class CategoryIconBadge extends StatelessWidget {
  /// Key ikon kategori (mis. `'restaurant'`, `'directions_car'`, `'transfer'`).
  final String? iconKey;

  /// Warna aksen opsional (bila `null`, memakai palet bawaan per key atau `colorHex`).
  final Color? accentColor;

  /// Hex warna kategori dari database (mis. `'#EF4444'`).
  final String? colorHex;

  /// Ukuran kontainer luar (default `40`).
  final double size;

  /// Ukuran ikon SVG di dalam wadah (default `size * 0.58`).
  final double? iconSize;

  /// Radius sudut (default `13` untuk tampilan squircle modern; pakai `size / 2` untuk lingkaran).
  final double? borderRadius;

  const CategoryIconBadge({
    super.key,
    required this.iconKey,
    this.accentColor,
    this.colorHex,
    this.size = 40,
    this.iconSize,
    this.borderRadius,
  });

  static const Set<String> bundledSvgKeys = {
    'restaurant',
    'directions_car',
    'shopping_bag',
    'receipt_long',
    'movie',
    'more_horiz',
    'payments',
    'south_west',
    'add_card',
    'transfer',
  };

  /// Mengembalikan path aset SVG bila [iconKey] tersedia, atau `null`.
  static String? assetPathFor(String? iconKey) {
    if (iconKey == null || iconKey.isEmpty) return null;
    final normalized = iconKey == 'swap_horiz' ? 'transfer' : iconKey;
    if (!bundledSvgKeys.contains(normalized)) return null;
    return 'assets/icons/categories/$normalized.svg';
  }

  static Color _defaultTintBase(String? iconKey, String? colorHex) {
    if (colorHex != null && colorHex.isNotEmpty) {
      return IconMapper.colorFromHex(colorHex);
    }
    switch (iconKey) {
      case 'restaurant':
        return const Color(0xFFEF4444);
      case 'directions_car':
        return const Color(0xFF3B82F6);
      case 'shopping_bag':
        return const Color(0xFFF59E0B);
      case 'receipt_long':
        return const Color(0xFF8B5CF6);
      case 'movie':
        return const Color(0xFFEC4899);
      case 'payments':
      case 'add_card':
        return AppTheme.incomeGreen;
      case 'south_west':
      case 'transfer':
      case 'swap_horiz':
        return AppTheme.primaryTeal;
      default:
        return AppTheme.inkSecondary;
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseColor = accentColor ?? _defaultTintBase(iconKey, colorHex);
    final svgPath = assetPathFor(iconKey);
    final effectiveIconSize = iconSize ?? (size * 0.58);
    final radius = borderRadius ?? (size * 0.32);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: baseColor.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(radius),
      ),
      alignment: Alignment.center,
      child: svgPath != null
          ? SvgPicture.asset(
              svgPath,
              width: effectiveIconSize,
              height: effectiveIconSize,
              fit: BoxFit.contain,
            )
          : Icon(
              IconMapper.fromName(iconKey),
              size: effectiveIconSize,
              color: baseColor,
            ),
    );
  }
}
