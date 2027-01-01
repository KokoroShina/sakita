/// Helper format tampilan khusus fitur Analisis (tanpa ketergantungan locale
/// `intl` DateFormat agar tidak membutuhkan `initializeDateFormatting`).
class AnalyticsFormatters {
  AnalyticsFormatters._();

  static const List<String> _monthNames = [
    'Januari',
    'Februari',
    'Maret',
    'April',
    'Mei',
    'Juni',
    'Juli',
    'Agustus',
    'September',
    'Oktober',
    'November',
    'Desember',
  ];

  static const List<String> _shortMonthNames = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'Mei',
    'Jun',
    'Jul',
    'Agu',
    'Sep',
    'Okt',
    'Nov',
    'Des',
  ];

  /// `1` -> `Januari`.
  static String monthName(int month) => _monthNames[(month - 1) % 12];

  /// `1` -> `Jan`.
  static String shortMonthName(int month) =>
      _shortMonthNames[(month - 1) % 12];

  /// `'2026-12'` -> `Desember 2026`.
  static String yearMonthLabel(String yearMonth) {
    final parts = yearMonth.split('-');
    if (parts.length != 2) return yearMonth;
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (year == null || month == null || month < 1 || month > 12) {
      return yearMonth;
    }
    return '${monthName(month)} $year';
  }

  /// `'2026-12'` -> bulan (1..12), atau `null`.
  static int? monthOf(String yearMonth) {
    final parts = yearMonth.split('-');
    if (parts.length != 2) return null;
    return int.tryParse(parts[1]);
  }

  /// Format ringkas untuk label sumbu grafik: `1500000` -> `1,5jt`,
  /// `250000` -> `250rb`.
  static String compactRupiah(num value) {
    final v = value.abs();
    final sign = value < 0 ? '-' : '';
    if (v >= 1000000000) {
      return '$sign${_trim(v / 1000000000)}M';
    }
    if (v >= 1000000) {
      return '$sign${_trim(v / 1000000)}jt';
    }
    if (v >= 1000) {
      return '$sign${_trim(v / 1000)}rb';
    }
    return '$sign${v.round()}';
  }

  static String _trim(num v) {
    final fixed = v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    final cleaned = fixed.endsWith('.0')
        ? fixed.substring(0, fixed.length - 2)
        : fixed;
    return cleaned.replaceAll('.', ',');
  }

  /// `12.345` -> `12,3%` (tanpa tanda).
  static String percent(double value, {int fractionDigits = 1}) {
    return '${value.abs().toStringAsFixed(fractionDigits).replaceAll('.', ',')}%';
  }
}
