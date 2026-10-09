import 'package:flutter/material.dart';
import '../../../../data/models/drug.dart';
import '../../../../data/models/drug_daily_total.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/services/allergy_conflict_engine.dart';
import 'allergy_override_dialog.dart';
import 'drug_allergy_banner.dart';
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
import 'formulary_options_list.dart';
import '../controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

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

  /// The drugs those products are forms of; PatientController's when null.
  final List<Drug>? drugs;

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
    this.drugs,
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

  // Null until chosen: a new order starts with no route or frequency.
  String? _selectedRoute;
  String? _selectedFrequency;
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

  /// [freq] as one of the form's codes; null - to be chosen - when it is
  /// none of them, rather than a guess at once daily.
  static String? _normalizeFrequency(String? freq) {
    if (freq == null || freq.trim().isEmpty) return null;
    if (freq == 'Q24H' || freq == 'DAILY' || freq == 'ONCE') return 'QD';
    if (freq.contains('CUSTOM') || freq.contains('Weekly') || freq.contains('Every')) {
      return _frequencies.contains(freq) ? freq : 'CUSTOM';
    }
    return _frequencies.contains(freq) ? freq : null;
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

  /// When a dose is held - "hold if systolic BP < 90" - read against the
  /// latest vitals when it is due (HoldParameter).
  late List<HoldParameter> _holdParameters = [
    ...?widget.originalOrder?.schedule.holdParameters,
  ];
  String? _newHoldVital;
  String? _newHoldProblem;
  String _newHoldOp = '<';
  final _newHoldValue = TextEditingController();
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
      'generic': 'Noradrenaline',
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
      'generic': 'Heparin',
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
      'generic': 'Insulin, soluble',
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
      'generic': 'Propofol',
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
    _dosingUnitController = TextEditingController();
    _carrierFluidController = TextEditingController();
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

      _medNameController = TextEditingController(text: orig.medicationName);
      _doseController = TextEditingController(text: orig.dose);
      _unitController = TextEditingController(text: orig.unit);
      _durationController = TextEditingController(text: orig.duration ?? '');
      _indicationController = TextEditingController(
        text: orig.indication ?? '',
      );
      _instructionsController = TextEditingController(
        text: orig.instructions ?? '',
      );
      // Why it changed is the prescriber's to say: a reason written in for
      // them passed the "required" check with nothing said.
      _adjustmentReasonController = TextEditingController();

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
      // As the order has them; nothing it lacks is filled in for it.
      _dosingUnitController.text = orig.dosingUnit ?? orig.schedule.dosingUnit ?? '';
      _carrierFluidController.text = orig.carrierFluid ?? orig.schedule.carrierFluid ?? '';
      _concentrationController = TextEditingController(
        text: orig.concentration ?? orig.schedule.concentration ?? '',
      );
      _titrationTargetController.text = orig.titrationTarget ?? orig.schedule.titrationTarget ?? '';
      _minRateController.text = _numericRatePrefix(orig.minInfusionRate ?? orig.schedule.minInfusionRate);
      _maxRateController.text = _numericRatePrefix(orig.maxInfusionRate ?? orig.schedule.maxInfusionRate);
      _adjustmentsController = TextEditingController(
        text: orig.adjustments ?? '',
      );
      _monitoringController = TextEditingController(
        text: orig.monitoringRequirements ?? '',
      );

      if (orig.schedule.daysOfWeek != null && orig.schedule.daysOfWeek!.isNotEmpty) {
        _customWeekdays = orig.schedule.daysOfWeek!.toSet();
        _customScheduleMode = 'weekdays';
      } else if (orig.schedule.intervalHours != null) {
        _customIntervalController.text = orig.schedule.intervalHours.toString();
        _customScheduleMode = 'interval';
      }

      _selectedRoute = _routes.contains(orig.route) ? orig.route : null;
      _selectedFrequency = orig.scheduleType == MedicationScheduleType.prn
          ? 'PRN'
          : (orig.scheduleType == MedicationScheduleType.continuous
              ? 'Continuous'
              : (orig.scheduleType == MedicationScheduleType.stat
                  ? 'STAT'
                  : (_normalizeFrequency(orig.frequency) ??
                      // A custom interval or set of days the list has no
                      // code for ("Q36H") is the custom schedule above.
                      ((orig.schedule.daysOfWeek?.isNotEmpty ?? false) ||
                              orig.schedule.intervalHours != null
                          ? 'CUSTOM'
                          : null))));
      _selectedPriority = orig.priority;
      _scheduleType = orig.scheduleType;
      // A change takes effect from now (or a time chosen below), not from the
      // order's first start: a dose changed on day 3 got three days of past
      // "missed" doses, inviting a catch-up of what was already given.
      _startAt = widget.mode == UnifiedMedicationFormMode.adjust ? DateTime.now() : orig.startAt;
    } else {
      // A new order starts empty: no drug, dose, unit, route, frequency,
      // course, concentration or rate is chosen for the prescriber, and no
      // catalogue entry is picked.
      _medNameController = TextEditingController();
      _doseController = TextEditingController();
      _unitController = TextEditingController();
      _durationController = TextEditingController();
      _indicationController = TextEditingController();
      _instructionsController = TextEditingController();
      _adjustmentReasonController = TextEditingController();

      _minIntervalController = TextEditingController(text: '240');
      _maxDoseAmountController = TextEditingController();
      _maxDosesCountController = TextEditingController();
      _rateController = TextEditingController();
      _concentrationController = TextEditingController();
      _adjustmentsController = TextEditingController();
      _monitoringController = TextEditingController();

      _selectedRoute = null;
      _selectedFrequency = null;
      _selectedPriority = ActionPriority.routine;
      // The ER gives a first dose now.
      _scheduleType = widget.isErEncounter
          ? MedicationScheduleType.stat
          : MedicationScheduleType.scheduled;
      _startAt = DateTime.now();
    }
  }

  @override
  void dispose() {
    _newHoldValue.dispose();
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

  /// The conditions under which a dose is held, and one more to add.
  Widget _buildHoldParameters() {
    final colors = context.colors;
    return Column(
      key: const Key('med-hold-parameters'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Hold parameters', style: context.text.label),
        const SizedBox(height: AppSpacing.xs),
        if (_holdParameters.isNotEmpty)
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final h in _holdParameters)
                InputChip(
                  label: Text(h.label),
                  onDeleted: () => setState(() => _holdParameters.remove(h)),
                ),
            ],
          ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<String>(
                key: const Key('med-hold-vital'),
                isExpanded: true,
                initialValue: _newHoldVital,
                decoration: const InputDecoration(labelText: 'Hold if', isDense: true),
                items: [
                  for (final e in HoldParameter.vitals.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value.$1)),
                ],
                onChanged: (v) => setState(() => _newHoldVital = v),
              ),
            ),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: '<', label: Text('below')),
                ButtonSegment(value: '>', label: Text('above')),
              ],
              selected: {_newHoldOp},
              onSelectionChanged: (v) => setState(() => _newHoldOp = v.first),
            ),
            SizedBox(
              width: 120,
              child: TextField(
                key: const Key('med-hold-value'),
                controller: _newHoldValue,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Value',
                  suffixText: _newHoldVital == null ? null : HoldParameter.vitals[_newHoldVital]!.$2,
                  isDense: true,
                ),
              ),
            ),
            OutlinedButton.icon(
              key: const Key('med-hold-add'),
              icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
              label: const Text('Add'),
              onPressed: () {
                final value = num.tryParse(_newHoldValue.text.trim());
                if (_newHoldVital == null || value == null) return;
                final problem = HoldParameter.problemWith(_newHoldVital!, value);
                setState(() {
                  _newHoldProblem = problem;
                  if (problem != null) return;
                  _holdParameters.add(HoldParameter(vital: _newHoldVital!, op: _newHoldOp, value: value));
                  _newHoldVital = null;
                  _newHoldValue.clear();
                });
              },
            ),
          ],
        ),
        if (_newHoldProblem != null)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text(
              _newHoldProblem!,
              key: const Key('med-hold-problem'),
              style: context.text.helper.copyWith(color: colors.danger),
            ),
          ),
        if (_holdParameters.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xxs),
            child: Text('None. The dose is given as scheduled.', style: context.text.helper.copyWith(color: colors.textMuted)),
          ),
      ],
    );
  }

  void _applyCatalogItem(Map<String, String> item) {
    setState(() {
      _medNameController.text = item['name']!;
      // The formulary's product of the preset's drug given by its route,
      // when there is exactly one: its high-alert flag (and so the witness),
      // daily ceiling and pharmacy link come with it. "Heparin Infusion" is
      // the drug Heparin, and Morphine IV is the injection, not the tablet.
      // A preset no product matches is prescribed by name.
      final generic = (item['generic'] ?? item['name']!).trim().toLowerCase();
      final route = item['route'];
      final matches = _allDrugProducts()
          .where((p) =>
              p.genericName.trim().toLowerCase() == generic &&
              (route == null || p.routes.contains(route)))
          .toList();
      _selectedDrug = matches.length == 1 ? matches.single : null;
      _drugProductId = _selectedDrug?.id;
      // What the pick put in the name field, so typing over it unlinks.
      _linkedName = _selectedDrug == null ? null : item['name']!.trim();
      _doseController.text = item['dose']!;
      _unitController.text = item['unit']!;
      _selectedRoute = item['route']!;
      // Always overwrite every continuous-infusion field to the new item's
      // value OR clear it — never leave the previous drug's guardrails
      // attached to a different drug (e.g. Heparin's 500-2000 units/hr
      // limits must not survive a switch to Maintenance Saline).
      _carrierFluidController.text = item['carrier'] ?? '';
      _rateController.text = item['rate'] ?? '';
      _dosingUnitController.text = item['dosingUnit'] ?? '';
      _titrationTargetController.text = item['target'] ?? '';
      _minRateController.text = item['minRate'] ?? '';
      _maxRateController.text = item['maxRate'] ?? '';

      // An infusion is an infusion and a PRN a PRN, in the ER too: the ER's
      // STAT used to win, and "Noradrenaline Infusion" became 4 mg IV STAT -
      // the whole bag at once - with no rate asked for.
      if (item['freq'] == 'Continuous') {
        _scheduleType = MedicationScheduleType.continuous;
        _selectedFrequency = 'Continuous';
      } else if (item['freq']!.contains('PRN')) {
        _scheduleType = MedicationScheduleType.prn;
        _selectedFrequency = 'PRN';
      } else if (widget.isErEncounter || item['freq'] == 'STAT') {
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
    final route = _selectedRoute ?? '';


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
    } else if (_selectedFrequency case final frequency?) {
      schedule = MedicationSchedule.fromPreset(frequency);
    } else {
      // No frequency chosen yet: the preview says so, and the form will not
      // submit until one is.
      schedule = const MedicationSchedule(kind: ScheduleKind.fixedTimes);
    }

    final dur = (_scheduleType == MedicationScheduleType.prn ||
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
      // Medicines given here. Prescriptions to take home have their own
      // form (PrescriptionFormDialog); an order passed in keeps its kind.
      orderKind: orig?.orderKind ?? MedicationOrderKind.administered,
      supplySource: orig?.supplySource,
      dose: dose,
      unit: unit,
      route: route,
      // Hold parameters are for doses; an infusion is titrated instead.
      schedule: _scheduleType == MedicationScheduleType.continuous
          ? schedule
          : schedule.copyWith(holdParameters: _holdParameters),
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

  /// The drugs the products are forms of: their 24-hour ceilings across
  /// every form.
  List<Drug> _allDrugs() =>
      widget.drugs ??
      (Get.isRegistered<PatientController>() ? Get.find<PatientController>().drugs.toList() : const <Drug>[]);

  static String _fmtNum(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  /// Prescribes [p]: its generic name as the name, its dose unit, default route,
  /// a dose parsed from strength when unambiguous, and its drug's daily
  /// ceiling (in its dose unit) as the PRN limit. Infusion-concentration strengths also set the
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
      if (_units.contains(p.doseUnit)) _unitController.text = p.doseUnit;
      final route = p.defaultRoute;
      if (route != null) {
        if (!_routes.contains(route)) _routes.add(route);
        _selectedRoute = route;
      }
      final ceiling = DrugFormulary.maxDailyFor(p, DrugFormulary.drugOf(p, _allDrugs()));
      _maxDoseAmountController.text = ceiling == null ? '' : _fmtNum(ceiling);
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
      helperColor = context.colors.warningStrong;
    } else if (_drugProductId != null) {
      helper = fromFormulary;
    } else if (products.isNotEmpty && _medNameController.text.trim().isNotEmpty) {
      helper = 'Not in the formulary: the pharmacy will see the name as typed';
    }
    // The picked drug's other forms, to switch between without searching.
    final forms = drug == null || isAdjust
        ? const <DrugProduct>[]
        : (products.where((p) => p.isActive && p.drugKey == drug.drugKey).toList()..sort(DrugProduct.compare));
    final field = RawAutocomplete<DrugProduct>(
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
      optionsViewBuilder: (context, onSelected, options) =>
          FormularyOptionsList(options: options, onSelected: onSelected),
    );
    if (forms.length < 2) return field;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        field,
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xsPlus,
          children: [
            for (final p in forms)
              ChoiceChip(
                key: ValueKey('drug-form-${p.id}'),
                label: Text(p.formulation.isEmpty ? p.label : '${p.formulation} · ${p.routes.join(', ')}'),
                selected: p.id == drug!.id,
                onSelected: (_) => _applyDrugProduct(p),
              ),
          ],
        ),
      ],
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

  /// What a medicine order still lacks, by name: the drug, dose, unit,
  /// route and frequency are chosen by the prescriber, never filled in.
  List<String> _missingFields() {
    if (_prescribingMode != PrescribingMode.medication) return const [];
    return [
      if (_medNameController.text.trim().isEmpty) 'drug',
      if (_doseController.text.trim().isEmpty) 'dose',
      if (!_units.contains(_unitController.text)) 'dose unit',
      if (_selectedRoute == null) 'route',
      if (_scheduleType == MedicationScheduleType.scheduled && _selectedFrequency == null) 'frequency',
      if (_scheduleType == MedicationScheduleType.continuous && _rateController.text.trim().isEmpty)
        'infusion rate',
      if (_scheduleType == MedicationScheduleType.continuous &&
          !_dosingUnits.contains(_dosingUnitController.text))
        'dosing unit',
    ];
  }

  Future<void> _handleFormSubmission() async {
    final valid = _formKey.currentState!.validate();
    final missing = _missingFields();
    if (!valid || missing.isNotEmpty) {
      // Each field says so under itself too; this names them all, as some
      // may be scrolled out of view.
      if (missing.isNotEmpty) {
        AppToast.warning(
          'Incomplete order',
          'Choose the ${_joinNames(missing)} before the order can be '
              '${widget.mode == UnifiedMedicationFormMode.plan ? 'staged' : 'saved'}.',
        );
      }
      return;
    }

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

  static String _joinNames(List<String> names) => names.length == 1
      ? names.single
      : '${names.sublist(0, names.length - 1).join(', ')} and ${names.last}';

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

  Widget _allergyBanner() => DrugAllergyBanner(
        patientId: widget.patientId,
        encounterId: widget.encounterId,
        medicationName: _medNameController.text,
        genericName: _selectedDrug?.genericName,
        drugProductId: _drugProductId,
      );

  /// The drug's 24-hour total across this patient's live orders of it,
  /// this one included (in place of the order it changes): shown once a
  /// second order of the drug is live, and as a warning once the total
  /// passes the drug's ceiling across all its forms. Advice; it blocks
  /// nothing.
  Widget _dailyTotalBanner() {
    if (_prescribingMode != PrescribingMode.medication) return const SizedBox.shrink();
    final drugs = _allDrugs();
    if (drugs.isEmpty) return const SizedBox.shrink();
    final selected = _selectedDrug;
    final typed = _medNameController.text.trim().toLowerCase();
    final drug = selected != null
        ? DrugFormulary.drugOf(selected, drugs)
        : drugs.firstWhereOrNull((d) => d.key == typed);
    if (drug == null) return const SizedBox.shrink();
    MedicationOrder? draft;
    try {
      draft = _buildResultingOrder();
    } catch (_) {
      draft = null;
    }
    if (draft == null || draft.isPrescription) return const SizedBox.shrink();
    final total = DrugDailyTotal.of(
      drug,
      _medications()?.orders ?? const <MedicationOrder>[],
      products: _allDrugProducts(),
      draft: draft,
      replacing: widget.originalOrder?.id,
    );
    if (total == null || (total.orderCount < 2 && !total.isOver)) return const SizedBox.shrink();

    final colors = context.colors;
    final hue = total.isOver ? colors.dangerStrong : colors.infoStrong;
    String line(MedicationOrder o, double? amount) {
      final what = identical(o, draft)
          ? 'This order'
          : [o.medicationName, if (o.formulation != null) o.formulation!].join(' ');
      final regimen = ['${o.dose} ${o.unit}'.trim(), o.route, o.frequency].where((s) => s.trim().isNotEmpty).join(' ');
      return amount == null
          ? '$what: $regimen, not counted'
          : '$what: $regimen = ${DrugDailyTotal.format(amount, total.unit)}';
    }

    return Padding(
      key: const Key('daily-total-banner'),
      padding: const EdgeInsets.only(top: AppSpacing.md),
      child: AppCard(
        color: AppColors.tint(hue),
        borderColor: AppColors.tintBorder(hue),
        padding: AppInsets.cardDense,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(total.isOver ? LucideIcons.triangleAlert : LucideIcons.sigma, size: AppDimensions.iconSm, color: hue),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    total.isOver
                        ? '${drug.name}: ${DrugDailyTotal.format(total.total, total.unit)} in 24 h, over the '
                            '${DrugDailyTotal.format(total.ceiling, total.unit)} maximum across all its forms'
                        : '${drug.name}: ${DrugDailyTotal.format(total.total, total.unit)} in 24 h of a '
                            '${DrugDailyTotal.format(total.ceiling, total.unit)} maximum across all its forms',
                    style: context.text.cardTitle.copyWith(color: hue),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  for (final (o, amount) in total.counted) Text(line(o, amount), style: context.text.bodySmall),
                  for (final o in total.uncounted) Text(line(o, null), style: context.text.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// This patient's drug chart, by id. A dialog sits above the workspace
  /// shell with no PatientScope over it, so it must not fall back to the
  /// focused chart: that is another patient when the dialog was opened from
  /// a search result or a notification. Null when no session registry is
  /// running, as in a bare widget test.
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
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      showCheckmark: false,
      onSelected: (_) {
        setState(() {
          _adjustmentReasonController.text = defaultText;
        });
      },
    );
  }

  /// A box of related fields in [hue]: the regimen being adjusted, the PRN
  /// limits, an infusion's parameters.
  Widget _tintedPanel(Color hue, Widget child) => DecoratedBox(
        decoration: BoxDecoration(
          color: AppColors.tint(hue),
          borderRadius: AppRadius.insetAll,
          border: Border.all(color: AppColors.tintBorder(hue)),
        ),
        child: Padding(padding: AppInsets.cardDense, child: child),
      );

  /// A dropdown's choices: in full in the menu, where a long one wraps,
  /// and on one line in the closed field, whose height is one line.
  List<Widget> Function(BuildContext) _oneLineSelected(List<String> labels) =>
      (_) => [
            for (final l in labels)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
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

    // Adjusting an order is a warning's amber; writing one, a success green.
    final hue = isAdjust ? colors.warningStrong : colors.successStrong;
    final editingInPlan =
        widget.mode == UnifiedMedicationFormMode.plan && widget.originalOrder != null;

    return AppDialog(
      title: editingInPlan ? 'Edit Medication in Plan' : widget.mode.title,
      subtitle: editingInPlan
          ? 'Update staged medication order within clinical plan'
          : widget.mode.subtitle,
      icon: isAdjust ? LucideIcons.sliders : LucideIcons.pill,
      color: hue,
      maxWidth: AppDimensions.dialogXLarge,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          style: AppButtonStyles.filledIn(hue),
          icon: Icon(
            isAdjust
                ? LucideIcons.checkCheck
                : (editingInPlan ? LucideIcons.check : LucideIcons.plusCircle),
            size: AppDimensions.iconMd,
          ),
          label: Text(
            isAdjust
                ? 'Confirm Regimen Adjustment'
                : (widget.mode == UnifiedMedicationFormMode.plan
                    ? (widget.originalOrder != null
                        ? 'Update Staged Medication'
                        : 'Stage Medication Order')
                    : 'Activate Medication Order'),
          ),
          onPressed: _handleFormSubmission,
        ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildPrescribingModeToggle(),
            const SizedBox(height: AppSpacing.md),
            if (_prescribingMode != PrescribingMode.medication)
              _buildFluidPanel()
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ADJUST mode Banner: Current vs Adjusted Diff
                  if (isAdjust && widget.originalOrder != null) ...[
                    _tintedPanel(
                      colors.warning,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                LucideIcons.history,
                                size: AppDimensions.iconSm,
                                color: colors.warningStrong,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              // The regimen in full: it wraps.
                              Expanded(
                                child: Text(
                                  'Active Regimen (v${widget.originalOrder!.version}): ${widget.originalOrder!.formattedRegimen}',
                                  style: context.text.label.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: colors.warningStrong,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (diff.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Wrap(
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.xs,
                              children: diff.entries.map((e) {
                                return DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: colors.card,
                                    borderRadius: AppRadius.badgeAll,
                                    border: Border.all(
                                      color: AppColors.tintBorder(colors.warning),
                                    ),
                                  ),
                                  child: Padding(
                                    padding: AppInsets.badge,
                                    child: Text.rich(
                                      TextSpan(
                                        children: [
                                          TextSpan(
                                            text: '${e.key}: ',
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          TextSpan(
                                            text: '${e.value['from']} ',
                                            style: TextStyle(
                                              decoration: TextDecoration.lineThrough,
                                              color: colors.danger,
                                            ),
                                          ),
                                          const TextSpan(text: '→ '),
                                          TextSpan(
                                            text: '${e.value['to']}',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: colors.successStrong,
                                            ),
                                          ),
                                        ],
                                      ),
                                      style: context.text.caption.copyWith(
                                        color: colors.textPrimary,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    // Fast-Pick Clinical Reason Chips
                    Text('Common Clinical Reasons:', style: context.text.label),
                    const SizedBox(height: AppSpacing.xsPlus),
                    Wrap(
                      spacing: AppSpacing.xsPlus,
                      runSpacing: AppSpacing.xsPlus,
                      children: [
                        _buildReasonChip('🎯 Titration', 'Dose titrated for clinical response'),
                        _buildReasonChip('🫘 Renal Adjustment', 'Dose adjusted for renal function (eGFR/CrCl)'),
                        _buildReasonChip('💊 IV-to-PO Switch', 'Step-down transition from IV to Oral formulation'),
                        _buildReasonChip('⚠️ Intolerance', 'Dose reduced due to patient tolerance / adverse effect'),
                        _buildReasonChip('🧫 Culture / Sensitivity', 'Adjusted based on microbiology sensitivities'),
                        _buildReasonChip('📉 Weaning / Taper', 'Tapering step-down protocol'),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.smPlus),
                    TextFormField(
                      controller: _adjustmentReasonController,
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Adjustment reason is required'
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'Adjustment Reason *',
                        hintText:
                            'e.g. Dose increased due to persistent infection...',
                        isDense: true,
                        prefixIcon: Icon(
                          LucideIcons.messageSquare,
                          size: AppDimensions.iconMd,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],

                  // Presets Catalog — adjust mode never allows switching
                  // the drug (that's a new prescription, not an
                  // adjustment); see the locked Medication Name field below.
                  if (!isAdjust) ...[
                    Text('Select from Medication Catalog', style: context.text.cardTitle),
                    const SizedBox(height: AppSpacing.sm),
                    SizedBox(
                      // A horizontal list needs a height; the chips' label
                      // is body text, forText's default.
                      height: AppDimensions.forText(context, AppDimensions.minControlHeight),
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _medicationCatalog.length,
                        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
                        itemBuilder: (ctx, idx) {
                          final item = _medicationCatalog[idx];
                          final isSelected =
                              _medNameController.text == item['name'];
                          return ChoiceChip(
                            label: Text(item['name']!),
                            selected: isSelected,
                            color: AppChip.fill(context, selected: AppColors.tint(colors.success)),
                            onSelected: (_) => _applyCatalogItem(item),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],

                  // Medication Name & Dose
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: _buildMedicationNameField(isAdjust),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        flex: 2,
                        child: TextFormField(
                          key: const Key('med-dose'),
                          controller: _doseController,
                          // The drug's 24-hour total follows the dose.
                          onChanged: (_) => setState(() {}),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Dose required'
                              : null,
                          decoration: const InputDecoration(
                            labelText: 'Dose Amount *',
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          key: const Key('med-unit'),
                          isExpanded: true,
                          // Follows the state: a formulary pick sets it.
                          // ignore: deprecated_member_use
                          value: _units.contains(_unitController.text)
                              ? _unitController.text
                              : null,
                          hint: const Text('Unit'),
                          validator: (v) => v == null ? 'Dose unit required' : null,
                          decoration: const InputDecoration(
                            labelText: 'Dose Unit *',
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
                  _dailyTotalBanner(),
                  const SizedBox(height: AppSpacing.lg),

                  // Route & Schedule Type
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: const Key('med-route'),
                          isExpanded: true,
                          // Follows the state: a formulary pick sets it.
                          // ignore: deprecated_member_use
                          value: _selectedRoute,
                          hint: const Text('Choose the route'),
                          validator: (v) => v == null ? 'Route required' : null,
                          decoration: const InputDecoration(
                            labelText: 'Route *',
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
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child:
                            DropdownButtonFormField<MedicationScheduleType>(
                              isExpanded: true,
                              // ignore: deprecated_member_use
                              value: _scheduleType,
                              decoration: const InputDecoration(
                                labelText: 'Schedule Type *',
                                isDense: true,
                              ),
                              items: MedicationScheduleType.values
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
                                      // Chosen, not the first on
                                      // the list.
                                      if (!_frequencies
                                          .contains(_selectedFrequency)) {
                                        _selectedFrequency = null;
                                      }
                                    }
                                  });
                                }
                              },
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Frequency & Duration (Scheduled Medications Only)
                  if (_scheduleType == MedicationScheduleType.scheduled) ...[
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: const Key('med-frequency'),
                            isExpanded: true,
                            // Follows the state: a catalogue pick sets it.
                            // ignore: deprecated_member_use
                            value: _frequencies.contains(_selectedFrequency)
                                ? _selectedFrequency
                                : null,
                            hint: const Text('Choose the frequency'),
                            validator: (v) => _scheduleType == MedicationScheduleType.scheduled && v == null
                                ? 'Frequency required'
                                : null,
                            decoration: const InputDecoration(
                              labelText: 'Frequency *',
                              isDense: true,
                            ),
                            // The menu shows each frequency in full.
                            selectedItemBuilder: _oneLineSelected([
                              for (final f in _frequencyOptions) f['label']!,
                            ]),
                            items: _frequencyOptions
                                .map(
                                  (f) => DropdownMenuItem<String>(
                                    value: f['code']!,
                                    child: Text(f['label']!),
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
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: TextFormField(
                            controller: _durationController,
                            decoration: const InputDecoration(
                              labelText: 'Duration / Course',
                              hintText: 'e.g. 7 days, 10 doses',
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),

                    // Custom Schedule Configurator Card
                    if (_selectedFrequency == 'CUSTOM') ...[
                      _tintedPanel(
                        colors.success,
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: AppSpacing.sm,
                              runSpacing: AppSpacing.sm,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      LucideIcons.calendarDays,
                                      size: AppDimensions.iconSm,
                                      color: colors.successStrong,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Flexible(
                                      child: Text(
                                        'Custom Schedule Parameters',
                                        style: context.text.cardTitle.copyWith(
                                          color: colors.successStrong,
                                        ),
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
                            const SizedBox(height: AppSpacing.md),
                            if (_customScheduleMode == 'weekdays') ...[
                              Text(
                                'Select Days of the Week for Dose Administration:',
                                style: context.text.label.copyWith(color: colors.textBody),
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              Wrap(
                                spacing: AppSpacing.xsPlus,
                                runSpacing: AppSpacing.xsPlus,
                                children: [
                                  for (int i = 1; i <= 7; i++)
                                    FilterChip(
                                      label: Text(['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i - 1]),
                                      selected: _customWeekdays.contains(i),
                                      color: AppChip.fill(context, selected: colors.successStrong),
                                      checkmarkColor: colors.onAccent,
                                      labelStyle: TextStyle(
                                        fontWeight: _customWeekdays.contains(i) ? FontWeight.bold : FontWeight.normal,
                                        color: _customWeekdays.contains(i) ? colors.onAccent : null,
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
                                        isDense: true,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  Expanded(
                                    flex: 2,
                                    child: DropdownButtonFormField<String>(
                                      isExpanded: true,
                                      // ignore: deprecated_member_use
                                      value: _customIntervalUnit,
                                      decoration: const InputDecoration(
                                        labelText: 'Unit *',
                                        isDense: true,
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
                      const SizedBox(height: AppSpacing.lg),
                    ],

                    // First Dose Date & Time Anchor Picker
                    AppInset(
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Icon(
                                LucideIcons.clock,
                                size: AppDimensions.iconMd,
                                color: colors.textPrimary,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      isAdjust
                                          ? 'Regimen Transition / First Dose Time *'
                                          : 'First Dose Date & Time (Anchor for Future Doses) *',
                                      style: context.text.label,
                                    ),
                                    const SizedBox(height: AppSpacing.xxs),
                                    Text(
                                      DateFormat('EEE, dd MMM yyyy • HH:mm').format(_startAt),
                                      style: context.text.clinicalValue,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              // Its label wraps beside the time at a large
                              // text size.
                              Flexible(
                                child: OutlinedButton.icon(
                                  onPressed: _selectFirstDoseTime,
                                  icon: const Icon(LucideIcons.calendar, size: AppDimensions.iconXs),
                                  label: const Text('Set First Dose Time'),
                                  style: AppButtonStyles.dense(),
                                ),
                              ),
                            ],
                          ),
                          if (recommendedTransition != null) ...[
                            const SizedBox(height: AppSpacing.smPlus),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: AppColors.tint(colors.info),
                                borderRadius: AppRadius.badgeAll,
                                border: Border.all(color: AppColors.tintBorder(colors.info)),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.smPlus,
                                  vertical: AppSpacing.sm,
                                ),
                                child: Row(
                                  children: [
                                    Icon(
                                      LucideIcons.zap,
                                      size: AppDimensions.iconXs,
                                      color: colors.infoStrong,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        'Suggested: ${recommendedTransition.explanation}',
                                        style: context.text.caption.copyWith(
                                          color: colors.infoStrong,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Flexible(
                                      child: FilledButton(
                                        style: AppButtonStyles.dense(),
                                        onPressed: () {
                                          setState(() {
                                            _startAt = recommendedTransition.recommendedTime;
                                          });
                                        },
                                        child: const Text('Use Slot'),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],


                  // PRN Specific Configuration
                  if (_scheduleType == MedicationScheduleType.prn) ...[
                    _tintedPanel(
                      colors.warning,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('PRN (As Needed) Controls', style: context.text.cardTitle),
                          const SizedBox(height: AppSpacing.sm),
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _minIntervalController,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Min Interval (Minutes)',
                                    hintText: '240',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: TextFormField(
                                  controller: _maxDoseAmountController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(
                                    labelText: 'Max Cumulative Amount (${_unitController.text.isNotEmpty ? _unitController.text : 'unit'} / 24h)',
                                    hintText: 'e.g. 4',
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: TextFormField(
                                  controller: _maxDosesCountController,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'Max Doses / 24h (optional)',
                                    hintText: 'e.g. 4',
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xsPlus),
                          Text(
                            _maxDoseAmountController.text.trim().isEmpty && _maxDosesCountController.text.trim().isEmpty
                                ? 'No 24h ceiling entered — a default safety limit of 4 doses/24h will be enforced.'
                                : 'Amount and dose-count ceilings (whichever are entered) are both enforced independently, against actual administration records — never inferred from free text.',
                            style: context.text.caption.copyWith(color: colors.textBody),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],

                  // Continuous Infusion Controls
                  if (_scheduleType ==
                      MedicationScheduleType.continuous) ...[
                    _tintedPanel(
                      colors.info,
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                LucideIcons.activity,
                                size: AppDimensions.iconSm,
                                color: colors.infoStrong,
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Text(
                                  'Continuous Infusion & Titration Parameters',
                                  style: context.text.cardTitle.copyWith(
                                    color: colors.infoStrong,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),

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
                                    isDense: true,
                                  ),
                                  validator: (v) => (_scheduleType == MedicationScheduleType.continuous && (v == null || v.trim().isEmpty))
                                      ? 'Rate required'
                                      : null,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  key: const Key('med-dosing-unit'),
                                  isExpanded: true,
                                  // ignore: deprecated_member_use
                                  value: _dosingUnits.contains(_dosingUnitController.text)
                                      ? _dosingUnitController.text
                                      : null,
                                  hint: const Text('Unit'),
                                  validator: (v) => _scheduleType == MedicationScheduleType.continuous && v == null
                                      ? 'Dosing unit required'
                                      : null,
                                  decoration: const InputDecoration(
                                    labelText: 'Dosing Unit *',
                                    isDense: true,
                                  ),
                                  // The menu shows each unit in full.
                                  selectedItemBuilder: _oneLineSelected(_dosingUnits),
                                  items: _dosingUnits.map((u) {
                                    return DropdownMenuItem(value: u, child: Text(u));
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
                          const SizedBox(height: AppSpacing.md),

                          // Row 2: Fluid Carrier / Diluent + Concentration
                          Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: DropdownButtonFormField<String>(
                                  isExpanded: true,
                                  // ignore: deprecated_member_use
                                  value: _carrierFluids.contains(_carrierFluidController.text)
                                      ? _carrierFluidController.text
                                      : null,
                                  hint: const Text('Choose'),
                                  decoration: const InputDecoration(
                                    labelText: 'Carrier Fluid / Diluent',
                                    isDense: true,
                                  ),
                                  // The menu shows each fluid in full.
                                  selectedItemBuilder: _oneLineSelected(_carrierFluids),
                                  items: _carrierFluids.map((cf) {
                                    return DropdownMenuItem(value: cf, child: Text(cf));
                                  }).toList(),
                                  onChanged: (val) {
                                    if (val != null) {
                                      setState(() => _carrierFluidController.text = val);
                                    }
                                  },
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                flex: 3,
                                child: TextFormField(
                                  controller: _concentrationController,
                                  decoration: const InputDecoration(
                                    labelText: 'Concentration / Formulation',
                                    hintText: 'e.g. 4 mg / 50 mL D5W',
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.md),

                          // Row 3: Titration Target Goal
                          TextFormField(
                            controller: _titrationTargetController,
                            decoration: InputDecoration(
                              labelText: 'Titration Target / Clinical Goal',
                              hintText: 'e.g. Maintain MAP > 65 mmHg, Blood Glucose 140–180 mg/dL',
                              prefixIcon: Icon(LucideIcons.target, size: AppDimensions.iconSm, color: colors.accent),
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),

                          // Row 4: Safety Limits (Min & Max Rate)
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _minRateController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(
                                    labelText: 'Min Rate Guardrail',
                                    hintText: 'e.g. 2',
                                    prefixIcon: Icon(LucideIcons.shieldAlert, size: AppDimensions.iconSm, color: colors.warningStrong),
                                    isDense: true,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: TextFormField(
                                  controller: _maxRateController,
                                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                  decoration: InputDecoration(
                                    labelText: 'Max Rate Guardrail',
                                    hintText: 'e.g. 30',
                                    prefixIcon: Icon(LucideIcons.shieldAlert, size: AppDimensions.iconSm, color: colors.dangerStrong),
                                    isDense: true,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],

                  // Indication & Instructions
                  TextFormField(
                    controller: _indicationController,
                    decoration: const InputDecoration(
                      labelText: 'Clinical Indication',
                      hintText: 'e.g. Sepsis, Severe Pain',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  if (_scheduleType != MedicationScheduleType.continuous) ...[
                    _buildHoldParameters(),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  TextFormField(
                    controller: _instructionsController,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Special Nursing Instructions',
                      hintText:
                          'e.g. Take with food, monitor PTT before administration...',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.lg),

                  // Real-time Regimen Preview Card
                  AppInset(
                    child: Row(
                      children: [
                        Icon(
                          LucideIcons.eye,
                          color: colors.successStrong,
                          size: AppDimensions.iconMd,
                        ),
                        const SizedBox(width: AppSpacing.smPlus),
                        Expanded(
                          child: Text(
                            'Order Preview: ${candidateOrder.formattedRegimen}',
                            style: context.text.clinicalValue,
                          ),
                        ),
                      ],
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
