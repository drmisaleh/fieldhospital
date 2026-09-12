import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/roster_board.dart';
import '../../../../data/models/roster_models.dart';
import '../controllers/roster_controller.dart';
import 'roster_dialogs.dart';

const _accent = Color(0xFF0D9488);
const _warning = Color(0xFFF59E0B);
const _danger = Color(0xFFEF4444);
const _ok = Color(0xFF10B981);

/// The roster being built or amended.
///
/// Laid out as the hierarchy it represents — department, then role, then the
/// person — rather than as a table of rows, because that is how the people
/// using it think about a shift. An unfilled slot is a visible gap with a
/// button in it, not an absence you have to notice.
class ShiftEditor extends StatelessWidget {
  final RosterController controller;

  const ShiftEditor({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final board = controller.board;
      if (board == null) {
        return const _Empty(
          icon: LucideIcons.calendarRange,
          title: 'No roster selected',
          message: 'Pick a shift from the list, or create one.',
        );
      }

      final isDark = Theme.of(context).brightness == Brightness.dark;
      final editable = board.shift.status.isEditable && controller.canManage;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _Header(controller: controller, board: board, editable: editable),
          const SizedBox(height: 12),
          _IssueBanner(board: board),
          Expanded(
            child: board.departments.isEmpty
                ? const _Empty(
                    icon: LucideIcons.building2,
                    title: 'No departments on this shift',
                    message: 'Add a department to pull in the roles it '
                        'normally staffs.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.only(bottom: 24),
                    itemCount: board.departments.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 14),
                    itemBuilder: (context, i) => _DepartmentBlock(
                      controller: controller,
                      board: board,
                      department: board.departments[i],
                      editable: editable,
                      isDark: isDark,
                    ),
                  ),
          ),
        ],
      );
    });
  }
}

// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  final RosterController controller;
  final RosterBoard board;
  final bool editable;

  const _Header({
    required this.controller,
    required this.board,
    required this.editable,
  });

  Future<void> _addDepartment(BuildContext context) async {
    final available = controller.availableDepartmentsFor(board.shift.id);
    if (available.isEmpty) {
      AppToast.snackbar('All departments added',
          'Every configured department is already on this shift.',
          snackPosition: SnackPosition.BOTTOM);
      return;
    }
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add Department'),
        children: available
            .map((d) => SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(d.id),
                  child: Row(children: [
                    Icon(_iconFor(d.kind), size: 16, color: _accent),
                    const SizedBox(width: 10),
                    Expanded(child: Text(d.name)),
                    Text('${controller.templateFor(d.id).length} roles',
                        style: const TextStyle(
                            fontSize: 11, color: Colors.grey)),
                  ]),
                ))
            .toList(),
      ),
    );
    if (picked != null) await controller.addDepartmentToShift(picked);
  }

  Future<void> _publish(BuildContext context) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => PublishRosterDialog(board: board),
    );
    if (go == true) {
      await controller.publish();
      AppToast.snackbar('Roster published',
          'Staff can now see this shift on their duty list.',
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shift = board.shift;
    final status = shift.effectiveStatus(DateTime.now());
    final type = board.shiftType;

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(
                '${type?.name ?? 'Shift'} · '
                '${DateFormat('EEE d MMM yyyy').format(shift.shiftDate)}',
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 10),
              _StatusChip(status: status),
            ]),
            const SizedBox(height: 3),
            Text(
              '${DateFormat('HH:mm').format(shift.startsAt)}'
              ' – ${DateFormat('HH:mm').format(shift.endsAt)}'
              '  ·  ${board.totalAssigned} assigned'
              '  ·  ${board.distinctStaffCount} staff',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        const SizedBox(width: 8),
        if (editable)
          OutlinedButton.icon(
            onPressed: () => _addDepartment(context),
            icon: const Icon(LucideIcons.plus, size: 15),
            label: const Text('Add Department'),
          ),
        OutlinedButton.icon(
          onPressed: () => showDialog(
            context: context,
            builder: (_) =>
                CopyRosterDialog(controller: controller, source: shift),
          ),
          icon: const Icon(LucideIcons.copy, size: 15),
          label: const Text('Copy'),
        ),
        if (shift.status == ShiftStatus.draft && controller.canPublish)
          FilledButton.icon(
            onPressed: () => _publish(context),
            icon: const Icon(LucideIcons.send, size: 15),
            label: const Text('Publish'),
            style: FilledButton.styleFrom(backgroundColor: _accent),
          ),
        // Matches the RLS policy on shift_assignment_history: the trail names
        // colleagues who were pulled off a shift, so it is not open to everyone
        // who can read the roster.
        if (shift.status != ShiftStatus.draft &&
            (controller.canManage || controller.canViewAudit))
          OutlinedButton.icon(
            onPressed: () => _showHistory(context),
            icon: const Icon(LucideIcons.history, size: 15),
            label: const Text('Change History'),
          ),
      ],
    );
  }

  Future<void> _showHistory(BuildContext context) async {
    final entries =
        await controller.assignmentHistory(shiftId: board.shift.id);
    if (!context.mounted) return;
    await showDialog(
      context: context,
      builder: (_) => _HistoryDialog(controller: controller, entries: entries),
    );
  }
}

