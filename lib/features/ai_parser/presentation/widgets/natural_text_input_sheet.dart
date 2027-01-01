import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:solar_iconkit/solar_iconkit.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../../core/utils/rupiah_input_formatter.dart';
import '../../../../core/widgets/category_icon_badge.dart';
import '../../../../core/widgets/wallet_brand_badge.dart';
import '../../../notifications/domain/privacy_gate.dart';
import '../../data/ai_parsing_service.dart';
import '../../domain/parsed_transaction_draft.dart';
import '../providers/ai_parser_providers.dart';

/// Opens the bottom sheet for natural Indonesian text entry + 1-tap AI
/// confirmation flow (`MVP Blueprint` Alur 3) with inline quick-edit.
Future<void> showNaturalTextInputSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => const NaturalTextInputSheet(),
  );
}

class NaturalTextInputSheet extends ConsumerStatefulWidget {
  const NaturalTextInputSheet({super.key});

  @override
  ConsumerState<NaturalTextInputSheet> createState() =>
      _NaturalTextInputSheetState();
}

class _NaturalTextInputSheetState extends ConsumerState<NaturalTextInputSheet> {
  static const List<String> _examplePrompts = [
    'nasi padang 24rb tunai',
    'kopi susu goceng gopay',
    'bensin 50k dana',
  ];

  final TextEditingController _textController = TextEditingController();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _merchantController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  bool _isAnalyzing = false;
  bool _isSaving = false;
  String? _errorMessage;
  String? _queuedMessage;

  ParsedTransactionDraft? _draft;
  List<Wallet> _wallets = const [];
  List<CategoryModel> _allCategories = const [];
  String _editType = 'expense';
  int? _selectedWalletId;
  int? _selectedCategoryId;
  bool _needsReview = false;

  @override
  void dispose() {
    _textController.dispose();
    _amountController.dispose();
    _merchantController.dispose();
    _noteController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  List<CategoryModel> get _filteredCategories {
    if (_editType == 'transfer') return const [];
    return _allCategories.where((c) => c.type == _editType).toList();
  }

  Future<void> _analyzeText() async {
    final rawText = _textController.text.trim();
    if (rawText.isEmpty) {
      setState(() {
        _errorMessage = 'Ketik catatan transaksi terlebih dahulu.';
        _queuedMessage = null;
      });
      return;
    }

    FocusScope.of(context).unfocus();

    if (PrivacyGate.shouldBlock(rawText)) {
      setState(() {
        _errorMessage =
            'Diblokir oleh Pre-LLM Privacy Gate: teks mengandung kata sensitif (OTP/PIN/Password) atau promosi sehingga tidak dikirim ke AI.';
        _queuedMessage = null;
        _draft = null;
      });
      return;
    }

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
      _queuedMessage = null;
      _draft = null;
    });

    final queueRunner = ref.read(offlineQueueRunnerProvider);
    final aiService = ref.read(aiParsingServiceProvider);
    final db = ref.read(databaseHelperProvider);

