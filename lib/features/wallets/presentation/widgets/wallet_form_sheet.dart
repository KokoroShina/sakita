import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../providers/wallet_providers.dart';

Future<void> showWalletFormSheet(BuildContext context, {Wallet? existing}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => WalletFormSheet(existing: existing),
  );
}

class WalletFormSheet extends ConsumerStatefulWidget {
  final Wallet? existing;

  const WalletFormSheet({super.key, this.existing});

  @override
  ConsumerState<WalletFormSheet> createState() => _WalletFormSheetState();
}

class _WalletFormSheetState extends ConsumerState<WalletFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _balanceController;
  late String _type;
  String? _packageHint;
  bool _saving = false;

  bool get _isEdit => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final w = widget.existing;
    _nameController = TextEditingController(text: w?.name ?? '');
    _balanceController = TextEditingController(
      text: w == null ? '' : w.balance.toString(),
    );
    _type = w?.type ?? 'bank';
    final hint = w?.packageNameHint;
    final known = AppConstants.supportedFinancialApps.any(
      (a) => a.packageName == hint,
    );
    _packageHint = known ? hint : null;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final repo = ref.read(walletRepositoryProvider);
    final name = _nameController.text.trim();
    final balance = CurrencyFormatter.parseDigits(_balanceController.text);
    try {
      final existing = widget.existing;
      if (existing == null) {
        await repo.createWallet(
          name: name,
          type: _type,
          initialBalance: balance,
          packageNameHint: _packageHint,
        );
      } else {
        await repo.updateWallet(
          existing.copyWith(
            name: name,
            type: _type,
            balance: balance,
            packageNameHint: _packageHint,
            clearPackageNameHint: _packageHint == null,
          ),
        );
      }
      ref.read(dbRevisionProvider.notifier).bump();
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Gagal menyimpan dompet: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isEdit ? 'Edit Dompet' : 'Tambah Dompet',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nama Dompet',
                  hintText: 'cth: BCA Tahapan, GoPay, Dompet Tunai',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Nama dompet wajib diisi'
                    : null,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(
                  labelText: 'Tipe',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'bank', child: Text('Bank')),
                  DropdownMenuItem(value: 'ewallet', child: Text('e-Wallet')),
                  DropdownMenuItem(value: 'cash', child: Text('Tunai')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _type = v);
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _balanceController,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: _isEdit ? 'Saldo Saat Ini' : 'Saldo Awal',
                  prefixText: 'Rp ',
                  border: const OutlineInputBorder(),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Saldo wajib diisi' : null,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: _packageHint,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Tautkan Aplikasi Keuangan (opsional)',
                  helperText: 'Dipakai untuk mencocokkan notifikasi otomatis',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Tidak ditautkan'),
                  ),
                  for (final app in AppConstants.supportedFinancialApps)
                    DropdownMenuItem<String?>(
                      value: app.packageName,
                      child: Text(app.displayName),
                    ),
                ],
                onChanged: (v) => setState(() => _packageHint = v),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_isEdit ? 'Simpan Perubahan' : 'Tambah Dompet'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
