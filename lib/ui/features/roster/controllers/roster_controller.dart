import 'dart:async';

import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/roster_board.dart';
import '../../../../data/models/roster_models.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/roster_repository.dart';
import '../../../../data/services/auth_service.dart';
import '../../auth/controllers/auth_controller.dart';

/// State for every roster screen: the dashboard, the shift editor, the staff's
/// own duty list and the historical search.
///
/// The configuration streams (departments, duty roles, templates, shift types)
/// stay bound for the controller's life — they are small, shared by every
/// screen, and needed to render a department name anywhere. The per-shift
/// streams are rebound as the selection changes, so only one roster is
/// subscribed at a time.
class RosterController extends GetxController {
  final RosterRepository _repo;
  final AuthRepository _authRepo;

  RosterController(this._repo, this._authRepo);

  // --- Configuration ---
  final RxList<Department> departments = <Department>[].obs;
  final RxList<DutyRole> dutyRoles = <DutyRole>[].obs;
  final RxList<DepartmentRole> departmentRoles = <DepartmentRole>[].obs;
  final RxList<ShiftType> shiftTypes = <ShiftType>[].obs;

  // --- Shifts ---
  final RxList<DutyShift> shifts = <DutyShift>[].obs;
  final RxnString selectedShiftId = RxnString();
  final RxList<ShiftDepartment> selectedShiftDepartments = <ShiftDepartment>[].obs;
  final RxList<ShiftAssignment> selectedShiftAssignments = <ShiftAssignment>[].obs;

  /// Conflicts found for staff on the selected shift, keyed by staff id.
  final RxMap<String, List<StaffConflict>> conflictsByStaff =
      <String, List<StaffConflict>>{}.obs;

  // --- Staff directory ---
  final RxList<UserProfile> staff = <UserProfile>[].obs;
  final RxBool isStaffLoading = false.obs;

  // --- My duty ---
  final RxList<ShiftAssignment> myAssignments = <ShiftAssignment>[].obs;

  // --- History search filters ---
  final Rxn<DateTime> historyFrom = Rxn<DateTime>();
  final Rxn<DateTime> historyTo = Rxn<DateTime>();
  final RxnString historyShiftTypeId = RxnString();
  final Rxn<ShiftStatus> historyStatus = Rxn<ShiftStatus>();

  final RxBool isLoading = false.obs;
  final RxBool isSaving = false.obs;
  final RxnString errorMessage = RxnString();

  StreamSubscription<List<Department>>? _departmentsSub;
  StreamSubscription<List<DutyRole>>? _dutyRolesSub;
  StreamSubscription<List<DepartmentRole>>? _departmentRolesSub;
  StreamSubscription<List<ShiftType>>? _shiftTypesSub;
  StreamSubscription<List<DutyShift>>? _shiftsSub;
  StreamSubscription<List<ShiftDepartment>>? _shiftDepartmentsSub;
  StreamSubscription<List<ShiftAssignment>>? _assignmentsSub;
  StreamSubscription<List<ShiftAssignment>>? _myDutySub;

  bool _bound = false;

  @override
  void onInit() {
    super.onInit();
    // Every roster table is behind `auth.uid() is not null`, so subscribing
    // before a session exists would seed each stream from an RLS-empty select
    // that never re-runs. Same reasoning as DashboardController.
    final authService = Get.find<AuthService>();
    if (authService.currentUser != null) _bind();
    authService.onAuthStateChanged.listen((user) {
      if (user != null && !_bound) {
        _bind();
      } else if (user == null) {
        _unbind();
      }
    });
  }

