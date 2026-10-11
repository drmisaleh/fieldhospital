import 'package:flutter/material.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/data/models/app_permissions.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/clinical_plan_model.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/data/models/patient.dart';
import 'package:fieldhospital/data/services/auth_service.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/ui/features/patient/views/clinical_plan_form_view.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/fluid_calculators.dart';
import '../../../../../data/models/stat_fluid_orders.dart';
import '../../controllers/patient_controller.dart';
import '../allergy_plan_gate.dart';
import '../preset_dose_check.dart';
import '../../../../../data/models/stat_drug_orders.dart';
import '../../../../../data/models/er_vital_signals.dart';
import '../stat_fluid_order.dart';
import '../give_medication_dose.dart';
import '../../controllers/patient_session_registry.dart';
import '../order_row.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../../../../data/models/lab_models.dart';
import '../../../../design_system/design_system.dart';
import '../../../radiology/widgets/imaging_findings_dialogs.dart';
import '../../../radiology/widgets/imaging_study_picker.dart';

/// ER STAT Orders Panel: provides one-tap bedside emergency order presets
/// (Fluids, Analgesia, Antibiotics, STAT Labs, Urgent Imaging) and displays
/// the active orders tracker.
class ErStatOrdersPanel extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<ClinicalAction> actions;
  final List<ClinicalPlan> plans;
  final bool canEdit;

  /// The visit's lab results, shown under the orders they answer.
  final List<LabResult> labResults;

  const ErStatOrdersPanel({
    super.key,
    required this.encounter,
    required this.patient,
    this.actions = const [],
    this.plans = const [],
    this.canEdit = true,
    this.labResults = const [],
  });

  @override
  State<ErStatOrdersPanel> createState() => _ErStatOrdersPanelState();
}

class _ErStatOrdersPanelState extends State<ErStatOrdersPanel> {
  bool _isOrdering = false;

