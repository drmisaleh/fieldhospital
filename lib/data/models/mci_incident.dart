import '../../app/utils/app_datetime_utils.dart';

enum MciIncidentType {
  trauma,
  conflict,
  explosion,
  rta,
  outbreak,
  naturalDisaster,
  other;

  String get displayName {
    switch (this) {
      case MciIncidentType.trauma:
        return 'Mass Trauma Surge';
      case MciIncidentType.conflict:
        return 'Conflict / Hostilities';
      case MciIncidentType.explosion:
        return 'Blast / Explosion';
      case MciIncidentType.rta:
        return 'Road Traffic / Transport Collision';
      case MciIncidentType.outbreak:
        return 'Infectious Outbreak';
      case MciIncidentType.naturalDisaster:
        return 'Natural Disaster';
      case MciIncidentType.other:
        return 'Other Incident';
    }
  }

  static MciIncidentType fromString(String? val) {
    if (val == null || val.trim().isEmpty) return MciIncidentType.other;
    final lower = val.trim().toLowerCase().replaceAll('-', '_');
    for (final type in MciIncidentType.values) {
      if (type.name.toLowerCase() == lower ||
          type.name.toLowerCase() == lower.replaceAll('_', '')) {
        return type;
      }
    }
    if (lower == 'natural_disaster' || lower == 'naturaldisaster') {
      return MciIncidentType.naturalDisaster;
    }
    return MciIncidentType.other;
  }

  String toWire() {
    switch (this) {
      case MciIncidentType.naturalDisaster:
        return 'natural_disaster';
      default:
        return name;
    }
  }
}

class MciIncident {
  final String id;
  final String name;
  final MciIncidentType incidentType;
  final String? notes;
  final String tagPrefix;
  final int casualtySeq;
  final DateTime declaredAt;
  final String? declaredById;
  final String declaredBy;
  final DateTime? stoodDownAt;
  final String? stoodDownById;

  const MciIncident({
    required this.id,
    required this.name,
    required this.incidentType,
    this.notes,
    required this.tagPrefix,
    required this.casualtySeq,
    required this.declaredAt,
    this.declaredById,
    required this.declaredBy,
    this.stoodDownAt,
    this.stoodDownById,
  });

  bool get isLive => stoodDownAt == null;

  Duration durationSinceDeclared({DateTime? now}) {
    final effectiveNow = now ?? DateTime.now();
    final diff = effectiveNow.difference(declaredAt);
    return diff.isNegative ? Duration.zero : diff;
  }

  MciIncident copyWith({
    String? id,
    String? name,
    MciIncidentType? incidentType,
    String? notes,
    String? tagPrefix,
    int? casualtySeq,
    DateTime? declaredAt,
    String? declaredById,
    String? declaredBy,
    DateTime? stoodDownAt,
    String? stoodDownById,
    bool clearNotes = false,
    bool clearStoodDown = false,
  }) {
    return MciIncident(
      id: id ?? this.id,
      name: name ?? this.name,
      incidentType: incidentType ?? this.incidentType,
      notes: clearNotes ? null : (notes ?? this.notes),
      tagPrefix: tagPrefix ?? this.tagPrefix,
      casualtySeq: casualtySeq ?? this.casualtySeq,
      declaredAt: declaredAt ?? this.declaredAt,
      declaredById: declaredById ?? this.declaredById,
      declaredBy: declaredBy ?? this.declaredBy,
      stoodDownAt: clearStoodDown ? null : (stoodDownAt ?? this.stoodDownAt),
      stoodDownById: clearStoodDown ? null : (stoodDownById ?? this.stoodDownById),
    );
  }

  Map<String, dynamic> toMap() {
    final map = <String, dynamic>{
      'id': id,
      'name': name,
      'incident_type': incidentType.toWire(),
      'notes': notes,
      'tag_prefix': tagPrefix,
      'casualty_seq': casualtySeq,
      'declared_at': AppDateTimeUtils.toUtcIsoRequired(declaredAt),
      'declared_by_id': declaredById,
      'declared_by': declaredBy,
      'stood_down_at': AppDateTimeUtils.toUtcIso(stoodDownAt),
      'stood_down_by_id': stoodDownById,
    };
    map.removeWhere((k, v) => v == null);
    return map;
  }

  factory MciIncident.fromMap(Map<String, dynamic> map, {String? docId}) {
    return MciIncident(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      incidentType: MciIncidentType.fromString(map['incident_type'] ?? map['incidentType']),
      notes: map['notes'],
      tagPrefix: map['tag_prefix'] ?? map['tagPrefix'] ?? 'MCI-',
      casualtySeq: (map['casualty_seq'] ?? map['casualtySeq'] ?? 0) as int,
      declaredAt: AppDateTimeUtils.parseToLocalRequired(map['declared_at'] ?? map['declaredAt']),
      declaredById: map['declared_by_id'] ?? map['declaredById'],
      declaredBy: map['declared_by'] ?? map['declaredBy'] ?? 'Unknown',
      stoodDownAt: AppDateTimeUtils.parseToLocal(map['stood_down_at'] ?? map['stoodDownAt']),
      stoodDownById: map['stood_down_by_id'] ?? map['stoodDownById'],
    );
  }
}

/// Pure helpers for casualty tag formatting and parsing.
class MciTag {
  MciTag._();

  /// Normalises a raw tag from user input or barcode scanner:
  /// trims leading/trailing whitespace, collapses internal whitespace, and converts to uppercase.
  /// Matches PostgreSQL `upper(trim(casualty_tag))` index convention.
  static String normalise(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return trimmed.replaceAll(RegExp(r'\s+'), ' ').toUpperCase();
  }

  /// Formats an incident sequence number with standard 3-digit padding (e.g. "MCI-18SEP-007").
  static String format(String prefix, int seq) {
    final cleanPrefix = prefix.toUpperCase();
    return '$cleanPrefix${seq.toString().padLeft(3, '0')}';
  }

  /// Checks if a tag appears to be auto-generated from the prefix rather than a custom paper tag.
  static bool looksGenerated(String tag, String prefix) {
    final normTag = normalise(tag);
    final normPrefix = normalise(prefix);
    if (!normTag.startsWith(normPrefix)) return false;
    final suffix = normTag.substring(normPrefix.length);
    return int.tryParse(suffix) != null;
  }
}
