import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/roster_board.dart';
import '../../../../data/models/roster_models.dart';
import '../../../../data/repositories/auth_repository.dart';
import '../../../../data/repositories/roster_repository.dart';
import '../../../../data/services/database_service.dart';
import '../controllers/roster_controller.dart';
import '../widgets/roster_dialogs.dart';
import '../widgets/shift_editor.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

const _accent = Color(0xFF0D9488);
const _warning = Color(0xFFF59E0B);
const _danger = Color(0xFFEF4444);
const _ok = Color(0xFF10B981);

/// Duty roster home.
///
/// Four tabs for four questions: who is on now, what does the coming roster
/// look like, when am I on, and who was on back then. They share one controller
/// so switching between them costs no reloads.
class RosterView extends StatefulWidget {
  const RosterView({super.key});

  @override
  State<RosterView> createState() => _RosterViewState();
}

class _RosterViewState extends State<RosterView> {
  late final RosterController controller;

  @override
  void initState() {
    super.initState();
    controller = Get.isRegistered<RosterController>()
        ? Get.find<RosterController>()
        : Get.put(
            RosterController(
              RosterRepository(Get.find<DatabaseService>()),
              Get.find<AuthRepository>(),
            ),
            permanent: true,
          );
    controller.loadStaff();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF020617) : const Color(0xFFF8FAFC),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Obx(() {
            final tab = _tab.value;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context, isDark),
                const SizedBox(height: 18),
                Expanded(
                  child: switch (tab) {
                    0 => _OnDutyPanel(controller: controller),
                    1 => _RostersPanel(controller: controller),
                    2 => _MyDutyPanel(controller: controller),
                    _ => _HistoryPanel(controller: controller),
                  },
                ),
              ],
            );
          }),
        ),
      ),
    );
  }

  final RxInt _tab = 0.obs;

  Widget _buildHeader(BuildContext context, bool isDark) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 12,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(LucideIcons.calendarClock, size: 26, color: _accent),
                  const SizedBox(width: 10),
                  Text(
                    'Duty Roster',
                    style: theme.textTheme.headlineMedium
                        ?.copyWith(fontWeight: FontWeight.bold, fontSize: 22),
                  ),
                ]),
                const SizedBox(height: 4),
                Text(
                  'Shift staffing by department and duty role',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
            ),
            if (controller.canManage)
              FilledButton.icon(
                onPressed: () async {
                  final id = await showDialog<String>(
                    context: context,
                    builder: (_) => CreateShiftDialog(controller: controller),
                  );
                  if (id != null) _tab.value = 1;
                },
                icon: const Icon(LucideIcons.calendarPlus, size: 16),
                label: const Text('Create Shift'),
                style: FilledButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        Container(
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.grey.shade100,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
            ),
          ),
          padding: const EdgeInsets.all(4),
          child: Obx(() => Row(mainAxisSize: MainAxisSize.min, children: [
                _tabButton(0, 'On Duty Now', LucideIcons.radio),
                const SizedBox(width: 4),
                _tabButton(1, 'Rosters', LucideIcons.calendarRange),
                const SizedBox(width: 4),
                _tabButton(2, 'My Duty', LucideIcons.userCheck),
                const SizedBox(width: 4),
                _tabButton(3, 'History', LucideIcons.history),
              ])),
        ),
      ],
    );
  }

  Widget _tabButton(int index, String title, IconData icon) {
    final selected = _tab.value == index;
    return InkWell(
      onTap: () => _tab.value = index,
      borderRadius: BorderRadius.circular(8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: selected ? _accent : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 15, color: selected ? Colors.white : Colors.grey),
          const SizedBox(width: 8),
          Text(
            title,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? Colors.white : Colors.grey.shade600,
            ),
          ),
        ]),
      ),
    );
  }
}

// ============================================================================
// On duty now
// ============================================================================

/// Answers "who is on duty right now?" and "who is responsible for this
/// department?" without any filtering, sorting or drilling in.
class _OnDutyPanel extends StatelessWidget {
  final RosterController controller;

