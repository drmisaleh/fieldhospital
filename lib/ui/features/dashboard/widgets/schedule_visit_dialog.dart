import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/presenting_complaint.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/care_unit_routing.dart';
import '../../../../data/models/er_room.dart';
import '../../../../data/models/er_vital_signals.dart';
import 'care_unit_pickers.dart';
import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../app/routes/app_links.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../common/widgets/presenting_complaint_picker.dart';
import '../../patient/widgets/opd/opd_visit_actions.dart'
    show opdArrivedStates, opdVisitBesideWalkIn;
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/encounter/encounter_attending_line.dart';
import 'package:fieldhospital/app/utils/clinical_number.dart';
import 'package:fieldhospital/ui/design_system/design_system.dart';

/// Shows a modal dialog to start an active ER Visit immediately with Visit ID input.
/// Shows a modal dialog to start an active ER Visit immediately with Visit ID input.
/// On small screens (< 640px), opens as a bottom sheet.
Future<void> showStartErVisitDialog(BuildContext context) async {
  final isMobile = MediaQuery.of(context).size.width < 640;
  if (isMobile) {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => const StartErVisitDialog(),
    );
  } else {
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => const StartErVisitDialog(),
    );
  }
}

/// Shows a modal dialog to schedule an OPD Consultation for a patient.
/// On small screens (< 640px), opens as a bottom sheet. A rebooking passes
/// the [patient] and the [clinicId] they missed.
Future<void> showScheduleOpdVisitDialog(
  BuildContext context, {
  Patient? patient,
  String? clinicId,
}) async {
  final isMobile = MediaQuery.of(context).size.width < 640;
  final dialog = ScheduleOpdVisitDialog(patient: patient, clinicId: clinicId);
  if (isMobile) {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,

      backgroundColor: Colors.transparent,
      builder: (context) => dialog,
    );
  } else {
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (context) => dialog,
    );
  }
}

/// Legacy entry point maintaining backward compatibility
Future<void> showScheduleVisitDialog(
  BuildContext context, {
  ServiceType initialServiceType = ServiceType.opd,
}) async {
  if (initialServiceType == ServiceType.er) {
    await showStartErVisitDialog(context);
  } else {
    await showScheduleOpdVisitDialog(context);
  }
}

// ============================================================================
// START ER VISIT DIALOG
// ============================================================================

class StartErVisitDialog extends StatefulWidget {
  const StartErVisitDialog({super.key});

  @override
  State<StartErVisitDialog> createState() => _StartErVisitDialogState();
}

class _StartErVisitDialogState extends State<StartErVisitDialog> {
  final PatientController patientCtrl = Get.find<PatientController>();
  final AuthController authCtrl = Get.find<AuthController>();

  // Workflow state
  bool _isCreatingNewPatient = false;
  bool _isCreatingUnidentifiedPatient = false;
  String? _casualtyTag;
  Patient? _selectedPatient;

  // Search
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  // New Patient Form Controllers
  final _newPatientFormKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _nationalIdCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  DateTime? _dob;
  // Asked, never assumed: a default of male passed every pregnancy check
  // for a woman registered in a hurry.
  Gender? _gender;

  // Unidentified Patient Form Controllers
  final _unidentifiedPatientFormKey = GlobalKey<FormState>();
  final _unidentifiedTagCtrl = TextEditingController();
  final _unidentifiedDescCtrl = TextEditingController();
  // Neither is filled in for the clerk: an unconscious child or a pregnant
  // woman registered without changing "30, male" passed every age and
  // pregnancy check (the 2026-10-09 review). Both are asked; "Not known" is
  // an answer, recorded as other, which every pregnancy check treats as
  // possible.
  final _unidentifiedAgeCtrl = TextEditingController();
  Gender? _unidentifiedGender;
  bool _isRegisteringUnidentified = false;

  // Visit Form Controllers & State
  // Visit Form Controllers & State
  final _visitFormKey = GlobalKey<FormState>();
  late DateTime _visitDateTime;
  final TextEditingController _visitIdCtrl = TextEditingController();

  /// Why the patient came: on the board's card, and searched there. Typed
  /// only when the facility has no complaint list; otherwise picked.
  final TextEditingController _complaintCtrl = TextEditingController();

  /// The complaints picked from the list, the first the main one.
  List<EncounterComplaint> _complaints = const [];

  /// Modules the complaints add that the desk has unticked.
  Set<ClinicalModule> _untickedModules = const {};

  /// What the picked complaints bring for this patient in the ER.
  ComplaintModules get _complaintModules => patientCtrl.complaintCatalog.modulesFor(
        _complaints.map((c) => c.code).whereType<String>(),
        service: ServiceType.er,
        patient: _selectedPatient,
      );

  // Vitals Controllers
  final TextEditingController _tempCtrl = TextEditingController();
  final TextEditingController _hrCtrl = TextEditingController();
  final TextEditingController _bpCtrl = TextEditingController();
  final TextEditingController _spo2Ctrl = TextEditingController();
  final TextEditingController _rrCtrl = TextEditingController();
  final TextEditingController _painCtrl = TextEditingController();

  /// AVPU on arrival, as the vitals keep it: A, V, P or U.
  String? _avpu;

  // Anthropometrics Controllers
  final TextEditingController _weightCtrl = TextEditingController();
  final TextEditingController _heightCtrl = TextEditingController();
  final TextEditingController _muacCtrl = TextEditingController();

  // Nobody's triage until someone chooses one: it used to start at YELLOW
  // and be saved as a triage nobody made. Left unchosen, the visit starts
  // untriaged and the board says so.
  ErTriageLevel? _triageLevel;

  // Care unit: the service line the patient is put on (null = general) and
  // the ER room, which follows the line and triage until picked by hand.
  String? _serviceLineId;
  String? _erRoomId;
  bool _erRoomTouched = false;

  /// The line was picked by hand; until then it follows the complaints'
  /// modules (CareUnitRouter.lineForModules).
  bool _serviceLineTouched = false;

