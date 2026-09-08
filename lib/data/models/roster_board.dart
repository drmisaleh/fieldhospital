import 'roster_models.dart';
import 'user_profile.dart';

// ============================================================================
// The assembled roster.
//
// The three roster tables are flat and normalised; the screens all want the
// same nested shape — shift, then department, then role, then the staff filling
// it. [RosterBoard] does that assembly once, and carries the validation that
// requirements 10 and 11 ask for so that the create screen, the publish dialog
// and any future API report the same findings from the same code.
// ============================================================================

/// How much a finding should stop someone.
///
/// Only [blocking] issues describe a roster that cannot be stored at all
/// (an inverted time window, a duplicated department). Everything an operator
/// might legitimately decide to accept — an unfilled required role at 03:00
/// when there is genuinely nobody else — is a [warning], surfaced in the
/// pre-publish summary with a "Publish Anyway" beside it.
enum RosterIssueSeverity { blocking, warning, info }

/// A single validation finding, addressed to a place in the roster so the UI
/// can put the marker next to the row that caused it.
class RosterIssue {
  final RosterIssueSeverity severity;

  /// Stable machine code — 'required_role_unfilled', 'staff_conflict', … —
  /// so tests and future callers do not match on prose.
  final String code;

  final String message;
  final String? departmentId;
  final String? dutyRoleId;
  final String? assignmentId;
  final String? staffId;

  const RosterIssue({
    required this.severity,
    required this.code,
    required this.message,
    this.departmentId,
    this.dutyRoleId,
    this.assignmentId,
    this.staffId,
  });

  bool get isBlocking => severity == RosterIssueSeverity.blocking;

  @override
  String toString() => '[${severity.name}] $code: $message';
}

/// A staff member already on duty elsewhere during an overlapping window.
///
/// Produced by the `roster_staff_conflicts` database function for cross-shift
/// overlaps, and by [RosterBoard] itself for the commoner case of the same
/// person placed in two departments of the *same* shift — which needs no
/// round trip.
class StaffConflict {
  final String staffId;
  final String? staffName;
  final String? shiftId;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final String? departmentId;
  final String departmentName;
  final String dutyRoleName;

  /// True when the clash is inside the roster currently being edited, which
  /// the UI can resolve without reloading anything.
  final bool sameShift;

  const StaffConflict({
    required this.staffId,
    this.staffName,
    this.shiftId,
    this.startsAt,
    this.endsAt,
    this.departmentId,
    required this.departmentName,
    required this.dutyRoleName,
    this.sameShift = false,
  });

  String get description =>
      'Already assigned as $dutyRoleName in $departmentName';

  factory StaffConflict.fromRpc(Map<String, dynamic> row, {String? staffId}) {
    return StaffConflict(
      staffId: staffId ?? '',
      shiftId: row['shift_id']?.toString(),
      startsAt: DateTime.tryParse(row['starts_at']?.toString() ?? '')?.toLocal(),
      endsAt: DateTime.tryParse(row['ends_at']?.toString() ?? '')?.toLocal(),
      departmentId: row['department_id']?.toString(),
      departmentName: row['department_name']?.toString() ?? 'another department',
      dutyRoleName: row['duty_role_name']?.toString() ?? 'a duty role',
    );
  }
}

/// One duty role within a department on a shift, with every staff member
/// filling it. A role that allows multiple staff is several [assignments];
/// a vacant slot is one assignment whose `staffId` is null.
class RosterSlot {
  final DutyRole role;

  /// The template entry this slot came from, or null when the role was added
  /// to this shift by hand. Ad-hoc roles are never "required" — the template
  /// is what defines an expectation.
  final DepartmentRole? template;

  final List<ShiftAssignment> assignments;

  const RosterSlot({
    required this.role,
    this.template,
    this.assignments = const [],
  });

  /// Ad-hoc roles default to permissive: someone who typed a role in by hand
  /// is not served by the UI then refusing them a second person.
  bool get allowMultiple => template?.allowMultiple ?? true;

  bool get isRequired => template?.isRequired ?? false;

  int get minStaff {
    final t = template;
    if (t == null) return 0;
    if (!t.isRequired) return 0;
    return t.allowMultiple ? t.minStaff : 1;
  }

  List<ShiftAssignment> get filled =>
      assignments.where((a) => a.isFilled).toList();

  int get filledCount => filled.length;

  bool get isSatisfied => filledCount >= minStaff;

  /// Staff ids in this slot, for duplicate detection.
  List<String> get staffIds =>
      filled.map((a) => a.staffId!).toList(growable: false);
}

/// One department's block on a shift.
class RosterDepartmentBoard {
  final Department department;
  final ShiftDepartment shiftDepartment;
  final List<RosterSlot> slots;