  const _OnDutyPanel({required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final now = DateTime.now();
      final live = controller.shiftsOnDuty(now);
      final next = controller.nextShiftAfter(now);

      if (live.isEmpty) {
        return _EmptyState(
          icon: LucideIcons.moonStar,
          title: 'No published roster covers right now',
          message: next == null
              ? 'Create a shift and publish it so staff know who is on duty.'
              : 'Next: ${controller.shiftTypeById(next.shiftTypeId)?.name ?? 'shift'}'
                  ' at ${DateFormat('EEE d MMM, HH:mm').format(next.startsAt)}.',
        );
      }

      return ListView(children: [
        for (final shift in live) ...[
          _LiveShiftCard(controller: controller, shift: shift),
          const SizedBox(height: 20),
        ],
        if (next != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(children: [
              const Icon(LucideIcons.arrowRight, size: 14, color: Colors.grey),
              const SizedBox(width: 8),
              Text(
                'Next: ${controller.shiftTypeById(next.shiftTypeId)?.name ?? 'Shift'}'
                ' — ${DateFormat('EEE d MMM, HH:mm').format(next.startsAt)}',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
            ]),
          ),
      ]);
    });
  }
}

/// One live roster, rendered department by department.
///
/// Subscribes to its own shift rather than reading the controller's selection:
/// several shifts can be on duty at once (a 24-hour theatre cover overlapping a
/// morning ward shift), and only one of them can be the selected one.
class _LiveShiftCard extends StatefulWidget {
  final RosterController controller;
  final DutyShift shift;

  const _LiveShiftCard({required this.controller, required this.shift});

  @override
  State<_LiveShiftCard> createState() => _LiveShiftCardState();
}

class _LiveShiftCardState extends State<_LiveShiftCard> {
  RosterController get controller => widget.controller;
  DutyShift get shift => widget.shift;

  // Made once per shift, not on every rebuild of the board: each rebuild
  // closed and reopened two realtime channels per shift. A failure says so
  // on the banner (LiveFeeds) instead of a spinner that never ends.
  late Stream<List<ShiftDepartment>> _departments;
  late Stream<List<ShiftAssignment>> _assignments;

  void _open() {
    final id = widget.shift.id;
    _departments = LiveFeeds.stream('Shift departments', () => widget.controller.departmentsOf(id));
    _assignments = LiveFeeds.stream('Shift assignments', () => widget.controller.assignmentsOf(id));
  }

  @override
  void initState() {
    super.initState();
    _open();
  }

  @override
  void didUpdateWidget(_LiveShiftCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shift.id != widget.shift.id) _open();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final type = controller.shiftTypeById(shift.shiftTypeId);

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
        ),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: _ok.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(LucideIcons.radio, size: 12, color: _ok),
              SizedBox(width: 5),
              Text('ON DUTY',
                  style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: _ok,
                      letterSpacing: 0.5)),
            ]),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              '${type?.name ?? 'Shift'} · '
              '${DateFormat('HH:mm').format(shift.startsAt)}'
              '–${DateFormat('HH:mm').format(shift.endsAt)}',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
            ),
          ),
          const Spacer(),
          Text(
            DateFormat('EEEE, d MMMM yyyy').format(shift.shiftDate),
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ]),
        if (shift.notes != null && shift.notes!.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(shift.notes!,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
        ],
        const Divider(height: 26),
        StreamBuilder<List<ShiftDepartment>>(
          stream: _departments,
          builder: (context, deptSnapshot) {
            return StreamBuilder<List<ShiftAssignment>>(
              stream: _assignments,
              builder: (context, assignmentSnapshot) {
                if (!deptSnapshot.hasData || !assignmentSnapshot.hasData) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                // Rebuilt on staff arriving too — names resolve from the
                // directory, which loads separately from the roster rows.
                return Obx(() {
                  // Explicit reactive reads. Obx wires itself to whatever is
                  // observed during build, and relying on assembleBoard to
                  // happen to touch these lists would break the moment its
                  // internals changed.
                  controller.staff.length;
                  controller.departments.length;
                  controller.dutyRoles.length;

                  final board = controller.assembleBoard(
                    shift: shift,
                    shiftDepartments: deptSnapshot.data!,
                    assignments: assignmentSnapshot.data!,
                  );
                  if (board.departments.isEmpty) {
                    return Text('No departments on this roster.',
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey.shade600));
                  }
                  return LayoutBuilder(builder: (context, constraints) {
                    final columns = constraints.maxWidth > 1100
                        ? 3
                        : constraints.maxWidth > 700
                            ? 2
                            : 1;
                    final width =
                        (constraints.maxWidth - (18 * (columns - 1))) / columns;
                    return Wrap(
                      spacing: 18,
                      runSpacing: 18,
                      children: board.departments
                          .map((dept) => SizedBox(
                                width: width,
                                child: _DepartmentDutyList(
                                    department: dept, board: board),
                              ))
                          .toList(),
                    );
                  });
                });
              },
            );
          },
        ),
      ]),
    );
  }
}

class _DepartmentDutyList extends StatelessWidget {
  final RosterDepartmentBoard department;
  final RosterBoard board;

