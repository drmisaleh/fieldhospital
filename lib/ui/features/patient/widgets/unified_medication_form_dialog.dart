import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/services/allergy_conflict_engine.dart';
import '../../../../data/models/patient_allergy.dart';
import 'allergies/patient_allergy_panel.dart';
import 'allergy_override_dialog.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/services/medication_scheduler_service.dart';
import '../controllers/medication_controller.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/fluid_record.dart';
import '../../workspace/widgets/patient_scope.dart';
import '../../../../data/models/burn_tbsa.dart';
import '../../../../data/models/mci_intake.dart';
import '../controllers/patient_session_controller.dart';
import 'fluid_order_panel.dart';
import '../controllers/patient_controller.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/prescription.dart';
import '../../common/widgets/app_tab_bar.dart';
import '../../../../app/theme/app_theme.dart';

enum UnifiedMedicationFormMode {
  start,
  plan,
  adjust;

  String get title {
    switch (this) {
      case UnifiedMedicationFormMode.start:
        return 'Start Medication Order';
      case UnifiedMedicationFormMode.plan:
        return 'Add Medication to Plan';
      case UnifiedMedicationFormMode.adjust:
        return 'Adjust Medication Regimen';
    }
  }

  String get subtitle {
    switch (this) {
      case UnifiedMedicationFormMode.start:
        return 'Prescribe new medication and activate schedule';
      case UnifiedMedicationFormMode.plan:
        return 'Stage medication order within clinical plan';
      case UnifiedMedicationFormMode.adjust:
        return 'Modify regimen properties while preserving historical audit trail';
    }
  }
}

class UnifiedMedicationFormDialog extends StatefulWidget {
  final String patientId;
  final String encounterId;
  final String planId;
  final String? diagnosisId;
  final double? patientWeightKg;
  final bool isErEncounter;
  final UnifiedMedicationFormMode mode;
  final MedicationOrder? originalOrder;

  /// The drug formulary to search; defaults to PatientController's.
  final List<DrugProduct>? drugProducts;

  /// Given here or a prescription, for a new order; an order being changed
  /// keeps its own. Defaults by the visit: a prescription on an OPD visit.
  final MedicationOrderKind? initialOrderKind;

  /// A fluid or blood order to start a new one from: the ER and MCI
  /// shortcuts open the form on one, so it is checked like any other.
  final FluidOrderDraft? initialFluidDraft;
  final Function(
    MedicationOrder order, {
    Map<String, Map<String, String>>? changes,
    String? adjustmentReason,
  })
  onSubmit;

  const UnifiedMedicationFormDialog({
    super.key,
    required this.patientId,
    required this.encounterId,
    required this.planId,
    this.diagnosisId,
    this.patientWeightKg,
    this.isErEncounter = false,
    this.mode = UnifiedMedicationFormMode.start,
    this.originalOrder,
    this.drugProducts,
    this.initialOrderKind,
    this.initialFluidDraft,
    required this.onSubmit,
  });

  @override
  State<UnifiedMedicationFormDialog> createState() =>
      _UnifiedMedicationFormDialogState();
}

