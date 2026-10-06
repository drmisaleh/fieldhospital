import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// The hue an outpatient visit's state is shown in.
Color opdVisitStateHue(AppColors colors, OpdVisitState state) => switch (state) {
      OpdVisitState.booked => colors.info,
      OpdVisitState.waiting => colors.warningStrong,
      OpdVisitState.inConsultation => colors.accent,
      OpdVisitState.done => colors.successStrong,
      OpdVisitState.noShow => colors.dangerStrong,
      OpdVisitState.cancelled => colors.textMuted,
    };

IconData opdVisitStateIcon(OpdVisitState state) => switch (state) {
      OpdVisitState.booked => LucideIcons.calendarClock,
      OpdVisitState.waiting => LucideIcons.hourglass,
      OpdVisitState.inConsultation => LucideIcons.stethoscope,
      OpdVisitState.done => LucideIcons.check,
      OpdVisitState.noShow => LucideIcons.userX,
      OpdVisitState.cancelled => LucideIcons.ban,
    };

/// An outpatient visit's state as a pill.
class OpdVisitStateBadge extends StatelessWidget {
  final OpdVisitState state;

  const OpdVisitStateBadge({super.key, required this.state});

  @override
  Widget build(BuildContext context) => AppBadge(
        label: state.label,
        color: opdVisitStateHue(context.colors, state),
        icon: opdVisitStateIcon(state),
      );
}

/// The order a clinic works its list in: who is with a clinician, who has
/// waited longest, who is still to come, then what is finished.
int _queueRank(OpdVisitState s) => switch (s) {
      OpdVisitState.inConsultation => 0,
      OpdVisitState.waiting => 1,
      OpdVisitState.booked => 2,
      OpdVisitState.done => 3,
      OpdVisitState.noShow => 4,
      OpdVisitState.cancelled => 5,
    };

int compareOpdQueue(ClinicalService a, ClinicalService b) {
  final r = _queueRank(a.opdState).compareTo(_queueRank(b.opdState));
  if (r != 0) return r;
  // Finished visits latest first; everything else in arrival or booking order.
  if (a.opdState == OpdVisitState.done) {
    return b.dischargeDateTime!.compareTo(a.dischargeDateTime!);
  }
  return a.timestamp.compareTo(b.timestamp);
}

/// How long ago [since] was, as a clinic reads a wait: "8 min", "1 h 25 min".
String opdWaitLabel(DateTime since, {DateTime? now}) {
  final d = (now ?? DateTime.now()).difference(since);
  if (d.isNegative || d.inMinutes < 1) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min';
  final m = d.inMinutes % 60;
  return m == 0 ? '${d.inHours} h' : '${d.inHours} h $m min';
}

/// The line under a visit that says where it stands in time: when it is
/// booked for, how long the patient has waited, how long they have been in.
String opdVisitTimeLine(ClinicalService visit, {DateTime? now}) {
  final hm = DateFormat('HH:mm');
  switch (visit.opdState) {
    case OpdVisitState.booked:
    case OpdVisitState.noShow:
      return 'Booked for ${hm.format(visit.timestamp)}';
    case OpdVisitState.waiting:
      return 'Arrived ${hm.format(visit.timestamp)} · waiting ${opdWaitLabel(visit.timestamp, now: now)}';
    case OpdVisitState.inConsultation:
      final called = visit.consultStartedAt!;
      return 'Arrived ${hm.format(visit.timestamp)} · in since ${hm.format(called)}';
    case OpdVisitState.done:
      final out = visit.dischargeDateTime!;
      return 'Arrived ${hm.format(visit.timestamp)} · signed off ${hm.format(out)}';
    case OpdVisitState.cancelled:
      final reason = visit.cancelReason;
      return 'Cancelled${reason == null ? '' : ': $reason'}';
  }
}

/// Moves [visit] to [target] (set_opd_visit_state). A cancellation asks why
/// first. Returns whether the visit moved; the server's refusal is shown.
Future<bool> changeOpdVisitState(
  BuildContext context,
  ClinicalService visit,
  OpdVisitState target,
) async {
  String? reason;
  if (target == OpdVisitState.cancelled) {
    reason = await showAppDialog<String>(
      context: context,
      builder: (_) => const _CancelVisitDialog(),
    );
    if (reason == null) return false;
  }
  try {
    await Get.find<PatientController>()
        .patientRepo
        .setOpdVisitState(visit.id, target, reason: reason);
    return true;
  } catch (e) {
    AppToast.error('Visit Not Changed', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

/// Undoes a no-show or a cancellation.
Future<bool> restoreOpdVisit(ClinicalService visit) async {
  try {
    await Get.find<PatientController>().patientRepo.restoreOpdVisit(visit.id);
    return true;
  } catch (e) {
    AppToast.error('Visit Not Restored', '$e'.replaceFirst('Bad state: ', ''));
    return false;
  }
}

/// Why a visit is cancelled. Pops the reason, or null.
class _CancelVisitDialog extends StatefulWidget {
  const _CancelVisitDialog();

  @override
  State<_CancelVisitDialog> createState() => _CancelVisitDialogState();
}

class _CancelVisitDialogState extends State<_CancelVisitDialog> {
  final _reason = TextEditingController();

  static const _common = [
    'Patient cancelled',
    'Left without being seen',
    'Booked in error',
    'Seen elsewhere',
  ];

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = _reason.text.trim();
    return AppDialog(
      title: 'Cancel Visit',
      icon: LucideIcons.ban,
      color: context.colors.dangerStrong,
      maxWidth: AppDimensions.dialogSmall,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Keep Visit'),
        ),
        FilledButton(
          key: const Key('opd-cancel-visit-confirm'),
          style: AppButtonStyles.destructive(context),
          onPressed: text.isEmpty ? null : () => Navigator.of(context).pop(text),
          child: const Text('Cancel Visit'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              for (final c in _common)
                ChoiceChip(
                  label: Text(c),
                  selected: text == c,
                  onSelected: (_) => setState(() => _reason.text = c),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.field),
          TextField(
            key: const Key('opd-cancel-visit-reason'),
            controller: _reason,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Reason'),
          ),
        ],
      ),
    );
  }
}
