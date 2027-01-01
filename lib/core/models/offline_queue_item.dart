class OfflineQueueItem {
  final int? id;
  final String source; // 'notification', 'natural_text'
  final String rawText;
  final String? imagePath;
  final String? packageName;
  final String status; // 'pending', 'processing', 'failed'
  final int retryCount;
  final String createdAt; // ISO-8601 UTC

  const OfflineQueueItem({
    this.id,
    required this.source,
    required this.rawText,
    this.imagePath,
    this.packageName,
    this.status = 'pending',
    this.retryCount = 0,
    required this.createdAt,
  });

  OfflineQueueItem copyWith({
    int? id,
    String? source,
    String? rawText,
    String? imagePath,
    String? packageName,
    String? status,
    int? retryCount,
    String? createdAt,
  }) {
    return OfflineQueueItem(
      id: id ?? this.id,
      source: source ?? this.source,
      rawText: rawText ?? this.rawText,
      imagePath: imagePath ?? this.imagePath,
      packageName: packageName ?? this.packageName,
      status: status ?? this.status,
      retryCount: retryCount ?? this.retryCount,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'source': source,
      'raw_text': rawText,
      'image_path': imagePath,
      'package_name': packageName,
      'status': status,
      'retry_count': retryCount,
      'created_at': createdAt,
    };
  }

  factory OfflineQueueItem.fromMap(Map<String, dynamic> map) {
    return OfflineQueueItem(
      id: map['id'] as int?,
      source: map['source'] as String,
      rawText: map['raw_text'] as String,
      imagePath: map['image_path'] as String?,
      packageName: map['package_name'] as String?,
      status: (map['status'] as String?) ?? 'pending',
      retryCount: (map['retry_count'] as num?)?.toInt() ?? 0,
      createdAt: map['created_at'] as String,
    );
  }
}
