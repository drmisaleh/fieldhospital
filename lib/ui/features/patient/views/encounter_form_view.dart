import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../controllers/patient_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import '../../../../data/models/app_permissions.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../data/models/user_profile.dart';
import '../../../widgets/attachment_section.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../app/routes/app_links.dart';
import 'package:fieldhospital/app/utils/clinical_number.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';
import '../../workspace/widgets/workspace_back.dart';

class EncounterFormView extends StatefulWidget {
  final String? patientIdParam;

  /// The visit being edited, or checked in when it is a booking. Null for a
  /// new visit, whose kind comes with the route's extra.
  final ClinicalService? encounter;

  const EncounterFormView({super.key, this.patientIdParam, this.encounter});

  @override
  State<EncounterFormView> createState() => _EncounterFormViewState();
}

/// The form for an existing visit, by id: `/encounters/:id/edit`.
///
/// The visit is looked up rather than handed over, so the location alone
/// rebuilds the form - after a tab switch, a refresh or a shared link.
class EncounterEditView extends StatefulWidget {
  final String encounterId;

  const EncounterEditView({super.key, required this.encounterId});

  @override
  State<EncounterEditView> createState() => _EncounterEditViewState();
}

class _EncounterEditViewState extends State<EncounterEditView> {
  /// The lookup has finished; a visit still missing then does not exist, or
  /// is not this user's to see.
  bool _looked = false;

  @override
  void initState() {
    super.initState();
    // Older than the working set: fetched as it is opened.
    final lookup = Get.isRegistered<DashboardController>()
        ? Get.find<DashboardController>().requireEncounter(widget.encounterId)
        : Future<void>.value();
    lookup.whenComplete(() {
      if (mounted) setState(() => _looked = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final encounter = Get.find<PatientController>()
          .allEncounters
          .firstWhereOrNull((e) => e.id == widget.encounterId);
      if (encounter != null) {
        // Built once: the form reads the visit as it starts, and a later
        // update to the record must not reset what is being typed.
        return EncounterFormView(
          key: ValueKey('encounter-edit-${widget.encounterId}'),
          encounter: encounter,
        );
      }
      return Scaffold(
        appBar: AppBar(
          title: const Text('Edit Details'),
          leading: IconButton(
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () => context.goBack(fallback: AppLinks.patients),
          ),
        ),
        body: _looked
            ? const AppEmptyState(
                key: ValueKey('encounter-edit-missing'),
                icon: LucideIcons.fileQuestionMark,
                title: 'Visit not found',
                message: 'It may have been removed, or it is not on a chart '
                    'you can open.',
              )
            : const AppLoadingState(),
      );
    });
  }
}

class _EncounterFormViewState extends State<EncounterFormView> {
  final _formKey = GlobalKey<FormState>();

  // Arguments passed via Get.arguments
  late String patientId;
  late ServiceType type;
  late String? parentEncounterId;
  late ClinicalService? existingEncounter;

  // Controllers
  final wardCtrl = TextEditingController();
  final bedCtrl = TextEditingController();
  final complaintCtrl = TextEditingController();
  final diagCtrl = TextEditingController();
  final planCtrl = TextEditingController();

  // Vitals
  final bpCtrl = TextEditingController();
  final hrCtrl = TextEditingController();
  final tempCtrl = TextEditingController();
  final spo2Ctrl = TextEditingController();

  // Anthropometrics
  final weightCtrl = TextEditingController();
  final heightCtrl = TextEditingController();
  final muacCtrl = TextEditingController();

  final visitDigitsCtrl = TextEditingController();
  final allergiesCtrl = TextEditingController();

  DateTime selectedDateTime = DateTime.now();
  bool isAdmissionScheduled = false;
  bool isInitialized = false;
  String? selectedWardId;
  bool isDaycare = false;
  late String admissionTiming;
  List<String> attachments = [];
  /// Null for an existing visit nobody has triaged: saving it must not
  /// triage it as Urgent on the way.
  ErTriageLevel? selectedTriageLevel = ErTriageLevel.urgent;
  String? selectedReferralSource = 'Self-referred';
  String? selectedArrivalMode = 'Walk-in';
  String? selectedArrivalMobility = 'Walking independently';
  String? selectedAccompaniedBy = 'Alone';

  final TextEditingController referralDetailsCtrl = TextEditingController();
  final TextEditingController arrivalModeDetailsCtrl = TextEditingController();
  final TextEditingController arrivalMobilityDetailsCtrl = TextEditingController();
  final TextEditingController accompaniedByDetailsCtrl = TextEditingController();

  static const List<Map<String, dynamic>> _referralSources = [
    {'label': 'Home', 'icon': LucideIcons.house},
    {'label': 'Self-referred', 'icon': LucideIcons.user},
    {'label': 'Primary Care Clinic', 'icon': LucideIcons.building2},
    {'label': 'Outpatient Clinic', 'icon': LucideIcons.stethoscope},
    {'label': 'Other Hospital', 'icon': LucideIcons.hospital},
    {'label': 'Other', 'icon': LucideIcons.ellipsis},
  ];

  static const List<Map<String, dynamic>> _arrivalModes = [
    {'label': 'Walk-in', 'icon': LucideIcons.footprints},
    {'label': 'Private Vehicle', 'icon': LucideIcons.car},
    {'label': 'Ambulance', 'icon': LucideIcons.ambulance},
    {'label': 'Wheelchair Transport', 'icon': LucideIcons.accessibility},
    {'label': 'Police Vehicle', 'icon': LucideIcons.shieldCheck},
    {'label': 'Other', 'icon': LucideIcons.ellipsis},
  ];

  static const List<Map<String, dynamic>> _arrivalMobilities = [
    {'label': 'Walking independently', 'icon': LucideIcons.userCheck},
    {'label': 'Walking with assistance', 'icon': LucideIcons.hand},
    {'label': 'Wheelchair', 'icon': LucideIcons.accessibility},
    {'label': 'Stretcher', 'icon': LucideIcons.bed},
    {'label': 'Carried by Family', 'icon': LucideIcons.users},
    {'label': 'Carried by EMS', 'icon': LucideIcons.cross},
    {'label': 'Spine Board', 'icon': LucideIcons.square},
    {'label': 'Scoop Stretcher', 'icon': LucideIcons.layers},
    {'label': 'Bed Transfer', 'icon': LucideIcons.bedDouble},
    {'label': 'Other', 'icon': LucideIcons.ellipsis},
  ];

