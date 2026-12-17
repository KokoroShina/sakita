import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/monthly_budget.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../providers/analytics_providers.dart';

/// Formatter input Rupiah dengan pemisah ribuan (contoh: `3.000.000`).
class RupiahInputFormatter extends TextInputFormatter {
  const RupiahInputFormatter();

  static const int _maxDigits = 13;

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

/// Membuka dialog cepat pengaturan Target Anggaran & Pengeluaran Tetap
/// bulan berjalan. Mengembalikan `true` bila tersimpan.
Future<bool> showMonthlyBudgetDialog(BuildContext context, WidgetRef ref) async {
  MonthlyBudget? existing;
  try {
    existing = await ref.read(currentMonthlyBudgetProvider.future);
  } catch (_) {
    existing = null;
  }
  if (!context.mounted) return false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => MonthlyBudgetDialog(existing: existing),
  );
  return saved ?? false;
}

class MonthlyBudgetDialog extends ConsumerStatefulWidget {
  const MonthlyBudgetDialog({super.key, this.existing, this.referenceDate});

  final MonthlyBudget? existing;

  /// Bulan target (default: bulan berjalan).
  final DateTime? referenceDate;

  @override
  ConsumerState<MonthlyBudgetDialog> createState() =>
      _MonthlyBudgetDialogState();
}

class _MonthlyBudgetDialogState extends ConsumerState<MonthlyBudgetDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _limitController;
  late final TextEditingController _fixedController;
  bool _saving = false;
  String? _errorText;

  late final DateTime _reference;
  late final String _yearMonth;

  @override
  void initState() {
    super.initState();
    _reference = widget.referenceDate ?? ref.read(analyticsClockProvider)();
    _yearMonth = FinanceMetricsCalculator.formatYearMonth(_reference);
    final existing = _matchingExisting;
    _limitController = TextEditingController(
      text: existing != null && existing.totalLimit > 0
          ? CurrencyFormatter.formatNumber(existing.totalLimit)
          : '',
    );
    _fixedController = TextEditingController(
      text: existing != null && existing.fixedExpenses > 0
          ? CurrencyFormatter.formatNumber(existing.fixedExpenses)
          : '',
    );
    _limitController.addListener(_onChanged);
    _fixedController.addListener(_onChanged);
  }

  MonthlyBudget? get _matchingExisting {
    final existing = widget.existing;
    if (existing == null || existing.yearMonth != _yearMonth) return null;
    return existing;
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _limitController.dispose();
    _fixedController.dispose();
    super.dispose();
  }

  int get _limit => CurrencyFormatter.parseDigits(_limitController.text);
  int get _fixed => CurrencyFormatter.parseDigits(_fixedController.text);

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _errorText = null;
    });

    final db = ref.read(databaseHelperProvider);
    final revision = ref.read(dbRevisionProvider.notifier);
    final existing = _matchingExisting;
    final budget = MonthlyBudget(
      id: existing?.id,
      yearMonth: _yearMonth,
      totalLimit: _limit,
      fixedExpenses: _fixed,
      createdAt:
          existing?.createdAt ?? DateTime.now().toUtc().toIso8601String(),
    );

    try {
      await db.upsertMonthlyBudget(budget);
      revision.bump();
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = 'Gagal menyimpan anggaran: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final flexible = _limit - _fixed;
    final days = FinanceMetricsCalculator.daysInMonth(
      _reference.year,
      _reference.month,
    );

    return AlertDialog(
      title: const Text('Target Anggaran Bulanan'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Periode $_yearMonth ($days hari)',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _limitController,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: const [RupiahInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Target Anggaran (total)',
                  prefixText: 'Rp ',
                  border: OutlineInputBorder(),
                  helperText: 'Total batas pengeluaran bulan ini',
                ),
                validator: (_) {
                  if (_limit <= 0) return 'Target anggaran wajib lebih dari 0';
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _fixedController,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: const [RupiahInputFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Pengeluaran Tetap',
                  prefixText: 'Rp ',
                  border: OutlineInputBorder(),
                  helperText: 'Kos, cicilan, langganan, tagihan rutin',
                ),
                validator: (_) {
                  if (_fixed < 0) return 'Nominal tidak valid';
                  if (_limit > 0 && _fixed > _limit) {
                    return 'Pengeluaran tetap melebihi target anggaran';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer.withValues(
                    alpha: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Anggaran fleksibel untuk jajan',
                      style: theme.textTheme.labelMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      CurrencyFormatter.formatRupiah(flexible),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: flexible < 0 ? theme.colorScheme.error : null,
                      ),
                    ),
                    Text(
                      '≈ ${CurrencyFormatter.formatRupiah(flexible > 0 ? flexible ~/ days : 0)} / hari',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorText!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }
}