class _UnifiedMedicationFormDialogState
    extends State<UnifiedMedicationFormDialog> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _searchController;
  late TextEditingController _medNameController;
  final FocusNode _medNameFocus = FocusNode();

  // The formulary product the name was picked from
  // (docs/pharmacy-portal-design.md §3.1). [_linkedName] is what the pick put
  // in the name field, the generic name; typing anything else unlinks it, so
  // a drug typed by name never carries a product it isn't. The product's
  // strength and form go on the order as its formulation, not in the name.
  DrugProduct? _selectedDrug;
  String? _drugProductId;
  String? _linkedName;

  // Given here (charted on the MAR), or a prescription to take away, and
  // for a prescription, who supplies it.
  late MedicationOrderKind _orderKind;
  late PrescriptionSupply _supplySource;
  bool get _isPrescription => _orderKind == MedicationOrderKind.prescription;

  // Diluent volume parsed from infusion-concentration strengths like
  // "500 mg/100 mL". Threaded through to _buildResultingOrder so new orders
  // carry the diluent without a separate form field.
  double? _parsedDiluentVolumeMl;
  late TextEditingController _doseController;
  late TextEditingController _unitController;
  late TextEditingController _durationController;
  late TextEditingController _indicationController;
  late TextEditingController _instructionsController;
  late TextEditingController _adjustmentReasonController;

  // PRN fields
  late TextEditingController _minIntervalController;
  // Structured 24h ceiling: cumulative amount (in the order's dose unit)
  // and/or an explicit max dose count — never inferred from free text.
  late TextEditingController _maxDoseAmountController;
  late TextEditingController _maxDosesCountController;

  // Continuous Infusion fields
  late TextEditingController _rateController;
  late TextEditingController _dosingUnitController;
  late TextEditingController _carrierFluidController;
  late TextEditingController _concentrationController;
  late TextEditingController _titrationTargetController;
  late TextEditingController _minRateController;
  late TextEditingController _maxRateController;
  late TextEditingController _adjustmentsController;
  late TextEditingController _monitoringController;

  static const List<String> _dosingUnits = [
    'mL/hr',
    'mcg/kg/min',
    'mcg/min',
    'units/hr',
    'mg/hr',
    'drops/min',
  ];

  static const List<String> _carrierFluids = [
    '50 mL D5W',
    '100 mL D5W',
    '100 mL Normal Saline 0.9%',
    '250 mL Normal Saline 0.9%',
    '500 mL Normal Saline 0.9%',
    '500 mL Ringer\'s Lactate',
    '1000 mL Normal Saline 0.9%',
    '1000 mL Ringer\'s Lactate',
    'None / Neat',
  ];

  late String _selectedRoute;
  late String _selectedFrequency;
  late ActionPriority _selectedPriority;
  late MedicationScheduleType _scheduleType;
  late DateTime _startAt;

  // Medication, IV fluid, or blood & colloids (docs/fluid-therapy-design.md
  // §4.1). In the fluid modes the fluid panel replaces the fields below and
  // its draft becomes the order.
  late PrescribingMode _prescribingMode;
  FluidOrderDraft? _fluidDraft;
  List<FluidWarning> _fluidWarnings = const [];

  static const List<Map<String, String>> _frequencyOptions = [
    {'code': 'QD', 'label': 'QD — Once daily (morning)'},
    {'code': 'QHS', 'label': 'QHS — Once daily (at bedtime)'},
    {'code': 'BID', 'label': 'BID — Twice daily (daytime)'},
    {'code': 'Q12H', 'label': 'Q12H — Every 12 hours (strict)'},
    {'code': 'TID', 'label': 'TID — 3 times daily (with meals)'},
    {'code': 'Q8H', 'label': 'Q8H — Every 8 hours (strict)'},
    {'code': 'QID', 'label': 'QID — 4 times daily (waking hours)'},
    {'code': 'Q6H', 'label': 'Q6H — Every 6 hours (strict)'},
    {'code': 'Q4H', 'label': 'Q4H — Every 4 hours (intensive)'},
    {'code': 'QOD', 'label': 'QOD — Every other day (48 hours)'},
    {'code': 'Q72H', 'label': 'Q72H — Every 3 days (72 hours)'},
    {'code': 'QWEEKLY', 'label': 'Once Weekly (on start day)'},
    {'code': 'BIW', 'label': 'BIW — Twice weekly (Mon, Thu)'},
    {'code': 'TIW', 'label': 'TIW — 3 times a week (Mon, Wed, Fri)'},
    {'code': 'CUSTOM', 'label': 'Custom Schedule / Specific Days...'},
  ];

  static List<String> get _frequencies =>
      _frequencyOptions.map((f) => f['code']!).toList();

  static String _normalizeFrequency(String? freq) {
    if (freq == null) return 'QD';
    if (freq == 'Q24H' || freq == 'DAILY' || freq == 'ONCE') return 'QD';
    if (freq.contains('CUSTOM') || freq.contains('Weekly') || freq.contains('Every')) {
      return _frequencies.contains(freq) ? freq : 'CUSTOM';
    }
    return _frequencies.contains(freq) ? freq : 'QD';
  }

  /// Extracts the leading numeric portion of a stored rate string (e.g.
  /// "0.05 mcg/kg/min" -> "0.05"). Infusion rate/min-rate/max-rate are
  /// persisted as combined "value unit" strings, but the unit is also
  /// tracked separately via dosingUnit — so re-seeding a numeric-only
  /// TextField with the combined string (and later re-appending dosingUnit
  /// on submit) would compound the unit on every adjust. Always seed
  /// numeric rate fields through this helper, never with the raw combined
  /// string.
  static String _numericRatePrefix(String? combined, {String fallback = ''}) {
    if (combined == null || combined.trim().isEmpty) return fallback;
    final match = RegExp(r'^[\d.]+').firstMatch(combined.trim());
    return match?.group(0) ?? fallback;
  }

  // Custom Schedule State
  String _customScheduleMode = 'weekdays'; // 'weekdays' | 'interval'
  Set<int> _customWeekdays = {1, 3, 5}; // 1=Mon .. 7=Sun
  late TextEditingController _customIntervalController;
  String _customIntervalUnit = 'Hours'; // 'Hours' | 'Days'

  final List<Map<String, String>> _medicationCatalog = [
    {
      'name': 'Ceftriaxone',
      'dose': '2',
      'unit': 'g',
      'route': 'IV',
      'freq': 'QD',
    },
    {
      'name': 'Omeprazole',
      'dose': '40',
      'unit': 'mg',
      'route': 'IV',
      'freq': 'QD',
    },
    {
      'name': 'Paracetamol',
      'dose': '1',
      'unit': 'g',
      'route': 'IV',
      'freq': 'PRN',
    },
    {
      'name': 'Noradrenaline Infusion',
      'dose': '4',
      'unit': 'mg',
      'route': 'IV',
      'freq': 'Continuous',
      'carrier': '50 mL D5W',
      'rate': '0.05',
      'dosingUnit': 'mcg/kg/min',
      'target': 'Maintain MAP > 65 mmHg',
      'minRate': '0.02',
      'maxRate': '0.5',
    },
    {
      'name': 'Heparin Infusion',
      'dose': '25000',
      'unit': 'units',
      'route': 'IV',
      'freq': 'Continuous',
      'carrier': '250 mL Normal Saline 0.9%',
      'rate': '1000',
      'dosingUnit': 'units/hr',
      'target': 'Target PTT 60–80 seconds',
      'minRate': '500',
      'maxRate': '2000',
    },
    {
      'name': 'Insulin Regular Infusion',
      'dose': '100',
      'unit': 'units',
      'route': 'IV',
      'freq': 'Continuous',
      'carrier': '100 mL Normal Saline 0.9%',
      'rate': '5',
      'dosingUnit': 'units/hr',
      'target': 'Blood Glucose 140–180 mg/dL',
      'minRate': '1',
      'maxRate': '20',
    },
    {
      'name': 'Propofol 1% Infusion',
      'dose': '1000',
      'unit': 'mg',
      'route': 'IV',
      'freq': 'Continuous',
      'carrier': 'None / Neat',
      'rate': '25',
      'dosingUnit': 'mcg/kg/min',
      'target': 'RASS Score -2 to -1',
      'minRate': '5',
      'maxRate': '50',
    },
    {
      'name': 'Maintenance 0.9% Saline',
      'therapy': 'ivFluid',
      'purpose': 'maintenance',
      'fluidClass': 'crystalloidIsotonic',
      'dose': '1000',
      'unit': 'mL',
      'route': 'IV',
      'freq': 'Continuous',
      'carrier': 'None / Neat',
      'rate': '100',
      'dosingUnit': 'mL/hr',
      'target': 'Hydration / Line patency',
    },
    {
      'name': 'Metronidazole',
      'dose': '500',
      'unit': 'mg',
      'route': 'IV',
      'freq': 'Q8H',
    },
    {
      'name': 'Morphine',
      'dose': '5',
      'unit': 'mg',
      'route': 'IV',
      'freq': 'PRN',
    },
  ];

  // The formulary's routes and dose units, which drug_products is checked
  // against, so a product always prefills a value these offer.
  final List<String> _routes = [...DrugFormulary.routes];
  final List<String> _units = [...DrugFormulary.doseUnits];

  @override
  void initState() {
    super.initState();
    final orig = widget.originalOrder;
    _prescribingMode = PrescribingMode.of(orig);
    _orderKind = orig?.orderKind ??
        widget.initialOrderKind ??
        (_isOpdEncounter() ? MedicationOrderKind.prescription : MedicationOrderKind.administered);
    _supplySource = orig?.supplySource ?? PrescriptionSupply.pharmacy;
    // An order being changed keeps its formulary link while its name does.
    _drugProductId = orig?.drugProductId;
    _selectedDrug = DrugFormulary.byId(_drugProductId, _allDrugProducts());
    _linkedName = _drugProductId != null ? orig?.medicationName.trim() : null;
    _fluidDraft = orig != null && _prescribingMode != PrescribingMode.medication
        ? FluidOrderDraft.fromOrder(orig, products: _offeredFluidProducts())
        : null;
    final startFrom = orig == null ? widget.initialFluidDraft : null;
    if (startFrom != null) {
      _prescribingMode = PrescribingMode.values.firstWhere(
        (m) => m.purposes.contains(startFrom.purpose),
        orElse: () => PrescribingMode.ivFluid,
      );
      _fluidDraft = startFrom;
    }

    _customIntervalController = TextEditingController(text: '36');
    _dosingUnitController = TextEditingController(text: 'mL/hr');
    _carrierFluidController = TextEditingController(text: '50 mL D5W');
    _titrationTargetController = TextEditingController();
    _minRateController = TextEditingController();
    _maxRateController = TextEditingController();

    if (orig != null) {
      if (orig.route.isNotEmpty && !_routes.contains(orig.route)) {
        _routes.add(orig.route);
      }
      if (orig.unit.isNotEmpty && !_units.contains(orig.unit)) {
        _units.add(orig.unit);
      }

      _searchController = TextEditingController(text: orig.medicationName);
      _medNameController = TextEditingController(text: orig.medicationName);
      _doseController = TextEditingController(text: orig.dose);
      _unitController = TextEditingController(text: orig.unit);
      _durationController = TextEditingController(
        text: orig.duration ?? '7 days',
      );
      _indicationController = TextEditingController(
        text: orig.indication ?? '',
      );
      _instructionsController = TextEditingController(
        text: orig.instructions ?? '',
      );
      _adjustmentReasonController = TextEditingController(
        text: widget.mode == UnifiedMedicationFormMode.adjust
            ? 'Clinical response adjustment'
            : '',
      );

      _minIntervalController = TextEditingController(
        text: orig.minimumIntervalMinutes?.toString() ?? '240',
      );
      _maxDoseAmountController = TextEditingController(
        text: (orig.schedule.maxDoseAmountPer24h ?? orig.maxDoseAmountPer24h)?.toString() ?? '',
      );
      _maxDosesCountController = TextEditingController(
        text: orig.schedule.maxDosesPer24h?.toString() ?? '',
      );
      _rateController = TextEditingController(
        text: _numericRatePrefix(orig.currentInfusionRate ?? orig.infusionRate),
      );
      _dosingUnitController.text = orig.dosingUnit ?? orig.schedule.dosingUnit ?? 'mL/hr';
      _carrierFluidController.text = orig.carrierFluid ?? orig.schedule.carrierFluid ?? '50 mL D5W';
      _concentrationController = TextEditingController(
        text: orig.concentration ?? orig.schedule.concentration ?? '100 units / 100 mL NS',
      );
      _titrationTargetController.text = orig.titrationTarget ?? orig.schedule.titrationTarget ?? '';
      _minRateController.text = _numericRatePrefix(orig.minInfusionRate ?? orig.schedule.minInfusionRate);
      _maxRateController.text = _numericRatePrefix(orig.maxInfusionRate ?? orig.schedule.maxInfusionRate);
      _adjustmentsController = TextEditingController(
        text: orig.adjustments ?? '',
      );
      _monitoringController = TextEditingController(
        text: orig.monitoringRequirements ?? 'Check vitals q4h',
      );

      if (orig.schedule.daysOfWeek != null && orig.schedule.daysOfWeek!.isNotEmpty) {
        _customWeekdays = orig.schedule.daysOfWeek!.toSet();
        _customScheduleMode = 'weekdays';
      } else if (orig.schedule.intervalHours != null) {
        _customIntervalController.text = orig.schedule.intervalHours.toString();
        _customScheduleMode = 'interval';
      }

      _selectedRoute = _routes.contains(orig.route)
          ? orig.route
          : _routes.first;
      _selectedFrequency = orig.scheduleType == MedicationScheduleType.prn
          ? 'PRN'
          : (orig.scheduleType == MedicationScheduleType.continuous
              ? 'Continuous'
              : (orig.scheduleType == MedicationScheduleType.stat
                  ? 'STAT'
                  : _normalizeFrequency(orig.frequency)));
      _selectedPriority = orig.priority;
      _scheduleType = orig.scheduleType;
      _startAt = orig.startAt;
    } else {
      _searchController = TextEditingController();
      _medNameController = TextEditingController(text: 'Ceftriaxone');
      _doseController = TextEditingController(text: '2');
      _unitController = TextEditingController(text: 'g');
      _durationController = TextEditingController(text: '7 days');
      _indicationController = TextEditingController();
      _instructionsController = TextEditingController();
      _adjustmentReasonController = TextEditingController();

      _minIntervalController = TextEditingController(text: '240');
      _maxDoseAmountController = TextEditingController();
      _maxDosesCountController = TextEditingController();
      _rateController = TextEditingController();
      _concentrationController = TextEditingController(
        text: '100 units / 100 mL NS',
      );
      _adjustmentsController = TextEditingController();
      _monitoringController = TextEditingController(text: 'Check vitals q4h');

      _selectedRoute = 'IV';
      _selectedFrequency = 'QD';
      _selectedPriority = ActionPriority.routine;
      // The ER gives a first dose now; a prescription is for home.
      _scheduleType = widget.isErEncounter && !_isPrescription
          ? MedicationScheduleType.stat
          : MedicationScheduleType.scheduled;
      _startAt = DateTime.now();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _medNameController.dispose();
    _doseController.dispose();
    _unitController.dispose();
    _durationController.dispose();
    _indicationController.dispose();
    _instructionsController.dispose();
    _adjustmentReasonController.dispose();
    _minIntervalController.dispose();
    _maxDoseAmountController.dispose();
    _maxDosesCountController.dispose();
    _rateController.dispose();
    _dosingUnitController.dispose();
    _carrierFluidController.dispose();
    _concentrationController.dispose();
    _titrationTargetController.dispose();
    _minRateController.dispose();
    _maxRateController.dispose();
    _adjustmentsController.dispose();
    _monitoringController.dispose();
    _customIntervalController.dispose();
    _medNameFocus.dispose();
    super.dispose();
  }

  void _applyCatalogItem(Map<String, String> item) {
    setState(() {
      _medNameController.text = item['name']!;
      _searchController.text = item['name']!;
      // A preset is prescribed by name, not as a formulary product.
      _selectedDrug = null;
      _drugProductId = null;
      _linkedName = null;
      _doseController.text = item['dose']!;
      _unitController.text = item['unit']!;
      _selectedRoute = item['route']!;
      // Always overwrite every continuous-infusion field to the new item's
      // value OR clear it — never leave the previous drug's guardrails
      // attached to a different drug (e.g. Heparin's 500-2000 units/hr
      // limits must not survive a switch to Maintenance Saline).
      _carrierFluidController.text = item['carrier'] ?? '';
      _rateController.text = item['rate'] ?? '';
      _dosingUnitController.text = item['dosingUnit'] ?? _dosingUnits.first;
      _titrationTargetController.text = item['target'] ?? '';
      _minRateController.text = item['minRate'] ?? '';
      _maxRateController.text = item['maxRate'] ?? '';

      if (widget.isErEncounter && !_isPrescription) {
        _scheduleType = MedicationScheduleType.stat;
        _selectedFrequency = 'STAT';
      } else if (item['freq'] == 'Continuous') {
        _scheduleType = MedicationScheduleType.continuous;
        _selectedFrequency = 'Continuous';
      } else if (item['freq']!.contains('PRN')) {
        _scheduleType = MedicationScheduleType.prn;
        _selectedFrequency = 'PRN';
      } else if (item['freq'] == 'STAT') {
        _scheduleType = MedicationScheduleType.stat;
        _selectedFrequency = 'STAT';
      } else {
        _scheduleType = MedicationScheduleType.scheduled;
        _selectedFrequency = _normalizeFrequency(item['freq']);
      }
    });
  }

  MedicationOrder _buildResultingOrder() {
    final fluidDraft = _fluidDraft;
    if (_prescribingMode != PrescribingMode.medication && fluidDraft != null) {
      return _buildFluidOrder(fluidDraft);
    }
    final medName = _medNameController.text.trim();
    final dose = _doseController.text.trim();
    final unit = _unitController.text.trim();
    final route = _selectedRoute;


    final rateVal = _rateController.text.trim();
    final dosingUnit = _dosingUnitController.text.trim();
    // The field validates as required for a continuous order, so an empty
    // rate never reaches the order as an invented number.
    final combinedRate = rateVal.isNotEmpty ? '$rateVal $dosingUnit' : '';
    final carrier = _carrierFluidController.text.trim();
    final target = _titrationTargetController.text.trim();
    final minRate = _minRateController.text.trim().isNotEmpty ? '${_minRateController.text.trim()} $dosingUnit' : null;
    final maxRate = _maxRateController.text.trim().isNotEmpty ? '${_maxRateController.text.trim()} $dosingUnit' : null;

    final maxDoseAmount = num.tryParse(_maxDoseAmountController.text.trim());
    final maxDosesCount = int.tryParse(_maxDosesCountController.text.trim());
    final maxDoseUnit = maxDoseAmount != null ? unit : null;
    // maxDailyDose display string is now a MedicationOrder getter, derived
    // from schedule.maxDoseAmountPer24h/maxDoseUnit/maxDosesPer24h once
    // this order is constructed — no need to precompute it here.

    final MedicationSchedule schedule;
    if (_scheduleType == MedicationScheduleType.prn) {
      schedule = MedicationSchedule(
        kind: ScheduleKind.prn,
        minIntervalMinutes: int.tryParse(_minIntervalController.text.trim()) ?? 240,
        maxDosesPer24h: maxDosesCount,
        maxDoseAmountPer24h: maxDoseAmount,
        maxDoseUnit: maxDoseUnit,
        prnIndication: _indicationController.text.trim().isNotEmpty ? _indicationController.text.trim() : 'As needed',
      );
    } else if (_scheduleType == MedicationScheduleType.continuous) {
      schedule = MedicationSchedule(
        kind: ScheduleKind.continuous,
        infusionRate: combinedRate,
        concentration: _concentrationController.text.trim().isNotEmpty ? _concentrationController.text.trim() : null,
        carrierFluid: carrier.isNotEmpty ? carrier : null,
        dosingUnit: dosingUnit.isNotEmpty ? dosingUnit : 'mL/hr',
        titrationTarget: target.isNotEmpty ? target : null,
        minInfusionRate: minRate,
        maxInfusionRate: maxRate,
      );
    } else if (_scheduleType == MedicationScheduleType.stat) {
      schedule = const MedicationSchedule(
        kind: ScheduleKind.oneTime,
      );
    } else if (_selectedFrequency == 'CUSTOM') {
      if (_customScheduleMode == 'weekdays') {
        final sortedDays = _customWeekdays.isEmpty ? [_startAt.weekday] : (_customWeekdays.toList()..sort());
        schedule = MedicationSchedule(
          kind: ScheduleKind.weekly,
          daysOfWeek: sortedDays,
          clockTimes: [DateFormat('HH:mm').format(_startAt)],
        );
      } else {
        final intervalVal = int.tryParse(_customIntervalController.text.trim()) ?? 36;
        final totalHours = _customIntervalUnit == 'Days' ? (intervalVal * 24) : intervalVal;
        schedule = MedicationSchedule(
          kind: ScheduleKind.fixedInterval,
          intervalHours: totalHours,
        );
      }
    } else {
      schedule = MedicationSchedule.fromPreset(_selectedFrequency);
    }

    // A PRN prescription still has a course: it is supplied for so many days.
    final dur = ((_scheduleType == MedicationScheduleType.prn && !_isPrescription) ||
            _scheduleType == MedicationScheduleType.stat ||
            _scheduleType == MedicationScheduleType.continuous)
        ? null
        : _durationController.text.trim();
    final indication = _indicationController.text.trim();
    final instructions = _instructionsController.text.trim();

    final isAdjusting =
        widget.mode == UnifiedMedicationFormMode.adjust &&
        widget.originalOrder != null;
    final orig = widget.originalOrder;

    final version = isAdjusting ? (orig!.version + 1) : (orig?.version ?? 1);
    final parentId = isAdjusting ? orig!.id : orig?.parentOrderId;

    final MedicationCourse course;
    if (_scheduleType == MedicationScheduleType.stat) {
      course = const MedicationCourse(kind: CourseKind.singleDose);
    } else if (dur != null && dur.isNotEmpty) {
      final matchDays = RegExp(r'(\d+)\s*day', caseSensitive: false).firstMatch(dur);
      final matchDoses = RegExp(r'(\d+)\s*dose', caseSensitive: false).firstMatch(dur);
      if (matchDays != null) {
        course = MedicationCourse(kind: CourseKind.duration, durationDays: int.tryParse(matchDays.group(1)!));
      } else if (matchDoses != null) {
        course = MedicationCourse(kind: CourseKind.doseCount, maxDoseCount: int.tryParse(matchDoses.group(1)!));
      } else {
        final days = int.tryParse(dur);
        if (days != null) {
          course = MedicationCourse(kind: CourseKind.duration, durationDays: days);
        } else {
          course = const MedicationCourse(kind: CourseKind.untilDiscontinued);
        }
      }
    } else {
      course = const MedicationCourse(kind: CourseKind.untilDiscontinued);
    }

    return MedicationOrder(
      id: isAdjusting ? '' : (orig?.id ?? ''),
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      planId: widget.planId,
      diagnosisId: widget.diagnosisId,
      medicationId: medName,
      medicationName: medName,
      genericName: _selectedDrug?.genericName ?? (_drugProductId != null ? orig?.genericName : null),
      drugProductId: _drugProductId,
      formulation: _drugProductId != null ? (_selectedDrug?.formulation ?? orig?.formulation) : null,
      orderKind: _orderKind,
      supplySource: _isPrescription ? _supplySource : null,
      dose: dose,
      unit: unit,
      route: route,
      schedule: schedule,
      course: course,
      startAt: _startAt,
      indication: indication.isNotEmpty ? indication : null,
      priority: _selectedPriority,
      instructions: instructions.isNotEmpty ? instructions : null,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      status: (_scheduleType == MedicationScheduleType.continuous)
          ? (isAdjusting ? (orig?.status ?? MedicationOrderStatus.onHold) : MedicationOrderStatus.onHold)
          : MedicationOrderStatus.active,
      infusionState: (_scheduleType == MedicationScheduleType.continuous)
          ? (isAdjusting
              ? orig?.infusionState?.copyWith(
                  pausedAtRate: orig.status == MedicationOrderStatus.onHold ? combinedRate : orig.infusionState?.pausedAtRate,
                  currentRate: orig.status == MedicationOrderStatus.active ? combinedRate : null,
                  // The volume rate for the new rate; the server settles the
                  // old run and restarts the clock on the new version.
                  rateMlPerHr: orig.status == MedicationOrderStatus.active
                      ? MedicationInfusionState.mlPerHour(
                          combinedRate,
                          dose: dose,
                          unit: unit,
                          carrierFluid: carrier.isNotEmpty ? carrier : null,
                          concentration: _concentrationController.text.trim(),
                        )
                      : null,
                )
              : MedicationInfusionState(
                  status: 'paused',
                  pausedAtRate: combinedRate,
                ))
          : null,
      adjustments: _adjustmentsController.text.trim().isNotEmpty ? _adjustmentsController.text.trim() : null,
      monitoringRequirements: _monitoringController.text.trim().isNotEmpty ? _monitoringController.text.trim() : null,
      // What kind of therapy it is: kept from the order being changed, else
      // taken from a catalogue preset such as Maintenance 0.9% Saline.
      therapyCategory: orig?.therapyCategory ?? _catalogTherapy(medName),
      fluidProfile: orig != null ? orig.fluidProfile : _catalogFluidProfile(medName),
      diluentVolumeMl: _parsedDiluentVolumeMl ?? orig?.diluentVolumeMl,
      parentOrderId: parentId,
      version: version,
    );
  }

  /// Every formulary product, archived ones included (an order being
  /// changed may name one); searching offers only the active ones.
  List<DrugProduct> _allDrugProducts() =>
      widget.drugProducts ??
      (Get.isRegistered<PatientController>()
          ? Get.find<PatientController>().drugProducts.toList()
          : const <DrugProduct>[]);

  static String _fmtNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// Prescribes [p]: its generic name as the name, its dose unit, default route,
  /// a dose parsed from strength when unambiguous, and its daily ceiling
  /// as the PRN limit. Infusion-concentration strengths also set the
  /// diluent volume. A different drug, so the last one's ceiling and
  /// infusion guardrails go, as in [_applyCatalogItem].
  void _applyDrugProduct(DrugProduct p) {
    // Parse strength into dose/unit/diluent before setState so the values
    // are available synchronously inside the state callback.
    final parsed = _scheduleType != MedicationScheduleType.continuous
        ? DrugProduct.parseStrength(p.strength, p.doseUnit)
        : null;

    setState(() {
      _selectedDrug = p;
      _drugProductId = p.id;
      _linkedName = p.genericName.trim();
      _medNameController.text = _linkedName!;
      _searchController.text = _linkedName!;
      if (_units.contains(p.doseUnit)) _unitController.text = p.doseUnit;
      final route = p.defaultRoute;
      if (route != null) {
        if (!_routes.contains(route)) _routes.add(route);
        _selectedRoute = route;
      }
      _maxDoseAmountController.text = p.maxDailyDose == null ? '' : _fmtNum(p.maxDailyDose!);
      _titrationTargetController.text = '';
      _minRateController.text = '';
      _maxRateController.text = '';

      // Auto-fill dose from strength when parseable. Concentrations compute
      // total dose (mg/mL × mL). Compounds use the primary ingredient's dose.
      // Continuous infusions are excluded — their dose semantics differ.
      if (parsed != null) {
        _doseController.text = parsed.dose;
        if (_units.contains(parsed.unit)) _unitController.text = parsed.unit;
        _parsedDiluentVolumeMl = parsed.diluentVolumeMl;
      } else {
        _parsedDiluentVolumeMl = null;
      }
    });
  }

  void _onMedNameEdited(String text) {
    setState(() {
      if (_drugProductId != null && text.trim() != _linkedName) {
        _selectedDrug = null;
        _drugProductId = null;
        _linkedName = null;
      }
    });
  }

  /// The medication name, searching the formulary as it is typed. Anything
  /// may still be typed: a drug not in the formulary is prescribed by name.
  Widget _buildMedicationNameField(bool isAdjust) {
    final products = _allDrugProducts();
    final drug = _selectedDrug;
    String? helper;
    Color? helperColor;
    // Which product was picked: the name field holds only its generic name.
    final fromFormulary = drug != null && drug.formulation.isNotEmpty
        ? 'From the formulary: ${drug.formulation}'
        : 'From the formulary';
    if (isAdjust) {
      helper = 'Locked — discontinue and start a new order to change the drug';
    } else if (drug != null && (drug.isControlled || drug.isHighAlert)) {
      helper = [
        if (drug.isControlled) 'Controlled drug',
        if (drug.isHighAlert) 'High-alert medicine: double-check dose and route',
        fromFormulary,
      ].join(' · ');
      helperColor = const Color(0xFFB45309);
    } else if (_drugProductId != null) {
      helper = fromFormulary;
    } else if (products.isNotEmpty && _medNameController.text.trim().isNotEmpty) {
      helper = 'Not in the formulary: the pharmacy will see the name as typed';
    }
    return RawAutocomplete<DrugProduct>(
      textEditingController: _medNameController,
      focusNode: _medNameFocus,
      displayStringForOption: (p) => p.genericName.trim(),
      optionsBuilder: (value) => isAdjust || value.text.trim() == _linkedName
          ? const <DrugProduct>[]
          : DrugFormulary.search(value.text, products, preferredRoute: _selectedRoute),
      onSelected: _applyDrugProduct,
      fieldViewBuilder: (context, controller, focusNode, onFieldSubmitted) => TextFormField(
        key: const Key('med-name'),
        controller: controller,
        focusNode: focusNode,
        readOnly: isAdjust,
        enabled: !isAdjust,
        onChanged: _onMedNameEdited,
        validator: (v) => (v == null || v.trim().isEmpty) ? 'Medication name required' : null,
        decoration: InputDecoration(
          labelText: 'Medication Name *',
          hintText: products.isEmpty || isAdjust ? null : 'Search the formulary or type a name',
          border: const OutlineInputBorder(),
          isDense: true,
          helperText: helper,
          helperStyle: helperColor == null ? null : TextStyle(color: helperColor, fontWeight: FontWeight.w600),
          helperMaxLines: 2,
        ),
      ),
      optionsViewBuilder: (context, onSelected, options) => Align(
        alignment: Alignment.topLeft,
        child: Material(
          elevation: 4,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320, maxWidth: 480),
            child: ListView(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              children: [
                for (final p in options)
                  ListTile(
                    key: ValueKey('drug-option-${p.id}'),
                    dense: true,
                    title: Text(p.label),
                    subtitle: Text([
                      p.routes.join(', '),
                      if (p.isControlled) 'Controlled',
                      if (p.isHighAlert) 'High alert',
                      if (p.brandName != null) p.brandName!,
                    ].join(' · ')),
                    onTap: () => onSelected(p),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  TherapyCategory _catalogTherapy(String name) {
    final entry = _medicationCatalog.firstWhereOrNull((m) => m['name'] == name);
    return TherapyCategory.fromString(entry?['therapy']);
  }

  FluidProfile? _catalogFluidProfile(String name) {
    final entry = _medicationCatalog.firstWhereOrNull((m) => m['name'] == name);
    final purpose = FluidPurpose.fromString(entry?['purpose']);
    final fluidClass = FluidClass.fromString(entry?['fluidClass']);
    if (purpose == null || fluidClass == null) return null;
    return FluidProfile(purpose: purpose, fluidClass: fluidClass);
  }

  Future<void> _selectFirstDoseTime() async {
    final pickedDate = await showDatePicker(
      context: context,
      initialDate: _startAt,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (pickedDate == null || !mounted) return;

    final pickedTime = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_startAt),
    );
    if (pickedTime == null || !mounted) return;

    setState(() {
      _startAt = DateTime(
        pickedDate.year,
        pickedDate.month,
        pickedDate.day,
        pickedTime.hour,
        pickedTime.minute,
      );
    });
  }

  Future<void> _handleFormSubmission() async {
    if (!_formKey.currentState!.validate()) return;

    if (_prescribingMode != PrescribingMode.medication) {
      final blocking = _fluidWarnings.where((w) => w.blocks).toList();
      if (_fluidDraft == null || blocking.isNotEmpty) {
        AppToast.warning(
          'Incomplete Order',
          blocking.isNotEmpty
              ? blocking.first.message
              : 'Complete the fluid order first.',
        );
        return;
      }
    }

    // A massive transfusion pack is released as one STAT order per
    // component.
    final draft = _fluidDraft;
    if (_prescribingMode != PrescribingMode.medication &&
        draft != null &&
        draft.blood?.mtpPack != null &&
        widget.originalOrder == null &&
        widget.mode != UnifiedMedicationFormMode.adjust) {
      for (final d in draft.massiveTransfusionPack(_nextTransfusionPack(), _offeredFluidProducts())) {
        widget.onSubmit(_buildFluidOrder(d, priority: ActionPriority.stat));
      }
      Navigator.of(context).pop();
      return;
    }

    if (!_guardrailsMatchDosingUnit()) return;

    var newOrder = _buildResultingOrder();

    // The drug against the allergy record. The controller does the same
    // check again on save, so a path that skips this form is still caught;
    // asking here means the prescriber is told before the form closes.
    final conflicts = await _medications()?.checkAllergies(newOrder) ?? const <AllergyConflict>[];
    if (!mounted) return;
    if (AllergyOverrideDialog.needsAsking(conflicts)) {
      final overrideReason = await AllergyOverrideDialog.show(
        context,
        drugs: [DrugConflicts(newOrder.medicationName, conflicts)],
        administering: false,
      );
      if (!mounted) return;
      if (overrideReason == null || overrideReason.trim().isEmpty) return;
      newOrder = newOrder.copyWith(allergyOverrideReason: overrideReason.trim());
    }

    Map<String, Map<String, String>>? changes;
    String? reason;

    if (widget.mode == UnifiedMedicationFormMode.adjust &&
        widget.originalOrder != null) {
      changes = widget.originalOrder!.computeDiff(newOrder);
      reason = _adjustmentReasonController.text.trim();
    }

    widget.onSubmit(newOrder, changes: changes, adjustmentReason: reason);
    Navigator.of(context).pop();
  }

  /// An OPD visit prescribes to take home by default; the ER and wards give
  /// doses here.
  bool _isOpdEncounter() {
    if (!Get.isRegistered<PatientController>()) return false;
    final encounter =
        Get.find<PatientController>().allEncounters.firstWhereOrNull((e) => e.id == widget.encounterId);
    return encounter?.type == ServiceType.opd;
  }

  /// Given here (charted on the MAR) or a prescription to take away. Fixed
  /// once an order exists, like the kind of therapy.
  Widget _buildOrderKindToggle() {
    final locked = widget.originalOrder != null;
    return AppTabBar<MedicationOrderKind>(
      tabKey: const Key('order-kind'),
      enabled: !locked,
      selectedValue: _orderKind,
      items: const [
        AppTabItem(
          value: MedicationOrderKind.administered,
          label: 'Given here',
          icon: LucideIcons.clipboardList,
        ),
        AppTabItem(
          value: MedicationOrderKind.prescription,
          label: 'Prescription',
          icon: LucideIcons.fileText,
        ),
      ],
      onSelected: locked
          ? null
          : (selection) => setState(() {
                _orderKind = selection;
                // A prescription is never a continuous infusion.
                if (_isPrescription && _scheduleType == MedicationScheduleType.continuous) {
                  _scheduleType = MedicationScheduleType.scheduled;
                  if (!_frequencies.contains(_selectedFrequency)) _selectedFrequency = _frequencies.first;
                }
              }),
    );
  }

  /// A prescription's own details: how long the course runs, who supplies
  /// it, and how much that comes to.
  Widget _buildPrescriptionCard(MedicationOrder candidate) {
    final estimate = PrescriptionQuantity.estimate(candidate, _selectedDrug);
    final fromPharmacy = _supplySource == PrescriptionSupply.pharmacy;
    return Container(
      key: const Key('prescription-card'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Prescription, taken at home', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
          const SizedBox(height: 2),
          Text(
            'No doses are charted. ${fromPharmacy ? 'The pharmacy supplies the whole course.' : 'The patient fills it elsewhere.'}',
            style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              if (_scheduleType != MedicationScheduleType.stat) ...[
                Expanded(
                  child: TextFormField(
                    key: const Key('rx-duration'),
                    controller: _durationController,
                    onChanged: (_) => setState(() {}),
                    validator: (_) => _isPrescription && _buildResultingOrder().course.kind == CourseKind.untilDiscontinued
                        ? 'Enter days or doses, e.g. 7 days'
                        : null,
                    decoration: const InputDecoration(
                      labelText: 'Course *',
                      hintText: 'e.g. 7 days, 10 doses',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              AppTabBar<PrescriptionSupply>(
                tabKey: const Key('rx-supply'),
                selectedValue: _supplySource,
                items: [
                  for (final s in PrescriptionSupply.values)
                    AppTabItem(value: s, label: s.label),
                ],
                onSelected: (selection) => setState(() => _supplySource = selection),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            estimate == null
                ? (fromPharmacy ? 'Quantity: the pharmacy will work it out' : 'Quantity: not worked out')
                : '${fromPharmacy ? 'Dispense' : 'Patient needs'}: ${estimate.label}',
            key: const Key('rx-quantity'),
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }

  /// Medication, IV fluid or blood & colloids. Fixed once an order exists:
  /// changing what kind of therapy it is means a new order.
  Widget _buildPrescribingModeToggle() {
    final locked = widget.originalOrder != null;
    return AppTabBar<PrescribingMode>(
      enabled: !locked,
      selectedValue: _prescribingMode,
      items: [
        for (final m in PrescribingMode.values)
          AppTabItem(value: m, label: m.label, icon: m.icon),
      ],
      onSelected: locked
          ? null
          : (selection) => setState(() {
                _prescribingMode = selection;
                _fluidDraft = null;
                _fluidWarnings = const [];
              }),
    );
  }

  /// A guardrail is stored with the unit it was written in. Changing the
  /// dosing unit on an adjustment used to strip that unit and re-append the
  /// new one, so "500-2000 units/hr" quietly became "500-2000 mL/hr". If the
  /// unit changed and the numbers did not, they have to be re-entered.
  bool _guardrailsMatchDosingUnit() {
    final orig = widget.originalOrder;
    if (orig == null || widget.mode != UnifiedMedicationFormMode.adjust) return true;
    if (_scheduleType != MedicationScheduleType.continuous) return true;
    final dosingUnit = _dosingUnitController.text.trim();
    String? unitOf(String? combined) {
      final n = _numericRatePrefix(combined);
      if (combined == null || n.isEmpty) return null;
      final rest = combined.trim().substring(n.length).trim();
      return rest.isEmpty ? null : rest;
    }
    final origMin = orig.minInfusionRate ?? orig.schedule.minInfusionRate;
    final origMax = orig.maxInfusionRate ?? orig.schedule.maxInfusionRate;
    final origUnit = unitOf(origMin) ?? unitOf(origMax);
    if (origUnit == null || origUnit == dosingUnit) return true;
    final minText = _minRateController.text.trim();
    final maxText = _maxRateController.text.trim();
    final minUnchanged = minText.isNotEmpty && minText == _numericRatePrefix(origMin);
    final maxUnchanged = maxText.isNotEmpty && maxText == _numericRatePrefix(origMax);
    if (!minUnchanged && !maxUnchanged) return true;
    AppToast.warning(
      'Rate limits are in $origUnit',
      'The dosing unit is now $dosingUnit. Re-enter the minimum and maximum in $dosingUnit, or clear them.',
    );
    return false;
  }

  /// This patient's drug chart, by id. A dialog sits above the workspace
  /// shell with no PatientScope over it, so it must not fall back to the
  /// focused chart: that is another patient when the dialog was opened from
  /// a search result or a notification. Null when no session registry is
  /// running, as in a bare widget test.
  /// What the allergy record says about the drug as it stands, as soon as
  /// it is picked or typed; submitting still asks for a reason. Nothing
  /// when the drug is clear, or while the chart's record is still loading.
  Widget _allergyBanner() {
    final name = _medNameController.text.trim();
    final meds = _medications();
    if (name.isEmpty || meds == null) return const SizedBox.shrink();
    final conflicts = meds.allergyConflicts(MedicationOrder(
      id: '',
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      planId: '',
      medicationId: name,
      medicationName: name,
      genericName: _selectedDrug?.genericName,
      drugProductId: _drugProductId,
      dose: '',
      unit: '',
      route: '',
      startAt: DateTime.now(),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    ));
    PatientSessionController? session;
    try {
      session = PatientScope.sessionFor(widget.patientId);
    } catch (_) {
      session = null;
    }
    final unknown = session != null &&
        session.allergiesLoaded.value &&
        session.allergyProfile.effectiveStatus == PatientAllergyStatus.unknown;
    if (conflicts.isEmpty && !unknown) return const SizedBox.shrink();

    final worst = AllergyConflictEngine.worst(conflicts);
    final color = switch (worst) {
      AllergyConflictTier.hardStop => const Color(0xFFDC2626),
      AllergyConflictTier.warning => const Color(0xFFD97706),
      _ => const Color(0xFF64748B),
    };
    final text = conflicts.isEmpty
        ? 'Allergy status not recorded for this patient. Ask before prescribing.'
        : conflicts
            .map((c) => '${c.tier.displayName}: ${c.substance}'
                '${c.reactions.isEmpty ? '' : ' (${c.reactions.map((r) => r.displayName.toLowerCase()).join(', ')})'}'
                '${c.unverified ? ', unverified' : ''}. ${c.explanation}')
            .join('\n');
    return Container(
      key: const Key('prescribe-allergy-banner'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(conflicts.isEmpty ? LucideIcons.circleHelp : LucideIcons.shieldAlert, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 12, color: color))),
          if (session?.selectedPatient.value != null)
            TextButton(
              onPressed: () async {
                await showAllergyRecord(context, session!.selectedPatient.value!, encounterId: widget.encounterId);
                if (mounted) setState(() {});
              },
              child: const Text('Allergy record'),
            ),
        ],
      ),
    );
  }

  MedicationController? _medications() {
    try {
      return PatientScope.medicationsFor(widget.patientId);
    } catch (_) {
      return null;
    }
  }

  Widget _buildFluidPanel() {
    PatientSessionController? session;
    try {
      session = PatientScope.sessionFor(widget.patientId);
    } catch (_) {
      session = null;
    }

    // The latest recorded weight, from anthropometrics or vitals.
    double? weightKg = widget.patientWeightKg;
    DateTime? weightAt;
    if (session != null) {
      final measured = <(double, DateTime)>[
        for (final a in session.selectedPatientAnthropometrics)
          if (a.patientId == widget.patientId && a.weight != null) (a.weight!, a.timestamp),
        for (final v in session.selectedEncounterVitals)
          if (v.encounterId == widget.encounterId && v.weight != null) (v.weight!, v.timestamp),
      ]..sort((a, b) => b.$2.compareTo(a.$2));
      if (measured.isNotEmpty) {
        weightKg = measured.first.$1;
        weightAt = measured.first.$2;
      }
    }
    final patient = session?.selectedPatient.value;
    final records = session == null
        ? const <FluidRecord>[]
        : session.selectedEncounterFluidRecords
            .where((r) => r.encounterId == widget.encounterId)
            .toList();
    final orders = _medications()
            ?.orders
            .where((o) => o.encounterId == widget.encounterId)
            .toList() ??
        const <MedicationOrder>[];

    // What was shaded on the detailed injury map, so a burn order does not
    // make somebody read a number off one screen and retype it into another.
    // Withheld for a child, for the same reason the map withholds it: these
    // are adult proportions.
    final encounter = session?.selectedPatientEncounters
        .firstWhereOrNull((e) => e.id == widget.encounterId);
    final injuries = encounter?.anatomicalInjuries ?? const <AnatomicalInjury>[];
    final ageBand =
        patient != null && patient.id == widget.patientId
            ? MciAgeBand.forAge(patient.age)
            : null;
    final shadedTbsa = BurnTbsa.hasShadedArea(injuries) &&
            ageBand != null &&
            BurnTbsa.appliesTo(ageBand)
        ? BurnTbsa.percentOf(injuries)
        : null;

    return FluidOrderPanel(
      key: ValueKey(_prescribingMode),
      mode: _prescribingMode,
      initial: _fluidDraft,
      products: _offeredFluidProducts(),
      recordedWeightKg: weightKg,
      weightRecordedAt: weightAt,
      isPaediatric: patient != null && patient.id == widget.patientId ? patient.age < 18 : null,
      initialTbsaPercent: shadedTbsa,
      recentRecords: records,
      activeOrders: orders,
      editingOrderId: widget.originalOrder?.id,
      allowMassiveTransfusion: widget.originalOrder == null && widget.mode != UnifiedMedicationFormMode.adjust,
      onChanged: (draft, warnings) => setState(() {
        _fluidDraft = draft;
        _fluidWarnings = warnings;
      }),
    );
  }

  /// The formulary's active fluids, or the built-in list until it loads.
  List<FluidProduct> _offeredFluidProducts() => Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().offeredFluidProducts
      : FluidFormulary.builtIn;

  /// The order the fluid panel's draft prescribes, versioned like any other.
  /// The next massive transfusion pack's number in this encounter.
  int _nextTransfusionPack() {
    final orders = _medications()?.orders.where((o) => o.encounterId == widget.encounterId) ??
        const <MedicationOrder>[];
    return orders.fold<int>(0, (last, o) {
          final pack = o.fluidProfile?.blood?.mtpPack ?? 0;
          return pack > last ? pack : last;
        }) +
        1;
  }

  MedicationOrder _buildFluidOrder(FluidOrderDraft draft, {ActionPriority? priority}) {
    final orig = widget.originalOrder;
    final adjusting = widget.mode == UnifiedMedicationFormMode.adjust ? orig : null;
    return draft.toOrder(
      id: adjusting != null ? '' : (orig?.id ?? ''),
      patientId: widget.patientId,
      encounterId: widget.encounterId,
      planId: widget.planId,
      diagnosisId: widget.diagnosisId,
      startAt: _startAt,
      priority: priority ?? _selectedPriority,
      status: adjusting?.status,
      infusionState: adjusting?.infusionState,
      parentOrderId: adjusting?.id ?? orig?.parentOrderId,
      version: adjusting != null ? adjusting.version + 1 : (orig?.version ?? 1),
    );
  }

  Widget _buildReasonChip(String label, String defaultText) {
    final isSelected = _adjustmentReasonController.text.trim() == defaultText;
    return InkWell(
      onTap: () {
        setState(() {
          _adjustmentReasonController.text = defaultText;
        });
      },
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.action : const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? const Color(0xFF1D4ED8) : const Color(0xFFCBD5E1),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.white : const Color(0xFF334155),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdjust = widget.mode == UnifiedMedicationFormMode.adjust;
    final candidateOrder = _buildResultingOrder();
    final diff = (isAdjust && widget.originalOrder != null)
        ? widget.originalOrder!.computeDiff(candidateOrder)
        : <String, Map<String, String>>{};

    final medCtrl = _medications();
    final lastMar = isAdjust && widget.originalOrder != null && medCtrl != null
        ? medCtrl.administrations
            .where((m) =>
                m.medicationOrderId == widget.originalOrder!.id &&
                m.status.countsAsAdministered &&
                m.administeredTime != null)
            .fold<MedicationAdministrationRecord?>(null, (latest, m) {
              if (latest == null) return m;
              return m.administeredTime!.isAfter(latest.administeredTime!) ? m : latest;
            })
        : null;

    final recommendedTransition = isAdjust && widget.originalOrder != null
        ? MedicationSchedulerService.calculateRecommendedNextDoseTime(
            order: widget.originalOrder!,
            lastAdministeredTime: lastMar?.administeredTime,
          )
        : null;

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: 720,
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.88,
        ),
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            children: [
              // Header
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isAdjust
                          ? Colors.amber.shade50
                          : const Color(0xFFECFDF5),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isAdjust ? LucideIcons.sliders : LucideIcons.pill,
                      color: isAdjust
                          ? Colors.amber.shade800
                          : const Color(0xFF059669),
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          (widget.mode == UnifiedMedicationFormMode.plan &&
                                  widget.originalOrder != null)
                              ? 'Edit Medication in Plan'
                              : widget.mode.title,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          (widget.mode == UnifiedMedicationFormMode.plan &&
                                  widget.originalOrder != null)
                              ? 'Update staged medication order within clinical plan'
                              : widget.mode.subtitle,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.grey.shade600,
                          ),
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
              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),
              _buildPrescribingModeToggle(),
              const SizedBox(height: 12),
              if (_prescribingMode == PrescribingMode.medication) ...[
                _buildOrderKindToggle(),
                const SizedBox(height: 12),
              ],

              Expanded(
                child: SingleChildScrollView(
                  child: _prescribingMode != PrescribingMode.medication
                      ? _buildFluidPanel()
                      : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ADJUST mode Banner: Current vs Adjusted Diff
                      if (isAdjust && widget.originalOrder != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.amber.shade200),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    LucideIcons.history,
                                    size: 16,
                                    color: Colors.amber.shade900,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Active Regimen (v${widget.originalOrder!.version}): ${widget.originalOrder!.formattedRegimen}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.amber.shade900,
                                    ),
                                  ),
                                ],
                              ),
                              if (diff.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  children: diff.entries.map((e) {
                                    return Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 4,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: Colors.amber.shade400,
                                        ),
                                      ),
                                      child: RichText(
                                        text: TextSpan(
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Colors.black87,
                                          ),
                                          children: [
                                            TextSpan(
                                              text: '${e.key}: ',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                            TextSpan(
                                              text: '${e.value['from']} ',
                                              style: const TextStyle(
                                                decoration:
                                                    TextDecoration.lineThrough,
                                                color: Colors.red,
                                              ),
                                            ),
                                            const TextSpan(text: '→ '),
                                            TextSpan(
                                              text: '${e.value['to']}',
                                              style: const TextStyle(
                                                fontWeight: FontWeight.bold,
                                                color: Color(0xFF059669),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        // Fast-Pick Clinical Reason Chips
                        const Text(
                          'Common Clinical Reasons:',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF475569),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _buildReasonChip('🎯 Titration', 'Dose titrated for clinical response'),
                            _buildReasonChip('🫘 Renal Adjustment', 'Dose adjusted for renal function (eGFR/CrCl)'),
                            _buildReasonChip('💊 IV-to-PO Switch', 'Step-down transition from IV to Oral formulation'),
                            _buildReasonChip('⚠️ Intolerance', 'Dose reduced due to patient tolerance / adverse effect'),
                            _buildReasonChip('🧫 Culture / Sensitivity', 'Adjusted based on microbiology sensitivities'),
                            _buildReasonChip('📉 Weaning / Taper', 'Tapering step-down protocol'),
                          ],
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _adjustmentReasonController,
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Adjustment reason is required'
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Adjustment Reason *',
                            hintText:
                                'e.g. Dose increased due to persistent infection...',
                            border: OutlineInputBorder(),
                            isDense: true,
                            prefixIcon: Icon(
                              LucideIcons.messageSquare,
                              size: 18,
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Presets Catalog — adjust mode never allows switching
                      // the drug (that's a new prescription, not an
                      // adjustment); see the locked Medication Name field below.
                      if (!isAdjust) ...[
                        const Text(
                          'Select from Medication Catalog',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SizedBox(
                          // A horizontal list needs a height; the chips'
                          // label is 12pt.
                          height: AppDimensions.forText(context, 36, fontSize: 12),
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _medicationCatalog.length,
                            separatorBuilder: (_, __) => const SizedBox(width: 8),
                            itemBuilder: (ctx, idx) {
                              final item = _medicationCatalog[idx];
                              final isSelected =
                                  _medNameController.text == item['name'];
                              return ChoiceChip(
                                label: Text(
                                  item['name']!,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                selected: isSelected,
                                selectedColor: const Color(0xFFD1FAE5),
                                onSelected: (_) => _applyCatalogItem(item),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Medication Name & Dose
                      Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: _buildMedicationNameField(isAdjust),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: TextFormField(
                              controller: _doseController,
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Dose required'
                                  : null,
                              decoration: const InputDecoration(
                                labelText: 'Dose Amount *',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              value: _units.contains(_unitController.text)
                                  ? _unitController.text
                                  : _units.first,
                              decoration: const InputDecoration(
                                labelText: 'Dose Unit *',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: _units
                                  .map(
                                    (u) => DropdownMenuItem(
                                      value: u,
                                      child: Text(u),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _unitController.text = val);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      if (!isAdjust) _allergyBanner(),
                      const SizedBox(height: 16),

                      // Route & Schedule Type
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              isExpanded: true,
                              value: _selectedRoute,
                              decoration: const InputDecoration(
                                labelText: 'Route *',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: _routes
                                  .map(
                                    (r) => DropdownMenuItem(
                                      value: r,
                                      child: Text(r),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _selectedRoute = val);
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child:
                                DropdownButtonFormField<MedicationScheduleType>(
                                  isExpanded: true,
                                  value: _scheduleType,
                                  decoration: const InputDecoration(
                                    labelText: 'Schedule Type *',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                  items: MedicationScheduleType.values
                                      .where((t) => !_isPrescription || t != MedicationScheduleType.continuous)
                                      .map((t) {
                                    return DropdownMenuItem(
                                      value: t,
                                      child: Text(t.displayName),
                                    );
                                  }).toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() {
                                        _scheduleType = val;
                                        if (val ==
                                            MedicationScheduleType.stat) {
                                          _selectedFrequency = 'STAT';
                                        } else if (val ==
                                            MedicationScheduleType.continuous) {
                                          _selectedFrequency = 'Continuous';
                                        } else if (val ==
                                            MedicationScheduleType.prn) {
                                          _selectedFrequency = 'PRN';
                                        } else if (val ==
                                            MedicationScheduleType.scheduled) {
                                          if (!_frequencies
                                              .contains(_selectedFrequency)) {
                                            _selectedFrequency =
                                                _frequencies.first;
                                          }
                                        }
                                      });
                                    }
                                  },
                                ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Frequency & Duration (Scheduled Medications Only)
                      if (_scheduleType == MedicationScheduleType.scheduled) ...[
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                isExpanded: true,
                                value: _frequencies.contains(_selectedFrequency)
                                    ? _selectedFrequency
                                    : _frequencies.first,
                                decoration: const InputDecoration(
                                  labelText: 'Frequency *',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: _frequencyOptions
                                    .map(
                                      (f) => DropdownMenuItem<String>(
                                        value: f['code']!,
                                        child: Text(
                                          f['label']!,
                                          style: const TextStyle(fontSize: 13),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) {
                                    setState(() => _selectedFrequency = val);
                                  }
                                },
                              ),
                            ),
                            // A prescription's course is in its own card.
                            if (!_isPrescription) ...[
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _durationController,
                                  decoration: const InputDecoration(
                                    labelText: 'Duration / Course',
                                    hintText: 'e.g. 7 days, 10 doses',
                                    border: OutlineInputBorder(),
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Custom Schedule Configurator Card
                        if (_selectedFrequency == 'CUSTOM') ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF0FDF4),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: const Color(0xFF86EFAC)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  alignment: WrapAlignment.spaceBetween,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(LucideIcons.calendarDays, size: 16, color: Color(0xFF16A34A)),
                                        SizedBox(width: 8),
                                        Text(
                                          'Custom Schedule Parameters',
                                          style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13,
                                            color: Color(0xFF166534),
                                          ),
                                        ),
                                      ],
                                    ),
                                    AppTabBar<String>(
                                      selectedValue: _customScheduleMode,
                                      height: 36,
                                      items: const [
                                        AppTabItem(
                                          value: 'weekdays',
                                          label: 'Days of Week',
                                          icon: LucideIcons.calendar,
                                        ),
                                        AppTabItem(
                                          value: 'interval',
                                          label: 'Custom Interval',
                                          icon: LucideIcons.timer,
                                        ),
                                      ],
                                      onSelected: (set) {
                                        setState(() => _customScheduleMode = set);
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                if (_customScheduleMode == 'weekdays') ...[
                                  const Text(
                                    'Select Days of the Week for Dose Administration:',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF374151), fontWeight: FontWeight.w500),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      for (int i = 1; i <= 7; i++)
                                        FilterChip(
                                          label: Text(['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i - 1]),
                                          selected: _customWeekdays.contains(i),
                                          selectedColor: const Color(0xFF059669),
                                          checkmarkColor: Colors.white,
                                          labelStyle: TextStyle(
                                            fontSize: 12,
                                            fontWeight: _customWeekdays.contains(i) ? FontWeight.bold : FontWeight.normal,
                                            color: _customWeekdays.contains(i) ? Colors.white : Colors.black87,
                                          ),
                                          onSelected: (selected) {
                                            setState(() {
                                              if (selected) {
                                                _customWeekdays.add(i);
                                              } else {
                                                if (_customWeekdays.length > 1) {
                                                  _customWeekdays.remove(i);
                                                }
                                              }
                                            });
                                          },
                                        ),
                                    ],
                                  ),
                                ] else ...[
                                  Row(
                                    children: [
                                      Expanded(
                                        flex: 2,
                                        child: TextFormField(
                                          controller: _customIntervalController,
                                          keyboardType: TextInputType.number,
                                          decoration: const InputDecoration(
                                            labelText: 'Every *',
                                            hintText: '36',
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                            fillColor: Colors.white,
                                            filled: true,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        flex: 2,
                                        child: DropdownButtonFormField<String>(
                                          isExpanded: true,
                                          value: _customIntervalUnit,
                                          decoration: const InputDecoration(
                                            labelText: 'Unit *',
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                            fillColor: Colors.white,
                                            filled: true,
                                          ),
                                          items: const [
                                            DropdownMenuItem(value: 'Hours', child: Text('Hours')),
                                            DropdownMenuItem(value: 'Days', child: Text('Days')),
                                          ],
                                          onChanged: (val) {
                                            if (val != null) setState(() => _customIntervalUnit = val);
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                        ],

                        // First Dose Date & Time Anchor Picker
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  const Icon(LucideIcons.clock, size: 18, color: Color(0xFF0F172A)),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          isAdjust
                                              ? 'Regimen Transition / First Dose Time *'
                                              : 'First Dose Date & Time (Anchor for Future Doses) *',
                                          style: const TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          DateFormat('EEE, dd MMM yyyy • HH:mm').format(_startAt),
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: _selectFirstDoseTime,
                                    icon: const Icon(LucideIcons.calendar, size: 14),
                                    label: const Text('Set First Dose Time', style: TextStyle(fontSize: 12)),
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: AppTheme.action,
                                      side: const BorderSide(color: Color(0xFF93C5FD)),
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    ),
                                  ),
                                ],
                              ),
                              if (recommendedTransition != null) ...[
                                const SizedBox(height: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFFBFDBFE)),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(LucideIcons.zap, size: 14, color: AppTheme.action),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: Text(
                                          'Suggested: ${recommendedTransition.explanation}',
                                          style: const TextStyle(fontSize: 11, color: Color(0xFF1E40AF), fontWeight: FontWeight.w500),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      InkWell(
                                        onTap: () {
                                          setState(() {
                                            _startAt = recommendedTransition.recommendedTime;
                                          });
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                          decoration: BoxDecoration(
                                            color: AppTheme.action,
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            'Use Slot',
                                            style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Colors.white),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],


                      if (_isPrescription) ...[
                        _buildPrescriptionCard(candidateOrder),
                        const SizedBox(height: 16),
                      ],

                      // PRN Specific Configuration
                      if (_scheduleType == MedicationScheduleType.prn) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade50,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: Colors.amber.shade200),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                'PRN (As Needed) Controls',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _minIntervalController,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Min Interval (Minutes)',
                                        hintText: '240',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _maxDoseAmountController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: InputDecoration(
                                        labelText: 'Max Cumulative Amount (${_unitController.text.isNotEmpty ? _unitController.text : 'unit'} / 24h)',
                                        hintText: 'e.g. 4',
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _maxDosesCountController,
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(
                                        labelText: 'Max Doses / 24h (optional)',
                                        hintText: 'e.g. 4',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _maxDoseAmountController.text.trim().isEmpty && _maxDosesCountController.text.trim().isEmpty
                                    ? 'No 24h ceiling entered — a default safety limit of 4 doses/24h will be enforced.'
                                    : 'Amount and dose-count ceilings (whichever are entered) are both enforced independently, against actual administration records — never inferred from free text.',
                                style: TextStyle(fontSize: 10, color: Colors.amber.shade900),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Continuous Infusion Controls
                      if (_scheduleType ==
                          MedicationScheduleType.continuous) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFF93C5FD)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Row(
                                children: [
                                  Icon(LucideIcons.activity, size: 16, color: AppTheme.action),
                                  SizedBox(width: 8),
                                  Text(
                                    'Continuous Infusion & Titration Parameters',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: Color(0xFF1E40AF),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // Row 1: Rate + Clinical Dosing Unit
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: TextFormField(
                                      controller: _rateController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Initial Infusion Rate *',
                                        hintText: 'e.g. 10 or 0.05',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        fillColor: Colors.white,
                                        filled: true,
                                      ),
                                      validator: (v) => (_scheduleType == MedicationScheduleType.continuous && (v == null || v.trim().isEmpty))
                                          ? 'Rate required'
                                          : null,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    flex: 3,
                                    child: DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      value: _dosingUnits.contains(_dosingUnitController.text)
                                          ? _dosingUnitController.text
                                          : _dosingUnits.first,
                                      decoration: const InputDecoration(
                                        labelText: 'Dosing Unit *',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        fillColor: Colors.white,
                                        filled: true,
                                      ),
                                      items: _dosingUnits.map((u) {
                                        return DropdownMenuItem(value: u, child: Text(u, overflow: TextOverflow.ellipsis));
                                      }).toList(),
                                      onChanged: (val) {
                                        if (val != null) {
                                          setState(() => _dosingUnitController.text = val);
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // Row 2: Fluid Carrier / Diluent + Concentration
                              Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      value: _carrierFluids.contains(_carrierFluidController.text)
                                          ? _carrierFluidController.text
                                          : _carrierFluids.first,
                                      decoration: const InputDecoration(
                                        labelText: 'Carrier Fluid / Diluent',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        fillColor: Colors.white,
                                        filled: true,
                                      ),
                                      items: _carrierFluids.map((cf) {
                                        return DropdownMenuItem(value: cf, child: Text(cf, overflow: TextOverflow.ellipsis));
                                      }).toList(),
                                      onChanged: (val) {
                                        if (val != null) {
                                          setState(() => _carrierFluidController.text = val);
                                        }
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    flex: 3,
                                    child: TextFormField(
                                      controller: _concentrationController,
                                      decoration: const InputDecoration(
                                        labelText: 'Concentration / Formulation',
                                        hintText: 'e.g. 4 mg / 50 mL D5W',
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        fillColor: Colors.white,
                                        filled: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),

                              // Row 3: Titration Target Goal
                              TextFormField(
                                controller: _titrationTargetController,
                                decoration: const InputDecoration(
                                  labelText: 'Titration Target / Clinical Goal',
                                  hintText: 'e.g. Maintain MAP > 65 mmHg, Blood Glucose 140–180 mg/dL',
                                  prefixIcon: Icon(LucideIcons.target, size: 16, color: AppTheme.action),
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                  fillColor: Colors.white,
                                  filled: true,
                                ),
                              ),
                              const SizedBox(height: 12),

                              // Row 4: Safety Limits (Min & Max Rate)
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _minRateController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Min Rate Guardrail',
                                        hintText: 'e.g. 2',
                                        prefixIcon: Icon(LucideIcons.shieldAlert, size: 16, color: Color(0xFFD97706)),
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        fillColor: Colors.white,
                                        filled: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _maxRateController,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      decoration: const InputDecoration(
                                        labelText: 'Max Rate Guardrail',
                                        hintText: 'e.g. 30',
                                        prefixIcon: Icon(LucideIcons.shieldAlert, size: 16, color: Color(0xFFDC2626)),
                                        border: OutlineInputBorder(),
                                        isDense: true,
                                        fillColor: Colors.white,
                                        filled: true,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                      ],

                      // Indication & Instructions
                      TextFormField(
                        controller: _indicationController,
                        decoration: const InputDecoration(
                          labelText: 'Clinical Indication',
                          hintText: 'e.g. Sepsis, Severe Pain',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _instructionsController,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: 'Special Nursing Instructions',
                          hintText:
                              'e.g. Take with food, monitor PTT before administration...',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Real-time Regimen Preview Card
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF3F4F6),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              LucideIcons.eye,
                              color: Color(0xFF059669),
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Order Preview: ${candidateOrder.formattedRegimen}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF1F2937),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),
              const Divider(),
              const SizedBox(height: 8),

              // Action Buttons
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isAdjust
                          ? Colors.amber.shade800
                          : const Color(0xFF059669),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                    ),
                    icon: Icon(
                      isAdjust
                          ? LucideIcons.checkCheck
                          : (widget.mode == UnifiedMedicationFormMode.plan &&
                                  widget.originalOrder != null
                              ? LucideIcons.check
                              : LucideIcons.plusCircle),
                      size: 18,
                    ),
                    label: Text(
                      isAdjust
                          ? 'Confirm Regimen Adjustment'
                          : (widget.mode == UnifiedMedicationFormMode.plan
                              ? (widget.originalOrder != null
                                  ? 'Update Staged Medication'
                                  : 'Stage Medication Order')
                              : (_isPrescription && _prescribingMode == PrescribingMode.medication
                                  ? 'Save Prescription'
                                  : 'Activate Medication Order')),
                    ),
                    onPressed: _handleFormSubmission,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
