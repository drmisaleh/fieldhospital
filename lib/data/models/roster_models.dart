import 'dart:convert';

import 'master_data_audit_event.dart';
import '../../app/utils/app_datetime_utils.dart';

// ============================================================================
// The duty roster is deliberately generic:
//
//     DutyShift -> ShiftDepartment -> DutyRole -> staff
//
// Departments and duty roles are rows, never columns, so adding an ICU or a
// new position is data entry rather than a schema change. `DepartmentRole` is
// the template describing what a department normally staffs; a shift copies
// from it and then diverges freely, never writing back.
//
// Naming note: the Dart class is `DutyShift` while the table is `shifts`.
// "Shift" already means three other things in this codebase (the MAR's
// Morning/Afternoon/Night buckets, the OT's 08:00-08:00 operational window,
// and a free-text field on nursing handover notes), so the type carries the
// qualifier even though the table does not need it.
// ============================================================================

/// What kind of unit a department is. Drives iconography, default templates
/// and the seed mapping in the migration — never branching business logic.
enum DepartmentKind {
  operatingTheater('operating_theater', 'Operating Theatre'),
  ward('ward', 'Ward'),
  emergency('emergency', 'Emergency'),
  outpatient('outpatient', 'Outpatient'),
  icu('icu', 'Intensive Care'),
  recovery('recovery', 'Recovery / PACU'),
  laboratory('laboratory', 'Laboratory'),
  radiology('radiology', 'Radiology'),
  pharmacy('pharmacy', 'Pharmacy'),
  other('other', 'Other');

  const DepartmentKind(this.wire, this.displayName);

  /// Value stored in `departments.kind`.
  final String wire;
  final String displayName;

  static DepartmentKind fromString(String? value) {
    if (value == null) return DepartmentKind.other;
    final v = value.trim().toLowerCase();
    return DepartmentKind.values.firstWhere(
      (k) => k.wire == v,
      orElse: () => DepartmentKind.other,
    );
  }
}

/// Lifecycle of a roster: draft -> published -> active -> completed.
///
/// [cancelled] is reachable from any state and is terminal. `active` and
/// `completed` are time-derived in the UI but stored, so that a roster which
/// was never published cannot silently become "active" just by the clock
/// passing its start time.
enum ShiftStatus {
  draft('draft', 'Draft'),
  published('published', 'Published'),
  active('active', 'Active'),
  completed('completed', 'Completed'),
  cancelled('cancelled', 'Cancelled');

  const ShiftStatus(this.wire, this.displayName);

  final String wire;
  final String displayName;

  static ShiftStatus fromString(String? value) {
    if (value == null) return ShiftStatus.draft;
    final v = value.trim().toLowerCase();
    return ShiftStatus.values.firstWhere(
      (s) => s.wire == v,
      orElse: () => ShiftStatus.draft,
    );
  }

  /// Whether assignments may still be edited. A cancelled or completed roster
  /// is history and is read-only.
  bool get isEditable =>
      this == ShiftStatus.draft ||
      this == ShiftStatus.published ||
      this == ShiftStatus.active;

  /// Whether changes from here on are recorded in the assignment audit trail.
  /// Draft churn is not worth logging; see the trigger in the migration.
  bool get isAudited => this != ShiftStatus.draft;
}

// ---------------------------------------------------------------------------
// Department
// ---------------------------------------------------------------------------

/// A staffable unit. Optionally linked to the ward, theatre or clinic row it
/// stands for, via [unitType] / [unitId] — a soft reference, because those are
/// three separate tables and no single foreign key can target all of them.
class Department {
  final String id;
  final String name;
  final String code;
  final DepartmentKind kind;

  /// 'ward', 'operation_theater' or 'outpatient_clinic'; null for departments
  /// such as the Emergency Department that have no master-data row.
  final String? unitType;
  final String? unitId;

  final int sortOrder;
  final bool isActive;
  final DateTime createdAt;
  final List<MasterDataAuditEvent> history;