  /// Triage is a permissioned act; without it the visit is scheduled untriaged
  /// rather than rejected outright by guard_encounter_transitions.
  bool get _canTriage =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.triagePatient);
  // Unanswered until answered: each started on the walk-in answer, and a
  // stretchered blast casualty was saved as walking in alone.
  String? _referralSource;
  String? _arrivalMode;
  String? _arrivalMobility;
  String? _accompaniedBy;
  final TextEditingController _referralDetailsCtrl = TextEditingController();
  final TextEditingController _arrivalModeDetailsCtrl = TextEditingController();
  final TextEditingController _arrivalMobilityDetailsCtrl = TextEditingController();
  final TextEditingController _accompaniedByDetailsCtrl = TextEditingController();

  static const List<Map<String, dynamic>> _referralSources = [
    {'label': 'Scene / casualty collection point', 'icon': LucideIcons.mapPin},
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

  bool _isSubmitting = false;
  bool _isRegisteringPatient = false;

  @override
  void initState() {
    super.initState();
    _visitDateTime = DateTime.now();
    // Left empty, the database gives the day's next number on saving
    // (start_er_visit); a guess filled in here was saved as typed, so two
    // desks registering at once gave two patients one number.
    _resuggestErRoom();

    _searchCtrl.addListener(() {
      setState(() {
        _searchQuery = _searchCtrl.text.trim().toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _nationalIdCtrl.dispose();
    _phoneCtrl.dispose();
    _visitIdCtrl.dispose();
    _complaintCtrl.dispose();
    _tempCtrl.dispose();
    _hrCtrl.dispose();
    _bpCtrl.dispose();
    _spo2Ctrl.dispose();
    _rrCtrl.dispose();
    _painCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _muacCtrl.dispose();
    _referralDetailsCtrl.dispose();
    _arrivalModeDetailsCtrl.dispose();
    _arrivalMobilityDetailsCtrl.dispose();
    _accompaniedByDetailsCtrl.dispose();
    _unidentifiedTagCtrl.dispose();
    _unidentifiedDescCtrl.dispose();
    _unidentifiedAgeCtrl.dispose();
    super.dispose();
  }

  void _selectPatient(Patient p) {
    setState(() {
      _selectedPatient = p;
      _serviceLineId = null;
      _serviceLineTouched = false;
      _resuggestServiceLine();
      _resuggestErRoom();
    });
  }

  void _resuggestErRoom() {
    if (_erRoomTouched) return;
    // Not triaged yet: no room. Any room fits "no triage", so the first in
    // order - resus - was suggested for a patient nobody had triaged.
    if (_canTriage && _triageLevel == null) {
      _erRoomId = null;
      return;
    }
    _erRoomId = CareUnitRouter.suggestErRoom(
      serviceLineId: _serviceLineId,
      triage: _canTriage ? _triageLevel : null,
      rooms: patientCtrl.erRooms,
      occupancy: CareUnitRouter.erRoomOccupancy(patientCtrl.allEncounters),
    )?.id;
  }

  /// The line the complaints suggest, until one is picked by hand.
  void _resuggestServiceLine() {
    final patient = _selectedPatient;
    if (_serviceLineTouched || patient == null) return;
    _serviceLineId = CareUnitRouter.lineForModules(
      CareUnitRouter.eligibleLines(patient, patientCtrl.serviceLines),
      _complaintModules.attach.where((m) => !_untickedModules.contains(m)),
    )?.id;
  }

  void _onServiceLineChanged(String? id) {
    setState(() {
      _serviceLineId = id;
      _serviceLineTouched = true;
      // A room picked by hand stays only while the new line still offers it.
      if (_erRoomTouched &&
          !CareUnitRouter.erRoomsFor(id, patientCtrl.erRooms).any((r) => r.id == _erRoomId)) {
        _erRoomTouched = false;
      }
      _resuggestErRoom();
    });
  }

  void _selectDob(BuildContext context) async {
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.date,
      initialDate:
          _dob ?? DateTime.now().subtract(const Duration(days: 365 * 25)),
      maximumDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _dob = picked;
      });
    }
  }

  void _selectVisitDateTime(BuildContext context) async {
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.datetime,
      initialDate: _visitDateTime,
      // An arrival is now or earlier; the database refuses a later one.
      maximumDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() => _visitDateTime = picked);
    }
  }

  void _openNewPatientForm() {
    _gender = null;
    final query = _searchCtrl.text.trim();
    _nameCtrl.clear();
    _nationalIdCtrl.clear();
    if (query.isNotEmpty) {
      final hasLetters = RegExp(r'[a-zA-Z\u0600-\u06FF]').hasMatch(query);
      final hasDigits = RegExp(r'[0-9]').hasMatch(query);

      if (hasDigits && !hasLetters) {
        _nationalIdCtrl.text = query;
      } else {
        _nameCtrl.text = query;
      }
    }
    setState(() {
      _isCreatingUnidentifiedPatient = false;
      _isCreatingNewPatient = true;
    });
  }

  void _openUnidentifiedPatientForm() {
    _unidentifiedTagCtrl.clear();
    _unidentifiedDescCtrl.clear();
    _unidentifiedAgeCtrl.clear();
    _unidentifiedGender = null;
    setState(() {
      _isCreatingNewPatient = false;
      _isCreatingUnidentifiedPatient = true;
    });
  }

  Future<void> _handleRegisterUnidentifiedPatient() async {
    if (!_unidentifiedPatientFormKey.currentState!.validate()) return;
    if (_isRegisteringUnidentified) return;

    setState(() => _isRegisteringUnidentified = true);
    try {
      // The form's validator has read it.
      final age = ClinicalNumber.parseWhole(_unidentifiedAgeCtrl.text.trim())!;
      // A paper tag, when there is one, goes on the visit; the database names
      // the patient after their alias.
      final tag = _unidentifiedTagCtrl.text.trim().toUpperCase();

      // A pre-made MCI tag carries a reserved MRN, which becomes theirs.
      final tagMrn = MedicalRecordNumber.digitsOf(tag);
      final newPatient = await patientCtrl.registerUnidentifiedPatient(
        gender: _unidentifiedGender!,
        ageYears: age,
        description: _unidentifiedDescCtrl.text.trim(),
        reservedMrn: MedicalRecordNumber.isValid(tagMrn) ? tagMrn : null,
      );

      if (newPatient != null) {
        if (mounted) {
          setState(() {
            _selectedPatient = newPatient;
            _casualtyTag = tag.isEmpty ? null : tag;
            _isCreatingUnidentifiedPatient = false;
            _serviceLineId = null;
            _resuggestErRoom();
          });
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isRegisteringUnidentified = false);
      }
    }
  }

  Future<void> _handleRegisterNewPatient() async {
    if (!_newPatientFormKey.currentState!.validate()) return;
    if (_dob == null) {
      AppToast.snackbar(
        'Required Field',
        'Please select Date of Birth',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    if (_isRegisteringPatient) return;

    setState(() => _isRegisteringPatient = true);
    try {
      final phone = _phoneCtrl.text.trim();
      final newPatient = await patientCtrl.registerPatient(
        name: _nameCtrl.text.trim(),
        dateOfBirth: _dob!,
        nationalId: _nationalIdCtrl.text.trim(),
        gender: _gender!,
        phoneNumbers: phone.isNotEmpty ? [phone] : ['N/A'],
      );

      if (newPatient != null) {
        if (mounted) {
          setState(() {
            _selectedPatient = newPatient;
            _casualtyTag = null;
            _isCreatingNewPatient = false;
            _serviceLineId = null;
            _resuggestErRoom();
          });
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isRegisteringPatient = false);
      }
    }
  }

  /// The patient already has an open ER visit: open it, start a second one
  /// on purpose, or go back.
  Future<_OpenVisitChoice?> _askAboutOpenVisit(String encounterId) {
    final open = patientCtrl.allEncounters.firstWhereOrNull((e) => e.id == encounterId);
    final since = open == null
        ? ''
        : ' since ${DateFormat('dd MMM, HH:mm').format(open.timestamp)}'
            '${open.triageLevel == null ? '' : ' (${open.triageLevel!.shortName})'}';
    return showAppDialog<_OpenVisitChoice>(
      context: context,
      builder: (ctx) => AppDialog(
        title: 'Already in the ER',
        icon: LucideIcons.alertTriangle,
        color: ctx.colors.warning,
        maxWidth: AppDimensions.dialogMedium,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            key: const Key('er-start-second-visit'),
            onPressed: () => Navigator.of(ctx).pop(_OpenVisitChoice.secondVisit),
            child: const Text('Start a second visit'),
          ),
          FilledButton(
            key: const Key('er-open-existing-visit'),
            onPressed: () => Navigator.of(ctx).pop(_OpenVisitChoice.openIt),
            child: const Text('Open that visit'),
          ),
        ],
        child: Text(
          '${_selectedPatient?.name ?? 'This patient'} has an open ER visit$since. '
          'Open it to carry on there, or start a second visit only if this is '
          'a new attendance.',
          style: ctx.text.body,
        ),
      ),
    );
  }

  void _openExistingVisit(String encounterId) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(AppLinks.encounter(encounterId));
  }

  String _getPreviewVisitId() {
    final val = _visitIdCtrl.text.trim();
    final patientCtrl = Get.find<PatientController>();
    if (val.isEmpty) {
      return patientCtrl.generateNextVisitId(_visitDateTime);
    }
    if (val.contains('.')) return val;
    final day = _visitDateTime.day.toString().padLeft(2, '0');
    final month = _visitDateTime.month.toString().padLeft(2, '0');
    final year = (_visitDateTime.year % 100).toString().padLeft(2, '0');
    final numVal = int.tryParse(val);
    final formattedSeq = numVal != null ? numVal.toString().padLeft(3, '0') : val;
    return '$day.$month.$year.$formattedSeq';
  }

  /// Under the triage chips: what the vitals say when they point to RED and
  /// RED is not chosen, and that the visit starts untriaged when none is.
  Widget _buildTriagePrompt() {
    final colors = context.colors;
    final flags = ErVitalSignals.redFlags(
      heartRate: ClinicalNumber.parseWhole(_hrCtrl.text),
      bloodPressure: _bpCtrl.text,
      spo2: ClinicalNumber.parseWhole(_spo2Ctrl.text),
      respiratoryRate: ClinicalNumber.parseWhole(_rrCtrl.text),
      avpu: _avpu,
    );
    final red = flags.isNotEmpty && _triageLevel != ErTriageLevel.immediate;
    if (!red && (_triageLevel != null || !_canTriage)) return const SizedBox.shrink();
    final hue = red ? colors.danger : colors.warning;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        key: Key(red ? 'er-start-red-flags' : 'er-start-untriaged'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            red ? LucideIcons.triangleAlert : LucideIcons.circleHelp,
            size: AppDimensions.iconSm,
            color: hue,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              red
                  ? 'The vitals point to RED: ${flags.join('; ')}.'
                  : 'No triage chosen: the visit starts untriaged, and the board shows it as not triaged.',
              style: context.text.bodySmall.copyWith(color: hue),
            ),
          ),
        ],
      ),
    );
  }

  /// Service line and ER room; nothing until either is configured.
  Widget _buildCareUnitSection() {
    return Obx(() {
      final lines = CareUnitRouter.eligibleLines(_selectedPatient!, patientCtrl.serviceLines);
      final rooms = CareUnitRouter.erRoomsFor(_serviceLineId, patientCtrl.erRooms);
      final occupancy = CareUnitRouter.erRoomOccupancy(patientCtrl.allEncounters);
      if (lines.isEmpty && rooms.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (lines.isNotEmpty)
            ServiceLinePicker(
              lines: lines,
              patient: _selectedPatient!,
              value: _serviceLineId,
              onChanged: _onServiceLineChanged,
              collapsible: true,
            ),
          if (lines.isNotEmpty && rooms.isNotEmpty) const SizedBox(height: 16),
          if (rooms.isNotEmpty)
            ErRoomPicker(
              rooms: rooms,
              occupancy: occupancy,
              value: _erRoomId,
              onChanged: (ErRoom? room) => setState(() {
                _erRoomId = room?.id;
                _erRoomTouched = true;
              }),
            ),
        ],
      );
    });
  }

  Future<void> _handleStartErVisit() async {
    // Read before anything is created: a decimal comma is read ("39,8"), and
    // anything else that is not a number is refused by name, not dropped.
    final unreadable = ClinicalNumber.unreadable(
      wholes: {
        'Heart rate': _hrCtrl.text,
        'SpO2': _spo2Ctrl.text,
        'Respiratory rate': _rrCtrl.text,
        'Pain': _painCtrl.text,
      },
      decimals: {
        'Temperature': _tempCtrl.text,
        'Weight': _weightCtrl.text,
        'Height': _heightCtrl.text,
        'MUAC': _muacCtrl.text,
      },
    );
    if (unreadable.isNotEmpty) {
      AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(unreadable));
      return;
    }
    if (_selectedPatient == null) {
      if (_isCreatingNewPatient) {
        await _handleRegisterNewPatient();
        if (_selectedPatient == null) return;
      } else if (_isCreatingUnidentifiedPatient) {
        await _handleRegisterUnidentifiedPatient();
        if (_selectedPatient == null) return;
      } else {
        AppToast.snackbar(
          'Patient Required',
          'Please select or register a patient first.',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }
    }

    if (!_visitFormKey.currentState!.validate()) return;

    setState(() {
      _isSubmitting = true;
    });

    try {
      final currentUser = authCtrl.user.value;
      final currentUserId = currentUser?.uid;

      String? visitId;
      final rawVisitId = _visitIdCtrl.text.trim();
      if (rawVisitId.isNotEmpty) {
        visitId = _getPreviewVisitId();
      }

      String? referralVal = _referralSource;
      String? referredHospital;
      if (_referralSource == 'Other Hospital') {
        final spec = _referralDetailsCtrl.text.trim();
        referredHospital = spec.isNotEmpty ? spec : null;
        referralVal = spec.isNotEmpty ? 'Other Hospital: $spec' : 'Other Hospital';
      } else if (_referralSource == 'Other') {
        final spec = _referralDetailsCtrl.text.trim();
        referralVal = spec.isNotEmpty ? 'Other: $spec' : 'Other';
      }

      String? modeVal = _arrivalMode;
      if (_arrivalMode == 'Other' && _arrivalModeDetailsCtrl.text.trim().isNotEmpty) {
        modeVal = 'Other: ${_arrivalModeDetailsCtrl.text.trim()}';
      }

      String? mobilityVal = _arrivalMobility;
      if (_arrivalMobility == 'Other' && _arrivalMobilityDetailsCtrl.text.trim().isNotEmpty) {
        mobilityVal = 'Other: ${_arrivalMobilityDetailsCtrl.text.trim()}';
      }

      String? accompaniedVal = _accompaniedBy;
      if (_accompaniedBy == 'Other' && _accompaniedByDetailsCtrl.text.trim().isNotEmpty) {
        accompaniedVal = 'Other: ${_accompaniedByDetailsCtrl.text.trim()}';
      }

      final encounter = ClinicalService(
        id: '',
        patientId: _selectedPatient!.id,
        type: ServiceType.er,
        timestamp: _visitDateTime,
        createdBy: currentUserId,
        visitId: visitId,
        chiefComplaint: _complaintCtrl.text.trim().isEmpty ? null : _complaintCtrl.text.trim(),
        triageLevel: _canTriage ? _triageLevel : null,
        casualtyTag: _selectedPatient!.isUnidentified ? _casualtyTag : null,
        referralSource: referralVal,
        referringFacility: referredHospital,
        arrivalMode: modeVal,
        arrivalMobility: mobilityVal,
        accompaniedBy: accompaniedVal,
        serviceLineId: _serviceLineId,
        erRoomId: _erRoomId,
      );

      final tempVal = ClinicalNumber.parse(_tempCtrl.text);
      final hrVal = ClinicalNumber.parseWhole(_hrCtrl.text);
      final bpVal = _bpCtrl.text.trim().isNotEmpty ? _bpCtrl.text.trim() : null;
      final spo2Val = ClinicalNumber.parseWhole(_spo2Ctrl.text);
      final rrVal = ClinicalNumber.parseWhole(_rrCtrl.text);
      final painVal = ClinicalNumber.parseWhole(_painCtrl.text);
      final vital = (tempVal != null ||
              hrVal != null ||
              bpVal != null ||
              spo2Val != null ||
              rrVal != null ||
              painVal != null ||
              _avpu != null)
          ? VitalEntry(
              id: '',
              patientId: _selectedPatient!.id,
              encounterId: '',
              timestamp: _visitDateTime,
              temperature: tempVal,
              heartRate: hrVal,
              bloodPressure: bpVal,
              spo2: spo2Val,
              respiratoryRate: rrVal,
              painLevel: painVal,
              consciousLevel: _avpu,
              createdBy: currentUserId,
            )
          : null;

      final wtVal = ClinicalNumber.parse(_weightCtrl.text);
      final htVal = ClinicalNumber.parse(_heightCtrl.text);
      final muacVal = ClinicalNumber.parse(_muacCtrl.text);
      final measurement = (wtVal != null || htVal != null || muacVal != null)
          ? AnthropometricMeasurement(
              id: '',
              patientId: _selectedPatient!.id,
              encounterId: '',
              timestamp: _visitDateTime,
              weight: wtVal,
              height: htVal,
              muac: muacVal,
              recordedById: currentUserId,
            )
          : null;

      // The visit, its vitals and its measurements are saved together, or
      // not at all: pressing Start again after a failure registers the
      // patient once.
      final complaintModules =
          _complaintModules.attach.where((m) => !_untickedModules.contains(m)).toList();
      Future<void> start({required bool secondVisit}) => patientCtrl.startErVisit(
            visit: encounter,
            vitals: vital,
            measurement: measurement,
            secondVisit: secondVisit,
            complaints: _complaints,
            complaintModules: complaintModules,
          );
      try {
        await start(secondVisit: false);
      } on OpenErVisitExists catch (open) {
        if (!mounted) return;
        final choice = await _askAboutOpenVisit(open.encounterId);
        if (!mounted || choice == null) return;
        if (choice == _OpenVisitChoice.openIt) {
          _openExistingVisit(open.encounterId);
          return;
        }
        await start(secondVisit: true);
      }

      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      // Said by patientCtrl.startErVisit; the dialog stays open with what
      // was entered.
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  List<Patient> get _filteredPatients {
    if (_searchQuery.isEmpty) {
      return patientCtrl.patients;
    }
    return patientCtrl.patients.where((p) => p.matchesSearch(_searchQuery)).toList();
  }

  @override
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dialogBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final cardBorder = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFE2E8F0);
    final isMobile = MediaQuery.of(context).size.width < 640;

    final Widget bodyContent = Container(
      width: isMobile ? double.infinity : 680,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * (isMobile ? 0.9 : 0.85),
      ),
      padding: EdgeInsets.all(isMobile ? 16 : 24),
      decoration: BoxDecoration(
        color: dialogBg,
        borderRadius: isMobile
            ? const BorderRadius.vertical(top: Radius.circular(20))
            : BorderRadius.circular(16),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isMobile) ...[
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: isDark ? Colors.white24 : Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ],

          // Header
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  LucideIcons.shieldAlert,
                  color: Colors.red,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Start ER Visit',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Select or create a patient file to log an emergency room visit and assign Visit ID.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.x),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const Divider(height: 28),

          // Main Content Area (Scrollable)
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // STEP 1: PATIENT SELECTION & CREATION
                  _buildPatientSection(theme, isDark, cardBorder),
                  const SizedBox(height: 24),

                  // STEP 2: VISIT DETAILS FORM (Only enabled if patient selected)
                  if (_selectedPatient != null) ...[
                    _buildVisitSection(theme, isDark, cardBorder),
                  ],
                ],
              ),
            ),
          ),

          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 16),

          // Footer Actions
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: (_selectedPatient == null || _isSubmitting)
                    ? null
                    : _handleStartErVisit,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.activity, size: 18),
                label: Text(_isSubmitting ? 'Initiating...' : 'Start ER Visit'),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  backgroundColor: const Color(0xFFEF4444),
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    if (isMobile) {
      return SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Material(color: Colors.transparent, child: bodyContent),
        ),
      );
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: dialogBg,
      child: bodyContent,
    );
  }

  Widget _buildPatientSection(ThemeData theme, bool isDark, Color cardBorder) {
    if (_selectedPatient != null) {
      final isUnidentified = _selectedPatient!.isUnidentified;
      final patientAccent = isUnidentified
          ? const Color(0xFFD97706)
          : const Color(0xFFEF4444);

      // Selected Patient Card
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: patientAccent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: patientAccent.withValues(alpha: 0.3),
          ),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: patientAccent.withValues(alpha: 0.2),
              child: Icon(
                isUnidentified ? LucideIcons.userX : LucideIcons.userCheck,
                color: patientAccent,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          _selectedPatient!.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isUnidentified) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFD97706),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'UNIDENTIFIED',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isUnidentified
                        ? '${_selectedPatient!.mrnLabel}${_casualtyTag == null ? '' : '  •  Tag: $_casualtyTag'}  •  Est. Age: ${_selectedPatient!.ageString}  •  ${_selectedPatient!.gender.displayName}'
                        : '${_selectedPatient!.mrnLabel}  •  ${_selectedPatient!.ageString}  •  ${_selectedPatient!.gender.displayName}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  if (isUnidentified &&
                      (_selectedPatient!.unidentifiedLabel?.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Markers: ${_selectedPatient!.unidentifiedLabel!}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontStyle: FontStyle.italic,
                        color: Color(0xFFD97706),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ] else if (_selectedPatient!.phoneNumbers.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Phone: ${_selectedPatient!.phoneNumbers.join(", ")}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  ],
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _selectedPatient = null;
                  _casualtyTag = null;
                });
              },
              icon: const Icon(LucideIcons.refreshCw, size: 14),
              label: const Text('Change', style: TextStyle(fontSize: 12)),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (_isCreatingNewPatient) {
      // Inline New Patient Form
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: cardBorder),
        ),
        child: Form(
          key: _newPatientFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Create New Patient File',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _isCreatingNewPatient = false;
                      });
                    },
                    icon: const Icon(LucideIcons.search, size: 14),
                    label: const Text(
                      'Back to Search',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Full Name *',
                        prefixIcon: Icon(LucideIcons.user, size: 18),
                      ),
                      validator: (val) =>
                          val == null || val.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _nationalIdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'National ID / Passport *',
                        prefixIcon: Icon(LucideIcons.idCard, size: 18),
                      ),
                      validator: (val) =>
                          val == null || val.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _selectDob(context),
                      borderRadius: BorderRadius.circular(8),
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Date of Birth *',
                          prefixIcon: Icon(LucideIcons.calendar, size: 18),
                        ),
                        child: Text(
                          _dob == null
                              ? 'Select Date'
                              : DateFormat('yyyy-MM-dd').format(_dob!),
                          style: TextStyle(
                            color: _dob == null ? Colors.grey : null,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<Gender>(
                      key: const Key('new-patient-sex'),
                      initialValue: _gender,
                      decoration: const InputDecoration(
                        labelText: 'Sex *',
                        prefixIcon: Icon(LucideIcons.users, size: 18),
                      ),
                      items: Gender.values.map((g) {
                        return DropdownMenuItem(
                          value: g,
                          child: Text(g.displayName),
                        );
                      }).toList(),
                      validator: (g) => g == null ? 'Required' : null,
                      onChanged: (g) => setState(() => _gender = g),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              // No blood group here: it is set by a grouping from a named
              // specimen (record_blood_group), never typed at registration.
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone Number',
                  prefixIcon: Icon(LucideIcons.phone, size: 18),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton.icon(
                  onPressed: _isRegisteringPatient ? null : _handleRegisterNewPatient,
                  icon: _isRegisteringPatient
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(LucideIcons.userPlus, size: 16),
                  label: const Text('Save & Select Patient'),
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_isCreatingUnidentifiedPatient) {
      // Inline Unidentified Patient Form
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFFD97706).withValues(alpha: 0.4),
          ),
        ),
        child: Form(
          key: _unidentifiedPatientFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          LucideIcons.userX,
                          size: 18,
                          color: Color(0xFFD97706),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Text(
                        'Create Unidentified Patient File',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _isCreatingUnidentifiedPatient = false;
                      });
                    },
                    icon: const Icon(LucideIcons.search, size: 14),
                    label: const Text(
                      'Back to Search',
                      style: TextStyle(fontSize: 12),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _unidentifiedTagCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Paper Tag # (Optional)',
                        hintText: 'The number on a paper tag, if there is one',
                        prefixIcon: Icon(LucideIcons.tag, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _unidentifiedAgeCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Estimated Age (Years) *',
                        hintText: 'Best estimate; 0 for a baby',
                        prefixIcon: Icon(LucideIcons.calendar, size: 18),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Required';
                        final num = ClinicalNumber.parseWhole(val);
                        if (num == null || num < 0 || num > 130) {
                          return 'Valid age (0-130)';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<Gender>(
                key: const Key('unidentified-sex'),
                initialValue: _unidentifiedGender,
                decoration: const InputDecoration(
                  labelText: 'Sex *',
                  prefixIcon: Icon(LucideIcons.users, size: 18),
                ),
                items: const [
                  DropdownMenuItem(value: Gender.male, child: Text('Male')),
                  DropdownMenuItem(value: Gender.female, child: Text('Female')),
                  // Recorded as other: a pregnancy is not excluded.
                  DropdownMenuItem(value: Gender.other, child: Text('Not known')),
                ],
                validator: (g) => g == null ? 'Required - choose Not known if unsure' : null,
                onChanged: (g) => setState(() => _unidentifiedGender = g),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _unidentifiedDescCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Physical Description / Distinctive Markers (Optional)',
                  hintText: 'e.g. Unconscious male, approx 30s, red jacket, tattoo on left forearm',
                  prefixIcon: Icon(LucideIcons.sparkles, size: 18),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: ElevatedButton.icon(
                  onPressed: _isRegisteringUnidentified
                      ? null
                      : _handleRegisterUnidentifiedPatient,
                  icon: _isRegisteringUnidentified
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(LucideIcons.check, size: 16),
                  label: const Text('Save & Select Patient'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Search Patient Interface
    final results = _filteredPatients;
    final inErNow = {
      for (final e in patientCtrl.allEncounters)
        if (e.type == ServiceType.er && e.isOpen) e.patientId,
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '1. Select Patient File',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ElevatedButton.icon(
                    onPressed: _openNewPatientForm,
                    icon: const Icon(LucideIcons.userPlus, size: 14),
                    label: const Text(
                      'New Patient File',
                      style: TextStyle(fontSize: 12),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      backgroundColor: const Color(0xFFEF4444),
                      foregroundColor: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _openUnidentifiedPatientForm,
                    icon: const Icon(LucideIcons.userX, size: 14),
                    label: const Text(
                      'Unidentified Patient',
                      style: TextStyle(fontSize: 12),
                    ),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      backgroundColor: const Color(0xFFD97706),
                      foregroundColor: Colors.white,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Search Field
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Search by Patient Name, MRN or National ID...',
              prefixIcon: const Icon(LucideIcons.search, size: 18),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(LucideIcons.x, size: 16),
                      onPressed: () {
                        _searchCtrl.clear();
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),

          // Search Results
          if (results.isEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Column(
                  children: [
                    const Icon(LucideIcons.userX, size: 32, color: Colors.grey),
                    const SizedBox(height: 8),
                    Text(
                      _searchQuery.isEmpty
                          ? 'No patients available'
                          : 'No matching patient found for "$_searchQuery"',
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: [
                        TextButton.icon(
                          onPressed: _openNewPatientForm,
                          icon: const Icon(LucideIcons.plus, size: 14),
                          label: const Text('Register this patient now'),
                        ),
                        TextButton.icon(
                          onPressed: _openUnidentifiedPatientForm,
                          icon: const Icon(LucideIcons.userX, size: 14),
                          label: const Text('Register as Unidentified'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.only(top: 0),
              itemCount: results.length,
                separatorBuilder: (c, i) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final patient = results[index];
                  return ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    leading: CircleAvatar(
                      backgroundColor: const Color(
                        0xFFEF4444,
                      ).withValues(alpha: 0.1),
                      child: Text(
                        patient.name.isNotEmpty
                            ? patient.name[0].toUpperCase()
                            : 'P',
                        style: const TextStyle(
                          color: Color(0xFFEF4444),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    title: Text(
                      patient.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    // The MRN, as on every other screen; and whether the
                    // patient is already in the ER, before a second visit
                    // is started by mistake.
                    subtitle: Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xxs,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${patient.mrnLabel} • ${patient.ageString} • ${patient.gender.displayName}',
                          style: context.text.caption,
                        ),
                        if (inErNow.contains(patient.id))
                          AppBadge(
                            key: Key('er-picker-in-er-${patient.id}'),
                            label: 'In the ER now',
                            icon: LucideIcons.siren,
                            color: context.colors.warningStrong,
                            outlined: true,
                          ),
                      ],
                    ),
                    trailing: ElevatedButton(
                      onPressed: () => _selectPatient(patient),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFEF4444),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 6,
                        ),
                      ),
                      child: const Text(
                        'Select',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  );
                },
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildVisitSection(ThemeData theme, bool isDark, Color cardBorder) {
    final previewId = _getPreviewVisitId();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardBorder),
      ),
      child: Form(
        key: _visitFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '2. ER Visit Parameters',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),

            // Visit ID Input Row + Date/Time
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _visitIdCtrl,
                    keyboardType: TextInputType.text,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'Visit ID (Digits or Full ID)',
                      hintText: 'e.g. 001 or 29.07.26.001',
                      prefixIcon: const Icon(LucideIcons.idCard, size: 18),
                      // Empty, the database gives the day's next number
                      // on saving; a number typed here must not be
                      // another patient's.
                      helperText: _visitIdCtrl.text.trim().isEmpty
                          ? 'Left empty, the next number is given on saving'
                          : 'Visit ID: $previewId',
                      helperMaxLines: 2,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: InkWell(
                    onTap: () => _selectVisitDateTime(context),
                    borderRadius: BorderRadius.circular(8),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'ER Check-In Time *',
                        prefixIcon: Icon(LucideIcons.clock, size: 18),
                      ),
                      child: Text(
                        DateFormat('yyyy-MM-dd  HH:mm').format(_visitDateTime),
                        style: const TextStyle(fontWeight: FontWeight.w500),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            Obx(() {
              // Both read, so an edited list or link redraws.
              patientCtrl.presentingComplaints.length;
              patientCtrl.complaintModuleLinks.length;
              final catalog = patientCtrl.complaintCatalog;
              // No list yet, or none kept: the complaint is typed, as before.
              if (catalog.offeredFor(ServiceType.er).isEmpty) {
                return TextFormField(
                  key: const Key('er-chief-complaint'),
                  controller: _complaintCtrl,
                  textCapitalization: TextCapitalization.sentences,
                  maxLines: null,
                  decoration: const InputDecoration(
                    labelText: 'Chief complaint',
                    hintText: 'Why the patient came, e.g. chest pain since this morning',
                    prefixIcon: Icon(LucideIcons.messageSquareText, size: 18),
                  ),
                );
              }
              return Column(
                key: const Key('er-complaint-picker'),
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PresentingComplaintPicker(
                    catalog: catalog,
                    service: ServiceType.er,
                    value: _complaints,
                    onChanged: (next) => setState(() {
                      _complaints = next;
                      _resuggestServiceLine();
                      _resuggestErRoom();
                    }),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  PresentingComplaintModules(
                    modules: _complaintModules,
                    unticked: _untickedModules,
                    onChanged: (next) => setState(() => _untickedModules = next),
                  ),
                ],
              );
            }),
            const SizedBox(height: 16),

            // BASIC VITALS SECTION
            Row(
              children: [
                Icon(
                  LucideIcons.heartPulse,
                  size: 16,
                  color: isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
                ),
                const SizedBox(width: 8),
                Text(
                  'Basic Vital Signs (Optional)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _tempCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Temp (°C)',
                      hintText: '36.8',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.thermometer, size: 16, color: Colors.orangeAccent),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _hrCtrl,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'HR (bpm)',
                      hintText: '72',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.heart, size: 16, color: Colors.redAccent),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _bpCtrl,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'BP (mmHg)',
                      hintText: '120/80',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.activity, size: 16, color: Colors.purpleAccent),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _spo2Ctrl,
                    onChanged: (_) => setState(() {}),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'SpO2 (%)',
                      hintText: '98',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.gauge, size: 16, color: Colors.blueAccent),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // What triage scales lean on most, beside the four above.
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: const Key('er-start-rr'),
                    controller: _rrCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'RR (/min)',
                      hintText: '16',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.wind, size: AppDimensions.iconSm),
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.smPlus),
                Expanded(
                  child: TextFormField(
                    key: const Key('er-start-pain'),
                    controller: _painCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Pain (0-10)',
                      hintText: '0',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.frown, size: AppDimensions.iconSm),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.smPlus),
            AppChoiceGroup<String>(
              label: 'Conscious level (AVPU)',
              options: const ['A', 'V', 'P', 'U'],
              value: _avpu,
              labelOf: (code) => switch (code) {
                'A' => 'Alert',
                'V' => 'Voice',
                'P' => 'Pain',
                _ => 'Unresponsive',
              },
              clearable: true,
              keyPrefix: 'er-start-avpu',
              onChanged: (code) => setState(() => _avpu = code),
            ),
            const SizedBox(height: 16),

            // BASIC ANTHROPOMETRICS SECTION
            Row(
              children: [
                Icon(
                  LucideIcons.scale,
                  size: 16,
                  color: isDark ? const Color(0xFF34D399) : const Color(0xFF059669),
                ),
                const SizedBox(width: 8),
                Text(
                  'Basic Anthropometric Data (Optional)',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _weightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Weight (kg)',
                      hintText: '70.5',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.weight, size: 16, color: Colors.tealAccent),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _heightCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Height (cm)',
                      hintText: '175',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.ruler, size: 16, color: Colors.indigoAccent),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _muacCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'MUAC (cm)',
                      hintText: '24.5',
                      isDense: true,
                      prefixIcon: Icon(LucideIcons.circle, size: 16, color: Colors.amberAccent),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // ER Triage Priority Category Selector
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
                final isSelected = _triageLevel == level;
                return ChoiceChip(
                  label: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        level.icon,
                        size: 14,
                        color: isSelected ? Colors.white : level.color,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        level.shortName,
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: isSelected
                              ? Colors.white
                              : (isDark ? Colors.grey[200] : Colors.grey[800]),
                        ),
                      ),
                    ],
                  ),
                  selected: isSelected,
                  color: AppChip.fill(context, selected: level.color, unselected: level.color.withValues(
                    alpha: isDark ? 0.2 : 0.08,
                  )),
                  side: BorderSide(
                    color: isSelected
                        ? level.color
                        : level.color.withValues(alpha: 0.4),
                    width: isSelected ? 2 : 1,
                  ),
                  onSelected: _canTriage
                      ? (selected) => setState(() {
                            // Tapped again, it is taken back: the visit
                            // starts untriaged.
                            _triageLevel = selected ? level : null;
                            _resuggestErRoom();
                          })
                      : null,
                );
              }).toList(),
            ),
            _buildTriagePrompt(),
            const SizedBox(height: 16),
            _buildCareUnitSection(),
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
              children: [
              ..._referralSources.map((item) {
                final String label = item['label'] as String;
                final IconData icon = item['icon'] as IconData;
                final isSelected = _referralSource == label;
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
                    if (selected) setState(() => _referralSource = label);
                  },
                );
              }),
              // In the row, after the chip that asks for it: below the row,
              // it pushed every choice under it down mid-tap.
              if (_referralSource == 'Other Hospital' || _referralSource == 'Other')
                SizedBox(
                  width: AppDimensions.scaled(context, 300),
                  child: TextFormField(
                    controller: _referralDetailsCtrl,
                    decoration: InputDecoration(
                      labelText: _referralSource == 'Other Hospital'
                          ? 'Specify Hospital Name *'
                          : 'Specify Referral Source Details *',
                      hintText: _referralSource == 'Other Hospital'
                          ? 'e.g. Al-Shifa Hospital / Nasser Hospital'
                          : 'Enter details...',
                      prefixIcon: const Icon(LucideIcons.hospital, size: 16),
                      isDense: true,
                    ),
                  ),
                ),
            ],
            ),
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
              children: [
              ..._arrivalModes.map((item) {
                final String label = item['label'] as String;
                final IconData icon = item['icon'] as IconData;
                final isSelected = _arrivalMode == label;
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
                    if (selected) setState(() => _arrivalMode = label);
                  },
                );
              }),
              // In the row, after the chip that asks for it: below the row,
              // it pushed every choice under it down mid-tap.
              if (_arrivalMode == 'Other')
                SizedBox(
                  width: AppDimensions.scaled(context, 300),
                  child: TextFormField(
                    controller: _arrivalModeDetailsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Specify Mode of Arrival Details *',
                      hintText: 'e.g. Helicopter / Boat / Scooter',
                      prefixIcon: Icon(LucideIcons.truck, size: 16),
                      isDense: true,
                    ),
                  ),
                ),
            ],
            ),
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
              children: [
              ..._arrivalMobilities.map((item) {
                final String label = item['label'] as String;
                final IconData icon = item['icon'] as IconData;
                final isSelected = _arrivalMobility == label;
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
                    if (selected) setState(() => _arrivalMobility = label);
                  },
                );
              }),
              // In the row, after the chip that asks for it: below the row,
              // it pushed every choice under it down mid-tap.
              if (_arrivalMobility == 'Other')
                SizedBox(
                  width: AppDimensions.scaled(context, 300),
                  child: TextFormField(
                    controller: _arrivalMobilityDetailsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Specify Arrival Mobility Details *',
                      hintText: 'e.g. Immobile / Custom support device',
                      prefixIcon: Icon(LucideIcons.activity, size: 16),
                      isDense: true,
                    ),
                  ),
                ),
            ],
            ),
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
              children: [
              ..._accompaniedByOptions.map((item) {
                final String label = item['label'] as String;
                final IconData icon = item['icon'] as IconData;
                final isSelected = _accompaniedBy == label;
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
                    if (selected) setState(() => _accompaniedBy = label);
                  },
                );
              }),
              // In the row, after the chip that asks for it: below the row,
              // it pushed every choice under it down mid-tap.
              if (_accompaniedBy == 'Other')
                SizedBox(
                  width: AppDimensions.scaled(context, 300),
                  child: TextFormField(
                    controller: _accompaniedByDetailsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Specify Accompanied Details *',
                      hintText: 'e.g. Neighbor / Bystander / NGO Staff',
                      prefixIcon: Icon(LucideIcons.userCheck, size: 16),
                      isDense: true,
                    ),
                  ),
                ),
            ],
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// SCHEDULE OPD VISIT DIALOG
// ============================================================================

