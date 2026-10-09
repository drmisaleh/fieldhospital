import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/patient.dart';
import '../../../../design_system/design_system.dart';
import '../../controllers/patient_controller.dart';

/// Undoes the merge that closed [patient], from the ledger the merge wrote:
/// what it moved goes back, and this record reopens. What was recorded on
/// the survivor since stays there. An administrator's, with a reason.
Future<void> showUnmergePatientDialog(BuildContext context, Patient patient) =>
    showDialog<void>(context: context, builder: (_) => UnmergePatientDialog(patient: patient));

class UnmergePatientDialog extends StatefulWidget {
  final Patient patient;

  const UnmergePatientDialog({super.key, required this.patient});

  @override
  State<UnmergePatientDialog> createState() => _UnmergePatientDialogState();
}

class _UnmergePatientDialogState extends State<UnmergePatientDialog> {
  late final Future<PatientMerge?> _merge = Get.find<PatientController>().undoableMerge(widget.patient.id);
  final _reason = TextEditingController();
  bool _understood = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _undo(PatientMerge merge, Patient? survivor) async {
    if (_reason.text.trim().isEmpty) {
      setState(() => _error = 'Say why the merge is undone.');
      return;
    }
    if (!_understood) {
      setState(() => _error = 'Confirm you understand what stays on the surviving record.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await Get.find<PatientController>().unmergePatients(merge, reason: _reason.text.trim());
      if (!mounted) return;
      Navigator.of(context).pop();
      final missed = (r['rows_not_moved'] as num?)?.toInt() ?? 0;
      AppToast.success(
        'Merge undone',
        '${widget.patient.name} is open again with what was moved from it'
            '${missed > 0 ? '; $missed item(s) had been moved on since and stay where they are' : ''}. '
            'Anything recorded on ${survivor?.name ?? 'the surviving record'} since the merge stays there.',
      );
    } catch (e) {
      if (mounted) setState(() => _error = e is StateError ? e.message : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return FutureBuilder<PatientMerge?>(
      future: _merge,
      builder: (context, snap) {
        final merge = snap.data;
        final survivor = merge == null ? null : Get.find<PatientController>().patientsById[merge.targetPatientId];
        return AppDialog(
          key: const Key('unmerge-patient-dialog'),
          title: 'Undo the merge of ${widget.patient.name}',
          subtitle: 'What the merge moved goes back to ${widget.patient.mrnLabel}, and this record reopens.',
          icon: LucideIcons.undo2,
          color: colors.dangerStrong,
          actions: [
            TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(), child: const Text('Cancel')),
            if (merge != null)
              FilledButton(
                key: const Key('unmerge-confirm'),
                onPressed: _busy ? null : () => _undo(merge, survivor),
                child: const Text('Undo merge'),
              ),
          ],
          child: snap.connectionState != ConnectionState.done
              ? const AppLoadingState()
              : merge == null
                  ? Text(
                      'This merge cannot be undone here: it was made before merges kept a record of what they '
                      'moved, or it has been undone already.',
                      key: const Key('unmerge-none'),
                      style: context.text.body,
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AppDetailRow(
                          label: 'Merged into',
                          value: survivor == null ? 'Another record' : '${survivor.name} · ${survivor.mrnLabel}',
                        ),
                        AppDetailRow(label: 'On', value: DateFormat('d MMM yyyy HH:mm').format(merge.mergedAt)),
                        AppDetailRow(label: 'Because', value: merge.reason),
                        const SizedBox(height: AppSpacing.md),
                        TextField(
                          key: const Key('unmerge-reason'),
                          controller: _reason,
                          minLines: 2,
                          maxLines: null,
                          decoration: const InputDecoration(labelText: 'Why the merge is undone *'),
                        ),
                        CheckboxListTile(
                          key: const Key('unmerge-understood'),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          value: _understood,
                          onChanged: (v) => setState(() {
                            _understood = v ?? false;
                            _error = null;
                          }),
                          title: Text(
                            'I understand that anything recorded on ${survivor?.name ?? 'the surviving record'} '
                            'since the merge stays there.',
                          ),
                        ),
                        if (_error != null)
                          Text(_error!, key: const Key('unmerge-error'),
                              style: context.text.body.copyWith(color: colors.danger)),
                      ],
                    ),
        );
      },
    );
  }
}