  const Department({
    required this.id,
    required this.name,
    required this.code,
    this.kind = DepartmentKind.other,
    this.unitType,
    this.unitId,
    this.sortOrder = 0,
    this.isActive = true,
    required this.createdAt,
    this.history = const [],
  });

  Department copyWith({
    String? id,
    String? name,
    String? code,
    DepartmentKind? kind,
    String? unitType,
    String? unitId,
    int? sortOrder,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
  }) {
    return Department(
      id: id ?? this.id,
      name: name ?? this.name,
      code: code ?? this.code,
      kind: kind ?? this.kind,
      unitType: unitType ?? this.unitType,
      unitId: unitId ?? this.unitId,
      sortOrder: sortOrder ?? this.sortOrder,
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
      'kind': kind.wire,
      'unitType': unitType,
      'unitId': unitId,
      'sortOrder': sortOrder,
      'isActive': isActive,
      'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      'history': history.map((e) => e.toMap()).toList(),
    };
  }

  factory Department.fromMap(Map<String, dynamic> map, {String? docId}) {
    return Department(
      id: docId ?? map['id']?.toString() ?? '',
      name: map['name'] ?? '',
      code: map['code'] ?? '',
      kind: DepartmentKind.fromString(map['kind'] as String?),
      unitType: map['unitType'] as String?,
      unitId: map['unitId']?.toString(),
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      isActive: map['isActive'] ?? true,
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      history: _parseHistory(map['history']),
    );
  }

  String toJson() => json.encode(toMap());

  factory Department.fromJson(String source) =>
      Department.fromMap(json.decode(source));
}

// ---------------------------------------------------------------------------
// ShiftType
// ---------------------------------------------------------------------------

/// A named duty period. Configurable because "three shifts" is an assumption:
/// a hospital running 12-hour shifts, a 24-hour on-call, or a night float adds
/// rows here rather than waiting for a release.
class ShiftType {
  final String id;
  final String name;

  /// 'HH:mm:ss' as Postgres returns a `time` column, or null for [isCustom].
  final String? defaultStart;
  final String? defaultEnd;

  final bool isCustom;
  final int sortOrder;
  final bool isActive;

  const ShiftType({
    required this.id,
    required this.name,
    this.defaultStart,
    this.defaultEnd,
    this.isCustom = false,
    this.sortOrder = 0,
    this.isActive = true,
  });

  /// Default start as (hour, minute), or null when the type has no default.
  ({int hour, int minute})? get startTimeOfDay => _parseTime(defaultStart);
  ({int hour, int minute})? get endTimeOfDay => _parseTime(defaultEnd);

  static ({int hour, int minute})? _parseTime(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return (hour: h, minute: m);
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'defaultStart': defaultStart,
        'defaultEnd': defaultEnd,
        'isCustom': isCustom,
        'sortOrder': sortOrder,
        'isActive': isActive,
      };

  factory ShiftType.fromMap(Map<String, dynamic> map, {String? docId}) {
    return ShiftType(
      id: docId ?? map['id']?.toString() ?? '',
      name: map['name'] ?? '',
      defaultStart: map['defaultStart']?.toString(),
      defaultEnd: map['defaultEnd']?.toString(),
      isCustom: map['isCustom'] ?? false,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      isActive: map['isActive'] ?? true,
    );
  }
}

// ---------------------------------------------------------------------------
// DutyRole
// ---------------------------------------------------------------------------

/// A position on a shift — 'Scrub Nurse', 'Team Leader'.
///
/// Not to be confused with [RoleDefinition], the RBAC role that grants
/// permissions. One nurse account fills Scrub Nurse today and Circulating
/// Nurse tomorrow with identical permissions throughout; conflating the two
/// would mean a permission change every time the roster changes.
///
/// [eligibleRoleIds] holds RBAC role ids and is how requirement 5's eligibility
/// filtering reuses the existing staff structure. Empty means the position is
/// open to any active staff member, not to nobody — used where the hospital has
/// no matching RBAC role yet (technicians, for instance).
class DutyRole {
  final String id;
  final String name;
  final String? description;
  final List<String> eligibleRoleIds;
  final bool isActive;
  final DateTime createdAt;
  final List<MasterDataAuditEvent> history;

