import '../data/ai_parsing_service.dart';

/// Structured transaction extraction result produced by [AiParsingService].
class ParsedTransactionDraft {
  final bool isFinancialTransaction;
  final String type; // 'expense', 'income', 'transfer'
  final int amount;
  final String? walletHint;
  final String? categoryHint;
  final String? merchant;
  final String? note;
  final bool needsReview;

  const ParsedTransactionDraft({
    required this.isFinancialTransaction,
    required this.type,
    required this.amount,
    this.walletHint,
    this.categoryHint,
    this.merchant,
    this.note,
    required this.needsReview,
  });

  const ParsedTransactionDraft.nonFinancial({this.note})
    : isFinancialTransaction = false,
      type = 'expense',
      amount = 0,
      walletHint = null,
      categoryHint = null,
      merchant = null,
      needsReview = false;

  ParsedTransactionDraft copyWith({
    bool? isFinancialTransaction,
    String? type,
    int? amount,
    String? walletHint,
    String? categoryHint,
    String? merchant,
    String? note,
    bool? needsReview,
  }) {
    return ParsedTransactionDraft(
      isFinancialTransaction:
          isFinancialTransaction ?? this.isFinancialTransaction,
      type: type ?? this.type,
      amount: amount ?? this.amount,
      walletHint: walletHint ?? this.walletHint,
      categoryHint: categoryHint ?? this.categoryHint,
      merchant: merchant ?? this.merchant,
      note: note ?? this.note,
      needsReview: needsReview ?? this.needsReview,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'is_financial_transaction': isFinancialTransaction,
      'type': type,
      'amount': amount,
      'wallet_hint': walletHint,
      'category_hint': categoryHint,
      'merchant': merchant,
      'note': note,
      'needs_review': needsReview,
    };
  }

  factory ParsedTransactionDraft.fromJson(Map<String, dynamic> json) {
    final isFinancial = _parseBool(json['is_financial_transaction']);
    final rawType = json['type']?.toString().trim().toLowerCase();
    final normalizedType = switch (rawType) {
      'income' => 'income',
      'transfer' => 'transfer',
      _ => 'expense',
    };

    final parsedAmount = _parseAmount(json['amount']);

    return ParsedTransactionDraft(
      isFinancialTransaction: isFinancial,
      type: normalizedType,
      amount: parsedAmount < 0 ? parsedAmount.abs() : parsedAmount,
      walletHint: _cleanNullableString(json['wallet_hint']),
      categoryHint: _cleanNullableString(json['category_hint']),
      merchant: _cleanNullableString(json['merchant'] ?? json['merchant_name']),
      note: _cleanNullableString(json['note']),
      needsReview: _parseBool(json['needs_review']),
    );
  }

  static bool _parseBool(Object? value) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.trim().toLowerCase();
      return lower == 'true' || lower == '1' || lower == 'yes';
    }
    return false;
  }

  static int _parseAmount(Object? value) {
    if (value == null) return 0;
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isEmpty) return 0;
      final asDouble = double.tryParse(trimmed);
      if (asDouble != null && !trimmed.contains(RegExp(r'\.\d{3}$'))) {
        return asDouble.round();
      }
      return AiParsingService.parseIndonesianSlangAmount(trimmed) ?? 0;
    }
    return 0;
  }

  static String? _cleanNullableString(Object? value) {
    if (value == null) return null;
    final trimmed = value.toString().trim();
    if (trimmed.isEmpty || trimmed.toLowerCase() == 'null') return null;
    return trimmed;
  }
}
