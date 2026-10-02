import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/roster_board.dart';
import '../../../../data/models/roster_models.dart';
import '../../../../data/models/user_profile.dart';
import '../controllers/roster_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

const _accent = Color(0xFF0D9488);
const _warning = Color(0xFFF59E0B);
const _danger = Color(0xFFEF4444);
const _ok = Color(0xFF10B981);

Color _surface(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? const Color(0xFF1E293B)
    : Colors.white;

Color _border(BuildContext c) => Theme.of(c).brightness == Brightness.dark
    ? const Color(0xFF334155)
    : Colors.grey.shade300;

// ============================================================================
// Create shift
// ============================================================================

/// The fast path from nothing to a roster: pick a date, a shift type, tick the
/// departments, and the templates fill in the rest.
///
/// Selecting a shift type fills the window from its defaults but leaves both
/// times editable — a hospital that runs 08:00-16:00 most days still has the
/// day someone covers until 18:00, and that should not require a "Custom".
class CreateShiftDialog extends StatefulWidget {
  final RosterController controller;
  final DateTime? initialDate;

  const CreateShiftDialog({
    super.key,
    required this.controller,
    this.initialDate,
  });

  @override
  State<CreateShiftDialog> createState() => _CreateShiftDialogState();
}

class _CreateShiftDialogState extends State<CreateShiftDialog> {
  late DateTime _date;
  TimeOfDay _start = const TimeOfDay(hour: 8, minute: 0);
  TimeOfDay _end = const TimeOfDay(hour: 16, minute: 0);
  String? _shiftTypeId;
  final Set<String> _departmentIds = {};
  final _notesCtrl = TextEditingController();
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _date = widget.initialDate ?? DateTime.now();
    final types = widget.controller.shiftTypes;
    if (types.isNotEmpty) _applyType(types.first);
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  void _applyType(ShiftType type) {
    _shiftTypeId = type.id;
    final start = type.startTimeOfDay;
    final end = type.endTimeOfDay;
    if (start != null) _start = TimeOfDay(hour: start.hour, minute: start.minute);
    if (end != null) _end = TimeOfDay(hour: end.hour, minute: end.minute);
  }

  /// Resolves the picked times into absolute instants.
  ///
  /// An end at or before the start means the shift runs past midnight — a night
  /// shift of 22:00-06:00 ends on the following day, not eight hours before it
  /// began.
  ({DateTime startsAt, DateTime endsAt}) _window() {
    final startsAt = DateTime(
        _date.year, _date.month, _date.day, _start.hour, _start.minute);
    var endsAt =
        DateTime(_date.year, _date.month, _date.day, _end.hour, _end.minute);
    if (!endsAt.isAfter(startsAt)) {
      endsAt = endsAt.add(const Duration(days: 1));
    }
    return (startsAt: startsAt, endsAt: endsAt);
  }

  Future<void> _submit() async {
    if (_shiftTypeId == null || _departmentIds.isEmpty) return;
    setState(() => _submitting = true);
    final window = _window();
    final id = await widget.controller.createShift(
      date: _date,
      startsAt: window.startsAt,
      endsAt: window.endsAt,
      shiftTypeId: _shiftTypeId!,
      departmentIds: _departmentIds.toList(),
      notes: _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (id != null) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final window = _window();
    final crossesMidnight = window.endsAt.day != window.startsAt.day;

    return AlertDialog(
      backgroundColor: _surface(context),
      title: const Row(children: [
        Icon(LucideIcons.calendarPlus, size: 20, color: _accent),
        SizedBox(width: 10),
        Text('Create Shift'),
      ]),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(children: [
                Expanded(
                  child: _Field(
                    label: 'Date',
                    child: InkWell(
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime.now()
                              .subtract(const Duration(days: 365)),
                          lastDate:
                              DateTime.now().add(const Duration(days: 365)),
                        );
                        if (picked != null) setState(() => _date = picked);
                      },
                      child: _Boxed(
                        child: Text(DateFormat('EEE, d MMM yyyy').format(_date)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Field(
                    label: 'Shift type',
                    child: Obx(() => DropdownButtonFormField<String>(
                          initialValue: _shiftTypeId,
                          isExpanded: true,
                          decoration: _inputDecoration(context),
                          items: controller.shiftTypes
                              .where((t) => t.isActive)
                              .map((t) => DropdownMenuItem(
                                    value: t.id,
                                    child: Text(t.name),
                                  ))
                              .toList(),
                          onChanged: (value) {
                            final type = controller.shiftTypeById(value);
                            if (type != null) setState(() => _applyType(type));
                          },
                        )),
                  ),
                ),
              ]),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(
                  child: _Field(
                    label: 'Starts',
                    child: _TimeBox(
                      value: _start,
                      onChanged: (t) => setState(() => _start = t),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _Field(
                    label: 'Ends',
                    child: _TimeBox(
                      value: _end,
                      onChanged: (t) => setState(() => _end = t),
                    ),
                  ),
                ),
              ]),
              if (crossesMidnight)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(children: [
                    const Icon(LucideIcons.moon, size: 14, color: _warning),
                    const SizedBox(width: 6),
                    Text(
                      'Runs overnight — ends '
                      '${DateFormat('EEE d MMM, HH:mm').format(window.endsAt)}',
                      style: const TextStyle(fontSize: 12, color: _warning),
                    ),
                  ]),
                ),
              const SizedBox(height: 16),
              const Text('Departments',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Obx(() {
                final available =
                    controller.departments.where((d) => d.isActive).toList();
                if (available.isEmpty) {
                  return const Text(
                    'No departments configured yet.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  );
                }
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: available.map((d) {
                    final selected = _departmentIds.contains(d.id);
                    final roleCount = controller.templateFor(d.id).length;
                    return FilterChip(
                      selected: selected,
                      showCheckmark: false,
                      avatar: Icon(
                        selected ? LucideIcons.checkCheck : LucideIcons.plus,
                        size: 14,
                        color: selected ? Colors.white : null,
                      ),
                      label: Text(
                        roleCount > 0 ? '${d.name}  ·  $roleCount roles' : d.name,
                      ),
                      color: AppChip.fill(context, selected: _accent),
                      labelStyle: TextStyle(
                        color: selected ? Colors.white : null,
                        fontSize: 12,
                      ),
                      onSelected: (on) => setState(() {
                        on ? _departmentIds.add(d.id) : _departmentIds.remove(d.id);
                      }),
                    );
                  }).toList(),
                );
              }),
              const SizedBox(height: 16),
              _Field(
                label: 'Notes (optional)',
                child: TextField(
                  controller: _notesCtrl,
                  maxLines: 2,
                  decoration: _inputDecoration(context).copyWith(
                    hintText: 'Handover notes, expected caseload, cover arrangements…',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: (_departmentIds.isEmpty || _submitting) ? null : _submit,
          icon: _submitting
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(LucideIcons.check, size: 16),
          label: Text(_submitting ? 'Creating…' : 'Create Roster'),
          style: FilledButton.styleFrom(backgroundColor: _accent),
        ),
      ],
    );
  }
}

// ============================================================================
// Staff picker
// ============================================================================

/// Searchable staff selector for one slot.
///
/// Shows eligible staff first — those whose role the duty role accepts — but
/// does not hide the rest behind a filter the user cannot see past: a field
/// hospital short of anesthetists needs the option to place someone unusual and
/// have it flagged, not to be told the list is empty. Conflicts are checked for
/// the highlighted candidate before the pick is committed.
class StaffPickerDialog extends StatefulWidget {
  final RosterController controller;
  final DutyShift shift;
  final DutyRole dutyRole;
  final String? currentStaffId;

  const StaffPickerDialog({
    super.key,
    required this.controller,
    required this.shift,
    required this.dutyRole,
    this.currentStaffId,
  });

  @override
  State<StaffPickerDialog> createState() => _StaffPickerDialogState();
}

/// What the picker hands back: who was chosen, and whether an already-flagged
/// overlap was knowingly accepted.
class StaffPickResult {
  final String? staffId;
  final bool acceptedConflict;
  final String? overrideReason;

  const StaffPickResult({
    this.staffId,
    this.acceptedConflict = false,
    this.overrideReason,
  });
}

class _StaffPickerDialogState extends State<StaffPickerDialog> {
  final _searchCtrl = TextEditingController();
  String _query = '';
  bool _showIneligible = false;
  String? _checkingId;
  final Map<String, List<StaffConflict>> _conflicts = {};

  @override
  void initState() {
    super.initState();
    widget.controller.loadStaff();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<UserProfile> _candidates() {
    final all = widget.controller.staff.where((s) => s.isActive);
    final eligible = all.where((s) => widget.dutyRole.acceptsRole(s.role));
    final pool = _showIneligible ? all : eligible;
    final q = _query.trim().toLowerCase();
    final list = pool.where((s) {
      if (q.isEmpty) return true;
      return s.name.toLowerCase().contains(q) ||
          s.email.toLowerCase().contains(q) ||
          s.role.toLowerCase().contains(q);
    }).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  Future<void> _select(UserProfile staff) async {
    setState(() => _checkingId = staff.uid);
    final conflicts = await widget.controller
        .checkCandidate(staffId: staff.uid, shift: widget.shift);
    if (!mounted) return;
    setState(() {
      _checkingId = null;
      _conflicts[staff.uid] = conflicts;
    });

    if (conflicts.isEmpty) {
      Navigator.of(context).pop(StaffPickResult(staffId: staff.uid));
      return;
    }

    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ConflictDialog(staff: staff, conflicts: conflicts),
    );
    if (reason == null || !mounted) return;
    Navigator.of(context).pop(StaffPickResult(
      staffId: staff.uid,
      acceptedConflict: true,
      overrideReason: reason.isEmpty ? null : reason,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _surface(context),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.dutyRole.name, style: const TextStyle(fontSize: 18)),
          const SizedBox(height: 2),
          Text(
            DateFormat('EEE d MMM · HH:mm').format(widget.shift.startsAt),
            style: const TextStyle(fontSize: 12, color: Colors.grey),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        height: 460,
        child: Column(children: [
          TextField(
            controller: _searchCtrl,
            autofocus: true,
            decoration: _inputDecoration(context).copyWith(
              hintText: 'Search staff by name, role or email…',
              prefixIcon: const Icon(LucideIcons.search, size: 16),
            ),
            onChanged: (v) => setState(() => _query = v),
          ),
          const SizedBox(height: 8),
          Row(children: [
            if (widget.currentStaffId != null)
              TextButton.icon(
                onPressed: () => Navigator.of(context)
                    .pop(const StaffPickResult(staffId: null)),
                icon: const Icon(LucideIcons.userMinus, size: 14),
                label: const Text('Clear slot'),
                style: TextButton.styleFrom(foregroundColor: _danger),
              ),
            const Spacer(),
            Text('Show all staff',
                style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
            Switch(
              value: _showIneligible,
              activeThumbColor: _accent,
              onChanged: (v) => setState(() => _showIneligible = v),
            ),
          ]),
          const Divider(height: 1),
          Expanded(child: Obx(() {
            if (widget.controller.isStaffLoading.value) {
              return const Center(child: CircularProgressIndicator());
            }
            final candidates = _candidates();
            if (candidates.isEmpty) {
              return _EmptyHint(
                icon: LucideIcons.userSearch,
                title: 'No matching staff',
                message: _showIneligible
                    ? 'No one matches that search.'
                    : 'No one holds a role eligible for '
                        '${widget.dutyRole.name}. Turn on "Show all staff" to '
                        'assign someone anyway — it will be flagged.',
              );
            }
            return ListView.builder(
              itemCount: candidates.length,
              itemBuilder: (context, i) {
                final staff = candidates[i];
                final eligible = widget.dutyRole.acceptsRole(staff.role);
                final isCurrent = staff.uid == widget.currentStaffId;
                final known = _conflicts[staff.uid];
                return ListTile(
                  dense: true,
                  leading: CircleAvatar(
                    radius: 16,
                    backgroundColor:
                        eligible ? _accent.withValues(alpha: 0.15) : Colors.grey.shade200,
                    child: Text(
                      staff.name.isEmpty ? '?' : staff.name[0].toUpperCase(),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: eligible ? _accent : Colors.grey.shade600,
                      ),
                    ),
                  ),
                  title: Text(staff.name, style: const TextStyle(fontSize: 14)),
                  subtitle: Text(
                    staff.roleDisplayName ?? staff.role,
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: _checkingId == staff.uid
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : Row(mainAxisSize: MainAxisSize.min, children: [
                          if (known != null && known.isNotEmpty)
                            const Tooltip(
                              message: 'Already on duty in this period',
                              child: Icon(LucideIcons.triangleAlert,
                                  size: 15, color: _warning),
                            ),
                          if (!eligible)
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Tooltip(
                                message: 'Not normally eligible for this role',
                                child: Icon(LucideIcons.circleAlert,
                                    size: 15, color: Colors.grey),
                              ),
                            ),
                          if (isCurrent)
                            const Padding(
                              padding: EdgeInsets.only(left: 6),
                              child: Icon(LucideIcons.check,
                                  size: 16, color: _ok),
                            ),
                        ]),
                  onTap: _checkingId != null ? null : () => _select(staff),
                );
              },
            );
          })),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

/// Shown when a pick would double-book someone. Refusing outright would be
/// wrong — one surgeon genuinely does cover two departments some nights — so
/// this asks for a reason and records it rather than blocking.
class _ConflictDialog extends StatefulWidget {
  final UserProfile staff;
  final List<StaffConflict> conflicts;

  const _ConflictDialog({required this.staff, required this.conflicts});

  @override
  State<_ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<_ConflictDialog> {
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: _surface(context),
      title: const Row(children: [
        Icon(LucideIcons.triangleAlert, size: 20, color: _warning),
        SizedBox(width: 10),
        Expanded(child: Text('Scheduling conflict')),
      ]),
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${widget.staff.name} is already assigned during this period:',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            ...widget.conflicts.map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(LucideIcons.dot, size: 16, color: _warning),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(c.description,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w500)),
                          if (c.startsAt != null && c.endsAt != null)
                            Text(
                              '${DateFormat('EEE d MMM, HH:mm').format(c.startsAt!)}'
                              ' – ${DateFormat('HH:mm').format(c.endsAt!)}'
                              '${c.sameShift ? '  ·  this shift' : ''}',
                              style: const TextStyle(
                                  fontSize: 11, color: Colors.grey),
                            ),
                        ],
                      ),
                    ),
                  ]),
                )),
            const SizedBox(height: 12),
            TextField(
              controller: _reasonCtrl,
              decoration: _inputDecoration(context).copyWith(
                labelText: 'Reason for the overlap',
                hintText: 'e.g. covering both theatres overnight',
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Choose someone else'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(_reasonCtrl.text.trim()),
          style: FilledButton.styleFrom(backgroundColor: _warning),
          child: const Text('Assign anyway'),
        ),
      ],
    );
  }
}

// ============================================================================
// Publish validation summary
// ============================================================================

/// The pre-publish check. Blocking findings disable publishing; warnings are
/// shown with "Publish Anyway", because the person holding the roster is better
/// placed than the software to decide that a gap at 03:00 is unavoidable.
class PublishRosterDialog extends StatelessWidget {
  final RosterBoard board;

  const PublishRosterDialog({super.key, required this.board});

  @override
  Widget build(BuildContext context) {
    final issues = board.validate();
    final blocking = issues.where((i) => i.isBlocking).toList();
    final warnings = issues
        .where((i) => i.severity == RosterIssueSeverity.warning)
        .toList();

    return AlertDialog(
      backgroundColor: _surface(context),
      title: const Row(children: [
        Icon(LucideIcons.clipboardCheck, size: 20, color: _accent),
        SizedBox(width: 10),
        Text('Roster Validation'),
      ]),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ...board.departments.map((dept) {
                final complete = dept.isComplete;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        complete ? LucideIcons.check : LucideIcons.triangleAlert,
                        size: 16,
                        color: complete ? _ok : _warning,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(dept.department.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w600, fontSize: 14)),
                            Text(
                              dept.completionSummary,
                              style: TextStyle(
                                fontSize: 12,
                                color: complete ? _ok : _warning,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text('${dept.filledCount} assigned',
                          style: const TextStyle(
                              fontSize: 11, color: Colors.grey)),
                    ],
                  ),
                );
              }),
              if (blocking.isNotEmpty) ...[
                const Divider(height: 24),
                const Text('Must be fixed first',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: _danger)),
                const SizedBox(height: 6),
                ...blocking.map((i) => _IssueLine(issue: i)),
              ],
              if (warnings.isNotEmpty) ...[
                const Divider(height: 24),
                const Text('Warnings',
                    style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: _warning)),
                const SizedBox(height: 6),
                ...warnings.map((i) => _IssueLine(issue: i)),
              ],
              if (issues.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Row(children: [
                    Icon(LucideIcons.circleCheckBig, size: 16, color: _ok),
                    SizedBox(width: 8),
                    Text('Every department is fully staffed.',
                        style: TextStyle(fontSize: 13, color: _ok)),
                  ]),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Return to Editing'),
        ),
        FilledButton.icon(
          onPressed:
              blocking.isEmpty ? () => Navigator.of(context).pop(true) : null,
          icon: const Icon(LucideIcons.send, size: 16),
          label: Text(warnings.isEmpty ? 'Publish' : 'Publish Anyway'),
          style: FilledButton.styleFrom(
            backgroundColor: warnings.isEmpty ? _accent : _warning,
          ),
        ),
      ],
    );
  }
}