  const _DepartmentDutyList({required this.department, required this.board});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(
        department.department.name.toUpperCase(),
        style: const TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.7,
          color: _accent,
        ),
      ),
      const SizedBox(height: 4),
      Container(height: 2, color: _accent.withValues(alpha: 0.25)),
      const SizedBox(height: 10),
      ...department.slots.map((slot) {
        final people = slot.filled
            .map((a) => board.staffById[a.staffId]?.name)
            .whereType<String>()
            .toList();
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              slot.filledCount > 1 ? '${slot.role.name}s' : slot.role.name,
              style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 2),
            if (people.isEmpty)
              Row(children: [
                Icon(
                  slot.isRequired
                      ? LucideIcons.triangleAlert
                      : LucideIcons.minus,
                  size: 13,
                  color: slot.isRequired ? _warning : Colors.grey,
                ),
                const SizedBox(width: 6),
                Text(
                  slot.isRequired ? 'Not assigned' : '—',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight:
                        slot.isRequired ? FontWeight.w600 : FontWeight.normal,
                    color: slot.isRequired ? _warning : Colors.grey,
                  ),
                ),
              ])
            else
              ...people.map((name) => Text(
                    name,
                    style: const TextStyle(
                        fontSize: 13.5, fontWeight: FontWeight.w500),
                  )),
          ]),
        );
      }),
    ]);
  }
}

// ============================================================================
// Rosters (list + editor)
// ============================================================================

class _RostersPanel extends StatelessWidget {
  final RosterController controller;

  const _RostersPanel({required this.controller});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 280,
        child: Obx(() {
          final shifts = controller.shifts;
          if (shifts.isEmpty) {
            return const _EmptyState(
              icon: LucideIcons.calendarX,
              title: 'No shifts yet',
              message: 'Create a shift to start building the roster.',
            );
          }
          return ListView.separated(
            itemCount: shifts.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, i) {
              final shift = shifts[i];
              final selected = controller.selectedShiftId.value == shift.id;
              final type = controller.shiftTypeById(shift.shiftTypeId);
              return InkWell(
                onTap: () => controller.selectShift(shift.id),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: selected
                        ? _accent.withValues(alpha: 0.10)
                        : (isDark ? const Color(0xFF1E293B) : Colors.white),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: selected
                          ? _accent
                          : (isDark
                              ? const Color(0xFF334155)
                              : Colors.grey.shade300),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: Text(
                            DateFormat('EEE d MMM').format(shift.shiftDate),
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.bold),
                          ),
                        ),
                        _MiniStatus(
                            status: shift.effectiveStatus(DateTime.now())),
                      ]),
                      const SizedBox(height: 3),
                      Text(
                        '${type?.name ?? 'Shift'} · '
                        '${DateFormat('HH:mm').format(shift.startsAt)}'
                        '–${DateFormat('HH:mm').format(shift.endsAt)}',
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        }),
      ),
      const SizedBox(width: 20),
      Expanded(child: ShiftEditor(controller: controller)),
    ]);
  }
}

// ============================================================================
// My duty
// ============================================================================

/// A staff member's own assignments, upcoming first.
class _MyDutyPanel extends StatelessWidget {
  final RosterController controller;

  const _MyDutyPanel({required this.controller});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Obx(() {
      final now = DateTime.now();

      // A staff member should not see draft rosters: an unpublished plan is
      // not something to arrange your week around.
      final rows = controller.myAssignments
          .map((a) {
            final shift = controller.shiftById(a.shiftId);
            if (shift == null) return null;
            if (shift.status == ShiftStatus.draft ||
                shift.status == ShiftStatus.cancelled) {
              return null;
            }
            return (assignment: a, shift: shift);
          })
          .whereType<({ShiftAssignment assignment, DutyShift shift})>()
          .toList()
        ..sort((a, b) => a.shift.startsAt.compareTo(b.shift.startsAt));

      final upcoming = rows.where((r) => r.shift.endsAt.isAfter(now)).toList();
      final past = rows.reversed
          .where((r) => !r.shift.endsAt.isAfter(now))
          .take(10)
          .toList();

      if (rows.isEmpty) {
        return const _EmptyState(
          icon: LucideIcons.calendarCheck,
          title: 'No duty assigned',
          message: 'Published shifts you are rostered on will appear here.',
        );
      }

      return ListView(children: [
        if (upcoming.isNotEmpty) ...[
          const _SectionLabel('Upcoming'),
          ...upcoming.map((r) => _DutyCard(
                controller: controller,
                assignment: r.assignment,
                shift: r.shift,
                isDark: isDark,
                now: now,
              )),
        ],
        if (past.isNotEmpty) ...[
          const SizedBox(height: 18),
          const _SectionLabel('Recent'),
          ...past.map((r) => _DutyCard(
                controller: controller,
                assignment: r.assignment,
                shift: r.shift,
                isDark: isDark,
                now: now,
                muted: true,
              )),
        ],
      ]);
    });
  }
}