    try {
      final online = await queueRunner.isOnline();
      if (!online) {
        await queueRunner.enqueueForLater(
          rawText: rawText,
          source: 'natural_text',
        );
        if (!mounted) return;
        setState(() {
          _isAnalyzing = false;
          _queuedMessage =
              'Perangkat sedang offline. Catatan disimpan ke Antrean Offline dan akan otomatis diproses saat internet kembali.';
        });
        return;
      }

      final draft = await aiService.parseText(rawText);
      if (!mounted) return;

      if (!draft.isFinancialTransaction) {
        setState(() {
          _isAnalyzing = false;
          _errorMessage =
              'AI tidak mendeteksi transaksi finansial pada teks tersebut. Coba sertakan nominal, misalnya "nasi padang 24rb tunai".';
        });
        return;
      }

      var wallets = await db.getWallets();
      if (wallets.isEmpty) {
        await db.ensureDefaultCashWallet();
        wallets = await db.getWallets();
      }
      final suggestedWallet =
          await db.findWalletByHintOrPackage(walletHint: draft.walletHint) ??
          wallets.first;

      final allCategories = await db.getCategories();
      final categoryType = draft.type == 'income' ? 'income' : 'expense';
      final suggestedCategory = draft.type == 'transfer'
          ? null
          : await db.findCategoryByHint(
              draft.categoryHint,
              type: categoryType,
            );

      if (!mounted) return;
      _amountController.text = draft.amount > 0
          ? CurrencyFormatter.formatNumber(draft.amount)
          : '';
      _merchantController.text = draft.merchant ?? '';
      _noteController.text = draft.note ?? '';

      setState(() {
        _isAnalyzing = false;
        _draft = draft;
        _editType = draft.type;
        _wallets = wallets;
        _allCategories = allCategories;
        _selectedWalletId = suggestedWallet.id;
        _selectedCategoryId = suggestedCategory?.id;
        _needsReview = draft.needsReview || draft.amount <= 0;
      });
    } on AiParsingException catch (e) {
      if (e.isRetryableOffline) {
        await queueRunner.enqueueForLater(
          rawText: rawText,
          source: 'natural_text',
        );
        if (!mounted) return;
        setState(() {
          _isAnalyzing = false;
          _queuedMessage =
              '${e.message}. Catatan otomatis masuk ke Antrean Offline dan akan diproses ulang saat koneksi & kuota tersedia.';
        });
      } else {
        if (!mounted) return;
        setState(() {
          _isAnalyzing = false;
          _errorMessage = e.message;
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isAnalyzing = false;
        _errorMessage = 'Terjadi kesalahan saat menganalisis teks: $e';
      });
    }
  }