  const DutyRole({
    required this.id,
    required this.name,
    this.description,
    this.eligibleRoleIds = const [],
    this.isActive = true,
    required this.createdAt,
    this.history = const [],
  });

  /// Whether a staff member holding [rbacRoleId] may fill this position.
  bool acceptsRole(String? rbacRoleId) {
    if (eligibleRoleIds.isEmpty) return true;
    if (rbacRoleId == null || rbacRoleId.isEmpty) return false;
    return eligibleRoleIds.contains(rbacRoleId);
  }

  DutyRole copyWith({
    String? id,
    String? name,
    String? description,
    List<String>? eligibleRoleIds,
    bool? isActive,
    DateTime? createdAt,
    List<MasterDataAuditEvent>? history,
  }) {
    return DutyRole(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      eligibleRoleIds: eligibleRoleIds ?? this.eligibleRoleIds,
      isActive: isActive ?? this.isActive,
      createdAt: createdAt ?? this.createdAt,
      history: history ?? this.history,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'description': description,
        'eligibleRoleIds': eligibleRoleIds,
        'isActive': isActive,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
        'history': history.map((e) => e.toMap()).toList(),
      };

  factory DutyRole.fromMap(Map<String, dynamic> map, {String? docId}) {
    final raw = map['eligibleRoleIds'];
    return DutyRole(
      id: docId ?? map['id']?.toString() ?? '',
      name: map['name'] ?? '',
      description: map['description'] as String?,
      eligibleRoleIds: raw is List
          ? raw.map((e) => e.toString()).toList()
          : const <String>[],
      isActive: map['isActive'] ?? true,
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      history: _parseHistory(map['history']),
    );
  }
}

// ---------------------------------------------------------------------------
// DepartmentRole (the template)
// ---------------------------------------------------------------------------

/// What a department normally staffs. Copied into a shift when the department
/// is added; the shift then diverges freely. Editing a shift never writes back
/// here — that is requirement 6, and the reason this type has no shift id.
class DepartmentRole {
  final String id;
  final String departmentId;
  final String dutyRoleId;
  final bool isRequired;

  /// Whether more than one staff member may hold this position on one shift —
  /// four ward nurses, but exactly one Surgeon on Duty.
  final bool allowMultiple;

  /// How many slots to create when generating from the template, and the
  /// minimum a complete roster needs. Meaningful only when [allowMultiple].
  final int minStaff;

  final int sortOrder;

  const DepartmentRole({
    required this.id,
    required this.departmentId,
    required this.dutyRoleId,
    this.isRequired = true,
    this.allowMultiple = false,
    this.minStaff = 1,
    this.sortOrder = 0,
  });

