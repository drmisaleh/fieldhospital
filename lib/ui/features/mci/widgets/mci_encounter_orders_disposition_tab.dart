import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/stat_fluid_orders.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/database_service.dart';
import '../../common/widgets/app_toast.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/views/clinical_plan_form_view.dart';
import '../../patient/widgets/discharge_encounter_dialog.dart';
import '../../patient/widgets/allergy_plan_gate.dart';
import '../../patient/widgets/preset_dose_check.dart';
import '../../../../data/models/stat_drug_orders.dart';
import '../../patient/widgets/stat_fluid_order.dart';
import '../../../../app/theme/app_theme.dart';

class MciEncounterOrdersDispositionTab extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<ClinicalAction> actions;
  final List<ClinicalPlan> plans;
  final bool canEdit;

  const MciEncounterOrdersDispositionTab({
    super.key,
    required this.encounter,
    required this.patient,
    this.actions = const [],
    this.plans = const [],
    this.canEdit = true,
  });

  @override
  State<MciEncounterOrdersDispositionTab> createState() =>
      _MciEncounterOrdersDispositionTabState();
}

class _MciEncounterOrdersDispositionTabState
    extends State<MciEncounterOrdersDispositionTab> {
  bool _isOrderingPreset = false;

  /// Placing an order needs create_clinical_plan, as place_orders does (the
  /// actions policies): editing the encounter is not enough. The buttons
  /// were shown to the ward, whose taps came back as a policy error. The
  /// ward gives a verbal order from the Orders tab instead.
  bool get _canOrder =>
      widget.canEdit &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.createClinicalPlan);
  bool _isUpdatingDisposition = false;

  /// A transfusion or fluid shortcut: the fluid form, opened on it, so the
  /// blood bank sees a blood order and the fluid balance counts the bolus.
  Future<void> _orderFluid(String title, StatFluid fluid) async {
    if (_isOrderingPreset) return;
    setState(() => _isOrderingPreset = true);
    try {
      final products = Get.isRegistered<PatientController>()
          ? Get.find<PatientController>().offeredFluidProducts
          : FluidFormulary.builtIn;
      final placed = await placeStatFluidOrder(
        context,
        patient: widget.patient,
        encounter: widget.encounter,
        draft: fluid.draft(products),
      );
      if (placed && mounted) {
        AppToast.snackbar(
          'Order Placed',
          'Stat order "$title" placed',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Order Failed',
          'Failed to place stat order: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _isOrderingPreset = false);
    }
  }

  Future<void> _orderPreset({
    required String title,
    required ActionCategory category,
    required String instruction,
    String? drug,
    String? dose,
    String? route,
    StatPresetKind kind = StatPresetKind.plain,
    bool tranexamicAcid = false,
  }) async {
    if (_isOrderingPreset) return;
    // A fixed adult dose, for an adult: a child is prescribed by weight.
    if (category == ActionCategory.medication &&
        !presetDoseAllowed(
          context,
          patient: widget.patient,
          encounter: widget.encounter,
          drug: drug ?? title,
        )) {
      return;
    }

    // Tranexamic acid asks when the injury was - which is its confirmation:
    // within 3 hours it is given, with the 8-hour gram after the first.
    StatPresetChoice? choice;
    String? injuryNote;
    if (tranexamicAcid) {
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
        title: 'Confirm Stat MCI Order: $title',
        instruction: instruction,
        forWhom: 'casualty ${widget.encounter.casualtyTag ?? widget.patient.name}',
        kind: kind,
        placeLabel: 'Place Stat Order',
        color: const Color(0xFFDC2626),
      );
      if (choice == null || !mounted) return;
    }

    setState(() => _isOrderingPreset = true);
    try {
      final db = Get.find<DatabaseService>();
      final authService = Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;
      final currentUserId = authService?.currentUser?.uid;
      final now = DateTime.now();

      final ClinicalAction action;
      if (category == ActionCategory.laboratory) {
        action = LabActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          planId: '',
          requestedById: currentUserId,
          createdAt: now,
          updatedAt: now,
          priority: ActionPriority.stat,
          tests: [title],
          clinicalNotes: instruction,
        );
      } else if (category == ActionCategory.medication) {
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
          medication: drug ?? title,
          // One dose now: 'STAT' is a single dose, where 'Once' was read as
          // once a day, until discontinued, of "Stat mg".
          dose: dose!,
          route: route ?? 'IV',
          frequency: 'STAT',
          // How it is given, not why: it used to be filed as the indication.
          instructions: [instruction, ?injuryNote].join(' '),
          therapyCategory: TherapyCategory.medication,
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
          bodySite: title,
          clinicalIndication: instruction,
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
          if (tranexamicAcid)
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

      AppToast.snackbar(
        'Order Placed',
        'Stat order "$title" recorded successfully',
        backgroundColor: const Color(0xFF10B981),
        colorText: Colors.white,
      );
    } catch (e) {
      AppToast.snackbar(
        'Order Error',
        'Failed to log stat order: $e',
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    } finally {
      if (mounted) setState(() => _isOrderingPreset = false);
    }
  }

  Future<void> _setDisposition(EncounterDisposition disposition, String label) async {
    if (_isUpdatingDisposition) return;
    // A closed visit is read-only; reverting the discharge reopens it.
    if (widget.encounter.isClosed) {
      AppToast.warning(
        'This visit is closed',
        'Revert the discharge to change its disposition.',
      );
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(LucideIcons.arrowRightCircle, color: AppTheme.action),
            const SizedBox(width: 8),
            Text('Set Disposition: $label'),
          ],
        ),
        content: Text(
          'Confirm casualty disposition for ${widget.encounter.casualtyTag ?? widget.patient.name}:\n\nDestination: $label\n\nThis will update the casualty tracking board and chart status.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.action,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirm Disposition'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _isUpdatingDisposition = true);
    try {
      final patientCtrl = Get.find<PatientController>();
      final updated = widget.encounter.copyWith(
        disposition: disposition,
        dischargeDateTime: disposition == EncounterDisposition.dischargeHome ||
                disposition == EncounterDisposition.deceased
            ? DateTime.now()
            : null,
      );
      await patientCtrl.updateEncounter(updated, before: widget.encounter);

      AppToast.snackbar(
        'Disposition Updated',
        'Casualty destination set to "$label"',
        backgroundColor: const Color(0xFF10B981),
        colorText: Colors.white,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update disposition: $e',
        backgroundColor: Colors.red,
        colorText: Colors.white,
      );
    } finally {
      if (mounted) setState(() => _isUpdatingDisposition = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── 1. FAST DISPOSITION ROUTING CARDS ──
              _buildFastDispositionSection(theme, isDark),
              const SizedBox(height: 20),

              // ── 2. STAT MCI ORDER BUNDLES (ONE-TAP PRESETS) ──
              if (_canOrder) ...[
                _buildStatPresetsSection(theme, isDark),
                const SizedBox(height: 20),
              ],

              // ── 3. ACTIVE ENCOUNTER ORDERS & WORKLIST ──
              _buildActiveOrdersSection(theme, isDark),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFastDispositionSection(ThemeData theme, bool isDark) {
    final currentDisp = widget.encounter.disposition;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      padding: const EdgeInsets.all(16),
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
                      color: AppTheme.action.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(LucideIcons.doorOpen, color: AppTheme.action, size: 18),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Rapid Disposition & Casualty Routing',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              if (currentDisp != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF10B981)),
                  ),
                  child: Text(
                    'CURRENT: ${currentDisp.displayName.toUpperCase()}',
                    style: const TextStyle(
                      color: Color(0xFF059669),
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 700;
              final buttons = [
                _dispositionCard(
                  title: 'Operating Theater (OR)',
                  subtitle: 'Immediate Surgical Resuscitation',
                  icon: LucideIcons.scissors,
                  color: const Color(0xFFDC2626),
                  isActive: currentDisp == EncounterDisposition.inpatientAdmission,
                  onTap: () => _setDisposition(
                    EncounterDisposition.inpatientAdmission,
                    'Operating Theater (OR)',
                  ),
                ),
                _dispositionCard(
                  title: 'Trauma Resus / ICU',
                  subtitle: 'Critical Intensive Monitoring',
                  icon: LucideIcons.shieldAlert,
                  color: const Color(0xFFEA580C),
                  isActive: currentDisp == EncounterDisposition.internalTransfer,
                  onTap: () => _setDisposition(
                    EncounterDisposition.internalTransfer,
                    'Trauma Resus / ICU',
                  ),
                ),
                _dispositionCard(
                  title: 'Inpatient Ward',
                  subtitle: 'Step-Down Hospital Bed',
                  icon: LucideIcons.hotel,
                  color: const Color(0xFF3B82F6),
                  isActive: currentDisp == EncounterDisposition.inpatientAdmission,
                  onTap: () => _setDisposition(
                    EncounterDisposition.inpatientAdmission,
                    'Inpatient Ward',
                  ),
                ),
                _dispositionCard(
                  title: 'Minor Care / Discharge',
                  subtitle: 'Outpatient / Walking Wounded',
                  icon: LucideIcons.checkCircle,
                  color: const Color(0xFF10B981),
                  isActive: currentDisp == EncounterDisposition.dischargeHome,
                  onTap: () => _setDisposition(
                    EncounterDisposition.dischargeHome,
                    'Discharge Home / Minor Care',
                  ),
                ),
                _dispositionCard(
                  title: 'Morgue / Deceased',
                  subtitle: 'Expectant / Black Tag Protocol',
                  icon: LucideIcons.heartCrack,
                  color: const Color(0xFF475569),
                  isActive: currentDisp == EncounterDisposition.deceased,
                  onTap: () => _setDisposition(
                    EncounterDisposition.deceased,
                    'Morgue / Deceased',
                  ),
                ),
              ];

              if (isWide) {
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: buttons
                      .map((b) => SizedBox(width: (constraints.maxWidth - 24) / 3, child: b))
                      .toList(),
                );
              } else {
                return Column(
                  children: buttons
                      .map((b) => Padding(padding: const EdgeInsets.only(bottom: 8), child: b))
                      .toList(),
                );
              }
            },
          ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              icon: const Icon(LucideIcons.fileCheck, size: 14),
              label: const Text('Open Detailed Discharge & Transfer Dialog'),
              onPressed: () => DischargeEncounterDialog.begin(
                context,
                encounter: widget.encounter,
                patient: widget.patient,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _dispositionCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: _isUpdatingDisposition ? null : onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isActive ? color.withValues(alpha: 0.15) : color.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isActive ? color : color.withValues(alpha: 0.3),
            width: isActive ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                ],
              ),
            ),
            if (isActive)
              Icon(LucideIcons.check, color: color, size: 16)
            else
              Icon(LucideIcons.chevronRight, color: color.withValues(alpha: 0.5), size: 16),
          ],
        ),
      ),
    );
  }

  Widget _buildStatPresetsSection(ThemeData theme, bool isDark) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      padding: const EdgeInsets.all(16),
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
                      color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(LucideIcons.zap, color: Color(0xFFDC2626), size: 18),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Stat MCI Order Presets (One-Tap)',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              ElevatedButton.icon(
                icon: const Icon(LucideIcons.plus, size: 14),
                label: const Text('Custom Order Form'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.action,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                ),
                onPressed: () => ClinicalPlanFormView.openOrders(
                  context,
                  encounterId: widget.encounter.id,
                  encounter: widget.encounter,
                  patient: widget.patient,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Group 1: Blood & Resuscitation
          const Text(
            'TRANSFUSION & FLUIDS',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _presetChip(
                label: 'MTP Protocol (1:1:1)',
                color: const Color(0xFFDC2626),
                onTap: () => _orderFluid('Massive Transfusion Protocol', StatFluid.massiveTransfusion),
              ),
              _presetChip(
                label: '2 Units O-Negative PRBCs',
                color: const Color(0xFFDC2626),
                onTap: () => _orderFluid('Emergency Blood (2u O-Neg)', StatFluid.emergencyONeg),
              ),
              _presetChip(
                label: '1L Warm Normal Saline / Plasmalyte',
                color: const Color(0xFF2563EB),
                onTap: () => _orderFluid('IV Resuscitation Fluids', StatFluid.salineBolus),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Group 2: Critical Meds
          const Text(
            'TRAUMA MEDICATIONS',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _presetChip(
                label: 'TXA 1g IV (Tranexamic Acid)',
                color: const Color(0xFFD97706),
                onTap: () => _orderPreset(
                  title: 'Tranexamic Acid 1g IV',
                  category: ActionCategory.medication,
                  drug: 'Tranexamic acid',
                  tranexamicAcid: true,
                  dose: '1 g',
                  route: 'IV',
                  instruction: 'Tranexamic Acid 1g IV in 100ml NS over 10 minutes stat',
                ),
              ),
              _presetChip(
                label: 'Cefazolin 2g IV (Open Trauma)',
                color: const Color(0xFF0D9488),
                onTap: () => _orderPreset(
                  title: 'Cefazolin 2g IV',
                  category: ActionCategory.medication,
                  drug: 'Cefazolin',
                  kind: StatPresetKind.firstDose,
                  dose: '2 g',
                  route: 'IV',
                  instruction: 'Cefazolin 2g IV push stat for open fracture / wound prophylaxis',
                ),
              ),
              _presetChip(
                // It places morphine: the label used to offer ketamine too.
                label: 'Morphine 5mg IV',
                color: const Color(0xFF7C3AED),
                onTap: () => _orderPreset(
                  title: 'Morphine 5mg IV',
                  category: ActionCategory.medication,
                  drug: 'Morphine',
                  dose: '5 mg',
                  route: 'IV',
                  instruction: 'Morphine 5mg IV slow push stat for severe trauma pain',
                ),
              ),
              _presetChip(
                label: 'Tetanus Toxoid 0.5ml IM',
                color: const Color(0xFF0D9488),
                onTap: () => _orderPreset(
                  title: 'Tetanus Toxoid',
                  category: ActionCategory.medication,
                  drug: 'Tetanus toxoid',
                  kind: StatPresetKind.tetanus,
                  dose: '0.5 mL',
                  route: 'IM',
                  instruction: 'Tetanus Toxoid 0.5ml IM stat',
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Group 3: Trauma Diagnostics
          const Text(
            'STAT TRAUMA DIAGNOSTICS',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 0.8, color: Colors.grey),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _presetChip(
                label: 'eFAST Ultrasound Scan',
                color: const Color(0xFF0284C7),
                onTap: () => _orderPreset(
                  title: 'eFAST Ultrasound',
                  category: ActionCategory.radiology,
                  instruction: 'Bedside Extended FAST ultrasound for pericardial, pleural, and peritoneal fluid',
                ),
              ),
              _presetChip(
                label: 'Portable Trauma CXR',
                color: const Color(0xFF0284C7),
                onTap: () => _orderPreset(
                  title: 'Portable Chest X-Ray',
                  category: ActionCategory.radiology,
                  instruction: 'Portable Trauma Chest X-Ray stat (rule out hemothorax/pneumothorax)',
                ),
              ),
              _presetChip(
                label: 'Pelvis AP X-Ray',
                color: const Color(0xFF0284C7),
                onTap: () => _orderPreset(
                  title: 'Pelvis AP X-Ray',
                  category: ActionCategory.radiology,
                  instruction: 'Pelvis AP portable radiograph stat',
                ),
              ),
              _presetChip(
                label: 'Stat Blood Gas / Hemoglobin / Type & Screen',
                color: const Color(0xFF0284C7),
                onTap: () => _orderPreset(
                  title: 'Stat Trauma Blood Panel',
                  category: ActionCategory.laboratory,
                  instruction: 'Stat Venous Blood Gas, Bedside Hemoglobin, Lactate, and Blood Type & Crossmatch',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _presetChip({
    required String label,
    required Color color,
    required VoidCallback onTap,
  }) {
    return ActionChip(
      avatar: Icon(LucideIcons.zap, size: 14, color: color),
      label: Text(label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
      backgroundColor: color.withValues(alpha: 0.08),
      side: BorderSide(color: color.withValues(alpha: 0.5)),
      onPressed: _isOrderingPreset ? null : onTap,
    );
  }

  Widget _buildActiveOrdersSection(ThemeData theme, bool isDark) {
    final activeActions = widget.actions;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Icon(LucideIcons.clipboardList, color: Color(0xFF10B981), size: 18),
              ),
              const SizedBox(width: 8),
              Text(
                'Active Orders & Interventions (${activeActions.length})',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (activeActions.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 24),
              alignment: Alignment.center,
              child: Text(
                'No orders placed yet for this casualty.\nTap any stat preset above or click "Custom Order Form".',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: Colors.grey, height: 1.5),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: activeActions.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (context, idx) {
                final action = activeActions[idx];
                final isCompleted = action.status.toLowerCase() == 'completed';

                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? Colors.green.withValues(alpha: 0.1)
                          : Colors.amber.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      isCompleted ? LucideIcons.check : LucideIcons.clock,
                      color: isCompleted ? Colors.green : Colors.amber.shade800,
                      size: 16,
                    ),
                  ),
                  title: Text(
                    action.description ?? action.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      decoration: isCompleted ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  subtitle: Text(
                    'Category: ${action.actionCategory.displayName} • Priority: ${action.priority.displayName.toUpperCase()} • ${action.createdAt.toString().substring(11, 16)}',
                    style: const TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  trailing: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: isCompleted
                          ? Colors.green.withValues(alpha: 0.1)
                          : Colors.amber.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text(
                      action.status.toUpperCase(),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: isCompleted ? Colors.green.shade800 : Colors.amber.shade900,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
