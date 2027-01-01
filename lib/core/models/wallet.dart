class Wallet {
  final int? id;
  final String name;
  final String type; // 'bank', 'ewallet', 'cash'
  final int balance;
  final String? packageNameHint;
  final String createdAt;
  final String updatedAt;

  const Wallet({
    this.id,
    required this.name,
    required this.type,
    required this.balance,
    this.packageNameHint,
    required this.createdAt,
    required this.updatedAt,
  });

  Wallet copyWith({
    int? id,
    String? name,
    String? type,
    int? balance,
    String? packageNameHint,
    bool clearPackageNameHint = false,
    String? createdAt,
    String? updatedAt,
  }) {
    return Wallet(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      balance: balance ?? this.balance,
      packageNameHint: clearPackageNameHint
          ? null
          : (packageNameHint ?? this.packageNameHint),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'type': type,
      'balance': balance,
      'package_name_hint': packageNameHint,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  factory Wallet.fromMap(Map<String, dynamic> map) {
    return Wallet(
      id: map['id'] as int?,
      name: map['name'] as String,
      type: map['type'] as String,
      balance: (map['balance'] as num).toInt(),
      packageNameHint: map['package_name_hint'] as String?,
      createdAt: map['created_at'] as String,
      updatedAt: map['updated_at'] as String,
    );
  }
}
