import 'package:flutter/material.dart';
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

class ErVisitCard extends StatelessWidget {
  final ClinicalService visit;
  final Patient? patient;
  final bool isMobile;

  const ErVisitCard({
    super.key,
    required this.visit,
    required this.patient,
    required this.isMobile,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final dashCtrl = Get.find<DashboardController>();
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();

    final isVisitActive = visit.dischargeDateTime == null;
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

    if (!isVisitActive) {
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
                          const SizedBox(height: 14),

                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? const Color(0xFF0F172A)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isDark
                                    ? const Color(
                                        0xFF334155,
                                      ).withValues(alpha: 0.5)
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      LucideIcons.clock,
                                      size: 12,
                                      color: Colors.grey[500],
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      'Arrived: ${DateFormat('HH:mm').format(visit.timestamp)}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.grey[600],
                                      ),
                                    ),
                                    const SizedBox(width: 16),
                                    Icon(
                                      LucideIcons.userCheck,
                                      size: 12,
                                      color: Colors.grey[500],
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        'Created By: ${authCtrl.getUserName(visit.createdBy)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: Colors.grey[600],
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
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
                                if (canEdit)
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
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
                                      if (patient?.isUnidentified == true)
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
                                        icon: const Icon(
                                          LucideIcons.doorOpen,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'End Visit',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFF3B82F6,
                                          ),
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
                                    if (authCtrl.user.value?.isAdmin == true)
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
                                          onPressed: () async {
                                            if (patient == null) return;
                                            final confirmed = await showDialog<bool>(
                                              context: context,
                                              builder: (ctx) => AlertDialog(
                                                title: const Row(
                                                  children: [
                                                    Icon(
                                                      LucideIcons.undo2,
                                                      size: 18,
                                                      color: Color(0xFFEF4444),
                                                    ),
                                                    SizedBox(width: 10),
                                                    Text('Cancel Visit End'),
                                                  ],
                                                ),
                                                content: const Text(
                                                  'This will revert the visit to "In Progress" and delete any follow-up encounters created during the End Visit. Continue?',
                                                ),
                                                actions: [
                                                  TextButton(
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          ctx,
                                                          false,
                                                        ),
                                                    child: const Text('No'),
                                                  ),
                                                  ElevatedButton.icon(
                                                    icon: const Icon(
                                                      LucideIcons.undo2,
                                                      size: 14,
                                                    ),
                                                    style:
                                                        ElevatedButton.styleFrom(
                                                          backgroundColor:
                                                              const Color(
                                                                0xFFEF4444,
                                                              ),
                                                          foregroundColor:
                                                              Colors.white,
                                                        ),
                                                    onPressed: () =>
                                                        Navigator.pop(
                                                          ctx,
                                                          true,
                                                        ),
                                                    label: const Text(
                                                      'Yes, Cancel End',
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                            if (confirmed != true) return;

                                            // One transaction: the follow-up
                                            // the discharge made, the discharge
                                            // and the order it carried out.
                                            try {
                                              await patientCtrl.patientRepo.db
                                                  .revertEncounterDischarge(
                                                visit.id,
                                              );
                                            } catch (e) {
                                              AppToast.snackbar('Revert Error', '$e');
                                              return;
                                            }
                                            if (!context.mounted) return;
                                            AppToast.snackbar(
                                              'Visit End Cancelled',
                                              'ER visit reverted to in-progress.',
                                              snackPosition:
                                                  SnackPosition.BOTTOM,
                                            );
                                          },
                                        ),
                                      ),
                                    if (canEdit)
                                      TextButton.icon(
                                        icon: const Icon(
                                          LucideIcons.pencil,
                                          size: 13,
                                        ),
                                        label: const Text(
                                          'Edit',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        style: TextButton.styleFrom(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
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

  Widget _buildAllergiesBadge(BuildContext context, Patient patient) {
    if (!patient.hasKnownAllergies) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFFEF4444).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: const Color(0xFFEF4444).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            LucideIcons.alertTriangle,
            size: 12,
            color: Color(0xFFEF4444),
          ),
          const SizedBox(width: 4),
          Text(
            'Allergies: ${patient.allergies ?? ''}',
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: Color(0xFFEF4444),
            ),
          ),
        ],
      ),
    );
  }
}
