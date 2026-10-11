import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/preset_dose_guard.dart';
import '../../../design_system/design_system.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../controllers/patient_controller.dart';
import '../views/clinical_plan_form_view.dart';

/// Whether [patient] may be given [drug]'s fixed adult dose from a one-tap
/// preset. When not, says why and opens the order form on medication, to be
/// prescribed by weight or otherwise: nothing is placed.
bool presetDoseAllowed(
  BuildContext context, {
  required Patient patient,
  required ClinicalService encounter,
  required String drug,
  Set<PresetCaution> cautions = const {},
}) {
  final refusal = adultPresetRefusal(
    patient: patient,
    now: DateTime.now(),
    weightKg: _latestWeightKg(patient.id),
    pregnant: Get.isRegistered<PatientController>() &&
        Get.find<PatientController>().hasCurrentPregnancy(patient.id),
    cautions: cautions,
  );
  if (refusal == null) return true;
  AppToast.warning(
    'Prescribe $drug on the form',
    'The preset was not placed: $refusal.',
    duration: const Duration(seconds: 5),
  );
  ClinicalPlanFormView.openOrders(
    context,
    encounterId: encounter.id,
    encounter: encounter,
    patient: patient,
    section: ActionCategory.medication,
  );
  return false;
}

/// The latest weight on the chart, when one is open for [patientId].
double? _latestWeightKg(String patientId) {
  try {
    final measured = PatientScope.sessionFor(patientId)
        .selectedPatientAnthropometrics
        .where((m) => m.weight != null)
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return measured.isEmpty ? null : measured.first.weight;
  } catch (_) {
    // No chart open for this patient: no weight to go on, age still checked.
    return null;
  }
}

/// What kind of question a STAT preset's confirmation asks.
enum StatPresetKind {
  /// Place it, or not.
  plain,

  /// An antibiotic whose preset is its first dose only: the course is
  /// prescribed on the form. It used to stop after the one dose.
  firstDose,

  /// Tetanus toxoid, which a tetanus-prone wound in someone whose
  /// immunisation is incomplete or unknown needs immunoglobulin beside.
  tetanus,
}

/// What a STAT preset's confirmation answered; null is Cancel.
enum StatPresetChoice { place, placeThenCourse, placeWithImmunoglobulin }

/// Asks before a STAT preset is placed: [title], [instruction], for
/// [forWhom], and - by [kind] - whether the course follows or the
/// immunoglobulin goes with it.
Future<StatPresetChoice?> confirmStatPreset(
  BuildContext context, {
  required String title,
  required String instruction,
  required String forWhom,
  StatPresetKind kind = StatPresetKind.plain,
  String placeLabel = 'Place STAT Order',
  Color? color,
  String? warning,
}) {
  final filled = color == null ? null : AppButtonStyles.filledIn(color);
  return showDialog<StatPresetChoice>(
    context: context,
    builder: (ctx) {
      void choose(StatPresetChoice c) => Navigator.of(ctx).pop(c);
      final hue = ctx.colors.danger;
      final body = Text(switch (kind) {
          StatPresetKind.plain => 'Issue immediate STAT order for $forWhom:\n\n"$instruction"?',
          StatPresetKind.firstDose => 'Issue immediate STAT order for $forWhom:\n\n"$instruction"\n\n'
              'This is the first dose only. The course - dose, interval and how long - '
              'is prescribed on the order form.',
          StatPresetKind.tetanus => 'Issue immediate STAT order for $forWhom:\n\n"$instruction"\n\n'
              'A tetanus-prone wound - dirty, deep, a burn, devitalised tissue - in someone '
              'whose immunisation is incomplete or not known also needs tetanus '
              'immunoglobulin 250 IU IM, into the other limb.',
        });
      return AlertDialog(
        title: Text(title),
        // As wide as a medium dialog: a long instruction stretched it across
        // the whole screen.
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: AppDimensions.dialogMedium),
          child: warning == null
              ? body
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    body,
                    const SizedBox(height: AppSpacing.md),
                    AppCard(
                      key: const Key('stat-warning'),
                      padding: AppInsets.cardDense,
                      radius: AppRadius.inset,
                      color: AppColors.tint(hue),
                      borderColor: AppColors.tintBorder(hue),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(LucideIcons.triangleAlert, size: AppDimensions.iconSm, color: hue),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(warning, style: ctx.text.bodySmall.copyWith(color: hue)),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ...switch (kind) {
            StatPresetKind.plain => [
                FilledButton(
                  key: const Key('stat-place'),
                  style: filled,
                  onPressed: () => choose(StatPresetChoice.place),
                  child: Text(placeLabel),
                ),
              ],
            StatPresetKind.firstDose => [
                OutlinedButton(
                  key: const Key('stat-place'),
                  onPressed: () => choose(StatPresetChoice.place),
                  child: const Text('First dose only'),
                ),
                FilledButton(
                  key: const Key('stat-place-course'),
                  style: filled,
                  onPressed: () => choose(StatPresetChoice.placeThenCourse),
                  child: const Text('First dose, then the course'),
                ),
              ],
            StatPresetKind.tetanus => [
                OutlinedButton(
                  key: const Key('stat-place'),
                  onPressed: () => choose(StatPresetChoice.place),
                  child: const Text('Toxoid only'),
                ),
                FilledButton(
                  key: const Key('stat-place-tig'),
                  style: filled,
                  onPressed: () => choose(StatPresetChoice.placeWithImmunoglobulin),
                  child: const Text('Toxoid and immunoglobulin'),
                ),
              ],
          },
        ],
      );
    },
  );
}

/// How long ago the injury was, for tranexamic acid; null is Cancel.
enum InjuryTime { within, beyond, unknown }

/// Asks when the injury was before tranexamic acid is ordered: within 3
/// hours it is given; after, it raises the risk of death from bleeding
/// (CRASH-2), and is not.
Future<InjuryTime?> askTimeSinceInjury(BuildContext context) => showDialog<InjuryTime>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tranexamic acid: when was the injury?'),
        content: const Text(
          'Tranexamic acid is given within 3 hours of injury: 1 g over 10 minutes now, '
          'then 1 g over 8 hours. Started later, it raises the risk of death from bleeding.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          OutlinedButton(
            key: const Key('injury-beyond'),
            onPressed: () => Navigator.of(ctx).pop(InjuryTime.beyond),
            child: const Text('Over 3 hours ago'),
          ),
          OutlinedButton(
            key: const Key('injury-unknown'),
            onPressed: () => Navigator.of(ctx).pop(InjuryTime.unknown),
            child: const Text('Not known'),
          ),
          FilledButton(
            key: const Key('injury-within'),
            onPressed: () => Navigator.of(ctx).pop(InjuryTime.within),
            child: const Text('Within 3 hours'),
          ),
        ],
      ),
    );