  const RosterDepartmentBoard({
    required this.department,
    required this.shiftDepartment,
    this.slots = const [],
  });

  String get id => shiftDepartment.id;

  bool get isComplete => slots.every((s) => s.isSatisfied);

  int get filledCount =>
      slots.fold(0, (sum, s) => sum + s.filledCount);

  /// Total staff a complete block needs — the sum of every required minimum.
  int get requiredCount => slots.fold(0, (sum, s) => sum + s.minStaff);

  /// Short line for the pre-publish summary: what is still missing here.
  String get completionSummary {
    if (isComplete) return 'Complete';
    final gaps = <String>[];
    for (final slot in slots) {
      final short = slot.minStaff - slot.filledCount;
      if (short <= 0) continue;
      gaps.add(describeShortfall(slot, short));
    }
    return gaps.join(', ');
  }

  /// Phrases a gap the way a reader would.
  ///
  /// "Nurse not assigned" is only true when nobody is in the role at all — with
  /// two of three ward nurses rostered it reads as though the ward is empty, so
  /// a partly staffed role reports how many more are needed instead.
  static String describeShortfall(RosterSlot slot, int short) {
    if (slot.filledCount == 0 && short == slot.minStaff) {
      return '${slot.role.name} not assigned';
    }
    return short == 1
        ? '1 more ${slot.role.name} needed'
        : '$short more ${slot.role.name}s needed';
  }
}

/// A whole roster, assembled and validated.
class RosterBoard {
  final DutyShift shift;
  final ShiftType? shiftType;
  final List<RosterDepartmentBoard> departments;

  /// Staff by id, for name resolution and eligibility checks. Only the people
  /// actually referenced need to be present.
  final Map<String, UserProfile> staffById;

  /// Cross-shift conflicts, fetched from the database. Same-shift conflicts are
  /// derived here and need no round trip.
  final List<StaffConflict> externalConflicts;

  const RosterBoard({
    required this.shift,
    this.shiftType,
    this.departments = const [],
    this.staffById = const {},
    this.externalConflicts = const [],
  });

  RosterBoard copyWith({
    DutyShift? shift,
    ShiftType? shiftType,
    List<RosterDepartmentBoard>? departments,
    Map<String, UserProfile>? staffById,
    List<StaffConflict>? externalConflicts,
  }) {
    return RosterBoard(
      shift: shift ?? this.shift,
      shiftType: shiftType ?? this.shiftType,
      departments: departments ?? this.departments,
      staffById: staffById ?? this.staffById,
      externalConflicts: externalConflicts ?? this.externalConflicts,
    );
  }

  bool get isComplete => departments.every((d) => d.isComplete);

  int get totalAssigned =>
      departments.fold(0, (sum, d) => sum + d.filledCount);

  /// Distinct people on duty. A person covering two departments counts once.
  int get distinctStaffCount => _staffPlacements().keys.length;

  /// Everyone on duty in this shift, department by department. Drives the
  /// "who is on duty right now" dashboard and the per-person staff view.
  Map<String, List<({RosterDepartmentBoard department, RosterSlot slot})>>
      _staffPlacements() {
    final out = <String,
        List<({RosterDepartmentBoard department, RosterSlot slot})>>{};
    for (final dept in departments) {
      for (final slot in dept.slots) {
        for (final staffId in slot.staffIds) {
          out.putIfAbsent(staffId, () => []).add((department: dept, slot: slot));
        }
      }
    }
    return out;
  }

  /// Every place [staffId] appears in this roster.
  List<({RosterDepartmentBoard department, RosterSlot slot})> placementsFor(
    String staffId,
  ) =>
      _staffPlacements()[staffId] ?? const [];

  // -------------------------------------------------------------------------
  // Validation — requirements 10 and 11.
  // -------------------------------------------------------------------------