class _IssueLine extends StatelessWidget {
  final RosterIssue issue;

  const _IssueLine({required this.issue});

  @override
  Widget build(BuildContext context) {
    final color = switch (issue.severity) {
      RosterIssueSeverity.blocking => _danger,
      RosterIssueSeverity.warning => _warning,
      RosterIssueSeverity.info => Colors.grey,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(LucideIcons.dot, size: 14, color: color),
        ),
        Expanded(
          child: Text(issue.message, style: const TextStyle(fontSize: 12)),
        ),
      ]),
    );
  }
}

// ============================================================================
// Copy previous roster
// ============================================================================

/// Duplicates an earlier roster onto a new date. The source is only read: the
/// copy is a fresh draft that has to be reviewed and published on its own.
class CopyRosterDialog extends StatefulWidget {
  final RosterController controller;
  final DutyShift source;

  const CopyRosterDialog({
    super.key,
    required this.controller,
    required this.source,
  });

  @override
  State<CopyRosterDialog> createState() => _CopyRosterDialogState();
}

class _CopyRosterDialogState extends State<CopyRosterDialog> {
  late DateTime _target;
  bool _copyStaff = true;
  bool _submitting = false;

  @override
  void initState() {
    super.initState();
    _target = widget.source.shiftDate.add(const Duration(days: 1));
  }

