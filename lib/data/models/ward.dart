import 'dart:convert';
import 'master_data_audit_event.dart';
import '../../app/utils/app_datetime_utils.dart';

class Ward {
  final String id;
  final String name;
  final String code;
  final int capacity;
  final bool isActive;
  final DateTime createdAt;
  final List<MasterDataAuditEvent> history;

  Ward({
    required this.id,
    required this.name,
    required this.code,
    required this.capacity,
    this.isActive = true,
    required this.createdAt,
    this.history = const [],
  });

  Ward copyWith({
    String? id,
    String? name,
    String? code,
    int? capacity,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
  }) {
    return Ward(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      capacity: capacity ?? this.capacity,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      history: history ?? this.history,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'code': code,
      'capacity': capacity,
      'isActive': isActive,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
    };
  }

  factory Ward.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    List<MasterDataAuditEvent> parsedHistory = [];
    if (rawHistory is List) {
      parsedHistory = rawHistory
          .whereType<Map>()
          .map((e) => MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    }

    return Ward(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      capacity: map['capacity'] ?? 0,
      isActive: map['isActive'] ?? map['is_active'] ?? true,
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt'] ?? map['created_at']),
      history: parsedHistory,
    );
  }

  String toJson() => json.encode(toMap());

  factory Ward.fromJson(String source) => Ward.fromMap(json.decode(source));
}
