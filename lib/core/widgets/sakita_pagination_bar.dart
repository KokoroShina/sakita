import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Kontrol paginasi ringkas seragam Sakita:
/// `‹ Sebelumnya` · `Hal X / Y` · `Berikutnya ›`
/// dengan target sentuh >= 36dp dan status non-aktif yang bersih.
class SakitaPaginationBar extends StatelessWidget {
  /// Nomor halaman 1-based (`1..totalPages`).
  final int currentPage;

  /// Jumlah total halaman (>= 1).
  final int totalPages;

  /// Dipanggil dengan nomor halaman 1-based yang baru.
  final ValueChanged<int> onPageChanged;

  /// Tampilkan padding internal opsional.
  final EdgeInsetsGeometry padding;

  const SakitaPaginationBar({
    super.key,
    required this.currentPage,
    required this.totalPages,
    required this.onPageChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    final safeTotal = totalPages < 1 ? 1 : totalPages;
    final safeCurrent = currentPage.clamp(1, safeTotal);
    final canPrev = safeCurrent > 1;
    final canNext = safeCurrent < safeTotal;

    return Padding(
      padding: padding,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _PageActionButton(
            label: 'Sebelumnya',
            icon: Icons.chevron_left_rounded,
            iconLeading: true,
            enabled: canPrev,
            onTap: canPrev ? () => onPageChanged(safeCurrent - 1) : null,
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.mutedSurface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppTheme.coolBorder),
            ),
            child: Text(
              'Hal $safeCurrent / $safeTotal',
              style: AppTheme.numericStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppTheme.inkSecondary,
              ),
            ),
          ),
          _PageActionButton(
            label: 'Berikutnya',
            icon: Icons.chevron_right_rounded,
            iconLeading: false,
            enabled: canNext,
            onTap: canNext ? () => onPageChanged(safeCurrent + 1) : null,
          ),
        ],
      ),
    );
  }
}

class _PageActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool iconLeading;
  final bool enabled;
  final VoidCallback? onTap;

  const _PageActionButton({
    required this.label,
    required this.icon,
    required this.iconLeading,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final fgColor = enabled ? AppTheme.primaryTeal : AppTheme.inkTertiary;
    final bgColor = enabled ? AppTheme.tealTint : AppTheme.mutedSurface;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 36, minWidth: 36),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (iconLeading) ...[
                  Icon(icon, size: 18, color: fgColor),
                  const SizedBox(width: 2),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: fgColor,
                  ),
                ),
                if (!iconLeading) ...[
                  const SizedBox(width: 2),
                  Icon(icon, size: 18, color: fgColor),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
