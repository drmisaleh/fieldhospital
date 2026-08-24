import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import '../controllers/patient_controller.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../surgery/controllers/surgery_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../data/models/surgical_record.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/user_profile.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../../widgets/attachment_section.dart';
import '../../../widgets/anthropometric_trend_chart.dart';
import '../../../widgets/vitals_trend_chart.dart';
import '../../../widgets/edit_allergies_dialog.dart';
import '../../../widgets/edit_triage_dialog.dart';
import '../../../widgets/edit_anthropometrics_dialog.dart';
import '../widgets/clinical_plan_dialog.dart';

class TimelineEvent {
  final String id;
  final DateTime eventTime;
  final ClinicalService encounter;
  final bool isDischargeEvent;

  TimelineEvent({
    required this.id,
    required this.eventTime,
    required this.encounter,
    this.isDischargeEvent = false,
  });
}

Map<String, Color> getStayColors(List<TimelineEvent> events) {
  final stayColors = [
    const Color(0xFF3B82F6),
    const Color(0xFF06B6D4),
    const Color(0xFF10B981),
    const Color(0xFF6366F1),
  ];
  int colorIdx = 0;

  final Map<String, Color> eventStayColors = {};

  final admissionEncounters = events
      .map((e) => e.encounter)
      .where((enc) => enc.type == ServiceType.admission)
      .toSet();

  for (final adm in admissionEncounters) {
    final start = adm.admissionDateTime ?? adm.timestamp;
    final end =
        adm.dischargeDateTime ??
        (adm.isAdmissionScheduled == true ? null : DateTime.now());

    if (end != null) {
      final color = stayColors[colorIdx % stayColors.length];
      colorIdx++;

      for (int i = 0; i < events.length; i++) {
        final ev = events[i];
        if (ev.encounter.id == adm.id ||
            (ev.eventTime.isAfter(start) && ev.eventTime.isBefore(end)) ||
            ev.eventTime.isAtSameMomentAs(start) ||
            ev.eventTime.isAtSameMomentAs(end)) {
          if (ev.encounter.id != adm.id || adm.isAdmissionScheduled != true) {
            eventStayColors[ev.id] = color;
          }
        }
      }
    }
  }
  return eventStayColors;
}

class PatientDetailView extends StatelessWidget {
  final String? patientId;

  const PatientDetailView({super.key, this.patientId});

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final theme = Theme.of(context);

    final String? targetId =
        patientId ??
        (Get.arguments is Map ? Get.arguments['patientId'] as String? : null) ??
        patientCtrl.selectedPatient.value?.id;

