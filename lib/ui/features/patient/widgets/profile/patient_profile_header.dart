import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:fieldhospital/app/routes/app_links.dart';
import 'package:fieldhospital/data/models/app_permissions.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/data/models/mhpss_episode.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/bloodbank/widgets/patient_blood_group_dialog.dart';
import 'package:fieldhospital/ui/features/dashboard/widgets/schedule_visit_dialog.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:fieldhospital/ui/features/patient/widgets/profile/patient_summary_card.dart';
import 'package:fieldhospital/ui/features/patient/widgets/wristband_print.dart';
import 'package:fieldhospital/ui/features/workspace/widgets/patient_scope.dart';
import 'package:fieldhospital/ui/widgets/allergy_banner_chip.dart';
import 'package:fieldhospital/ui/widgets/edit_allergies_dialog.dart';
import 'package:fieldhospital/ui/widgets/edit_anthropometrics_dialog.dart';

/// Who the patient is: name, sex, age, blood group and allergies on one
/// line, a psychosocial risk under it, then the identifying details.
class PatientProfileHeader extends StatelessWidget {
  final Patient patient;

  /// Beside the name: the new-encounter menu.
  final Widget? actions;

  const PatientProfileHeader({super.key, required this.patient, this.actions});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dob = DateFormat('MMM d, yyyy').format(patient.dateOfBirth);
    final blood = patient.bloodGroup?.trim() ?? '';
    return AppCard(
      key: const Key('patient-profile-header'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.md,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AppIconTile(
                    icon: LucideIcons.user,
                    size: AppIconTileSize.page,
                    circle: true,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(patient.name, style: context.text.pageTitle),
                        const SizedBox(height: AppSpacing.xs),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            AppBadge.neutral(context, patient.gender.displayName),
                            Text(
                              patient.dobIsEstimated
                                  ? '~${patient.ageString} (estimated)'
                                  : patient.ageString,
                              style: context.text.label,
                            ),
                            // Read-only: set by the first grouping, changed
                            // only with a reason, from what it opens.
                            Semantics(
                              button: true,
                              child: InkWell(
                                key: const Key('patient-blood-group'),
                                borderRadius: AppRadius.badgeAll,
                                onTap: () => showPatientBloodGroupDialog(context, patient),
                                child: AppBadge(
                                  label: blood.isEmpty
                                      ? 'No blood group'
                                      : patient.bloodGroupDisputed
                                          ? 'Blood group $blood · disputed'
                                          : 'Blood group $blood',
                                  color: blood.isEmpty ? colors.textMuted : colors.dangerStrong,
                                  icon: patient.bloodGroupDisputed
                                      ? LucideIcons.triangleAlert
                                      : LucideIcons.droplet,
                                  outlined: blood.isEmpty,
                                ),
                              ),
                            ),
                            AllergyBannerChip(
                              patient: patient,
                              onTap: () => showEditAllergiesDialog(context, patient),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              ?actions,
            ],
          ),
          // A safety plan nobody sees at three in the morning is not a
          // safety plan: it sits by the allergies because it is the same kind
          // of fact, something to know before acting, whatever the visit.
          _MhpssRiskBanner(patientId: patient.id),
          const SizedBox(height: AppSpacing.lg),
          Divider(height: 1, color: context.colors.divider),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.xl,
            runSpacing: AppSpacing.md,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _Fact(
                icon: LucideIcons.idCard,
                label: 'MRN',
                value: MedicalRecordNumber.value(patient.mrn),
              ),
              _Fact(
                icon: LucideIcons.calendar,
                label: patient.dobIsEstimated ? 'Date of birth (estimated)' : 'Date of birth',
                value: patient.dobIsEstimated ? '~$dob' : dob,
              ),
              _Fact(
                icon: LucideIcons.fingerprint,
                label: 'National ID',
                value: patient.nationalId.isEmpty ? 'Not recorded' : patient.nationalId,
              ),
              _Fact(
                icon: LucideIcons.phone,
                label: 'Phone',
                value: patient.phoneNumbers.isEmpty
                    ? 'None listed'
                    : patient.phoneNumbers.join(', '),
              ),
              _Fact(
                icon: LucideIcons.clock,
                label: 'Registered',
                value: DateFormat('MMM d, yyyy · HH:mm').format(patient.createdAt),
              ),
              // A band carries the record number and its barcode, so there is
              // no band until the database has issued one.
              TextButton.icon(
                key: const Key('print-wristband'),
                onPressed: patient.mrn == null ? null : () => printPatientWristband(patient),
                icon: const Icon(LucideIcons.printer, size: AppDimensions.iconSm),
                label: const Text('Print wristband'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A label over its value, with an icon: one identifying detail.
class _Fact extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _Fact({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: AppDimensions.iconMd, color: context.colors.textMuted),
        const SizedBox(width: AppSpacing.sm),
        Flexible(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.text.label),
              const SizedBox(height: AppSpacing.xxs),
              Text(value, style: context.text.clinicalValue),
            ],
          ),
        ),
      ],
    );
  }
}

