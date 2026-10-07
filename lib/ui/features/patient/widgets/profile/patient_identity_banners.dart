import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/merge_mci_patient_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// What a clinician must know about who this record is before acting on
/// it: that it was merged into another (new care belongs there), that the
/// patient is not yet identified, or whose newborn they are. Nothing when
/// the record is an ordinary, identified one.
class PatientIdentityBanners extends StatelessWidget {
  final Patient patient;

  const PatientIdentityBanners({super.key, required this.patient});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final canMerge = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.mergePatient);
    final label = patient.unidentifiedLabel?.trim() ?? '';
    final banners = <Widget>[
      if (patient.isMerged)
        _IdentityBanner(
          key: const Key('patient-merged-banner'),
          hue: colors.dangerStrong,
          icon: LucideIcons.gitMerge,
          message: _mergedMessage(),
          detail: patient.mergeNotes,
          action: patient.mergedIntoId == null
              ? null
              : OutlinedButton.icon(
                  key: const Key('patient-merged-open-survivor'),
                  onPressed: () =>
                      context.go(AppLinks.patient(patient.mergedIntoId)),
                  icon: const Icon(LucideIcons.arrowRight, size: AppDimensions.iconSm),
                  label: const Text('Open Surviving Record'),
                ),
        )
      else if (patient.isUnidentified)
        _IdentityBanner(
          key: const Key('patient-unidentified-banner'),
          hue: colors.warningStrong,
          icon: LucideIcons.userX,
          message: 'Unidentified patient${label.isEmpty ? '' : ': $label'}. '
              'Name and age are not confirmed; check the tag before acting.',
          action: canMerge
              ? OutlinedButton.icon(
                  key: const Key('patient-unidentified-reconcile'),
                  onPressed: () => showMergeMciPatientDialog(context, patient),
                  icon: const Icon(LucideIcons.gitMerge, size: AppDimensions.iconSm),
                  label: const Text('Reconcile Record'),
                )
              : null,
        ),
      if (patient.motherPatientId != null) _mother(context),
    ];
    if (banners.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final b in banners)
          Padding(padding: const EdgeInsets.only(bottom: AppSpacing.md), child: b),
      ],
    );
  }

  String _mergedMessage() {
    final when = patient.mergedAt == null
        ? ''
        : ' on ${DateFormat('MMM d, yyyy').format(patient.mergedAt!)}';
    final into = _patientName(patient.mergedIntoId);
    return 'This record was merged into ${into ?? 'another record'}$when. '
        'Record new care on the surviving record.';
  }

  Widget _mother(BuildContext context) {
    final name = _patientName(patient.motherPatientId);
    return _IdentityBanner(
      key: const Key('patient-mother-banner'),
      hue: context.colors.info,
      icon: LucideIcons.baby,
      message: 'Newborn of ${name ?? 'a patient in this hospital'}.',
      action: OutlinedButton.icon(
        key: const Key('patient-open-mother'),
        onPressed: () => context.go(AppLinks.patient(patient.motherPatientId)),
        icon: const Icon(LucideIcons.arrowRight, size: AppDimensions.iconSm),
        label: const Text("Open Mother's Chart"),
      ),
    );
  }

  static String? _patientName(String? id) {
    if (id == null || !Get.isRegistered<PatientController>()) return null;
    return Get.find<PatientController>()
        .patients
        .firstWhereOrNull((p) => p.id == id)
        ?.name;
  }
}

class _IdentityBanner extends StatelessWidget {
  final Color hue;
  final IconData icon;
  final String message;
  final String? detail;
  final Widget? action;

  const _IdentityBanner({
    super.key,
    required this.hue,
    required this.icon,
    required this.message,
    this.detail,
    this.action,
  });

  @override
  Widget build(BuildContext context) {
    final note = detail?.trim() ?? '';
    return AppCard(
      padding: AppInsets.cardDense,
      color: AppColors.tint(hue),
      borderColor: AppColors.tintBorder(hue),
      child: Wrap(
        spacing: AppSpacing.md,
        runSpacing: AppSpacing.sm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: AppDimensions.iconMd, color: hue),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(message, style: context.text.body),
                    if (note.isNotEmpty) Text(note, style: context.text.caption),
                  ],
                ),
              ),
            ],
          ),
          ?action,
        ],
      ),
    );
  }
}
