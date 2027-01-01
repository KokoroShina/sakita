import 'package:flutter/material.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../features/ai_parser/presentation/widgets/natural_text_input_sheet.dart';
import '../../features/transactions/presentation/widgets/manual_transaction_sheet.dart';
import '../theme/app_theme.dart';

/// Membuka bottom sheet A2 (`Catat Transaksi`) dengan 2 kartu aksi berwarna
/// lembut: **Ketik Santai AI** dan **Input Manual**.
Future<void> showAddTransactionActionSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppTheme.cardSurface,
    builder: (sheetContext) => AddTransactionActionSheet(
      onPickNaturalText: () {
        Navigator.of(sheetContext).pop();
        if (context.mounted) {
          showNaturalTextInputSheet(context);
        }
      },
      onPickManual: () {
        Navigator.of(sheetContext).pop();
        if (context.mounted) {
          showManualTransactionSheet(context);
        }
      },
    ),
  );
}

class AddTransactionActionSheet extends StatelessWidget {
  final VoidCallback onPickNaturalText;
  final VoidCallback onPickManual;

  const AddTransactionActionSheet({
    super.key,
    required this.onPickNaturalText,
    required this.onPickManual,
  });

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Catat Transaksi',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppTheme.inkPrimary,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Pilih cara tercepat untuk mencatat pemasukan, belanja, atau pindah saldo.',
            style: TextStyle(
              fontSize: 13,
              color: AppTheme.inkSecondary,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 16),
          _ActionOptionCard(
            title: 'Ketik Santai AI',
            subtitle: 'Tulis natural, mis. "kopi susu 22rb gopay"',
            badgeText: 'AI Cepat',
            iconName: SolarIcons.starsMinimalistic,
            accentColor: AppTheme.primaryTeal,
            backgroundColor: AppTheme.tealTint,
            borderColor: AppTheme.primaryTeal.withValues(alpha: 0.22),
            onTap: onPickNaturalText,
          ),
          const SizedBox(height: 12),
          _ActionOptionCard(
            title: 'Input Manual',
            subtitle: 'Isi nominal, dompet, kategori, atau transfer sendiri',
            iconName: SolarIcons.penNewSquare,
            accentColor: AppTheme.skyAccent,
            backgroundColor: AppTheme.infoTint.withValues(alpha: 0.65),
            borderColor: AppTheme.skyAccent.withValues(alpha: 0.22),
            onTap: onPickManual,
          ),
        ],
      ),
    );
  }
}

class _ActionOptionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? badgeText;
  final String iconName;
  final Color accentColor;
  final Color backgroundColor;
  final Color borderColor;
  final VoidCallback onTap;

  const _ActionOptionCard({
    required this.title,
    required this.subtitle,
    this.badgeText,
    required this.iconName,
    required this.accentColor,
    required this.backgroundColor,
    required this.borderColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: borderColor, width: 1),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppTheme.cardSurface,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.inkPrimary.withValues(alpha: 0.05),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: SolarIcon(
                  iconName,
                  style: SolarIconStyle.boldDuotone,
                  size: 24,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: const TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.inkPrimary,
                              letterSpacing: -0.2,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (badgeText != null) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2.5,
                            ),
                            decoration: BoxDecoration(
                              color: accentColor,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              badgeText!,
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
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
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                color: accentColor,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
