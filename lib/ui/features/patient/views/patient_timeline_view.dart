import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import '../controllers/patient_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../app/routes/app_routes.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../../../widgets/edit_allergies_dialog.dart';
import '../../../widgets/edit_triage_dialog.dart';
import '../../../../data/models/user_profile.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/routes/app_links.dart';

enum TimelineEventType { encounter, clinicalPlan, action, medicationAdministration }

class TimelineEvent {
  final String id;
  final DateTime eventTime;
  final TimelineEventType type;
  final ClinicalService? encounter;
  final ClinicalPlan? plan;
  final ClinicalAction? action;
  final MedicationAdministrationRecord? medicationAdministration;
  final bool isDischargeEvent;

  TimelineEvent({
    required this.id,
    required this.eventTime,
    required this.type,
    this.encounter,
    this.plan,
    this.action,
    this.medicationAdministration,
    this.isDischargeEvent = false,
  });
}


class PatientTimelineView extends StatelessWidget {
  final String? patientId;

  const PatientTimelineView({super.key, this.patientId});

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final theme = Theme.of(context);

    // Patient comes from arguments if passed, else from the chart this
    // screen sits in — no longer from a global "last selected".
    final args = Get.arguments;
    final Patient? argPatient = (args is Map) ? (args['patient'] as Patient?) : null;

