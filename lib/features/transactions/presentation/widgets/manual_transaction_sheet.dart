import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/rupiah_input_formatter.dart';
import '../../../../core/widgets/category_icon_badge.dart';
import '../../../../core/widgets/wallet_brand_badge.dart';
import '../../../analytics/presentation/analytics_formatters.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';
import '../providers/transaction_providers.dart';

/// Opens the manual transaction form. When [existing] is provided the form
/// edits it; saving an edit also marks it as reviewed (`needsReview = false`).
///
/// Optional [initialType] (`'expense'`, `'income'`, `'transfer'`) and
/// [initialWalletId] prefill the form for quick actions (e.g. Pindah Saldo).
Future<void> showManualTransactionSheet(
  BuildContext context, {
  TransactionItem? existing,
  String? initialType,
  int? initialWalletId,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ManualTransactionSheet(
      existing: existing,
      initialType: initialType,
      initialWalletId: initialWalletId,
    ),
  );
}

class ManualTransactionSheet extends ConsumerStatefulWidget {
  final TransactionItem? existing;
  final String? initialType;
  final int? initialWalletId;

  const ManualTransactionSheet({
    super.key,
    this.existing,
    this.initialType,
    this.initialWalletId,
  });

  @override
  ConsumerState<ManualTransactionSheet> createState() =>
      _ManualTransactionSheetState();
}

