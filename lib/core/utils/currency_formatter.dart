import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

class CurrencyFormatter {
  CurrencyFormatter._();

  static final NumberFormat _rupiahFormat = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp',
    decimalDigits: 0,
  );

  static final NumberFormat _compactNumber = NumberFormat.decimalPattern(
    'id_ID',
  );

  /// Formats integer Rupiah amount (e.g. 25000 -> "Rp25.000").
  static String formatRupiah(int amount, {bool showPlusForPositive = false}) {
    final formatted = _rupiahFormat.format(amount.abs());
    if (amount < 0) {
      return '-$formatted';
    }
    if (showPlusForPositive && amount > 0) {
      return '+$formatted';
    }
    return formatted;
  }

  /// Formats plain integer without "Rp" prefix (e.g. 25000 -> "25.000").
  static String formatNumber(int amount) {
    return _compactNumber.format(amount);
  }

  /// Parses user-entered digits/formatted Rupiah text into integer Rupiah.
  static int parseDigits(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^0-9-]'), '');
    if (cleaned.isEmpty || cleaned == '-') return 0;
    return int.tryParse(cleaned) ?? 0;
  }
}

class IconMapper {
  IconMapper._();

  static IconData fromName(String? iconName) {
    switch (iconName) {
      case 'restaurant':
        return Icons.restaurant_rounded;
      case 'directions_car':
        return Icons.directions_car_rounded;
      case 'shopping_bag':
        return Icons.shopping_bag_rounded;
      case 'receipt_long':
        return Icons.receipt_long_rounded;
      case 'movie':
        return Icons.movie_rounded;
      case 'payments':
        return Icons.payments_rounded;
      case 'south_west':
        return Icons.south_west_rounded;
      case 'add_card':
        return Icons.add_card_rounded;
      case 'swap_horiz':
        return Icons.swap_horiz_rounded;
      case 'account_balance':
        return Icons.account_balance_rounded;
      case 'account_balance_wallet':
        return Icons.account_balance_wallet_rounded;
      case 'money':
        return Icons.payments_outlined;
      case 'more_horiz':
      default:
        return Icons.category_rounded;
    }
  }

  static Color colorFromHex(String? hex) {
    if (hex == null || hex.isEmpty) return const Color(0xFF64748B);
    final cleaned = hex.replaceFirst('#', '');
    if (cleaned.length == 6) {
      final value = int.tryParse('FF$cleaned', radix: 16);
      if (value != null) return Color(value);
    } else if (cleaned.length == 8) {
      final value = int.tryParse(cleaned, radix: 16);
      if (value != null) return Color(value);
    }
    return const Color(0xFF64748B);
  }
}
