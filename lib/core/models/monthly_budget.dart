class MonthlyBudget {
  final int? id;
  final String yearMonth; // Format: 'YYYY-MM'
  final int totalLimit;
  final int fixedExpenses;
  final String createdAt; // ISO-8601 UTC

  const MonthlyBudget({
    this.id,
    required this.yearMonth,
    required this.totalLimit,
    this.fixedExpenses = 0,
    required this.createdAt,
  });

  MonthlyBudget copyWith({
    int? id,
    String? yearMonth,
    int? totalLimit,
    int? fixedExpenses,
    String? createdAt,
  }) {
    return MonthlyBudget(
      id: id ?? this.id,
      yearMonth: yearMonth ?? this.yearMonth,
      totalLimit: totalLimit ?? this.totalLimit,
      fixedExpenses: fixedExpenses ?? this.fixedExpenses,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'year_month': yearMonth,
      'total_limit': totalLimit,
      'fixed_expenses': fixedExpenses,
      'created_at': createdAt,
    };
  }

  factory MonthlyBudget.fromMap(Map<String, dynamic> map) {
    return MonthlyBudget(
      id: map['id'] as int?,
      yearMonth: map['year_month'] as String,
      totalLimit: (map['total_limit'] as num).toInt(),
      fixedExpenses: (map['fixed_expenses'] as num?)?.toInt() ?? 0,
      createdAt: map['created_at'] as String,
    );
  }
}