class _MhpssRiskBanner extends StatelessWidget {
  final String patientId;

  const _MhpssRiskBanner({required this.patientId});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<PatientController>()) return const SizedBox.shrink();

    return Obx(() {
      final risk = Get.find<PatientController>().visibleRiskFor(patientId);
      if (risk == null) return const SizedBox.shrink();
      final hue = risk == MhpssRiskLevel.imminent
          ? context.colors.dangerStrong
          : context.colors.warningStrong;
      return Padding(
        padding: const EdgeInsets.only(top: AppSpacing.md),
        child: AppCard(
          key: const Key('patient-mhpss-risk'),
          padding: AppInsets.cardDense,
          color: AppColors.tint(hue),
          borderColor: AppColors.tintBorder(hue),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(LucideIcons.triangleAlert, size: AppDimensions.iconMd, color: hue),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  risk == MhpssRiskLevel.imminent
                      ? 'Imminent psychosocial risk. See the MHPSS tab before '
                          'this patient is left alone.'
                      : 'A psychosocial risk is recorded. See the MHPSS tab.',
                  style: context.text.body.copyWith(color: hue, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// "New" on the patient page: a visit, an admission, vitals or
/// measurements, as the signed-in user's permissions allow. Nothing when
/// they allow none.
class PatientNewEncounterMenu extends StatelessWidget {
  final Patient patient;

  const PatientNewEncounterMenu({super.key, required this.patient});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<AuthController>()) return const SizedBox.shrink();
    final auth = Get.find<AuthController>();
    return Obx(() {
      final items = <(String, IconData, VoidCallback)>[
        if (auth.can(AppPermissions.createEncounter)) ...[
          // Through the booking dialog: it asks for the clinic and the
          // attending, which the encounter form never filed.
          (
            'Book OPD Visit',
            LucideIcons.stethoscope,
            () => showScheduleOpdVisitDialog(context, patient: patient),
          ),
          ('ER Visit', LucideIcons.activity, () => _newEncounter(context, ServiceType.er)),
          ('Admission', LucideIcons.hotel, () => _newEncounter(context, ServiceType.admission)),
          (
            'Daycare Admission',
            LucideIcons.scissors,
            () => _newEncounter(context, ServiceType.admission, daycare: true),
          ),
        ],
        if (auth.can(AppPermissions.recordVitals))
          ('Record Vitals', LucideIcons.thermometer, () => _recordVitals(context)),
        if (auth.can(AppPermissions.recordAnthropometrics))
          (
            'Log Measurements',
            LucideIcons.scale,
            () => showEditAnthropometricsDialog(context, patient),
          ),
      ];
      if (items.isEmpty) return const SizedBox.shrink();
      return MenuAnchor(
        menuChildren: [
          for (final (label, icon, action) in items)
            MenuItemButton(
              key: ValueKey('patient-new-$label'),
              leadingIcon: Icon(icon, size: AppDimensions.iconSm),
              onPressed: action,
              child: Text(label),
            ),
        ],
        builder: (context, controller, _) => FilledButton.icon(
          key: const Key('patient-new-menu'),
          onPressed: () => controller.isOpen ? controller.close() : controller.open(),
          icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
          label: const Text('New'),
        ),
      );
    });
  }

  void _newEncounter(BuildContext context, ServiceType type, {bool daycare = false}) {
    context.push(
      AppLinks.newEncounter(patient.id),
      extra: {
        'patientId': patient.id,
        'type': type,
        if (daycare) 'isDaycare': true,
      },
    );
  }

  /// Vitals are recorded on an encounter: the patient's newest open one.
  /// With none open there is nowhere to file them, and the page says so
  /// rather than filing them on an old visit.
  void _recordVitals(BuildContext context) {
    final session = PatientScope.sessionOrFocused(context);
    final enc = PatientSummaryCard.current(
      session.selectedPatientEncounters.where((e) => e.patientId == patient.id),
    ).firstOrNull;
    if (enc == null) {
      AppToast.warning(
        'No open encounter',
        'Vitals are recorded on a visit. Log a visit or admission first.',
      );
      return;
    }
    context.go(
      AppLinks.encounterVitals(enc.id),
      extra: {'patient': patient, 'encounter': enc, 'existingVital': null},
    );
  }
}
