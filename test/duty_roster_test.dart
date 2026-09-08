import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/roster_board.dart';
import 'package:icrc_fieldhospital/data/models/roster_models.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/roster_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

/// Walks the whole duty-roster workflow against the in-memory store, which
/// reproduces the constraints and triggers the migration installs: the
/// draft-vs-published audit rule, the denormalised shift id, and the refusal to
/// place the same person in one duty role twice.
void main() {
  late MockDatabaseService db;
  late RosterRepository repo;

  // Configuration, standing in for what the migration seeds.
  late Department theatre;
  late Department ward;
  late DutyRole surgeon;
  late DutyRole anesthetist;
  late DutyRole scrubNurse;
  late DutyRole wardDoctor;
  late DutyRole wardNurse;

  final staff = <String, UserProfile>{
    'ahmad': UserProfile(
        uid: 'ahmad', name: 'Dr. Ahmad', email: 'a@fh.org', role: 'surgeon'),
    'mohammed': UserProfile(
        uid: 'mohammed',
        name: 'Dr. Mohammed',
        email: 'm@fh.org',
        role: 'anesthetist'),
    'sara': UserProfile(
        uid: 'sara', name: 'Nurse Sara', email: 's@fh.org', role: 'nurse'),
    'lina': UserProfile(
        uid: 'lina', name: 'Nurse Lina', email: 'l@fh.org', role: 'nurse'),
    'omar': UserProfile(
        uid: 'omar', name: 'Dr. Omar', email: 'o@fh.org', role: 'doctor'),
  };

  DateTime day(int d) => DateTime(2026, 9, d);

  Future<String> createMorningShift(int d, {List<String> departments = const []}) async {
    final shiftId = await repo.createShift(DutyShift(
      id: '',
      shiftDate: day(d),
      startsAt: DateTime(2026, 9, d, 8),
      endsAt: DateTime(2026, 9, d, 16),
      shiftTypeId: 'morning',
      createdAt: DateTime.now(),
    ));
    for (var i = 0; i < departments.length; i++) {
      await repo.addDepartmentFromTemplate(
        shiftId: shiftId,
        departmentId: departments[i],
        templates: await repo.getDepartmentRoles().first,
        sortOrder: i,
      );
    }
    return shiftId;
  }

  /// Assembles the board the way RosterController does, so the tests exercise
  /// the same grouping and template attachment the UI renders from.
  Future<RosterBoard> buildBoard(String shiftId) async {
    final shift = (await repo.getShift(shiftId))!;
    final shiftDepartments = await repo.getShiftDepartments(shiftId).first;
    final assignments = await repo.getShiftAssignments(shiftId).first;
    final departments = await repo.getDepartments().first;
    final roles = await repo.getDutyRoles().first;
    final templates = await repo.getDepartmentRoles().first;

    final boards = <RosterDepartmentBoard>[];
    for (final sd in shiftDepartments) {
      final department = departments.firstWhere((d) => d.id == sd.departmentId);
      final rows =
          assignments.where((a) => a.shiftDepartmentId == sd.id).toList();
      final byRole = <String, List<ShiftAssignment>>{};
      for (final row in rows) {
        byRole.putIfAbsent(row.dutyRoleId, () => []).add(row);
      }
      boards.add(RosterDepartmentBoard(
        department: department,
        shiftDepartment: sd,
        slots: byRole.entries.map((e) {
          return RosterSlot(
            role: roles.firstWhere((r) => r.id == e.key),
            template: templates
                .where((t) =>
                    t.departmentId == department.id && t.dutyRoleId == e.key)
                .firstOrNull,
            assignments: e.value,
          );
        }).toList(),
      ));
    }

    return RosterBoard(
      shift: shift,
      departments: boards,
      staffById: staff,
    );
  }

  RosterSlot slotFor(RosterBoard board, String departmentId, String roleId) {
    return board.departments
        .firstWhere((d) => d.department.id == departmentId)
        .slots
        .firstWhere((s) => s.role.id == roleId);
  }

  setUp(() async {
    db = MockDatabaseService();
    repo = RosterRepository(db);

    final now = DateTime.now();
    theatre = Department(
        id: 'dept_ot',
        name: 'Operating Theatre',
        code: 'OT',
        kind: DepartmentKind.operatingTheater,
        createdAt: now);
    ward = Department(
        id: 'dept_ward',
        name: 'Surgical Ward',
        code: 'SW',
        kind: DepartmentKind.ward,
        createdAt: now);

    surgeon = DutyRole(
        id: 'role_surgeon',
        name: 'Surgeon on Duty',
        eligibleRoleIds: const ['surgeon', 'doctor'],
        createdAt: now);
    anesthetist = DutyRole(
        id: 'role_anes',
        name: 'Anesthesiologist on Duty',
        eligibleRoleIds: const ['anesthetist', 'doctor'],
        createdAt: now);
    scrubNurse = DutyRole(
        id: 'role_scrub',
        name: 'Scrub Nurse',
        eligibleRoleIds: const ['nurse'],
        createdAt: now);
    wardDoctor = DutyRole(
        id: 'role_doctor',
        name: 'Doctor',
        eligibleRoleIds: const ['doctor', 'surgeon'],
        createdAt: now);
    wardNurse = DutyRole(
        id: 'role_nurse',
        name: 'Nurse',
        eligibleRoleIds: const ['nurse'],
        createdAt: now);

    db.seedRosterConfiguration(
      departments: [theatre, ward],
      dutyRoles: [surgeon, anesthetist, scrubNurse, wardDoctor, wardNurse],
      shiftTypes: [
        const ShiftType(
            id: 'morning',
            name: 'Morning',
            defaultStart: '08:00:00',
            defaultEnd: '16:00:00'),
        const ShiftType(
            id: 'night',
            name: 'Night',
            defaultStart: '00:00:00',
            defaultEnd: '08:00:00'),
      ],
      templates: [
        // Theatre: one of each, all required.
        const DepartmentRole(
            id: 't1',
            departmentId: 'dept_ot',
            dutyRoleId: 'role_surgeon',
            sortOrder: 1),
        const DepartmentRole(
            id: 't2',
            departmentId: 'dept_ot',
            dutyRoleId: 'role_anes',
            sortOrder: 2),
        const DepartmentRole(
            id: 't3',
            departmentId: 'dept_ot',
            dutyRoleId: 'role_scrub',
            sortOrder: 3),
        // Ward: one doctor, and three nurses.
        const DepartmentRole(
            id: 't4',
            departmentId: 'dept_ward',
            dutyRoleId: 'role_doctor',
            sortOrder: 1),
        const DepartmentRole(
            id: 't5',
            departmentId: 'dept_ward',
            dutyRoleId: 'role_nurse',
            allowMultiple: true,
            minStaff: 3,
            sortOrder: 2),
      ],
    );
  });

  group('Shift creation and template expansion', () {
    test('creates a draft shift', () async {
      final shiftId = await createMorningShift(8);
      final shift = await repo.getShift(shiftId);

      expect(shift, isNotNull);
      expect(shift!.status, ShiftStatus.draft);
      expect(shift.startsAt.hour, 8);
      expect(shift.endsAt.hour, 16);
    });

    test('adding a department generates one slot per template role', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);
      final assignments = await repo.getShiftAssignments(shiftId).first;

      expect(assignments, hasLength(3));
      expect(
        assignments.map((a) => a.dutyRoleId).toSet(),
        {'role_surgeon', 'role_anes', 'role_scrub'},
      );
      expect(assignments.every((a) => !a.isFilled), isTrue,
          reason: 'template expansion creates empty slots to fill');
    });

    test('a role allowing multiple staff gets one slot per expected person',
        () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ward']);
      final assignments = await repo.getShiftAssignments(shiftId).first;

      final nurseSlots =
          assignments.where((a) => a.dutyRoleId == 'role_nurse').toList();
      expect(nurseSlots, hasLength(3),
          reason: 'the ward template expects three nurses');
      expect(assignments.where((a) => a.dutyRoleId == 'role_doctor'),
          hasLength(1));
    });

    test('every assignment carries the denormalised shift id', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);
      final assignments = await repo.getShiftAssignments(shiftId).first;

      expect(assignments.every((a) => a.shiftId == shiftId), isTrue);
    });

    test('the same department cannot be added to one shift twice', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);

      expect(
        () => repo.addDepartmentFromTemplate(
          shiftId: shiftId,
          departmentId: 'dept_ot',
          templates: const [],
        ),
        throwsA(isA<StateError>()),
      );
    });

    test('editing a shift never writes back to the template', () async {
      final before = await repo.getDepartmentRoles().first;
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);

      await repo.addSlot(
        shiftDepartmentId:
            (await repo.getShiftDepartments(shiftId).first).first.id,
        dutyRoleId: 'role_nurse',
      );

      final after = await repo.getDepartmentRoles().first;
      expect(after.length, before.length);
      expect(after.map((t) => t.id).toSet(), before.map((t) => t.id).toSet());
    });
  });

  group('Assignment', () {
    late String shiftId;
    late List<ShiftAssignment> slots;

    setUp(() async {
      shiftId =
          await createMorningShift(8, departments: ['dept_ot', 'dept_ward']);
      slots = await repo.getShiftAssignments(shiftId).first;
    });

    test('assigns one staff member to a single-holder role', () async {
      final slot = slots.firstWhere((a) => a.dutyRoleId == 'role_surgeon');
      await repo.updateShiftAssignment(
          slot.copyWith(staffId: 'ahmad', staffRoleSnapshot: 'surgeon'));

      final board = await buildBoard(shiftId);
      final filled = slotFor(board, 'dept_ot', 'role_surgeon');

      expect(filled.filledCount, 1);
      expect(filled.filled.single.staffId, 'ahmad');
      expect(filled.allowMultiple, isFalse);
    });

    test('assigns several staff to a role that allows multiple', () async {
      final nurseSlots =
          slots.where((a) => a.dutyRoleId == 'role_nurse').toList();
      await repo.updateShiftAssignment(
          nurseSlots[0].copyWith(staffId: 'sara', staffRoleSnapshot: 'nurse'));
      await repo.updateShiftAssignment(
          nurseSlots[1].copyWith(staffId: 'lina', staffRoleSnapshot: 'nurse'));

      final board = await buildBoard(shiftId);
      final nurses = slotFor(board, 'dept_ward', 'role_nurse');

      expect(nurses.allowMultiple, isTrue);
      expect(nurses.filledCount, 2);
      expect(nurses.staffIds, containsAll(['sara', 'lina']));
    });

    test('refuses the same person twice in one duty role', () async {
      final nurseSlots =
          slots.where((a) => a.dutyRoleId == 'role_nurse').toList();
      await repo.updateShiftAssignment(nurseSlots[0].copyWith(staffId: 'sara'));

      expect(
        () => repo.updateShiftAssignment(nurseSlots[1].copyWith(staffId: 'sara')),
        throwsA(isA<StateError>()),
      );
    });

    test('snapshots the RBAC role so history is not rewritten later', () async {
      final slot = slots.firstWhere((a) => a.dutyRoleId == 'role_surgeon');
      await repo.updateShiftAssignment(
          slot.copyWith(staffId: 'ahmad', staffRoleSnapshot: 'surgeon'));

      final stored = (await repo.getShiftAssignments(shiftId).first)
          .firstWhere((a) => a.id == slot.id);
      expect(stored.staffRoleSnapshot, 'surgeon');
    });
  });

  group('Validation', () {
    test('reports every unfilled required role', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);
      final board = await buildBoard(shiftId);

      final unfilled = board
          .validate()
          .where((i) => i.code == 'required_role_unfilled')
          .toList();
      expect(unfilled, hasLength(3));
      expect(board.isComplete, isFalse);
    });

    test('counts a partly staffed multi-holder role as still short', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ward']);
      final slots = await repo.getShiftAssignments(shiftId).first;
      final nurses = slots.where((a) => a.dutyRoleId == 'role_nurse').toList();

      await repo.updateShiftAssignment(nurses[0].copyWith(staffId: 'sara'));
      await repo.updateShiftAssignment(nurses[1].copyWith(staffId: 'lina'));

      final board = await buildBoard(shiftId);
      final issue = board
          .validate()
          .firstWhere((i) => i.code == 'required_role_unfilled' &&
              i.dutyRoleId == 'role_nurse');
      expect(issue.message, contains('1 more Nurse needed'),
          reason: 'two of three nurses are rostered — "not assigned" would '
              'read as though the ward were empty');
    });

    test('a role with nobody in it reads as unassigned, not as short', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ward']);
      final board = await buildBoard(shiftId);

      final nurseIssue = board.validate().firstWhere(
          (i) => i.code == 'required_role_unfilled' && i.dutyRoleId == 'role_nurse');
      expect(nurseIssue.message, contains('Nurse not assigned'));

      final ward = board.departments.single;
      expect(ward.completionSummary, contains('Doctor not assigned'));
      expect(ward.completionSummary, contains('Nurse not assigned'));
    });

    test('flags staff whose role is not eligible for the duty role', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);
      final slots = await repo.getShiftAssignments(shiftId).first;
      final scrub = slots.firstWhere((a) => a.dutyRoleId == 'role_scrub');

      // A surgeon in the Scrub Nurse slot: permitted, but flagged.
      await repo.updateShiftAssignment(
          scrub.copyWith(staffId: 'ahmad', staffRoleSnapshot: 'surgeon'));

      final board = await buildBoard(shiftId);
      final issue =
          board.validate().firstWhere((i) => i.code == 'ineligible_staff');
      expect(issue.staffId, 'ahmad');
      expect(issue.severity, RosterIssueSeverity.warning);
    });

    test('detects one person placed in two departments of the same shift',
        () async {
      final shiftId =
          await createMorningShift(8, departments: ['dept_ot', 'dept_ward']);
      final slots = await repo.getShiftAssignments(shiftId).first;

      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'omar', staffRoleSnapshot: 'doctor'));
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_doctor')
          .copyWith(staffId: 'omar', staffRoleSnapshot: 'doctor'));

      final board = await buildBoard(shiftId);
      final conflict =
          board.validate().firstWhere((i) => i.code == 'staff_conflict');
      expect(conflict.staffId, 'omar');
      expect(conflict.message, contains('Scheduling conflict'));
    });

    test('an accepted overlap is downgraded from warning to note', () async {
      final shiftId =
          await createMorningShift(8, departments: ['dept_ot', 'dept_ward']);
      final slots = await repo.getShiftAssignments(shiftId).first;

      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(
              staffId: 'omar',
              conflictOverride: true,
              overrideReason: 'covering both'));
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_doctor')
          .copyWith(staffId: 'omar'));

      final board = await buildBoard(shiftId);
      final conflict =
          board.validate().firstWhere((i) => i.code == 'staff_conflict');
      expect(conflict.severity, RosterIssueSeverity.info);
    });

    test('an inverted window blocks the roster outright', () async {
      final shiftId = await createMorningShift(8);
      final shift = (await repo.getShift(shiftId))!;
      final board = RosterBoard(
        shift: shift.copyWith(endsAt: shift.startsAt.subtract(const Duration(hours: 1))),
      );

      expect(board.blockingIssues.map((i) => i.code), contains('invalid_window'));
      expect(board.canPublish, isFalse);
    });

    test('a fully staffed roster is publishable with no findings', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);
      final slots = await repo.getShiftAssignments(shiftId).first;

      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'ahmad', staffRoleSnapshot: 'surgeon'));
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_anes')
          .copyWith(staffId: 'mohammed', staffRoleSnapshot: 'anesthetist'));
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_scrub')
          .copyWith(staffId: 'sara', staffRoleSnapshot: 'nurse'));

      final board = await buildBoard(shiftId);
      expect(board.validate(), isEmpty);
      expect(board.isComplete, isTrue);
      expect(board.canPublish, isTrue);
    });
  });

  group('Cross-shift conflicts', () {
    test('finds overlapping duty on another shift', () async {
      final first = await createMorningShift(8, departments: ['dept_ot']);
      await repo.setStatus(first, ShiftStatus.published);
      final slots = await repo.getShiftAssignments(first).first;
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'ahmad'));

      final second = await createMorningShift(8, departments: ['dept_ward']);
      final secondShift = (await repo.getShift(second))!;

      final conflicts = await repo.findConflicts(
        staffId: 'ahmad',
        startsAt: secondShift.startsAt,
        endsAt: secondShift.endsAt,
        excludeShiftId: second,
      );

      expect(conflicts, hasLength(1));
      expect(conflicts.single.departmentName, 'Operating Theatre');
      expect(conflicts.single.dutyRoleName, 'Surgeon on Duty');
    });

    test('a non-overlapping shift on the same day is not a conflict', () async {
      final morning = await createMorningShift(8, departments: ['dept_ot']);
      await repo.setStatus(morning, ShiftStatus.published);
      final slots = await repo.getShiftAssignments(morning).first;
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'ahmad'));

      final conflicts = await repo.findConflicts(
        staffId: 'ahmad',
        startsAt: DateTime(2026, 9, 8, 16),
        endsAt: DateTime(2026, 9, 9, 0),
      );

      expect(conflicts, isEmpty);
    });

    test('a cancelled shift never conflicts', () async {
      final first = await createMorningShift(8, departments: ['dept_ot']);
      await repo.setStatus(first, ShiftStatus.published);
      final slots = await repo.getShiftAssignments(first).first;
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'ahmad'));
      await repo.setStatus(first, ShiftStatus.cancelled);

      final conflicts = await repo.findConflicts(
        staffId: 'ahmad',
        startsAt: DateTime(2026, 9, 8, 8),
        endsAt: DateTime(2026, 9, 8, 16),
      );

      expect(conflicts, isEmpty);
    });
  });

  group('Publishing and the audit trail', () {
    late String shiftId;

    setUp(() async {
      shiftId = await createMorningShift(8, departments: ['dept_ot']);
    });

    test('draft edits are not recorded', () async {
      final slots = await repo.getShiftAssignments(shiftId).first;
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'ahmad'));

      expect(await repo.getAssignmentHistory(shiftId: shiftId), isEmpty);
    });

    test('a reassignment after publishing records who, what and why', () async {
      final slots = await repo.getShiftAssignments(shiftId).first;
      final surgeonSlot =
          slots.firstWhere((a) => a.dutyRoleId == 'role_surgeon');
      await repo.updateShiftAssignment(surgeonSlot.copyWith(staffId: 'ahmad'));
      await repo.setStatus(shiftId, ShiftStatus.published);

      final current = (await repo.getShiftAssignments(shiftId).first)
          .firstWhere((a) => a.id == surgeonSlot.id);
      await repo.updateShiftAssignment(
        current.copyWith(staffId: 'omar'),
        changeReason: 'Dr. Ahmad called to another facility',
      );

      final history = await repo.getAssignmentHistory(shiftId: shiftId);
      expect(history, hasLength(1));
      expect(history.single.action, 'reassigned');
      expect(history.single.previousStaffId, 'ahmad');
      expect(history.single.newStaffId, 'omar');
      expect(history.single.reason, 'Dr. Ahmad called to another facility');
    });

    test('clearing and removing a published slot are both recorded', () async {
      final slots = await repo.getShiftAssignments(shiftId).first;
      final scrub = slots.firstWhere((a) => a.dutyRoleId == 'role_scrub');
      final anes = slots.firstWhere((a) => a.dutyRoleId == 'role_anes');
      await repo.updateShiftAssignment(scrub.copyWith(staffId: 'sara'));
      await repo.updateShiftAssignment(anes.copyWith(staffId: 'mohammed'));
      await repo.setStatus(shiftId, ShiftStatus.published);

      final live = await repo.getShiftAssignments(shiftId).first;
      await repo.updateShiftAssignment(
        live.firstWhere((a) => a.id == scrub.id).copyWith(clearStaff: true),
        changeReason: 'went off sick',
      );
      await repo.deleteShiftAssignment(anes.id, reason: 'cover withdrawn');

      final history = await repo.getAssignmentHistory(shiftId: shiftId);
      expect(history.map((h) => h.action), containsAll(['cleared', 'removed']));
      expect(history.map((h) => h.reason),
          containsAll(['went off sick', 'cover withdrawn']));
    });

    test('effectiveStatus tracks the clock without a background job', () async {
      final shift = (await repo.getShift(shiftId))!;
      await repo.setStatus(shiftId, ShiftStatus.published);
      final published = (await repo.getShift(shiftId))!;

      expect(published.effectiveStatus(shift.startsAt.subtract(const Duration(hours: 1))),
          ShiftStatus.published);
      expect(published.effectiveStatus(shift.startsAt.add(const Duration(hours: 1))),
          ShiftStatus.active);
      expect(published.effectiveStatus(shift.endsAt.add(const Duration(hours: 1))),
          ShiftStatus.completed);
    });

    test('a draft never reads as active however late it gets', () async {
      final shift = (await repo.getShift(shiftId))!;
      expect(shift.effectiveStatus(shift.startsAt.add(const Duration(hours: 1))),
          ShiftStatus.draft);
    });
  });

  group('Copying a roster', () {
    test('produces an independent draft with the same staffing', () async {
      final source = await createMorningShift(8, departments: ['dept_ot']);
      final slots = await repo.getShiftAssignments(source).first;
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'ahmad', staffRoleSnapshot: 'surgeon'));
      await repo.setStatus(source, ShiftStatus.published);

      final sourceShift = (await repo.getShift(source))!;
      final copyId = await repo.copyRoster(
        source: sourceShift,
        targetDate: day(9),
      );

      final copy = (await repo.getShift(copyId))!;
      expect(copy.id, isNot(source));
      expect(copy.status, ShiftStatus.draft,
          reason: 'a copy must be reviewed and published on its own');
      expect(copy.shiftDate, day(9));
      expect(copy.startsAt, DateTime(2026, 9, 9, 8));
      expect(copy.endsAt, DateTime(2026, 9, 9, 16));

      final copied = await repo.getShiftAssignments(copyId).first;
      expect(copied, hasLength(3));
      expect(
        copied.firstWhere((a) => a.dutyRoleId == 'role_surgeon').staffId,
        'ahmad',
      );
    });

    test('leaves the source roster untouched', () async {
      final source = await createMorningShift(8, departments: ['dept_ot']);
      await repo.setStatus(source, ShiftStatus.published);
      final before = await repo.getShiftAssignments(source).first;

      final copyId = await repo.copyRoster(
        source: (await repo.getShift(source))!,
        targetDate: day(9),
      );
      final copied = await repo.getShiftAssignments(copyId).first;
      await repo.updateShiftAssignment(
          copied.first.copyWith(staffId: 'ahmad'));

      final after = await repo.getShiftAssignments(source).first;
      expect((await repo.getShift(source))!.status, ShiftStatus.published);
      expect(after.map((a) => a.staffId).toList(),
          before.map((a) => a.staffId).toList());
    });

    test('can copy the structure without the staff', () async {
      final source = await createMorningShift(8, departments: ['dept_ot']);
      final slots = await repo.getShiftAssignments(source).first;
      await repo.updateShiftAssignment(
          slots.first.copyWith(staffId: 'ahmad'));

      final copyId = await repo.copyRoster(
        source: (await repo.getShift(source))!,
        targetDate: day(9),
        copyStaff: false,
      );

      final copied = await repo.getShiftAssignments(copyId).first;
      expect(copied, hasLength(3));
      expect(copied.every((a) => !a.isFilled), isTrue);
    });

    test('shifts an overnight window by whole days', () async {
      final nightId = await repo.createShift(DutyShift(
        id: '',
        shiftDate: day(8),
        startsAt: DateTime(2026, 9, 8, 22),
        endsAt: DateTime(2026, 9, 9, 6),
        shiftTypeId: 'night',
        createdAt: DateTime.now(),
      ));

      final copyId = await repo.copyRoster(
        source: (await repo.getShift(nightId))!,
        targetDate: day(11),
      );
      final copy = (await repo.getShift(copyId))!;

      expect(copy.startsAt, DateTime(2026, 9, 11, 22));
      expect(copy.endsAt, DateTime(2026, 9, 12, 6),
          reason: 'the overnight span must survive the move');
    });
  });

  group('Reading the roster', () {
    test('coversInstant is half-open so back-to-back shifts do not overlap',
        () async {
      final morning = DutyShift(
        id: 'm',
        shiftDate: day(8),
        startsAt: DateTime(2026, 9, 8, 8),
        endsAt: DateTime(2026, 9, 8, 16),
        shiftTypeId: 'morning',
        createdAt: DateTime.now(),
      );

      expect(morning.coversInstant(DateTime(2026, 9, 8, 8)), isTrue);
      expect(morning.coversInstant(DateTime(2026, 9, 8, 15, 59)), isTrue);
      expect(morning.coversInstant(DateTime(2026, 9, 8, 16)), isFalse);
    });

    test('lists a staff member\'s own assignments', () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);
      final slots = await repo.getShiftAssignments(shiftId).first;
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'ahmad'));

      final mine = await repo.getAssignmentsForStaff('ahmad').first;
      expect(mine, hasLength(1));
      expect(mine.single.shiftId, shiftId);
    });

    test('a historical roster still resolves after a staff role changes',
        () async {
      final shiftId = await createMorningShift(8, departments: ['dept_ot']);
      final slots = await repo.getShiftAssignments(shiftId).first;
      await repo.updateShiftAssignment(slots
          .firstWhere((a) => a.dutyRoleId == 'role_surgeon')
          .copyWith(staffId: 'ahmad', staffRoleSnapshot: 'surgeon'));

      // Ahmad is later reclassified; the roster must not be re-judged by it.
      final board = await buildBoard(shiftId);
      final reclassified = {
        ...staff,
        'ahmad': staff['ahmad']!.copyWith(role: 'pharmacist'),
      };
      final rejudged = board.copyWith(staffById: reclassified);

      expect(
        rejudged.validate().where((i) => i.code == 'ineligible_staff'),
        isEmpty,
        reason: 'the snapshot, not the current role, decides eligibility',
      );
    });

    test('date filtering narrows the shift list', () async {
      await createMorningShift(5);
      await createMorningShift(8);
      await createMorningShift(20);

      final window =
          await repo.getShifts(from: day(7), to: day(10)).first;
      expect(window, hasLength(1));
      expect(window.single.shiftDate, day(8));
    });
  });
}