class _DutyCard extends StatelessWidget {
  final RosterController controller;
  final ShiftAssignment assignment;
  final DutyShift shift;
  final bool isDark;
  final DateTime now;
  final bool muted;

  const _DutyCard({
    required this.controller,
    required this.assignment,
    required this.shift,
    required this.isDark,
    required this.now,
    this.muted = false,
  });

  /// The department is reached through the shift_departments row, which the
  /// controller only streams for the selected shift. Falling back to the duty
  /// role alone keeps the card useful rather than blank.
  String? get _departmentName {
    final parent = controller.selectedShiftDepartments
        .firstWhereOrNull((sd) => sd.id == assignment.shiftDepartmentId);
    return controller.departmentById(parent?.departmentId)?.name;
  }

  @override
  Widget build(BuildContext context) {
    final role = controller.dutyRoleById(assignment.dutyRoleId);
    final live = shift.coversInstant(now);
    final type = controller.shiftTypeById(shift.shiftTypeId);
    final isToday = DateUtils.isSameDay(shift.shiftDate, now);
    final isTomorrow = DateUtils.isSameDay(
        shift.shiftDate, now.add(const Duration(days: 1)));

    return Opacity(
      opacity: muted ? 0.6 : 1,
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: live
                ? _ok
                : (isDark ? const Color(0xFF334155) : Colors.grey.shade300),
            width: live ? 1.5 : 1,
          ),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 110,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isToday
                      ? 'Today'
                      : isTomorrow
                          ? 'Tomorrow'
                          : DateFormat('EEE d MMM').format(shift.shiftDate),
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 2),
                Text(
                  '${DateFormat('HH:mm').format(shift.startsAt)}'
                  '–${DateFormat('HH:mm').format(shift.endsAt)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (live)
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Row(children: [
                      Icon(LucideIcons.radio, size: 11, color: _ok),
                      SizedBox(width: 4),
                      Text('On now',
                          style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.bold,
                              color: _ok)),
                    ]),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_departmentName != null)
                  Text(
                    _departmentName!,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                const SizedBox(height: 2),
                Text('Role: ${role?.name ?? 'Duty role'}',
                    style: const TextStyle(fontSize: 13)),
                if (type != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text('${type.name} shift',
                        style: const TextStyle(
                            fontSize: 11.5, color: Colors.grey)),
                  ),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

// ============================================================================
// History
// ============================================================================

/// Historical rosters. Answers questions of the form "who was the Surgeon on
/// Duty in the Operating Theatre between 1 and 7 September?"
class _HistoryPanel extends StatefulWidget {
  final RosterController controller;

  const _HistoryPanel({required this.controller});

  @override
  State<_HistoryPanel> createState() => _HistoryPanelState();
}

class _HistoryPanelState extends State<_HistoryPanel> {
  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Obx(() => Wrap(spacing: 10, runSpacing: 10, children: [
            _FilterBox(
              label: 'From',
              value: controller.historyFrom.value == null
                  ? 'Any'
                  : DateFormat('d MMM yyyy')
                      .format(controller.historyFrom.value!),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: controller.historyFrom.value ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) {
                  controller.historyFrom.value = picked;
                  // Widen the subscription so older rosters are actually loaded.
                  controller.loadShiftWindow(
                    from: picked,
                    to: controller.historyTo.value,
                  );
                }
              },
            ),
            _FilterBox(
              label: 'To',
              value: controller.historyTo.value == null
                  ? 'Any'
                  : DateFormat('d MMM yyyy')
                      .format(controller.historyTo.value!),
              onTap: () async {
                final picked = await showDatePicker(
                  context: context,
                  initialDate: controller.historyTo.value ?? DateTime.now(),
                  firstDate: DateTime(2020),
                  lastDate: DateTime.now().add(const Duration(days: 365)),
                );
                if (picked != null) {
                  controller.historyTo.value = picked;
                  controller.loadShiftWindow(
                    from: controller.historyFrom.value,
                    to: picked,
                  );
                }
              },
            ),
            _DropdownFilter<String>(
              label: 'Shift type',
              value: controller.historyShiftTypeId.value,
              items: {
                for (final t in controller.shiftTypes) t.id: t.name,
              },
              onChanged: (v) => controller.historyShiftTypeId.value = v,
            ),
            _DropdownFilter<ShiftStatus>(
              label: 'Status',
              value: controller.historyStatus.value,
              items: {
                for (final s in ShiftStatus.values) s: s.displayName,
              },
              onChanged: (v) => controller.historyStatus.value = v,
            ),
            TextButton.icon(
              onPressed: () {
                controller.clearHistoryFilters();
                controller.loadShiftWindow(
                  from: DateTime.now().subtract(const Duration(days: 14)),
                  to: DateTime.now().add(const Duration(days: 30)),
                );
              },
              icon: const Icon(LucideIcons.filterX, size: 14),
              label: const Text('Clear'),
            ),
          ])),
      const SizedBox(height: 14),
      Expanded(child: Obx(() {
        final results = controller.filteredHistory;
        if (results.isEmpty) {
          return const _EmptyState(
            icon: LucideIcons.searchX,
            title: 'No rosters match',
            message: 'Widen the date range or clear the filters.',
          );
        }
        return ListView.separated(
          itemCount: results.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, i) {
            final shift = results[i];
            final type = controller.shiftTypeById(shift.shiftTypeId);
            return InkWell(
              onTap: () => controller.selectShift(shift.id),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: controller.selectedShiftId.value == shift.id
                        ? _accent
                        : (isDark
                            ? const Color(0xFF334155)
                            : Colors.grey.shade300),
                  ),
                ),
                child: Row(children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${DateFormat('EEE d MMM yyyy').format(shift.shiftDate)}'
                          '  ·  ${type?.name ?? 'Shift'}',
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${DateFormat('HH:mm').format(shift.startsAt)}'
                          '–${DateFormat('HH:mm').format(shift.endsAt)}',
                          style: const TextStyle(
                              fontSize: 11.5, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                  _MiniStatus(status: shift.effectiveStatus(DateTime.now())),
                  const SizedBox(width: 8),
                  const Icon(LucideIcons.chevronRight,
                      size: 16, color: Colors.grey),
                ]),
              ),
            );
          },
        );
      })),
      Obx(() {
        final board = controller.board;
        if (board == null) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(top: 14),
          padding: const EdgeInsets.all(16),
          constraints: const BoxConstraints(maxHeight: 320),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
            ),
          ),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  DateFormat('EEEE, d MMMM yyyy').format(board.shift.shiftDate),
                  style: const TextStyle(
                      fontSize: 14, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                ...board.departments.map((d) => Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: _DepartmentDutyList(department: d, board: board),
                    )),
              ],
            ),
          ),
        );
      }),
    ]);
  }
}

