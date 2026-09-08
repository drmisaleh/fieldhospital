import '../models/roster_board.dart';
import '../models/roster_models.dart';
import '../models/user_profile.dart';
import '../services/database_service.dart';

/// Duty roster data access, plus the two operations that are more than a
/// single table write: expanding a department template into slots, and copying
/// a previous roster.
///
/// Both live here rather than in the controller because they are rules about
/// the data — what a department normally staffs, and what "copy" means — and
/// the controller should not be the only place they are testable.
class RosterRepository {
  final DatabaseService _db;

  RosterRepository(this._db);

  // --- Configuration --------------------------------------------------------

  Stream<List<Department>> getDepartments() => _db.getDepartmentsStream();

  Future<String> addDepartment(Department department) =>
      _db.addDepartment(department);

  Future<void> updateDepartment(Department department) =>
      _db.updateDepartment(department);

  Future<void> archiveDepartment(String id, {String? reason}) =>
      _db.archiveDepartment(id, reason: reason);

  Stream<List<ShiftType>> getShiftTypes() => _db.getShiftTypesStream();

  Stream<List<DutyRole>> getDutyRoles() => _db.getDutyRolesStream();

  Future<String> addDutyRole(DutyRole role) => _db.addDutyRole(role);

  Future<void> updateDutyRole(DutyRole role) => _db.updateDutyRole(role);

  Future<void> archiveDutyRole(String id, {String? reason}) =>
      _db.archiveDutyRole(id, reason: reason);

  Stream<List<DepartmentRole>> getDepartmentRoles() =>
      _db.getDepartmentRolesStream();

  Future<String> addDepartmentRole(DepartmentRole template) =>
      _db.addDepartmentRole(template);

  Future<void> updateDepartmentRole(DepartmentRole template) =>
      _db.updateDepartmentRole(template);

  Future<void> deleteDepartmentRole(String id) => _db.deleteDepartmentRole(id);

  // --- Shifts ---------------------------------------------------------------

  Stream<List<DutyShift>> getShifts({DateTime? from, DateTime? to}) =>
      _db.getShiftsStream(from: from, to: to);

  Future<DutyShift?> getShift(String shiftId) => _db.getShift(shiftId);

  Future<String> createShift(DutyShift shift) => _db.addShift(shift);

  Future<void> updateShift(DutyShift shift) => _db.updateShift(shift);

  Future<void> deleteShift(String shiftId) => _db.deleteShift(shiftId);

  Future<void> setStatus(String shiftId, ShiftStatus status) =>
      _db.setShiftStatus(shiftId, status);

  Stream<List<ShiftDepartment>> getShiftDepartments(String shiftId) =>
      _db.getShiftDepartmentsStream(shiftId);

  Stream<List<ShiftAssignment>> getShiftAssignments(String shiftId) =>
      _db.getShiftAssignmentsStream(shiftId);

  Future<void> removeShiftDepartment(String shiftDepartmentId) =>
      _db.removeShiftDepartment(shiftDepartmentId);

  Future<String> addShiftAssignment(ShiftAssignment assignment) =>
      _db.addShiftAssignment(assignment);

  Future<void> updateShiftAssignment(
    ShiftAssignment assignment, {
    String? changeReason,
  }) =>
      _db.updateShiftAssignment(assignment, changeReason: changeReason);

  Future<void> deleteShiftAssignment(String assignmentId, {String? reason}) =>
      _db.deleteShiftAssignment(assignmentId, reason: reason);

  Stream<List<ShiftAssignment>> getAssignmentsForStaff(
    String staffId, {
    DateTime? from,
    DateTime? to,
  }) =>
      _db.getAssignmentsForStaffStream(staffId, from: from, to: to);

  Future<List<StaffConflict>> findConflicts({
    required String staffId,
    required DateTime startsAt,
    required DateTime endsAt,
    String? excludeShiftId,
  }) =>
      _db.findStaffConflicts(
        staffId: staffId,
        startsAt: startsAt,
        endsAt: endsAt,
        excludeShiftId: excludeShiftId,
      );

  Future<List<UserProfile>> getEligibleStaff(String dutyRoleId) =>
      _db.getEligibleStaff(dutyRoleId);

  Future<List<ShiftAssignmentHistoryEntry>> getAssignmentHistory({
    String? shiftId,
    String? assignmentId,
    int limit = 200,
  }) =>
      _db.getAssignmentHistory(
        shiftId: shiftId,
        assignmentId: assignmentId,
        limit: limit,
      );

