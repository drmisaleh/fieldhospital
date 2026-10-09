import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/care_unit_routing.dart';
import '../../../../data/models/er_room.dart';
import 'care_unit_pickers.dart';
import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../app/routes/app_links.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/widgets/opd/opd_visit_actions.dart'
    show opdArrivedStates, opdVisitBesideWalkIn;
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/encounter/encounter_attending_line.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// Shows a modal dialog to start an active ER Visit immediately with ICRC ID input.
/// Shows a modal dialog to start an active ER Visit immediately with ICRC ID input.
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
  Gender _gender = Gender.male;
  String? _bloodGroup;

  // Unidentified Patient Form Controllers
  final _unidentifiedPatientFormKey = GlobalKey<FormState>();
  final _unidentifiedTagCtrl = TextEditingController();
  final _unidentifiedDescCtrl = TextEditingController();
  final _unidentifiedAgeCtrl = TextEditingController(text: '30');
  Gender _unidentifiedGender = Gender.male;
  bool _isRegisteringUnidentified = false;

  // Visit Form Controllers & State
  // Visit Form Controllers & State
  final _visitFormKey = GlobalKey<FormState>();
  late DateTime _visitDateTime;
  final TextEditingController _icrcIdCtrl = TextEditingController();

  /// Why the patient came: on the board's card, and searched there.
  final TextEditingController _complaintCtrl = TextEditingController();

  // Vitals Controllers
  final TextEditingController _tempCtrl = TextEditingController();
  final TextEditingController _hrCtrl = TextEditingController();
  final TextEditingController _bpCtrl = TextEditingController();
  final TextEditingController _spo2Ctrl = TextEditingController();

  // Anthropometrics Controllers
  final TextEditingController _weightCtrl = TextEditingController();
  final TextEditingController _heightCtrl = TextEditingController();
  final TextEditingController _muacCtrl = TextEditingController();

  ErTriageLevel _triageLevel = ErTriageLevel.urgent;

  // Care unit: the service line the patient is put on (null = general) and
  // the ER room, which follows the line and triage until picked by hand.
  String? _serviceLineId;
  String? _erRoomId;
  bool _erRoomTouched = false;

  /// Triage is a permissioned act; without it the visit is scheduled untriaged
  /// rather than rejected outright by guard_encounter_transitions.
  bool get _canTriage =>
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.triagePatient);
  String? _referralSource = 'Self-referred';
  String? _arrivalMode = 'Walk-in';
  String? _arrivalMobility = 'Walking independently';
  String? _accompaniedBy = 'Alone';
  final TextEditingController _referralDetailsCtrl = TextEditingController();
  final TextEditingController _arrivalModeDetailsCtrl = TextEditingController();
  final TextEditingController _arrivalMobilityDetailsCtrl = TextEditingController();
  final TextEditingController _accompaniedByDetailsCtrl = TextEditingController();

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
    _icrcIdCtrl.dispose();
    _complaintCtrl.dispose();
    _tempCtrl.dispose();
    _hrCtrl.dispose();
    _bpCtrl.dispose();
    _spo2Ctrl.dispose();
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
      _resuggestErRoom();
    });
  }

  void _resuggestErRoom() {
    if (_erRoomTouched) return;
    _erRoomId = CareUnitRouter.suggestErRoom(
      serviceLineId: _serviceLineId,
      triage: _canTriage ? _triageLevel : null,
      rooms: patientCtrl.erRooms,
      occupancy: CareUnitRouter.erRoomOccupancy(patientCtrl.allEncounters),
    )?.id;
  }

  void _onServiceLineChanged(String? id) {
    setState(() {
      _serviceLineId = id;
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
    _unidentifiedAgeCtrl.text = '30';
    _unidentifiedGender = Gender.male;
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
      final now = DateTime.now();
      final ageStr = _unidentifiedAgeCtrl.text.trim();
      final age = int.tryParse(ageStr) ?? 30;
      final estimatedDob = DateTime(now.year - age, 1, 1);

      String tag = _unidentifiedTagCtrl.text.trim().toUpperCase();
      if (tag.isEmpty) {
        final monthStr = [
          'JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN',
          'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'
        ][now.month - 1];
        final randSeq = (now.millisecondsSinceEpoch % 900 + 100).toString();
        tag = 'UND-${now.day.toString().padLeft(2, '0')}$monthStr-$randSeq';
      }

      final desc = _unidentifiedDescCtrl.text.trim();

      final newPatient = await patientCtrl.registerPatient(
        name: 'Unidentified $tag',
        dateOfBirth: estimatedDob,
        nationalId: tag,
        gender: _unidentifiedGender,
        phoneNumbers: const [],
        isUnidentified: true,
        dobIsEstimated: true,
        unidentifiedLabel: desc.isNotEmpty ? desc : null,
        createdViaRapidIntake: true,
      );

      if (newPatient != null) {
        if (mounted) {
          setState(() {
            _selectedPatient = newPatient;
            _casualtyTag = tag;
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
        gender: _gender,
        phoneNumbers: phone.isNotEmpty ? [phone] : ['N/A'],
        bloodGroup: _bloodGroup,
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

  String _getPreviewIcrcId() {
    final val = _icrcIdCtrl.text.trim();
    final patientCtrl = Get.find<PatientController>();
    if (val.isEmpty) {
      return patientCtrl.generateNextIcrcId(_visitDateTime);
    }
    if (val.contains('.')) return val;
    final day = _visitDateTime.day.toString().padLeft(2, '0');
    final month = _visitDateTime.month.toString().padLeft(2, '0');
    final year = (_visitDateTime.year % 100).toString().padLeft(2, '0');
    final numVal = int.tryParse(val);
    final formattedSeq = numVal != null ? numVal.toString().padLeft(3, '0') : val;
    return '$day.$month.$year.$formattedSeq';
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

      String? icrcId;
      final rawIcrc = _icrcIdCtrl.text.trim();
      if (rawIcrc.isNotEmpty) {
        icrcId = _getPreviewIcrcId();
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
        icrcId: icrcId,
        chiefComplaint: _complaintCtrl.text.trim().isEmpty ? null : _complaintCtrl.text.trim(),
        triageLevel: _canTriage ? _triageLevel : null,
        casualtyTag: _selectedPatient!.isUnidentified
            ? (_casualtyTag ?? _selectedPatient!.nationalId)
            : null,
        referralSource: referralVal,
        referringFacility: referredHospital,
        arrivalMode: modeVal,
        arrivalMobility: mobilityVal,
        accompaniedBy: accompaniedVal,
        serviceLineId: _serviceLineId,
        erRoomId: _erRoomId,
      );

      final tempVal = double.tryParse(_tempCtrl.text.trim());
      final hrVal = int.tryParse(_hrCtrl.text.trim());
      final bpVal = _bpCtrl.text.trim().isNotEmpty ? _bpCtrl.text.trim() : null;
      final spo2Val = int.tryParse(_spo2Ctrl.text.trim());
      final vital = (tempVal != null || hrVal != null || bpVal != null || spo2Val != null)
          ? VitalEntry(
              id: '',
              patientId: _selectedPatient!.id,
              encounterId: '',
              timestamp: _visitDateTime,
              temperature: tempVal,
              heartRate: hrVal,
              bloodPressure: bpVal,
              spo2: spo2Val,
              createdBy: currentUserId,
            )
          : null;

      final wtVal = double.tryParse(_weightCtrl.text.trim());
      final htVal = double.tryParse(_heightCtrl.text.trim());
      final muacVal = double.tryParse(_muacCtrl.text.trim());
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
      Future<void> start({required bool secondVisit}) => patientCtrl.startErVisit(
            visit: encounter,
            vitals: vital,
            measurement: measurement,
            secondVisit: secondVisit,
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
                      'Select or create a patient file to log an emergency room visit and assign ICRC ID.',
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
                        ? 'Tag: ${_casualtyTag ?? _selectedPatient!.nationalId}  •  Est. Age: ${_selectedPatient!.ageString}  •  ${_selectedPatient!.gender.displayName}'
                        : 'National ID: ${_selectedPatient!.nationalId.isNotEmpty ? _selectedPatient!.nationalId : "N/A"}  •  ${_selectedPatient!.ageString}  •  ${_selectedPatient!.gender.displayName}',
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
                      initialValue: _gender,
                      decoration: const InputDecoration(
                        labelText: 'Gender',
                        prefixIcon: Icon(LucideIcons.users, size: 18),
                      ),
                      items: Gender.values.map((g) {
                        return DropdownMenuItem(
                          value: g,
                          child: Text(g.displayName),
                        );
                      }).toList(),
                      onChanged: (g) {
                        if (g != null) setState(() => _gender = g);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone Number',
                        prefixIcon: Icon(LucideIcons.phone, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _bloodGroup,
                      decoration: const InputDecoration(
                        labelText: 'Blood Group (Optional)',
                        prefixIcon: Icon(LucideIcons.droplet, size: 18),
                      ),
                      items: ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-']
                          .map(
                            (bg) =>
                                DropdownMenuItem(value: bg, child: Text(bg)),
                          )
                          .toList(),
                      onChanged: (val) => setState(() => _bloodGroup = val),
                    ),
                  ),
                ],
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
                        labelText: 'Physical Wristband Tag # (Optional)',
                        hintText: 'e.g. UND-01 or auto-generated',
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
                        hintText: 'e.g. 30',
                        prefixIcon: Icon(LucideIcons.calendar, size: 18),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Required';
                        final num = int.tryParse(val.trim());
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
                initialValue: _unidentifiedGender,
                decoration: const InputDecoration(
                  labelText: 'Estimated Gender',
                  prefixIcon: Icon(LucideIcons.users, size: 18),
                ),
                items: Gender.values.map((g) {
                  return DropdownMenuItem(
                    value: g,
                    child: Text(g.displayName),
                  );
                }).toList(),
                onChanged: (g) {
                  if (g != null) setState(() => _unidentifiedGender = g);
                },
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
                    subtitle: Text(
                      'ID: ${patient.nationalId.isNotEmpty ? patient.nationalId : "N/A"} • ${patient.ageString} • ${patient.gender.displayName}',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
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
    final previewId = _getPreviewIcrcId();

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

            // ICRC ID Input Row + Date/Time
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _icrcIdCtrl,
                    keyboardType: TextInputType.text,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      labelText: 'ICRC ID (Digits or Full ID)',
                      hintText: 'e.g. 001 or 29.07.26.001',
                      prefixIcon: const Icon(LucideIcons.idCard, size: 18),
                      // Empty, the database gives the day's next number
                      // on saving; a number typed here must not be
                      // another patient's.
                      helperText: _icrcIdCtrl.text.trim().isEmpty
                          ? 'Left empty, the next number is given on saving'
                          : 'ICRC ID: $previewId',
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

            TextFormField(
              key: const Key('er-chief-complaint'),
              controller: _complaintCtrl,
              textCapitalization: TextCapitalization.sentences,
              maxLines: null,
              decoration: const InputDecoration(
                labelText: 'Chief complaint',
                hintText: 'Why the patient came, e.g. chest pain since this morning',
                prefixIcon: Icon(LucideIcons.messageSquareText, size: 18),
              ),
            ),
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
                      ? (selected) {
                          if (selected) {
                            setState(() {
                              _triageLevel = level;
                              _resuggestErRoom();
                            });
                          }
                        }
                      : null,
                );
              }).toList(),
            ),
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
              children: _referralSources.map((item) {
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
              }).toList(),
            ),
            if (_referralSource == 'Other Hospital' || _referralSource == 'Other') ...[
              const SizedBox(height: 8),
              TextFormField(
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
              }).toList(),
            ),
            if (_arrivalMode == 'Other') ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _arrivalModeDetailsCtrl,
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
              }).toList(),
            ),
            if (_arrivalMobility == 'Other') ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _arrivalMobilityDetailsCtrl,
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
              }).toList(),
            ),
            if (_accompaniedBy == 'Other') ...[
              const SizedBox(height: 8),
              TextFormField(
                controller: _accompaniedByDetailsCtrl,
                decoration: const InputDecoration(
                  labelText: 'Specify Accompanied Details *',
                  hintText: 'e.g. Neighbor / Bystander / NGO Staff',
                  prefixIcon: Icon(LucideIcons.userCheck, size: 16),
                  isDense: true,
                ),
              ),
            ],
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
  Gender _gender = Gender.male;
  String? _bloodGroup;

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
        gender: _gender,
        phoneNumbers: phone.isNotEmpty ? [phone] : ['N/A'],
        bloodGroup: _bloodGroup,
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
      final int? hr = int.tryParse(_hrCtrl.text.trim());
      final double? temp = double.tryParse(_tempCtrl.text.trim());
      final double? weight = double.tryParse(_weightCtrl.text.trim());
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
        await patientCtrl.addClinicalEntry(entry);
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
        await patientCtrl.addVitalEntry(vital);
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
                  color: Colors.teal.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  LucideIcons.calendarCheck,
                  color: Colors.teal,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Schedule OPD Consultation',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Select or create a patient file to schedule an outpatient clinic appointment.',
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
                    : _handleScheduleVisit,
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(LucideIcons.checkCircle2, size: 18),
                label: Text(
                  _isSubmitting
                      ? 'Saving...'
                      : (_isBooking ? 'Book Visit' : 'Check In Now'),
                ),
                style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                  backgroundColor: Colors.teal,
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
      // Selected Patient Card
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.teal.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.teal.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            CircleAvatar(
              backgroundColor: Colors.teal.withValues(alpha: 0.2),
              child: const Icon(LucideIcons.userCheck, color: Colors.teal),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _selectedPatient!.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'National ID: ${_selectedPatient!.nationalId.isNotEmpty ? _selectedPatient!.nationalId : "N/A"}  •  ${_selectedPatient!.ageString}  •  ${_selectedPatient!.gender.displayName}',
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                  if (_selectedPatient!.phoneNumbers.isNotEmpty) ...[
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
                      initialValue: _gender,
                      decoration: const InputDecoration(
                        labelText: 'Gender',
                        prefixIcon: Icon(LucideIcons.users, size: 18),
                      ),
                      items: Gender.values.map((g) {
                        return DropdownMenuItem(
                          value: g,
                          child: Text(g.displayName),
                        );
                      }).toList(),
                      onChanged: (g) {
                        if (g != null) setState(() => _gender = g);
                      },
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
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _phoneCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Phone Number',
                        prefixIcon: Icon(LucideIcons.phone, size: 18),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _bloodGroup,
                      decoration: const InputDecoration(
                        labelText: 'Blood Group (Optional)',
                        prefixIcon: Icon(LucideIcons.droplet, size: 18),
                      ),
                      items: ['A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-']
                          .map(
                            (bg) =>
                                DropdownMenuItem(value: bg, child: Text(bg)),
                          )
                          .toList(),
                      onChanged: (val) => setState(() => _bloodGroup = val),
                    ),
                  ),
                ],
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

    // Search Patient Interface
    final all = _filteredPatients;
    final results = _searchQuery.isEmpty && all.length > _browseLimit
        ? (all.toList()..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)))
            .take(_browseLimit)
            .toList()
        : all;
    final more = all.length - results.length;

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
                  backgroundColor: Colors.teal,
                  foregroundColor: Colors.white,
                ),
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
                    const Icon(LucideIcons.userX, size: 32, color: Colors.grey),
                    const SizedBox(height: 8),
                    Text(
                      _searchQuery.isEmpty
                          ? 'No patients available'
                          : 'No matching patient found for "$_searchQuery"',
                      style: const TextStyle(fontSize: 13, color: Colors.grey),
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
            Column(
              children: List.generate(results.length, (index) {
                final patient = results[index];
                return Column(
                  children: [
                    RepaintBoundary(
                      key: ValueKey(patient.id),
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        leading: CircleAvatar(
                          backgroundColor: Colors.teal.withValues(alpha: 0.1),
                          child: Text(
                            patient.name.isNotEmpty ? patient.name[0].toUpperCase() : 'P',
                            style: const TextStyle(color: Colors.teal, fontWeight: FontWeight.bold),
                          ),
                        ),
                        title: Text(
                          patient.name,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                        subtitle: Text(
                          'ID: ${patient.nationalId.isNotEmpty ? patient.nationalId : "N/A"} • ${patient.ageString} • ${patient.gender.displayName}',
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                        trailing: ElevatedButton(
                          onPressed: () => _selectPatient(patient),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.teal,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          ),
                          child: const Text('Select', style: TextStyle(fontSize: 12)),
                        ),
                      ),
                    ),
                    if (index < results.length - 1) const Divider(height: 1),
                  ],
                );
              }),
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

  Widget _buildVisitSection(ThemeData theme, bool isDark, Color cardBorder) {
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
              '2. OPD Visit Parameters',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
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
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.teal.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.teal.withValues(alpha: 0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      LucideIcons.calendarDays,
                      size: 18,
                      color: Colors.teal,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Clinic Days: ${_selectedClinic!.formattedDays}  •  Hours: ${_selectedClinic!.formattedHours}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.teal,
                            ),
                          ),
                          if (_selectedClinic!.location != null &&
                              _selectedClinic!.location!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Location: ${_selectedClinic!.location}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Colors.grey,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: _selectedClinic!.operatesOn(_visitDateTime)
                            ? Colors.green.withValues(alpha: 0.15)
                            : Colors.amber.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _selectedClinic!.operatesOn(_visitDateTime)
                                ? LucideIcons.checkCircle2
                                : LucideIcons.alertTriangle,
                            size: 14,
                            color: _selectedClinic!.operatesOn(_visitDateTime)
                                ? Colors.green
                                : Colors.amber.shade900,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            _selectedClinic!.operatesOn(_visitDateTime)
                                ? 'Aligned (${DateFormat('EEE').format(_visitDateTime)})'
                                : 'Auto-Oriented',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: _selectedClinic!.operatesOn(_visitDateTime)
                                  ? Colors.green
                                  : Colors.amber.shade900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],

            // Date & Time Picker + Provider Name
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _selectVisitDateTime(context),
                    borderRadius: BorderRadius.circular(8),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Scheduled Date & Time *',
                        prefixIcon: Icon(LucideIcons.clock, size: 18),
                      ),
                      child: Text(
                        DateFormat('yyyy-MM-dd  HH:mm').format(_visitDateTime),
                        style: const TextStyle(fontWeight: FontWeight.w500),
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
                helperStyle: TextStyle(
                  color: _allergiesCtrl.text.trim().isEmpty
                      ? Colors.grey
                      : const Color(0xFFEF4444),
                  fontWeight: _allergiesCtrl.text.trim().isEmpty
                      ? FontWeight.normal
                      : FontWeight.bold,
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
              title: const Text(
                'Initial Vitals (Optional)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              children: [
                const SizedBox(height: 8),
                Row(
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
