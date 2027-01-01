import 'package:flutter/services.dart';

import 'currency_formatter.dart';

/// Formatter input Rupiah dengan pemisah ribuan (contoh: `3.000.000`).
class RupiahInputFormatter extends TextInputFormatter {
  const RupiahInputFormatter();

  static const int _maxDigits = 13;

  /// Mengubah string Rupiah terformat (mis. `"3.000.000"` atau `"Rp 25.000"`)
  /// menjadi integer Rupiah murni.
  static int parse(String text) => CurrencyFormatter.parseDigits(text);

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) {
      return const TextEditingValue(text: '');
    }
    if (digits.length > _maxDigits) {
      return oldValue;
    }
    final value = int.tryParse(digits) ?? 0;
    final formatted = CurrencyFormatter.formatNumber(value);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}
