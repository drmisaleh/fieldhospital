import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import '../controllers/patient_controller.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/mhpss_episode.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../widgets/anthropometric_trend_chart.dart';
import '../../../widgets/edit_allergies_dialog.dart';
import '../../../widgets/allergy_banner_chip.dart';
import '../../../widgets/edit_anthropometrics_dialog.dart';
import '../widgets/profile/patient_identity_banners.dart';
import '../widgets/profile/patient_summary_card.dart';
import '../widgets/profile/patient_encounter_history.dart';
import '../widgets/open_follow_ups_card.dart';
import '../controllers/patient_session_controller.dart';
import '../../../design_system/design_system.dart';
import '../../../../app/routes/app_links.dart';
import '../../dashboard/widgets/schedule_visit_dialog.dart';
import '../../workspace/widgets/workspace_back.dart';

class PatientDetailView extends StatelessWidget {
  final String? patientId;

  const PatientDetailView({super.key, this.patientId});

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final authCtrl = Get.find<AuthController>();
    final theme = Theme.of(context);

    // If patientId was passed to this view directly and no PatientScope is above us,
    // establish it immediately so the entire subtree has a valid scope from the start.
    if (patientId != null && PatientScope.maybeOf(context) == null) {
      return PatientScope(
        patientId: patientId!,
        child: Builder(
          builder: (scopedCtx) =>
              _buildView(scopedCtx, patientCtrl, authCtrl, theme),
        ),
      );
    }

