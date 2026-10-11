import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/blood_compatibility.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import 'blood_group_dialog.dart';

/// The patient's blood group and what stands behind it: every grouping, and
/// every change made to it with a reason.
///
/// The group itself is read-only. The first grouping the laboratory records
/// sets it; after that it changes only through [ChangeBloodGroupDialog], with
/// a reason, to a group a standing grouping found (change_patient_blood_group,
/// 20261230300000).
Future<void> showPatientBloodGroupDialog(BuildContext context, Patient patient) =>
    showAppDialog<void>(
      context: context,
      builder: (_) => PatientBloodGroupDialog(patient: patient),
    );

/// Whether the signed-in user may change a blood group: as the database
/// allows it, the laboratory and the blood bank.
bool mayChangeBloodGroup() {
  if (!Get.isRegistered<AuthController>()) return false;
  final auth = Get.find<AuthController>();
  return auth.can(AppPermissions.enterLabResults) || auth.can(AppPermissions.manageBloodBank);
}

class PatientBloodGroupDialog extends StatefulWidget {
  final Patient patient;

  const PatientBloodGroupDialog({super.key, required this.patient});

  @override
  State<PatientBloodGroupDialog> createState() => _PatientBloodGroupDialogState();
}

class _PatientBloodGroupDialogState extends State<PatientBloodGroupDialog> {
  final _db = Get.find<DatabaseService>();
  late Future<PatientBloodGroupRecord> _record;

  @override
  void initState() {
    super.initState();
    _record = _db.getPatientBloodGroupRecord(widget.patient.id);
  }

  /// The patient as the chart has it now: a change lands there through the
  /// patients feed.
  Patient get _patient => Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == widget.patient.id) ??
          widget.patient
      : widget.patient;

  Future<void> _change(PatientBloodGroupRecord record) async {
    final patient = _patient;
    final change = await showAppDialog<BloodGroupChangeRequest>(
      context: context,
      builder: (_) => ChangeBloodGroupDialog(patient: patient, record: record),
    );
    if (change == null || !mounted) return;
    try {
      await _db.changePatientBloodGroup(
        patientId: patient.id,
        group: change.group,
        reason: change.reason,
      );
      if (!mounted) return;
      AppToast.snackbar(
        'Blood group changed',
        change.group == null ? 'The group was cleared.' : 'Now ${change.group}.',
      );
      setState(() {
        _record = _db.getPatientBloodGroupRecord(patient.id);
      });
    } catch (e) {
      AppToast.snackbar('Blood group not changed', '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<PatientBloodGroupRecord>(
      future: _record,
      builder: (context, snap) {
        final record = snap.data;
        return Obx(() {
          // Read for its rebuild: the group on the chart follows the feed.
          if (Get.isRegistered<PatientController>()) {
            Get.find<PatientController>().patients.length;
          }
          final patient = _patient;
          final group = patient.bloodGroup?.trim() ?? '';
          return AppDialog(
            key: const Key('patient-blood-group-dialog'),
            title: group.isEmpty ? 'No blood group on record' : 'Blood group $group',
            subtitle: patient.name,
            icon: LucideIcons.droplet,
            color: context.colors.dangerStrong,
            maxWidth: AppDimensions.dialogLarge,
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
              if (record != null && mayChangeBloodGroup())
                FilledButton.icon(
                  key: const Key('change-blood-group'),
                  onPressed: () => _change(record),
                  icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconSm),
                  label: const Text('Change with a reason'),
                ),
            ],
            child: record == null
                ? (snap.hasError
                    ? AppErrorState(message: 'The blood group record could not be read: ${snap.error}')
                    : const AppLoadingState())
                : _Body(patient: patient, record: record),
          );
        });
      },
    );
  }
}

class _Body extends StatelessWidget {
  final Patient patient;
  final PatientBloodGroupRecord record;

  const _Body({required this.patient, required this.record});