    if (targetId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        patientCtrl.selectPatientById(targetId);
      });
    }

    return Obx(() {
      final patient = patientCtrl.selectedPatient.value;
      if (patient == null) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Patient Details'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.go('/patients'),
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }

      final encounters = patientCtrl.selectedPatientEncounters.isNotEmpty
          ? patientCtrl.selectedPatientEncounters
          : patientCtrl.allEncounters
                .where((e) => e.patientId == patient.id)
                .toList();

      final anthropometrics =
          patientCtrl.selectedPatientAnthropometrics.isNotEmpty
          ? patientCtrl.selectedPatientAnthropometrics
          : patientCtrl.allAnthropometrics
                .where((a) => a.patientId == patient.id)
                .toList();

      return Scaffold(
        appBar: AppBar(
          title: Text(patient.name),
          leading: IconButton(
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () {
              patientCtrl.selectedPatient.value = null;
              if (context.canPop()) {
                context.pop();
              } else {
                final routerState = GoRouterState.of(context);
                final encId = routerState.pathParameters['encounterId'];
                if (encId != null && encId.isNotEmpty) {
                  context.go('/er-portal/$encId');
                } else {
                  context.go('/patients');
                }
              }
            },
          ),
        ),
        body: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth > 900;

            if (isWide) {
              return SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left column: Profile & Vitals
                    Expanded(
                      flex: 4,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _buildDemographicsCard(context, patient),
                          const SizedBox(height: 24),
                          _buildAnthropometricsProfileCard(
                            context,
                            patient,
                            patientCtrl,
                            anthropometrics,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),

                    // Right column: Clinical Services & Timeline
                    Expanded(
                      flex: 6,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Clinical Services',
                                style: theme.textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              _buildActionBar(
                                context,
                                patientCtrl,
                                authCtrl,
                                patient,
                              ),
                            ],
                          ),
                          const SizedBox(height: 24),
                          Text(
                            'Medical Encounters Timeline',
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 16),
                          _buildTimeline(context, patient, encounters),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildDemographicsCard(context, patient),
                  const SizedBox(height: 32),
                  _buildAnthropometricsProfileCard(
                    context,
                    patient,
                    patientCtrl,
                    anthropometrics,
                  ),
                  const SizedBox(height: 32),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Clinical Services',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      _buildActionBar(context, patientCtrl, authCtrl, patient),
                    ],
                  ),
                  const SizedBox(height: 32),
                  Text(
                    'Medical Encounters Timeline',
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 20),
                  _buildTimeline(context, patient, encounters),
                ],
              ),
            );
          },
        ),
      );
    });
  }

  Widget _buildDemographicsCard(BuildContext context, Patient patient) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dobFormatted = DateFormat(
      'MMMM dd, yyyy',
    ).format(patient.dateOfBirth);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Avatar with Initials
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: patient.gender == Gender.male
                        ? [const Color(0xFF3B82F6), const Color(0xFF1D4ED8)]
                        : patient.gender == Gender.female
                        ? [const Color(0xFFEC4899), const Color(0xFFBE185D)]
                        : [const Color(0xFF8B5CF6), const Color(0xFF6D28D9)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color:
                          (patient.gender == Gender.male
                                  ? const Color(0xFF3B82F6)
                                  : patient.gender == Gender.female
                                  ? const Color(0xFFEC4899)
                                  : const Color(0xFF8B5CF6))
                              .withValues(alpha: 0.3),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    patient.name.isNotEmpty
                        ? patient.name[0].toUpperCase()
                        : 'P',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 20),
              // Name and general info
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      patient.name,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color:
                                (patient.gender == Gender.male
                                        ? const Color(0xFF3B82F6)
                                        : patient.gender == Gender.female
                                        ? const Color(0xFFEC4899)
                                        : const Color(0xFF8B5CF6))
                                    .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            patient.gender.displayName,
                            style: TextStyle(
                              color: patient.gender == Gender.male
                                  ? const Color(0xFF3B82F6)
                                  : patient.gender == Gender.female
                                  ? const Color(0xFFEC4899)
                                  : const Color(0xFF8B5CF6),
                              fontWeight: FontWeight.bold,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        Text(
                          patient.ageString,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: Colors.grey[600],
                          ),
                        ),
                        if (patient.bloodGroup != null &&
                            patient.bloodGroup!.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFFEF4444,
                              ).withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(
                                  0xFFEF4444,
                                ).withValues(alpha: 0.3),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  LucideIcons.droplet,
                                  size: 12,
                                  color: Color(0xFFEF4444),
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  'Blood Group: ${patient.bloodGroup}',
                                  style: const TextStyle(
                                    color: Color(0xFFEF4444),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () =>
                                showEditAllergiesDialog(context, patient),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: patient.hasKnownAllergies
                                    ? const Color(
                                        0xFFEF4444,
                                      ).withValues(alpha: 0.12)
                                    : Colors.grey.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: patient.hasKnownAllergies
                                      ? const Color(
                                          0xFFEF4444,
                                        ).withValues(alpha: 0.3)
                                      : Colors.grey.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    patient.hasKnownAllergies
                                        ? LucideIcons.shieldAlert
                                        : LucideIcons.shield,
                                    size: 12,
                                    color: patient.hasKnownAllergies
                                        ? const Color(0xFFEF4444)
                                        : Colors.grey[600],
                                  ),
                                  const SizedBox(width: 4),
                                  Flexible(
                                    child: Text(
                                      'Allergies: ${patient.allergiesDisplay}',
                                      style: TextStyle(
                                        color: patient.hasKnownAllergies
                                            ? const Color(0xFFEF4444)
                                            : Colors.grey[700],
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    LucideIcons.pencil,
                                    size: 10,
                                    color: patient.hasKnownAllergies
                                        ? const Color(0xFFEF4444)
                                        : Colors.grey[600],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 16),
          // Info Wrap
          Wrap(
            spacing: 32,
            runSpacing: 16,
            children: [
              _buildInfoBlock(
                context,
                LucideIcons.droplet,
                'Blood Group',
                patient.bloodGroup != null && patient.bloodGroup!.isNotEmpty
                    ? patient.bloodGroup!
                    : 'Not Recorded',
              ),
              _buildInfoBlock(
                context,
                LucideIcons.calendar,
                'Date of Birth',
                dobFormatted,
              ),
              _buildInfoBlock(
                context,
                LucideIcons.fingerprint,
                'National ID',
                patient.nationalId,
              ),
              _buildInfoBlock(
                context,
                LucideIcons.phone,
                'Contact Numbers',
                patient.phoneNumbers.isNotEmpty
                    ? patient.phoneNumbers.join(', ')
                    : 'None listed',
              ),
              _buildInfoBlock(
                context,
                LucideIcons.clock,
                'Registered On',
                DateFormat('MMM dd, yyyy • HH:mm').format(patient.createdAt),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildInfoBlock(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
    final theme = Theme.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 160),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: Colors.grey[500]),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  color: Colors.grey[500],
                  fontWeight: FontWeight.bold,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                value,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionBar(
    BuildContext context,
    PatientController patientCtrl,
    AuthController authCtrl,
    Patient patient,
  ) {
    final theme = Theme.of(context);

    return Obx(() {
      final role = authCtrl.user.value?.role;
      final List<Map<String, dynamic>> actions = [];

      if (role == UserRole.admin || role == UserRole.doctor) {
        actions.addAll([
          {
            'label': 'Log OPD Visit',
            'icon': LucideIcons.stethoscope,
            'color': const Color(0xFF0D9488),
            'action': () => context.push(
              '/patients/${patient.id}/encounters/new',
              extra: {'patientId': patient.id, 'type': ServiceType.opd},
            ),
          },
          {
            'label': 'Log ER Visit',
            'icon': LucideIcons.activity,
            'color': const Color(0xFFEF4444),
            'action': () => context.push(
              '/patients/${patient.id}/encounters/new',
              extra: {'patientId': patient.id, 'type': ServiceType.er},
            ),
          },
          {
            'label': 'Log Admission',
            'icon': LucideIcons.hotel,
            'color': const Color(0xFF3B82F6),
            'action': () => context.push(
              '/patients/${patient.id}/encounters/new',
              extra: {'patientId': patient.id, 'type': ServiceType.admission},
            ),
          },
          {
            'label': 'Log Daycare Admission',
            'icon': LucideIcons.scissors,
            'color': const Color(0xFF8B5CF6),
            'action': () => context.push(
              '/patients/${patient.id}/encounters/new',
              extra: {
                'patientId': patient.id,
                'type': ServiceType.admission,
                'isDaycare': true,
              },
            ),
          },
          {
            'label': 'Log Anthropometrics',
            'icon': LucideIcons.scale,
            'color': const Color(0xFF059669),
            'action': () =>
                _showLogAnthropometricsDialog(context, patient, patientCtrl),
          },
        ]);
      } else if (role == UserRole.nurse) {
        actions.addAll([
          {
            'label': 'Record Vitals',
            'icon': LucideIcons.thermometer,
            'color': const Color(0xFF0D9488),
            'action': () => _showVitalsForm(context, patientCtrl, patient.id),
          },
          {
            'label': 'Log Anthropometrics',
            'icon': LucideIcons.scale,
            'color': const Color(0xFF059669),
            'action': () =>
                _showLogAnthropometricsDialog(context, patient, patientCtrl),
          },
        ]);
      }

      if (actions.isEmpty) return const SizedBox.shrink();

      return PopupMenuButton<Map<String, dynamic>>(
        onSelected: (selected) {
          final action = selected['action'] as VoidCallback;
          action();
        },
        itemBuilder: (context) {
          return actions.map((act) {
            return PopupMenuItem<Map<String, dynamic>>(
              value: act,
              child: Row(
                children: [
                  Icon(
                    act['icon'] as IconData,
                    size: 18,
                    color: act['color'] as Color,
                  ),
                  const SizedBox(width: 12),
                  Text(
                    act['label'] as String,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );
          }).toList();
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary,
            borderRadius: BorderRadius.circular(10),
          ),
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.clipboardList, size: 16, color: Colors.white),
              SizedBox(width: 8),
              Text(
                'Log Clinical Service',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              SizedBox(width: 8),
              Icon(LucideIcons.chevronDown, size: 16, color: Colors.white),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildTimeline(
    BuildContext context,
    Patient patient,
    List<ClinicalService> encounters,
  ) {
    if (encounters.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: Colors.grey.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Center(
          child: Text(
            'No clinical encounters registered.',
            style: TextStyle(fontStyle: FontStyle.italic),
          ),
        ),
      );
    }

    final List<TimelineEvent> events = [];
    for (final enc in encounters) {
      if (enc.type == ServiceType.admission) {
        // 1. Main Event
        events.add(
          TimelineEvent(
            id: enc.id,
            eventTime: enc.admissionDateTime ?? enc.timestamp,
            encounter: enc,
            isDischargeEvent: false,
          ),
        );
      } else {
        // OPD and ER Visits only have a main event
        events.add(
          TimelineEvent(
            id: enc.id,
            eventTime: enc.timestamp,
            encounter: enc,
            isDischargeEvent: false,
          ),
        );
      }
    }

    events.sort((a, b) => b.eventTime.compareTo(a.eventTime));
    final stayColorsMap = getStayColors(events);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: List.generate(events.length, (index) {
        final ev = events[index];
        final isLast = index == events.length - 1;
        final Color? stayColor = stayColorsMap[ev.id];
        final Color? nextStayColor = !isLast
            ? stayColorsMap[events[index + 1].id]
            : null;

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildTimelineNode(context, ev, isLast, stayColor, nextStayColor),
              const SizedBox(width: 16),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 24.0),
                  child: _buildTimelineCard(context, patient, ev, stayColor),
                ),
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _buildTimelineNode(
    BuildContext context,
    TimelineEvent ev,
    bool isLast,
    Color? stayColor,
    Color? nextStayColor,
  ) {
    Color color = const Color(0xFF0D9488);
    IconData icon = LucideIcons.stethoscope;

    if (ev.isDischargeEvent) {
      icon = LucideIcons.doorOpen;
      color = const Color(0xFF3B82F6);
    } else {
      switch (ev.encounter.type) {
        case ServiceType.opd:
          icon = LucideIcons.stethoscope;
          color = const Color(0xFF0D9488);
          break;
        case ServiceType.er:
          icon = LucideIcons.activity;
          color = const Color(0xFFEF4444);
          break;
        case ServiceType.admission:
          if (ev.encounter.isDaycare == true) {
            icon = LucideIcons.scissors;
            color = const Color(0xFF8B5CF6);
          } else {
            icon = LucideIcons.hotel;
            color = const Color(0xFF3B82F6);
          }
          break;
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
                      width: stayColor != null && nextStayColor == stayColor
                          ? 4
                          : 2,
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

  Widget _buildTimelineCard(
    BuildContext context,
    Patient patient,
    TimelineEvent ev,
    Color? stayColor,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final role = authCtrl.user.value?.role;

    final enc = ev.encounter;
    final dateStr = DateFormat('MMM dd, yyyy • HH:mm').format(ev.eventTime);

    final surgeryCtrl = Get.find<SurgeryController>();
    final encounterSurgeries = surgeryCtrl.surgeries
        .where((s) => s.encounterId == enc.id)
        .toList();
    final activeSurgery = encounterSurgeries.firstWhereOrNull(
      (s) =>
          SurgeryStatus.fromString(s.status) == SurgeryStatus.scheduled ||
          SurgeryStatus.fromString(s.status) == SurgeryStatus.inProgress,
    );

    Color color = const Color(0xFF0D9488);
    String subtitle = '';

    if (ev.isDischargeEvent) {
      color = const Color(0xFF3B82F6);
      subtitle = 'Inpatient Discharge';
    } else {
      switch (enc.type) {
        case ServiceType.opd:
          color = const Color(0xFF0D9488);
          subtitle = (enc.clinicName != null && enc.clinicName!.isNotEmpty)
              ? 'Clinic: ${enc.clinicName}${enc.icrcId != null && enc.icrcId!.isNotEmpty ? " • ICRC ID: ${enc.icrcId}" : ""}'
              : (enc.icrcId != null && enc.icrcId!.isNotEmpty
                    ? 'ICRC ID: ${enc.icrcId}'
                    : 'Outpatient Department');
          break;
        case ServiceType.er:
          color = const Color(0xFFEF4444);
          subtitle = enc.icrcId != null && enc.icrcId!.isNotEmpty
              ? 'ICRC ID: ${enc.icrcId}'
              : 'Emergency Room';
          break;
        case ServiceType.admission:
          if (enc.isDaycare == true) {
            color = const Color(0xFF8B5CF6);
            subtitle = enc.icrcId != null && enc.icrcId!.isNotEmpty
                ? 'ICRC ID: ${enc.icrcId}'
                : 'Daycare Admission';
          } else {
            color = const Color(0xFF3B82F6);
            subtitle = enc.icrcId != null && enc.icrcId!.isNotEmpty
                ? 'ICRC ID: ${enc.icrcId}'
                : 'Inpatient Admission';
          }
          break;
      }
    }

    final routerState = GoRouterState.of(context);
    final parentEncounterId =
        routerState.pathParameters['erEncounterId'] ??
        (routerState.uri.path.contains('/patient/')
            ? routerState.pathParameters['encounterId']
            : null) ??
        routerState.uri.queryParameters['parentEncounterId'];
    final bool isParentEncounter =
        parentEncounterId != null && parentEncounterId == enc.id;

    return InkWell(
      onTap: () {
        final currentPath = GoRouterState.of(context).uri.path;
        if (currentPath.startsWith('/er-portal') &&
            currentPath.contains('/patient/')) {
          final basePath = currentPath.contains('/encounter/')
              ? currentPath.substring(0, currentPath.indexOf('/encounter/'))
              : currentPath;
          context.go(
            '$basePath/encounter/${enc.id}',
            extra: {'patient': patient, 'encounter': enc},
          );
        } else {
          context.go(
            '/encounter/${enc.id}',
            extra: {'patient': patient, 'encounter': enc},
          );
        }
      },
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
              if (stayColor != null) Container(width: 6, color: stayColor),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.05),
                        border: Border(
                          bottom: BorderSide(
                            color: color.withValues(alpha: 0.1),
                          ),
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
                                    ev.isDischargeEvent
                                        ? 'Discharge Encounter'
                                        : (enc.type == ServiceType.admission &&
                                                  enc.isDaycare == true
                                              ? 'Daycare Admission'
                                              : enc.type.displayName),
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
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
                                        onTap: () =>
                                            showEditTriageDialog(context, enc),
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: enc.triageLevel!.color
                                                .withValues(alpha: 0.18),
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                            border: Border.all(
                                              color: enc.triageLevel!.color
                                                  .withValues(alpha: 0.4),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                enc.triageLevel!.icon,
                                                size: 12,
                                                color: enc.triageLevel!.color,
                                              ),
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
                                              Icon(
                                                LucideIcons.pencil,
                                                size: 10,
                                                color: enc.triageLevel!.color,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                  if (isParentEncounter) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(
                                          0xFFEF4444,
                                        ).withValues(alpha: 0.18),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(
                                            0xFFEF4444,
                                          ).withValues(alpha: 0.4),
                                        ),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            LucideIcons.bookmarkCheck,
                                            size: 12,
                                            color: Color(0xFFEF4444),
                                          ),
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
                                  if (enc.clinicName != null &&
                                      enc.clinicName!.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(
                                          0xFF0D9488,
                                        ).withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: const Color(
                                            0xFF0D9488,
                                          ).withValues(alpha: 0.3),
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            LucideIcons.stethoscope,
                                            size: 12,
                                            color: Color(0xFF0D9488),
                                          ),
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
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                subtitle,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.grey,
                                ),
                              ),
                            ],
                          ),
                          Row(
                            children: [
                              Text(
                                dateStr,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (role == UserRole.admin ||
                                  role == UserRole.doctor)
                                PopupMenuButton<String>(
                                  icon: const Icon(
                                    LucideIcons.moreVertical,
                                    size: 16,
                                    color: Colors.grey,
                                  ),
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  onSelected: (value) {
                                    if (value == 'add_operation') {
                                      ClinicalPlanDialog.show(
                                        context,
                                        patientId: patient.id,
                                        encounterId: enc.id,
                                        patient: patient,
                                        encounter: enc,
                                        initialCategory: ActionCategory.surgery,
                                        isErEncounter:
                                            enc.type == ServiceType.er,
                                      );
                                    } else if (value == 'request_lab') {
                                      ClinicalPlanDialog.show(
                                        context,
                                        patientId: patient.id,
                                        encounterId: enc.id,
                                        patient: patient,
                                        encounter: enc,
                                        initialCategory:
                                            ActionCategory.laboratory,
                                        isErEncounter:
                                            enc.type == ServiceType.er,
                                      );
                                    } else if (value == 'request_radiology') {
                                      ClinicalPlanDialog.show(
                                        context,
                                        patientId: patient.id,
                                        encounterId: enc.id,
                                        patient: patient,
                                        encounter: enc,
                                        initialCategory:
                                            ActionCategory.radiology,
                                        isErEncounter:
                                            enc.type == ServiceType.er,
                                      );
                                    } else if (value == 'log_vitals') {
                                      context.go(
                                        '/encounters/${enc.id}/vital',
                                        extra: {
                                          'patient': patient,
                                          'encounter': enc,
                                          'existingVital': null,
                                        },
                                      );
                                    } else if (value == 'log_anthropometrics') {
                                      _showLogAnthropometricsDialog(
                                        context,
                                        patient,
                                        patientCtrl,
                                        encounterId: enc.id,
                                      );
                                    }
                                  },
                                  itemBuilder: (BuildContext context) {
                                    return [
                                      if (enc.type == ServiceType.admission)
                                        const PopupMenuItem<String>(
                                          value: 'add_operation',
                                          child: Row(
                                            children: [
                                              Icon(
                                                LucideIcons.scissors,
                                                size: 14,
                                                color: Colors.grey,
                                              ),
                                              SizedBox(width: 8),
                                              Text(
                                                'Add Operation',
                                                style: TextStyle(fontSize: 13),
                                              ),
                                            ],
                                          ),
                                        ),
                                      const PopupMenuItem<String>(
                                        value: 'request_lab',
                                        child: Row(
                                          children: [
                                            Icon(
                                              LucideIcons.beaker,
                                              size: 14,
                                              color: Colors.grey,
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              'Request Lab',
                                              style: TextStyle(fontSize: 13),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const PopupMenuItem<String>(
                                        value: 'request_radiology',
                                        child: Row(
                                          children: [
                                            Icon(
                                              LucideIcons.eye,
                                              size: 14,
                                              color: Colors.grey,
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              'Request Radiology',
                                              style: TextStyle(fontSize: 13),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const PopupMenuItem<String>(
                                        value: 'log_vitals',
                                        child: Row(
                                          children: [
                                            Icon(
                                              LucideIcons.heart,
                                              size: 14,
                                              color: Colors.grey,
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              'Log Vital Data',
                                              style: TextStyle(fontSize: 13),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const PopupMenuItem<String>(
                                        value: 'log_anthropometrics',
                                        child: Row(
                                          children: [
                                            Icon(
                                              LucideIcons.scale,
                                              size: 14,
                                              color: Colors.grey,
                                            ),
                                            SizedBox(width: 8),
                                            Text(
                                              'Log Anthropometrics',
                                              style: TextStyle(fontSize: 13),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ];
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Created By: ${authCtrl.getUserName(enc.createdBy)}',
                                    style: theme.textTheme.bodyMedium?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: isDark
                                          ? Colors.white70
                                          : Colors.black87,
                                    ),
                                  ),
                                  if (enc.icrcId != null &&
                                      enc.icrcId!.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.grey.withValues(
                                          alpha: 0.1,
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: Colors.grey.withValues(
                                            alpha: 0.2,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        'ICRC ID: ${enc.icrcId}',
                                        style: const TextStyle(
                                          fontSize: 10,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.grey,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),

                              if (!ev.isDischargeEvent &&
                                  (enc.type == ServiceType.admission ||
                                      enc.type == ServiceType.er ||
                                      enc.type == ServiceType.opd) &&
                                  (role == UserRole.admin ||
                                      role == UserRole.doctor)) ...[
                                if (enc.isAdmissionScheduled == true &&
                                    enc.isNoShow != true) ...[
                                  ElevatedButton.icon(
                                    icon: const Icon(
                                      LucideIcons.userCheck,
                                      size: 14,
                                    ),
                                    label: const Text(
                                      'Checked in',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: const Color(0xFF10B981),
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                    onPressed: () => context.push(
                                      '/patients/${patient.id}/encounters/new',
                                      extra: {
                                        'patientId': patient.id,
                                        'type': enc.type,
                                        'existingEncounter': enc,
                                      },
                                    ),
                                  ),
                                ] else if (enc.dischargeDateTime == null) ...[
                                  if (enc.type != ServiceType.er &&
                                      enc.type != ServiceType.opd) ...[
                                    if (activeSurgery != null) ...[
                                      ElevatedButton.icon(
                                        icon: const Icon(
                                          LucideIcons.checkSquare,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'Complete Surgery',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFF10B981,
                                          ),
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                        ),
                                        onPressed: () =>
                                            _showCompleteSurgeryDialog(
                                              context,
                                              activeSurgery,
                                            ),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    if (activeSurgery == null) ...[
                                      ElevatedButton.icon(
                                        icon: const Icon(
                                          LucideIcons.scissors,
                                          size: 14,
                                        ),
                                        label: const Text(
                                          'Schedule Surgery',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(
                                            0xFF8B5CF6,
                                          ),
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                        ),
                                        onPressed: () {
                                          final activeDiagNames = patientCtrl.selectedEncounterClinicalEntries
                                              .where((e) => e.type == ClinicalEntryType.diagnosis && e.diagnosis != null)
                                              .map((e) => e.diagnosis!.diagnosisName)
                                              .toList();
                                          ClinicalPlanDialog.show(
                                            context,
                                            patientId: patient.id,
                                            encounterId: enc.id,
                                            patient: patient,
                                            encounter: enc,
                                            activeDiagnoses: activeDiagNames,
                                            isErEncounter: enc.type == ServiceType.er,
                                            initialCategory: ActionCategory.surgery,
                                          );
                                        },
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                  ],
                                  if (enc.type != ServiceType.er) ...[
                                    ElevatedButton.icon(
                                      icon: const Icon(
                                        LucideIcons.doorOpen,
                                        size: 14,
                                      ),
                                      label: Text(
                                        enc.type == ServiceType.opd
                                            ? 'Complete Visit'
                                            : 'Discharge Patient',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: const Color(
                                          0xFF3B82F6,
                                        ),
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 8,
                                        ),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                      ),
                                      onPressed: () => _showDischargeDialog(
                                        context,
                                        patientCtrl,
                                        enc,
                                        patient.id,
                                      ),
                                    ),
                                  ],
                                ],
                              ],
                            ],
                          ),
                          const SizedBox(height: 12),

                          if (enc.type == ServiceType.admission) ...[
                            Row(
                              children: [
                                _buildMiniBadge(
                                  enc.isAdmissionScheduled == true
                                      ? LucideIcons.calendarCheck
                                      : (enc.isDaycare == true
                                            ? LucideIcons.scissors
                                            : LucideIcons.home),
                                  enc.isAdmissionScheduled == true
                                      ? 'Scheduled'
                                      : (enc.isDaycare == true
                                            ? 'Daycare Admission'
                                            : () {
                                                final ward = patientCtrl.wards
                                                    .firstWhereOrNull(
                                                      (w) =>
                                                          w.id ==
                                                          enc.wardNumber,
                                                    );
                                                return 'Ward: ${ward?.code ?? enc.wardNumber ?? "N/A"}';
                                              }()),
                                  const Color(0xFF3B82F6),
                                ),
                                if (enc.isAdmissionScheduled != true &&
                                    enc.isDaycare != true) ...[
                                  const SizedBox(width: 8),
                                  _buildMiniBadge(
                                    LucideIcons.bed,
                                    'Bed: ${enc.bedNumber ?? "N/A"}',
                                    const Color(0xFF3B82F6),
                                  ),
                                ],
                                if (enc.dischargeDateTime != null) ...[
                                  const SizedBox(width: 8),
                                  _buildMiniBadge(
                                    LucideIcons.doorOpen,
                                    'Discharged',
                                    const Color(0xFFEF4444),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (enc.admissionDateTime != null)
                              _timelineDetailField(
                                'Date',
                                DateFormat(
                                  'MMM dd, yyyy HH:mm',
                                ).format(enc.admissionDateTime!),
                              ),

                            if (enc.dischargeDateTime != null) ...[
                              const SizedBox(height: 16),
                              const Divider(),
                              const SizedBox(height: 12),
                              Text(
                                'Discharge Details',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFFEF4444),
                                ),
                              ),
                              const SizedBox(height: 8),
                              _timelineDetailField(
                                'Discharge Date',
                                DateFormat(
                                  'MMM dd, yyyy HH:mm',
                                ).format(enc.dischargeDateTime!),
                              ),
                            ],
                          ] else ...[
                            // OPD / ER details
                            if (enc.type == ServiceType.opd &&
                                enc.isAdmissionScheduled == true) ...[
                              // Pending OPD appointment — show booking badge
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(
                                        0xFFF59E0B,
                                      ).withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(
                                          0xFFF59E0B,
                                        ).withValues(alpha: 0.4),
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          LucideIcons.calendarClock,
                                          size: 12,
                                          color: Color(0xFFF59E0B),
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'Pending OPD Appointment',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFFF59E0B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'Scheduled for: ${DateFormat('EEEE, MMM dd, yyyy').format(enc.timestamp)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                            ],

                            if (enc.type == ServiceType.er &&
                                enc.dischargeDateTime != null) ...[
                              const SizedBox(height: 12),
                              const Divider(),
                              const SizedBox(height: 8),
                              (() {
                                // Determine disposition display from stored dischargeType (with legacy fallback)
                                String disposition;
                                Color dispColor;
                                IconData dispIcon;

                                final followUp = patientCtrl
                                    .selectedPatientEncounters
                                    .firstWhereOrNull(
                                      (e) => e.parentEncounterId == enc.id,
                                    );
                                final dt = enc.dischargeType;
                                if (dt != null) {
                                  switch (dt) {
                                    case DischargeType.referToHospital:
                                      disposition =
                                          enc.referredHospitalName != null &&
                                              enc
                                                  .referredHospitalName!
                                                  .isNotEmpty
                                          ? 'Referred to ${enc.referredHospitalName}'
                                          : dt.displayName;
                                      dispColor = const Color(0xFFD97706);
                                      dispIcon = LucideIcons.landmark;
                                    case DischargeType.scheduleOpd:
                                      disposition = dt.displayName;
                                      dispColor = const Color(0xFF0D9488);
                                      dispIcon = LucideIcons.clipboardList;
                                    case DischargeType.scheduledAdmission:
                                    case DischargeType.proceededToAdmission:
                                      if (followUp?.isDaycare == true) {
                                        disposition =
                                            followUp?.isAdmissionScheduled ==
                                                true
                                            ? 'Daycare Admission Scheduled'
                                            : 'Daycare Admission';
                                        dispColor = const Color(0xFF8B5CF6);
                                        dispIcon = LucideIcons.scissors;
                                      } else {
                                        disposition = dt.displayName;
                                        dispColor = const Color(0xFF3B82F6);
                                        dispIcon = LucideIcons.hotel;
                                      }
                                    case DischargeType.dischargeHome:
                                      disposition = dt.displayName;
                                      dispColor = const Color(0xFF10B981);
                                      dispIcon = LucideIcons.home;
                                  }
                                } else {
                                  // Legacy fallback: infer from referredHospitalName / follow-up
                                  if (enc.referredHospitalName != null &&
                                      enc.referredHospitalName!.isNotEmpty) {
                                    disposition =
                                        'Referred to ${enc.referredHospitalName}';
                                    dispColor = const Color(0xFFD97706);
                                    dispIcon = LucideIcons.landmark;
                                  } else if (followUp?.type ==
                                      ServiceType.opd) {
                                    disposition = 'OPD Follow-up Scheduled';
                                    dispColor = const Color(0xFF0D9488);
                                    dispIcon = LucideIcons.clipboardList;
                                  } else if (followUp?.type ==
                                      ServiceType.admission) {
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

                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        _buildMiniBadge(
                                          dispIcon,
                                          disposition,
                                          dispColor,
                                        ),
                                        const Spacer(),
                                        if (role == UserRole.admin)
                                          Tooltip(
                                            message: 'Cancel Visit End (Admin)',
                                            child: TextButton.icon(
                                              icon: const Icon(
                                                LucideIcons.undo2,
                                                size: 13,
                                                color: Color(0xFFEF4444),
                                              ),
                                              label: const Text(
                                                'Cancel End',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: Color(0xFFEF4444),
                                                ),
                                              ),
                                              style: TextButton.styleFrom(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 8,
                                                      vertical: 4,
                                                    ),
                                              ),
                                              onPressed: () => _cancelVisitEnd(
                                                context,
                                                patientCtrl,
                                                enc,
                                              ),
                                            ),
                                          ),
                                        if (role == UserRole.admin ||
                                            role == UserRole.doctor)
                                          TextButton.icon(
                                            icon: const Icon(
                                              LucideIcons.pencil,
                                              size: 13,
                                            ),
                                            label: const Text(
                                              'Edit Disposition',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                            style: TextButton.styleFrom(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 4,
                                                  ),
                                            ),
                                            onPressed: () => context.push(
                                              '/er-end-visit/${enc.id}',
                                              extra: {
                                                'encounter': enc,
                                                'patientId': patient.id,
                                                'isEditing': true,
                                              },
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),

                                    _timelineDetailField(
                                      'Discharged At',
                                      DateFormat(
                                        'MMM dd, yyyy HH:mm',
                                      ).format(enc.dischargeDateTime!),
                                    ),
                                  ],
                                );
                              })(),
                            ],
                            if (enc.type == ServiceType.opd &&
                                enc.dischargeDateTime != null) ...[
                              const SizedBox(height: 12),
                              const Divider(),
                              const SizedBox(height: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      _buildMiniBadge(
                                        LucideIcons.checkCircle2,
                                        'Completed Visit',
                                        const Color(0xFF10B981),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),

                                  _timelineDetailField(
                                    'Completed At',
                                    DateFormat(
                                      'MMM dd, yyyy HH:mm',
                                    ).format(enc.dischargeDateTime!),
                                  ),
                                ],
                              ),
                            ],
                          ],
                          _buildEncounterTimelineLog(
                            context,
                            enc,
                            encounterSurgeries,
                            isDark,
                          ),

                          // Linked Child Encounters
                          if (!ev.isDischargeEvent) ...[
                            (() {
                              final allEncounters =
                                  patientCtrl.selectedPatientEncounters;
                              final linkedChildren = allEncounters
                                  .where((e) => e.parentEncounterId == enc.id)
                                  .toList();

                              if (linkedChildren.isNotEmpty) {
                                return Padding(
                                  padding: const EdgeInsets.only(top: 12.0),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Linked Procedures / Admissions:',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.grey,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: linkedChildren.map((child) {
                                          IconData childIcon =
                                              LucideIcons.activity;
                                          Color childColor = Colors.grey;
                                          String childLabel =
                                              child.type.displayName;

                                          if (child.type ==
                                              ServiceType.admission) {
                                            if (child.isDaycare == true) {
                                              childIcon = LucideIcons.scissors;
                                              childColor = const Color(
                                                0xFF8B5CF6,
                                              );
                                              childLabel = 'Daycare Admission';
                                            } else {
                                              childIcon = LucideIcons.hotel;
                                              childColor = const Color(
                                                0xFF3B82F6,
                                              );
                                              childLabel =
                                                  (child.isAdmissionScheduled ==
                                                      true
                                                  ? 'Scheduled Admission'
                                                  : 'Active Admission');
                                            }
                                          }
                                          return Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: childColor.withValues(
                                                alpha: 0.1,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: childColor.withValues(
                                                  alpha: 0.2,
                                                ),
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  childIcon,
                                                  color: childColor,
                                                  size: 12,
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  childLabel,
                                                  style: TextStyle(
                                                    color: childColor,
                                                    fontSize: 10,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ),
                                );
                              }
                              return const SizedBox.shrink();
                            })(),
                          ],

                          // Action triggers to spawn child encounters
                          if (role == UserRole.admin ||
                              role == UserRole.doctor) ...[
                            const SizedBox(height: 12),
                            const Divider(height: 1),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                if (enc.type == ServiceType.admission &&
                                    enc.dischargeDateTime != null) ...[
                                  TextButton.icon(
                                    icon: const Icon(
                                      LucideIcons.scissors,
                                      size: 12,
                                    ),
                                    label: const Text(
                                      'Book Daycare Admission',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF8B5CF6),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () => context.push(
                                      '/patients/${patient.id}/encounters/new',
                                      extra: {
                                        'patientId': patient.id,
                                        'type': ServiceType.admission,
                                        'isDaycare': true,
                                        'parentEncounterId': null,
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton.icon(
                                    icon: const Icon(
                                      LucideIcons.pencil,
                                      size: 12,
                                    ),
                                    label: const Text(
                                      'Edit Discharge Notes',
                                      style: TextStyle(fontSize: 11),
                                    ),
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF0F766E),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      minimumSize: Size.zero,
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    onPressed: () => _showDischargeDialog(
                                      context,
                                      patientCtrl,
                                      enc,
                                      patient.id,
                                    ),
                                  ),
                                ] else ...[
                                  if (enc.type == ServiceType.er) ...[
                                    if (enc.dischargeDateTime == null) ...[
                                      TextButton.icon(
                                        icon: const Icon(
                                          LucideIcons.doorOpen,
                                          size: 12,
                                        ),
                                        label: const Text(
                                          'End Visit',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                        style: TextButton.styleFrom(
                                          foregroundColor: const Color(
                                            0xFFEF4444,
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 4,
                                          ),
                                          minimumSize: Size.zero,
                                          tapTargetSize:
                                              MaterialTapTargetSize.shrinkWrap,
                                        ),
                                        onPressed: () => context.push(
                                          '/er-end-visit/${enc.id}',
                                          extra: {
                                            'encounter': enc,
                                            'patientId': patient.id,
                                          },
                                        ),
                                      ),
                                    ],
                                  ] else if (enc.type == ServiceType.opd) ...[
                                    TextButton.icon(
                                      icon: const Icon(
                                        LucideIcons.scissors,
                                        size: 12,
                                      ),
                                      label: const Text(
                                        'Book Daycare Admission',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(
                                          0xFF8B5CF6,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () => context.push(
                                        '/patients/${patient.id}/encounters/new',
                                        extra: {
                                          'patientId': patient.id,
                                          'type': ServiceType.admission,
                                          'isDaycare': true,
                                          'parentEncounterId': enc.id,
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    TextButton.icon(
                                      icon: const Icon(
                                        LucideIcons.hotel,
                                        size: 12,
                                      ),
                                      label: const Text(
                                        'Admit Patient',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(
                                          0xFF3B82F6,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () => context.push(
                                        '/patients/${patient.id}/encounters/new',
                                        extra: {
                                          'patientId': patient.id,
                                          'type': ServiceType.admission,
                                          'parentEncounterId': enc.id,
                                          'isAdmissionScheduled': false,
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    TextButton.icon(
                                      icon: const Icon(
                                        LucideIcons.calendarRange,
                                        size: 12,
                                      ),
                                      label: const Text(
                                        'Schedule Admission',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: const Color(
                                          0xFF3B82F6,
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 4,
                                        ),
                                        minimumSize: Size.zero,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      onPressed: () => context.push(
                                        '/patients/${patient.id}/encounters/new',
                                        extra: {
                                          'patientId': patient.id,
                                          'type': ServiceType.admission,
                                          'parentEncounterId': enc.id,
                                          'isAdmissionScheduled': true,
                                        },
                                      ),
                                    ),
                                  ],
                                ],
                                const Spacer(),
                                TextButton.icon(
                                  icon: const Icon(
                                    LucideIcons.pencil,
                                    size: 12,
                                  ),
                                  label: const Text(
                                    'Edit',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFF0F766E),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () => context.push(
                                    '/patients/${patient.id}/encounters/new',
                                    extra: {
                                      'patientId': patient.id,
                                      'type': enc.type,
                                      'existingEncounter': enc,
                                    },
                                  ),
                                ),
                                const SizedBox(width: 8),
                                TextButton.icon(
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    size: 12,
                                  ),
                                  label: const Text(
                                    'Delete',
                                    style: TextStyle(fontSize: 11),
                                  ),
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFFBE123C),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    minimumSize: Size.zero,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  onPressed: () => _confirmDeleteEncounter(
                                    context,
                                    patientCtrl,
                                    enc.id,
                                  ),
                                ),
                              ],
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

  Widget _buildMiniBadge(IconData icon, String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }

  Widget _timelineDetailField(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label.toUpperCase(),
            style: const TextStyle(
              fontSize: 9,
              color: Colors.grey,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(value, style: const TextStyle(fontSize: 14, height: 1.3)),
        ],
      ),
    );
  }

  Widget _vitalChip(String label, String val) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0D9488).withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: const Color(0xFF0D9488).withValues(alpha: 0.12),
        ),
      ),
      child: Text(
        '$label: $val',
        style: const TextStyle(
          fontSize: 12,
          color: Color(0xFF0D9488),
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  void _showVitalsForm(
    BuildContext context,
    PatientController patientCtrl,
    String patientId,
  ) {
    final patient = patientCtrl.selectedPatient.value;
    if (patient == null) return;

    final enc =
        patientCtrl.selectedPatientEncounters.firstWhereOrNull((e) => true) ??
        ClinicalService(
          id: '',
          patientId: patientId,
          type: ServiceType.opd,
          timestamp: DateTime.now(),
          createdBy: Get.find<AuthController>().user.value?.name ?? 'Nurse',
        );

    context.go(
      '/encounters/${enc.id}/vital',
      extra: {'patient': patient, 'encounter': enc, 'existingVital': null},
    );
  }

  void _confirmDeleteEncounter(
    BuildContext context,
    PatientController patientCtrl,
    String encounterId,
  ) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete Encounter'),
          content: const Text(
            'Are you sure you want to delete this clinical encounter? This action cannot be undone and will remove all associated logs.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFEF4444),
                foregroundColor: Colors.white,
              ),
              onPressed: () async {
                Navigator.pop(context);
                await patientCtrl.deleteEncounter(encounterId);
              },
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
  }

  void _showDischargeDialog(
    BuildContext context,
    PatientController patientCtrl,
    ClinicalService enc,
    String patientId,
  ) {
    final formKey = GlobalKey<FormState>();
    final summaryCtrl = TextEditingController();
    bool shouldBookSurgery = false;
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Discharge Patient'),
              content: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextFormField(
                      controller: summaryCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Discharge Summary & Instructions *',
                        border: OutlineInputBorder(),
                      ),
                      maxLines: 4,
                      validator: (val) =>
                          val == null || val.isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      title: const Text(
                        'Book Daycare / Elective Surgery Admission',
                      ),
                      subtitle: const Text(
                        'Creates a new Daycare/Admission encounter for surgery scheduling.',
                      ),
                      value: shouldBookSurgery,
                      onChanged: isSaving
                          ? null
                          : (val) {
                              setState(() {
                                shouldBookSurgery = val ?? false;
                              });
                            },
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (formKey.currentState!.validate()) {
                            setState(() => isSaving = true);
                            try {
                              final updated = enc.copyWith(
                                dischargeDateTime:
                                    enc.dischargeDateTime ?? DateTime.now(),
                              );
                              await patientCtrl.updateEncounter(updated);
                              if (summaryCtrl.text.trim().isNotEmpty) {
                                final summaryEntry = ClinicalEntry(
                                  id: '',
                                  encounterId: enc.id,
                                  patientId: patientId,
                                  type: ClinicalEntryType.genericNote,
                                  authorId: Get.isRegistered<AuthController>()
                                      ? (Get.find<AuthController>()
                                                .user
                                                .value
                                                ?.uid ??
                                            '')
                                      : '',
                                  authorName: Get.isRegistered<AuthController>()
                                      ? (Get.find<AuthController>()
                                                .user
                                                .value
                                                ?.name ??
                                            'Unknown')
                                      : 'Unknown',
                                  authorRole: 'Provider',
                                  createdAt: DateTime.now(),
                                  genericNote: GenericNoteData(
                                    title: 'Discharge Summary',
                                    content: summaryCtrl.text.trim(),
                                    category: 'Discharge Summary',
                                  ),
                                );
                                await patientCtrl.addClinicalEntry(
                                  summaryEntry,
                                );
                              }
                              if (context.mounted) {
                                Navigator.pop(context);
                              }

                              if (shouldBookSurgery && context.mounted) {
                                context.push(
                                  '/patients/$patientId/encounters/new',
                                  extra: {
                                    'patientId': patientId,
                                    'type': ServiceType.admission,
                                    'isDaycare': true,
                                    'parentEncounterId': null,
                                  },
                                );
                              }
                            } finally {
                              if (context.mounted) {
                                setState(() => isSaving = false);
                              }
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Discharge Patient'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showCompleteSurgeryDialog(
    BuildContext context,
    SurgeryActionOrder surgery,
  ) {
    final formKey = GlobalKey<FormState>();
    final anesthesiologistCtrl = TextEditingController(
      text: surgery.effectiveAnesthesiaDoctor,
    );
    final anesthesiaTypeCtrl = TextEditingController(
      text: surgery.anesthesiaType,
    );
    final postOpDiagCtrl = TextEditingController(text: surgery.postOpDiagnosis);
    final descriptionCtrl = TextEditingController(
      text: surgery.procedureDescription,
    );
    final notesCtrl = TextEditingController(text: surgery.surgicalNotes);
    List<String> attachments = List<String>.from(surgery.attachments);
    bool isSaving = false;

    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setState) {
            return AlertDialog(
              title: const Text('Complete Surgical Record'),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: anesthesiologistCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Anesthesiologist Name',
                        ),
                        validator: (val) =>
                            val == null || val.isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: anesthesiaTypeCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Anesthesia Type (e.g., General, Local)',
                        ),
                        validator: (val) =>
                            val == null || val.isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: postOpDiagCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Post-Op Diagnosis',
                        ),
                        validator: (val) =>
                            val == null || val.isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: descriptionCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Procedure Description',
                        ),
                        maxLines: 2,
                        validator: (val) =>
                            val == null || val.isEmpty ? 'Required' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: notesCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Surgical Notes',
                        ),
                        maxLines: 2,
                      ),
                      const SizedBox(height: 16),
                      AttachmentSection(
                        attachments: attachments,
                        title: 'Surgical Attachments & Reports',
                        onAttachmentsChanged: (urls) => attachments = urls,
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (formKey.currentState!.validate()) {
                            setState(() => isSaving = true);
                            try {
                              final surgeryCtrl = Get.find<SurgeryController>();
                              await surgeryCtrl.completeSurgery(
                                surgery,
                                anesthesiologist: anesthesiologistCtrl.text
                                    .trim(),
                                anesthesiaType: anesthesiaTypeCtrl.text.trim(),
                                postOpDiagnosis: postOpDiagCtrl.text.trim(),
                                procedureDescription: descriptionCtrl.text
                                    .trim(),
                                surgicalNotes: notesCtrl.text.trim(),
                                attachments: attachments,
                              );
                              if (context.mounted) {
                                Navigator.pop(context);
                              }
                            } finally {
                              if (context.mounted) {
                                setState(() => isSaving = false);
                              }
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('Save Post-Op'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  String _getRoomDisplayName(String? room) {
    if (room == null || room.isEmpty) return 'N/A';
    final surgeryCtrl = Get.find<SurgeryController>();
    final ot = surgeryCtrl.operationTheaters.firstWhereOrNull(
      (o) => o.id == room,
    );
    return ot != null ? '${ot.name} (${ot.code})' : room;
  }

  Widget _buildEncounterTimelineLog(
    BuildContext context,
    ClinicalService enc,
    List<SurgeryActionOrder> encounterSurgeries,
    bool isDark,
  ) {
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final List<EncounterSubEvent> subEvents = [];

    // Operations
    for (final s in encounterSurgeries) {
      final statusText =
          SurgeryStatus.fromString(s.status) == SurgeryStatus.completed
          ? 'Completed • Anesthesia: ${s.anesthesiaType ?? "N/A"} • Surgeon: ${s.surgeonName}'
          : 'Scheduled • Target Room: ${_getRoomDisplayName(s.operatingRoom)} • Surgeon: ${s.surgeonName}';
      subEvents.add(
        EncounterSubEvent(
          timestamp: s.scheduledDateTime,
          title: 'Surgery: ${s.operationName}',
          details:
              '$statusText${s.procedureDescription != null && s.procedureDescription!.isNotEmpty ? '\nProcedure: ${s.procedureDescription}' : ''}${s.surgicalNotes != null && s.surgicalNotes!.isNotEmpty ? '\nNotes: ${s.surgicalNotes}' : ''}',
          icon: LucideIcons.scissors,
          color: const Color(0xFF8B5CF6),
          surgery: s,
        ),
      );
    }

    // Labs
    final labRequests = patientCtrl.allLabRequests.where(
      (l) => l.encounterId == enc.id,
    );
    for (final lab in labRequests) {
      final statusText = lab.isCompleted ? 'Completed' : 'Pending';
      final List<String> resultsList = [];
      for (final test in lab.tests) {
        if (lab.testResults.containsKey(test)) {
          resultsList.add('$test: ${lab.testResults[test]}');
        } else {
          resultsList.add(test);
        }
      }
      final detailsText =
          'Tests: ${resultsList.join(", ")}\nStatus: $statusText${lab.result != null ? '\nFindings: ${lab.result}' : ''}${lab.technicianNotes != null ? '\nNotes: ${lab.technicianNotes}' : ''}';
      subEvents.add(
        EncounterSubEvent(
          timestamp: lab.timestamp,
          title: 'Lab Request',
          details: detailsText,
          icon: LucideIcons.beaker,
          color: const Color(0xFF0D9488),
          labRequest: lab,
        ),
      );
    }

    // Radiology
    final radiologyRequests = patientCtrl.allRadiologyRequests.where(
      (r) => r.encounterId == enc.id,
    );
    for (final rad in radiologyRequests) {
      final statusText = rad.isCompleted ? 'Completed' : 'Pending';
      final detailsText =
          'Imaging: ${rad.tests.join(", ")}\nStatus: $statusText${rad.result != null ? '\nFindings: ${rad.result}' : ''}${rad.technicianNotes != null ? '\nNotes: ${rad.technicianNotes}' : ''}';
      subEvents.add(
        EncounterSubEvent(
          timestamp: rad.timestamp,
          title: 'Radiology Request',
          details: detailsText,
          icon: LucideIcons.fileSearch,
          color: const Color(0xFF3B82F6),
          radiologyRequest: rad,
        ),
      );
    }

    // Vitals
    final encVitals = patientCtrl.selectedPatientVitals
        .where((v) => v.encounterId == enc.id)
        .toList();
    for (final v in encVitals) {
      final List<String> parts = [];
      final vitalTakenBy = (v.createdBy != null || v.takenBy != null)
          ? authCtrl.getUserName(v.createdBy ?? v.takenBy)
          : null;
      if (vitalTakenBy != null && vitalTakenBy.isNotEmpty) {
        parts.add('By: $vitalTakenBy');
      }
      if (v.bloodPressure != null) parts.add('BP: ${v.bloodPressure}');
      if (v.heartRate != null) parts.add('HR: ${v.heartRate} bpm');
      if (v.temperature != null) parts.add('Temp: ${v.temperature}°C');
      if (v.respiratoryRate != null) parts.add('RR: ${v.respiratoryRate} bpm');
      if (v.spo2 != null) {
        String spo2Str = 'SpO2: ${v.spo2}%';
        if (v.oxygenSource != null && v.oxygenSource!.isNotEmpty) {
          spo2Str += ' (${v.oxygenSource}';
          if (v.oxygenFlowRate != null) spo2Str += ' @ ${v.oxygenFlowRate}L/m';
          spo2Str += ')';
        }
        parts.add(spo2Str);
      }
      if (v.respiratoryDistress != null && v.respiratoryDistress != 'none') {
        parts.add('Resp Distress: ${v.respiratoryDistress!.capitalizeFirst}');
      }
      if (v.capillaryRefill != null) {
        parts.add('Cap Refill: ${v.capillaryRefill}');
      }
      if (v.consciousLevel != null) {
        parts.add('AVPU: ${v.consciousLevel!.toUpperCase()}');
      }
      if (v.bloodGlucoseLevel != null) {
        parts.add('Glucose: ${v.bloodGlucoseLevel} mg/dL');
      }
      if (v.urineOutput != null) parts.add('Urine: ${v.urineOutput} mL');
      if (v.painLevel != null) parts.add('Pain: ${v.painLevel}/10');
      if (parts.isNotEmpty) {
        subEvents.add(
          EncounterSubEvent(
            timestamp: v.timestamp,
            title: vitalTakenBy != null
                ? 'Vitals Logged (by $vitalTakenBy)'
                : 'Vitals Logged',
            details: parts.join(' • '),
            icon: LucideIcons.heart,
            color: const Color(0xFFEF4444),
            vitalEntry: v,
          ),
        );
      }
    }

    if (subEvents.isEmpty && encVitals.isEmpty) {
      return const SizedBox.shrink();
    }

    // Sort: most recent on top (descending)
    subEvents.sort((a, b) => b.timestamp.compareTo(a.timestamp));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (encVitals.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Divider(),
          const SizedBox(height: 12),
          VitalsTrendChart(vitals: encVitals),
        ],
        const SizedBox(height: 16),
        const Divider(),
        const SizedBox(height: 12),
        const Text(
          'Encounter Log & History',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: Colors.grey,
          ),
        ),
        const SizedBox(height: 12),
        Column(
          children: subEvents.map((ev) {
            final timeStr = DateFormat('MMM dd, HH:mm').format(ev.timestamp);
            bool isHovered = false;
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              child: StatefulBuilder(
                builder: (context, setState) {
                  return Material(
                    color: isHovered
                        ? ev.color.withValues(alpha: isDark ? 0.25 : 0.1)
                        : ev.color.withValues(alpha: isDark ? 0.15 : 0.05),
                    borderRadius: BorderRadius.circular(8),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        final p = patientCtrl.selectedPatient.value!;
                        if (ev.surgery != null) {
                          final activeDiagNames = patientCtrl.selectedEncounterClinicalEntries
                              .where((e) => e.type == ClinicalEntryType.diagnosis && e.diagnosis != null)
                              .map((e) => e.diagnosis!.diagnosisName)
                              .toList();
                          ClinicalPlanDialog.show(
                            context,
                            patientId: p.id,
                            encounterId: enc.id,
                            patient: p,
                            encounter: enc,
                            activeDiagnoses: activeDiagNames,
                            isErEncounter: enc.type == ServiceType.er,
                            initialCategory: ActionCategory.surgery,
                          );
                        } else if (ev.labRequest != null) {
                          context.push(
                            '/lab-portal/${ev.labRequest!.id}',
                            extra: {
                              'patient': p,
                              'encounter': enc,
                              'existingRequest': ev.labRequest,
                              'isRequestingMode': false,
                            },
                          );
                        } else if (ev.radiologyRequest != null) {
                          context.push(
                            '/radiology-portal/${ev.radiologyRequest!.id}',
                            extra: {
                              'patient': p,
                              'encounter': enc,
                              'existingRequest': ev.radiologyRequest,
                              'isRequestingMode': false,
                            },
                          );
                        } else if (ev.vitalEntry != null) {
                          context.go(
                            '/encounters/${enc.id}/vital',
                            extra: {
                              'patient': p,
                              'encounter': enc,
                              'existingVital': ev.vitalEntry,
                            },
                          );
                        }
                      },
                      onHover: (val) {
                        setState(() {
                          isHovered = val;
                        });
                      },
                      hoverColor: ev.color.withValues(alpha: 0.1),
                      splashColor: ev.color.withValues(alpha: 0.15),
                      child: Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: isHovered
                                ? ev.color
                                : ev.color.withValues(
                                    alpha: isDark ? 0.25 : 0.15,
                                  ),
                            width: isHovered ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: ev.color.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(ev.icon, size: 14, color: ev.color),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            ev.title,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: ev.color,
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Icon(
                                            LucideIcons.pencil,
                                            size: 10,
                                            color: ev.color.withValues(
                                              alpha: 0.6,
                                            ),
                                          ),
                                        ],
                                      ),
                                      Text(
                                        timeStr,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          color: Colors.grey,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    ev.details,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: isDark
                                          ? Colors.white70
                                          : Colors.black87,
                                      height: 1.3,
                                    ),
                                  ),
                                  if (ev.attachments.isNotEmpty) ...[
                                    const SizedBox(height: 8),
                                    AttachmentSection(
                                      attachments: ev.attachments,
                                      isEditable: false,
                                      title: 'Attachments & Scans',
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          }).toList(),
        ),
      ],
    );
  }

  /// Admin-only: reverses a completed ER visit end — clears discharge fields
  /// and removes any linked follow-up encounters created at disposition time.
  Future<void> _cancelVisitEnd(
    BuildContext context,
    PatientController patientCtrl,
    ClinicalService enc,
  ) async {
    debugPrint("test");
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.undo2, size: 18, color: Color(0xFFEF4444)),
            SizedBox(width: 10),
            Text('Cancel Visit End'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEF4444).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.25),
                ),
              ),
              child: const Row(
                children: [
                  Icon(
                    LucideIcons.alertTriangle,
                    size: 16,
                    color: Color(0xFFEF4444),
                  ),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'This will revert the visit to "In Progress" and delete any follow-up encounters created during the End Visit flow. This action requires Admin privileges.',
                      style: TextStyle(fontSize: 12, color: Color(0xFFB91C1C)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Are you sure you want to cancel the end of this visit?',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('No, Keep as Ended'),
          ),
          ElevatedButton.icon(
            icon: const Icon(LucideIcons.undo2, size: 16),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            label: const Text('Yes, Cancel Visit End'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    // Delete any linked follow-up encounter
    final dashCtrl = Get.find<DashboardController>();
    final followUp = dashCtrl.allEncounters.firstWhereOrNull(
      (e) => e.parentEncounterId == enc.id,
    );
    if (followUp != null) {
      await patientCtrl.deleteEncounter(followUp.id);
    }

    // Revert: clear discharge fields
    final reverted = enc.copyWith(
      dischargeDateTime: null,
      referredHospitalName: null,
      clearDischargeType: true,
    );

    await patientCtrl.updateEncounter(reverted);

    if (!context.mounted) return;
    Get.snackbar(
      'Visit End Cancelled',
      'The ER visit has been reverted to in-progress!',
      snackPosition: SnackPosition.BOTTOM,
      backgroundColor: const Color(0xFF10B981).withValues(alpha: 0.9),
      colorText: Colors.white,
    );
  }

  Color _getBmiColor(String? category) {
    if (category == null) return Colors.grey;
    if (category == 'Underweight') return Colors.blue;
    if (category == 'Normal weight') return const Color(0xFF10B981);
    if (category == 'Overweight') return Colors.orange;
    return Colors.red;
  }

  Color _getMuacColor(String? category) {
    if (category == null) return Colors.grey;
    if (category.contains('SAM')) return Colors.red;
    if (category.contains('MAM')) return Colors.orange;
    return const Color(0xFF10B981);
  }

  Widget _buildAnthropometricsProfileCard(
    BuildContext context,
    Patient patient,
    PatientController patientCtrl,
    List<AnthropometricMeasurement> anthropometrics,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final latest = anthropometrics.isNotEmpty ? anthropometrics.first : null;

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final isMobile = constraints.maxWidth.isFinite
                  ? constraints.maxWidth < 640
                  : MediaQuery.of(context).size.width < 640;
              final titleWidget = Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      LucideIcons.scale,
                      color: Color(0xFF0D9488),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Anthropometric Measurements Profile',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          'Physical body metrics, BMI classification & MUAC nutrition screening',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey[500],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              final actionBtn = ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9488),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: const Text(
                  'Log Measurement',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                onPressed: () => _showLogAnthropometricsDialog(
                  context,
                  patient,
                  patientCtrl,
                ),
              );

              if (isMobile) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    titleWidget,
                    const SizedBox(height: 12),
                    SizedBox(width: double.infinity, child: actionBtn),
                  ],
                );
              }

              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: titleWidget),
                  const SizedBox(width: 12),
                  actionBtn,
                ],
              );
            },
          ),
          const SizedBox(height: 20),
          const Divider(),
          const SizedBox(height: 16),

          // KPI Summary Row
          if (latest != null) ...[
            Wrap(
              spacing: 16,
              runSpacing: 16,
              children: [
                _buildAnthropometricKpiCard(
                  context,
                  title: 'Weight',
                  value: '${latest.weight?.toStringAsFixed(1) ?? "--"} kg',
                  subtext:
                      'Recorded ${DateFormat('MMM dd, yyyy').format(latest.timestamp)}',
                  icon: LucideIcons.weight,
                  color: const Color(0xFF3B82F6),
                ),
                _buildAnthropometricKpiCard(
                  context,
                  title: 'Height / Stature',
                  value: '${latest.height?.toStringAsFixed(1) ?? "--"} cm',
                  subtext: latest.height != null
                      ? '${(latest.height! / 100).toStringAsFixed(2)} m'
                      : 'No height',
                  icon: LucideIcons.ruler,
                  color: const Color(0xFF8B5CF6),
                ),
                _buildAnthropometricKpiCard(
                  context,
                  title: 'Body Mass Index (BMI)',
                  value: latest.bmi != null
                      ? '${latest.bmi!.toStringAsFixed(1)} kg/m²'
                      : '--',
                  badge: latest.bmiCategory,
                  badgeColor: _getBmiColor(latest.bmiCategory),
                  icon: LucideIcons.activity,
                  color: const Color(0xFF10B981),
                ),
                _buildAnthropometricKpiCard(
                  context,
                  title: 'MUAC (Nutrition)',
                  value: latest.muac != null
                      ? '${latest.muac!.toStringAsFixed(1)} cm'
                      : '--',
                  badge: latest.muacCategory,
                  badgeColor: _getMuacColor(latest.muacCategory),
                  icon: LucideIcons.heartPulse,
                  color: const Color(0xFFF59E0B),
                ),
                if (latest.waistToHipRatio != null ||
                    latest.headCircumference != null)
                  _buildAnthropometricKpiCard(
                    context,
                    title: latest.headCircumference != null
                        ? 'Head Circumference'
                        : 'Waist-to-Hip Ratio',
                    value: latest.headCircumference != null
                        ? '${latest.headCircumference!.toStringAsFixed(1)} cm'
                        : latest.waistToHipRatio!.toStringAsFixed(2),
                    subtext: latest.waistCircumference != null
                        ? 'Waist: ${latest.waistCircumference}cm | Hip: ${latest.hipCircumference}cm'
                        : 'Pediatric metric',
                    icon: LucideIcons.circleDashed,
                    color: const Color(0xFFEC4899),
                  ),
              ],
            ),
            const SizedBox(height: 24),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: isDark ? Colors.white10 : Colors.grey.shade50,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark ? Colors.white24 : Colors.grey.shade200,
                ),
              ),
              child: Row(
                children: [
                  Icon(LucideIcons.info, color: Colors.grey[500], size: 20),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'No anthropometric measurements recorded yet for ${patient.name}. Click "+ Log Measurement" to record physical body measurements.',
                      style: TextStyle(color: Colors.grey[600], fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
          ],

          // Growth & Metric Trend Chart Component
          if (anthropometrics.isNotEmpty) ...[
            AnthropometricTrendChart(measurements: anthropometrics),
            const SizedBox(height: 24),
          ],

          // History Section Header & Action Buttons
          LayoutBuilder(
            builder: (context, constraints) {
              final isMobile = constraints.maxWidth.isFinite
                  ? constraints.maxWidth < 640
                  : MediaQuery.of(context).size.width < 640;
              final titleText = Text(
                'Measurement History Logs (${anthropometrics.length})',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              );

              final historyBtn = OutlinedButton.icon(
                icon: const Icon(LucideIcons.externalLink, size: 14),
                label: const Text(
                  'View Full History Log Screen',
                  style: TextStyle(fontSize: 12),
                ),
                onPressed: () {
                  final currentPath = GoRouterState.of(context).uri.path;
                  final targetPath = currentPath.endsWith('/')
                      ? '${currentPath}anthropometric'
                      : '$currentPath/anthropometric';
                  context.go(targetPath, extra: {'patient': patient});
                },
              );

              if (isMobile) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    titleText,
                    const SizedBox(height: 8),
                    SizedBox(width: double.infinity, child: historyBtn),
                  ],
                );
              }

              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [titleText, historyBtn],
              );
            },
          ),
          const SizedBox(height: 12),

          if (anthropometrics.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(
                    color: isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFE2E8F0),
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 700),
                    child: Table(
                      columnWidths: const {
                        0: FlexColumnWidth(1.8),
                        1: FlexColumnWidth(1.2),
                        2: FlexColumnWidth(1.2),
                        3: FlexColumnWidth(1.8),
                        4: FlexColumnWidth(2.0),
                        5: FlexColumnWidth(2.0),
                        6: FlexColumnWidth(1.2),
                      },
                      children: [
                        TableRow(
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF334155)
                                : Colors.grey.shade100,
                          ),
                          children: const [
                            Padding(
                              padding: EdgeInsets.all(10),
                              child: Text(
                                'Date & Time',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.all(10),
                              child: Text(
                                'Weight',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.all(10),
                              child: Text(
                                'Height',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.all(10),
                              child: Text(
                                'BMI / Category',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.all(10),
                              child: Text(
                                'MUAC / Nutrition',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.all(10),
                              child: Text(
                                'Assessor & Notes',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Padding(
                              padding: EdgeInsets.all(10),
                              child: Text(
                                'Actions',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                        ...anthropometrics.map((a) {
                          return TableRow(
                            decoration: BoxDecoration(
                              border: Border(
                                bottom: BorderSide(
                                  color: isDark
                                      ? Colors.white10
                                      : Colors.grey.shade200,
                                ),
                              ),
                            ),
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Text(
                                  DateFormat(
                                    'MMM dd, yyyy\nHH:mm',
                                  ).format(a.timestamp),
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Text(
                                  a.weight != null ? '${a.weight} kg' : '--',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Text(
                                  a.height != null ? '${a.height} cm' : '--',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      a.bmi != null
                                          ? '${a.bmi!.toStringAsFixed(1)} kg/m²'
                                          : '--',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    if (a.bmiCategory != null)
                                      Container(
                                        margin: const EdgeInsets.only(top: 2),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _getBmiColor(
                                            a.bmiCategory,
                                          ).withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          a.bmiCategory!,
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: _getBmiColor(a.bmiCategory),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      a.muac != null ? '${a.muac} cm' : '--',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    if (a.muacCategory != null)
                                      Container(
                                        margin: const EdgeInsets.only(top: 2),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _getMuacColor(
                                            a.muacCategory,
                                          ).withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                        ),
                                        child: Text(
                                          a.muacCategory!,
                                          style: TextStyle(
                                            fontSize: 9,
                                            fontWeight: FontWeight.bold,
                                            color: _getMuacColor(
                                              a.muacCategory,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (a.recordedBy != null || a.recordedById != null)
                                      Text(
                                        Get.find<AuthController>().getUserName(a.recordedById ?? a.recordedBy),
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    if (a.notes != null && a.notes!.isNotEmpty)
                                      Text(
                                        a.notes!,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey[600],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.all(10),
                                child: IconButton(
                                  icon: const Icon(
                                    LucideIcons.trash2,
                                    size: 16,
                                    color: Colors.red,
                                  ),
                                  onPressed: () => patientCtrl
                                      .deleteAnthropometricMeasurement(a.id),
                                ),
                              ),
                            ],
                          );
                        }),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildAnthropometricKpiCard(
    BuildContext context, {
    required String title,
    required String value,
    String? subtext,
    String? badge,
    Color? badgeColor,
    required IconData icon,
    required Color color,
  }) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: 175,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : Colors.grey.shade50,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[500],
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),
          if (badge != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(
                color: (badgeColor ?? color).withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: badgeColor ?? color,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          if (subtext != null) ...[
            const SizedBox(height: 4),
            Text(
              subtext,
              style: TextStyle(fontSize: 10, color: Colors.grey[500]),
            ),
          ],
        ],
      ),
    );
  }

  void _showLogAnthropometricsDialog(
    BuildContext context,
    Patient patient,
    PatientController patientCtrl, {
    String? encounterId,
    AnthropometricMeasurement? existing,
  }) {
    showEditAnthropometricsDialog(
      context,
      patient,
      encounterId: encounterId,
      existing: existing,
    );
  }
}

class EncounterSubEvent {
  final DateTime timestamp;
  final String title;
  final String details;
  final IconData icon;
  final Color color;
  final SurgeryActionOrder? surgery;
  final LabActionOrder? labRequest;
  final RadiologyActionOrder? radiologyRequest;
  final VitalEntry? vitalEntry;

  EncounterSubEvent({
    required this.timestamp,
    required this.title,
    required this.details,
    required this.icon,
    required this.color,
    this.surgery,
    this.labRequest,
    this.radiologyRequest,
    this.vitalEntry,
  });

  List<String> get attachments {
    if (surgery != null) return surgery!.attachments;
    if (labRequest != null) return labRequest!.attachments;
    if (radiologyRequest != null) return radiologyRequest!.attachments;
    return const [];
  }
}