  /// Everything wrong with this roster, worst first.
  ///
  /// Runs whole-roster rather than per-edit so that the create screen, the
  /// publish dialog and any later batch import all report the same findings.
  List<RosterIssue> validate() {
    final issues = <RosterIssue>[];

    if (!shift.endsAt.isAfter(shift.startsAt)) {
      issues.add(const RosterIssue(
        severity: RosterIssueSeverity.blocking,
        code: 'invalid_window',
        message: 'The shift must end after it starts.',
      ));
    }

    final seenDepartments = <String>{};
    for (final dept in departments) {
      if (!seenDepartments.add(dept.department.id)) {
        issues.add(RosterIssue(
          severity: RosterIssueSeverity.blocking,
          code: 'duplicate_department',
          message: '${dept.department.name} is on this shift twice.',
          departmentId: dept.department.id,
        ));
      }

      for (final slot in dept.slots) {
        // Required role left unfilled.
        if (!slot.isSatisfied) {
          final short = slot.minStaff - slot.filledCount;
          issues.add(RosterIssue(
            severity: RosterIssueSeverity.warning,
            code: 'required_role_unfilled',
            message: '${dept.department.name}: '
                '${RosterDepartmentBoard.describeShortfall(slot, short)}.',
            departmentId: dept.department.id,
            dutyRoleId: slot.role.id,
          ));
        }

        // The same person twice in one role.
        final seenInSlot = <String>{};
        for (final assignment in slot.filled) {
          final staffId = assignment.staffId!;
          if (!seenInSlot.add(staffId)) {
            issues.add(RosterIssue(
              severity: RosterIssueSeverity.blocking,
              code: 'duplicate_staff_in_role',
              message:
                  '${_name(staffId)} is assigned twice as ${slot.role.name} '
                  'in ${dept.department.name}.',
              departmentId: dept.department.id,
              dutyRoleId: slot.role.id,
              assignmentId: assignment.id,
              staffId: staffId,
            ));
          }

          // Ineligible staff. Checked against the role held at assignment time
          // where known, so an old roster is not re-judged by today's roles.
          final rbacRole =
              assignment.staffRoleSnapshot ?? staffById[staffId]?.role;
          if (!slot.role.acceptsRole(rbacRole)) {
            issues.add(RosterIssue(
              severity: RosterIssueSeverity.warning,
              code: 'ineligible_staff',
              message: '${_name(staffId)} is not normally eligible for '
                  '${slot.role.name}.',
              departmentId: dept.department.id,
              dutyRoleId: slot.role.id,
              assignmentId: assignment.id,
              staffId: staffId,
            ));
          }
        }

        // More than one person in a single-holder role.
        if (!slot.allowMultiple && slot.filledCount > 1) {
          issues.add(RosterIssue(
            severity: RosterIssueSeverity.warning,
            code: 'multiple_not_allowed',
            message: '${dept.department.name}: ${slot.role.name} normally has '
                'one holder, but ${slot.filledCount} are assigned.',
            departmentId: dept.department.id,
            dutyRoleId: slot.role.id,
          ));
        }
      }
    }

    issues.addAll(_sameShiftConflicts());

    for (final conflict in externalConflicts) {
      final overridden = _isOverridden(conflict.staffId);
      issues.add(RosterIssue(
        severity: overridden
            ? RosterIssueSeverity.info
            : RosterIssueSeverity.warning,
        code: 'staff_conflict',
        message: overridden
            ? '${_name(conflict.staffId)}: overlapping duty accepted — '
                '${conflict.description}.'
            : 'Scheduling conflict: ${_name(conflict.staffId)} is already '
                'assigned during this period (${conflict.description}).',
        staffId: conflict.staffId,
        departmentId: conflict.departmentId,
      ));
    }

    issues.sort((a, b) => a.severity.index.compareTo(b.severity.index));
    return issues;
  }

  /// One person in two departments of this same shift.
  List<RosterIssue> _sameShiftConflicts() {
    final issues = <RosterIssue>[];
    _staffPlacements().forEach((staffId, placements) {
      final departmentIds =
          placements.map((p) => p.department.department.id).toSet();
      if (departmentIds.length < 2) return;

      final overridden = _isOverridden(staffId);
      final where = placements
          .map((p) => '${p.slot.role.name} in ${p.department.department.name}')
          .join(', ');
      issues.add(RosterIssue(
        severity:
            overridden ? RosterIssueSeverity.info : RosterIssueSeverity.warning,
        code: 'staff_conflict',
        message: overridden
            ? '${_name(staffId)}: covering more than one department this '
                'shift — accepted ($where).'
            : 'Scheduling conflict: ${_name(staffId)} is assigned to more than '
                'one department during this period ($where).',
        staffId: staffId,
        departmentId: placements.first.department.department.id,
      ));
    });
    return issues;
  }

  /// Whether a supervisor already accepted a conflict for this person.
  bool _isOverridden(String staffId) {
    for (final dept in departments) {
      for (final slot in dept.slots) {
        for (final a in slot.assignments) {
          if (a.staffId == staffId && a.conflictOverride) return true;
        }
      }
    }
    return false;
  }

  String _name(String staffId) =>
      staffById[staffId]?.name ?? 'This staff member';

  /// Findings that must be resolved before the roster can be stored.
  List<RosterIssue> get blockingIssues =>
      validate().where((i) => i.isBlocking).toList();

  /// Findings a publisher may knowingly accept.
  List<RosterIssue> get warnings => validate()
      .where((i) => i.severity == RosterIssueSeverity.warning)
      .toList();

  bool get canPublish => blockingIssues.isEmpty;
}