  void _bind() {
    if (_bound) return;
    _bound = true;
    isLoading.value = true;

    _departmentsSub = LiveSubscription('Departments', () => _repo.getDepartments(), departments.assignAll);
    _dutyRolesSub = LiveSubscription('Duty roles', () => _repo.getDutyRoles(), dutyRoles.assignAll);
    _departmentRolesSub =
        LiveSubscription('Department roles', () => _repo.getDepartmentRoles(), departmentRoles.assignAll);
    _shiftTypesSub = LiveSubscription('Shift types', () => _repo.getShiftTypes(), shiftTypes.assignAll);

    // A rolling window rather than the whole history: the dashboard and the
    // editor only ever look a few days either side of today, and the history
    // screen widens it on demand via [loadShiftWindow].
    loadShiftWindow(
      from: DateTime.now().subtract(const Duration(days: 14)),
      to: DateTime.now().add(const Duration(days: 30)),
    );

    _bindMyDuty();
    isLoading.value = false;
  }

  void _unbind() {
    _bound = false;
    _departmentsSub?.cancel();
    _dutyRolesSub?.cancel();
    _departmentRolesSub?.cancel();
    _shiftTypesSub?.cancel();
    _shiftsSub?.cancel();
    _shiftDepartmentsSub?.cancel();
    _assignmentsSub?.cancel();
    _myDutySub?.cancel();
    departments.clear();
    dutyRoles.clear();
    departmentRoles.clear();
    shiftTypes.clear();
    shifts.clear();
    myAssignments.clear();
  }

  @override
  void onClose() {
    _unbind();
    super.onClose();
  }

  /// Re-subscribes the shift list to a different date window.
  void loadShiftWindow({DateTime? from, DateTime? to}) {
    _shiftsSub?.cancel();
    _shiftsSub = LiveSubscription('Shifts', () => _repo.getShifts(from: from, to: to), shifts.assignAll);
  }

  void _bindMyDuty() {
    final uid = _authRepo.currentUser?.uid;
    if (uid == null) return;
    _myDutySub?.cancel();
    _myDutySub = LiveSubscription('My duty', () => _repo.getAssignmentsForStaff(uid), myAssignments.assignAll);
  }