  DepartmentRole copyWith({
    String? id,
    String? departmentId,
    String? dutyRoleId,
    bool? isRequired,
    bool? allowMultiple,
    int? minStaff,
    int? sortOrder,
  }) {
    return DepartmentRole(
      id: id ?? this.id,
      departmentId: departmentId ?? this.departmentId,
      dutyRoleId: dutyRoleId ?? this.dutyRoleId,
      isRequired: isRequired ?? this.isRequired,
      allowMultiple: allowMultiple ?? this.allowMultiple,
      minStaff: minStaff ?? this.minStaff,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'departmentId': departmentId,
        'dutyRoleId': dutyRoleId,
        'isRequired': isRequired,
        'allowMultiple': allowMultiple,
        'minStaff': minStaff,
        'sortOrder': sortOrder,
      };

  factory DepartmentRole.fromMap(Map<String, dynamic> map, {String? docId}) {
    return DepartmentRole(
      id: docId ?? map['id']?.toString() ?? '',
      departmentId: map['departmentId']?.toString() ?? '',
      dutyRoleId: map['dutyRoleId']?.toString() ?? '',
      isRequired: map['isRequired'] ?? true,
      allowMultiple: map['allowMultiple'] ?? false,
      minStaff: (map['minStaff'] as num?)?.toInt() ?? 1,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }
}

// ---------------------------------------------------------------------------
// DutyShift
// ---------------------------------------------------------------------------

class DutyShift {
  final String id;

  /// The calendar day the shift belongs to. A night shift starting 22:00 on
  /// the 8th and ending 06:00 on the 9th belongs to the 8th; [startsAt] and
  /// [endsAt] carry the real window.
  final DateTime shiftDate;

  final DateTime startsAt;
  final DateTime endsAt;
  final String shiftTypeId;
  final ShiftStatus status;
  final String? notes;
  final String? createdBy;
  final String? publishedBy;
  final DateTime? publishedAt;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const DutyShift({
    required this.id,
    required this.shiftDate,
    required this.startsAt,
    required this.endsAt,
    required this.shiftTypeId,
    this.status = ShiftStatus.draft,
    this.notes,
    this.createdBy,
    this.publishedBy,
    this.publishedAt,
    required this.createdAt,
    this.updatedAt,
  });

  Duration get duration => endsAt.difference(startsAt);

  /// Whether [at] falls inside the shift window. Half-open so that back-to-back
  /// shifts do not both claim the changeover minute.
  bool coversInstant(DateTime at) =>
      !at.isBefore(startsAt) && at.isBefore(endsAt);

  /// Whether this window overlaps [other]'s. Used for conflict detection.
  bool overlapsWindow(DateTime otherStart, DateTime otherEnd) =>
      startsAt.isBefore(otherEnd) && endsAt.isAfter(otherStart);

  /// Live-facing status. A published roster whose window has arrived reads as
  /// active, and one whose window has passed reads as completed, without
  /// requiring a background job to write the transition.
  ShiftStatus effectiveStatus(DateTime now) {
    if (status == ShiftStatus.draft || status == ShiftStatus.cancelled) {
      return status;
    }
    if (now.isBefore(startsAt)) return ShiftStatus.published;
    if (coversInstant(now)) return ShiftStatus.active;
    return ShiftStatus.completed;
  }

  DutyShift copyWith({
    String? id,
    DateTime? shiftDate,
    DateTime? startsAt,
    DateTime? endsAt,
    String? shiftTypeId,
    ShiftStatus? status,
    String? notes,
    String? createdBy,
    String? publishedBy,
    DateTime? publishedAt,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return DutyShift(
      id: id ?? this.id,
      shiftDate: shiftDate ?? this.shiftDate,
      startsAt: startsAt ?? this.startsAt,
      endsAt: endsAt ?? this.endsAt,
      shiftTypeId: shiftTypeId ?? this.shiftTypeId,
      status: status ?? this.status,
      notes: notes ?? this.notes,
      createdBy: createdBy ?? this.createdBy,
      publishedBy: publishedBy ?? this.publishedBy,
      publishedAt: publishedAt ?? this.publishedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'shiftDate': AppDateTimeUtils.toDateOnlyIsoRequired(shiftDate),
        'startsAt': AppDateTimeUtils.toUtcIsoRequired(startsAt),
        'endsAt': AppDateTimeUtils.toUtcIsoRequired(endsAt),
        'shiftTypeId': shiftTypeId,
        'status': status.wire,
        'notes': notes,
        'createdBy': createdBy,
        'publishedBy': publishedBy,
        'publishedAt': AppDateTimeUtils.toUtcIso(publishedAt),
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      };

  factory DutyShift.fromMap(Map<String, dynamic> map, {String? docId}) {
    return DutyShift(
      id: docId ?? map['id']?.toString() ?? '',
      shiftDate: AppDateTimeUtils.parseDateOnlyRequired(map['shiftDate']),
      startsAt: AppDateTimeUtils.parseToLocalRequired(map['startsAt']),
      endsAt: AppDateTimeUtils.parseToLocalRequired(map['endsAt']),
      shiftTypeId: map['shiftTypeId']?.toString() ?? 'custom',
      status: ShiftStatus.fromString(map['status'] as String?),
      notes: map['notes'] as String?,
      createdBy: map['createdBy']?.toString(),
      publishedBy: map['publishedBy']?.toString(),
      publishedAt: AppDateTimeUtils.parseToLocal(map['publishedAt']),
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
      updatedAt: AppDateTimeUtils.parseToLocal(map['updatedAt']),
    );
  }

  String toJson() => json.encode(toMap());

  factory DutyShift.fromJson(String source) =>
      DutyShift.fromMap(json.decode(source));
}

// ---------------------------------------------------------------------------
// ShiftDepartment
// ---------------------------------------------------------------------------

class ShiftDepartment {
  final String id;
  final String shiftId;
  final String departmentId;
  final String? notes;
  final int sortOrder;

  const ShiftDepartment({
    required this.id,
    required this.shiftId,
    required this.departmentId,
    this.notes,
    this.sortOrder = 0,
  });

  ShiftDepartment copyWith({
    String? id,
    String? shiftId,
    String? departmentId,
    String? notes,
    int? sortOrder,
  }) {
    return ShiftDepartment(
      id: id ?? this.id,
      shiftId: shiftId ?? this.shiftId,
      departmentId: departmentId ?? this.departmentId,
      notes: notes ?? this.notes,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'shiftId': shiftId,
        'departmentId': departmentId,
        'notes': notes,
        'sortOrder': sortOrder,
      };

  factory ShiftDepartment.fromMap(Map<String, dynamic> map, {String? docId}) {
    return ShiftDepartment(
      id: docId ?? map['id']?.toString() ?? '',
      shiftId: map['shiftId']?.toString() ?? '',
      departmentId: map['departmentId']?.toString() ?? '',
      notes: map['notes'] as String?,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
    );
  }
}

// ---------------------------------------------------------------------------
// ShiftAssignment
// ---------------------------------------------------------------------------

/// One slot: a duty role within a department on a shift, and the staff member
/// filling it.
///
/// [staffId] is nullable on purpose — a vacant slot is exactly how an unfilled
/// required role is represented, which is what the pre-publish validation
/// summary reports on. A role that allows multiple staff is several rows.
class ShiftAssignment {
  final String id;
  final String shiftDepartmentId;

  /// Denormalised from the parent shift_departments row and maintained by the
  /// database, so realtime streams can filter assignments by shift. Read-only:
  /// deliberately absent from [toMap] so a client can never set it.
  final String? shiftId;

  final String dutyRoleId;
  final String? staffId;

  /// The staff member's RBAC role at the moment of assignment. Roles are
  /// mutable rows, so a historical roster would otherwise re-render with
  /// whatever role the person holds today.
  final String? staffRoleSnapshot;

  /// A detected conflict that a supervisor knowingly accepted.
  final bool conflictOverride;
  final String? overrideReason;

  /// Write-only: sent alongside a staff change so the database trigger can
  /// record why. Never read back from a row.
  final String? changeReason;

  final int sortOrder;
  final String? createdBy;
  final DateTime createdAt;

  const ShiftAssignment({
    required this.id,
    required this.shiftDepartmentId,
    this.shiftId,
    required this.dutyRoleId,
    this.staffId,
    this.staffRoleSnapshot,
    this.conflictOverride = false,
    this.overrideReason,
    this.changeReason,
    this.sortOrder = 0,
    this.createdBy,
    required this.createdAt,
  });

  bool get isFilled => staffId != null && staffId!.isNotEmpty;

  ShiftAssignment copyWith({
    String? id,
    String? shiftDepartmentId,
    String? shiftId,
    String? dutyRoleId,
    String? staffId,
    bool clearStaff = false,
    String? staffRoleSnapshot,
    bool? conflictOverride,
    String? overrideReason,
    String? changeReason,
    int? sortOrder,
    String? createdBy,
    DateTime? createdAt,
  }) {
    return ShiftAssignment(
      id: id ?? this.id,
      shiftDepartmentId: shiftDepartmentId ?? this.shiftDepartmentId,
      shiftId: shiftId ?? this.shiftId,
      dutyRoleId: dutyRoleId ?? this.dutyRoleId,
      staffId: clearStaff ? null : (staffId ?? this.staffId),
      staffRoleSnapshot:
          clearStaff ? null : (staffRoleSnapshot ?? this.staffRoleSnapshot),
      conflictOverride: conflictOverride ?? this.conflictOverride,
      overrideReason: overrideReason ?? this.overrideReason,
      changeReason: changeReason ?? this.changeReason,
      sortOrder: sortOrder ?? this.sortOrder,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'shiftDepartmentId': shiftDepartmentId,
        'dutyRoleId': dutyRoleId,
        'staffId': staffId,
        'staffRoleSnapshot': staffRoleSnapshot,
        'conflictOverride': conflictOverride,
        'overrideReason': overrideReason,
        'changeReason': changeReason,
        'sortOrder': sortOrder,
        'createdBy': createdBy,
        'createdAt': AppDateTimeUtils.toUtcIsoRequired(createdAt),
      };

  factory ShiftAssignment.fromMap(Map<String, dynamic> map, {String? docId}) {
    final staff = map['staffId']?.toString();
    return ShiftAssignment(
      id: docId ?? map['id']?.toString() ?? '',
      shiftDepartmentId: map['shiftDepartmentId']?.toString() ?? '',
      shiftId: map['shiftId']?.toString(),
      dutyRoleId: map['dutyRoleId']?.toString() ?? '',
      staffId: (staff == null || staff.isEmpty) ? null : staff,
      staffRoleSnapshot: map['staffRoleSnapshot'] as String?,
      conflictOverride: map['conflictOverride'] ?? false,
      overrideReason: map['overrideReason'] as String?,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 0,
      createdBy: map['createdBy']?.toString(),
      createdAt: AppDateTimeUtils.parseToLocalRequired(map['createdAt']),
    );
  }
}

// ---------------------------------------------------------------------------
// ShiftAssignmentHistoryEntry
// ---------------------------------------------------------------------------

/// One recorded staff change on a published roster. Written only by the
/// database trigger, so this model is read-only by design — it has no
/// `toMap()` because nothing in the app is permitted to author one.
class ShiftAssignmentHistoryEntry {
  final String id;
  final String assignmentId;
  final String? shiftId;
  final String? departmentId;
  final String? dutyRoleId;

  /// 'assigned', 'reassigned', 'cleared' or 'removed'.
  final String action;

  final String? previousStaffId;
  final String? newStaffId;
  final String? changedBy;
  final String? reason;
  final DateTime changedAt;

  const ShiftAssignmentHistoryEntry({
    required this.id,
    required this.assignmentId,
    this.shiftId,
    this.departmentId,
    this.dutyRoleId,
    required this.action,
    this.previousStaffId,
    this.newStaffId,
    this.changedBy,
    this.reason,
    required this.changedAt,
  });

  factory ShiftAssignmentHistoryEntry.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    return ShiftAssignmentHistoryEntry(
      id: docId ?? map['id']?.toString() ?? '',
      assignmentId: map['assignmentId']?.toString() ?? '',
      shiftId: map['shiftId']?.toString(),
      departmentId: map['departmentId']?.toString(),
      dutyRoleId: map['dutyRoleId']?.toString(),
      action: map['action']?.toString() ?? 'reassigned',
      previousStaffId: map['previousStaffId']?.toString(),
      newStaffId: map['newStaffId']?.toString(),
      changedBy: map['changedBy']?.toString(),
      reason: map['reason'] as String?,
      changedAt: AppDateTimeUtils.parseToLocalRequired(map['changedAt']),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared parsing
// ---------------------------------------------------------------------------

List<MasterDataAuditEvent> _parseHistory(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .whereType<Map>()
      .map((e) => MasterDataAuditEvent.fromMap(Map<String, dynamic>.from(e)))
      .toList();
}
