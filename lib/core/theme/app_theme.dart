import 'package:flutter/material.dart';

/// Nusantara Teal Design System for Sakita.
/// Four-layer GoPay-inspired contrast formula:
/// - Mist Canvas (`#F3F7F6`) lifts pure white cards (`#FFFFFF`)
/// - Micro-shadow (`#10201E @ 5%`) + hairline cool border (`#DCE7E4`)
/// - Primary Nusantara Teal (`#00897B`) + Hero Gradient (`#00A693 -> #006B63`)
/// - Restrained semantic accents (Income, Expense, Warning, Info, Sky, Amber).
class AppTheme {
  AppTheme._();

  // ===========================================================================
  // NUSANTARA TEAL CORE PALETTE
  // ===========================================================================
  static const Color primaryTeal = Color(0xFF00897B);
  static const Color tealHeroStart = Color(0xFF00A693);
  static const Color tealHeroEnd = Color(0xFF006B63);
  static const Color tealTint = Color(0xFFE0F5F2);

  static const Color mistCanvas = Color(0xFFF3F7F6);
  static const Color cardSurface = Color(0xFFFFFFFF);
  static const Color mutedSurface = Color(0xFFE9F1EF);
  static const Color coolBorder = Color(0xFFDCE7E4);
  static const Color dividerColor = Color(0xFFEAEFEF);

  // Secondary Accents
  static const Color skyAccent = Color(0xFF0097C4);
  static const Color amberAccent = Color(0xFFF59E0B);

  // Ink Hierarchy
  static const Color inkPrimary = Color(0xFF10201E);
  static const Color inkSecondary = Color(0xFF506360);
  static const Color inkTertiary = Color(0xFF879996);

  // Semantic Finance Colors
  static const Color incomeGreen = Color(0xFF0E9F6E);
  static const Color incomeTint = Color(0xFFE6F8F1);
  static const Color expenseRed = Color(0xFFE02424);
  static const Color expenseTint = Color(0xFFFDECEC);
  static const Color warningAmber = Color(0xFFD97706);
  static const Color warningTint = Color(0xFFFEF3C7);
  static const Color infoBlue = Color(0xFF0284C7);
  static const Color infoTint = Color(0xFFE0F2FE);

  // ===========================================================================
  // BACKWARDS-COMPATIBLE ALIASES (preserved so legacy screens compile cleanly)
  // ===========================================================================
  static const Color forestDeep = primaryTeal;
  static const Color forestMid = tealHeroEnd;
  static const Color accentLime = amberAccent;
  static const Color limeInk = inkPrimary;
  static const Color primaryEmerald = primaryTeal;
  static const Color accentTeal = skyAccent;
  static const Color slateBackground = mistCanvas;
  static const Color warmCanvas = mistCanvas;
  static const Color hairlineBorder = coolBorder;

  // ===========================================================================
  // TYPOGRAPHY & DECORATION HELPERS
  // ===========================================================================
  static const List<FontFeature> tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  static TextStyle numericStyle({
    double fontSize = 15,
    FontWeight fontWeight = FontWeight.w700,
    Color color = inkPrimary,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing ?? (fontSize >= 24 ? -0.8 : -0.2),
      fontFeatures: tabularFigures,
    );
  }

  /// Standard elevated white card decoration:
  /// pure white surface + `1px` cool border + micro-shadow (`#10201E @ 5%`).
  static BoxDecoration cardDecoration({
    double radius = 18,
    Color? color,
    Color? borderColor,
  }) {
    return BoxDecoration(
      color: color ?? cardSurface,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor ?? coolBorder, width: 1),
      boxShadow: [
        BoxShadow(
          color: inkPrimary.withValues(alpha: 0.05),
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
      ],
    );
  }

  /// Nusantara Teal Hero Card decoration:
  /// diagonal gradient `#00A693 -> #006B63` + ambient teal shadow (`24%`).
  static BoxDecoration heroDecoration({double radius = 22}) {
    return BoxDecoration(
      gradient: const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [tealHeroStart, tealHeroEnd],
      ),
      borderRadius: BorderRadius.circular(radius),
      boxShadow: [
        BoxShadow(
          color: primaryTeal.withValues(alpha: 0.24),
          blurRadius: 20,
          offset: const Offset(0, 8),
        ),
      ],
    );
  }

  static ThemeData lightTheme() {
    const colorScheme = ColorScheme.light(
      primary: primaryTeal,
      onPrimary: Colors.white,
      primaryContainer: tealTint,
      onPrimaryContainer: tealHeroEnd,
      secondary: skyAccent,
      onSecondary: Colors.white,
      secondaryContainer: mutedSurface,
      onSecondaryContainer: inkPrimary,
      tertiary: amberAccent,
      onTertiary: Colors.white,
      surface: cardSurface,
      onSurface: inkPrimary,
      onSurfaceVariant: inkSecondary,
      surfaceContainerHighest: mutedSurface,
      outline: Color(0xFFBFCFD0),
      outlineVariant: coolBorder,
      error: expenseRed,
      onError: Colors.white,
      errorContainer: expenseTint,
      onErrorContainer: expenseRed,
      inverseSurface: inkPrimary,
      onInverseSurface: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: mistCanvas,
      dividerTheme: const DividerThemeData(
        color: dividerColor,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: mistCanvas,
        foregroundColor: inkPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: inkPrimary,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.6,
        ),
      ),
      cardTheme: CardThemeData(
        color: cardSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: coolBorder, width: 1),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        height: 68,
        elevation: 0,
        indicatorColor: tealTint,
        indicatorShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 22,
            color: isSelected ? primaryTeal : inkSecondary,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final isSelected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            letterSpacing: -0.1,
            color: isSelected ? primaryTeal : inkSecondary,
          );
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: mutedSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        labelStyle: const TextStyle(color: inkSecondary, fontSize: 14),
        hintStyle: const TextStyle(color: inkTertiary, fontSize: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: coolBorder),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: primaryTeal, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primaryTeal,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14.5,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: inkPrimary,
          backgroundColor: cardSurface,
          side: const BorderSide(color: coolBorder),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14.5,
            letterSpacing: -0.1,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryTeal,
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: primaryTeal,
        foregroundColor: Colors.white,
        elevation: 3,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: cardSurface,
        selectedColor: tealTint,
        side: const BorderSide(color: coolBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        labelStyle: const TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: inkPrimary,
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: inkPrimary,
        contentTextStyle: const TextStyle(
          color: Colors.white,
          fontSize: 13.5,
          fontWeight: FontWeight.w500,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }
}