  /// Placing an order needs create_clinical_plan, as place_orders does (the
  /// actions policies): editing the encounter is not enough. The buttons
  /// were shown to the ward, whose taps came back as a policy error. The
  /// ward gives a verbal order from the Orders tab instead.
  bool get _canOrder =>
      widget.canEdit &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.createClinicalPlan);

  String _selectedCategory = 'All';

  static const List<_StatPresetItem> _presets = [
    // Fluids & Blood
    _StatPresetItem(
      title: 'RL 1000mL IV STAT',
      category: ActionCategory.medication,
      group: 'Fluids',
      instruction: '1000 mL Ringer\'s Lactate IV rapid bolus',
      icon: LucideIcons.droplets,
      color: Color(0xFF2563EB),
      fluid: StatFluid.ringersBolus,
    ),
    _StatPresetItem(
      title: 'NS 0.9% 1000mL IV STAT',
      category: ActionCategory.medication,
      group: 'Fluids',
      instruction: '1000 mL Normal Saline 0.9% IV rapid infusion',
      icon: LucideIcons.droplets,
      color: Color(0xFF2563EB),
      fluid: StatFluid.salineBolus,
    ),
    _StatPresetItem(
      title: 'Emergency Uncrossed Blood (2U O-neg)',
      category: ActionCategory.medication,
      group: 'Fluids',
      instruction: 'Transfuse 2 units uncrossed O-Negative packed RBCs STAT',
      icon: LucideIcons.heartHandshake,
      color: Color(0xFFDC2626),
      fluid: StatFluid.emergencyONeg,
    ),
    // Within 3 hours of injury, for a bleeding trauma patient (CRASH-2).
    _StatPresetItem(
      title: 'Tranexamic Acid 1g IV STAT',
      category: ActionCategory.medication,
      drug: 'Tranexamic acid',
      dose: '1 g',
      route: 'IV',
      group: 'Fluids',
      instruction: 'Tranexamic acid 1 g IV in 100 mL 0.9% sodium chloride over 10 minutes',
      icon: LucideIcons.droplet,
      color: AppPalette.red600,
      tranexamicAcid: true,
    ),

    // Analgesia & Sedation
    _StatPresetItem(
      title: 'Morphine 5mg IV STAT',
      category: ActionCategory.medication,
      drug: 'Morphine',
      dose: '5 mg',
      route: 'IV',
      group: 'Analgesia',
      instruction: 'Morphine 5 mg IV slow push over 2 minutes',
      icon: LucideIcons.pill,
      color: Color(0xFF7C3AED),
    ),
    _StatPresetItem(
      title: 'Paracetamol 1000mg IV STAT',
      category: ActionCategory.medication,
      drug: 'Paracetamol',
      dose: '1000 mg',
      route: 'IV',
      group: 'Analgesia',
      instruction: 'Paracetamol 1000 mg IV infusion over 15 minutes',
      icon: LucideIcons.pill,
      color: Color(0xFF7C3AED),
    ),
    _StatPresetItem(
      title: 'Ketamine 0.5mg/kg IV STAT',
      category: ActionCategory.medication,
      group: 'Analgesia',
      instruction: 'Ketamine 0.5 mg/kg IV slow push for procedural / severe analgesia',
      icon: LucideIcons.pill,
      color: Color(0xFF7C3AED),
    ),

    // Antimicrobials
    _StatPresetItem(
      title: 'Ceftriaxone 2g IV STAT',
      category: ActionCategory.medication,
      drug: 'Ceftriaxone',
      kind: StatPresetKind.firstDose,
      dose: '2 g',
      route: 'IV',
      group: 'Antibiotics',
      instruction: 'Ceftriaxone 2 g IV in 100mL NS over 30 minutes',
      icon: LucideIcons.shieldCheck,
      color: Color(0xFF0D9488),
    ),
    _StatPresetItem(
      title: 'Metronidazole 500mg IV STAT',
      category: ActionCategory.medication,
      drug: 'Metronidazole',
      kind: StatPresetKind.firstDose,
      dose: '500 mg',
      route: 'IV',
      group: 'Antibiotics',
      instruction: 'Metronidazole 500 mg IV infusion over 30 minutes',
      icon: LucideIcons.shieldCheck,
      color: Color(0xFF0D9488),
    ),
    _StatPresetItem(
      title: 'Tetanus Toxoid 0.5mL IM',
      category: ActionCategory.medication,
      drug: 'Tetanus toxoid',
      kind: StatPresetKind.tetanus,
      dose: '0.5 mL',
      route: 'IM',
      group: 'Antibiotics',
      instruction: 'Tetanus Toxoid 0.5 mL Intramuscular deltoid',
      icon: LucideIcons.syringe,
      color: Color(0xFF0D9488),
    ),

    // Emergency Labs
    _StatPresetItem(
      title: 'POC Bedside Glucose STAT',
      category: ActionCategory.laboratory,
      group: 'Labs',
      instruction: 'Point-of-care fingerstick capillary blood glucose',
      icon: LucideIcons.testTube2,
      color: Color(0xFFD97706),
      labCodes: ['GLUC_POC'],
    ),
    _StatPresetItem(
      title: 'Emergency Blood Gas (ABG/VBG)',
      category: ActionCategory.laboratory,
      group: 'Labs',
      instruction: 'Blood gas analysis, lactate, pH, and electrolytes STAT',
      icon: LucideIcons.testTube2,
      color: Color(0xFFD97706),
      labCodes: ['BGA', 'LACT'],
    ),
    _StatPresetItem(
      title: 'CBC, Type & Crossmatch STAT',
      category: ActionCategory.laboratory,
      group: 'Labs',
      // A crossmatch, as the title says: it ordered a group and screen.
      instruction: 'Complete blood count, ABO & Rh(D) group, crossmatch, coagulation profile',
      icon: LucideIcons.testTube2,
      color: Color(0xFFD97706),
      labCodes: ['CBC', 'ABORH', 'XM', 'COAG'],
    ),

    // Emergency Imaging
    // Recorded by the examining doctor, not requested (recordEfast).
    _StatPresetItem(
      title: 'Record eFAST findings',
      category: ActionCategory.radiology,
      group: 'Imaging',
      instruction: 'Extended Focused Assessment with Sonography for Trauma',
      icon: LucideIcons.scanLine,
      color: Color(0xFF0891B2),
      studyCode: 'us_efast',
    ),
    _StatPresetItem(
      title: 'Chest X-Ray STAT',
      category: ActionCategory.radiology,
      group: 'Imaging',
      instruction: 'Single-view AP supine emergency chest radiograph',
      icon: LucideIcons.image,
      color: Color(0xFF0891B2),
      studyCode: 'xr_chest',
    ),
    _StatPresetItem(
      title: 'Pelvis X-Ray STAT',
      category: ActionCategory.radiology,
      group: 'Imaging',
      instruction: 'AP pelvic radiograph for pelvic ring disruption / fracture',
      icon: LucideIcons.image,
      color: Color(0xFF0891B2),
      studyCode: 'xr_pelvis',
    ),
    _StatPresetItem(
      title: 'Limb X-Ray STAT',
      category: ActionCategory.radiology,
      group: 'Imaging',
      instruction: 'Choose the limb and views on the imaging order',
      icon: LucideIcons.image,
      color: AppPalette.cyan600,
    ),
  ];

  Future<void> _orderPreset(_StatPresetItem preset) async {
    if (_isOrdering) return;
    final fluid = preset.fluid;
    if (fluid != null) return _orderFluid(preset, fluid);
    // A study the examining doctor performs at the bedside is recorded
    // with its findings, not asked of the radiographers.
    if (preset.studyCode case final code? when imagingStudyFor(code)?.pointOfCare ?? false) {
      setState(() => _isOrdering = true);
      try {
        await recordEfast(context, patientId: widget.patient.id, encounterId: widget.encounter.id);
      } finally {
        if (mounted) setState(() => _isOrdering = false);
      }
      return;
    }
    // An imaging preset without a study is chosen on the order form.
    if (preset.category == ActionCategory.radiology && preset.studyCode == null) {
      ClinicalPlanFormView.openOrders(
        context,
        encounterId: widget.encounter.id,
        encounter: widget.encounter,
        patient: widget.patient,
        section: ActionCategory.radiology,
      );
      return;
    }
    // A dose by weight is worked out on the prescribing form, not guessed.
    if (preset.category == ActionCategory.medication && preset.dose == null) {
      ClinicalPlanFormView.openOrders(
        context,
        encounterId: widget.encounter.id,
        encounter: widget.encounter,
        patient: widget.patient,
        section: ActionCategory.medication,
      );
      return;
    }
    // A fixed adult dose, for an adult: a child is prescribed by weight.
    if (preset.category == ActionCategory.medication &&
        !presetDoseAllowed(
          context,
          patient: widget.patient,
          encounter: widget.encounter,
          drug: preset.drug ?? preset.title,
        )) {
      return;
    }

    // A study the catalog has available at the bedside is asked where it is
    // done; the answer is the confirmation. Any other preset is confirmed.
    final study = preset.studyCode == null ? null : imagingStudyFor(preset.studyCode!);
    bool bedside = false;
    String? injuryNote;
    final StatPresetChoice? choice;
    if (study != null && study.portableCapable) {
      final where = await askBedside(context, study, forWhom: widget.patient.name);
      if (where == null || !mounted) return;
      bedside = where;
      choice = StatPresetChoice.place;
    } else if (preset.tranexamicAcid) {
      // When the injury was is its confirmation: within 3 hours it is given,
      // with the 8-hour gram after the first.
      final injury = await askTimeSinceInjury(context);
      if (injury == null || !mounted) return;
      if (injury == InjuryTime.beyond) {
        AppToast.warning(
          'Tranexamic acid not placed',
          'More than 3 hours after injury it raises the risk of death from bleeding.',
          duration: const Duration(seconds: 5),
        );
        return;
      }
      if (injury == InjuryTime.unknown) injuryNote = 'Time of injury not known when ordered.';
      choice = StatPresetChoice.place;
    } else {
      choice = await confirmStatPreset(
        context,
        title: 'Confirm STAT: ${preset.title}',
        instruction: preset.instruction,
        forWhom: widget.patient.name,
        kind: preset.kind,
        color: preset.color,
        warning: _opioidInShockWarning(preset),
      );
    }
    if (choice == null || !mounted) return;

    setState(() => _isOrdering = true);
    try {
      final db = Get.find<DatabaseService>();
      final authService = Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;
      final currentUserId = authService?.currentUser?.uid;
      final now = DateTime.now();

      final ClinicalAction action;
      if (preset.category == ActionCategory.laboratory) {
        action = LabActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          planId: '',
          requestedById: currentUserId,
          createdAt: now,
          updatedAt: now,
          priority: ActionPriority.stat,
          tests: _labTestNames(preset),
          clinicalNotes: preset.instruction,
        );
      } else if (preset.category == ActionCategory.medication) {
        action = MedicationActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          planId: '',
          requestedById: currentUserId,
          createdAt: now,
          updatedAt: now,
          priority: ActionPriority.stat,
          orderType: 'start',
          medication: preset.drug ?? preset.title,
          // One dose now: 'STAT' is a single dose, where 'Once' was read as
          // once a day, until discontinued, of "STAT mg".
          dose: preset.dose!,
          route: preset.route ?? 'IV',
          frequency: 'STAT',
          // How it is given, not why: it used to be filed as the indication.
          instructions: [preset.instruction, ?injuryNote].join(' '),
          therapyCategory: TherapyCategory.medication,
          status: 'active',
        );
      } else {
        final study = imagingStudyFor(preset.studyCode!)!;
        action = RadiologyActionOrder.fromStudy(
          study,
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          requestedById: currentUserId,
          createdAt: now,
          priority: ActionPriority.stat,
          portable: bedside,
          clinicalIndication: preset.instruction,
        );
      }

      // Among the encounter's orders outside a plan, not a plan of its own
      // per tap. Checks every new drug against the allergy record first;
      // null when the clinician chose not to go ahead, and nothing was saved.
      final saved = await placeOrdersWithAllergyGate(
        context,
        db: db,
        patientId: widget.patient.id,
        encounterId: widget.encounter.id,
        actions: [
          action,
          if (preset.tranexamicAcid)
            txaMaintenanceOrder(
              patientId: widget.patient.id,
              encounterId: widget.encounter.id,
              now: now,
              requestedById: currentUserId,
              injuryNote: injuryNote,
            ),
          if (choice == StatPresetChoice.placeWithImmunoglobulin)
            tetanusImmunoglobulinOrder(
              patientId: widget.patient.id,
              encounterId: widget.encounter.id,
              now: now,
              requestedById: currentUserId,
            ),
        ],
      );
      if (saved == null) return;

      // The first dose is in; the course is prescribed on the form.
      if (choice == StatPresetChoice.placeThenCourse && mounted) {
        ClinicalPlanFormView.openOrders(
          context,
          encounterId: widget.encounter.id,
          encounter: widget.encounter,
          patient: widget.patient,
          section: ActionCategory.medication,
        );
      }

      if (mounted) {
        AppToast.snackbar(
          'Order Placed',
          'STAT order "${preset.title}" placed successfully',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Order Error',
          'Failed to place STAT order: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _isOrdering = false);
    }
  }

  /// The lab catalog's names for [preset]'s tests, as the order form sends
  /// them; a code the catalog lacks goes as the code, which the lab still
  /// matches (LabTest.forOrderedTest).
  List<String> _labTestNames(_StatPresetItem preset) {
    if (preset.labCodes.isEmpty) return [preset.title];
    final catalog = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>().labCatalog.where((t) => t.isActive).toList()
        : const <LabTest>[];
    return [
      for (final code in preset.labCodes) LabTest.forOrderedTest(code, catalog)?.name ?? code,
    ];
  }

  /// Said before an opioid is ordered into shock (the latest vitals: a
  /// systolic under 90, or a shock index of 1 or more), where morphine can
  /// drop the pressure further and ketamine keeps it.
  String? _opioidInShockWarning(_StatPresetItem preset) {
    // No chart session (a test, a panel outside the chart): no vitals to read.
    if (preset.drug != 'Morphine' || !Get.isRegistered<PatientSessionRegistry>()) return null;
    final vitals = PatientScope.sessionOrFocused(context).selectedEncounterVitals;
    if (vitals.isEmpty) return null;
    final v = vitals.first;
    final sbp = ErVitalSignals.systolic(v.bloodPressure);
    if (!ErVitalSignals.inShock(heartRate: v.heartRate, systolic: sbp)) return null;
    final si = ErVitalSignals.shockIndex(heartRate: v.heartRate, systolic: sbp);
    return 'The last vitals show shock (BP ${v.bloodPressure}, HR ${v.heartRate ?? '-'}'
        '${si == null ? '' : ', shock index ${si.toStringAsFixed(1)}'}). Morphine can drop '
        'the pressure further; ketamine 0.25-0.5 mg/kg IV is the safer analgesic in shock.';
  }

  /// The formulary's active fluids, or the built-in list until it loads.
  List<FluidProduct> _offeredFluidProducts() => Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().offeredFluidProducts
      : FluidFormulary.builtIn;

  /// A fluid or blood shortcut: the fluid form, opened on it.
  Future<void> _orderFluid(_StatPresetItem preset, StatFluid fluid) async {
    setState(() => _isOrdering = true);
    try {
      final placed = await placeStatFluidOrder(
        context,
        patient: widget.patient,
        encounter: widget.encounter,
        draft: fluid.draft(_offeredFluidProducts()),
      );
      if (placed && mounted) {
        AppToast.snackbar(
          'Order Placed',
          'STAT order "${preset.title}" placed successfully',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Order Error',
          'Failed to place STAT order: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _isOrdering = false);
    }
  }

  /// Giving a dose is for whoever may give medication, on a visit still
  /// open: the medication chart asks the same.
  bool get _canAdminister =>
      widget.canEdit &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.administerMedication);

  /// The STAT doses ordered on this visit still to be given, by order id.
  /// Read inside an Obx: it follows the patient's medication chart.
  Map<String, MedicationOrder> _pendingStatDoses() {
    final meds = PatientScope.medicationsFor(widget.patient.id);
    final projection = meds.chartProjection.value;
    if (projection == null) return const {};
    return {for (final o in pendingStatDoses(meds, projection)) o.id: o};
  }

  void _giveDose(MedicationOrder order) => giveMedicationDose(
    context,
    controller: PatientScope.medicationsFor(widget.patient.id),
    order: order,
    patientId: widget.patient.id,
    encounterId: widget.encounter.id,
  );

  /// The visit's orders, each with a "Give now" under a STAT dose still
  /// owed. The medication chart is read only when there is a medication
  /// here to look up.
  Widget _orderList() {
    Widget list(Map<String, MedicationOrder> pending) => ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: widget.actions.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, idx) {
        final action = widget.actions[idx];
        final owed = pending[action.id];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            OrderRow(
              key: Key('er-order-${action.id}'),
              action: action,
              patient: widget.patient,
              encounter: widget.encounter,
              labResults: widget.labResults,
              compact: true,
            ),
            // A STAT dose ordered here is given here: it
            // used to be charted only from the MAR, which
            // the board had no way to reach.
            if (owed != null && _canAdminister)
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Padding(
                  padding: const EdgeInsets.only(
                    bottom: AppSpacing.sm,
                  ),
                  child: FilledButton.icon(
                    key: ValueKey('er-give-${action.id}'),
                    onPressed: () => _giveDose(owed),
                    style: AppButtonStyles.dense(),
                    icon: const Icon(
                      LucideIcons.syringe,
                      size: AppDimensions.iconSm,
                    ),
                    label: const Text('Give now'),
                  ),
                ),
              ),
          ],
        );
      },
    );
    final hasMedication = widget.actions.any((a) => a is MedicationActionOrder);
    if (!hasMedication || !Get.isRegistered<PatientSessionRegistry>()) {
      return list(const {});
    }
    return Obx(() => list(_pendingStatDoses()));
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final filteredPresets = [
      for (final p in _presets)
        if ((_selectedCategory == 'All' || p.group == _selectedCategory) &&
            (p.studyCode == null || imagingStudyFor(p.studyCode!) != null))
          p,
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Presets Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        LucideIcons.zap,
                        color: Color(0xFFDC2626),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Emergency STAT Order Packs',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'One-tap rapid bedside orders for immediate execution',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_canOrder)
                      OutlinedButton.icon(
                        onPressed: () {
                          ClinicalPlanFormView.openOrders(
                            context,
                            encounterId: widget.encounter.id,
                            encounter: widget.encounter,
                            patient: widget.patient,
                          );
                        },
                        icon: const Icon(LucideIcons.plus, size: 14),
                        label: const Text('Custom Order'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          textStyle: const TextStyle(fontSize: 12),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // Category Filter Pills
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['All', 'Fluids', 'Analgesia', 'Antibiotics', 'Labs', 'Imaging'].map((cat) {
                      final isSelected = _selectedCategory == cat;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(cat, style: const TextStyle(fontSize: 11)),
                          selected: isSelected,
                          onSelected: (_) => setState(() => _selectedCategory = cat),
                          visualDensity: VisualDensity.compact,
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),

                // Grid of Preset Buttons
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: filteredPresets.map((preset) {
                    return InkWell(
                      onTap: _canOrder && !_isOrdering ? () => _orderPreset(preset) : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: preset.color.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: preset.color.withValues(alpha: 0.35),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(preset.icon, size: 14, color: preset.color),
                            const SizedBox(width: 8),
                            Text(
                              preset.title,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: isDark ? Colors.white : Colors.black87,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Active Orders Tracker Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
          color: isDark ? const Color(0xFF1E293B) : Colors.white,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.clipboardList, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          'Bedside Order Tracker (${widget.actions.length})',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                    Text(
                      'Live ER Orders',
                      style: TextStyle(
                        fontSize: 11,
                        color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (widget.actions.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(24),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        Icon(LucideIcons.inbox, size: 32, color: Colors.grey.shade400),
                        const SizedBox(height: 8),
                        Text(
                          'No orders placed for this ER visit yet',
                          style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Use the STAT order packs above or click Custom Order',
                          style: TextStyle(color: Colors.grey.shade400, fontSize: 11),
                        ),
                      ],
                    ),
                  )
                else
                  // The Orders tab's own rows: each order's step (a task
                  // marked done, a result reviewed), its result values and
                  // flags, a critical result called out. Tapping one opens
                  // it, a medication in the Medications panel.
                  _orderList(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _StatPresetItem {
  final String title;
  final ActionCategory category;
  final String group;
  final String instruction;
  final IconData icon;
  final Color color;

  /// A fluid or blood shortcut, which opens the fluid form rather than
  /// writing an order of its own.
  final StatFluid? fluid;

  /// A drug's name, dose and route, given once now. A drug without a dose
  /// here (one by weight) opens the order form on medication instead.
  final String? drug;
  final String? dose;
  final String? route;

  /// What its confirmation asks beside placing it: the course to follow an
  /// antibiotic's first dose, immunoglobulin beside tetanus toxoid.
  final StatPresetKind kind;

  /// An imaging preset's study in the imaging catalog. A preset whose study
  /// the catalog no longer offers is not shown; whether one available at the
  /// bedside is done there is asked as it is placed (askBedside). An imaging
  /// preset without one opens the order form on imaging, to choose it there
  /// (a limb: which one is the clinician's to say).
  final String? studyCode;

  /// A lab preset's tests, by lab catalog code: the lab receives each as
  /// the catalog names it. The title is only the button.
  final List<String> labCodes;

  /// Tranexamic acid: asks when the injury was, and brings the 8-hour gram.
  final bool tranexamicAcid;

  const _StatPresetItem({
    required this.title,
    required this.category,
    required this.group,
    required this.instruction,
    required this.icon,
    required this.color,
    this.fluid,
    this.drug,
    this.dose,
    this.route,
    this.kind = StatPresetKind.plain,
    this.studyCode,
    this.labCodes = const [],
    this.tranexamicAcid = false,
  });
}
