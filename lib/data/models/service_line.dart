import 'dart:convert';

import 'package:flutter/material.dart';

import 'clinical_module.dart';
import 'master_data_audit_event.dart';
import 'patient.dart';
import '../../app/utils/app_datetime_utils.dart';

/// A clinical team that owns units — Maternity today, Paediatrics or Burns
/// tomorrow. Rows, never code: nothing in the app names a particular line.
///
/// A ward, OPD clinic or ER room with a `serviceLineId` belongs to that line;
/// one without is a general unit. An encounter's `serviceLineId` names the
/// team that owns the patient, which can differ from the ward the bed is on
/// (an outlier, see `ClinicalService.isOutlier`).
///
/// [eligibleGenders] is enforced by the database: a patient outside it cannot
/// be put on the line. [minAge]/[maxAge] are advisory, used by [suggests] only,
/// so a clinician can still route a patient outside the range.
class ServiceLine {
  final String id;
  final String name;
  final String code;
  final List<Gender> eligibleGenders;
  final int? minAge;
  final int? maxAge;

  /// '#RRGGBB', or null for the default accent.
  final String? color;
  final int sortOrder;

  /// The clinical modules every encounter on this line carries: the
  /// specialised tabs, order sets and flowsheet sections it shows. Rows, so
  /// no line is named in code - a line is "Maternity" because somebody ticked
  /// the maternity module on it, not because the app knows the word.
  ///
  /// A chart may still add or drop a module on its own; see
  /// `ClinicalService.modules`.
  final List<ClinicalModule> capabilities;
  final bool isActive;
  final DateTime createdAt;
  final List<MasterDataAuditEvent> history;

  ServiceLine({
    required this.id,
    required this.name,
    required this.code,
    this.eligibleGenders = const [],
    this.minAge,
    this.maxAge,
    this.color,
    this.sortOrder = 0,
    this.capabilities = const [],
    this.isActive = true,
    required this.createdAt,
    this.history = const [],
  });

  bool hasCapability(ClinicalModule module) => capabilities.contains(module);

  /// Kept for the callers that predate modules, and for the legacy
  /// `uses_maternity_records` column the database still carries and keeps in
  /// step with [capabilities].
  bool get usesMaternityRecords => hasCapability(ClinicalModule.maternity);

  /// e.g. 'Maternity • Stoma Closure', or '' when the line carries none.
  String get capabilitySummary => capabilities
      .where((m) => m.definition.isOffered)
      .map((m) => m.definition.displayName)
      .join(' • ');

  /// Whether a patient of [gender] may belong to this line at all.
  bool admits(Gender gender) =>
      eligibleGenders.isEmpty || eligibleGenders.contains(gender);

  /// Whether this line is a sensible default for [patient]: active, and the
  /// patient fits both the gender gate and the advisory age range.
  bool suggests(Patient patient) {
    if (!isActive || !admits(patient.gender)) return false;
    final age = patient.age;
    if (minAge != null && age < minAge!) return false;
    if (maxAge != null && age > maxAge!) return false;
    return true;
  }

  Color? get displayColor => parseHexColor(color);

  /// e.g. 'Female • 12–55 yrs', or 'All patients'.
  String get eligibilitySummary {
    final parts = <String>[];
    if (eligibleGenders.isNotEmpty) {
      parts.add(eligibleGenders.map((g) => g.displayName).join(' / '));
    }
    if (minAge != null && maxAge != null) {
      parts.add('$minAge–$maxAge yrs');
    } else if (minAge != null) {
      parts.add('$minAge+ yrs');
    } else if (maxAge != null) {
      parts.add('up to $maxAge yrs');
    }
    return parts.isEmpty ? 'All patients' : parts.join(' • ');
  }

  ServiceLine copyWith({
    String? id,
    String? name,
    String? code,
    List<Gender>? eligibleGenders,
    int? minAge,
    int? maxAge,
    String? color,
    int? sortOrder,
    List<ClinicalModule>? capabilities,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
    bool clearMinAge = false,
    bool clearMaxAge = false,
    bool clearColor = false,
  }) {
    return ServiceLine(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      eligibleGenders: eligibleGenders ?? this.eligibleGenders,
      minAge: clearMinAge ? null : (minAge ?? this.minAge),
      maxAge: clearMaxAge ? null : (maxAge ?? this.maxAge),
      color: clearColor ? null : (color ?? this.color),
      sortOrder: sortOrder ?? this.sortOrder,
      capabilities: capabilities ?? this.capabilities,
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
      'eligibleGenders': eligibleGenders.map((g) => g.name).toList(),
      'minAge': minAge,
      'maxAge': maxAge,
      'color': color,
      'sortOrder': sortOrder,
      'capabilities': ClinicalModule.toWire(capabilities),
      // Derived. Written here so an older build still reads it, but dropped
      // on the way to Supabase, where a trigger owns it.
      'usesMaternityRecords': usesMaternityRecords,
      'isActive': isActive,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
    };
  }

  factory ServiceLine.fromMap(Map<String, dynamic> map, {String? docId}) {
    final rawGenders = map['eligibleGenders'] ?? map['eligible_genders'];
    final rawHistory = map['history'];
    return ServiceLine(
      id: docId ?? map['id'] ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      eligibleGenders: rawGenders is List
          ? rawGenders.map((g) => Gender.fromString(g?.toString())).toSet().toList()
          : const [],
      minAge: ((map['minAge'] ?? map['min_age']) as num?)?.toInt(),
      maxAge: ((map['maxAge'] ?? map['max_age']) as num?)?.toInt(),
      color: map['color'],
      sortOrder: ((map['sortOrder'] ?? map['sort_order'] ?? 0) as num).toInt(),
      capabilities: _capabilitiesFrom(map),
      isActive: map['isActive'] ?? map['is_active'] ?? true,
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt'] ?? map['created_at']),
      history: rawHistory is List
          ? rawHistory
              .whereType<Map>()
              .map((e) => MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
              .toList()
          : const [],
    );
  }

  String toJson() => json.encode(toMap());

  factory ServiceLine.fromJson(String source) => ServiceLine.fromMap(json.decode(source));
}

/// The line's modules, falling back to the legacy maternity flag for a row
/// written before capabilities existed - or read from a database that has not
/// run the clinical-modules migration yet.
List<ClinicalModule> _capabilitiesFrom(Map<String, dynamic> map) {
  // One word, so camelCase and snake_case spell it the same way.
  final parsed = ClinicalModule.parseList(map['capabilities']);
  if (parsed.isNotEmpty) return parsed;
  final legacy = map['usesMaternityRecords'] ?? map['uses_maternity_records'];
  return legacy == true ? const [ClinicalModule.maternity] : const [];
}

/// Parses '#RRGGBB' (or 'RRGGBB') into an opaque colour; null when absent or
/// malformed.
Color? parseHexColor(String? hex) {
  if (hex == null) return null;
  final digits = hex.trim().replaceFirst('#', '');
  if (digits.length != 6) return null;
  final value = int.tryParse(digits, radix: 16);
  return value == null ? null : Color(0xFF000000 | value);
}

/// The inverse of [parseHexColor]: '#RRGGBB'.
String toHexColor(Color color) {
  final rgb = color.toARGB32() & 0xFFFFFF;
  return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
}