// ============================================================================
// Shared bits
// ============================================================================

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          text.toUpperCase(),
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.8,
            color: Colors.grey.shade600,
          ),
        ),
      );
}

class _MiniStatus extends StatelessWidget {
  final ShiftStatus status;

  const _MiniStatus({required this.status});

  @override
  Widget build(BuildContext context) {
    final color = switch (status) {
      ShiftStatus.draft => Colors.grey,
      ShiftStatus.published => _accent,
      ShiftStatus.active => _ok,
      ShiftStatus.completed => Colors.blueGrey,
      ShiftStatus.cancelled => _danger,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        status.displayName,
        style: TextStyle(
            fontSize: 10, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}

class _FilterBox extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;

  const _FilterBox({
    required this.label,
    required this.value,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
          ),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text('$label: ',
              style: const TextStyle(fontSize: 12, color: Colors.grey)),
          Text(value,
              style: const TextStyle(
                  fontSize: 12, fontWeight: FontWeight.w600)),
          const SizedBox(width: 6),
          const Icon(LucideIcons.chevronDown, size: 13, color: Colors.grey),
        ]),
      ),
    );
  }
}

class _DropdownFilter<T> extends StatelessWidget {
  final String label;
  final T? value;
  final Map<T, String> items;
  final ValueChanged<T?> onChanged;

  const _DropdownFilter({
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : Colors.grey.shade300,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          value: value,
          hint: Text(label, style: const TextStyle(fontSize: 12)),
          isDense: true,
          borderRadius: BorderRadius.circular(8),
          style: TextStyle(
              fontSize: 12, color: Theme.of(context).textTheme.bodyMedium?.color),
          items: [
            DropdownMenuItem<T?>(
                value: null, child: Text('All ${label.toLowerCase()}')),
            ...items.entries.map(
              (e) => DropdownMenuItem<T?>(value: e.key, child: Text(e.value)),
            ),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _EmptyState({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 40, color: Colors.grey.shade400),
            const SizedBox(height: 14),
            Text(title,
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }
}
