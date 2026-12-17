import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/transaction_item.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../wallets/presentation/providers/wallet_providers.dart';
import '../providers/transaction_providers.dart';

/// Opens the manual transaction form. When [existing] is provided the form
/// edits it; saving an edit also marks it as reviewed (`needsReview = false`).
Future<void> showManualTransactionSheet(
  BuildContext context, {
  TransactionItem? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => ManualTransactionSheet(existing: existing),
  );
}

class ManualTransactionSheet extends ConsumerStatefulWidget {
  final TransactionItem? existing;

  const ManualTransactionSheet({super.key, this.existing});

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

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = e?.type ?? 'expense';
    _walletId = e?.walletId;
    _targetWalletId = e?.targetWalletId;
    _categoryId = e?.categoryId;
    _date = (e == null ? null : DateTime.tryParse(e.transactionDate)?.toLocal()) ??
        DateTime.now();
    _amountController = TextEditingController(
      text: e == null ? '' : e.amount.toString(),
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

  Future<void> _createDefaultWallet() async {
    final db = ref.read(databaseHelperProvider);
    final wallet = await db.ensureDefaultCashWallet();
    ref.read(dbRevisionProvider.notifier).bump();
    if (mounted) setState(() => _walletId = wallet.id);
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
    final amount = CurrencyFormatter.parseDigits(_amountController.text);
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

  String _formatDate(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}/${two(d.month)}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final walletsAsync = ref.watch(walletsListProvider);
    final categoriesAsync = ref.watch(categoriesProvider);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
      child: walletsAsync.when(
        loading: () => const SizedBox(
          height: 200,
          child: Center(child: CircularProgressIndicator()),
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
    final theme = Theme.of(context);

    if (wallets.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.account_balance_wallet_outlined,
              size: 48,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(height: 12),
            const Text(
              'Belum ada dompet. Buat dompet dulu untuk mencatat transaksi.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _createDefaultWallet,
              icon: const Icon(Icons.add_rounded),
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
            Text(
              _isEdit ? 'Edit Transaksi' : 'Catat Transaksi',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'expense',
                  label: Text('Pengeluaran'),
                  icon: Icon(Icons.arrow_upward_rounded),
                ),
                ButtonSegment(
                  value: 'income',
                  label: Text('Pemasukan'),
                  icon: Icon(Icons.arrow_downward_rounded),
                ),
                ButtonSegment(
                  value: 'transfer',
                  label: Text('Transfer'),
                  icon: Icon(Icons.swap_horiz_rounded),
                ),
              ],
              selected: {_type},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() {
                _type = s.first;
                _categoryId = null;
              }),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountController,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(
                labelText: 'Nominal',
                prefixText: 'Rp ',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                final amount = CurrencyFormatter.parseDigits(v ?? '');
                return amount <= 0 ? 'Nominal harus lebih dari 0' : null;
              },
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<int>(
              key: ValueKey('wallet-$effectiveWalletId'),
              initialValue: effectiveWalletId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: isTransfer ? 'Dompet Asal' : 'Dompet',
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final w in wallets)
                  DropdownMenuItem<int>(
                    value: w.id,
                    child: Text(
                      '${w.name} • ${CurrencyFormatter.formatRupiah(w.balance)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _walletId = v),
            ),
            const SizedBox(height: 16),
            if (isTransfer)
              DropdownButtonFormField<int>(
                key: ValueKey('target-$effectiveTargetId'),
                initialValue: effectiveTargetId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Dompet Tujuan',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final w in wallets)
                    DropdownMenuItem<int>(
                      value: w.id,
                      child: Text(w.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                validator: (v) {
                  if (v == null) return 'Pilih dompet tujuan';
                  if (v == effectiveWalletId) {
                    return 'Dompet asal dan tujuan tidak boleh sama';
                  }
                  return null;
                },
                onChanged: (v) => setState(() => _targetWalletId = v),
              )
            else
              DropdownButtonFormField<int?>(
                key: ValueKey('cat-$_type-$effectiveCategoryId'),
                initialValue: effectiveCategoryId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Kategori',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<int?>(
                    value: null,
                    child: Text('Tanpa kategori'),
                  ),
                  for (final c in categories)
                    DropdownMenuItem<int?>(
                      value: c.id,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                ],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _merchantController,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: isTransfer ? 'Keterangan (opsional)' : 'Merchant (opsional)',
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _noteController,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: _pickDate,
              icon: const Icon(Icons.calendar_today_rounded),
              label: Text('Tanggal: ${_formatDate(_date)}'),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving
                  ? null
                  : () {
                      // Persist effective selections before validating/saving.
                      _walletId = effectiveWalletId;
                      _targetWalletId = effectiveTargetId;
                      _categoryId = effectiveCategoryId;
                      _save(wallets);
                    },
              child: Text(
                _isEdit && widget.existing!.needsReview
                    ? 'Simpan & Validasi'
                    : (_isEdit ? 'Simpan Perubahan' : 'Simpan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
