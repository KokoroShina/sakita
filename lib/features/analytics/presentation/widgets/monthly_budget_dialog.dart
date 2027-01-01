import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/monthly_budget.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/rupiah_input_formatter.dart';
import '../../domain/finance_metrics_calculator.dart';
import '../analytics_formatters.dart';
import '../providers/analytics_providers.dart';

/// Membuka dialog cepat pengaturan Target Anggaran & Pengeluaran Tetap.
/// Secara default memakai bulan berjalan; [referenceDate] dapat diisi untuk
/// mengedit anggaran bulan tertentu. Mengembalikan `true` bila tersimpan.
Future<bool> showMonthlyBudgetDialog(
  BuildContext context,
  WidgetRef ref, {
  DateTime? referenceDate,
}) async {
  MonthlyBudget? existing;
  try {
    if (referenceDate == null) {
      existing = await ref.read(currentMonthlyBudgetProvider.future);
    } else {
      final db = ref.read(databaseHelperProvider);
      final ym = FinanceMetricsCalculator.formatYearMonth(referenceDate);
      existing = await db.getMonthlyBudget(ym);
    }
  } catch (_) {
    existing = null;
  }
  if (!context.mounted) return false;
  final saved = await showDialog<bool>(
    context: context,
    builder: (_) => MonthlyBudgetDialog(
      existing: existing,
      referenceDate: referenceDate,
    ),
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
  MonthlyBudget? _previousMonthBudget;
  bool _carryoverApplied = false;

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

    if (existing == null) {
      _loadPreviousMonthBudget();
    }
  }

  Future<void> _loadPreviousMonthBudget() async {
    try {
      final db = ref.read(databaseHelperProvider);
      final prevDate = DateTime(_reference.year, _reference.month - 1, 1);
      final prevYearMonth = FinanceMetricsCalculator.formatYearMonth(prevDate);
      final prevBudget = await db.getMonthlyBudget(prevYearMonth);
      if (!mounted) return;
      if (prevBudget != null && prevBudget.totalLimit > 0) {
        setState(() => _previousMonthBudget = prevBudget);
      }
    } catch (_) {
      // Abaikan jika gagal membaca anggaran bulan lalu.
    }
  }

  void _applyCarryover() {
    final prev = _previousMonthBudget;
    if (prev == null) return;
    _limitController.text = CurrencyFormatter.formatNumber(prev.totalLimit);
    _fixedController.text = prev.fixedExpenses > 0
        ? CurrencyFormatter.formatNumber(prev.fixedExpenses)
        : '';
    setState(() => _carryoverApplied = true);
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

  int get _limit => RupiahInputFormatter.parse(_limitController.text);
  int get _fixed => RupiahInputFormatter.parse(_fixedController.text);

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
    final flexible = _limit - _fixed;
    final days = FinanceMetricsCalculator.daysInMonth(
      _reference.year,
      _reference.month,
    );
    final periodLabel = AnalyticsFormatters.yearMonthLabel(_yearMonth);

    return AlertDialog(
      title: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: AppTheme.tealTint,
              borderRadius: BorderRadius.circular(11),
            ),
            alignment: Alignment.center,
            child: const SolarIcon(
              SolarIcons.walletMoney,
              style: SolarIconStyle.boldDuotone,
              size: 19,
              color: AppTheme.primaryTeal,
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Target Anggaran Bulanan',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.3,
                color: AppTheme.inkPrimary,
              ),
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Periode $periodLabel ($days hari)',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppTheme.inkSecondary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (_matchingExisting == null &&
                  _previousMonthBudget != null) ...[
                const SizedBox(height: 12),
                Material(
                  color: _carryoverApplied
                      ? AppTheme.incomeTint
                      : AppTheme.tealTint,
                  borderRadius: BorderRadius.circular(999),
                  child: InkWell(
                    onTap: _saving ? null : _applyCarryover,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: _carryoverApplied
                              ? AppTheme.incomeGreen.withValues(alpha: 0.35)
                              : AppTheme.primaryTeal.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SolarIcon(
                            _carryoverApplied
                                ? SolarIcons.checkCircle
                                : SolarIcons.refresh,
                            style: SolarIconStyle.boldDuotone,
                            size: 16,
                            color: _carryoverApplied
                                ? AppTheme.incomeGreen
                                : AppTheme.primaryTeal,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              'Salin anggaran bulan lalu (${CurrencyFormatter.formatRupiah(_previousMonthBudget!.totalLimit)})',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _carryoverApplied
                                    ? AppTheme.incomeGreen
                                    : AppTheme.primaryTeal,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _limitController,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: const [RupiahInputFormatter()],
                style: AppTheme.numericStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
                decoration: const InputDecoration(
                  labelText: 'Target Anggaran (total)',
                  prefixText: 'Rp ',
                  helperText: 'Total batas pengeluaran bulan ini',
                ),
                validator: (_) {
                  if (_limit <= 0) return 'Target anggaran wajib lebih dari 0';
                  return null;
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _fixedController,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: const [RupiahInputFormatter()],
                style: AppTheme.numericStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
                decoration: const InputDecoration(
                  labelText: 'Pengeluaran Tetap',
                  prefixText: 'Rp ',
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
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: flexible < 0
                      ? AppTheme.expenseTint
                      : AppTheme.tealTint.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: flexible < 0
                        ? AppTheme.expenseRed.withValues(alpha: 0.25)
                        : AppTheme.primaryTeal.withValues(alpha: 0.22),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Anggaran fleksibel untuk jajan',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      CurrencyFormatter.formatRupiah(flexible),
                      style: AppTheme.numericStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: flexible < 0
                            ? AppTheme.expenseRed
                            : AppTheme.primaryTeal,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '≈ ${CurrencyFormatter.formatRupiah(flexible > 0 ? flexible ~/ days : 0)} / hari',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppTheme.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_errorText != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorText!,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppTheme.expenseRed,
                  ),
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
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Simpan'),
        ),
      ],
    );
  }
}
