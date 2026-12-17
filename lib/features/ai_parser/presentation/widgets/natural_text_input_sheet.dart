import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/models/category_model.dart';
import '../../../../core/models/wallet.dart';
import '../../../../core/providers/core_providers.dart';
import '../../../../core/utils/currency_formatter.dart';
import '../../../notifications/domain/privacy_gate.dart';
import '../../data/ai_parsing_service.dart';
import '../../domain/parsed_transaction_draft.dart';
import '../providers/ai_parser_providers.dart';

/// Opens the bottom sheet for natural Indonesian text entry + 1-tap AI
/// confirmation flow (`MVP Blueprint` Alur 3).
Future<void> showNaturalTextInputSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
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
  final FocusNode _focusNode = FocusNode();

  bool _isAnalyzing = false;
  bool _isSaving = false;
  String? _errorMessage;
  String? _queuedMessage;

  ParsedTransactionDraft? _draft;
  List<Wallet> _wallets = const [];
  List<CategoryModel> _categories = const [];
  int? _selectedWalletId;
  int? _selectedCategoryId;
  bool _needsReview = false;

  @override
  void dispose() {
    _textController.dispose();
    _focusNode.dispose();
    super.dispose();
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

      final categoryType = draft.type == 'income' ? 'income' : 'expense';
      final categories = draft.type == 'transfer'
          ? <CategoryModel>[]
          : await db.getCategories(type: categoryType);
      final suggestedCategory = draft.type == 'transfer'
          ? null
          : await db.findCategoryByHint(
              draft.categoryHint,
              type: categoryType,
            );

      if (!mounted) return;
      setState(() {
        _isAnalyzing = false;
        _draft = draft;
        _wallets = wallets;
        _categories = categories;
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

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      final queueRunner = ref.read(offlineQueueRunnerProvider);
      await queueRunner.saveParsedDraft(
        draft: draft,
        rawText: _textController.text.trim(),
        source: 'natural_text',
        overrideWalletId: _selectedWalletId,
        overrideCategoryId: _selectedCategoryId,
        overrideNeedsReview: _needsReview,
      );

      if (!mounted) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      Navigator.of(context).pop();
      messenger?.showSnackBar(
        SnackBar(
          content: Text(
            'Transaksi ${CurrencyFormatter.formatRupiah(draft.amount)} berhasil dicatat!',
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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Icon(Icons.auto_awesome_rounded, color: colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Catat Cepat via AI',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        'Ketik santai dalam bahasa Indonesia, konfirmasi 1 ketuk.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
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
                decoration: InputDecoration(
                  hintText: 'Contoh: nasi padang 24rb tunai',
                  filled: true,
                  fillColor: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.45,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  prefixIcon: const Icon(Icons.edit_note_rounded),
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
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                icon: _isAnalyzing
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.bolt_rounded),
                label: Text(_isAnalyzing ? 'Menganalisis...' : 'Analisis AI'),
              ),
            ] else ...[
              _buildConfirmationCard(context, _draft!),
            ],
            if (_queuedMessage != null) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.amber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: Colors.amber.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.cloud_off_rounded,
                          color: Colors.amber,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _queuedMessage!,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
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
                  color: colorScheme.errorContainer.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.error_outline_rounded,
                      color: colorScheme.onErrorContainer,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onErrorContainer,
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

  Widget _buildConfirmationCard(
    BuildContext context,
    ParsedTransactionDraft draft,
  ) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final (typeLabel, typeColor) = switch (draft.type) {
      'income' => ('Pemasukan', const Color(0xFF10B981)),
      'transfer' => ('Transfer', const Color(0xFF3B82F6)),
      _ => ('Pengeluaran', const Color(0xFFEF4444)),
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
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
                  color: typeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  typeLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: typeColor,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Spacer(),
              if (_needsReview)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.flag_rounded,
                        size: 14,
                        color: Colors.amber,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Perlu Cek',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: Colors.amber.shade900,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            CurrencyFormatter.formatRupiah(draft.amount),
            style: theme.textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: typeColor,
            ),
          ),
          const SizedBox(height: 12),
          _SummaryRow(
            icon: Icons.storefront_rounded,
            label: 'Merchant',
            value: draft.merchant ?? '-',
          ),
          if (draft.note != null && draft.note!.isNotEmpty) ...[
            const SizedBox(height: 6),
            _SummaryRow(
              icon: Icons.notes_rounded,
              label: 'Catatan',
              value: draft.note!,
            ),
          ],
          const SizedBox(height: 12),
          if (_wallets.isNotEmpty)
            _DropdownSelectorRow<int>(
              label: 'Dompet',
              icon: Icons.account_balance_wallet_rounded,
              value: _selectedWalletId,
              items: _wallets
                  .where((w) => w.id != null)
                  .map(
                    (w) => DropdownMenuItem<int>(
                      value: w.id!,
                      child: Text(
                        '${w.name} (${CurrencyFormatter.formatRupiah(w.balance)})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                setState(() => _selectedWalletId = value);
              },
            ),
          if (draft.type != 'transfer' && _categories.isNotEmpty) ...[
            const SizedBox(height: 10),
            _DropdownSelectorRow<int>(
              label: 'Kategori',
              icon: Icons.category_rounded,
              value: _selectedCategoryId,
              items: _categories
                  .where((c) => c.id != null)
                  .map(
                    (c) => DropdownMenuItem<int>(
                      value: c.id!,
                      child: Text(c.name, overflow: TextOverflow.ellipsis),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                setState(() => _selectedCategoryId = value);
              },
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              OutlinedButton(
                onPressed: _isSaving ? null : _resetToInput,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('Ubah Teks'),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _isSaving ? null : _confirmAndSave,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: _isSaving
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: colorScheme.onPrimary,
                          ),
                        )
                      : const Icon(Icons.check_circle_rounded),
                  label: Text(_isSaving ? 'Menyimpan...' : 'Simpan (1 Ketuk)'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _SummaryRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Row(
      children: [
        Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Text(
          '$label:',
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            value,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _DropdownSelectorRow<T> extends StatelessWidget {
  final String label;
  final IconData icon;
  final T? value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  const _DropdownSelectorRow({
    required this.label,
    required this.icon,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final hasMatchingValue = items.any((item) => item.value == value);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.7),
        ),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<T>(
                isExpanded: true,
                value: hasMatchingValue ? value : null,
                items: items,
                onChanged: onChanged,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