// ---------------------------------------------------------------------------

class _DepartmentBlock extends StatelessWidget {
  final RosterController controller;
  final RosterBoard board;
  final RosterDepartmentBoard department;
  final bool editable;
  final bool isDark;

  const _DepartmentBlock({
    required this.controller,
    required this.board,
    required this.department,
    required this.editable,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final complete = department.isComplete;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: complete
              ? (isDark ? const Color(0xFF334155) : Colors.grey.shade300)
              : _warning.withValues(alpha: 0.5),
        ),
      ),
      child: Column(children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: _accent.withValues(alpha: isDark ? 0.12 : 0.06),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(11)),
          ),
          child: Row(children: [
            Icon(_iconFor(department.department.kind), size: 17, color: _accent),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                department.department.name,
                style: const TextStyle(
                    fontWeight: FontWeight.bold, fontSize: 15),
              ),
            ),
            if (!complete)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _warning.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  department.completionSummary,
                  style: const TextStyle(
                      fontSize: 11,
                      color: _warning,
                      fontWeight: FontWeight.w600),
                ),
              )
            else
              const Icon(LucideIcons.circleCheckBig, size: 16, color: _ok),
            if (editable) ...[
              const SizedBox(width: 6),
              IconButton(
                tooltip: 'Remove department from this shift',
                icon: const Icon(LucideIcons.trash2, size: 15),
                color: _danger,
                onPressed: () => _confirmRemove(context),
              ),
            ],
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
          child: Column(
            children: [
              ...department.slots.map((slot) => _RoleRow(
                    controller: controller,
                    board: board,
                    department: department,
                    slot: slot,
                    editable: editable,
                  )),
              if (editable)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _addRole(context),
                    icon: const Icon(LucideIcons.plus, size: 14),
                    label: const Text('Add role to this shift'),
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.grey.shade600,
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }

  Future<void> _confirmRemove(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${department.department.name}?'),
        content: const Text(
          'Every role and assignment for this department on this shift will be '
          'removed. The department itself and its template are not changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: FilledButton.styleFrom(backgroundColor: _danger),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await controller.removeDepartment(department.shiftDepartment.id);
    }
  }

  /// Adds a duty role that this department's template does not include.
  /// The template is untouched — requirement 6.
  Future<void> _addRole(BuildContext context) async {
    final present = department.slots.map((s) => s.role.id).toSet();
    final available = controller.dutyRoles
        .where((r) => r.isActive && !present.contains(r.id))
        .toList();
    if (available.isEmpty) {
      AppToast.snackbar('No further roles',
          'Every configured duty role is already on this department.',
          snackPosition: SnackPosition.BOTTOM);
      return;
    }
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add Role'),
        children: available
            .map((r) => SimpleDialogOption(
                  onPressed: () => Navigator.of(context).pop(r.id),
                  child: Text(r.name),
                ))
            .toList(),
      ),
    );
    if (picked != null) {
      await controller.addRoleToDepartment(
        shiftDepartmentId: department.shiftDepartment.id,
        dutyRoleId: picked,
      );
    }
  }
}