    return _buildView(context, patientCtrl, authCtrl, theme);
  }

  Widget _buildView(
    BuildContext context,
    PatientController patientCtrl,
    AuthController authCtrl,
    ThemeData theme,
  ) {
    // The chart this screen belongs to. Previously the patient was resolved
    // with a fallback to "whoever was selected last", which is unsafe once
    // several charts are open — see docs/patient-tabs-design.md §5.1.
    //
    // sessionOrFocused, not maybeOf: the scope is published from a post-frame
    // callback, so on the first frame after navigating here there is none yet.
    // A null session made the Obx below read no observable at all, which Get
    // rejects outright ("improper use of a GetX"). The fallback session is a
    // real, empty one, so there is always something to watch.
    final session = PatientScope.sessionOrFocused(context);

    return Obx(() {
      final patient = session.selectedPatient.value;
      if (patient == null) {
        return Scaffold(
          appBar: AppBar(
            title: const Text('Patient Details'),
            leading: IconButton(
              icon: const Icon(LucideIcons.arrowLeft),
              onPressed: () => context.go(AppLinks.patients),
            ),
          ),
          body: const Center(child: CircularProgressIndicator()),
        );
      }

      final encounters = session.selectedPatientEncounters.isNotEmpty
          ? session.selectedPatientEncounters
          : patientCtrl.allEncounters
                .where((e) => e.patientId == patient.id)
                .toList();

      final anthropometrics =
          session.selectedPatientAnthropometrics.isNotEmpty
          ? session.selectedPatientAnthropometrics
          : patientCtrl.allAnthropometrics
                .where((a) => a.patientId == patient.id)
                .toList();

      // The encounter the clinician arrived from, marked in the history.
      final parentEncounterId =
          GoRouterState.of(context).uri.queryParameters['parentEncounterId'];

      Widget view = Scaffold(
        appBar: AppBar(
          title: Text(patient.name),
          leading: IconButton(
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () {
              // No global selection to clear any more; the chart stays open in
              // its tab until the tab itself is closed. With nothing to go
              // back to, the encounter this chart was opened from when the
              // link said so (the `parentEncounterId` query parameter).
              final parent = GoRouterState.of(
                context,
              ).uri.queryParameters['parentEncounterId'];
              context.goBack(
                fallback: parent != null && parent.isNotEmpty
                    ? AppLinks.encounter(parent)
                    : AppLinks.patients,
              );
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
                          PatientIdentityBanners(patient: patient),
                          _buildDemographicsCard(context, patient),
                          const SizedBox(height: AppSpacing.section),
                          PatientSummaryCard(
                            patient: patient,
                            encounters: encounters,
                          ),
                          _openFollowUps(session, patient),
                          const SizedBox(height: AppSpacing.section),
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
                          PatientEncounterHistory(
                            patient: patient,
                            encounters: encounters,
                            parentEncounterId: parentEncounterId,
                            trailing: _buildActionBar(
                              context,
                              patientCtrl,
                              authCtrl,
                              patient,
                            ),
                          ),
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
                  PatientIdentityBanners(patient: patient),
                  _buildDemographicsCard(context, patient),
                  const SizedBox(height: AppSpacing.section),
                  PatientSummaryCard(patient: patient, encounters: encounters),
                  _openFollowUps(session, patient),
                  const SizedBox(height: AppSpacing.section),
                  _buildAnthropometricsProfileCard(
                    context,
                    patient,
                    patientCtrl,
                    anthropometrics,
                  ),
                  const SizedBox(height: 32),
                  PatientEncounterHistory(
                    patient: patient,
                    encounters: encounters,
                    parentEncounterId: parentEncounterId,
                    trailing: _buildActionBar(context, patientCtrl, authCtrl, patient),
                  ),
                ],
              ),
            );
          },
        ),
      );

      // Ensure the chart subtree is always enclosed in a PatientScope for descendants
      if (PatientScope.maybeOf(context) == null) {
        view = PatientScope(
          patientId: patient.id,
          child: view,
        );
      }

      return view;
    });
  }

  /// The patient's follow-ups still open, from every visit. Nothing when
  /// there are none; the summary above already says where the patient is.
  Widget _openFollowUps(PatientSessionController session, Patient patient) {
    return Obx(
      () => OpenFollowUpsCard(
        followUps: session.openFollowUps.toList(),
        encounters: session.selectedPatientEncounters.toList(),
        currentEncounterId: '',
        patient: patient,
        margin: const EdgeInsets.only(top: AppSpacing.lg),
      ),
    );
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
                          patient.dobIsEstimated
                              ? '~${patient.ageString} (estimated)'
                              : patient.ageString,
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
          // A safety plan nobody sees at three in the morning is not a safety
          // plan. This sits beside the allergy banner because it is the same
          // kind of fact: something a clinician must know before they act,
          // whatever they opened this chart for.
          _MhpssRiskBanner(patientId: patient.id),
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
                patient.dobIsEstimated ? 'Date of Birth (estimated)' : 'Date of Birth',
                patient.dobIsEstimated ? '~$dobFormatted' : dobFormatted,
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
      final List<Map<String, dynamic>> actions = [];

      if (authCtrl.can(AppPermissions.createEncounter)) {
        actions.addAll([
          {
            'label': 'Log OPD Visit',
            'icon': LucideIcons.stethoscope,
            'color': const Color(0xFF0D9488),
            // Through the booking dialog: it asks for the clinic and the
            // attending, which the encounter form never filed.
            'action': () => showScheduleOpdVisitDialog(context, patient: patient),
          },
          {
            'label': 'Log ER Visit',
            'icon': LucideIcons.activity,
            'color': const Color(0xFFEF4444),
            'action': () => context.push(
              AppLinks.newEncounter(patient.id),
              extra: {'patientId': patient.id, 'type': ServiceType.er},
            ),
          },
          {
            'label': 'Log Admission',
            'icon': LucideIcons.hotel,
            'color': const Color(0xFF3B82F6),
            'action': () => context.push(
              AppLinks.newEncounter(patient.id),
              extra: {'patientId': patient.id, 'type': ServiceType.admission},
            ),
          },
          {
            'label': 'Log Daycare Admission',
            'icon': LucideIcons.scissors,
            'color': const Color(0xFF8B5CF6),
            'action': () => context.push(
              AppLinks.newEncounter(patient.id),
              extra: {
                'patientId': patient.id,
                'type': ServiceType.admission,
                'isDaycare': true,
              },
            ),
          },
        ]);
      }
      if (authCtrl.can(AppPermissions.recordVitals)) {
        actions.add({
          'label': 'Record Vitals',
          'icon': LucideIcons.thermometer,
          'color': const Color(0xFF0D9488),
          'action': () => _showVitalsForm(context, patientCtrl, patient.id),
        });
      }
      if (authCtrl.can(AppPermissions.recordAnthropometrics)) {
        actions.add({
          'label': 'Log Anthropometrics',
          'icon': LucideIcons.scale,
          'color': const Color(0xFF059669),
          'action': () =>
              _showLogAnthropometricsDialog(context, patient, patientCtrl),
        });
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

  /// Vitals are recorded on an encounter: the patient's newest open one.
  /// With none open there is nowhere to file them, and the page says so
  /// rather than filing them on an old visit.
  void _showVitalsForm(
    BuildContext context,
    PatientController patientCtrl,
    String patientId,
  ) {
    final session = PatientScope.sessionOrFocused(context);
    final patient = session.selectedPatient.value;
    if (patient == null) return;

    final enc = PatientSummaryCard.current(
      session.selectedPatientEncounters.where((e) => e.patientId == patientId),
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
                                    if (a.recordedById != null)
                                      Text(
                                        Get.find<AuthController>().getUserName(a.recordedById),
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

class _MhpssRiskBanner extends StatelessWidget {
  final String patientId;

  const _MhpssRiskBanner({required this.patientId});

  @override
  Widget build(BuildContext context) {
    if (!Get.isRegistered<PatientController>()) return const SizedBox.shrink();

    return Obx(() {
      final risk = Get.find<PatientController>().visibleRiskFor(patientId);
      if (risk == null) return const SizedBox.shrink();

      final color = risk == MhpssRiskLevel.imminent
          ? const Color(0xFFDC2626)
          : const Color(0xFFF59E0B);

      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withValues(alpha: 0.4)),
          ),
          child: Row(
            children: [
              Icon(LucideIcons.triangleAlert, size: 15, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  risk == MhpssRiskLevel.imminent
                      ? 'Imminent psychosocial risk. See the MHPSS tab before '
                          'this patient is left alone.'
                      : 'A psychosocial risk is recorded. See the MHPSS tab.',
                  style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: color),
                ),
              ),
            ],
          ),
        ),
      );
    });
  }
}
