/// 共享联系人快照。
///
/// 这是手机端与 PC Hub 之间的同步契约，不依赖 Flutter、Excel 或任何 UI。
class CustomerContact {
  CustomerContact({
    required this.uid,
    required this.name,
    required this.phone,
    this.phone2,
    required this.tag,
    required this.rating,
    required this.createdAt,
    required Map<String, dynamic> note,
    required this.version,
    required this.updatedAt,
    this.deletedAt,
  }) : note = Map<String, dynamic>.unmodifiable(note);

  final String uid;
  final String name;
  final String phone;
  final String? phone2;
  final String tag;
  final int rating;
  final DateTime createdAt;
  final Map<String, dynamic> note;
  final int version;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  bool get deleted => deletedAt != null;

  /// 从 JSON 恢复联系人；字段缺失时回退默认值。
  factory CustomerContact.fromJson(Map<String, dynamic> json) {
    final DateTime createdAt =
        _parseDate(json['createdAt']) ?? DateTime.fromMillisecondsSinceEpoch(0);
    final DateTime updatedAt = _parseDate(json['updatedAt']) ?? createdAt;
    return CustomerContact(
      uid: '${json['uid'] ?? ''}'.trim(),
      name: '${json['name'] ?? ''}',
      phone: '${json['phone'] ?? ''}',
      phone2: _emptyToNull(json['phone2']),
      tag: '${json['tag'] ?? ''}',
      rating: (json['rating'] as num?)?.toInt() ?? 1,
      createdAt: createdAt,
      note: _asMap(json['note']),
      version: (json['version'] as num?)?.toInt() ?? 0,
      updatedAt: updatedAt,
      deletedAt: _parseDate(json['deletedAt']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'uid': uid,
        'name': name,
        'phone': phone,
        if (phone2 != null && phone2!.isNotEmpty) 'phone2': phone2,
        'tag': tag,
        'rating': rating,
        'createdAt': createdAt.toIso8601String(),
        'note': note,
        'version': version,
        'updatedAt': updatedAt.toIso8601String(),
        if (deletedAt != null) 'deletedAt': deletedAt!.toIso8601String(),
      };

  CustomerContact copyWith({
    String? uid,
    String? name,
    String? phone,
    String? phone2,
    String? tag,
    int? rating,
    DateTime? createdAt,
    Map<String, dynamic>? note,
    int? version,
    DateTime? updatedAt,
    DateTime? deletedAt,
  }) {
    return CustomerContact(
      uid: uid ?? this.uid,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      phone2: phone2 ?? this.phone2,
      tag: tag ?? this.tag,
      rating: rating ?? this.rating,
      createdAt: createdAt ?? this.createdAt,
      note: note ?? this.note,
      version: version ?? this.version,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  static DateTime? _parseDate(dynamic value) {
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value.trim());
  }

  static String? _emptyToNull(dynamic value) {
    if (value is! String) return null;
    final String trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  static Map<String, dynamic> _asMap(dynamic value) {
    if (value is! Map) return <String, dynamic>{};
    return value.map(
      (dynamic key, dynamic item) =>
          MapEntry<String, dynamic>(key.toString(), item),
    );
  }
}
