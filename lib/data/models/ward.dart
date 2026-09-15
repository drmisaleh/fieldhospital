import 'dart:convert';
import 'master_data_audit_event.dart';
import 'patient.dart';
import '../../app/utils/app_datetime_utils.dart';

class Ward {
  final String id;
  final String name;
  final String code;
  final int capacity;
  final bool isActive;
  final DateTime createdAt;
  final List<MasterDataAuditEvent> history;

  /// The service line that owns this ward (e.g. Maternity); null for a
  /// general ward.
  final String? serviceLineId;

  /// Only patients of this gender may be admitted (enforced by the database);
  /// null for a mixed ward.
  final Gender? genderRestriction;

  /// Where this ward's patients go when it is full, in order of preference,
  /// e.g. Maternity -> [Female Ward].
  final List<String> overflowWardIds;

  Ward({
    required this.id,
    required this.name,
    required this.code,
    required this.capacity,
    this.isActive = true,
    required this.createdAt,
    this.history = const [],
    this.serviceLineId,
    this.genderRestriction,
    this.overflowWardIds = const [],
  });

  /// Whether a patient of [gender] may be admitted here.
  bool admits(Gender gender) =>
      genderRestriction == null || genderRestriction == gender;

  Ward copyWith({
    String? id,
    String? name,
    String? code,
    int? capacity,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
    String? serviceLineId,
    Gender? genderRestriction,
    List<String>? overflowWardIds,
    bool clearServiceLineId = false,
    bool clearGenderRestriction = false,
  }) {
    return Ward(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      capacity: capacity ?? this.capacity,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      history: history ?? this.history,
      serviceLineId: clearServiceLineId ? null : (serviceLineId ?? this.serviceLineId),
      genderRestriction:
          clearGenderRestriction ? null : (genderRestriction ?? this.genderRestriction),
      overflowWardIds: overflowWardIds ?? this.overflowWardIds,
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
      'serviceLineId': serviceLineId,
      'genderRestriction': genderRestriction?.name,
      'overflowWardIds': overflowWardIds,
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
    final rawRestriction = map['genderRestriction'] ?? map['gender_restriction'];
    final rawOverflow = map['overflowWardIds'] ?? map['overflow_ward_ids'];

    return Ward(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      capacity: map['capacity'] ?? 0,
      isActive: map['isActive'] ?? map['is_active'] ?? true,
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt'] ?? map['created_at']),
      history: parsedHistory,
      serviceLineId: map['serviceLineId'] ?? map['service_line_id'],
      genderRestriction: rawRestriction == null ? null : Gender.fromString(rawRestriction),
      overflowWardIds: rawOverflow is List
          ? rawOverflow.map((e) => e.toString()).toList()
          : const [],
    );
  }

  String toJson() => json.encode(toMap());

  factory Ward.fromJson(String source) => Ward.fromMap(json.decode(source));
}
