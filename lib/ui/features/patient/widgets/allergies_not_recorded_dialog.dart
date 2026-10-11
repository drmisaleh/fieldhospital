import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../design_system/design_system.dart';

/// What the clinician chose when a drug is ordered for a patient nobody has
/// asked about allergies.
sealed class AllergiesNotRecordedChoice {
  const AllergiesNotRecordedChoice();
}

/// The patient says they have none: NKDA is recorded, then the order goes.
class RecordNkda extends AllergiesNotRecordedChoice {
  const RecordNkda();
}

/// The patient has one: the record opens, and nothing is ordered yet.
class OpenAllergyRecord extends AllergiesNotRecordedChoice {
  const OpenAllergyRecord();
}

/// Nobody can be asked: the order goes, and [reason] is kept on it.
class GiveWithoutAsking extends AllergiesNotRecordedChoice {
  final String reason;
  const GiveWithoutAsking(this.reason);
}

/// Asked before a drug is ordered for a patient whose allergy status was
/// never recorded. The allergy check compares a drug with the allergies on
/// record, so with none recorded it passed silently: STAT morphine went to
/// a patient whose banner said "Allergies not recorded" (ER walkthrough,
/// 2026-10-10). Null when the clinician backs out; nothing is ordered then.
class AllergiesNotRecordedDialog extends StatefulWidget {
  final String patientName;
  final List<String> drugs;

  const AllergiesNotRecordedDialog({
    super.key,
    required this.patientName,
    required this.drugs,
  });

  static Future<AllergiesNotRecordedChoice?> show(
    BuildContext context, {
    required String patientName,
    required List<String> drugs,
  }) =>
      showAppDialog<AllergiesNotRecordedChoice>(
        context: context,
        barrierDismissible: false,
        builder: (_) => AllergiesNotRecordedDialog(patientName: patientName, drugs: drugs),
      );

  /// Why nobody could be asked, most common first.
  static const reasons = [
    'Unconscious or unable to speak',
    'No one with the patient to ask',
    'Life-threatening emergency, no time to ask',
  ];

  @override
  State<AllergiesNotRecordedDialog> createState() => _AllergiesNotRecordedDialogState();
}

class _AllergiesNotRecordedDialogState extends State<AllergiesNotRecordedDialog> {
  String? _reason;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final reason = _reason;
    return AppDialog(
      title: 'Allergies not recorded',
      subtitle: widget.patientName,
      icon: LucideIcons.shieldQuestion,
      color: colors.warning,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          key: const Key('allergy-gate-open-record'),
          onPressed: () => Navigator.of(context).pop(const OpenAllergyRecord()),
          child: const Text('Record an allergy'),
        ),
        OutlinedButton(
          key: const Key('allergy-gate-without'),
          onPressed: reason == null
              ? null
              : () => Navigator.of(context).pop(GiveWithoutAsking(reason)),
          child: const Text('Order without asking'),
        ),
        FilledButton(
          key: const Key('allergy-gate-nkda'),
          onPressed: () => Navigator.of(context).pop(const RecordNkda()),
          child: const Text('No known allergies'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Nobody has asked about allergies yet. Ask the patient, or a '
            'relative, before ordering ${widget.drugs.join(', ')}.',
            style: context.text.body,
          ),
          const SizedBox(height: AppSpacing.lg),
          AppChoiceGroup<String>(
            label: 'If nobody can be asked, say why (kept on the order)',
            options: AllergiesNotRecordedDialog.reasons,
            value: reason,
            labelOf: (r) => r,
            keyPrefix: 'allergy-gate-reason',
            onChanged: (r) => setState(() => _reason = r),
          ),
        ],
      ),
    );
  }
}