  Future<void> _submit() async {
    setState(() => _submitting = true);
    final id = await widget.controller.copyRoster(
      source: widget.source,
      targetDate: _target,
      copyStaff: _copyStaff,
    );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (id != null) Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.controller.shiftTypeById(widget.source.shiftTypeId);
    return AlertDialog(
      backgroundColor: _surface(context),
      title: const Row(children: [
        Icon(LucideIcons.copy, size: 20, color: _accent),
        SizedBox(width: 10),
        Text('Copy Roster'),
      ]),
      content: SizedBox(
        width: 440,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Copying ${type?.name ?? 'shift'} — '
              '${DateFormat('EEE d MMM yyyy').format(widget.source.shiftDate)}',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 16),
            _Field(
              label: 'New date',
              child: InkWell(
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _target,
                    firstDate:
                        DateTime.now().subtract(const Duration(days: 365)),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) setState(() => _target = picked);
                },
                child: _Boxed(
                  child: Text(DateFormat('EEE, d MMM yyyy').format(_target)),
                ),
              ),
            ),
            const SizedBox(height: 8),
            CheckboxListTile(
              value: _copyStaff,
              activeColor: _accent,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Copy staff assignments',
                  style: TextStyle(fontSize: 13)),
              subtitle: const Text(
                'Uncheck to copy the departments and roles as empty slots.',
                style: TextStyle(fontSize: 11),
              ),
              onChanged: (v) => setState(() => _copyStaff = v ?? true),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Row(children: [
                Icon(LucideIcons.info, size: 14, color: _accent),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'The copy is created as a draft. The original roster is not '
                    'changed.',
                    style: TextStyle(fontSize: 11),
                  ),
                ),
              ]),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _submitting ? null : _submit,
          icon: const Icon(LucideIcons.copyCheck, size: 16),
          label: Text(_submitting ? 'Copying…' : 'Create Copy'),
          style: FilledButton.styleFrom(backgroundColor: _accent),
        ),
      ],
    );
  }
}

