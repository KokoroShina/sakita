import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/rupiah_input_formatter.dart';
import '../../../../core/widgets/wallet_brand_badge.dart';
import '../providers/wallet_providers.dart';

Future<void> showWalletFormSheet(BuildContext context, {Wallet? existing}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppTheme.cardSurface,
    builder: (_) => WalletFormSheet(existing: existing),
  );
}

class _WalletPreset {
  final String label;
  final String name;
  final String type;
  final String? packageHint;

  const _WalletPreset({
    required this.label,
    required this.name,
    required this.type,
    required this.packageHint,
  });
}

class WalletFormSheet extends ConsumerStatefulWidget {
  final Wallet? existing;

  const WalletFormSheet({super.key, this.existing});

  @override
  ConsumerState<WalletFormSheet> createState() => _WalletFormSheetState();
}

class _WalletFormSheetState extends ConsumerState<WalletFormSheet> {
  static const _presets = <_WalletPreset>[
    _WalletPreset(
      label: 'BCA',
      name: 'BCA',
      type: 'bank',
      packageHint: 'com.bca',
    ),
    _WalletPreset(
      label: 'GoPay',
      name: 'GoPay',
      type: 'ewallet',
      packageHint: 'com.gojek.gopay',
    ),
    _WalletPreset(
      label: 'DANA',
      name: 'DANA',
      type: 'ewallet',
      packageHint: 'id.dana',
    ),
    _WalletPreset(
      label: 'OVO',
      name: 'OVO',
      type: 'ewallet',
      packageHint: 'ovo.id',
    ),
    _WalletPreset(
      label: 'SeaBank',
      name: 'SeaBank',
      type: 'bank',
      packageHint: 'id.co.bankbkemobile.digitalbank',
    ),
    _WalletPreset(
      label: 'Tunai',
      name: 'Tunai',
      type: 'cash',
      packageHint: null,
    ),
  ];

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
      text: w == null ? '' : CurrencyFormatter.formatNumber(w.balance),
    );
    _type = w?.type ?? 'bank';
    final rawHint = w?.packageNameHint;
    final hint = rawHint != null
        ? AppConstants.normalizePackageName(rawHint)
        : null;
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

  void _applyPreset(_WalletPreset preset) {
    setState(() {
      _nameController.text = preset.name;
      _type = preset.type;
      _packageHint = preset.packageHint;
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    final repo = ref.read(walletRepositoryProvider);
    final name = _nameController.text.trim();
    final balance = RupiahInputFormatter.parse(_balanceController.text);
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
    final currentName = _nameController.text.trim();

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 22 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  WalletBrandBadge(
                    walletName: currentName.isEmpty ? 'Dompet' : currentName,
                    walletType: _type,
                    packageNameHint: _packageHint,
                    size: 42,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isEdit ? 'Edit Dompet' : 'Tambah Dompet',
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.4,
                            color: AppTheme.inkPrimary,
                          ),
                        ),
                        Text(
                          _isEdit
                              ? 'Perbarui detail, saldo, atau tautan aplikasi'
                              : 'Pilih cepat merek populer atau isi manual',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppTheme.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (!_isEdit) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final preset in _presets)
                      _PresetWalletChip(
                        preset: preset,
                        selected:
                            currentName.toLowerCase() ==
                                preset.name.toLowerCase() &&
                            _type == preset.type,
                        onTap: () => _applyPreset(preset),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Nama Dompet',
                  hintText: 'cth: BCA Tahapan, GoPay, Dompet Tunai',
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Nama dompet wajib diisi'
                    : null,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                key: ValueKey('wallet_type_$_type'),
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Tipe'),
                items: const [
                  DropdownMenuItem(value: 'bank', child: Text('Bank')),
                  DropdownMenuItem(value: 'ewallet', child: Text('e-Wallet')),
                  DropdownMenuItem(value: 'cash', child: Text('Tunai')),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _type = v);
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _balanceController,
                keyboardType: TextInputType.number,
                inputFormatters: const [RupiahInputFormatter()],
                style: AppTheme.numericStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
                decoration: InputDecoration(
                  labelText: _isEdit ? 'Saldo Saat Ini' : 'Saldo Awal',
                  prefixText: 'Rp ',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Saldo wajib diisi' : null,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String?>(
                key: ValueKey('wallet_pkg_$_packageHint'),
                initialValue: _packageHint,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Tautkan Aplikasi Keuangan (opsional)',
                  helperText: 'Dipakai untuk mencocokkan notifikasi otomatis',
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
              const SizedBox(height: 22),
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

class _PresetWalletChip extends StatelessWidget {
  final _WalletPreset preset;
  final bool selected;
  final VoidCallback onTap;

  const _PresetWalletChip({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final spec = WalletBrandHelper.resolve(
      walletName: preset.name,
      walletType: preset.type,
      packageNameHint: preset.packageHint,
    );

    return Material(
      color: selected ? spec.tintColor : AppTheme.mistCanvas,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? spec.primaryColor : AppTheme.coolBorder,
              width: selected ? 1.4 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: spec.primaryColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                preset.label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? spec.primaryColor : AppTheme.inkPrimary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