    final String? targetId = patientId ?? argPatient?.id ?? PatientScope.of(context).selectedPatient.value?.id;
    if (targetId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        patientCtrl.selectPatientById(targetId);
      });
    }

    return Obx(() {
      final targetPatientId = patientId ?? argPatient?.id ?? PatientScope.of(context).selectedPatient.value?.id;
      Patient? patient;
      if (targetPatientId != null) {
        patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == targetPatientId);
      }
      patient ??= argPatient ?? PatientScope.of(context).selectedPatient.value;
      if (patient == null) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Patient Timeline'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppLinks.patients);
                }
              },
            ),
          ),
          body: const Center(
            child: CircularProgressIndicator(),
          ),
        );
      }

      final activePatient = patient;

      // Synchronize selectedPatient state if it doesn't match
      if (PatientScope.of(context).selectedPatient.value?.id != activePatient.id) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          patientCtrl.selectPatientById(activePatient.id);
        });
      }

      // Filter encounters for this patient
      final encounters = PatientScope.of(context).selectedPatientEncounters.isNotEmpty
          ? PatientScope.of(context).selectedPatientEncounters
          : patientCtrl.allEncounters.where((e) => e.patientId == activePatient.id).toList();

      return Scaffold(
        appBar: AppBar(
          title: Text('${activePatient.name} - Timeline'),
          leading: IconButton(
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go(AppLinks.patient(activePatient.id));
              }
            },
          ),
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildMiniDemographicsCard(context, activePatient),
              const SizedBox(height: 32),
              Text(
                'Full Medical Timeline',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 20),
              _buildTimeline(context, activePatient, encounters),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildMiniDemographicsCard(BuildContext context, Patient patient) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        children: [
          CircleAvatar(
            backgroundColor: theme.primaryColor.withValues(alpha: 0.15),
            radius: 24,
            child: Icon(LucideIcons.user, color: theme.primaryColor, size: 24),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  patient.name,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  '${patient.gender.name.capitalizeFirst} • ${patient.ageString} • DoB: ${DateFormat('yyyy-MM-dd').format(patient.dateOfBirth)}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Map<String, Color> _getStayColors(List<TimelineEvent> events) {
    final stayColors = [
      const Color(0xFF3B82F6),
      const Color(0xFF06B6D4),
      const Color(0xFF10B981),
      const Color(0xFF6366F1),
    ];
    int colorIdx = 0;

    final Map<String, Color> eventStayColors = {};

    final admissionEncounters = events
        .where((e) => e.type == TimelineEventType.encounter && e.encounter != null)
        .map((e) => e.encounter!)
        .where((enc) => enc.type == ServiceType.admission)
        .toSet();

    for (final adm in admissionEncounters) {
      final start = adm.admissionDateTime ?? adm.timestamp;
      final end = adm.dischargeDateTime ?? (adm.isAdmissionScheduled == true ? null : DateTime.now());

      if (end != null) {
        final color = stayColors[colorIdx % stayColors.length];
        colorIdx++;

        for (int i = 0; i < events.length; i++) {
          final ev = events[i];
          if (ev.encounter?.id == adm.id ||
              (ev.eventTime.isAfter(start) && ev.eventTime.isBefore(end)) ||
              ev.eventTime.isAtSameMomentAs(start) ||
              ev.eventTime.isAtSameMomentAs(end)) {
            if (ev.encounter?.id != adm.id || adm.isAdmissionScheduled != true) {
              eventStayColors[ev.id] = color;
            }
          }
        }
      }
    }
    return eventStayColors;
  }

  Widget _buildTimeline(BuildContext context, Patient patient, List<ClinicalService> encounters) {
    final patientCtrl = Get.find<PatientController>();

    return StreamBuilder<List<ClinicalPlan>>(
      stream: patientCtrl.getPlansForPatientStream(patient.id),
      builder: (context, plansSnapshot) {
        final plans = plansSnapshot.data ?? [];

        return StreamBuilder<List<ClinicalAction>>(
          stream: patientCtrl.getActionsForPatientStream(patient.id),
          builder: (context, actionsSnapshot) {
            final actions = actionsSnapshot.data ?? [];

            return StreamBuilder<List<MedicationAdministrationRecord>>(
              stream: patientCtrl.patientRepo.db.getMedicationAdministrationsForPatientStream(patient.id),
              builder: (context, adminSnapshot) {
                final administrations = adminSnapshot.data ?? [];

                final List<TimelineEvent> events = [];

                // 1. Encounters
                for (final enc in encounters) {
                  if (enc.type == ServiceType.admission) {
                    events.add(TimelineEvent(
                      id: 'enc_${enc.id}',
                      eventTime: enc.admissionDateTime ?? enc.timestamp,
                      type: TimelineEventType.encounter,
                      encounter: enc,
                    ));
                  } else {
                    events.add(TimelineEvent(
                      id: 'enc_${enc.id}',
                      eventTime: enc.timestamp,
                      type: TimelineEventType.encounter,
                      encounter: enc,
                    ));
                  }
                }

                // 2. Clinical Plans
                for (final plan in plans) {
                  events.add(TimelineEvent(
                    id: 'plan_${plan.id}',
                    eventTime: plan.createdAt,
                    type: TimelineEventType.clinicalPlan,
                    plan: plan,
                  ));
                }

                // 3. Clinical Actions (Radiology, Lab, Surgery, Medications, Procedures, etc.)
                for (final act in actions) {
                  events.add(TimelineEvent(
                    id: 'act_${act.id}',
                    eventTime: act.createdAt,
                    type: TimelineEventType.action,
                    action: act,
                  ));
                }

                // 4. Medication Administrations (eMAR MAR Events)
                for (final admin in administrations) {
                  events.add(TimelineEvent(
                    id: 'mar_${admin.id}',
                    eventTime: admin.administeredTime ?? admin.createdAt,
                    type: TimelineEventType.medicationAdministration,
                    medicationAdministration: admin,
                  ));
                }

                if (events.isEmpty) {
                  return Container(
                    padding: const EdgeInsets.all(32),
                    decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Center(
                      child: Text('No clinical timeline events registered.', style: TextStyle(fontStyle: FontStyle.italic)),
                    ),
                  );
                }

                events.sort((a, b) => b.eventTime.compareTo(a.eventTime));
                final stayColorsMap = _getStayColors(events);

                return Column(
                  children: List.generate(events.length, (index) {
                    final ev = events[index];
                    final isLast = index == events.length - 1;
                    final Color? stayColor = stayColorsMap[ev.id];
                    final Color? nextStayColor = !isLast ? stayColorsMap[events[index + 1].id] : null;

                    return IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildTimelineNode(context, ev, isLast, stayColor, nextStayColor),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(bottom: 24.0),
                              child: RepaintBoundary(
                                child: _buildTimelineCard(context, patient, ev, stayColor),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }),
                );
              },
            );
          },
        );

      },
    );
  }

  Widget _buildTimelineNode(BuildContext context, TimelineEvent ev, bool isLast, Color? stayColor, Color? nextStayColor) {
    Color color = const Color(0xFF0D9488);
    IconData icon = LucideIcons.stethoscope;

    if (ev.type == TimelineEventType.clinicalPlan && ev.plan != null) {
      color = ev.plan!.planType.color;
      icon = ev.plan!.planType.icon;
    } else if (ev.type == TimelineEventType.action && ev.action != null) {
      color = ev.action!.actionCategory.color;
      icon = ev.action!.actionCategory.icon;
    } else if (ev.encounter != null) {
      if (ev.isDischargeEvent) {
        icon = LucideIcons.doorOpen;
        color = const Color(0xFF3B82F6);
      } else {
        switch (ev.encounter!.type) {
          case ServiceType.opd:
            icon = LucideIcons.stethoscope;
            color = const Color(0xFF0D9488);
            break;
          case ServiceType.er:
            icon = LucideIcons.activity;
            color = const Color(0xFFEF4444);
            break;
          case ServiceType.admission:
            if (ev.encounter!.isDaycare == true) {
              icon = LucideIcons.scissors;
              color = const Color(0xFF8B5CF6);
            } else {
              icon = LucideIcons.hotel;
              color = const Color(0xFF3B82F6);
            }
            break;
        }
      }
    }

    return Column(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.1),
            border: Border.all(color: color.withValues(alpha: 0.3), width: 2),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        Expanded(
          child: isLast
              ? const SizedBox.shrink()
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: stayColor != null && nextStayColor == stayColor ? 4 : 2,
                      color: stayColor != null && nextStayColor == stayColor
                          ? stayColor
                          : Colors.grey.withValues(alpha: 0.3),
                    ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildTimelineCard(BuildContext context, Patient patient, TimelineEvent ev, Color? stayColor) {
    if (ev.type == TimelineEventType.clinicalPlan && ev.plan != null) {
      return _buildPlanTimelineCard(context, ev.plan!);
    }
    if (ev.type == TimelineEventType.action && ev.action != null) {
      return _buildActionTimelineCard(context, ev.action!);
    }
    if (ev.type == TimelineEventType.medicationAdministration && ev.medicationAdministration != null) {
      return _buildMedicationAdministrationTimelineCard(context, ev.medicationAdministration!);
    }
    if (ev.encounter != null) {
      return _buildEncounterTimelineCard(context, patient, ev, stayColor);
    }
    return const SizedBox.shrink();
  }

  Widget _buildPlanTimelineCard(BuildContext context, ClinicalPlan plan) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(plan.createdAt);
    final color = plan.planType.color;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: color.withValues(alpha: 0.3),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: 0.08),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: color.withValues(alpha: 0.08),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(plan.planType.icon, color: color, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        plan.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: color,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: plan.status.color.withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: plan.status.color.withValues(alpha: 0.4)),
                        ),
                        child: Text(
                          plan.status.displayName,
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: plan.status.color,
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    dateStr,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Created By: ${Get.find<AuthController>().getUserName(plan.createdById)}${Get.find<AuthController>().userById(plan.createdById)?.role.displayName != null ? " (${Get.find<AuthController>().userById(plan.createdById)?.role.displayName})" : ""}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white70 : Colors.black87,
                    ),
                  ),
                  if (plan.summary != null && plan.summary!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      plan.summary!,
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark ? Colors.white70 : Colors.black87,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionTimelineCard(BuildContext context, ClinicalAction action) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(action.createdAt);
    final color = action.actionCategory.color;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: color.withValues(alpha: 0.08),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Icon(action.actionCategory.icon, color: color, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            action.title,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: action.priority.color.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: action.priority.color.withValues(alpha: 0.4)),
                          ),
                          child: Text(
                            action.priority.displayName,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              color: action.priority.color,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () async {
                            // Completing a disposition order is the discharge
                            // itself, which this chip cannot record.
                            if (action.actionCategory == ActionCategory.disposition) {
                              AppToast.snackbar(
                                'Disposition order',
                                "Carry it out from the encounter's Disposition tab, where the discharge is recorded with it.",
                                snackPosition: SnackPosition.BOTTOM,
                              );
                              return;
                            }
                            final newStatus = action.isCompleted ? 'requested' : 'completed';
                            final patientCtrl = Get.find<PatientController>();
                            await patientCtrl.patientRepo.db.updateActionStatus(
                              collectionName: action.actionCategory.collectionName,
                              actionId: action.id,
                              newStatus: newStatus,
                            );
                            AppToast.snackbar(
                              'Status Updated',
                              '${action.actionCategory.displayName} marked as $newStatus',
                              snackPosition: SnackPosition.BOTTOM,
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: action.isCompleted
                                  ? const Color(0xFF10B981).withValues(alpha: 0.2)
                                  : const Color(0xFFF59E0B).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: action.isCompleted
                                    ? const Color(0xFF10B981)
                                    : const Color(0xFFF59E0B),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  action.isCompleted
                                      ? LucideIcons.checkCircle2
                                      : LucideIcons.clock,
                                  size: 11,
                                  color: action.isCompleted
                                      ? const Color(0xFF10B981)
                                      : const Color(0xFFF59E0B),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  action.status.toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    color: action.isCompleted
                                        ? const Color(0xFF10B981)
                                        : const Color(0xFFF59E0B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    dateStr,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Requested By: ${Get.find<AuthController>().getUserName(action.requestedById ?? action.requestedBy)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _buildActionDetailsBody(context, action),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionDetailsBody(BuildContext context, ClinicalAction action) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    if (action is LabActionOrder) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (action.tests.isNotEmpty)
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: action.tests.map((t) {
                return Chip(
                  label: Text(t, style: const TextStyle(fontSize: 11)),
                  padding: EdgeInsets.zero,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: const Color(0xFF0284C7).withValues(alpha: 0.1),
                  side: BorderSide(color: const Color(0xFF0284C7).withValues(alpha: 0.3)),
                );
              }).toList(),
            ),
          if (action.specimenSource != null && action.specimenSource!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('Specimen: ${action.specimenSource}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ],
          if (action.testResults.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: action.testResults.entries.map((e) {
                  return Text('${e.key}: ${e.value}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold));
                }).toList(),
              ),
            ),
          ],
        ],
      );
    } else if (action is RadiologyActionOrder) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Modality: ${action.modality} • Body Site: ${action.bodySite}${action.contrast ? " (Contrast)" : ""}',
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
          ),
          if (action.clinicalIndication != null && action.clinicalIndication!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Indication: ${action.clinicalIndication}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
          ],
          if (action.reportSummary != null && action.reportSummary!.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text('Report: ${action.reportSummary}', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
            ),
          ],
        ],
      );
    } else if (action is SurgeryActionOrder) {
      final statusEnum = SurgeryStatus.fromString(action.status);
      final stages = [
        {'title': 'Booked', 'time': action.preferredDate ?? action.createdAt, 'done': true},
        {'title': 'Called', 'time': action.calledAt, 'done': action.calledAt != null || action.currentStageIndex >= 1},
        {'title': 'Pre-Op', 'time': action.preOpCheckedInAt, 'done': action.preOpCheckedInAt != null || action.currentStageIndex >= 2},
        {'title': 'In OT', 'time': action.wheelsInAt, 'done': action.wheelsInAt != null || action.currentStageIndex >= 3},
        {'title': 'PACU', 'time': action.pacuArrivedAt, 'done': action.pacuArrivedAt != null || action.currentStageIndex >= 4},
        {'title': 'Ward', 'time': action.dischargedAt, 'done': action.dischargedAt != null || action.currentStageIndex >= 5},
      ];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'Procedure: ${action.procedureName}',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                ),
              ),
              InkWell(
                onTap: () => context.push(Routes.OT_PORTAL),
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.3)),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(LucideIcons.externalLink, size: 12, color: Color(0xFFDC2626)),
                      SizedBox(width: 4),
                      Text('OT Portal', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              Text('Room: ${action.operatingRoom ?? "Unassigned"}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
              Text('Surgeon: ${action.operatingSurgeon ?? "Unassigned"}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              Text('Anesthesia: ${action.anesthesiaType ?? "General"}', style: const TextStyle(fontSize: 12, color: Colors.grey)),
              Text('Urgency: ${action.urgency.toUpperCase()}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFFF59E0B))),
            ],
          ),
          if (action.preOpDiagnosis != null && action.preOpDiagnosis!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Pre-Op Diagnosis: ${action.preOpDiagnosis}', style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.grey)),
          ],
          const SizedBox(height: 12),
          // Perioperative Visual Milestone Stepper
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'PERIOPERATIVE WORKFLOW PROGRESS',
                      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.5, color: isDark ? Colors.white60 : Colors.black54),
                    ),
                    Text(
                      statusEnum.displayName.toUpperCase(),
                      style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Color(0xFFDC2626)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: List.generate(stages.length, (idx) {
                    final stage = stages[idx];
                    final isDone = stage['done'] as bool;
                    final isCurrent = action.currentStageIndex == idx;
                    final isLastStep = idx == stages.length - 1;

                    return Expanded(
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isDone || isCurrent
                                        ? const Color(0xFFDC2626)
                                        : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                                    border: isCurrent
                                        ? Border.all(color: Colors.white, width: 2)
                                        : null,
                                  ),
                                  child: Center(
                                    child: Icon(
                                      isDone ? LucideIcons.check : LucideIcons.circle,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  stage['title'] as String,
                                  style: TextStyle(
                                    fontSize: 9,
                                    fontWeight: isCurrent || isDone ? FontWeight.bold : FontWeight.normal,
                                    color: isCurrent
                                        ? const Color(0xFFDC2626)
                                        : (isDark ? Colors.white70 : Colors.black87),
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                          if (!isLastStep)
                            Container(
                              height: 2,
                              width: 12,
                              color: isDone ? const Color(0xFFDC2626) : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                            ),
                        ],
                      ),
                    );
                  }),
                ),
              ],
            ),
          ),
        ],
      );
    } else if (action is MedicationActionOrder) {
      final orderTypeUpper = action.orderType.toUpperCase();
      Color actionColor = const Color(0xFF059669);
      if (orderTypeUpper.contains('ADJUST')) actionColor = const Color(0xFFD97706);
      if (orderTypeUpper.contains('HOLD')) actionColor = const Color(0xFFB45309);
      if (orderTypeUpper.contains('RESUME')) actionColor = const Color(0xFF2563EB);
      if (orderTypeUpper.contains('STOP') || orderTypeUpper.contains('DISCONTINUE')) actionColor = const Color(0xFFDC2626);

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: actionColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: actionColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  'MEDICATION ACTION: $orderTypeUpper',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    color: actionColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${action.medication} ${action.dose} ${action.route} ${action.frequency}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          if (action.indication != null && action.indication!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
              ),
              child: Text(
                'Indication / Reason: ${action.indication}',
                style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
              ),
            ),
          ],
        ],
      );
    }

    if (action.description != null && action.description!.isNotEmpty) {
      return Text(action.description!, style: TextStyle(fontSize: 12, color: isDark ? Colors.white70 : Colors.black87));
    }

    return const SizedBox.shrink();
  }

  // ---------------------------------------------------------------------------
  // eMAR Medication Administration Timeline Card
  // ---------------------------------------------------------------------------
  Widget _buildMedicationAdministrationTimelineCard(
    BuildContext context,
    MedicationAdministrationRecord admin,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(admin.administeredTime ?? admin.createdAt);

    Color statusColor;
    IconData statusIcon;
    switch (admin.status) {
      case AdministrationStatus.given:
        statusColor = const Color(0xFF059669);
        statusIcon = LucideIcons.checkCircle2;
        break;
      case AdministrationStatus.held:
        statusColor = const Color(0xFFD97706);
        statusIcon = LucideIcons.pauseCircle;
        break;
      case AdministrationStatus.refused:
        statusColor = const Color(0xFFDC2626);
        statusIcon = LucideIcons.xCircle;
        break;
      case AdministrationStatus.missed:
      case AdministrationStatus.delayed:
      case AdministrationStatus.notAvailable:
      case AdministrationStatus.scheduled:
        statusColor = const Color(0xFF7C3AED);
        statusIcon = LucideIcons.clock;
        break;
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          width: 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Card Header
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              color: statusColor.withValues(alpha: 0.08),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(LucideIcons.syringe, color: Color(0xFF7C3AED), size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '${admin.medicationName ?? "Medication Administration"} ${admin.doseGiven ?? ""} ${admin.administeredDoseUnit ?? ""} (${admin.routeUsed ?? "IV"})',
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white : const Color(0xFF0F172A),
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: statusColor.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: statusColor.withValues(alpha: 0.4)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(statusIcon, size: 11, color: statusColor),
                              const SizedBox(width: 4),
                              Text(
                                admin.status.displayName.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                  color: statusColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    dateStr,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                ],
              ),
            ),

            // Card Body Details
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Administered By: ${Get.find<AuthController>().getUserName(admin.administeredById, fallback: "Nurse")}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.white60 : Colors.black54,
                    ),
                  ),
                  if (admin.witnessId != null && admin.witnessId!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Witnessed By: ${Get.find<AuthController>().getUserName(admin.witnessId)}',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                  ],
                  if (admin.notes != null && admin.notes!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Note: ${admin.notes}',
                        style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic),
                      ),
                    ),
                  ],
                  if (admin.reasonNotGiven != null && admin.reasonNotGiven!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFEF2F2),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFECDD3)),
                      ),
                      child: Text(
                        'Reason Not Given: ${admin.reasonNotGiven}',
                        style: const TextStyle(fontSize: 12, color: Color(0xFF991B1B), fontWeight: FontWeight.w500),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }


  Widget _buildEncounterTimelineCard(BuildContext context, Patient patient, TimelineEvent ev, Color? stayColor) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final enc = ev.encounter!;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(ev.eventTime);

    Color color = const Color(0xFF0D9488);
    String subtitle = '';

    final surgeryCtrl = Get.find<SurgeryController>();
    final SurgeryActionOrder? surgicalRecord = surgeryCtrl.surgeries.firstWhereOrNull((s) => s.encounterId == enc.id);

    switch (enc.type) {
      case ServiceType.opd:
        color = const Color(0xFF0D9488);
        subtitle = (enc.clinicName != null && enc.clinicName!.isNotEmpty)
            ? 'Clinic: ${enc.clinicName}${enc.icrcId != null && enc.icrcId!.isNotEmpty ? " • ICRC ID: ${enc.icrcId}" : ""}'
            : (enc.icrcId != null && enc.icrcId!.isNotEmpty ? 'ICRC ID: ${enc.icrcId}' : 'Outpatient Department');
        break;
      case ServiceType.er:
        color = const Color(0xFFEF4444);
        subtitle = enc.icrcId != null && enc.icrcId!.isNotEmpty ? 'ICRC ID: ${enc.icrcId}' : 'Emergency Room';
        break;
      case ServiceType.admission:
        if (enc.isDaycare == true) {
          color = const Color(0xFF8B5CF6);
          subtitle = enc.icrcId != null && enc.icrcId!.isNotEmpty ? 'ICRC ID: ${enc.icrcId}' : 'Daycare Admission';
        } else {
          color = const Color(0xFF3B82F6);
          subtitle = enc.icrcId != null && enc.icrcId!.isNotEmpty ? 'ICRC ID: ${enc.icrcId}' : 'Inpatient Admission';
        }
        break;
    }

    final routerState = GoRouterState.of(context);
    // Carried as a query parameter now that the ER breadcrumb is no longer
    // spelled into the path. See [AppLinks.patient].
    final parentEncounterId = routerState.uri.queryParameters['parentEncounterId'];
    final bool isParentEncounter = parentEncounterId != null && parentEncounterId == enc.id;

    return InkWell(
      onTap: () => context.go(
        AppLinks.encounter(enc.id),
        extra: {'patient': patient, 'encounter': enc},
      ),
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          color: isParentEncounter
              ? (isDark ? const Color(0xFF2D1B20) : const Color(0xFFFEF2F2))
              : (isDark ? const Color(0xFF1E293B) : Colors.white),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isParentEncounter
                ? const Color(0xFFEF4444)
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
            width: isParentEncounter ? 2.0 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: isParentEncounter
                  ? const Color(0xFFEF4444).withValues(alpha: 0.2)
                  : Colors.black.withValues(alpha: isDark ? 0.15 : 0.03),
              blurRadius: isParentEncounter ? 12 : 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(15),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (stayColor != null)
                Container(
                  width: 6,
                  color: stayColor,
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.05),
                        border: Border(
                          bottom: BorderSide(color: color.withValues(alpha: 0.1)),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    enc.type == ServiceType.admission && enc.isDaycare == true
                                        ? 'Daycare Admission'
                                        : enc.type.displayName,
                                    style: theme.textTheme.titleMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: color,
                                    ),
                                  ),
                                  if (enc.triageLevel != null) ...[
                                    const SizedBox(width: 8),
                                    MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => showEditTriageDialog(context, enc),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: enc.triageLevel!.color.withValues(alpha: 0.18),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: enc.triageLevel!.color.withValues(alpha: 0.4)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(enc.triageLevel!.icon, size: 12, color: enc.triageLevel!.color),
                                              const SizedBox(width: 4),
                                              Text(
                                                enc.triageLevel!.shortName,
                                                style: TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.w900,
                                                  color: enc.triageLevel!.color,
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              Icon(LucideIcons.pencil, size: 10, color: enc.triageLevel!.color),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (patient.hasKnownAllergies) ...[
                                    const SizedBox(width: 8),
                                    MouseRegion(
                                      cursor: SystemMouseCursors.click,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => showEditAllergiesDialog(context, patient, encounter: enc),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(6),
                                            border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(LucideIcons.shieldAlert, size: 12, color: Color(0xFFEF4444)),
                                              const SizedBox(width: 4),
                                              Text(
                                                'Allergies: ${patient.allergiesDisplay}',
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFFEF4444),
                                                ),
                                              ),
                                              const SizedBox(width: 4),
                                              const Icon(LucideIcons.pencil, size: 10, color: Color(0xFFEF4444)),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (isParentEncounter) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEF4444).withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.4)),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(LucideIcons.bookmarkCheck, size: 12, color: Color(0xFFEF4444)),
                                          SizedBox(width: 4),
                                          Text(
                                            'Current Visit',
                                            style: TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w900,
                                              color: Color(0xFFEF4444),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (enc.clinicName != null && enc.clinicName!.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF0D9488).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.3)),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(LucideIcons.stethoscope, size: 12, color: Color(0xFF0D9488)),
                                          const SizedBox(width: 4),
                                          Text(
                                            enc.clinicName!,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF0D9488),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (enc.isNoShow == true) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFFEF4444).withValues(alpha: 0.3)),
                                      ),
                                      child: const Text(
                                        'NO-SHOW',
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFEF4444)),
                                      ),
                                    ),
                                  ] else if (enc.isAdmissionScheduled == true) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF3B82F6).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: const Color(0xFF3B82F6).withValues(alpha: 0.3)),
                                      ),
                                      child: const Text(
                                        'SCHEDULED',
                                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF3B82F6)),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: const TextStyle(fontSize: 11, color: Colors.grey),
                              ),
                            ],
                          ),
                          Text(
                            dateStr,
                            style: const TextStyle(fontSize: 12, color: Colors.grey, fontWeight: FontWeight.w500),
                          ),
                        ],
                      ),
                    ),

                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Created By: ${Get.isRegistered<AuthController>() ? Get.find<AuthController>().getUserName(enc.createdBy) : (enc.createdBy ?? "N/A")}',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: isDark ? Colors.white70 : Colors.black87,
                            ),
                          ),
                          if (surgicalRecord != null) ...[
                            const SizedBox(height: 12),
                            const Divider(),
                            const SizedBox(height: 8),
                            Text(
                              'Surgical Procedure: ${surgicalRecord.operationName} by ${surgicalRecord.surgeonName} (${SurgeryStatus.fromString(surgicalRecord.status).displayName})',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: isDark ? const Color(0xFFA78BFA) : const Color(0xFF6D28D9),
                              ),
                            ),
                          ],
                          if (enc.type == ServiceType.admission && enc.dischargeDateTime != null) ...[
                            const SizedBox(height: 12),
                            const Divider(),
                            const SizedBox(height: 8),
                            Text(
                              'Discharged: ${DateFormat('MMM dd, yyyy • HH:mm').format(enc.dischargeDateTime!)}',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