// ---------------------------------------------------------------------------

/// One duty role and everyone filling it.
///
/// A single-holder role renders as one line; a role that allows several shows
/// each person on their own line with an "add" affordance underneath, so the
/// difference between "the Surgeon on Duty" and "the ward nurses" is visible
/// without reading any labels.
class _RoleRow extends StatelessWidget {
  final RosterController controller;
  final RosterBoard board;
  final RosterDepartmentBoard department;
  final RosterSlot slot;
  final bool editable;

  const _RoleRow({
    required this.controller,
    required this.board,
    required this.department,
    required this.slot,
    required this.editable,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 180,
          child: Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Row(children: [
              Flexible(
                child: Text(
                  slot.role.name,
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              if (slot.isRequired)
                const Padding(
                  padding: EdgeInsets.only(left: 3),
                  child: Text('*',
                      style: TextStyle(color: _danger, fontSize: 13)),
                ),
            ]),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...slot.assignments.map((a) => _SlotChip(
                    controller: controller,
                    board: board,
                    slot: slot,
                    assignment: a,
                    editable: editable,
                  )),
              if (editable && slot.allowMultiple)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: TextButton.icon(
                    onPressed: () => controller.addSlot(
                      shiftDepartmentId: department.shiftDepartment.id,
                      dutyRoleId: slot.role.id,
                    ),
                    icon: const Icon(LucideIcons.plus, size: 13),
                    label: Text('Add ${slot.role.name}'),
                    style: TextButton.styleFrom(
                      foregroundColor: _accent,
                      textStyle: const TextStyle(fontSize: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      minimumSize: const Size(0, 30),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ]),
    );
  }
}

class _SlotChip extends StatelessWidget {
  final RosterController controller;
  final RosterBoard board;
  final RosterSlot slot;
  final ShiftAssignment assignment;
  final bool editable;

  const _SlotChip({
    required this.controller,
    required this.board,
    required this.slot,
    required this.assignment,
    required this.editable,
  });

  bool get _hasConflict =>
      assignment.isFilled &&
      !assignment.conflictOverride &&
      board.validate().any((i) =>
          i.code == 'staff_conflict' && i.staffId == assignment.staffId);

  bool get _ineligible =>
      assignment.isFilled &&
      !slot.role.acceptsRole(
          assignment.staffRoleSnapshot ??
              controller.staffById(assignment.staffId)?.role);

  Future<void> _pick(BuildContext context) async {
    final result = await showDialog<StaffPickResult>(
      context: context,
      builder: (_) => StaffPickerDialog(
        controller: controller,
        shift: board.shift,
        dutyRole: slot.role,
        currentStaffId: assignment.staffId,
      ),
    );
    if (result == null || !context.mounted) return;

    // A published roster is something staff are already relying on, so a change
    // to it has to say why. A draft is still being built and does not.
    String? reason;
    if (board.shift.status.isAudited) {
      reason = await askChangeReason(
        context,
        title: 'Record the change',
        description: result.staffId == null
            ? 'This roster is published. Why is the slot being cleared?'
            : 'This roster is published. Why is the assignment changing?',
      );
      if (reason == null) return;
    }

    await controller.assignStaff(
      assignment: assignment,
      staffId: result.staffId,
      changeReason: reason,
      acceptConflict: result.acceptedConflict,
      overrideReason: result.overrideReason,
    );
  }

  @override
  Widget build(BuildContext context) {
    final staff = controller.staffById(assignment.staffId);
    final filled = assignment.isFilled;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final borderColor = !filled
        ? (slot.isRequired ? _warning : Colors.grey.shade400)
        : _hasConflict
            ? _warning
            : (isDark ? const Color(0xFF334155) : Colors.grey.shade300);

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: InkWell(
        onTap: editable ? () => _pick(context) : null,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: borderColor,
              style: filled ? BorderStyle.solid : BorderStyle.none,
            ),
            color: filled
                ? null
                : (slot.isRequired
                    ? _warning.withValues(alpha: 0.07)
                    : Colors.grey.withValues(alpha: 0.06)),
          ),
          child: Row(children: [
            if (filled) ...[
              CircleAvatar(
                radius: 12,
                backgroundColor: _accent.withValues(alpha: 0.15),
                child: Text(
                  (staff?.name ?? '?').characters.first.toUpperCase(),
                  style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: _accent),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      staff?.name ?? 'Staff member',
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w500),
                    ),
                    if (assignment.staffRoleSnapshot != null)
                      Text(
                        controller
                                .staffById(assignment.staffId)
                                ?.roleDisplayName ??
                            assignment.staffRoleSnapshot!,
                        style: const TextStyle(
                            fontSize: 10.5, color: Colors.grey),
                      ),
                  ],
                ),
              ),
              if (assignment.conflictOverride)
                Tooltip(
                  message: assignment.overrideReason ??
                      'Overlapping duty knowingly accepted',
                  child: const Icon(LucideIcons.circleCheck,
                      size: 15, color: Colors.grey),
                ),
              if (_hasConflict)
                const Tooltip(
                  message: 'Also on duty elsewhere in this period',
                  child: Icon(LucideIcons.triangleAlert,
                      size: 15, color: _warning),
                ),
              if (_ineligible)
                const Padding(
                  padding: EdgeInsets.only(left: 6),
                  child: Tooltip(
                    message: 'Not normally eligible for this role',
                    child: Icon(LucideIcons.circleAlert,
                        size: 15, color: Colors.grey),
                  ),
                ),
              if (editable) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Remove this slot',
                  icon: const Icon(LucideIcons.x, size: 14),
                  color: Colors.grey,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _remove(context),
                ),
              ],
            ] else ...[
              Icon(
                slot.isRequired ? LucideIcons.userPlus : LucideIcons.userRoundPlus,
                size: 15,
                color: slot.isRequired ? _warning : Colors.grey,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  editable ? 'Select staff' : 'Unassigned',
                  style: TextStyle(
                    fontSize: 13,
                    color: slot.isRequired ? _warning : Colors.grey,
                    fontWeight:
                        slot.isRequired ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ),
              if (editable && !slot.isRequired)
                IconButton(
                  tooltip: 'Remove this slot',
                  icon: const Icon(LucideIcons.x, size: 14),
                  color: Colors.grey,
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _remove(context),
                ),
            ],
          ]),
        ),
      ),
    );
  }

  Future<void> _remove(BuildContext context) async {
    String? reason;
    if (board.shift.status.isAudited && assignment.isFilled) {
      reason = await askChangeReason(
        context,
        title: 'Remove assignment',
        description:
            'This roster is published. Why is this slot being removed?',
      );
      if (reason == null) return;
    }
    await controller.removeSlot(assignment.id, reason: reason);
  }
}