  Future<void> _confirmAndSave() async {
    final draft = _draft;
    if (draft == null || _isSaving) return;

    final editedAmount = RupiahInputFormatter.parse(_amountController.text);
    if (editedAmount <= 0) {
      setState(() {
        _errorMessage = 'Nominal harus lebih dari 0 sebelum disimpan.';
      });
      return;
    }

    final editedMerchant = _merchantController.text.trim();
    final editedNote = _noteController.text.trim();
    final effectiveCategoryId =
        _editType == 'transfer' ||
            !_filteredCategories.any((c) => c.id == _selectedCategoryId)
        ? null
        : _selectedCategoryId;

    final finalDraft = ParsedTransactionDraft(
      isFinancialTransaction: true,
      type: _editType,
      amount: editedAmount,
      walletHint: draft.walletHint,
      categoryHint: draft.categoryHint,
      merchant: editedMerchant.isEmpty ? null : editedMerchant,
      note: editedNote.isEmpty ? null : editedNote,
      needsReview: false,
    );

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final queueRunner = ref.read(offlineQueueRunnerProvider);
      await queueRunner.saveParsedDraft(
        draft: finalDraft,
        rawText: _textController.text.trim(),
        source: 'natural_text',
        overrideWalletId: _selectedWalletId,
        overrideCategoryId: effectiveCategoryId,
        overrideNeedsReview: false,
      );

      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Transaksi ${CurrencyFormatter.formatRupiah(editedAmount)} berhasil dicatat!',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Gagal menyimpan transaksi: $e';
      });
    }
  }

  void _resetToInput() {
    setState(() {
      _draft = null;
      _errorMessage = null;
      _queuedMessage = null;
    });
    _focusNode.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppTheme.tealTint,
                    borderRadius: BorderRadius.circular(13),
                  ),
                  alignment: Alignment.center,
                  child: const SolarIcon(
                    SolarIcons.starsMinimalistic,
                    style: SolarIconStyle.boldDuotone,
                    size: 22,
                    color: AppTheme.primaryTeal,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Ketik Santai AI',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4,
                          color: AppTheme.inkPrimary,
                        ),
                      ),
                      Text(
                        'Ketik santai dalam bahasa Indonesia, koreksi cepat lalu simpan.',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppTheme.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const SolarIcon(
                    SolarIcons.closeCircle,
                    style: SolarIconStyle.linear,
                    size: 22,
                    color: AppTheme.inkSecondary,
                  ),
                  tooltip: 'Tutup',
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_draft == null) ...[
              TextField(
                controller: _textController,
                focusNode: _focusNode,
                minLines: 2,
                maxLines: 4,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _analyzeText(),
                decoration: const InputDecoration(
                  hintText: 'Contoh: nasi padang 24rb tunai',
                  prefixIcon: Padding(
                    padding: EdgeInsets.all(12),
                    child: SolarIcon(
                      SolarIcons.magicWand3,
                      style: SolarIconStyle.boldDuotone,
                      size: 20,
                      color: AppTheme.primaryTeal,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: _examplePrompts
                    .map(
                      (sample) => ActionChip(
                        label: Text(sample),
                        avatar: const SolarIcon(
                          SolarIcons.starsMinimalistic,
                          style: SolarIconStyle.linear,
                          size: 14,
                          color: AppTheme.primaryTeal,
                        ),
                        onPressed: _isAnalyzing
                            ? null
                            : () {
                                _textController.text = sample;
                                setState(() {
                                  _errorMessage = null;
                                  _queuedMessage = null;
                                });
                              },
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _isAnalyzing ? null : _analyzeText,
                icon: _isAnalyzing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const SolarIcon(
                        SolarIcons.bolt,
                        style: SolarIconStyle.boldDuotone,
                        size: 18,
                        color: Colors.white,
                      ),
                label: Text(_isAnalyzing ? 'Menganalisis...' : 'Analisis AI'),
              ),
            ] else ...[
              _buildConfirmationCard(context),
            ],
            if (_queuedMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppTheme.warningTint,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.warningAmber.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SolarIcon(
                          SolarIcons.cloudUpload,
                          style: SolarIconStyle.boldDuotone,
                          size: 20,
                          color: AppTheme.warningAmber,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _queuedMessage!,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppTheme.inkPrimary,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Mengerti & Tutup'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_errorMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.expenseTint,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppTheme.expenseRed.withValues(alpha: 0.25),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SolarIcon(
                      SolarIcons.infoCircle,
                      style: SolarIconStyle.boldDuotone,
                      size: 19,
                      color: AppTheme.expenseRed,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppTheme.expenseRed,
                          height: 1.35,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildConfirmationCard(BuildContext context) {
    final (typeLabel, typeColor, typeTint) = switch (_editType) {
      'income' => ('Pemasukan', AppTheme.incomeGreen, AppTheme.incomeTint),
      'transfer' => ('Transfer', AppTheme.primaryTeal, AppTheme.tealTint),
      _ => ('Pengeluaran', AppTheme.expenseRed, AppTheme.expenseTint),
    };

    final categories = _filteredCategories;
    final matchingCategoryId = categories.any((c) => c.id == _selectedCategoryId)
        ? _selectedCategoryId
        : null;
    final matchingWalletId = _wallets.any((w) => w.id == _selectedWalletId)
        ? _selectedWalletId
        : (_wallets.isNotEmpty ? _wallets.first.id : null);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardDecoration(radius: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: typeTint,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  typeLabel,
                  style: TextStyle(
                    color: typeColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 11.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Edit langsung bila perlu',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: AppTheme.inkTertiary,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (_needsReview)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: AppTheme.warningTint,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SolarIcon(
                        SolarIcons.infoCircle,
                        style: SolarIconStyle.boldDuotone,
                        size: 13,
                        color: AppTheme.warningAmber,
                      ),
                      SizedBox(width: 4),
                      Text(
                        'Perlu Cek',
                        style: TextStyle(
                          color: AppTheme.warningAmber,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          // Inline type selector
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: AppTheme.mutedSurface,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                for (final opt in const [
                  ('expense', 'Keluar', AppTheme.expenseRed),
                  ('income', 'Masuk', AppTheme.incomeGreen),
                  ('transfer', 'Transfer', AppTheme.primaryTeal),
                ])
                  Expanded(
                    child: GestureDetector(
                      onTap: _isSaving
                          ? null
                          : () {
                              setState(() {
                                _editType = opt.$1;
                                if (_editType == 'transfer') {
                                  _selectedCategoryId = null;
                                } else if (!_filteredCategories.any(
                                  (c) => c.id == _selectedCategoryId,
                                )) {
                                  _selectedCategoryId =
                                      _filteredCategories.isNotEmpty
                                      ? _filteredCategories.first.id
                                      : null;
                                }
                              });
                            },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 140),
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        decoration: BoxDecoration(
                          color: _editType == opt.$1
                              ? AppTheme.cardSurface
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(9),
                          border: _editType == opt.$1
                              ? Border.all(
                                  color: opt.$3.withValues(alpha: 0.35),
                                )
                              : null,
                        ),
                        child: Text(
                          opt.$2,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: _editType == opt.$1
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _editType == opt.$1
                                ? opt.$3
                                : AppTheme.inkSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Inline editable amount
          TextField(
            controller: _amountController,
            enabled: !_isSaving,
            keyboardType: TextInputType.number,
            inputFormatters: const [RupiahInputFormatter()],
            style: AppTheme.numericStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: typeColor,
            ),
            onChanged: (_) {
              if (_errorMessage != null) {
                setState(() => _errorMessage = null);
              }
            },
            decoration: const InputDecoration(
              labelText: 'Nominal',
              prefixText: 'Rp ',
              hintText: '0',
            ),
          ),
          const SizedBox(height: 10),
          // Inline editable merchant
          TextField(
            controller: _merchantController,
            enabled: !_isSaving,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Merchant / Judul',
              hintText: 'Contoh: Warung Padang',
            ),
          ),
          const SizedBox(height: 10),
          // Inline editable note
          TextField(
            controller: _noteController,
            enabled: !_isSaving,
            maxLines: 2,
            minLines: 1,
            decoration: const InputDecoration(
              labelText: 'Catatan (opsional)',
              hintText: 'Tambahkan detail singkat',
            ),
          ),
          const SizedBox(height: 10),
          if (_wallets.isNotEmpty)
            DropdownButtonFormField<int>(
              key: ValueKey('ai-wallet-$matchingWalletId'),
              initialValue: matchingWalletId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Dompet'),
              items: _wallets
                  .where((w) => w.id != null)
                  .map(
                    (w) => DropdownMenuItem<int>(
                      value: w.id!,
                      child: Row(
                        children: [
                          WalletBrandBadge.fromWallet(
                            w,
                            size: 22,
                            borderRadius: 6,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${w.name} (${CurrencyFormatter.formatRupiah(w.balance)})',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
              onChanged: _isSaving
                  ? null
                  : (value) => setState(() => _selectedWalletId = value),
            ),
          if (_editType != 'transfer' && categories.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<int?>(
              key: ValueKey('ai-cat-$_editType-$matchingCategoryId'),
              initialValue: matchingCategoryId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Kategori'),
              items: [
                const DropdownMenuItem<int?>(
                  value: null,
                  child: Text('Tanpa kategori'),
                ),
                for (final c in categories.where((c) => c.id != null))
                  DropdownMenuItem<int?>(
                    value: c.id!,
                    child: Row(
                      children: [
                        CategoryIconBadge(
                          iconKey: c.icon,
                          colorHex: c.colorHex,
                          size: 22,
                          borderRadius: 6,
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
              onChanged: _isSaving
                  ? null
                  : (value) => setState(() => _selectedCategoryId = value),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              OutlinedButton(
                onPressed: _isSaving ? null : _resetToInput,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                ),
                child: const Text('Ubah Teks'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _confirmAndSave,
                  icon: _isSaving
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
                    _isSaving ? 'Menyimpan...' : 'Simpan (1 Ketuk)',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