  Future<void> loadStaff() async {
    if (staff.isNotEmpty || isStaffLoading.value) return;
    try {
      isStaffLoading.value = true;
      staff.assignAll(await _authRepo.getAllUsers());
    } catch (e) {
      errorMessage.value = _clean(e);
    } finally {
      isStaffLoading.value = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Permissions
  // ---------------------------------------------------------------------------

  AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;

  bool get canManage => _auth?.can(AppPermissions.manageRoster) ?? false;
  bool get canPublish => _auth?.can(AppPermissions.publishRoster) ?? false;
  bool get canConfigure => _auth?.can(AppPermissions.configureRoster) ?? false;

  /// Reading the assignment change trail. Mirrors the RLS policy on
  /// shift_assignment_history, so the UI does not offer a view the database
  /// will answer with an empty set.
  bool get canViewAudit =>
      _auth?.canAny([
        AppPermissions.manageRoster,
        AppPermissions.viewAuditLogs,
      ]) ??
      false;

  // ---------------------------------------------------------------------------
  // Lookups
  // ---------------------------------------------------------------------------

  Department? departmentById(String? id) =>
      departments.firstWhereOrNull((d) => d.id == id);

  DutyRole? dutyRoleById(String? id) =>
      dutyRoles.firstWhereOrNull((r) => r.id == id);

  ShiftType? shiftTypeById(String? id) =>
      shiftTypes.firstWhereOrNull((t) => t.id == id);

  UserProfile? staffById(String? id) =>
      staff.firstWhereOrNull((s) => s.uid == id);

  DutyShift? shiftById(String? id) =>
      shifts.firstWhereOrNull((s) => s.id == id);

  Map<String, UserProfile> get staffMap => {for (final s in staff) s.uid: s};

  /// Departments not yet on [shiftId], for the "add department" picker.
  List<Department> availableDepartmentsFor(String shiftId) {
    final taken = selectedShiftDepartments
        .where((sd) => sd.shiftId == shiftId)
        .map((sd) => sd.departmentId)
        .toSet();
    return departments
        .where((d) => d.isActive && !taken.contains(d.id))
        .toList();
  }

  /// The template rows for one department, in display order.
  List<DepartmentRole> templateFor(String departmentId) {
    final rows = departmentRoles
        .where((t) => t.departmentId == departmentId)
        .toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    return rows;
  }

  /// Staff whose RBAC role the duty role accepts. Filters the loaded directory
  /// rather than round-tripping, so the picker opens without a spinner; the
  /// database function is the authority when it matters.
  List<UserProfile> eligibleStaffFor(String dutyRoleId) {
    final role = dutyRoleById(dutyRoleId);
    if (role == null) return staff.where((s) => s.isActive).toList();
    return staff.where((s) => s.isActive && role.acceptsRole(s.role)).toList();
  }

  // ---------------------------------------------------------------------------
  // Selection and assembly
  // ---------------------------------------------------------------------------

  void selectShift(String? shiftId) {
    if (selectedShiftId.value == shiftId) return;
    selectedShiftId.value = shiftId;
    _shiftDepartmentsSub?.cancel();
    _assignmentsSub?.cancel();
    selectedShiftDepartments.clear();
    selectedShiftAssignments.clear();
    conflictsByStaff.clear();
    if (shiftId == null) return;

    _shiftDepartmentsSub = LiveSubscription('Shift departments', () => _repo
        .getShiftDepartments(shiftId), selectedShiftDepartments.assignAll);
    _assignmentsSub = LiveSubscription('Shift assignments', () => _repo.getShiftAssignments(shiftId), (rows) {
      selectedShiftAssignments.assignAll(rows);
      refreshConflicts();
    });
  }

  /// The selected roster, assembled and ready to validate or render.
  RosterBoard? get board {
    final shift = shiftById(selectedShiftId.value);
    if (shift == null) return null;
    return assembleBoard(
      shift: shift,
      shiftDepartments: selectedShiftDepartments,
      assignments: selectedShiftAssignments,
      conflicts: conflictsByStaff.values.expand((list) => list).toList(),
    );
  }

  /// Turns the flat roster rows into the nested shape every screen renders.
  ///
  /// Slots come from the assignments actually stored, grouped by duty role,
  /// with the template attached where one exists — so a role added by hand to
  /// this shift still appears, and a template role deleted from this shift
  /// stays gone.
  ///
  /// Pure, and takes its rows as arguments rather than reading the selection,
  /// because the "on duty now" dashboard renders several shifts at once and
  /// only one of them can be the selected shift.
  RosterBoard assembleBoard({
    required DutyShift shift,
    required List<ShiftDepartment> shiftDepartments,
    required List<ShiftAssignment> assignments,
    List<StaffConflict> conflicts = const [],
  }) {
    final boards = <RosterDepartmentBoard>[];
    for (final shiftDepartment in shiftDepartments) {
      final department = departmentById(shiftDepartment.departmentId);
      if (department == null) continue;

      final rows = assignments
          .where((a) => a.shiftDepartmentId == shiftDepartment.id)
          .toList();

      final byRole = <String, List<ShiftAssignment>>{};
      for (final row in rows) {
        byRole.putIfAbsent(row.dutyRoleId, () => []).add(row);
      }

      final template = templateFor(department.id);
      final order = <String, int>{
        for (var i = 0; i < template.length; i++) template[i].dutyRoleId: i,
      };

      final slots = <RosterSlot>[];
      for (final entry in byRole.entries) {
        final role = dutyRoleById(entry.key);
        if (role == null) continue;
        slots.add(RosterSlot(
          role: role,
          template:
              template.firstWhereOrNull((t) => t.dutyRoleId == entry.key),
          assignments: entry.value
            ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
        ));
      }
      // Template order first, then anything added by hand, alphabetically.
      slots.sort((a, b) {
        final ai = order[a.role.id] ?? (order.length + 1);
        final bi = order[b.role.id] ?? (order.length + 1);
        if (ai != bi) return ai.compareTo(bi);
        return a.role.name.compareTo(b.role.name);
      });

      boards.add(RosterDepartmentBoard(
        department: department,
        shiftDepartment: shiftDepartment,
        slots: slots,
      ));
    }

    boards.sort((a, b) => a.shiftDepartment.sortOrder
        .compareTo(b.shiftDepartment.sortOrder));

    return RosterBoard(
      shift: shift,
      shiftType: shiftTypeById(shift.shiftTypeId),
      departments: boards,
      staffById: staffMap,
      externalConflicts: conflicts,
    );
  }

  /// Live rows for one shift, for a screen showing several at once.
  Stream<List<ShiftDepartment>> departmentsOf(String shiftId) =>
      _repo.getShiftDepartments(shiftId);

  Stream<List<ShiftAssignment>> assignmentsOf(String shiftId) =>
      _repo.getShiftAssignments(shiftId);

  List<RosterIssue> get validationIssues => board?.validate() ?? const [];

  // ---------------------------------------------------------------------------
  // Conflict detection
  // ---------------------------------------------------------------------------

  /// Re-checks every assigned staff member on the selected shift against duty
  /// they hold elsewhere. Same-shift clashes are found by [RosterBoard] without
  /// a round trip, so only cross-shift overlaps are queried here.
  Future<void> refreshConflicts() async {
    final shift = shiftById(selectedShiftId.value);
    if (shift == null) return;

    final staffIds = selectedShiftAssignments
        .where((a) => a.isFilled)
        .map((a) => a.staffId!)
        .toSet();

    final found = <String, List<StaffConflict>>{};
    for (final staffId in staffIds) {
      try {
        final conflicts = await _repo.findConflicts(
          staffId: staffId,
          startsAt: shift.startsAt,
          endsAt: shift.endsAt,
          excludeShiftId: shift.id,
        );
        if (conflicts.isNotEmpty) found[staffId] = conflicts;
      } catch (_) {
        // A failed conflict lookup must not block roster editing; the
        // pre-publish summary reports what is known, and the database's own
        // constraints still refuse the cases that are genuinely invalid.
      }
    }
    conflictsByStaff.assignAll(found);
  }

  /// Checks one candidate before assigning them, for the picker's warning.
  Future<List<StaffConflict>> checkCandidate({
    required String staffId,
    required DutyShift shift,
  }) async {
    final external = await _repo.findConflicts(
      staffId: staffId,
      startsAt: shift.startsAt,
      endsAt: shift.endsAt,
      excludeShiftId: shift.id,
    );

    // Plus anywhere they already sit on the roster being edited.
    final local = <StaffConflict>[];
    for (final assignment in selectedShiftAssignments) {
      if (assignment.staffId != staffId) continue;
      final parent = selectedShiftDepartments
          .firstWhereOrNull((sd) => sd.id == assignment.shiftDepartmentId);
      final department = departmentById(parent?.departmentId);
      final role = dutyRoleById(assignment.dutyRoleId);
      local.add(StaffConflict(
        staffId: staffId,
        staffName: staffById(staffId)?.name,
        shiftId: shift.id,
        startsAt: shift.startsAt,
        endsAt: shift.endsAt,
        departmentId: department?.id,
        departmentName: department?.name ?? 'another department',
        dutyRoleName: role?.name ?? 'a duty role',
        sameShift: true,
      ));
    }
    return [...local, ...external];
  }

  // ---------------------------------------------------------------------------
  // Configuration mutations
  //
  // Departments and duty roles are archived rather than deleted: a roster from
  // last month names them, and the foreign keys from shift_departments and
  // shift_assignments are `on delete restrict` so that history stays readable.
  // Template rows have no such constraint and are deleted outright — a shift
  // copies from a template, it does not reference one.
  // ---------------------------------------------------------------------------

  Future<void> addDepartment(Department department) =>
      _guard(() => _repo.addDepartment(department));

  Future<void> updateDepartment(Department department) =>
      _guard(() => _repo.updateDepartment(department));

  Future<void> archiveDepartment(String id, {String? reason}) =>
      _guard(() => _repo.archiveDepartment(id, reason: reason));

  Future<void> addDutyRole(DutyRole role) =>
      _guard(() => _repo.addDutyRole(role));

  Future<void> updateDutyRole(DutyRole role) =>
      _guard(() => _repo.updateDutyRole(role));

  Future<void> archiveDutyRole(String id, {String? reason}) =>
      _guard(() => _repo.archiveDutyRole(id, reason: reason));

  Future<void> addDepartmentRole(DepartmentRole template) =>
      _guard(() => _repo.addDepartmentRole(template));

  Future<void> updateDepartmentRole(DepartmentRole template) =>
      _guard(() => _repo.updateDepartmentRole(template));

  Future<void> deleteDepartmentRole(String id) =>
      _guard(() => _repo.deleteDepartmentRole(id));

  // ---------------------------------------------------------------------------
  // Roster mutations
  // ---------------------------------------------------------------------------

  /// Creates a draft shift and expands the chosen departments from templates.
  Future<String?> createShift({
    required DateTime date,
    required DateTime startsAt,
    required DateTime endsAt,
    required String shiftTypeId,
    required List<String> departmentIds,
    String? notes,
  }) async {
    return _guard(() async {
      final shiftId = await _repo.createShift(DutyShift(
        id: '',
        shiftDate: date,
        startsAt: startsAt,
        endsAt: endsAt,
        shiftTypeId: shiftTypeId,
        status: ShiftStatus.draft,
        notes: notes,
        createdAt: DateTime.now(),
      ));

      for (var i = 0; i < departmentIds.length; i++) {
        await _repo.addDepartmentFromTemplate(
          shiftId: shiftId,
          departmentId: departmentIds[i],
          templates: departmentRoles,
          sortOrder: i,
        );
      }
      selectShift(shiftId);
      return shiftId;
    });
  }

  /// Puts a department on the selected shift and expands its template.
  /// Distinct from [addDepartment], which creates the department itself.
  Future<void> addDepartmentToShift(String departmentId) async {
    final shiftId = selectedShiftId.value;
    if (shiftId == null) return;
    await _guard(() => _repo.addDepartmentFromTemplate(
          shiftId: shiftId,
          departmentId: departmentId,
          templates: departmentRoles,
          sortOrder: selectedShiftDepartments.length,
        ));
  }

  Future<void> removeDepartment(String shiftDepartmentId) =>
      _guard(() => _repo.removeShiftDepartment(shiftDepartmentId));

  /// Adds another empty slot for a role — the "+ Add Nurse" action.
  Future<void> addSlot({
    required String shiftDepartmentId,
    required String dutyRoleId,
  }) async {
    final existing = selectedShiftAssignments
        .where((a) =>
            a.shiftDepartmentId == shiftDepartmentId &&
            a.dutyRoleId == dutyRoleId)
        .toList();
    final nextOrder = existing.isEmpty
        ? 0
        : existing.map((a) => a.sortOrder).reduce((a, b) => a > b ? a : b) + 1;
    await _guard(() => _repo.addSlot(
          shiftDepartmentId: shiftDepartmentId,
          dutyRoleId: dutyRoleId,
          sortOrder: nextOrder,
        ));
  }

  /// Adds a duty role that is not in the department's template to this shift.
  /// The template is untouched.
  Future<void> addRoleToDepartment({
    required String shiftDepartmentId,
    required String dutyRoleId,
  }) =>
      addSlot(shiftDepartmentId: shiftDepartmentId, dutyRoleId: dutyRoleId);

  Future<void> removeSlot(String assignmentId, {String? reason}) =>
      _guard(() => _repo.deleteShiftAssignment(assignmentId, reason: reason));

  /// Fills or clears one slot.
  ///
  /// [changeReason] is required by the caller's own UI once the roster is
  /// published — it is what the audit trail records. [acceptConflict] marks a
  /// knowingly-accepted overlap so the warning stops re-appearing as if it were
  /// new.
  Future<void> assignStaff({
    required ShiftAssignment assignment,
    required String? staffId,
    String? changeReason,
    bool acceptConflict = false,
    String? overrideReason,
  }) async {
    final profile = staffId == null ? null : staffById(staffId);
    final updated = staffId == null
        ? assignment.copyWith(
            clearStaff: true,
            conflictOverride: false,
          )
        : assignment.copyWith(
            staffId: staffId,
            staffRoleSnapshot: profile?.role,
            conflictOverride: acceptConflict,
            overrideReason: overrideReason,
          );
    await _guard(() =>
        _repo.updateShiftAssignment(updated, changeReason: changeReason));
  }

  Future<void> publish() async {
    final shiftId = selectedShiftId.value;
    if (shiftId == null) return;
    await _guard(() => _repo.setStatus(shiftId, ShiftStatus.published));
  }

  Future<void> cancelShift(String shiftId) =>
      _guard(() => _repo.setStatus(shiftId, ShiftStatus.cancelled));

  Future<void> deleteShift(String shiftId) async {
    await _guard(() => _repo.deleteShift(shiftId));
    if (selectedShiftId.value == shiftId) selectShift(null);
  }

  /// Duplicates a roster onto a new date as an independent draft.
  Future<String?> copyRoster({
    required DutyShift source,
    required DateTime targetDate,
    DateTime? startsAt,
    DateTime? endsAt,
    bool copyStaff = true,
  }) {
    return _guard(() async {
      final id = await _repo.copyRoster(
        source: source,
        targetDate: targetDate,
        startsAt: startsAt,
        endsAt: endsAt,
        copyStaff: copyStaff,
      );
      selectShift(id);
      return id;
    });
  }

  Future<List<ShiftAssignmentHistoryEntry>> assignmentHistory({
    String? shiftId,
    String? assignmentId,
  }) async {
    try {
      return await _repo.getAssignmentHistory(
        shiftId: shiftId ?? selectedShiftId.value,
        assignmentId: assignmentId,
      );
    } catch (e) {
      errorMessage.value = _clean(e);
      return const [];
    }
  }

  // ---------------------------------------------------------------------------
  // Dashboard and staff queries
  // ---------------------------------------------------------------------------

  /// Rosters covering [at] that staff can rely on — never a draft.
  List<DutyShift> shiftsOnDuty(DateTime at) => shifts
      .where((s) =>
          s.status != ShiftStatus.draft &&
          s.status != ShiftStatus.cancelled &&
          s.coversInstant(at))
      .toList();

  /// The next published roster after [at], for the "coming up" panel.
  DutyShift? nextShiftAfter(DateTime at) {
    final upcoming = shifts
        .where((s) =>
            s.status != ShiftStatus.draft &&
            s.status != ShiftStatus.cancelled &&
            s.startsAt.isAfter(at))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    return upcoming.isEmpty ? null : upcoming.first;
  }

  /// Shifts matching the history filters, newest first.
  List<DutyShift> get filteredHistory {
    return shifts.where((s) {
      final from = historyFrom.value;
      final to = historyTo.value;
      if (from != null &&
          s.shiftDate.isBefore(DateTime(from.year, from.month, from.day))) {
        return false;
      }
      if (to != null &&
          s.shiftDate.isAfter(DateTime(to.year, to.month, to.day, 23, 59, 59))) {
        return false;
      }
      if (historyShiftTypeId.value != null &&
          s.shiftTypeId != historyShiftTypeId.value) {
        return false;
      }
      if (historyStatus.value != null && s.status != historyStatus.value) {
        return false;
      }
      return true;
    }).toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
  }

  void clearHistoryFilters() {
    historyFrom.value = null;
    historyTo.value = null;
    historyShiftTypeId.value = null;
    historyStatus.value = null;
  }

  // ---------------------------------------------------------------------------

  /// Runs a mutation, surfacing the failure rather than letting it escape into
  /// an unhandled future. Returns null when the operation failed.
  Future<T?> _guard<T>(Future<T> Function() action) async {
    try {
      isSaving.value = true;
      errorMessage.value = null;
      return await action();
    } catch (e) {
      errorMessage.value = _clean(e);
      return null;
    } finally {
      isSaving.value = false;
    }
  }

  String _clean(Object e) =>
      e.toString().replaceAll('Exception: ', '').replaceAll('Bad state: ', '');
}
