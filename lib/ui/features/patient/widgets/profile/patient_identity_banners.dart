import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/identify_patient_dialogs.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/identity_matches_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/merge_patient_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/unmerge_patient_dialog.dart';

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
    final banners = <Widget>[
      if (patient.isMerged)
        _IdentityBanner(
          key: const Key('patient-merged-banner'),
          hue: colors.dangerStrong,
          icon: LucideIcons.gitMerge,
          message: _mergedMessage(),
          detail: patient.mergeNotes,
          action: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              if (patient.mergedIntoId != null)
                OutlinedButton.icon(
                  key: const Key('patient-merged-open-survivor'),
                  onPressed: () =>
                      context.go(AppLinks.patient(patient.mergedIntoId)),
                  icon: const Icon(LucideIcons.arrowRight, size: AppDimensions.iconSm),
                  label: const Text('Open Surviving Record'),
                ),
              // Undoing a merge is the administrator's (unmerge_patients).
              if (Get.isRegistered<AuthController>() &&
                  Get.find<AuthController>().user.value?.role == AppRoles.admin)
                OutlinedButton.icon(
                  key: const Key('patient-merged-undo'),
                  onPressed: () => showUnmergePatientDialog(context, patient),
                  icon: const Icon(LucideIcons.undo2, size: AppDimensions.iconSm),
                  label: const Text('Undo merge'),
                ),
            ],
          ),
        )
      else if (patient.isUnidentified)
        _UnidentifiedBanner(patient: patient),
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
    final survivor = _patient(patient.mergedIntoId);
    final into = survivor == null ? 'another record' : '${survivor.name} (${survivor.mrnLabel})';
    return 'This record (${patient.mrnLabel}) was merged into $into$when. '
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

  static Patient? _patient(String? id) {
    if (id == null || !Get.isRegistered<PatientController>()) return null;
    return Get.find<PatientController>().patients.firstWhereOrNull((p) => p.id == id);
  }

  static String? _patientName(String? id) => _patient(id)?.name;
}

bool _can(String permission) =>
    Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

/// An unknown patient: where identification stands, and what the person
/// looking may do about it - enter who the patient is, check an identity
/// someone else entered, withdraw their own, or merge into an existing
/// record.
class _UnidentifiedBanner extends StatefulWidget {
  final Patient patient;

  const _UnidentifiedBanner({required this.patient});

  @override
  State<_UnidentifiedBanner> createState() => _UnidentifiedBannerState();
}

class _UnidentifiedBannerState extends State<_UnidentifiedBanner> {
  Future<PatientIdentityProposal?>? _pending;

  bool get _awaitingCheck => widget.patient.identityStatus == PatientIdentityStatus.verificationPending;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_UnidentifiedBanner old) {
    super.didUpdateWidget(old);
    // Every change to the identity changes the patient row, which the live
    // directory brings here; that is the moment to read the proposal again.
    if (old.patient.id != widget.patient.id ||
        old.patient.identityStatus != widget.patient.identityStatus ||
        old.patient.updatedAt != widget.patient.updatedAt) {
      _load();
    }
  }

  void _load() {
    _pending = _awaitingCheck && Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().pendingIdentityProposal(widget.patient.id)
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final patient = widget.patient;
    final label = patient.unidentifiedLabel?.trim() ?? '';
    final canMerge = _can(AppPermissions.mergePatient);
    final reconcile = OutlinedButton.icon(
      key: const Key('patient-unidentified-reconcile'),
      onPressed: () => showMergePatientDialog(context, patient),
      icon: const Icon(LucideIcons.gitMerge, size: AppDimensions.iconSm),
      label: const Text('Merge into existing record'),
    );

    if (_awaitingCheck) {
      return FutureBuilder<PatientIdentityProposal?>(
        future: _pending,
        builder: (context, snap) {
          final proposal = snap.data;
          final me = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.uid : null;
          final isProposer = proposal != null && proposal.proposedBy == me;
          final canConfirm = proposal != null && canMerge && !isProposer;
          return _IdentityBanner(
            key: const Key('patient-identity-pending-banner'),
            hue: colors.warningStrong,
            icon: LucideIcons.shieldQuestion,
            message: proposal == null
                ? '${patient.name}: an identity awaits a second check.'
                : '${patient.name}: identity awaiting a second check - ${proposal.name}, '
                    'entered by ${proposal.proposedByName}. Still unidentified until confirmed.',
            action: proposal == null || !(canConfirm || isProposer)
                ? null
                : OutlinedButton.icon(
                    key: const Key('patient-identity-review'),
                    onPressed: () => showReviewIdentityDialog(
                      context,
                      patient,
                      proposal,
                      canConfirm: canConfirm,
                      isProposer: isProposer,
                    ),
                    icon: const Icon(LucideIcons.shieldCheck, size: AppDimensions.iconSm),
                    label: Text(isProposer ? 'View or withdraw' : 'Check identity'),
                  ),
          );
        },
      );
    }

    final disputed = patient.identityStatus == PatientIdentityStatus.disputed;
    final suspected = patient.identityStatus == PatientIdentityStatus.suspected;
    final actions = <Widget>[
      if (suspected)
        FilledButton.icon(
          key: const Key('patient-review-matches'),
          onPressed: () => showIdentityMatchesDialog(context, patient),
          icon: const Icon(LucideIcons.users, size: AppDimensions.iconSm),
          label: const Text('Review possible matches'),
        ),
      if (_can(AppPermissions.editEncounter))
        OutlinedButton.icon(
          key: const Key('patient-identify'),
          onPressed: () => showIdentifyPatientDialog(context, patient),
          icon: const Icon(LucideIcons.userCheck, size: AppDimensions.iconSm),
          label: const Text('Identify'),
        ),
      if (canMerge) reconcile,
    ];
    return _IdentityBanner(
      key: const Key('patient-unidentified-banner'),
      hue: disputed ? colors.dangerStrong : colors.warningStrong,
      icon: LucideIcons.userX,
      message: suspected
          ? 'Possible match: another record may be this same person. '
              'Review it before the two charts grow apart.'
          : '${disputed ? 'Identity disputed' : 'Unidentified patient'}'
              '${label.isEmpty ? '' : ': $label'}. '
              'Name and age are not confirmed; check the band before acting.',
      action: actions.isEmpty
          ? null
          : Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: actions),
    );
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