  String _when(DateTime at) => DateFormat('d MMM yyyy, HH:mm').format(at);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final group = patient.bloodGroup?.trim() ?? '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          group.isEmpty
              ? 'The first grouping the laboratory records sets it.'
              : 'Read-only. Set by the first grouping; a later grouping is '
                  'kept as another sample and never changes it.',
          style: context.text.body,
        ),
        if (patient.bloodGroupDisputed) ...[
          const SizedBox(height: AppSpacing.md),
          AppBadge(
            key: const Key('blood-group-disputed'),
            label: 'Disputed since ${_when(patient.bloodGroupDisputedAt!)}: a later '
                'sample grouped differently. Regroup, then change it with a reason.',
            color: colors.dangerStrong,
            icon: LucideIcons.triangleAlert,
          ),
        ],
        if (group.isNotEmpty && record.standing.isEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          AppBadge(
            key: const Key('blood-group-unbacked'),
            label: 'No grouping behind it: recorded before groupings were kept.',
            color: colors.warningStrong,
            icon: LucideIcons.info,
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        BloodGroupBanner(results: record.standing),
        const SizedBox(height: AppSpacing.lg),
        Text('Groupings', style: context.text.sectionTitle),
        const SizedBox(height: AppSpacing.sm),
        if (record.determinations.isEmpty)
          Text('None recorded.', style: context.text.bodySmall.copyWith(color: colors.textMuted)),
        for (final d in record.determinations)
          Padding(
            key: Key('grouping-${d.id}'),
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${d.groupLabel} · specimen ${d.specimenId}',
                  style: context.text.cardTitle.copyWith(
                    decoration: d.isVoided ? TextDecoration.lineThrough : null,
                    color: d.isVoided ? colors.textMuted : null,
                  ),
                ),
                Text(
                  '${d.determinedBy}, ${_when(d.determinedAt)}'
                  '${d.antibodyScreenPositive ? ' · antibody screen positive' : ''}',
                  style: context.text.bodySmall.copyWith(color: colors.textMuted),
                ),
                if (d.isVoided)
                  Text(
                    'Voided by ${d.voidedByName ?? 'unknown'}, ${_when(d.voidedAt!)}: ${d.voidReason ?? ''}',
                    style: context.text.bodySmall.copyWith(color: colors.dangerStrong),
                  ),
              ],
            ),
          ),
        if (record.changes.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          Text('Changes', style: context.text.sectionTitle),
          const SizedBox(height: AppSpacing.sm),
          for (final c in record.changes)
            Padding(
              key: Key('blood-group-change-${c.id}'),
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${c.fromGroup ?? 'none'} → ${c.toGroup ?? 'cleared'}',
                    style: context.text.cardTitle,
                  ),
                  Text(c.reason, style: context.text.body),
                  Text(
                    '${c.changedByName}, ${_when(c.changedAt)}'
                    '${c.voidedDeterminations > 0 ? ' · ${c.voidedDeterminations} grouping(s) voided' : ''}',
                    style: context.text.bodySmall.copyWith(color: colors.textMuted),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

/// What [ChangeBloodGroupDialog] asks for: the new group (null clears it)
/// and why.
class BloodGroupChangeRequest {
  final String? group;
  final String reason;

  const BloodGroupChangeRequest(this.group, this.reason);
}

/// Changes a patient's blood group, with a reason. The choices are the groups
/// a standing grouping found, and clearing the group when there is one.
class ChangeBloodGroupDialog extends StatefulWidget {
  final Patient patient;
  final PatientBloodGroupRecord record;

  const ChangeBloodGroupDialog({super.key, required this.patient, required this.record});

  @override
  State<ChangeBloodGroupDialog> createState() => _ChangeBloodGroupDialogState();
}

class _ChangeBloodGroupDialogState extends State<ChangeBloodGroupDialog> {
  static const _clear = '';
  final _reason = TextEditingController();
  String? _choice;

  String get _current => widget.patient.bloodGroup?.trim() ?? '';

  /// A disputed group may be "changed" to itself: that settles the dispute.
  List<String> get _groups => [
        for (final g in widget.record.groupsFound)
          if (g != _current || widget.patient.bloodGroupDisputed) g,
      ];

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  bool get _ready => _choice != null && _reason.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final groups = _groups;
    final options = [...groups, if (_current.isNotEmpty) _clear];
    return AppDialog(
      key: const Key('change-blood-group-dialog'),
      title: 'Change blood group',
      subtitle: _current.isEmpty ? widget.patient.name : '${widget.patient.name} · now $_current',
      icon: LucideIcons.droplet,
      color: context.colors.dangerStrong,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Keep it'),
        ),
        FilledButton(
          key: const Key('confirm-change-blood-group'),
          onPressed: _ready
              ? () => Navigator.of(context).pop(BloodGroupChangeRequest(
                    _choice == _clear ? null : _choice,
                    _reason.text.trim(),
                  ))
              : null,
          child: const Text('Change'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            groups.isEmpty
                ? 'No grouping on record found another group. Group a sample '
                    'first: a change must be backed by one.'
                : 'Only a group a grouping on record found can be chosen. The '
                    'groupings that disagree with it are voided with your reason.',
            style: context.text.body,
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final o in options)
                ChoiceChip(
                  key: Key('blood-group-choice-${o.isEmpty ? 'clear' : o}'),
                  label: Text(o == _clear ? 'Clear the group' : o),
                  selected: _choice == o,
                  onSelected: (_) => setState(() => _choice = o),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const Key('blood-group-change-reason'),
            controller: _reason,
            minLines: 2,
            maxLines: 4,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Reason (required)',
              hintText: 'Which sample is wrong, and how that is known',
            ),
          ),
        ],
      ),
    );
  }
}