class ScheduleOpdVisitDialog extends StatefulWidget {
  /// Opens with this patient chosen and, with [clinicId], booked into that
  /// clinic's next session: a missed visit rebooked.
  final Patient? patient;
  final String? clinicId;

  const ScheduleOpdVisitDialog({super.key, this.patient, this.clinicId});

  @override
  State<ScheduleOpdVisitDialog> createState() => _ScheduleOpdVisitDialogState();
}

class _ScheduleOpdVisitDialogState extends State<ScheduleOpdVisitDialog> {
  final PatientController patientCtrl = Get.find<PatientController>();
  final AuthController authCtrl = Get.find<AuthController>();

  // Outpatient clinic state
  OutpatientClinic? _selectedClinic;

  // The service line the patient is put on (null = general). A line picks
  // its own clinic until one is chosen by hand.
  String? _serviceLineId;
  bool _clinicTouched = false;

  // Workflow state
  bool _isCreatingNewPatient = false;
  Patient? _selectedPatient;

  // Search
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';

  // New Patient Form Controllers
  final _newPatientFormKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _nationalIdCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  DateTime? _dob;
  // Asked, never assumed: a default of male passed every pregnancy check
  // for a woman registered in a hurry.
  Gender? _gender;

  // Visit Form Controllers & State
  final _visitFormKey = GlobalKey<FormState>();
  late DateTime _visitDateTime;
  // Who the visit belongs to: a clinician who writes plans. Null leaves it
  // to the server, which names the booker.
  String? _attendingId;
  final TextEditingController _chiefComplaintCtrl = TextEditingController();

