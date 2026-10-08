import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/clinical_plan_form_view.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/fluid_calculators.dart';
import '../../../../../data/models/stat_fluid_orders.dart';
import '../../controllers/patient_controller.dart';
import '../allergy_plan_gate.dart';
import '../preset_dose_check.dart';
import '../../../../../data/models/stat_drug_orders.dart';
import '../stat_fluid_order.dart';

/// ER STAT Orders Panel: provides one-tap bedside emergency order presets
/// (Fluids, Analgesia, Antibiotics, STAT Labs, Urgent Imaging) and displays
/// the active orders tracker.
class ErStatOrdersPanel extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<ClinicalAction> actions;
  final List<ClinicalPlan> plans;
  final bool canEdit;

  const ErStatOrdersPanel({
    super.key,
    required this.encounter,
    required this.patient,
    this.actions = const [],
    this.plans = const [],
    this.canEdit = true,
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
    ),
    _StatPresetItem(
      title: 'Emergency Blood Gas (ABG/VBG)',
      category: ActionCategory.laboratory,
      group: 'Labs',
      instruction: 'Blood gas analysis, lactate, pH, and electrolytes STAT',
      icon: LucideIcons.testTube2,
      color: Color(0xFFD97706),
    ),
    _StatPresetItem(
      title: 'CBC, Type & Crossmatch STAT',
      category: ActionCategory.laboratory,
      group: 'Labs',
      instruction: 'Complete Blood Count, Blood Group & Screen, Coagulation panel',
      icon: LucideIcons.testTube2,
      color: Color(0xFFD97706),
    ),

    // Emergency Imaging
    _StatPresetItem(
      title: 'eFAST Ultrasound Bedside',
      category: ActionCategory.radiology,
      group: 'Imaging',
      instruction: 'Extended Focused Assessment with Sonography for Trauma',
      icon: LucideIcons.scanLine,
      color: Color(0xFF0891B2),
    ),
    _StatPresetItem(
      title: 'Portable Chest X-Ray STAT',
      category: ActionCategory.radiology,
      group: 'Imaging',
      instruction: 'Single-view AP supine portable emergency chest radiograph',
      icon: LucideIcons.image,
      color: Color(0xFF0891B2),
    ),
    _StatPresetItem(
      title: 'Portable Pelvis X-Ray STAT',
      category: ActionCategory.radiology,
      group: 'Imaging',
      instruction: 'AP pelvic radiograph for pelvic ring disruption / fracture',
      icon: LucideIcons.image,
      color: Color(0xFF0891B2),
    ),
  ];

  Future<void> _orderPreset(_StatPresetItem preset) async {
    if (_isOrdering) return;
    final fluid = preset.fluid;
    if (fluid != null) return _orderFluid(preset, fluid);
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

    final choice = await confirmStatPreset(
      context,
      title: 'Confirm STAT: ${preset.title}',
      instruction: preset.instruction,
      forWhom: widget.patient.name,
      kind: preset.kind,
      color: preset.color,
    );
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
          tests: [preset.title],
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
          instructions: preset.instruction,
          therapyCategory: TherapyCategory.medication,
          status: 'active',
        );
      } else {
        action = RadiologyActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          planId: '',
          requestedById: currentUserId,
          createdAt: now,
          updatedAt: now,
          priority: ActionPriority.stat,
          modality: 'Emergency Imaging',
          bodySite: preset.title,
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

  Future<void> _completeAction(ClinicalAction action) async {
    try {
      final db = Get.find<DatabaseService>();

      await db.updateActionStatus(
        collectionName: action.actionCategory.collectionName,
        actionId: action.id,
        newStatus: 'completed',
      );

      if (mounted) {
        AppToast.snackbar(
          'Action Completed',
          '${action.actionCategory.displayName} marked completed',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Error',
          'Could not complete action: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final filteredPresets = _selectedCategory == 'All'
        ? _presets
        : _presets.where((p) => p.group == _selectedCategory).toList();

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
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: widget.actions.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final action = widget.actions[idx];
                      final isCompleted = action.isCompleted;
                      final isStat = action.priority == ActionPriority.stat;

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: isCompleted
                                    ? Colors.green.withValues(alpha: 0.1)
                                    : (isStat
                                        ? const Color(0xFFDC2626).withValues(alpha: 0.1)
                                        : Colors.blue.withValues(alpha: 0.1)),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                isCompleted
                                    ? LucideIcons.check
                                    : (isStat ? LucideIcons.zap : LucideIcons.clock),
                                size: 14,
                                color: isCompleted
                                    ? Colors.green
                                    : (isStat ? const Color(0xFFDC2626) : Colors.blue),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          action.title,
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            decoration: isCompleted
                                                ? TextDecoration.lineThrough
                                                : null,
                                          ),
                                        ),
                                      ),
                                      if (isStat)
                                        Container(
                                          margin: const EdgeInsets.only(left: 6),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 1,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFFDC2626),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: const Text(
                                            'STAT',
                                            style: TextStyle(
                                              fontSize: 9,
                                              fontWeight: FontWeight.bold,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      Text(
                                        action.actionCategory.displayName,
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey.shade600,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        '• ${DateFormat('HH:mm').format(action.createdAt)}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Colors.grey.shade500,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            // A standing order is discontinued, never done; a
                            // medication is done when its dose is charted on
                            // the MAR, not by a tick here that charted none;
                            // a lab test or a scan by its result, from the
                            // laboratory or radiology (guard_lab_order
                            // refuses it).
                            if (!isCompleted &&
                                widget.canEdit &&
                                !isStandingOrder(action) &&
                                action.actionCategory != ActionCategory.medication &&
                                action.actionCategory != ActionCategory.laboratory &&
                                action.actionCategory != ActionCategory.radiology)
                              TextButton.icon(
                                onPressed: () => _completeAction(action),
                                icon: const Icon(LucideIcons.check, size: 14),
                                label: const Text('Complete'),
                                style: TextButton.styleFrom(
                                  visualDensity: VisualDensity.compact,
                                  textStyle: const TextStyle(fontSize: 11),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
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
  });
}