class _ManualTransactionSheetState
    extends ConsumerState<ManualTransactionSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _merchantController;
  late final TextEditingController _noteController;
  late String _type;
  int? _walletId;
  int? _targetWalletId;
  int? _categoryId;
  late DateTime _date;
  bool _saving = false;
  bool _deleting = false;

  bool get _isEdit => widget.existing != null;
  bool get _isBusy => _saving || _deleting;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final normalizedInitialType = switch (widget.initialType) {
      'expense' => 'expense',
      'income' => 'income',
      'transfer' => 'transfer',
      _ => 'expense',
    };

    _type = e?.type ?? normalizedInitialType;
    _walletId = e?.walletId ?? widget.initialWalletId;
    _targetWalletId = e?.targetWalletId;
    _categoryId = e?.categoryId;
    _date =
        (e == null ? null : DateTime.tryParse(e.transactionDate)?.toLocal()) ??
        DateTime.now();
    _amountController = TextEditingController(
      text: e == null || e.amount <= 0
          ? ''
          : CurrencyFormatter.formatNumber(e.amount),
    );
    _merchantController = TextEditingController(text: e?.merchantName ?? '');
    _noteController = TextEditingController(text: e?.note ?? '');
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      _date = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _date.hour,
        _date.minute,
        _date.second,
      );
    });
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _date.hour, minute: _date.minute),
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (picked == null) return;
    setState(() {
      _date = DateTime(
        _date.year,
        _date.month,
        _date.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _createDefaultWallet() async {
    final db = ref.read(databaseHelperProvider);
    final wallet = await db.ensureDefaultCashWallet();
    ref.read(dbRevisionProvider.notifier).bump();
    if (mounted) setState(() => _walletId = wallet.id);
  }

  Future<void> _confirmAndDelete() async {
    final existing = widget.existing;
    if (existing == null || existing.id == null || _isBusy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Transaksi?'),
        content: Text(
          'Transaksi ${CurrencyFormatter.formatRupiah(existing.amount)} akan '
          'dihapus permanen dan saldo dompet akan dikembalikan otomatis.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.expenseRed,
              foregroundColor: Colors.white,
            ),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _deleting = true);
    try {
      await ref
          .read(transactionRepositoryProvider)
          .deleteTransaction(existing.id!);
      ref.read(dbRevisionProvider.notifier).bump();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        const SnackBar(content: Text('Transaksi dihapus & saldo disesuaikan.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      _toast('Gagal menghapus transaksi: $e');
    }
  }

  Future<void> _save(List<Wallet> wallets) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final walletId = _walletId ?? (wallets.isEmpty ? null : wallets.first.id);
    if (walletId == null) {
      _toast('Pilih dompet terlebih dahulu');
      return;
    }
    if (_type == 'transfer') {
      if (_targetWalletId == null) {
        _toast('Pilih dompet tujuan');
        return;
      }
      if (_targetWalletId == walletId) {
        _toast('Dompet asal dan tujuan tidak boleh sama');
        return;
      }
    }

    setState(() => _saving = true);
    final amount = RupiahInputFormatter.parse(_amountController.text);
    final merchant = _merchantController.text.trim();
    final note = _noteController.text.trim();
    final isTransfer = _type == 'transfer';
    final existing = widget.existing;
    final now = DateTime.now().toUtc().toIso8601String();

    final item = TransactionItem(
      id: existing?.id,
      walletId: walletId,
      targetWalletId: isTransfer ? _targetWalletId : null,
      categoryId: isTransfer ? null : _categoryId,
      type: _type,
      amount: amount,
      merchantName: merchant.isEmpty ? null : merchant,
      note: note.isEmpty ? null : note,
      source: existing?.source ?? 'manual',
      needsReview: false,
      transactionDate: _date.toUtc().toIso8601String(),
      rawPayload: existing?.rawPayload,
      createdAt: existing?.createdAt ?? now,
    );

    try {
      final repo = ref.read(transactionRepositoryProvider);
      if (existing == null) {
        await repo.addTransaction(item);
      } else {
        await repo.updateTransaction(item);
      }
      ref.read(dbRevisionProvider.notifier).bump();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast('Gagal menyimpan transaksi: $e');
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatDateOnly(DateTime d) {
    return '${d.day} ${AnalyticsFormatters.shortMonthName(d.month)} ${d.year}';
  }

  String _formatTimeOnly(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final walletsAsync = ref.watch(walletsListProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
      child: walletsAsync.when(
        loading: () => const SizedBox(
          height: 200,
          child: Center(
            child: CircularProgressIndicator(color: AppTheme.primaryTeal),
          ),
        ),
        error: (e, _) => SizedBox(
          height: 200,
          child: Center(child: Text('Gagal memuat dompet: $e')),
        ),
        data: (wallets) => _buildForm(
          context,
          wallets,
          categoriesAsync.asData?.value ?? const <CategoryModel>[],
        ),
      ),
    );
  }

  Widget _buildForm(
    BuildContext context,
    List<Wallet> wallets,
    List<CategoryModel> allCategories,
  ) {
    if (wallets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: AppTheme.tealTint,
                borderRadius: BorderRadius.circular(18),
              ),
              alignment: Alignment.center,
              child: const SolarIcon(
                SolarIcons.wallet2,
                style: SolarIconStyle.boldDuotone,
                size: 28,
                color: AppTheme.primaryTeal,
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Belum ada dompet',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppTheme.inkPrimary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Yuk buat dompet tunai dulu biar bisa langsung catat transaksimu.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: AppTheme.inkSecondary,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: _createDefaultWallet,
              icon: const SolarIcon(
                SolarIcons.addCircle,
                style: SolarIconStyle.boldDuotone,
                size: 18,
                color: Colors.white,
              ),
              label: const Text('Buat Dompet Tunai'),
            ),
          ],
        ),
      );
    }

    final walletIds = wallets.map((w) => w.id).toSet();
    final effectiveWalletId = walletIds.contains(_walletId)
        ? _walletId
        : wallets.first.id;
    final effectiveTargetId = walletIds.contains(_targetWalletId)
        ? _targetWalletId
        : null;
    final isTransfer = _type == 'transfer';
    final categories = allCategories.where((c) => c.type == _type).toList();
    final effectiveCategoryId = categories.any((c) => c.id == _categoryId)
        ? _categoryId
        : null;

    return SingleChildScrollView(
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppTheme.tealTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: SolarIcon(
                    _isEdit ? SolarIcons.penNewSquare : SolarIcons.billList,
                    style: SolarIconStyle.boldDuotone,
                    size: 20,
                    color: AppTheme.primaryTeal,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _isEdit ? 'Edit Transaksi' : 'Catat Transaksi',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: AppTheme.inkPrimary,
                        ),
                      ),
                      Text(
                        _isEdit
                            ? 'Perbarui detail transaksi & saldo otomatis disesuaikan'
                            : 'Input manual cepat ke dompet pilihanmu',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppTheme.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _TypePillSelector(
              selected: _type,
              enabled: !_isBusy,
              onSelected: (next) {
                setState(() {
                  _type = next;
                  _categoryId = null;
                });
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountController,
              enabled: !_isBusy,
              keyboardType: TextInputType.number,
              inputFormatters: const [RupiahInputFormatter()],
              style: AppTheme.numericStyle(
                fontSize: 18,
                fontWeight: FontWeight.w800,
                color: _type == 'income'
                    ? AppTheme.incomeGreen
                    : _type == 'transfer'
                    ? AppTheme.primaryTeal
                    : AppTheme.inkPrimary,
              ),
              decoration: const InputDecoration(
                labelText: 'Nominal',
                prefixText: 'Rp ',
                hintText: '0',
              ),
              validator: (v) {
                final amount = RupiahInputFormatter.parse(v ?? '');
                return amount <= 0 ? 'Nominal harus lebih dari 0' : null;
              },
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              key: ValueKey('wallet-$effectiveWalletId'),
              initialValue: effectiveWalletId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: isTransfer ? 'Dompet Asal' : 'Dompet',
              ),
              items: [
                for (final w in wallets)
                  DropdownMenuItem<int>(
                    value: w.id,
                    child: Row(
                      children: [
                        WalletBrandBadge.fromWallet(
                          w,
                          size: 24,
                          borderRadius: 7,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${w.name} • ${CurrencyFormatter.formatRupiah(w.balance)}',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13.5),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
              onChanged: _isBusy ? null : (v) => setState(() => _walletId = v),
            ),
            const SizedBox(height: 14),
            if (isTransfer)
              DropdownButtonFormField<int>(
                key: ValueKey('target-$effectiveTargetId'),
                initialValue: effectiveTargetId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Dompet Tujuan'),
                items: [
                  for (final w in wallets)
                    DropdownMenuItem<int>(
                      value: w.id,
                      child: Row(
                        children: [
                          WalletBrandBadge.fromWallet(
                            w,
                            size: 24,
                            borderRadius: 7,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              w.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                validator: (v) {
                  if (v == null) return 'Pilih dompet tujuan';
                  if (v == effectiveWalletId) {
                    return 'Dompet asal dan tujuan tidak boleh sama';
                  }
                  return null;
                },
                onChanged: _isBusy
                    ? null
                    : (v) => setState(() => _targetWalletId = v),
              )
            else
              DropdownButtonFormField<int?>(
                key: ValueKey('cat-$_type-$effectiveCategoryId'),
                initialValue: effectiveCategoryId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Kategori'),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Tanpa kategori'),
                  ),
                  for (final c in categories)
                    DropdownMenuItem<int?>(
                      value: c.id,
                      child: Row(
                        children: [
                          CategoryIconBadge(
                            iconKey: c.icon,
                            colorHex: c.colorHex,
                            size: 24,
                            borderRadius: 7,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              c.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
                onChanged: _isBusy
                    ? null
                    : (v) => setState(() => _categoryId = v),
              ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _merchantController,
              enabled: !_isBusy,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: isTransfer
                    ? 'Keterangan (opsional)'
                    : 'Merchant (opsional)',
                hintText: isTransfer
                    ? 'Contoh: Top up GoPay'
                    : 'Contoh: Warung Kopi',
              ),
            ),
            const SizedBox(height: 14),
            TextFormField(
              controller: _noteController,
              enabled: !_isBusy,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
                hintText: 'Tambahkan catatan singkat jika perlu',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  flex: 3,
                  child: OutlinedButton(
                    onPressed: _isBusy ? null : _pickDate,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 13,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SolarIcon(
                          SolarIcons.calendar,
                          style: SolarIconStyle.boldDuotone,
                          size: 18,
                          color: AppTheme.primaryTeal,
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            _formatDateOnly(_date),
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.inkPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: OutlinedButton(
                    onPressed: _isBusy ? null : _pickTime,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 13,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const SolarIcon(
                          SolarIcons.clockCircle,
                          style: SolarIconStyle.boldDuotone,
                          size: 18,
                          color: AppTheme.primaryTeal,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          _formatTimeOnly(_date),
                          style: AppTheme.numericStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _isBusy
                  ? null
                  : () {
                      _walletId = effectiveWalletId;
                      _targetWalletId = effectiveTargetId;
                      _categoryId = effectiveCategoryId;
                      _save(wallets);
                    },
              icon: _saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const SolarIcon(
                      SolarIcons.checkCircle,
                      style: SolarIconStyle.boldDuotone,
                      size: 18,
                      color: Colors.white,
                    ),
              label: Text(
                _isEdit && widget.existing!.needsReview
                    ? 'Simpan & Validasi'
                    : (_isEdit ? 'Simpan Perubahan' : 'Simpan Transaksi'),
              ),
            ),
            if (_isEdit) ...[
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _isBusy ? null : _confirmAndDelete,
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.expenseRed,
                  backgroundColor: AppTheme.expenseTint.withValues(alpha: 0.45),
                  side: BorderSide(
                    color: AppTheme.expenseRed.withValues(alpha: 0.35),
                  ),
                ),
                icon: _deleting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppTheme.expenseRed,
                        ),
                      )
                    : const SolarIcon(
                        SolarIcons.trashBinTrash,
                        style: SolarIconStyle.boldDuotone,
                        size: 18,
                        color: AppTheme.expenseRed,
                      ),
                label: const Text('Hapus Transaksi'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TypePillSelector extends StatelessWidget {
  final String selected;
  final bool enabled;
  final ValueChanged<String> onSelected;

  const _TypePillSelector({
    required this.selected,
    required this.enabled,
    required this.onSelected,
  });

  static const _options =
      <(String value, String label, String icon, Color activeColor)>[
        ('expense', 'Keluar', SolarIcons.billList, AppTheme.expenseRed),
        ('income', 'Masuk', SolarIcons.banknote2, AppTheme.incomeGreen),
        (
          'transfer',
          'Transfer',
          SolarIcons.transferHorizontal,
          AppTheme.primaryTeal,
        ),
      ];

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppTheme.mutedSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.coolBorder),
      ),
      child: Row(
        children: [
          for (final opt in _options)
            Expanded(
              child: GestureDetector(
                onTap: enabled ? () => onSelected(opt.$1) : null,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(
                    vertical: 9,
                    horizontal: 6,
                  ),
                  decoration: BoxDecoration(
                    color: selected == opt.$1
                        ? AppTheme.cardSurface
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    border: selected == opt.$1
                        ? Border.all(color: opt.$4.withValues(alpha: 0.35))
                        : null,
                    boxShadow: selected == opt.$1
                        ? [
                            BoxShadow(
                              color: AppTheme.inkPrimary.withValues(
                                alpha: 0.05,
                              ),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SolarIcon(
                        opt.$3,
                        style: selected == opt.$1
                            ? SolarIconStyle.boldDuotone
                            : SolarIconStyle.linear,
                        size: 16,
                        color: selected == opt.$1
                            ? opt.$4
                            : AppTheme.inkSecondary,
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          opt.$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: selected == opt.$1
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: selected == opt.$1
                                ? opt.$4
                                : AppTheme.inkSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
