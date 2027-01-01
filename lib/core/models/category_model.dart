class CategoryModel {
  final int? id;
  final String name;
  final String type; // 'expense', 'income'
  final String icon;
  final String colorHex;
  final bool isDefault;

  const CategoryModel({
    this.id,
    required this.name,
    required this.type,
    required this.icon,
    this.colorHex = '#64748B',
    this.isDefault = false,
  });

  CategoryModel copyWith({
    int? id,
    String? name,
    String? type,
    String? icon,
    String? colorHex,
    bool? isDefault,
  }) {
    return CategoryModel(
      id: id ?? this.id,
      name: name ?? this.name,
      type: type ?? this.type,
      icon: icon ?? this.icon,
      colorHex: colorHex ?? this.colorHex,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'name': name,
      'type': type,
      'icon': icon,
      'color_hex': colorHex,
      'is_default': isDefault ? 1 : 0,
    };
  }

  factory CategoryModel.fromMap(Map<String, dynamic> map) {
    return CategoryModel(
      id: map['id'] as int?,
      name: map['name'] as String,
      type: map['type'] as String,
      icon: map['icon'] as String,
      colorHex: (map['color_hex'] as String?) ?? '#64748B',
      isDefault: ((map['is_default'] as num?)?.toInt() ?? 0) == 1,
    );
  }
}