// ============================================================================
// Change reason
// ============================================================================

/// Asked for whenever a published roster's staffing changes, so the audit trail
/// records why and not merely what.
Future<String?> askChangeReason(
  BuildContext context, {
  required String title,
  required String description,
}) {
  final ctrl = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: _surface(context),
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(description, style: const TextStyle(fontSize: 13)),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: ctrl,
            autofocus: true,
            decoration: _inputDecoration(context).copyWith(
              labelText: 'Reason',
              hintText: 'e.g. called to another facility',
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(ctrl.text.trim()),
          style: FilledButton.styleFrom(backgroundColor: _accent),
          child: const Text('Save Change'),
        ),
      ],
    ),
  );
}

// ============================================================================
// Small shared pieces
// ============================================================================

InputDecoration _inputDecoration(BuildContext context) => InputDecoration(
      isDense: true,
      contentPadding:
          const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: _border(context)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: _border(context)),
      ),
    );

class _Field extends StatelessWidget {
  final String label;
  final Widget child;

  const _Field({required this.label, required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label,
            style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: Colors.grey.shade600)),
        const SizedBox(height: 6),
        child,
      ],
    );
  }
}

class _Boxed extends StatelessWidget {
  final Widget child;

  const _Boxed({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
      decoration: BoxDecoration(
        border: Border.all(color: _border(context)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
  }
}

class _TimeBox extends StatelessWidget {
  final TimeOfDay value;
  final ValueChanged<TimeOfDay> onChanged;

  const _TimeBox({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final picked =
            await showTimePicker(context: context, initialTime: value);
        if (picked != null) onChanged(picked);
      },
      child: _Boxed(
        child: Row(children: [
          const Icon(LucideIcons.clock, size: 14, color: Colors.grey),
          const SizedBox(width: 8),
          Text(
            '${value.hour.toString().padLeft(2, '0')}:'
            '${value.minute.toString().padLeft(2, '0')}',
          ),
        ]),
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;

  const _EmptyHint({
    required this.icon,
    required this.title,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 32, color: Colors.grey.shade400),
            const SizedBox(height: 10),
            Text(title,
                style: const TextStyle(
                    fontWeight: FontWeight.w600, fontSize: 14)),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
            ),
          ],
        ),
      ),
    );
  }
}
