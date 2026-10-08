import 'package:flutter/material.dart';
import '../../patient/widgets/encounter/disposition/encounter_discharge_card.dart' show confirmEncounterDischargeRevert;
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../controllers/dashboard_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/widgets/discharge_encounter_dialog.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/patient.dart';
import '../../../../app/routes/app_links.dart';
import 'care_unit_config_panels.dart';
import '../../patient/widgets/maternity/maternity_views.dart';
import '../../mci/widgets/merge_mci_patient_dialog.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../../../design_system/design_system.dart';
import 'er_move_room_dialog.dart';
import '../../../../data/models/clinical_value_interpretation.dart';
import '../../../../data/models/clinical_action_models.dart';
import 'order_signals_chips.dart';
import '../controllers/ward_order_signals_controller.dart';
import '../../../../data/models/er_board.dart';
import '../../../widgets/edit_triage_dialog.dart';

class ErVisitCard extends StatelessWidget {
  final ClinicalService visit;
  final Patient? patient;
  final bool isMobile;

  /// The board's clock, which moves each minute; the card's own when null.
  final DateTime? now;

  const ErVisitCard({
    super.key,
    required this.visit,
    required this.patient,
    required this.isMobile,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final dashCtrl = Get.find<DashboardController>();
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();

    final isVisitActive = visit.isOpen;
    final clock = now ?? DateTime.now();
    final stay = ErBoard.stay(visit, clock);
    final canEdit = authCtrl.can(AppPermissions.editEncounter);

    final isUnidentified = patient?.isUnidentified == true ||
        (visit.casualtyTag != null && visit.casualtyTag!.isNotEmpty);

    final accentColor =
        visit.triageLevel?.color ??
        (isVisitActive
            ? (isUnidentified
                ? const Color(0xFFD97706)
                : const Color(0xFFEF4444))
            : const Color(0xFF10B981));

    // Calculate disposition info for discharged/completed visits
    String disposition = 'Discharged Home';
    Color dispColor = const Color(0xFF10B981);
    IconData dispIcon = LucideIcons.home;

    if (visit.cancelledAt != null) {
      // Closed as opened in error: the patient did not leave by any of the
      // ways below, and was not discharged home.
      disposition = 'Opened in error';
      dispColor = context.colors.textMuted;
      dispIcon = LucideIcons.fileX;
    } else if (!isVisitActive) {
      final followUp = dashCtrl.allEncounters.firstWhereOrNull(
        (e) => e.parentEncounterId == visit.id,
      );
      final dt = visit.disposition;
      if (dt != null) {
        switch (dt) {
          case EncounterDisposition.referToHospital:
            disposition =
                (visit.referredHospitalName != null &&
                    visit.referredHospitalName!.isNotEmpty)
                ? 'Referred to ${visit.referredHospitalName}'
                : dt.displayName;
            dispColor = const Color(0xFFD97706);
            dispIcon = LucideIcons.landmark;
            break;
          case EncounterDisposition.scheduleOpd:
            disposition = dt.displayName;
            dispColor = const Color(0xFF0D9488);
            dispIcon = LucideIcons.clipboardList;
            break;
          case EncounterDisposition.inpatientAdmission:
            if (followUp?.isDaycare == true) {
              disposition = followUp?.isAdmissionScheduled == true
                  ? 'Daycare Admission Scheduled'
                  : 'Daycare Admission';
              dispColor = const Color(0xFF8B5CF6);
              dispIcon = LucideIcons.scissors;
            } else {
              disposition = dt.displayName;
              dispColor = const Color(0xFF3B82F6);
              dispIcon = LucideIcons.hotel;
            }
            break;
          case EncounterDisposition.internalTransfer:
            disposition = 'Internal Transfer (${visit.wardNumber ?? "Inpatient"})';
            dispColor = const Color(0xFF6366F1);
            dispIcon = LucideIcons.arrowRightLeft;
            break;
          case EncounterDisposition.dischargeHome:
            disposition = dt.displayName;
            dispColor = const Color(0xFF10B981);
            dispIcon = LucideIcons.home;
            break;
          case EncounterDisposition.leftAgainstMedicalAdvice:
            disposition = dt.displayName;
            dispColor = const Color(0xFFEA580C);
            dispIcon = LucideIcons.alertOctagon;
            break;
          case EncounterDisposition.deceased:
            disposition = dt.displayName;
            dispColor = const Color(0xFF64748B);
            dispIcon = LucideIcons.heartCrack;
            break;
        }
      } else {
        if (visit.referredHospitalName != null &&
            visit.referredHospitalName!.isNotEmpty) {
          disposition = 'Referred to ${visit.referredHospitalName}';
          dispColor = const Color(0xFFD97706);
          dispIcon = LucideIcons.landmark;
        } else if (followUp?.type == ServiceType.opd) {
          disposition = 'OPD Follow-up Booked';
          dispColor = const Color(0xFF0D9488);
          dispIcon = LucideIcons.clipboardList;
        } else if (followUp?.type == ServiceType.admission) {
          if (followUp?.isDaycare == true) {
            disposition = 'Daycare Admission';
            dispColor = const Color(0xFF8B5CF6);
            dispIcon = LucideIcons.scissors;
          } else {
            disposition = 'Admitted to Hospital';
            dispColor = const Color(0xFF3B82F6);
            dispIcon = LucideIcons.hotel;
          }
        } else {
          disposition = 'Discharged Home';
          dispColor = const Color(0xFF10B981);
          dispIcon = LucideIcons.home;
        }
      }
    }

    return RepaintBoundary(
      key: ValueKey(visit.id),
      child: Container(
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
          border: Border.all(
            color: isVisitActive
                ? const Color(0xFFEF4444).withValues(alpha: 0.35)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isVisitActive ? 1.5 : 1.0,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 6, color: accentColor),
                Expanded(
                  child: InkWell(
                    onTap: () {
                      if (patient != null) {
                        context.go(
                          AppLinks.encounter(visit.id),
                          extra: {'patient': patient, 'encounter': visit},
                        );
                      }
                    },
                    borderRadius: const BorderRadius.horizontal(
                      right: Radius.circular(16),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(isMobile ? 14 : 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isMobile) ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: accentColor.withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: accentColor.withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: Center(
                                    child: isUnidentified
                                        ? const Icon(
                                            LucideIcons.userX,
                                            color: Color(0xFFD97706),
                                            size: 18,
                                          )
                                        : Text(
                                            (patient?.name.isNotEmpty == true)
                                                ? patient!.name[0].toUpperCase()
                                                : 'P',
                                            style: TextStyle(
                                              color: accentColor,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 15,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    patient?.name ?? 'Unknown Patient',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (visit.triageLevel != null) ...[
                                  const SizedBox(width: 6),
                                  _buildTriageBadge(context, visit),
                                ],
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                _buildStatusPill(isVisitActive),
                                if (isUnidentified)
                                  _buildUnidentifiedBadge(visit, patient),
                                if (visit.erRoomId != null)
                                  ErRoomChipById(id: visit.erRoomId!),
                                CareTeamChip(encounter: visit),
                                MaternityStatusChip(patientId: visit.patientId),
                                if (visit.icrcId != null &&
                                    visit.icrcId!.isNotEmpty)
                                  _buildIcrcBadge(theme, visit.icrcId!),
                                if (patient != null)
                                  _buildAllergiesBadge(context, patient!),
                              ],
                            ),
                          ] else ...[
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: accentColor.withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: accentColor.withValues(alpha: 0.3),
                                    ),
                                  ),
                                  child: Center(
                                    child: isUnidentified
                                        ? const Icon(
                                            LucideIcons.userX,
                                            color: Color(0xFFD97706),
                                            size: 20,
                                          )
                                        : Text(
                                            (patient?.name.isNotEmpty == true)
                                                ? patient!.name[0].toUpperCase()
                                                : 'P',
                                            style: TextStyle(
                                              color: accentColor,
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                            ),
                                          ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              patient?.name ??
                                                  'Unknown Patient',
                                              style: theme.textTheme.titleMedium
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 16,
                                                  ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          if (isUnidentified)
                                            _buildUnidentifiedBadge(
                                              visit,
                                              patient,
                                            ),
                                          if (visit.icrcId != null &&
                                              visit.icrcId!.isNotEmpty)
                                            _buildIcrcBadge(
                                              theme,
                                              visit.icrcId!,
                                            ),
                                          if (patient != null)
                                            _buildAllergiesBadge(
                                              context,
                                              patient!,
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  children: [
                                    if (visit.triageLevel != null)
                                      _buildTriageBadge(context, visit),
                                    const SizedBox(height: 4),
                                    _buildStatusPill(isVisitActive),
                                if (visit.erRoomId != null)
                                  ErRoomChipById(id: visit.erRoomId!),
                                CareTeamChip(encounter: visit),
                                MaternityStatusChip(patientId: visit.patientId),
                                  ],
                                ),
                              ],
                            ),
                          ],
                          // Why the patient came, said before anything
                          // else about the visit.
                          if ((visit.chiefComplaint ?? '').trim().isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              visit.chiefComplaint!.trim(),
                              key: Key('er-complaint-${visit.id}'),
                              style: context.text.body.copyWith(fontWeight: FontWeight.w600),
                            ),
                          ],
                          const SizedBox(height: 14),

                          // How long the patient has been in the ER, on
                          // the clock the board moves each minute; the
                          // same bands as the canvas's pill.
                          AppInset(
                            child: Wrap(
                              spacing: AppSpacing.md,
                              runSpacing: AppSpacing.xs,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                AppBadge(
                                  key: Key('er-stay-${visit.id}'),
                                  icon: LucideIcons.clock,
                                  label: '${isVisitActive ? 'In the ER' : 'Stayed'} '
                                      '${ErBoard.formatStay(stay)}',
                                  color: isVisitActive
                                      ? switch (ErBoard.stayBand(stay)) {
                                          ErStayBand.overLimit => context.colors.danger,
                                          ErStayBand.long => context.colors.warning,
                                          ErStayBand.short => context.colors.success,
                                        }
                                      : context.colors.textMuted,
                                ),
                                Text(
                                  'Arrived ${DateFormat(_sameDay(visit.timestamp, clock) ? 'HH:mm' : 'd MMM, HH:mm').format(visit.timestamp)}',
                                  style: context.text.caption,
                                ),
                                Text(
                                  'By ${authCtrl.getUserName(visit.createdBy)}',
                                  style: context.text.caption,
                                ),
                                // Door to doctor: who saw the patient and
                                // how long after arrival, or that nobody
                                // has yet.
                                if (visit.seenAt != null)
                                  Text(
                                    'Seen ${DateFormat('HH:mm').format(visit.seenAt!)}'
                                    '${visit.seenByName == null ? '' : ' by ${visit.seenByName}'}'
                                    ' · ${ErBoard.formatStay(ErBoard.doorToDoctor(visit)!)} after arrival',
                                    key: Key('er-seen-line-${visit.id}'),
                                    style: context.text.caption,
                                  )
                                else if (isVisitActive)
                                  AppBadge(
                                    key: Key('er-not-seen-${visit.id}'),
                                    label: 'Not yet seen',
                                    icon: LucideIcons.stethoscope,
                                    color: context.colors.warning,
                                    outlined: true,
                                  ),
                              ],
                            ),
                          ),
                          if (isVisitActive) ...[
                            const SizedBox(height: AppSpacing.sm),
                            _ErCardSignals(visit: visit, now: clock),
                          ],
                          const SizedBox(height: 12),

                          if (isVisitActive) ...[
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                TextButton.icon(
                                  icon: const Icon(LucideIcons.eye, size: 14),
                                  label: const Text(
                                    'View Record',
                                    style: TextStyle(fontSize: 12),
                                  ),
                                  onPressed: () {
                                    if (patient != null) {
                                      context.go(
                                        AppLinks.encounter(visit.id),
                                        extra: {
                                          'patient': patient,
                                          'encounter': visit,
                                        },
                                      );
                                    }
                                  },
                                ),
                                // Each action for whoever the database lets
                                // take it: ending the visit is not editing
                                // it, so a nurse who may end one sees End
                                // Visit without edit rights.
                                Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      if (canEdit)
                                      TextButton.icon(
                                        icon: const Icon(
                                          LucideIcons.pencil,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'Edit Clinical',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        onPressed: () {
                                          if (patient != null) {
                                            context.push(
                                              AppLinks.newEncounter(patient!.id),
                                              extra: {
                                                'patientId': patient!.id,
                                                'type': visit.type,
                                                'existingEncounter': visit,
                                              },
                                            );
                                          }
                                        },
                                      ),
                                      // The clinician who sees the patient
                                      // says so: the door-to-doctor time.
                                      if (visit.seenAt == null &&
                                          authCtrl.can(AppPermissions.createClinicalPlan))
                                        TextButton.icon(
                                          key: Key('er-seen-${visit.id}'),
                                          icon: const Icon(LucideIcons.stethoscope, size: 14),
                                          label: const Text('Seen'),
                                          onPressed: () => patientCtrl
                                              .markErSeen(visit.id)
                                              .catchError((Object _) {}),
                                        ),
                                      if (authCtrl.can(AppPermissions.triagePatient))
                                        TextButton.icon(
                                          key: Key('er-retriage-${visit.id}'),
                                          icon: Icon(
                                            visit.triageLevel?.icon ?? LucideIcons.circleHelp,
                                            size: 14,
                                          ),
                                          label: Text(visit.triageLevel == null ? 'Triage' : 'Re-triage'),
                                          onPressed: () => showEditTriageDialog(context, visit),
                                        ),
                                      if (canEdit)
                                      TextButton.icon(
                                        key: Key('er-move-room-${visit.id}'),
                                        icon: const Icon(
                                          LucideIcons.doorOpen,
                                          size: 14,
                                        ),
                                        label: const Text('Move room'),
                                        onPressed: () => showErMoveRoomDialog(context, visit),
                                      ),
                                      if (canEdit && patient?.isUnidentified == true)
                                        OutlinedButton.icon(
                                          icon: const Icon(
                                            LucideIcons.userCheck,
                                            size: 14,
                                            color: Color(0xFFD97706),
                                          ),
                                          label: const Text(
                                            'Identify Patient',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: Color(0xFFD97706),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            side: const BorderSide(
                                              color: Color(0xFFD97706),
                                              width: 1.2,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 6,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                          ),
                                          onPressed: () {
                                            showMergeMciPatientDialog(
                                              context,
                                              patient!,
                                              onMerged: () {
                                                AppToast.show(
                                                  title: 'Patient Identified',
                                                  message:
                                                      'Unidentified record merged successfully.',
                                                  type: ToastType.success,
                                                );
                                              },
                                            );
                                          },
                                        ),
                                      // Ends the visit the one way there is:
                                      // carry out its disposition order, or
                                      // order it first.
                                      if (authCtrl.can(AppPermissions.createClinicalPlan) ||
                                          authCtrl.can(AppPermissions.nursingCarePlans) ||
                                          authCtrl.can(AppPermissions.closeEncounter))
                                      ElevatedButton.icon(
                                        key: Key('er-end-visit-${visit.id}'),
                                        icon: const Icon(
                                          LucideIcons.doorOpen,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'End Visit',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: AppTheme.actionBright,
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                        ),
                                        onPressed: () =>
                                            DischargeEncounterDialog.begin(
                                          context,
                                          encounter: visit,
                                          patient: patient,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ] else if (!isVisitActive) ...[
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: dispColor.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: dispColor.withValues(alpha: 0.25),
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        dispIcon,
                                        size: 12,
                                        color: dispColor,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        disposition,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: dispColor,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (patient?.isUnidentified == true)
                                      Padding(
                                        padding: const EdgeInsets.only(right: 8),
                                        child: OutlinedButton.icon(
                                          icon: const Icon(
                                            LucideIcons.userCheck,
                                            size: 13,
                                            color: Color(0xFFD97706),
                                          ),
                                          label: const Text(
                                            'Identify Patient',
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFFD97706),
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          style: OutlinedButton.styleFrom(
                                            side: const BorderSide(
                                              color: Color(0xFFD97706),
                                              width: 1.2,
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                            ),
                                          ),
                                          onPressed: () {
                                            showMergeMciPatientDialog(
                                              context,
                                              patient!,
                                              onMerged: () {
                                                AppToast.show(
                                                  title: 'Patient Identified',
                                                  message:
                                                      'Unidentified record merged successfully.',
                                                  type: ToastType.success,
                                                );
                                              },
                                            );
                                          },
                                        ),
                                      ),
                                    if (authCtrl.can(AppPermissions.closeEncounter))
                                      Tooltip(
                                        message: 'Cancel Visit End (Admin)',
                                        child: IconButton(
                                          icon: const Icon(
                                            LucideIcons.undo2,
                                            size: 15,
                                            color: Color(0xFFEF4444),
                                          ),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          // The shared revert: asks for the reason the server
                                          // now requires.
                                          onPressed: () =>
                                              confirmEncounterDischargeRevert(
                                            context,
                                            visit,
                                            patientCtrl,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Widget _buildUnidentifiedBadge(ClinicalService visit, Patient? patient) {
    final tag = (visit.casualtyTag != null && visit.casualtyTag!.isNotEmpty)
        ? visit.casualtyTag!
        : (patient?.nationalId ?? '');
    final desc = patient?.unidentifiedLabel;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFD97706).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: const Color(0xFFD97706).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(LucideIcons.userX, size: 12, color: Color(0xFFD97706)),
          const SizedBox(width: 4),
          Text(
            tag.isNotEmpty ? 'Unidentified • #$tag' : 'Unidentified',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFFD97706),
            ),
          ),
          if (desc != null && desc.trim().isNotEmpty) ...[
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                '($desc)',
                style: TextStyle(
                  fontSize: 10,
                  fontStyle: FontStyle.italic,
                  color: const Color(0xFFD97706).withValues(alpha: 0.85),
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTriageBadge(BuildContext context, ClinicalService visit) {
    if (visit.triageLevel == null) return const SizedBox.shrink();
    final triage = visit.triageLevel!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: triage.color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: triage.color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(triage.icon, size: 12, color: triage.color),
          const SizedBox(width: 4),
          Text(
            triage.shortName,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: triage.color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusPill(bool isActive) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: isActive
            ? const Color(0xFFEF4444).withValues(alpha: 0.1)
            : const Color(0xFF10B981).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: isActive
              ? const Color(0xFFEF4444).withValues(alpha: 0.3)
              : const Color(0xFF10B981).withValues(alpha: 0.3),
        ),
      ),
      child: Text(
        isActive ? 'In Progress' : 'Completed',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: isActive ? const Color(0xFFEF4444) : const Color(0xFF10B981),
        ),
      ),
    );
  }

  Widget _buildIcrcBadge(ThemeData theme, String icrcId) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: theme.colorScheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.2),
        ),
      ),
      child: Text(
        'ICRC: $icrcId',
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.bold,
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }

  // Every patient, not only those with an allergy: in the ER "not asked
  // yet" is the one to see before the first dose.
  Widget _buildAllergiesBadge(BuildContext context, Patient patient) =>
      AllergyBannerChip(patient: patient);
}

/// What waits on an open ER visit, from the board's live feeds: its orders'
/// new results, unseen orders and overdue ones; a disposition ordered and
/// not yet carried out (the patient is waiting for a bed, a transfer, or
/// to go); and its vitals - how long ago they were taken, and whether the
/// latest are critical. Nothing for a feed the board has not opened.
class _ErCardSignals extends StatelessWidget {
  final ClinicalService visit;
  final DateTime now;

  const _ErCardSignals({required this.visit, required this.now});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final signals = Get.isRegistered<WardOrderSignalsController>()
        ? Get.find<WardOrderSignalsController>()
        : null;
    final patients = Get.find<PatientController>();
    return Obx(() {
      final awaiting = signals
          ?.actionsFor(visit.id)
          .whereType<DispositionActionOrder>()
          .where((o) => o.isOpen)
          .firstOrNull;
      VitalEntry? latest;
      for (final v in patients.allVitals) {
        if (v.encounterId != visit.id) continue;
        if (latest == null || v.timestamp.isAfter(latest.timestamp)) latest = v;
      }
      final critical = latest != null && VitalCriticality.isCritical(latest);
      return Wrap(
        key: Key('er-signals-${visit.id}'),
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (awaiting != null)
            AppBadge(
              key: Key('er-awaiting-${visit.id}'),
              icon: LucideIcons.doorOpen,
              label: 'Ordered: ${awaiting.disposition.displayName}, not yet carried out',
              color: colors.info,
            ),
          if (critical)
            AppBadge(
              key: Key('er-critical-vitals-${visit.id}'),
              icon: LucideIcons.triangleAlert,
              label: 'Critical vitals: ${VitalCriticality.summarise(latest) ?? ''}'.trim(),
              color: colors.danger,
            ),
          if (latest == null)
            AppBadge(
              key: Key('er-no-vitals-${visit.id}'),
              icon: LucideIcons.heartPulse,
              label: 'No vitals yet',
              color: colors.warning,
              outlined: true,
            )
          else
            Text(
              'Vitals ${ErBoard.formatStay(now.difference(latest.timestamp).isNegative ? Duration.zero : now.difference(latest.timestamp))} ago',
              style: context.text.caption,
            ),
          OrderSignalsChips(encounterId: visit.id),
        ],
      );
    });
  }
}
