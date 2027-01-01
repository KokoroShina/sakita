import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/app_theme.dart';

/// Widget empty state seragam dengan ilustrasi doodle Gen Z lokal
/// (`assets/doodles/*.svg`), judul & subjudul santai, serta tombol CTA opsional.
class DoodleEmptyState extends StatelessWidget {
  /// Nama file di bawah `assets/doodles/` (mis. `'empty_transactions.svg'`)
  /// atau path lengkap yang diawali `'assets/'`.
  final String assetName;
  final String title;
  final String subtitle;
  final String? ctaLabel;
  final VoidCallback? onCtaTap;
  final IconData? ctaIcon;
  final double illustrationHeight;
  final EdgeInsetsGeometry padding;

  const DoodleEmptyState({
    super.key,
    required this.assetName,
    required this.title,
    required this.subtitle,
    this.ctaLabel,
    this.onCtaTap,
    this.ctaIcon,
    this.illustrationHeight = 128,
    this.padding = const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
  });

  String get _resolvedPath => assetName.startsWith('assets/')
      ? assetName
      : 'assets/doodles/$assetName';

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SvgPicture.asset(
              _resolvedPath,
              height: illustrationHeight,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.inkPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13.5,
                height: 1.45,
                color: AppTheme.inkSecondary,
              ),
            ),
            if (ctaLabel != null && onCtaTap != null) ...[
              const SizedBox(height: 16),
              if (ctaIcon != null)
                FilledButton.icon(
                  onPressed: onCtaTap,
                  icon: Icon(ctaIcon, size: 18),
                  label: Text(ctaLabel!),
                )
              else
                FilledButton(
                  onPressed: onCtaTap,
                  child: Text(ctaLabel!),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