  // --- Composite operations -------------------------------------------------

  /// Adds [departmentId] to [shiftId] and creates one empty slot per role in
  /// that department's template.
  ///
  /// A role marked `allowMultiple` gets `minStaff` slots so the expected number
  /// of nurses is visible as blanks to fill rather than as a count someone has
  /// to remember. The template is only read; requirement 6 forbids a shift edit
  /// writing back to it.
  Future<String> addDepartmentFromTemplate({
    required String shiftId,
    required String departmentId,
    required List<DepartmentRole> templates,
    int sortOrder = 0,
  }) async {
    final shiftDepartmentId = await _db.addShiftDepartment(ShiftDepartment(
      id: '',
      shiftId: shiftId,
      departmentId: departmentId,
      sortOrder: sortOrder,
    ));

    final forDepartment = templates
        .where((t) => t.departmentId == departmentId)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    final now = DateTime.now();
    final slots = <ShiftAssignment>[];
    for (final template in forDepartment) {
      final count = template.allowMultiple
          ? (template.minStaff < 1 ? 1 : template.minStaff)
          : 1;
      for (var i = 0; i < count; i++) {
        slots.add(ShiftAssignment(
          id: '',
          shiftDepartmentId: shiftDepartmentId,
          dutyRoleId: template.dutyRoleId,
          sortOrder: template.sortOrder * 100 + i,
          createdAt: now,
        ));
      }
    }
    if (slots.isNotEmpty) await _db.addShiftAssignments(slots);
    return shiftDepartmentId;
  }

  /// Adds one more slot for a role that already appears in a department —
  /// the "+ Add Nurse" action.
  Future<String> addSlot({
    required String shiftDepartmentId,
    required String dutyRoleId,
    int sortOrder = 0,
  }) {
    return _db.addShiftAssignment(ShiftAssignment(
      id: '',
      shiftDepartmentId: shiftDepartmentId,
      dutyRoleId: dutyRoleId,
      sortOrder: sortOrder,
      createdAt: DateTime.now(),
    ));
  }

  /// Creates a new draft shift with [source]'s departments and staff.
  ///
  /// The copy is independent in every sense: a new shift row, new department
  /// rows, new assignments, and status reset to draft so the duplicate has to
  /// be reviewed and published on its own. [source] is not read again after
  /// this returns and is never modified.
  Future<String> copyRoster({
    required DutyShift source,
    required DateTime targetDate,
    DateTime? startsAt,
    DateTime? endsAt,
    bool copyStaff = true,
  }) async {
    final dayShift = DateTime(targetDate.year, targetDate.month, targetDate.day)
        .difference(DateTime(
      source.shiftDate.year,
      source.shiftDate.month,
      source.shiftDate.day,
    ));

    final newShiftId = await _db.addShift(DutyShift(
      id: '',
      shiftDate: targetDate,
      startsAt: startsAt ?? source.startsAt.add(dayShift),
      endsAt: endsAt ?? source.endsAt.add(dayShift),
      shiftTypeId: source.shiftTypeId,
      status: ShiftStatus.draft,
      notes: source.notes,
      createdAt: DateTime.now(),
    ));

    final sourceDepartments = await _db.getShiftDepartmentsStream(source.id).first;
    final sourceAssignments = await _db.getShiftAssignmentsStream(source.id).first;
    final now = DateTime.now();

    for (final department in sourceDepartments) {
      final newDepartmentId = await _db.addShiftDepartment(ShiftDepartment(
        id: '',
        shiftId: newShiftId,
        departmentId: department.departmentId,
        notes: department.notes,
        sortOrder: department.sortOrder,
      ));

      final copies = sourceAssignments
          .where((a) => a.shiftDepartmentId == department.id)
          .map((a) => ShiftAssignment(
                id: '',
                shiftDepartmentId: newDepartmentId,
                dutyRoleId: a.dutyRoleId,
                staffId: copyStaff ? a.staffId : null,
                staffRoleSnapshot: copyStaff ? a.staffRoleSnapshot : null,
                sortOrder: a.sortOrder,
                createdAt: now,
              ))
          .toList();
      if (copies.isNotEmpty) await _db.addShiftAssignments(copies);
    }

    return newShiftId;
  }
}
