import 'dart:convert';
import 'master_data_audit_event.dart';
import '../../app/utils/app_datetime_utils.dart';

class OperationTheater {
  final String id;
  final String name;
  final String code;
  final bool isActive;
  final DateTime createdAt;
  final List<MasterDataAuditEvent> history;

  OperationTheater({
    required this.id,
    required this.name,
    required this.code,
    this.isActive = true,
    required this.createdAt,
    this.history = const [],
  });

  OperationTheater copyWith({
    String? id,
    String? name,
    String? code,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
  }) {
    return OperationTheater(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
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
      'isActive': isActive,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
    };
  }

  factory OperationTheater.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawHistory = map['history'];
    List<MasterDataAuditEvent> parsedHistory = [];
    if (rawHistory is List) {
      parsedHistory = rawHistory
          .whereType<Map>()
          .map((e) => MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    }

    return OperationTheater(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      isActive: map['isActive'] ?? map['is_active'] ?? true,
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt'] ?? map['created_at']),
      history: parsedHistory,
    );
  }

  String toJson() => json.encode(toMap());

  factory OperationTheater.fromJson(String source) => OperationTheater.fromMap(json.decode(source));
}