  static const List<Map<String, dynamic>> _accompaniedByOptions = [
    {'label': 'Alone', 'icon': LucideIcons.user},
    {'label': 'Family', 'icon': LucideIcons.users},
    {'label': 'Friend', 'icon': LucideIcons.userCheck},
    {'label': 'EMS Crew', 'icon': LucideIcons.ambulance},
    {'label': 'Police', 'icon': LucideIcons.shieldCheck},
    {'label': 'Caregiver', 'icon': LucideIcons.heart},
    {'label': 'Hospital Staff', 'icon': LucideIcons.stethoscope},
    {'label': 'Social Worker', 'icon': LucideIcons.briefcase},
    {'label': 'Other', 'icon': LucideIcons.ellipsis},
  ];
  bool _isSaving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!isInitialized) {
      Map<String, dynamic>? args;
      try {
        final routerExtra = GoRouterState.of(context).extra;
        if (routerExtra is Map<String, dynamic>) {
          args = routerExtra;
        }
      } catch (_) {}
      args ??= ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      if (args == null && Get.arguments is Map<String, dynamic>) {
        args = Get.arguments as Map<String, dynamic>;
      }

      existingEncounter =
          widget.encounter ?? args?['existingEncounter'] as ClinicalService?;

      final selectedPatientId = Get.isRegistered<PatientController>()
          ? PatientScope.maybeOf(context)?.selectedPatient.value?.id
          : null;

      patientId = widget.patientIdParam ?? args?['patientId'] ?? existingEncounter?.patientId ?? selectedPatientId ?? '';
      type = (args?['type'] as ServiceType?) ?? existingEncounter?.type ?? ServiceType.opd;
      parentEncounterId = args?['parentEncounterId'] as String?;

      final patientCtrl = Get.find<PatientController>();
      final currentPatient = patientCtrl.patients.firstWhereOrNull((p) => p.id == patientId);

      // Initialize Admission form preferences
      if (existingEncounter != null) {
        isDaycare = existingEncounter!.isDaycare ?? false;
        isAdmissionScheduled = existingEncounter!.isAdmissionScheduled ?? false;
        admissionTiming = (isAdmissionScheduled == true) ? 'later' : 'now';
        attachments = [];
        selectedTriageLevel = existingEncounter!.triageLevel;
        
        if (existingEncounter!.referralSource != null) {
          final ref = existingEncounter!.referralSource!;
          if (ref.startsWith('Other Hospital: ')) {
            selectedReferralSource = 'Other Hospital';
            referralDetailsCtrl.text = ref.substring('Other Hospital: '.length);
          } else if (ref.startsWith('Other: ')) {
            selectedReferralSource = 'Other';
            referralDetailsCtrl.text = ref.substring('Other: '.length);
          } else {
            selectedReferralSource = ref;
          }
        }
        final referring = existingEncounter!.referringFacility;
        if (referring != null && referring.isNotEmpty) {
          referralDetailsCtrl.text = referring;
        }

        if (existingEncounter!.arrivalMode != null) {
          final mode = existingEncounter!.arrivalMode!;
          if (mode.startsWith('Other: ')) {
            selectedArrivalMode = 'Other';
            arrivalModeDetailsCtrl.text = mode.substring('Other: '.length);
          } else {
            selectedArrivalMode = mode;
          }
        }

        if (existingEncounter!.arrivalMobility != null) {
          final mob = existingEncounter!.arrivalMobility!;
          if (mob.startsWith('Other: ')) {
            selectedArrivalMobility = 'Other';
            arrivalMobilityDetailsCtrl.text = mob.substring('Other: '.length);
          } else {
            selectedArrivalMobility = mob;
          }
        }

        if (existingEncounter!.accompaniedBy != null) {
          final acc = existingEncounter!.accompaniedBy!;
          if (acc.startsWith('Other: ')) {
            selectedAccompaniedBy = 'Other';
            accompaniedByDetailsCtrl.text = acc.substring('Other: '.length);
          } else {
            selectedAccompaniedBy = acc;
          }
        }
      } else {
        isDaycare = args?['isDaycare'] ?? false;
        isAdmissionScheduled = args?['isAdmissionScheduled'] ?? false;
        admissionTiming = isAdmissionScheduled ? 'later' : 'now';
      }

      // Prefill if editing/checking in
      if (existingEncounter != null) {
        selectedDateTime = existingEncounter!.timestamp.toLocal();
        final existingWard = patientCtrl.wards.firstWhereOrNull(
          (w) => w.id == existingEncounter!.wardNumber || w.name == existingEncounter!.wardNumber,
        );
        selectedWardId = existingWard?.id;
        wardCtrl.text = selectedWardId ?? existingEncounter!.wardNumber ?? '';
        bedCtrl.text = existingEncounter!.bedNumber ?? '';
        if (existingEncounter!.visitId != null && existingEncounter!.visitId!.isNotEmpty) {
          final parts = existingEncounter!.visitId!.split('.');
          visitDigitsCtrl.text = parts.last;
        }

        allergiesCtrl.text = currentPatient?.allergies ?? '';
      } else {
        allergiesCtrl.text = currentPatient?.allergies ?? '';
        // Left empty, the database gives the day's next visit number
        // (encounters_take_visit_id); a guess filled in here was saved as
        // typed and could be another patient's.
      }
      _bindDrafts();
      isInitialized = true;
    }
  }

  /// Keep an in-progress encounter across a tab switch. This is the longest
  /// form in the app, so losing it to an interruption is the most costly.
  void _bindDrafts() {
    final draft = PatientScope.sessionOrFocused(context)
        .drafts
        .form('encounter:${existingEncounter?.id ?? 'new'}:$patientId');
    draft.bindText('ward', wardCtrl);
    draft.bindText('bed', bedCtrl);
    draft.bindText('complaint', complaintCtrl);
    draft.bindText('diagnosis', diagCtrl);
    draft.bindText('plan', planCtrl);
    draft.bindText('bp', bpCtrl);
    draft.bindText('hr', hrCtrl);
    draft.bindText('temp', tempCtrl);
    draft.bindText('spo2', spo2Ctrl);
    draft.bindText('weight', weightCtrl);
    draft.bindText('height', heightCtrl);
    draft.bindText('muac', muacCtrl);
  }

  @override
  void dispose() {
    wardCtrl.dispose();
    bedCtrl.dispose();
    complaintCtrl.dispose();
    diagCtrl.dispose();
    planCtrl.dispose();
    bpCtrl.dispose();
    hrCtrl.dispose();
    tempCtrl.dispose();
    spo2Ctrl.dispose();
    weightCtrl.dispose();
    heightCtrl.dispose();
    muacCtrl.dispose();
    visitDigitsCtrl.dispose();
    allergiesCtrl.dispose();
    referralDetailsCtrl.dispose();
    arrivalModeDetailsCtrl.dispose();
    arrivalMobilityDetailsCtrl.dispose();
    accompaniedByDetailsCtrl.dispose();
    super.dispose();
  }

  Color _getServiceColor() {
    if (type == ServiceType.er) return const Color(0xFFEF4444);
    if (type == ServiceType.opd) return const Color(0xFF10B981);
    if (isDaycare) return const Color(0xFF0D9488);
    return const Color(0xFF3B82F6);
  }

  bool get _isFutureDate {
    if (type == ServiceType.er) return false;
    if (existingEncounter != null && existingEncounter!.isAdmissionScheduled != true) return false;
    final now = DateTime.now();
    return !DateUtils.isSameDay(selectedDateTime, now) && selectedDateTime.isAfter(now);
  }

  /// Saves the vitals, measurements, complaint, impression and plan typed on
  /// the form to encounter [encId] - for a new encounter, and for a booked
  /// one being checked in.
  Future<void> _recordArrivalEntries(
    String encId, {
    required ServiceType visitType,
    required DateTime takenAt,
    required String? allergies,
  }) async {
    final patientCtrl = Get.find<PatientController>();
    final activeUser = Get.find<AuthController>().user.value;
    // The visit is open by now, so a part that fails is named, not retried
    // by saving the form again (which would open a second visit).
    final failed = <String>[];
    Future<void> keep(String what, Future<Object?> save) async {
      try {
        await save;
      } on Object {
        failed.add(what);
      }
    }

    String typed(List<TextEditingController> fields) =>
        fields.map((c) => c.text.trim()).where((t) => t.isNotEmpty).join(', ');

    if (bpCtrl.text.isNotEmpty || hrCtrl.text.isNotEmpty || tempCtrl.text.isNotEmpty || spo2Ctrl.text.isNotEmpty) {
      await keep('Vitals (${typed([bpCtrl, hrCtrl, tempCtrl, spo2Ctrl])})', patientCtrl.addVitalEntry(
        VitalEntry(
          id: '',
          patientId: patientId,
          encounterId: encId,
          timestamp: takenAt,
          bloodPressure: bpCtrl.text.isNotEmpty ? bpCtrl.text.trim() : null,
          heartRate: ClinicalNumber.parseWhole(hrCtrl.text),
          temperature: ClinicalNumber.parse(tempCtrl.text),
          spo2: ClinicalNumber.parseWhole(spo2Ctrl.text),
          createdBy: activeUser?.uid,
        ),
      ));
    }

    if (weightCtrl.text.isNotEmpty || heightCtrl.text.isNotEmpty || muacCtrl.text.isNotEmpty) {
      await keep('Measurements (${typed([weightCtrl, heightCtrl, muacCtrl])})', patientCtrl.addAnthropometricMeasurement(
        AnthropometricMeasurement(
          id: '',
          patientId: patientId,
          encounterId: encId,
          timestamp: takenAt,
          weight: ClinicalNumber.parse(weightCtrl.text),
          height: ClinicalNumber.parse(heightCtrl.text),
          muac: ClinicalNumber.parse(muacCtrl.text),
          recordedById: activeUser?.uid,
        ),
      ));
    }

    // Automatically seed structured clinical entries if notes entered (skip chief complaint for ER visits)
    if (visitType != ServiceType.er && complaintCtrl.text.trim().isNotEmpty) {
      await keep('Complaint', patientCtrl.addClinicalEntry(
        ClinicalEntry(
          id: '',
          encounterId: encId,
          patientId: patientId,
          type: ClinicalEntryType.initialAssessment,
          authorId: activeUser?.uid ?? '',
          authorName: activeUser?.name ?? '',
          authorRole: activeUser?.role.displayName ?? 'Medical Doctor',
          authorDepartment: visitType.displayName,
          createdAt: DateTime.now(),
          initialAssessment: InitialAssessmentData(
            chiefComplaint: complaintCtrl.text.trim(),
            hpi: complaintCtrl.text.trim(),
            pastMedicalHistory: '',
            allergies: allergies,
            physicalExam: PhysicalExamData(
              generalAppearance: 'Alert, stable',
              vitalsReference: bpCtrl.text.isNotEmpty ? 'BP: ${bpCtrl.text.trim()}' : null,
            ),
            initialImpression: diagCtrl.text.trim().isNotEmpty ? diagCtrl.text.trim() : null,
          ),
        ),
      ));
    }
    if (diagCtrl.text.trim().isNotEmpty) {
      await keep('Impression', patientCtrl.addClinicalEntry(
        ClinicalEntry(
          id: '',
          encounterId: encId,
          patientId: patientId,
          type: ClinicalEntryType.diagnosis,
          authorId: activeUser?.uid ?? '',
          authorName: activeUser?.name ?? '',
          authorRole: activeUser?.role.displayName ?? 'Medical Doctor',
          authorDepartment: visitType.displayName,
          createdAt: DateTime.now(),
          diagnosis: DiagnosisData(
            diagnosisName: diagCtrl.text.trim(),
            status: DiagnosisStatus.working,
            priority: DiagnosisPriority.primary,
          ),
        ),
      ));
    }
    if (planCtrl.text.trim().isNotEmpty) {
      await keep('Plan', patientCtrl.addClinicalEntry(
        ClinicalEntry(
          id: '',
          encounterId: encId,
          patientId: patientId,
          type: ClinicalEntryType.planOrders,
          authorId: activeUser?.uid ?? '',
          authorName: activeUser?.name ?? '',
          authorRole: activeUser?.role.displayName ?? 'Medical Doctor',
          authorDepartment: visitType.displayName,
          createdAt: DateTime.now(),
          planOrders: PlanOrdersData(
            investigations: InvestigationOrdersData(),
            procedures: ProcedureOrdersData(),
            nursingInstructions: planCtrl.text.trim(),
            followUpPlan: planCtrl.text.trim(),
          ),
        ),
      ));
    }
    if (failed.isNotEmpty) {
      AppToast.error(
        'Visit opened, not all of it saved',
        'Not saved: ${failed.join('; ')}. Enter them on the chart.',
      );
    }
  }

  Future<void> _saveEncounter() async {
    if (!_formKey.currentState!.validate()) return;
    if (_isSaving) return;
    // Read before the visit is opened: a decimal comma is read ("39,8"), and
    // anything else that is not a number is refused by name, not dropped.
    final unreadable = ClinicalNumber.unreadable(
      wholes: {'Heart rate': hrCtrl.text, 'SpO2': spo2Ctrl.text},
      decimals: {
        'Temperature': tempCtrl.text,
        'Weight': weightCtrl.text,
        'Height': heightCtrl.text,
        'MUAC': muacCtrl.text,
      },
    );
    if (unreadable.isNotEmpty) {
      AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(unreadable));
      return;
    }

    setState(() => _isSaving = true);
    try {
      final patientCtrl = Get.find<PatientController>();
      final authCtrl = Get.find<AuthController>();
      final activeUser = authCtrl.user.value;
      final activeType = isDaycare ? ServiceType.admission : type;

    // Check if this is an admission
    final isAdmission = activeType == ServiceType.admission;

    // Build Visit ID if entered
    String? visitId;
    if (visitDigitsCtrl.text.isNotEmpty) {
      final day = selectedDateTime.day.toString().padLeft(2, '0');
      final month = selectedDateTime.month.toString().padLeft(2, '0');
      final year = (selectedDateTime.year % 100).toString().padLeft(2, '0');
      final rawSeq = visitDigitsCtrl.text.trim();
      final numSeq = int.tryParse(rawSeq);
      final formattedSeq = numSeq != null ? numSeq.toString().padLeft(3, '0') : rawSeq;
      visitId = '$day.$month.$year.$formattedSeq';
    }

    final allergiesVal = allergiesCtrl.text.trim().isNotEmpty ? allergiesCtrl.text.trim() : null;
    // Without triage_patient the encounter is created untriaged rather than
    // rejected: guard_encounter_transitions refuses ANY insert carrying a
    // triage level, so sending one here would fail the whole ER encounter.
    final canTriage = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.triagePatient);
    final triageVal =
        (activeType == ServiceType.er && canTriage) ? selectedTriageLevel : null;
    
    String? referralSourceVal = activeType == ServiceType.er ? selectedReferralSource : null;
    String? referringFacilityVal;
    if (activeType == ServiceType.er) {
      if (selectedReferralSource == 'Other Hospital') {
        final spec = referralDetailsCtrl.text.trim();
        referringFacilityVal = spec.isNotEmpty ? spec : null;
        referralSourceVal = spec.isNotEmpty ? 'Other Hospital: $spec' : 'Other Hospital';
      } else if (selectedReferralSource == 'Other') {
        final spec = referralDetailsCtrl.text.trim();
        referralSourceVal = spec.isNotEmpty ? 'Other: $spec' : 'Other';
      }
    }

    String? arrivalModeVal = activeType == ServiceType.er ? selectedArrivalMode : null;
    if (activeType == ServiceType.er && selectedArrivalMode == 'Other' && arrivalModeDetailsCtrl.text.trim().isNotEmpty) {
      arrivalModeVal = 'Other: ${arrivalModeDetailsCtrl.text.trim()}';
    }

    String? arrivalMobilityVal = activeType == ServiceType.er ? selectedArrivalMobility : null;
    if (activeType == ServiceType.er && selectedArrivalMobility == 'Other' && arrivalMobilityDetailsCtrl.text.trim().isNotEmpty) {
      arrivalMobilityVal = 'Other: ${arrivalMobilityDetailsCtrl.text.trim()}';
    }

    String? accompaniedByVal = activeType == ServiceType.er ? selectedAccompaniedBy : null;
    if (activeType == ServiceType.er && selectedAccompaniedBy == 'Other' && accompaniedByDetailsCtrl.text.trim().isNotEmpty) {
      accompaniedByVal = 'Other: ${accompaniedByDetailsCtrl.text.trim()}';
    }

    final isCheckingIn = existingEncounter != null && existingEncounter!.isAdmissionScheduled == true;
    final isScheduledMode = (type != ServiceType.er) &&
        (_isFutureDate || (isAdmissionScheduled && !isCheckingIn));

    if (isScheduledMode) {
        // Scheduled Future Encounter Mode
        if (existingEncounter != null) {
          final updated = existingEncounter!.copyWith(
            type: activeType,
            isDaycare: isDaycare,
            timestamp: selectedDateTime,
            isAdmissionScheduled: true,
            isNoShow: false,
            parentEncounterId: parentEncounterId,
            wardNumber: wardCtrl.text.isNotEmpty ? wardCtrl.text.trim() : null,
            bedNumber: bedCtrl.text.trim().isNotEmpty ? bedCtrl.text.trim() : null,
            triageLevel: triageVal,
            referralSource: referralSourceVal,
            referringFacility: referringFacilityVal,
            arrivalMode: arrivalModeVal,
            arrivalMobility: arrivalMobilityVal,
            accompaniedBy: accompaniedByVal,
          );
          await patientCtrl.updateEncounter(updated, before: existingEncounter!);
        } else {
          final enc = ClinicalService(
            id: '',
            patientId: patientId,
            type: activeType,
            isDaycare: isDaycare,
            timestamp: selectedDateTime,
            createdBy: activeUser?.uid,
            isAdmissionScheduled: true,
            isNoShow: false,
            parentEncounterId: parentEncounterId,
            wardNumber: wardCtrl.text.isNotEmpty ? wardCtrl.text.trim() : null,
            bedNumber: bedCtrl.text.trim().isNotEmpty ? bedCtrl.text.trim() : null,
            triageLevel: triageVal,
            referralSource: referralSourceVal,
            referringFacility: referringFacilityVal,
            arrivalMode: arrivalModeVal,
            arrivalMobility: arrivalMobilityVal,
            accompaniedBy: accompaniedByVal,
          );
          await patientCtrl.addEncounter(enc);
        }
      } else {
        // Active Encounter (Logged now or checked in)
        if (existingEncounter != null &&
            isCheckingIn &&
            existingEncounter!.type == ServiceType.opd) {
          // An outpatient arrives through set_opd_visit_state: it keeps the
          // booked time and stamps the arrival. A whole-row save would drop
          // the booking and take the booked time as the arrival.
          final visit = existingEncounter!;
          if (visitId != null && visitId != visit.visitId) {
            await patientCtrl.updateEncounter(
              visit.copyWith(visitId: visitId),
              before: visit,
            );
          }
          try {
            await patientCtrl.patientRepo
                .setOpdVisitState(
                  visit.id,
                  OpdVisitState.waiting,
                  expected: visit.opdState,
                );
          } catch (e) {
            AppToast.error('Not Checked In', '$e'.replaceFirst('Bad state: ', ''));
            rethrow;
          }
          await _recordArrivalEntries(
            visit.id,
            visitType: activeType,
            takenAt: DateTime.now(),
            allergies: allergiesVal,
          );
        } else if (existingEncounter != null && isCheckingIn && isAdmission) {
          // A booked admission arrives through check_in_admission: now, by
          // the database's clock, into the bed chosen. The form used to
          // take the arrival from the date the admission was booked on.
          final visit = existingEncounter!;
          final wardKey = wardCtrl.text.trim();
          final wardId = patientCtrl.wards
              .firstWhereOrNull((w) => w.id == wardKey || w.name.toLowerCase() == wardKey.toLowerCase())
              ?.id;
          await patientCtrl.checkInAdmission(
            encounterId: visit.id,
            wardId: wardId,
            bed: bedCtrl.text.trim().isEmpty ? null : bedCtrl.text.trim(),
          );
          // The rest of what the desk took, field by field.
          await patientCtrl.updateEncounter(
            visit.copyWith(
              isDaycare: isDaycare,
              visitId: visitId,
              referralSource: referralSourceVal,
              referringFacility: referringFacilityVal,
              arrivalMode: arrivalModeVal,
              arrivalMobility: arrivalMobilityVal,
              accompaniedBy: accompaniedByVal,
            ),
            before: visit,
          );
          await _recordArrivalEntries(
            visit.id,
            visitType: activeType,
            takenAt: DateTime.now(),
            allergies: allergiesVal,
          );
        } else if (existingEncounter != null) {
          final updated = existingEncounter!.copyWith(
            type: activeType,
            isDaycare: isDaycare,
            wardNumber: wardCtrl.text.isNotEmpty ? wardCtrl.text.trim() : null,
            bedNumber: bedCtrl.text.trim().isNotEmpty ? bedCtrl.text.trim() : null,
            timestamp: selectedDateTime,
            admissionDateTime: isAdmission ? selectedDateTime : null,
            isAdmissionScheduled: false,
            isNoShow: false,
            visitId: visitId,
            triageLevel: triageVal,
            referralSource: referralSourceVal,
            referringFacility: referringFacilityVal,
            arrivalMode: arrivalModeVal,
            arrivalMobility: arrivalMobilityVal,
            accompaniedBy: accompaniedByVal,
          );
          await patientCtrl.updateEncounter(updated, before: existingEncounter!);
          // What was taken at the desk belongs to the visit being opened.
          if (isCheckingIn) {
            await _recordArrivalEntries(
              updated.id,
              visitType: activeType,
              takenAt: selectedDateTime,
              allergies: allergiesVal,
            );
          }
        } else {
          final enc = ClinicalService(
            id: '',
            patientId: patientId,
            type: activeType,
            isDaycare: isDaycare,
            timestamp: selectedDateTime,
            admissionDateTime: isAdmission ? selectedDateTime : null,
            isAdmissionScheduled: false,
            isNoShow: false,
            wardNumber: wardCtrl.text.isNotEmpty ? wardCtrl.text.trim() : null,
            // The bed field, not the ward's: an empty bed was saved as ''.
            bedNumber: bedCtrl.text.trim().isNotEmpty ? bedCtrl.text.trim() : null,
            createdBy: activeUser?.uid,
            parentEncounterId: parentEncounterId,
            visitId: visitId,
            triageLevel: triageVal,
            referralSource: referralSourceVal,
            referringFacility: referringFacilityVal,
            arrivalMode: arrivalModeVal,
            arrivalMobility: arrivalMobilityVal,
            accompaniedBy: accompaniedByVal,
          );
          final encId = await patientCtrl.addEncounter(enc);

          await _recordArrivalEntries(
            encId,
            visitType: activeType,
            takenAt: selectedDateTime,
            allergies: allergiesVal,
          );
        }
      }

      // Saved: the chart no longer holds unsaved work.
      if (mounted) {
        PatientScope.sessionOrFocused(context)
            .drafts
            .discard('encounter:${existingEncounter?.id ?? 'new'}:$patientId');
      }

      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      // Notification handled by patientCtrl
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // A closed visit is read-only (ClinicalService.isClosed): its details
    // are not edited, from the chart, the history or a link.
    if (existingEncounter?.isClosed ?? false) {
      return Scaffold(
        appBar: AppBar(
          title: Text('Edit ${existingEncounter!.type.displayName}'),
          leading: IconButton(
            icon: const Icon(LucideIcons.arrowLeft),
            onPressed: () => context.goBack(
              fallback: AppLinks.patient(existingEncounter!.patientId),
            ),
          ),
        ),
        body: AppEmptyState(
          key: const ValueKey('encounter-form-closed'),
          icon: LucideIcons.lock,
          title: 'This visit is closed',
          message: 'A closed visit\'s details are not changed. Revert the '
              'discharge to reopen it first.',
          action: OutlinedButton(
            onPressed: () => context.goBack(
              fallback: AppLinks.patient(existingEncounter!.patientId),
            ),
            child: const Text('Back'),
          ),
        ),
      );
    }

    final patientCtrl = Get.find<PatientController>();
    final patient = patientCtrl.patients.firstWhereOrNull((p) => p.id == patientId) ?? PatientScope.of(context).selectedPatient.value;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final isCheckingIn = existingEncounter != null && existingEncounter!.isAdmissionScheduled == true;
    final isScheduledMode = (type != ServiceType.er) &&
        (_isFutureDate || (isAdmissionScheduled && !isCheckingIn));

    final titleLabel = existingEncounter != null
        ? (isCheckingIn
            ? 'Check In ${isDaycare ? 'Daycare' : type.displayName}'
            : isScheduledMode
                ? 'Reschedule ${isDaycare ? 'Daycare' : type.displayName}'
                : 'Edit ${isDaycare ? 'Daycare Admission' : type.displayName}')
        : (isScheduledMode
            ? 'Schedule ${isDaycare ? 'Daycare Admission' : type.displayName}'
            : 'Log ${type.displayName}');

    final accentColor = _getServiceColor();

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: Text(
          titleLabel,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        centerTitle: false,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowLeft),
          onPressed: () => context.goBack(
            fallback: patientId.isNotEmpty ? AppLinks.patient(patientId) : AppLinks.dashboard,
          ),
        ),
      ),
      body: patient == null
          ? const Center(child: Text('Patient record not found'))
          : Form(
              key: _formKey,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20.0),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 860),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // HERO PATIENT BANNER
                        _buildHeroPatientCard(context, patient, accentColor),
                        const SizedBox(height: 16),

                        // RELATIONAL LINK BANNER
                        if (parentEncounterId != null) ...[
                          _buildLinkedInfoBanner(context),
                          const SizedBox(height: 16),
                        ],

                        // CARD 1: DATE & TIME SELECTOR & Visit ID (Visit ID hidden if scheduled/future)
                        _buildDateTimeAndIdCard(context, isScheduledMode, accentColor),
                        const SizedBox(height: 20),

                        // IF FUTURE DATE / SCHEDULED MODE: SHOW LIGHTWEIGHT NOTES INPUT
                        if (isScheduledMode) ...[
                          _buildScheduledNotesCard(context, accentColor),
                        ] else ...[
                          // CARD 2: ADMISSION CONFIG (If Admission)
                          if (type == ServiceType.admission) ...[
                            _buildAdmissionConfigCard(context, accentColor),
                            const SizedBox(height: 20),
                          ],

                          // CARD 3: FULL CLINICAL FORM CONTENT
                          if (type == ServiceType.admission) ...[
                            _buildAdmissionClinicalCard(context, isCheckIn: isCheckingIn, accentColor: accentColor),
                          ] else ...[
                            _buildClinicalDetailsCard(context, isCheckIn: isCheckingIn, accentColor: accentColor),
                          ],
                        ],
                        const SizedBox(height: 24),

                        // BOTTOM ACTION BAR
                        _buildActionBar(context, isScheduledMode, isCheckingIn, accentColor),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  // --- HERO PATIENT BANNER ---
  Widget _buildHeroPatientCard(BuildContext context, Patient patient, Color accentColor) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final initials = patient.name.trim().isNotEmpty
        ? patient.name.trim().split(' ').map((e) => e[0]).take(2).join().toUpperCase()
        : 'P';

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Container(
            height: 5,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [accentColor, accentColor.withValues(alpha: 0.6)],
              ),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [accentColor, accentColor.withValues(alpha: 0.7)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: accentColor.withValues(alpha: 0.3),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      initials,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              patient.name,
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                            decoration: BoxDecoration(
                              color: accentColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: accentColor.withValues(alpha: 0.3)),
                            ),
                            child: Text(
                              isDaycare ? 'DAYCARE' : type.displayName.toUpperCase(),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                color: accentColor,
                                letterSpacing: 0.5,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${patient.gender.displayName} • ${patient.ageString}  |  DOB: ${DateFormat('MMM dd, yyyy').format(patient.dateOfBirth)}  |  ID: ${patient.nationalId.isNotEmpty ? patient.nationalId : "N/A"}',
                        style: TextStyle(
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLinkedInfoBanner(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF8B5CF6).withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF8B5CF6).withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: const Color(0xFF8B5CF6).withValues(alpha: 0.15),
              shape: BoxShape.circle,
            ),
            child: const Icon(LucideIcons.link, size: 15, color: Color(0xFF8B5CF6)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Relational Link Active: This new record is linked to a previous clinical encounter.',
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey[300] : const Color(0xFF6D28D9),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- CARD 1: DATE & TIME SELECTOR & Visit ID ---
  Widget _buildDateTimeAndIdCard(BuildContext context, bool isScheduledMode, Color accentColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Generate current visit ID prefix dynamically
    final day = selectedDateTime.day.toString().padLeft(2, '0');
    final month = selectedDateTime.month.toString().padLeft(2, '0');
    final year = (selectedDateTime.year % 100).toString().padLeft(2, '0');
    final prefix = '$day.$month.$year.';

    final isToday = DateUtils.isSameDay(selectedDateTime, DateTime.now());
    final isFuture = _isFutureDate;

    final statusText = isToday
        ? 'Log Date: Today'
        : (isFuture ? 'Scheduled Future Date' : 'Historical Date');
    final statusColor = isToday
        ? const Color(0xFF10B981)
        : (isFuture ? const Color(0xFF3B82F6) : const Color(0xFFF59E0B));

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Section Title
          _buildCardHeader(
            context,
            title: 'Encounter Date & Time',
            icon: LucideIcons.calendarClock,
            color: accentColor,
          ),
          const SizedBox(height: 16),

          // Interactive Date Picker Banner
          InkWell(
            onTap: () async {
              final picked = await showBoardDateTimePicker(
                context: context,
                pickerType: DateTimePickerType.datetime,
                initialDate: selectedDateTime,
              );
              if (picked != null) {
                setState(() => selectedDateTime = picked);
              }
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: accentColor.withValues(alpha: isDark ? 0.1 : 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: accentColor.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accentColor.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(LucideIcons.calendar, size: 20, color: accentColor),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Selected Date & Time',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          DateFormat('EEEE, MMM dd, yyyy • HH:mm').format(selectedDateTime),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: statusColor.withValues(alpha: 0.3)),
                    ),
                    child: Text(
                      statusText,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: statusColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(LucideIcons.chevronRight, size: 18, color: Colors.grey[400]),
                ],
              ),
            ),
          ),

          // Visit ID Entry field — Hidden when future date / scheduled mode is active
          if (!isScheduledMode) ...[
            const SizedBox(height: 18),
            Text(
              'Visit identifier',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[300] : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Date prefix ($prefix) is dynamically set based on selected encounter date.',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: visitDigitsCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Visit ID (Sequence number)',
                prefixText: prefix,
                prefixStyle: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
                  color: isDark ? Colors.tealAccent : const Color(0xFF0D9488),
                ),
                counterText: '',
                hintText: '001',
                border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                prefixIcon: const Icon(LucideIcons.barcode, size: 18),
              ),
              validator: (val) {
                if (val == null || val.isEmpty) return null;
                if (int.tryParse(val) == null || int.parse(val) <= 0) {
                  return 'Must be a valid positive number';
                }
                return null;
              },
            ),
          ],
        ],
      ),
    );
  }

  // --- SCHEDULED FUTURE ENCOUNTER NOTES CARD ---
  Widget _buildScheduledNotesCard(BuildContext context, Color accentColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: accentColor.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accentColor.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.info, size: 20, color: accentColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Scheduled Encounter Mode',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: accentColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'A future date is selected. Visit ID and full clinical inputs are hidden now and will be captured when the patient checks in on the scheduled date.',
                        style: TextStyle(fontSize: 11, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),

          _buildCardHeader(
            context,
            title: 'Pre-Visit Notes & Reason for Visit (Optional)',
            icon: LucideIcons.fileText,
            color: accentColor,
          ),
          const SizedBox(height: 14),

          TextFormField(
            controller: planCtrl,
            decoration: const InputDecoration(
              labelText: 'Scheduled Pre-Visit Notes / Reason for Visit (Optional)',
              hintText: 'e.g. Scheduled for post-op wound inspection & lab workup',
              border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
              prefixIcon: Icon(LucideIcons.clipboardList, size: 18),
            ),
            maxLines: 4,
          ),
        ],
      ),
    );
  }

  // --- CARD 2: ADMISSION CONFIG (FOR INPATIENT/DAYCARE) ---
  Widget _buildAdmissionConfigCard(BuildContext context, Color accentColor) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final patientCtrl = Get.find<PatientController>();
    final wards = patientCtrl.wards;

    if (selectedWardId == null && wardCtrl.text.isNotEmpty) {
      final matched = wards.firstWhereOrNull(
        (w) => w.id == wardCtrl.text || w.name == wardCtrl.text,
      );
      if (matched != null) {
        selectedWardId = matched.id;
      }
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            context,
            title: 'Admission Settings & Location Allocation',
            icon: LucideIcons.building,
            color: accentColor,
          ),
          const SizedBox(height: 16),

          // Daycare & Timing Row
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  title: const Text('Daycare Admission', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  subtitle: const Text('No overnight stay required', style: TextStyle(fontSize: 11, color: Colors.grey)),
                  value: isDaycare,
                  onChanged: (val) {
                    setState(() {
                      isDaycare = val ?? false;
                    });
                  },
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: admissionTiming,
                  decoration: const InputDecoration(
                    labelText: 'Timing / Schedule',
                    border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                  ),
                  items: const [
                    DropdownMenuItem(value: 'now', child: Text('Direct Admission (Now)')),
                    DropdownMenuItem(value: 'later', child: Text('Scheduled for Later')),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        admissionTiming = val;
                        isAdmissionScheduled = (val == 'later');
                      });
                    }
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Ward & Bed Inputs
          Row(
            children: [
              Expanded(
                child: wards.isEmpty
                    ? TextFormField(
                        controller: wardCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Ward (e.g. Ward 4)',
                          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                          prefixIcon: Icon(LucideIcons.building, size: 18),
                        ),
                        validator: (val) => (!isAdmissionScheduled && (val == null || val.isEmpty)) ? 'Required' : null,
                      )
                    : DropdownButtonFormField<String>(
                        initialValue: selectedWardId,
                        decoration: const InputDecoration(
                          labelText: 'Ward Selection',
                          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                          prefixIcon: Icon(LucideIcons.building, size: 18),
                        ),
                        items: [
                          ...wards.map((w) => DropdownMenuItem<String>(
                                value: w.id,
                                child: Text('${w.name} (${w.code})'),
                              )),
                        ],
                        validator: (val) => (!isAdmissionScheduled && val == null) ? 'Required' : null,
                        onChanged: (val) {
                          setState(() {
                            selectedWardId = val;
                            wardCtrl.text = val ?? '';
                          });
                        },
                      ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: TextFormField(
                  controller: bedCtrl,
                  decoration: const InputDecoration(
                    // A bed is its number on the ward, or Overflow when
                    // every bed is taken (encounters_take_bed).
                    labelText: 'Bed number, or Overflow',
                    hintText: 'e.g. 12',
                    border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                    prefixIcon: Icon(LucideIcons.bed, size: 18),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // --- CARD 3: CLINICAL DETAILS CARD (OPD / ER) ---
  Widget _buildClinicalDetailsCard(BuildContext context, {bool isCheckIn = false, required Color accentColor}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Editing an already-logged encounter only updates administrative fields
    // (ward/bed/date/triage/etc. handled elsewhere in this form) — diagnosis,
    // treatment plan, allergies, vitals & attachments are captured once via
    // clinical entries and aren't re-editable from this screen. Check-in
    // (first-time capture for a previously scheduled encounter) still needs
    // them.
    final isEditingLoggedEncounter = existingEncounter != null && !isCheckIn;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (isCheckIn) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
              ),
              child: const Row(
                children: [
                  Icon(LucideIcons.userCheck, size: 18, color: Color(0xFF10B981)),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Patient Arrival Check-in Mode: Enter Visit ID above and fill clinical observations below.',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF10B981)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],

          _buildCardHeader(
            context,
            title: 'Clinical Impressions & Notes',
            icon: LucideIcons.stethoscope,
            color: accentColor,
          ),
          const SizedBox(height: 16),

          if (type == ServiceType.er) ...[
            Text(
              'Emergency Triage Category',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.grey[300] : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: ErTriageLevel.values.map((level) {
                final isSelected = selectedTriageLevel == level;
                return ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(level.icon, size: 14, color: isSelected ? Colors.white : level.color),
                      const SizedBox(width: 6),
                      Text(
                        level.shortName,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: isSelected ? Colors.white : (isDark ? Colors.grey[200] : Colors.grey[800]),
                        ),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  color: AppChip.fill(context, selected: level.color, unselected: level.color.withValues(alpha: isDark ? 0.2 : 0.08)),
                  side: BorderSide(
                    color: isSelected ? level.color : level.color.withValues(alpha: 0.4),
                    width: isSelected ? 2 : 1,
                  ),
                  onSelected: Get.isRegistered<AuthController>() &&
                          Get.find<AuthController>()
                              .can(AppPermissions.triagePatient)
                      ? (selected) {
                          if (selected) {
                            setState(() {
                              selectedTriageLevel = level;
                            });
                          }
                        }
                      : null,
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 12),

            // ARRIVAL INFORMATION SECTION
            Row(
              children: [
                Icon(
                  LucideIcons.truck,
                  size: 16,
                  color: isDark ? const Color(0xFF93C5FD) : const Color(0xFF1D4ED8),
                ),
                const SizedBox(width: 8),
                Text(
                  'Arrival Information',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 1. Source of Referral
            Text(
              '1. Source of Referral (Where patient came from)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.grey[300] : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _referralSources.map((item) {
                final String label = item['label'] as String;
                final IconData icon = item['icon'] as IconData;
                final isSelected = selectedReferralSource == label;
                return ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 13,
                        color: isSelected
                            ? Colors.white
                            : (isDark ? Colors.grey[400] : const Color(0xFF64748B)),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          color: isSelected
                              ? Colors.white
                              : (isDark ? Colors.grey[200] : Colors.grey[800]),
                        ),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  color: AppChip.fill(context, selected: AppTheme.actionBright, unselected: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                  side: BorderSide(
                    color: isSelected
                        ? AppTheme.action
                        : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                  ),
                  onSelected: (selected) {
                    if (selected) setState(() => selectedReferralSource = label);
                  },
                );
              }).toList(),
            ),
            if (selectedReferralSource == 'Other Hospital' || selectedReferralSource == 'Other') ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: referralDetailsCtrl,
                decoration: InputDecoration(
                  labelText: selectedReferralSource == 'Other Hospital'
                      ? 'Specify Hospital Name *'
                      : 'Specify Referral Source Details *',
                  hintText: selectedReferralSource == 'Other Hospital'
                      ? 'e.g. Al-Shifa Hospital / Nasser Hospital'
                      : 'Enter details...',
                  prefixIcon: const Icon(LucideIcons.hospital, size: 16),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 12),

            // 2. Mode of Arrival
            Text(
              '2. Mode of Arrival (Transport vehicle/method used)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.grey[300] : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _arrivalModes.map((item) {
                final String label = item['label'] as String;
                final IconData icon = item['icon'] as IconData;
                final isSelected = selectedArrivalMode == label;
                return ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 13,
                        color: isSelected
                            ? Colors.white
                            : (isDark ? Colors.grey[400] : const Color(0xFF64748B)),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          color: isSelected
                              ? Colors.white
                              : (isDark ? Colors.grey[200] : Colors.grey[800]),
                        ),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  color: AppChip.fill(context, selected: const Color(0xFF0D9488), unselected: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                  side: BorderSide(
                    color: isSelected
                        ? const Color(0xFF0F766E)
                        : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                  ),
                  onSelected: (selected) {
                    if (selected) setState(() => selectedArrivalMode = label);
                  },
                );
              }).toList(),
            ),
            if (selectedArrivalMode == 'Other') ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: arrivalModeDetailsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Specify Mode of Arrival Details *',
                  hintText: 'e.g. Helicopter / Boat / Scooter',
                  prefixIcon: Icon(LucideIcons.truck, size: 16),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 12),

            // 3. Arrival Mobility
            Text(
              '3. Arrival Mobility (Physical status upon entry)',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.grey[300] : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _arrivalMobilities.map((item) {
                final String label = item['label'] as String;
                final IconData icon = item['icon'] as IconData;
                final isSelected = selectedArrivalMobility == label;
                return ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 13,
                        color: isSelected
                            ? Colors.white
                            : (isDark ? Colors.grey[400] : const Color(0xFF64748B)),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          color: isSelected
                              ? Colors.white
                              : (isDark ? Colors.grey[200] : Colors.grey[800]),
                        ),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  color: AppChip.fill(context, selected: const Color(0xFF8B5CF6), unselected: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                  side: BorderSide(
                    color: isSelected
                        ? const Color(0xFF7C3AED)
                        : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                  ),
                  onSelected: (selected) {
                    if (selected) setState(() => selectedArrivalMobility = label);
                  },
                );
              }).toList(),
            ),
            if (selectedArrivalMobility == 'Other') ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: arrivalMobilityDetailsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Specify Arrival Mobility Details *',
                  hintText: 'e.g. Immobile / Custom support device',
                  prefixIcon: Icon(LucideIcons.activity, size: 16),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 12),

            // 4. Accompanied By
            Text(
              '4. Accompanied By',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: isDark ? Colors.grey[300] : const Color(0xFF475569),
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _accompaniedByOptions.map((item) {
                final String label = item['label'] as String;
                final IconData icon = item['icon'] as IconData;
                final isSelected = selectedAccompaniedBy == label;
                return ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        icon,
                        size: 13,
                        color: isSelected
                            ? Colors.white
                            : (isDark ? Colors.grey[400] : const Color(0xFF64748B)),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          color: isSelected
                              ? Colors.white
                              : (isDark ? Colors.grey[200] : Colors.grey[800]),
                        ),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  color: AppChip.fill(context, selected: const Color(0xFFE11D48), unselected: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
                  side: BorderSide(
                    color: isSelected
                        ? const Color(0xFFBE123C)
                        : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                  ),
                  onSelected: (selected) {
                    if (selected) setState(() => selectedAccompaniedBy = label);
                  },
                );
              }).toList(),
            ),
            if (selectedAccompaniedBy == 'Other') ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: accompaniedByDetailsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Specify Accompanied Details *',
                  hintText: 'e.g. Neighbor / Bystander / NGO Staff',
                  prefixIcon: Icon(LucideIcons.userCheck, size: 16),
                  isDense: true,
                ),
              ),
            ],
            const SizedBox(height: 16),
          ],

          if (type != ServiceType.er) ...[
            TextFormField(
              controller: complaintCtrl,
              decoration: const InputDecoration(
                labelText: 'Chief Complaint',
                hintText: 'e.g. Acute severe headache and dizziness',
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                prefixIcon: Icon(LucideIcons.messageSquare, size: 18),
              ),
              maxLines: 2,
              validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 14),
          ],

          if (!isEditingLoggedEncounter) ...[
            TextFormField(
              controller: allergiesCtrl,
              decoration: InputDecoration(
                labelText: 'Known Allergies',
                hintText: 'e.g. Penicillin, Latex, NSAIDs, Peanuts (or NKDA)',
                border: const OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                prefixIcon: const Icon(LucideIcons.shieldAlert, size: 18),
                // Typed here for speed at intake; each new entry joins the
                // structured allergy record as unverified, for a clinician
                // to confirm (docs/allergy-design.md).
                helperText: allergiesCtrl.text.trim().isEmpty
                    ? 'Not recorded. Type what the patient reports, or NKDA.'
                    : 'New entries join the allergy record as unverified, to be confirmed.',
                helperMaxLines: 2,
                helperStyle: TextStyle(
                  color: allergiesCtrl.text.trim().isEmpty ? Colors.grey : const Color(0xFFEF4444),
                  fontWeight: allergiesCtrl.text.trim().isEmpty ? FontWeight.normal : FontWeight.bold,
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),

            TextFormField(
              controller: diagCtrl,
              decoration: const InputDecoration(
                labelText: 'General / Working Diagnosis',
                hintText: 'e.g. Hypertensive urgencies / Migraine',
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                prefixIcon: Icon(LucideIcons.activity, size: 18),
              ),
              maxLines: 2,
              validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 14),

            TextFormField(
              controller: planCtrl,
              decoration: const InputDecoration(
                labelText: 'Treatment Plan / Clinical Orders',
                hintText: 'e.g. Administer Amlodipine 5mg, order CBC & Lipid Profile',
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                prefixIcon: Icon(LucideIcons.clipboardList, size: 18),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 20),

            // VITALS SECTION
            _buildCardHeader(
              context,
              title: 'Admitting Vital Signs (Optional)',
              icon: LucideIcons.heartPulse,
              color: const Color(0xFFEF4444),
            ),
            const SizedBox(height: 12),
            _buildVitalsFieldsGrid(),
            const SizedBox(height: 20),

            // ANTHROPOMETRICS SECTION
            _buildCardHeader(
              context,
              title: 'Admitting Anthropometric Data (Optional)',
              icon: LucideIcons.scale,
              color: const Color(0xFF10B981),
            ),
            const SizedBox(height: 12),
            _buildAnthropometricsFieldsGrid(),
            const SizedBox(height: 20),

            // ATTACHMENTS SECTION
            AttachmentSection(
              attachments: attachments,
              title: 'Encounter Attachments & Documents',
              onAttachmentsChanged: (urls) {
                setState(() {
                  attachments = urls;
                });
              },
            ),
          ],
        ],
      ),
    );
  }

  // --- CARD 3: ADMISSION CLINICAL DETAILS ---
  Widget _buildAdmissionClinicalCard(BuildContext context, {bool isCheckIn = false, required Color accentColor}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // See _buildClinicalDetailsCard's isEditingLoggedEncounter comment.
    final isEditingLoggedEncounter = existingEncounter != null && !isCheckIn;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildCardHeader(
            context,
            title: 'Admitting Clinical Notes',
            icon: LucideIcons.stethoscope,
            color: accentColor,
          ),
          const SizedBox(height: 16),

          TextFormField(
            controller: complaintCtrl,
            decoration: const InputDecoration(
              labelText: 'Admitting Chief Complaint',
              hintText: 'e.g. Severe abdominal pain right lower quadrant',
              border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
              prefixIcon: Icon(LucideIcons.messageSquare, size: 18),
            ),
            maxLines: 2,
            validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
          ),
          const SizedBox(height: 14),

          if (!isEditingLoggedEncounter) ...[
            TextFormField(
              controller: diagCtrl,
              decoration: const InputDecoration(
                labelText: 'Admitting Diagnosis',
                hintText: 'e.g. Acute Appendicitis',
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                prefixIcon: Icon(LucideIcons.activity, size: 18),
              ),
              maxLines: 2,
              validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 14),

            TextFormField(
              controller: planCtrl,
              decoration: const InputDecoration(
                labelText: 'Initial Management Plan & Instructions',
                hintText: 'e.g. NPO, IV Fluids, prepare for Appendectomy',
                border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                prefixIcon: Icon(LucideIcons.clipboardList, size: 18),
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 20),

            // VITALS SECTION
            _buildCardHeader(
              context,
              title: 'Admitting Vital Signs (Optional)',
              icon: LucideIcons.heartPulse,
              color: const Color(0xFFEF4444),
            ),
            const SizedBox(height: 12),
            _buildVitalsFieldsGrid(),
            const SizedBox(height: 20),

            // ANTHROPOMETRICS SECTION
            _buildCardHeader(
              context,
              title: 'Admitting Anthropometric Data (Optional)',
              icon: LucideIcons.scale,
              color: const Color(0xFF10B981),
            ),
            const SizedBox(height: 12),
            _buildAnthropometricsFieldsGrid(),
            const SizedBox(height: 20),

            // ATTACHMENTS SECTION
            AttachmentSection(
              attachments: attachments,
              title: 'Admission Attachments & Documents',
              onAttachmentsChanged: (urls) {
                setState(() {
                  attachments = urls;
                });
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildVitalsFieldsGrid() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: bpCtrl,
                decoration: const InputDecoration(
                  labelText: 'Blood Pressure',
                  hintText: 'e.g. 120/80',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                  prefixIcon: Icon(LucideIcons.activity, size: 18, color: Colors.purpleAccent),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: TextFormField(
                controller: hrCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Heart Rate (bpm)',
                  hintText: 'e.g. 72',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                  prefixIcon: Icon(LucideIcons.heart, size: 18, color: Colors.redAccent),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: tempCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Temperature (°C)',
                  hintText: 'e.g. 36.8',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                  prefixIcon: Icon(LucideIcons.thermometer, size: 18, color: Colors.orangeAccent),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: TextFormField(
                controller: spo2Ctrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'SpO2 (%)',
                  hintText: 'e.g. 98',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                  prefixIcon: Icon(LucideIcons.gauge, size: 18, color: Colors.blueAccent),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildAnthropometricsFieldsGrid() {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextFormField(
                controller: weightCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Weight (kg)',
                  hintText: 'e.g. 70.5',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                  prefixIcon: Icon(LucideIcons.weight, size: 18, color: Colors.tealAccent),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: TextFormField(
                controller: heightCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Height (cm)',
                  hintText: 'e.g. 175',
                  border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
                  prefixIcon: Icon(LucideIcons.ruler, size: 18, color: Colors.indigoAccent),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: muacCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'MUAC (Mid-Upper Arm Circumference) (cm)',
            hintText: 'e.g. 24.5',
            border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(10))),
            prefixIcon: Icon(LucideIcons.circle, size: 18, color: Colors.amberAccent),
          ),
        ),
      ],
    );
  }

  // --- HELPER: CARD HEADER WITH BADGE ICON ---
  Widget _buildCardHeader(
    BuildContext context, {
    required String title,
    required IconData icon,
    required Color color,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, size: 16, color: color),
        ),
        const SizedBox(width: 10),
        Text(
          title,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  // --- BOTTOM ACTION BAR ---
  Widget _buildActionBar(BuildContext context, bool isScheduledMode, bool isCheckingIn, Color accentColor) {
    final label = isScheduledMode
        ? 'Schedule Encounter'
        : isCheckingIn
            ? 'Check In Patient'
            : 'Save Encounter Record';

    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        OutlinedButton.icon(
          icon: const Icon(LucideIcons.x, size: 16),
          label: const Text('Cancel'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _isSaving
              ? null
              : () => context.goBack(
                  fallback: patientId.isNotEmpty ? AppLinks.patient(patientId) : AppLinks.dashboard,
                ),
        ),
        const SizedBox(width: 14),
        ElevatedButton.icon(
          icon: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(LucideIcons.check, size: 18),
          label: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: accentColor,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            elevation: 2,
          ),
          onPressed: _isSaving ? null : _saveEncounter,
        ),
      ],
    );
  }
}