// ---------------------------------------------------------------------------

/// A standing summary of what is wrong, so problems are visible while editing
/// rather than only at the publish step.
class _IssueBanner extends StatelessWidget {
  final RosterBoard board;

  const _IssueBanner({required this.board});

  @override
  Widget build(BuildContext context) {
    final issues = board
        .validate()
        .where((i) => i.severity != RosterIssueSeverity.info)
        .toList();
    if (issues.isEmpty) return const SizedBox.shrink();

    final blocking = issues.where((i) => i.isBlocking).length;
    final color = blocking > 0 ? _danger : _warning;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(LucideIcons.triangleAlert, size: 16, color: color),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  blocking > 0
                      ? '$blocking issue${blocking == 1 ? '' : 's'} must be '
                          'fixed, ${issues.length - blocking} warning'
                          '${issues.length - blocking == 1 ? '' : 's'}'
                      : '${issues.length} warning'
                          '${issues.length == 1 ? '' : 's'}',
                  style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: color),
                ),
                const SizedBox(height: 3),
                ...issues.take(3).map((i) => Text(
                      i.message,
                      style: const TextStyle(fontSize: 11.5),
                    )),
                if (issues.length > 3)
                  Text('…and ${issues.length - 3} more',
                      style: const TextStyle(
                          fontSize: 11, color: Colors.grey)),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _HistoryDialog extends StatelessWidget {
  final RosterController controller;
  final List<ShiftAssignmentHistoryEntry> entries;

  const _HistoryDialog({required this.controller, required this.entries});

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Row(children: [
        Icon(LucideIcons.history, size: 20, color: _accent),
        SizedBox(width: 10),
        Text('Change History'),
      ]),
      content: SizedBox(
        width: 560,
        height: 420,
        child: entries.isEmpty
            ? const _Empty(
                icon: LucideIcons.fileClock,
                title: 'No changes recorded',
                message: 'Staff changes are recorded once a roster is '
                    'published.',
              )
            : ListView.separated(
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(height: 12),
                itemBuilder: (context, i) {
                  final e = entries[i];
                  final previous = controller.staffById(e.previousStaffId);
                  final next = controller.staffById(e.newStaffId);
                  final role = controller.dutyRoleById(e.dutyRoleId);
                  final department = controller.departmentById(e.departmentId);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Text(
                          '${department?.name ?? 'Department'} · '
                          '${role?.name ?? 'Role'}',
                          style: const TextStyle(
                              fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        const Spacer(),
                        Text(
                          DateFormat('d MMM, HH:mm').format(e.changedAt),
                          style: const TextStyle(
                              fontSize: 11, color: Colors.grey),
                        ),
                      ]),
                      const SizedBox(height: 3),
                      Text(
                        switch (e.action) {
                          'assigned' => '→ ${next?.name ?? 'staff member'}',
                          'cleared' =>
                            '${previous?.name ?? 'staff member'} → unassigned',
                          'removed' =>
                            'Slot removed (${previous?.name ?? 'staff member'})',
                          _ => '${previous?.name ?? 'staff member'} → '
                              '${next?.name ?? 'staff member'}',
                        },
                        style: const TextStyle(fontSize: 13),
                      ),
                      if (e.reason != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            e.reason!,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontStyle: FontStyle.italic,
                                color: Colors.grey.shade600),
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------

class _StatusChip extends StatelessWidget {
  final ShiftStatus status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final (color, icon) = switch (status) {
      ShiftStatus.draft => (Colors.grey, LucideIcons.pencilLine),
      ShiftStatus.published => (_accent, LucideIcons.send),
      ShiftStatus.active => (_ok, LucideIcons.radio),
      ShiftStatus.completed => (Colors.blueGrey, LucideIcons.check),
      ShiftStatus.cancelled => (_danger, LucideIcons.ban),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 12, color: color),
        const SizedBox(width: 5),
        Text(
          status.displayName,
          style: TextStyle(
              fontSize: 11, fontWeight: FontWeight.w600, color: color),
        ),
      ]),
    );
  }
}

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _Empty({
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
            Icon(icon, size: 36, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            Text(title,
                style: const TextStyle(
                    fontSize: 15, fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }
}

IconData _iconFor(DepartmentKind kind) => switch (kind) {
      DepartmentKind.operatingTheater => LucideIcons.scissors,
      DepartmentKind.ward => LucideIcons.bedDouble,
      DepartmentKind.emergency => LucideIcons.siren,
      DepartmentKind.outpatient => LucideIcons.stethoscope,
      DepartmentKind.icu => LucideIcons.activity,
      DepartmentKind.recovery => LucideIcons.heartPulse,
      DepartmentKind.laboratory => LucideIcons.testTube,
      DepartmentKind.radiology => LucideIcons.scan,
      DepartmentKind.pharmacy => LucideIcons.pill,
      DepartmentKind.other => LucideIcons.building2,
    };
