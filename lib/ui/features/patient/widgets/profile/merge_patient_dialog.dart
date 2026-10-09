import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/patient.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import 'identify_patient_dialogs.dart';

bool _can(String permission) =>
    Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

/// Records [source] may be merged into: any record still open but itself,
/// and - when [source] is known - only known ones (merge_patients refuses an
/// identified record merged into an unknown one).
List<Patient> mergeCandidates(Iterable<Patient> everyone, Patient source, String query) {
  final q = query.trim();
  if (q.length < 2) return const [];
  return everyone
      .where((p) =>
          p.id != source.id &&
          !p.isMerged &&
          (source.isUnidentified || !p.isUnidentified) &&
          p.matchesSearch(q))
      .take(20)
      .toList();
}

/// Merges [source] into the record of the same person: everything recorded
/// on it moves there, it is closed, and its MRN keeps finding them. For an
/// unknown patient with no record here, Identify is the way instead.
Future<void> showMergePatientDialog(
  BuildContext context,
  Patient source, {
  Patient? into,
  VoidCallback? onMerged,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => MergePatientDialog(source: source, initialTarget: into, onMerged: onMerged),
    );

class MergePatientDialog extends StatefulWidget {
  final Patient source;

  /// The surviving record already chosen, when a possible match was opened.
  final Patient? initialTarget;
  final VoidCallback? onMerged;

  const MergePatientDialog({super.key, required this.source, this.initialTarget, this.onMerged});

  @override
  State<MergePatientDialog> createState() => _MergePatientDialogState();
}

class _MergePatientDialogState extends State<MergePatientDialog> {
  final _reason = TextEditingController();
  String _query = '';
  late Patient? _target = widget.initialTarget;
  bool _samePerson = false;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _merge() async {
    final target = _target;
    if (target == null) {
      setState(() => _error = 'Choose the record to merge into.');
      return;
    }
    if (_reason.text.trim().isEmpty) {
      setState(() => _error = 'Say why these records are the same person.');
      return;
    }
    if (!_samePerson) {
      setState(() => _error = 'Confirm you have checked they are the same person.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await Get.find<PatientController>().mergePatients(
        sourcePatientId: widget.source.id,
        targetPatientId: target.id,
        reason: _reason.text.trim(),
      );
      if (!mounted) return;
      Navigator.of(context).pop();
      AppToast.success(
        'Records merged',
        '${widget.source.name} is now part of ${target.name} (${target.mrnLabel}). '
            '${widget.source.mrnLabel} still finds them.',
      );
      widget.onMerged?.call();
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final source = widget.source;
    final mayMerge = _can(AppPermissions.mergePatient);
    final candidates = Get.isRegistered<PatientController>()
        ? mergeCandidates(Get.find<PatientController>().patients, source, _query)
        : const <Patient>[];
    return AppDialog(
      key: const Key('merge-patient-dialog'),
      title: 'Merge ${source.name} into another record',
      subtitle: 'Everything recorded on ${source.name} (${source.mrnLabel}) moves to the record you '
          'choose, and this record is closed. Its MRN will still find them. This cannot be undone here.',
      icon: LucideIcons.gitMerge,
      color: colors.dangerStrong,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
        if (mayMerge)
          FilledButton(
            key: const Key('merge-patient-confirm'),
            onPressed: _saving ? null : _merge,
            child: const Text('Merge records'),
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!mayMerge)
            Text(
              'Merging records needs the merge_patient permission. Ask someone who holds it.',
              key: const Key('merge-patient-not-allowed'),
              style: context.text.body.copyWith(color: colors.danger),
            ),
          if (source.isUnidentified && _can(AppPermissions.editEncounter))
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('merge-identify-instead'),
                onPressed: () {
                  Navigator.of(context).pop();
                  showIdentifyPatientDialog(context, source);
                },
                icon: const Icon(LucideIcons.userCheck, size: AppDimensions.iconSm),
                label: const Text('No record in this hospital? Identify instead'),
              ),
            ),
          const SizedBox(height: AppSpacing.sm),
          AppSearchField(
            key: const Key('merge-patient-search'),
            hintText: 'Name, national ID or MRN of the surviving record',
            onChanged: (v) => setState(() {
              _query = v;
              _error = null;
            }),
          ),
          const SizedBox(height: AppSpacing.sm),
          if (_query.trim().length >= 2 && candidates.isEmpty)
            Text('No open record matches.', style: context.text.caption),
          for (final p in candidates)
            ListTile(
              key: Key('merge-candidate-${p.id}'),
              contentPadding: EdgeInsets.zero,
              selected: _target?.id == p.id,
              leading: Icon(
                _target?.id == p.id ? LucideIcons.circleCheck : LucideIcons.circle,
                color: _target?.id == p.id ? colors.accent : colors.textSecondary,
              ),
              title: Text(p.name),
              subtitle: Text(
                '${p.mrnLabel} · born ${DateFormat('d MMM yyyy').format(p.dateOfBirth)}'
                '${p.dobIsEstimated ? ' (est.)' : ''} · ${p.gender.displayName}'
                '${p.nationalId.isEmpty ? '' : ' · ID ${p.nationalId}'}'
                '${p.isUnidentified ? ' · unidentified' : ''}',
              ),
              onTap: () => setState(() {
                _target = p;
                _error = null;
              }),
            ),
          if (_target != null) ...[
            const SizedBox(height: AppSpacing.md),
            AppDetailRow(label: 'Closes', value: '${source.name} · ${source.mrnLabel}'),
            AppDetailRow(label: 'Survives', value: '${_target!.name} · ${_target!.mrnLabel}'),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              key: const Key('merge-patient-reason'),
              controller: _reason,
              minLines: 2,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Why these are the same person *',
                hintText: 'e.g. Brother identified him; ID card matches the record',
              ),
            ),
            CheckboxListTile(
              key: const Key('merge-patient-same-person'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              value: _samePerson,
              onChanged: (v) => setState(() {
                _samePerson = v ?? false;
                _error = null;
              }),
              title: const Text('I have checked the name, age and identifiers: this is the same person'),
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, key: const Key('merge-patient-error'), style: context.text.body.copyWith(color: colors.danger)),
          ],
        ],
      ),
    );
  }
}