  /// An age in years when the date of birth is not known: the date is then
  /// estimated (dobIsEstimated), as the ER desk's is for an unknown patient.
  final TextEditingController _ageCtrl = TextEditingController();

  /// With nothing typed, the patient list shows this many, the most
  /// recently updated: it used to draw every patient the hospital had.
  static const _browseLimit = 20;
  final TextEditingController _allergiesCtrl = TextEditingController();
  final TextEditingController _bpCtrl = TextEditingController();
  final TextEditingController _hrCtrl = TextEditingController();
  final TextEditingController _tempCtrl = TextEditingController();
  final TextEditingController _weightCtrl = TextEditingController();

  bool _isSubmitting = false;
  bool _isRegisteringPatient = false;

  /// A visit for later is a booking: it waits in the clinic's list on its
  /// day until the patient is checked in. One for now is a walk-in, checked
  /// in as it is created. The half hour is slack for a clock picked by hand.
  bool get _isBooking => _visitDateTime.isAfter(
        DateTime.now().add(const Duration(minutes: 30)),
      );

  @override
  void initState() {
    super.initState();
    _visitDateTime = DateTime.now();

    final me = authCtrl.user.value?.uid;
    if (attendingCandidates(authCtrl).any((u) => u.uid == me)) _attendingId = me;

    final patient = widget.patient;
    if (patient != null) {
      _selectedPatient = patient;
      _allergiesCtrl.text = patient.allergies ?? '';
      final clinic = patientCtrl.outpatientClinics
          .firstWhereOrNull((c) => c.id == widget.clinicId);
      if (clinic != null) {
        _serviceLineId = clinic.serviceLineId;
        _clinicTouched = true;
        // A booking, not a walk-in: the clinic's next session from tomorrow.
        _visitDateTime = clinic.nextSessionFrom(
          DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 1)),
        );
        _applyClinic(clinic);
      }
    } else {
      // Opened from a board filtered to one clinic: that clinic, for now.
      _applyBoardClinic();
    }

    _searchCtrl.addListener(() {
      setState(() {
        _searchQuery = _searchCtrl.text.trim().toLowerCase();
      });
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _nationalIdCtrl.dispose();
    _phoneCtrl.dispose();
    _chiefComplaintCtrl.dispose();
    _ageCtrl.dispose();
    _allergiesCtrl.dispose();
    _bpCtrl.dispose();
    _hrCtrl.dispose();
    _tempCtrl.dispose();
    _weightCtrl.dispose();
    super.dispose();
  }

  void _selectPatient(Patient p) {
    setState(() {
      _selectedPatient = p;
      _allergiesCtrl.text = p.allergies ?? '';
      _resetCareUnit();
      _applyBoardClinic();
    });
  }

  /// The clinic the board was showing when the dialog was opened, if any:
  /// the desk at that clinic no longer picks it for every walk-in.
  void _applyBoardClinic() {
    if (widget.patient != null) return;
    final clinic = patientCtrl.outpatientClinics
        .firstWhereOrNull((c) => c.id == widget.clinicId);
    if (clinic == null) return;
    _serviceLineId = clinic.serviceLineId;
    _clinicTouched = true;
    _applyClinic(clinic);
  }

  /// A newly chosen patient starts on no service line, at a general clinic.
  void _resetCareUnit() {
    _serviceLineId = null;
    _clinicTouched = false;
    if (_selectedClinic?.serviceLineId != null) _selectedClinic = null;
  }

  void _onServiceLineChanged(String? id) {
    setState(() {
      _serviceLineId = id;
      // A clinic picked by hand stays only while the new line still offers it.
      final keep = _clinicTouched &&
          _selectedClinic != null &&
          CareUnitRouter.clinicsFor(id, patientCtrl.outpatientClinics)
              .any((c) => c.id == _selectedClinic!.id);
      if (!keep) {
        _clinicTouched = false;
        _applyClinic(
          CareUnitRouter.suggestClinic(id, patientCtrl.outpatientClinics, _visitDateTime),
        );
      }
    });
  }

  void _selectDob(BuildContext context) async {
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.date,
      initialDate:
          _dob ?? DateTime.now().subtract(const Duration(days: 365 * 25)),
      maximumDate: DateTime.now(),
    );
    if (picked != null) {
      setState(() {
        _dob = picked;
      });
    }
  }

  void _onClinicChanged(OutpatientClinic? clinic) {
    setState(() {
      _clinicTouched = true;
      _applyClinic(clinic);
    });
  }

  /// Selects [clinic] and fits the provider and visit date to it. Call
  /// inside setState.
  void _applyClinic(OutpatientClinic? clinic) {
    _selectedClinic = clinic;
    if (clinic != null) {
      // The clinic names its doctor in free text; take them when the name is
      // a clinician's.
      final doctor = clinic.attendingDoctor?.trim().toLowerCase();
      if (doctor != null && doctor.isNotEmpty) {
        final match = attendingCandidates(authCtrl)
            .firstWhereOrNull((u) => u.name.trim().toLowerCase() == doctor);
        if (match != null) _attendingId = match.uid;
      }

      // Orient date of visit with clinic operating days
      if (!clinic.operatesOn(_visitDateTime)) {
        _visitDateTime = clinic.getNextAvailableDate(_visitDateTime);
      }
    }
  }

  void _selectVisitDateTime(BuildContext context) async {
    final picked = await showBoardDateTimePicker(
      context: context,
      pickerType: DateTimePickerType.datetime,
      initialDate: _visitDateTime,
    );
    if (picked != null) {
      DateTime finalDate = picked;
      if (_selectedClinic != null && !_selectedClinic!.operatesOn(picked)) {
        finalDate = _selectedClinic!.getNextAvailableDate(picked);
        AppToast.snackbar(
          'Date Oriented to Clinic Schedule',
          '${_selectedClinic!.name} operates on ${_selectedClinic!.formattedDays}. Adjusted date to ${DateFormat('yyyy-MM-dd (EEEE)').format(finalDate)}.',
          snackPosition: SnackPosition.BOTTOM,
          duration: const Duration(seconds: 4),
        );
      }
      setState(() {
        _visitDateTime = finalDate;
      });
    }
  }

  void _openNewPatientForm() {
    _gender = null;
    final query = _searchCtrl.text.trim();
    _nameCtrl.clear();
    _nationalIdCtrl.clear();
    if (query.isNotEmpty) {
      final hasLetters = RegExp(r'[a-zA-Z\u0600-\u06FF]').hasMatch(query);
      final hasDigits = RegExp(r'[0-9]').hasMatch(query);

      if (hasDigits && !hasLetters) {
        _nationalIdCtrl.text = query;
      } else {
        _nameCtrl.text = query;
      }
    }
    setState(() {
      _isCreatingNewPatient = true;
    });
  }

  Future<void> _handleRegisterNewPatient() async {
    if (!_newPatientFormKey.currentState!.validate()) return;
    final age = int.tryParse(_ageCtrl.text.trim());
    final estimated = _dob == null && age != null && age >= 0 && age <= 120;
    if (_dob == null && !estimated) {
      AppToast.snackbar(
        'Required Field',
        'Give the date of birth, or an age in years.',
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    final dateOfBirth = _dob ?? DateTime(DateTime.now().year - age!, 1, 1);
    if (_isRegisteringPatient) return;

    setState(() => _isRegisteringPatient = true);
    try {
      final phone = _phoneCtrl.text.trim();
      final newPatient = await patientCtrl.registerPatient(
        name: _nameCtrl.text.trim(),
        dateOfBirth: dateOfBirth,
        dobIsEstimated: estimated,
        nationalId: _nationalIdCtrl.text.trim(),
        gender: _gender!,
        phoneNumbers: phone.isNotEmpty ? [phone] : ['N/A'],
      );

      if (newPatient != null) {
        if (mounted) {
          setState(() {
            _selectedPatient = newPatient;
            _allergiesCtrl.text = newPatient.allergies ?? '';
            _isCreatingNewPatient = false;
            _resetCareUnit();
          });
        }
      }
    } finally {
      if (mounted) {
        setState(() => _isRegisteringPatient = false);
      }
    }
  }

  ClinicalService? _existingOpdVisit(Patient patient) => opdVisitBesideWalkIn(
        patientCtrl.allEncounters,
        patientId: patient.id,
        clinicId: _selectedClinic?.id,
        now: DateTime.now(),
      );

  /// The patient is already checked in (open that visit, or start a second
  /// on purpose), or is booked (check the booking in, or start a new visit
  /// anyway); or go back.
  Future<_OpdArrivalChoice?> _askAboutExistingOpdVisit(ClinicalService visit) {
    final arrived = opdArrivedStates.contains(visit.opdState);
    final name = _selectedPatient?.name ?? 'This patient';
    final clinic = visit.clinicName?.trim().isNotEmpty == true
        ? visit.clinicName!
        : 'the clinic';
    final when = DateFormat('dd MMM, HH:mm').format(visit.timestamp);
    final message = arrived
        ? '$name is already checked in at $clinic '
            '(${visit.opdState.label.toLowerCase()} since $when). Open that '
            'visit, or start a second one only if this is a separate attendance.'
        : '$name ${visit.opdState == OpdVisitState.noShow ? 'missed a visit booked' : 'is booked'} '
            'at $clinic for $when. Check that booking in, so the tests ordered '
            'for it start now, rather than starting a new visit beside it.';
    return showAppDialog<_OpdArrivalChoice>(
      context: context,
      builder: (ctx) => AppDialog(
        title: arrived ? 'Already checked in' : 'Already booked',
        icon: LucideIcons.alertTriangle,
        color: ctx.colors.warning,
        maxWidth: AppDimensions.dialogMedium,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            key: const Key('opd-new-walk-in'),
            onPressed: () => Navigator.of(ctx).pop(_OpdArrivalChoice.newVisit),
            child: Text(arrived ? 'Start a second visit' : 'New walk-in instead'),
          ),
          FilledButton(
            key: Key(arrived ? 'opd-open-existing-visit' : 'opd-check-in-booking'),
            onPressed: () => Navigator.of(ctx).pop(
              arrived ? _OpdArrivalChoice.openIt : _OpdArrivalChoice.checkInBooking,
            ),
            child: Text(arrived ? 'Open that visit' : 'Check in the booking'),
          ),
        ],
        child: Text(message, style: ctx.text.body),
      ),
    );
  }

  void _openExistingOpdVisit(String encounterId) {
    final router = GoRouter.of(context);
    Navigator.of(context).pop();
    router.go(AppLinks.encounter(encounterId));
  }

  Future<void> _handleScheduleVisit() async {
    // Read before anything is created: a decimal comma is read ("39,8"), and
    // anything else that is not a number is refused by name, not dropped.
    final unreadable = ClinicalNumber.unreadable(
      wholes: {'Heart rate': _hrCtrl.text},
      decimals: {'Temperature': _tempCtrl.text, 'Weight': _weightCtrl.text},
    );
    if (unreadable.isNotEmpty) {
      AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(unreadable));
      return;
    }
    if (_selectedPatient == null) {
      if (_isCreatingNewPatient) {
        await _handleRegisterNewPatient();
        if (_selectedPatient == null) return;
      } else {
        AppToast.snackbar(
          'Patient Required',
          'Please select or register a patient first.',
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }
    }

    if (!_visitFormKey.currentState!.validate()) return;

    // A walk-in for a patient the clinic already expects, or already has:
    // their booking is checked in, and the tests ordered for it start,
    // rather than a second visit being made beside it.
    String? arrivingOn;
    if (!_isBooking) {
      final existing = _existingOpdVisit(_selectedPatient!);
      if (existing != null) {
        final choice = await _askAboutExistingOpdVisit(existing);
        if (!mounted) return;
        switch (choice) {
          case null:
            return;
          case _OpdArrivalChoice.openIt:
            _openExistingOpdVisit(existing.id);
            return;
          case _OpdArrivalChoice.checkInBooking:
            arrivingOn = existing.id;
          case _OpdArrivalChoice.newVisit:
            break;
        }
      }
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      final int? hr = ClinicalNumber.parseWhole(_hrCtrl.text);
      final double? temp = ClinicalNumber.parse(_tempCtrl.text);
      final double? weight = ClinicalNumber.parse(_weightCtrl.text);
      final bp = _bpCtrl.text.trim().isNotEmpty ? _bpCtrl.text.trim() : null;

      final allergiesVal = _allergiesCtrl.text.trim().isNotEmpty
          ? _allergiesCtrl.text.trim()
          : null;

      final currentUserId = authCtrl.user.value?.uid;
      final booking = _isBooking;
      // What is written now is stamped now. A booking's date belongs to the
      // visit; a complaint taken at the desk today was not taken next week.
      final now = DateTime.now();

      final encounter = ClinicalService(
        id: '',
        patientId: _selectedPatient!.id,
        type: ServiceType.opd,
        // A booking is filed on the time it is booked for; a walk-in on
        // when they arrived, which is no later than now.
        timestamp: booking || _visitDateTime.isBefore(now) ? _visitDateTime : now,
        isAdmissionScheduled: booking,
        createdBy: currentUserId,
        attendingId: _attendingId,
        clinicId: _selectedClinic?.id,
        clinicName: _selectedClinic?.name,
        serviceLineId: _serviceLineId,
      );

      final String encounterId;
      if (arrivingOn != null) {
        final booked = patientCtrl.allEncounters
            .firstWhereOrNull((e) => e.id == arrivingOn);
        try {
          await patientCtrl.patientRepo.setOpdVisitState(
            arrivingOn,
            OpdVisitState.waiting,
            expected: booked?.opdState,
          );
        } catch (e) {
          AppToast.error('Not Checked In', '$e'.replaceFirst('Bad state: ', ''));
          rethrow;
        }
        encounterId = arrivingOn;
      } else {
        encounterId = await patientCtrl.addEncounter(encounter);
      }

      // The visit is open by now, so a part that fails is named, not retried
      // by saving the dialog again (which would open a second visit).
      final failed = <String>[];
      Future<void> keep(String what, Future<Object?> save) async {
        try {
          await save;
        } on Object {
          failed.add(what);
        }
      }

      if (_chiefComplaintCtrl.text.trim().isNotEmpty || (allergiesVal != null && allergiesVal.isNotEmpty)) {
        final entry = ClinicalEntry(
          id: '',
          encounterId: encounterId,
          patientId: _selectedPatient!.id,
          type: ClinicalEntryType.initialAssessment,
          authorId: currentUserId ?? '',
          authorName: authCtrl.user.value?.name ?? 'Unknown',
          // Whoever took it at the desk, as they are: it was filed under
          // "Provider" whatever their role.
          authorRole: authCtrl.user.value?.roleDisplayName ??
              authCtrl.user.value?.role ??
              'Staff',
          createdAt: now,
          initialAssessment: InitialAssessmentData(
            chiefComplaint: _chiefComplaintCtrl.text.trim(),
            allergies: allergiesVal,
            hpi: '',
            pastMedicalHistory: '',
            physicalExam: PhysicalExamData(generalAppearance: ''),
          ),
        );
        await keep('Complaint and allergies', patientCtrl.addClinicalEntry(entry));
      }

      // Vitals are measured on a patient who is here. A booking takes none.
      if (!booking &&
          (bp != null || hr != null || temp != null || weight != null)) {
        final vital = VitalEntry(
          id: '',
          patientId: _selectedPatient!.id,
          encounterId: encounterId,
          timestamp: now,
          bloodPressure: bp,
          heartRate: hr,
          temperature: temp,
          weight: weight,
          createdBy: authCtrl.user.value?.uid,
        );
        await keep(
          'Vitals (${[_bpCtrl, _hrCtrl, _tempCtrl, _weightCtrl].map((c) => c.text.trim()).where((t) => t.isNotEmpty).join(', ')})',
          patientCtrl.addVitalEntry(vital),
        );
      }
      if (failed.isNotEmpty) {
        AppToast.error(
          'Visit opened, not all of it saved',
          'Not saved: ${failed.join('; ')}. Enter them on the chart.',
        );
      }

      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (_) {
      // Error notification is handled by patientCtrl.addEncounter
    } finally {
      if (mounted) {
        setState(() {
          _isSubmitting = false;
        });
      }
    }
  }

  List<Patient> get _filteredPatients {
    if (_searchQuery.isEmpty) {
      return patientCtrl.patients;
    }
    // By name, national ID, record number - or the phone the patient gives.
    return patientCtrl.patients
        .where((p) =>
            p.matchesSearch(_searchQuery) ||
            p.phoneNumbers.any((n) => n.toLowerCase().contains(_searchQuery)))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isMobile = MediaQuery.sizeOf(context).width < AppBreakpoints.compact;

    final Widget bodyContent = Container(
      width: isMobile ? double.infinity : AppDimensions.dialogXLarge,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * (isMobile ? 0.9 : 0.85),
      ),
      padding: EdgeInsets.all(isMobile ? AppSpacing.lg : AppSpacing.xl),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: isMobile
            ? const BorderRadius.vertical(top: Radius.circular(AppRadius.dialog))
            : AppRadius.dialogAll,
      ),
      child: _WholeScroll(
        enabled: isMobile,
        child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isMobile) ...[
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                decoration: BoxDecoration(
                  color: colors.borderStrong,
                  borderRadius: const BorderRadius.all(Radius.circular(AppRadius.pill)),
                ),
              ),
            ),
          ],

          // Header
          Row(
            children: [
              const AppIconTile(icon: LucideIcons.calendarCheck),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Schedule OPD Consultation', style: context.text.dialogTitle),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      'Select or create a patient file to schedule an outpatient clinic appointment.',
                      style: context.text.caption,
                    ),
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(LucideIcons.x),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const Divider(height: 28),

          // Main Content Area (Scrollable)
          _ScrollArea(
            // On a phone the whole dialog scrolls: at 200% its header and
            // footer alone could fill it.
            whole: isMobile,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // STEP 1: PATIENT SELECTION & CREATION
                  _buildPatientSection(),
                  const SizedBox(height: 24),

                  // STEP 2: VISIT DETAILS FORM (Only enabled if patient selected)
                  if (_selectedPatient != null) ...[
                    _buildVisitSection(),
                  ],
                ],
              ),
          ),

          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 16),

          // Footer Actions, wrapping at a large text size.
          Wrap(
            alignment: WrapAlignment.end,
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                key: const Key('opd-schedule-submit'),
                onPressed: (_selectedPatient == null || _isSubmitting)
                    ? null
                    : _handleScheduleVisit,
                icon: _isSubmitting
                    ? SizedBox(
                        width: AppDimensions.iconSm,
                        height: AppDimensions.iconSm,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.onAccent,
                        ),
                      )
                    : const Icon(LucideIcons.checkCircle2, size: AppDimensions.iconMd),
                label: Text(
                  _isSubmitting
                      ? 'Saving...'
                      : (_isBooking ? 'Book Visit' : 'Check In Now'),
                ),
              ),
            ],
          ),
        ],
      ),
      ),
    );

    if (isMobile) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Material(type: MaterialType.transparency, child: bodyContent),
        ),
      );
    }

    return Dialog(
      shape: const RoundedRectangleBorder(borderRadius: AppRadius.dialogAll),
      backgroundColor: colors.card,
      child: bodyContent,
    );
  }

  /// A step of the form, on the inset surface the design system gives a
  /// panel inside a dialog.
  Widget _panel({required Widget child, Color? tint}) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: tint == null ? colors.inset : AppColors.tint(tint),
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: tint == null ? colors.border : AppColors.tintBorder(tint)),
      ),
      // Its own Material, so list rows and expanding tiles show their ink
      // on the panel rather than under it.
      child: Material(type: MaterialType.transparency, child: child),
    );
  }

  Widget _buildPatientSection() {
    final colors = context.colors;
    if (_selectedPatient != null) {
      // Selected Patient Card
      final p = _selectedPatient!;
      return _panel(
        tint: colors.accent,
        child: Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const AppIconTile(icon: LucideIcons.userCheck, circle: true),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(p.name, style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  [
                    if (p.mrn != null) p.mrnLabel,
                    'National ID ${p.nationalId.isNotEmpty ? p.nationalId : 'N/A'}',
                    p.ageString,
                    p.gender.displayName,
                  ].join('  •  '),
                  style: context.text.caption,
                ),
                if (p.phoneNumbers.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text('Phone: ${p.phoneNumbers.join(', ')}', style: context.text.caption),
                ],
              ],
            ),
            OutlinedButton.icon(
              onPressed: () {
                setState(() {
                  _selectedPatient = null;
                });
              },
              style: AppButtonStyles.dense(),
              icon: const Icon(LucideIcons.refreshCw, size: AppDimensions.iconXs),
              label: const Text('Change'),
            ),
          ],
        ),
      );
    }

    if (_isCreatingNewPatient) {
      // Inline New Patient Form
      return _panel(
        child: Form(
          key: _newPatientFormKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text('Create New Patient File', style: context.text.cardTitle),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _isCreatingNewPatient = false;
                      });
                    },
                    style: AppButtonStyles.dense(),
                    icon: const Icon(LucideIcons.search, size: AppDimensions.iconXs),
                    label: const Text('Back to Search'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _FieldRow(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Full Name *',
                        prefixIcon: Icon(LucideIcons.user, size: 18),
                      ),
                      validator: (val) =>
                          val == null || val.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _nationalIdCtrl,
                      decoration: const InputDecoration(
                        labelText: 'National ID / Passport *',
                        prefixIcon: Icon(LucideIcons.idCard, size: 18),
                      ),
                      validator: (val) =>
                          val == null || val.trim().isEmpty ? 'Required' : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _FieldRow(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: () => _selectDob(context),
                      borderRadius: AppRadius.inputAll,
                      child: InputDecorator(
                        decoration: const InputDecoration(
                          labelText: 'Date of Birth *',
                          prefixIcon: Icon(LucideIcons.calendar, size: 18),
                        ),
                        child: Text(
                          _dob == null
                              ? 'Select Date'
                              : DateFormat('yyyy-MM-dd').format(_dob!),
                          style: _dob == null
                              ? context.text.body.copyWith(color: colors.textMuted)
                              : context.text.body,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<Gender>(
                      key: const Key('new-patient-sex'),
                      initialValue: _gender,
                      decoration: const InputDecoration(
                        labelText: 'Sex *',
                        prefixIcon: Icon(LucideIcons.users, size: 18),
                      ),
                      items: Gender.values.map((g) {
                        return DropdownMenuItem(
                          value: g,
                          child: Text(g.displayName),
                        );
                      }).toList(),
                      validator: (g) => g == null ? 'Required' : null,
                      onChanged: (g) => setState(() => _gender = g),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              // No date of birth to hand: an age, and the date is estimated.
              TextFormField(
                key: const Key('opd-new-patient-age'),
                controller: _ageCtrl,
                enabled: _dob == null,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Or age in years (estimated)',
                  helperText: 'When the date of birth is not known.',
                  prefixIcon: Icon(LucideIcons.hourglass, size: AppDimensions.iconSm),
                ),
                validator: (v) {
                  final t = v?.trim() ?? '';
                  if (t.isEmpty) return null;
                  final n = int.tryParse(t);
                  return n == null || n < 0 || n > 120 ? 'An age from 0 to 120' : null;
                },
              ),
              const SizedBox(height: 12),
              // No blood group here: it is set by a grouping from a named
              // specimen (record_blood_group), never typed at registration.
              TextFormField(
                controller: _phoneCtrl,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Phone Number',
                  prefixIcon: Icon(LucideIcons.phone, size: 18),
                ),
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  key: const Key('opd-register-patient'),
                  onPressed: _isRegisteringPatient ? null : _handleRegisterNewPatient,
                  icon: _isRegisteringPatient
                      ? SizedBox(
                          width: AppDimensions.iconSm,
                          height: AppDimensions.iconSm,
                          child: CircularProgressIndicator(strokeWidth: 2, color: colors.onAccent),
                        )
                      : const Icon(LucideIcons.userPlus, size: AppDimensions.iconSm),
                  label: const Text('Save & Select Patient'),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // Search Patient Interface
    final all = _filteredPatients;
    final results = _searchQuery.isEmpty && all.length > _browseLimit
        ? (all.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)))
            .take(_browseLimit)
            .toList()
        : all;
    final more = all.length - results.length;

    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            children: [
              Text('1. Select Patient File', style: context.text.cardTitle),
              FilledButton.icon(
                onPressed: _openNewPatientForm,
                style: AppButtonStyles.dense(),
                icon: const Icon(LucideIcons.userPlus, size: AppDimensions.iconXs),
                label: const Text('New Patient File'),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Search Field
          TextField(
            controller: _searchCtrl,
            decoration: InputDecoration(
              hintText: 'Search by Patient Name, MRN or National ID...',
              prefixIcon: const Icon(LucideIcons.search, size: 18),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(LucideIcons.x, size: 16),
                      onPressed: () {
                        _searchCtrl.clear();
                      },
                    )
                  : null,
            ),
          ),
          const SizedBox(height: 12),

          // Search Results
          if (more > 0) ...[
            Text(
              'The $_browseLimit most recent of ${all.length} patients. '
              'Type a name, MRN, national ID or phone to search them all.',
              key: const Key('opd-patient-browse-limit'),
              style: context.text.caption,
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (results.isEmpty) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Column(
                  children: [
                    Icon(LucideIcons.userX, size: AppDimensions.iconHero, color: colors.textMuted),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      _searchQuery.isEmpty
                          ? 'No patients available'
                          : 'No matching patient found for "$_searchQuery"',
                      textAlign: TextAlign.center,
                      style: context.text.bodySmall.copyWith(color: colors.textMuted),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: _openNewPatientForm,
                      icon: const Icon(LucideIcons.plus, size: 14),
                      label: const Text('Register this patient now'),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            // Its own Material, so the rows' ink shows on the panel.
            Material(
              type: MaterialType.transparency,
              child: Column(
              children: List.generate(results.length, (index) {
                final patient = results[index];
                return Column(
                  children: [
                    RepaintBoundary(
                      key: ValueKey(patient.id),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        leading: CircleAvatar(
                          backgroundColor: AppColors.tint(colors.accent),
                          child: Text(
                            patient.name.isNotEmpty ? patient.name[0].toUpperCase() : 'P',
                            style: context.text.cardTitle.copyWith(color: colors.accent),
                          ),
                        ),
                        title: Text(patient.name, style: context.text.cardTitle),
                        subtitle: Text(
                          [
                            if (patient.mrn != null) patient.mrnLabel,
                            'ID ${patient.nationalId.isNotEmpty ? patient.nationalId : 'N/A'}',
                            patient.ageString,
                            patient.gender.displayName,
                          ].join(' • '),
                          style: context.text.caption,
                        ),
                        trailing: FilledButton(
                          key: Key('opd-select-patient-${patient.id}'),
                          onPressed: () => _selectPatient(patient),
                          style: AppButtonStyles.dense(),
                          child: const Text('Select'),
                        ),
                      ),
                    ),
                    if (index < results.length - 1) const Divider(height: 1),
                  ],
                );
              }),
            ),
            ),
          ],
        ],
      ),
    );
  }

  /// The clinician the visit is booked with. Only someone who writes plans
  /// can be an attending (set_encounter_attending's rule, checked again by
  /// the server on insert).
  /// How full the clinic is on the day chosen, when it has a daily limit,
  /// and the next day with space when it is full. A warning: the clerk may
  /// still book the patient who cannot come another day.
  Widget _buildDayLoad(BuildContext context) {
    final clinic = _selectedClinic;
    final cap = clinic?.dailyCapacity;
    if (clinic == null || cap == null) return const SizedBox.shrink();
    return Obx(() {
      final encounters = patientCtrl.allEncounters.toList();
      final booked = clinic.visitsOn(_visitDateTime, encounters);
      final full = booked >= cap;
      final colors = context.colors;
      final day = DateFormat('EEE d MMM').format(_visitDateTime);
      final next = full
          ? clinic.nextDayWithSpace(
              DateTime(_visitDateTime.year, _visitDateTime.month, _visitDateTime.day + 1),
              encounters,
            )
          : null;
      final hue = full ? colors.warningStrong : colors.textMuted;
      return Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: AppCard(
          key: const Key('opd-day-load'),
          padding: AppInsets.cardDense,
          color: full ? AppColors.tint(hue) : colors.inset,
          borderColor: full ? AppColors.tintBorder(hue) : colors.border,
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Icon(full ? LucideIcons.triangleAlert : LucideIcons.users,
                  size: AppDimensions.iconSm, color: hue),
              Text(
                full
                    ? '${clinic.name} is full on $day: $booked of $cap booked. '
                        'You can still book this patient.'
                    : '$booked of $cap booked on $day.',
                style: context.text.body.copyWith(color: full ? hue : null),
              ),
              if (next != null)
                OutlinedButton(
                  key: const Key('opd-next-day-with-space'),
                  onPressed: () => setState(() => _visitDateTime = next),
                  child: Text('Book ${DateFormat('EEE d MMM').format(next)} instead'),
                ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildAttendingField() {
    final candidates = attendingCandidates(authCtrl);
    return DropdownButtonFormField<String>(
      key: ValueKey('opd-attending-${_attendingId ?? 'none'}'),
      initialValue: candidates.any((u) => u.uid == _attendingId) ? _attendingId : null,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Attending Clinician *',
        prefixIcon: Icon(LucideIcons.userCheck, size: 18),
      ),
      items: [
        for (final u in candidates)
          DropdownMenuItem<String>(value: u.uid, child: Text(u.name)),
      ],
      onChanged: (id) => setState(() => _attendingId = id),
      // With nobody to choose, the server names the booker.
      validator: (id) => candidates.isNotEmpty && id == null ? 'Required' : null,
    );
  }

  Widget _buildVisitSection() {
    final colors = context.colors;
    return _panel(
      child: Form(
        key: _visitFormKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('2. OPD Visit Parameters', style: context.text.cardTitle),
            const SizedBox(height: 16),

            // Service line, which decides the clinics offered below
            Obx(() {
              final lines = CareUnitRouter.eligibleLines(_selectedPatient!, patientCtrl.serviceLines);
              if (lines.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: ServiceLinePicker(
                  lines: lines,
                  patient: _selectedPatient!,
                  value: _serviceLineId,
                  onChanged: _onServiceLineChanged,
                  collapsible: true,
                ),
              );
            }),

            // Outpatient Clinic Selection
            Obx(() {
              final clinics = CareUnitRouter.clinicsFor(_serviceLineId, patientCtrl.outpatientClinics);
              final current = clinics.firstWhereOrNull((c) => c.id == _selectedClinic?.id);
              return DropdownButtonFormField<OutpatientClinic>(
                // initialValue is read once; a new key shows a clinic the
                // service line picked.
                key: ValueKey('opd-clinic-${_serviceLineId ?? 'general'}-${current?.id ?? 'none'}'),
                initialValue: current,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Select Outpatient Clinic',
                  prefixIcon: Icon(LucideIcons.stethoscope, size: 18),
                  hintText: 'Choose an Outpatient Clinic...',
                ),
                items: [
                  const DropdownMenuItem<OutpatientClinic>(
                    value: null,
                    child: Text('General / Standard OPD Clinic'),
                  ),
                  ...clinics.map(
                    (c) => DropdownMenuItem<OutpatientClinic>(
                      value: c,
                      child: Text(
                        '${c.name} (${c.code}) — ${c.formattedDays} [${c.formattedHours}]',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (clinic) => _onClinicChanged(clinic),
              );
            }),
            const SizedBox(height: 12),

            if (_selectedClinic != null) ...[
              Builder(builder: (context) {
                final clinic = _selectedClinic!;
                final runs = clinic.operatesOn(_visitDateTime);
                return _panel(
                  tint: colors.accent,
                  child: Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.sm,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Icon(LucideIcons.calendarDays, size: AppDimensions.iconMd, color: colors.accent),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Clinic Days: ${clinic.formattedDays}  •  Hours: ${clinic.formattedHours}',
                            style: context.text.label.copyWith(color: colors.accent),
                          ),
                          if (clinic.location != null && clinic.location!.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xxs),
                            Text('Location: ${clinic.location}', style: context.text.caption),
                          ],
                        ],
                      ),
                      AppBadge(
                        key: const Key('opd-clinic-day-fit'),
                        label: runs
                            ? 'Runs ${DateFormat('EEE').format(_visitDateTime)}'
                            : 'Moved to a clinic day',
                        color: runs ? colors.successStrong : colors.warningStrong,
                        icon: runs ? LucideIcons.checkCircle2 : LucideIcons.alertTriangle,
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 12),
            ],

            // Date & Time Picker + Provider Name
            _FieldRow(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _selectVisitDateTime(context),
                    borderRadius: AppRadius.inputAll,
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Scheduled Date & Time *',
                        prefixIcon: Icon(LucideIcons.clock, size: 18),
                      ),
                      child: Text(
                        DateFormat('yyyy-MM-dd  HH:mm').format(_visitDateTime),
                        style: context.text.body,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: _buildAttendingField()),
              ],
            ),
            const SizedBox(height: 12),
            _buildDayLoad(context),

            // Chief Complaint / Reason for Visit
            TextFormField(
              controller: _chiefComplaintCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Chief Complaint / Reason for Visit',
                hintText:
                    'Describe patient complaints, symptoms, or visit reason...',
                prefixIcon: Icon(LucideIcons.fileText, size: 18),
              ),
            ),
            const SizedBox(height: 12),

            // Known Allergies
            TextFormField(
              controller: _allergiesCtrl,
              decoration: InputDecoration(
                labelText: 'Known Allergies (Global Patient Profile)',
                hintText: 'e.g. Penicillin, Latex, NSAIDs, Peanuts (or NKDA)',
                prefixIcon: const Icon(LucideIcons.shieldAlert, size: 18),
                // Typed here for speed at intake; each new entry joins the
                // structured allergy record as unverified, for a clinician
                // to confirm (docs/allergy-design.md).
                helperText: _allergiesCtrl.text.trim().isEmpty
                    ? 'Not recorded. Type what the patient reports, or NKDA.'
                    : 'New entries join the allergy record as unverified, to be confirmed.',
                helperMaxLines: 2,
                helperStyle: _allergiesCtrl.text.trim().isEmpty
                    ? context.text.helper
                    : context.text.helper.copyWith(
                        color: colors.dangerStrong,
                        fontWeight: FontWeight.w600,
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),

            if (_isBooking)
              Text(
                'Booked for ${DateFormat('EEE d MMM, HH:mm').format(_visitDateTime)}. '
                'The visit waits in the clinic list until the patient is checked in; '
                'vitals are taken then.',
                style: context.text.caption,
              )
            else
            // Optional Initial Vitals Collapsible Header
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Initial Vitals (Optional)', style: context.text.label),
              children: [
                const SizedBox(height: 8),
                _FieldRow(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _bpCtrl,
                        decoration: const InputDecoration(
                          labelText: 'BP (mmHg)',
                          hintText: '120/80',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _hrCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'HR (bpm)',
                          hintText: '72',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _tempCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Temp (°C)',
                          hintText: '36.6',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _weightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Weight (kg)',
                          hintText: '70.0',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

enum _OpenVisitChoice { openIt, secondVisit }

/// What the desk does about a walk-in whose patient already has a visit.
enum _OpdArrivalChoice { openIt, checkInBooking, newVisit }


/// Fields side by side, as a Row of Expanded children with gaps - stacked
/// one under another where the dialog is narrow or the text is large, so a
/// field label is never squeezed to a few letters at 200%.
class _FieldRow extends StatelessWidget {
  final List<Widget> children;

  const _FieldRow({required this.children});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth / AppDimensions.textFactor(context) >= AppBreakpoints.compact;
      if (wide) {
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: children);
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final w in children)
            if (w is Expanded)
              w.child
            else if (w is SizedBox && w.width != null && w.child == null)
              const SizedBox(height: AppSpacing.md)
            else
              w,
        ],
      );
    });
  }
}


/// The dialog's steps: scrolling between its header and footer, or - on a
/// phone, where the whole dialog scrolls - laid out in full.
class _ScrollArea extends StatelessWidget {
  final bool whole;
  final Widget child;

  const _ScrollArea({required this.whole, required this.child});

  @override
  Widget build(BuildContext context) =>
      whole ? child : Expanded(child: SingleChildScrollView(child: child));
}

/// The whole dialog in one scroll view, when [enabled].
class _WholeScroll extends StatelessWidget {
  final bool enabled;
  final Widget child;

  const _WholeScroll({required this.enabled, required this.child});

  @override
  Widget build(BuildContext context) =>
      enabled ? SingleChildScrollView(child: child) : child;
}
