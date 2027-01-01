class TransactionItem {
  final int? id;
  final int walletId;
  final int? targetWalletId; // Used when type == 'transfer'
  final int? categoryId;
  final String type; // 'expense', 'income', 'transfer'
  final int amount;
  final String? merchantName;
  final String? note;
  final String source; // 'notification', 'natural_text', 'manual'
  final bool needsReview;
  final String transactionDate; // ISO-8601 UTC
  final String? rawPayload;
  final String createdAt; // ISO-8601 UTC

  const TransactionItem({
    this.id,
    required this.walletId,
    this.targetWalletId,
    this.categoryId,
    required this.type,
    required this.amount,
    this.merchantName,
    this.note,
    required this.source,
    this.needsReview = false,
    required this.transactionDate,
    this.rawPayload,
    required this.createdAt,
  });

  TransactionItem copyWith({
    int? id,
    int? walletId,
    int? targetWalletId,
    bool clearTargetWalletId = false,
    int? categoryId,
    bool clearCategoryId = false,
    String? type,
    int? amount,
    String? merchantName,
    bool clearMerchantName = false,
    String? note,
    bool clearNote = false,
    String? source,
    bool? needsReview,
    String? transactionDate,
    String? rawPayload,
    String? createdAt,
  }) {
    return TransactionItem(
      id: id ?? this.id,
      walletId: walletId ?? this.walletId,
      targetWalletId: clearTargetWalletId
          ? null
          : (targetWalletId ?? this.targetWalletId),
      categoryId: clearCategoryId ? null : (categoryId ?? this.categoryId),
      type: type ?? this.type,
      amount: amount ?? this.amount,
      merchantName: clearMerchantName
          ? null
          : (merchantName ?? this.merchantName),
      note: clearNote ? null : (note ?? this.note),
      source: source ?? this.source,
      needsReview: needsReview ?? this.needsReview,
      transactionDate: transactionDate ?? this.transactionDate,
      rawPayload: rawPayload ?? this.rawPayload,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'wallet_id': walletId,
      'target_wallet_id': targetWalletId,
      'category_id': categoryId,
      'type': type,
      'amount': amount,
      'merchant_name': merchantName,
      'note': note,
      'source': source,
      'needs_review': needsReview ? 1 : 0,
      'transaction_date': transactionDate,
      'raw_payload': rawPayload,
      'created_at': createdAt,
    };
  }

  factory TransactionItem.fromMap(Map<String, dynamic> map) {
    return TransactionItem(
      id: map['id'] as int?,
      walletId: (map['wallet_id'] as num).toInt(),
      targetWalletId: (map['target_wallet_id'] as num?)?.toInt(),
      categoryId: (map['category_id'] as num?)?.toInt(),
      type: map['type'] as String,
      amount: (map['amount'] as num).toInt(),
      merchantName: map['merchant_name'] as String?,
      note: map['note'] as String?,
      source: map['source'] as String,
      needsReview: ((map['needs_review'] as num?)?.toInt() ?? 0) == 1,
      transactionDate: map['transaction_date'] as String,
      rawPayload: map['raw_payload'] as String?,
      createdAt: map['created_at'] as String,
    );
  }
}
