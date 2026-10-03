import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/clinical_plan_form_view.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../data/models/preset_dose_guard.dart';
import '../allergy_plan_gate.dart';
import '../preset_dose_check.dart';
import '../../../../../app/theme/app_theme.dart';

class OpdOrderPreset {
  final String title;
  final String subtitle;
  final ActionCategory category;
  final String group; // 'Antibiotics', 'Analgesics', 'GI', 'Supplements', 'Labs', 'Imaging'
  final Color color;
  final IconData icon;

  /// A drug's name, dose, route, frequency and course, as the order takes
  /// them. A drug without a dose here - an as-needed one, whose interval and
  /// daily limit a preset cannot carry - opens the order form instead.
  final String? drug;
  final String? dose;
  final String? route;
  final String? frequency;
  final String? duration;

  /// Why it is given, when the preset says (an as-needed drug's reason).
  final String? indication;

  /// Who must not have the fixed dose: see [adultPresetRefusal].
  final Set<PresetCaution> cautions;

  const OpdOrderPreset({
    required this.title,
    required this.subtitle,
    required this.category,
    required this.group,
    required this.color,
    required this.icon,
    this.drug,
    this.dose,
    this.route,
    this.frequency,
    this.duration,
    this.indication,
    this.cautions = const {},
  });
}

/// OPD Prescriptions & Orders Panel: Provides rapid 1-tap outpatient prescriptions
/// and diagnostic orders, alongside a live order tracker for the visit.
class OpdPrescriptionsOrdersPanel extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<ClinicalAction> actions;
  final bool canEdit;

  const OpdPrescriptionsOrdersPanel({
    super.key,
    required this.encounter,
    required this.patient,
    required this.actions,
    this.canEdit = true,
  });

  @override
  State<OpdPrescriptionsOrdersPanel> createState() => _OpdPrescriptionsOrdersPanelState();
}

class _OpdPrescriptionsOrdersPanelState extends State<OpdPrescriptionsOrdersPanel> {
  String _selectedGroup = 'All';
  bool _isPlacingOrder = false;

  /// Placing an order needs create_clinical_plan, as place_orders does (the
  /// actions policies): editing the encounter is not enough. The buttons
  /// were shown to the ward, whose taps came back as a policy error. The
  /// ward gives a verbal order from the Orders tab instead.
  bool get _canOrder =>
      widget.canEdit &&
      Get.isRegistered<AuthController>() &&
      Get.find<AuthController>().can(AppPermissions.createClinicalPlan);

  static const List<OpdOrderPreset> _presets = [
    // Oral Antibiotics
    OpdOrderPreset(
      title: 'Amoxicillin 500mg',
      subtitle: 'PO TDS x 5 days (15 caps)',
      category: ActionCategory.medication,
      group: 'Antibiotics',
      color: Color(0xFF0D9488),
      icon: LucideIcons.pill,
      drug: 'Amoxicillin',
      dose: '500 mg',
      route: 'PO',
      frequency: 'TID',
      duration: '5 days',
    ),
    OpdOrderPreset(
      title: 'Ciprofloxacin 500mg',
      subtitle: 'PO BD x 5 days (10 tabs)',
      category: ActionCategory.medication,
      group: 'Antibiotics',
      color: Color(0xFF0D9488),
      icon: LucideIcons.pill,
      drug: 'Ciprofloxacin',
      cautions: {PresetCaution.notInPregnancy},
      dose: '500 mg',
      route: 'PO',
      frequency: 'BID',
      duration: '5 days',
    ),
    OpdOrderPreset(
      title: 'Doxycycline 100mg',
      subtitle: 'PO BD x 7 days (14 caps)',
      category: ActionCategory.medication,
      group: 'Antibiotics',
      color: Color(0xFF0D9488),
      icon: LucideIcons.pill,
      drug: 'Doxycycline',
      cautions: {PresetCaution.notInPregnancy},
      dose: '100 mg',
      route: 'PO',
      frequency: 'BID',
      duration: '7 days',
    ),

    // Analgesics
    OpdOrderPreset(
      title: 'Paracetamol 1000mg',
      subtitle: 'PO QDS PRN x 5 days (20 tabs)',
      category: ActionCategory.medication,
      group: 'Analgesics',
      color: Color(0xFF2563EB),
      icon: LucideIcons.tablets,
    ),
    OpdOrderPreset(
      title: 'Ibuprofen 400mg',
      subtitle: 'PO TDS with food x 5 days (15 tabs)',
      category: ActionCategory.medication,
      group: 'Analgesics',
      color: Color(0xFF2563EB),
      icon: LucideIcons.tablets,
      drug: 'Ibuprofen',
      dose: '400 mg',
      route: 'PO',
      frequency: 'TID',
      duration: '5 days',
    ),

    // GI & Rehydration
    OpdOrderPreset(
      title: 'Omeprazole 20mg',
      subtitle: 'PO OD before breakfast x 14 days',
      category: ActionCategory.medication,
      group: 'GI',
      color: Color(0xFFEA580C),
      icon: LucideIcons.shield,
      drug: 'Omeprazole',
      dose: '20 mg',
      route: 'PO',
      frequency: 'QD',
      duration: '14 days',
    ),
    OpdOrderPreset(
      title: 'Oral Rehydration Salts (ORS)',
      subtitle: '1 sachet in 1L water PO PRN (4 pkts)',
      category: ActionCategory.medication,
      group: 'GI',
      color: Color(0xFFEA580C),
      icon: LucideIcons.droplets,
      drug: 'Oral rehydration salts',
      dose: '1 sachet',
      route: 'PO',
      // As much and as often as needed: 'PRN' put four hours between
      // sachets, and the chart refused the next after a loose stool.
      frequency: 'AD LIB',
      indication: 'After each loose stool',
    ),

    // Supplements & ANC
    OpdOrderPreset(
      title: 'Ferrous Sulfate + Folic Acid',
      subtitle: '200mg/0.4mg PO OD x 30 days',
      category: ActionCategory.medication,
      group: 'Supplements',
      color: Color(0xFFEC4899),
      icon: LucideIcons.heartHandshake,
      drug: 'Ferrous sulfate + folic acid',
      dose: '1 tablet',
      route: 'PO',
      frequency: 'QD',
      duration: '30 days',
    ),
    OpdOrderPreset(
      title: 'Multivitamins Tablet',
      subtitle: 'PO OD x 30 days (30 tabs)',
      category: ActionCategory.medication,
      group: 'Supplements',
      color: Color(0xFFEC4899),
      icon: LucideIcons.sun,
      drug: 'Multivitamins',
      dose: '1 tablet',
      route: 'PO',
      frequency: 'QD',
      duration: '30 days',
    ),

    // Outpatient Labs
    OpdOrderPreset(
      title: 'Full Blood Count (CBC)',
      subtitle: 'Hematology routine workup',
      category: ActionCategory.laboratory,
      group: 'Labs',
      color: Color(0xFF7C3AED),
      icon: LucideIcons.testTubes,
    ),
    OpdOrderPreset(
      title: 'Urinalysis / Dipstick',
      subtitle: 'Routine urine screening',
      category: ActionCategory.laboratory,
      group: 'Labs',
      color: Color(0xFF7C3AED),
      icon: LucideIcons.flaskConical,
    ),
    OpdOrderPreset(
      title: 'Malaria RDT',
      subtitle: 'Rapid blood smear/antigen',
      category: ActionCategory.laboratory,
      group: 'Labs',
      color: Color(0xFF7C3AED),
      icon: LucideIcons.microscope,
    ),

    // Outpatient Imaging
    OpdOrderPreset(
      title: 'Chest X-Ray (PA View)',
      subtitle: 'Outpatient diagnostic radiology',
      category: ActionCategory.radiology,
      group: 'Imaging',
      color: Color(0xFF475569),
      icon: LucideIcons.fileImage,
    ),
    OpdOrderPreset(
      title: 'Pelvic / Obstetric US',
      subtitle: 'Outpatient ultrasound evaluation',
      category: ActionCategory.radiology,
      group: 'Imaging',
      color: Color(0xFF475569),
      icon: LucideIcons.scanLine,
    ),
  ];

  Future<void> _orderPreset(OpdOrderPreset preset) async {
    if (!Get.isRegistered<DatabaseService>()) return;
    // One tap, one order: a second tap while the first is saving is not
    // another prescription.
    if (_isPlacingOrder) return;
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
    // A fixed adult dose, for an adult; doxycycline and ciprofloxacin not
    // while pregnancy is possible.
    if (preset.category == ActionCategory.medication &&
        !presetDoseAllowed(
          context,
          patient: widget.patient,
          encounter: widget.encounter,
          drug: preset.drug ?? preset.title,
          cautions: preset.cautions,
        )) {
      return;
    }
    setState(() => _isPlacingOrder = true);

    try {
      final db = Get.find<DatabaseService>();
      final auth = Get.find<AuthController>();
      final now = DateTime.now();

      final currentUserId = auth.user.value?.uid ?? 'clinic_doctor';
      final currentUserName = auth.user.value?.name ?? 'Clinic Doctor';

      final ClinicalAction action;
      if (preset.category == ActionCategory.medication) {
        // An outpatient's medicine goes home with them: a prescription the
        // pharmacy supplies, not doses charted here.
        final regimen = MedicationActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          planId: '',
          requestedBy: currentUserName,
          requestedById: currentUserId,
          createdAt: now,
          updatedAt: now,
          priority: ActionPriority.routine,
          orderType: 'start',
          // The preset's own dose, frequency and course: the subtitle used
          // to be taken for the dose ("PO" of "TDS x 5 days"), once a day,
          // until discontinued.
          medication: preset.drug ?? preset.title,
          dose: preset.dose!,
          frequency: preset.frequency ?? 'QD',
          duration: preset.duration,
          route: preset.route ?? 'PO',
          // The regimen in words is how it is taken, not why: it used to be
          // filed as the indication.
          indication: preset.indication,
          instructions: preset.subtitle,
          therapyCategory: TherapyCategory.medication,
          status: 'active',
        );
        action = MedicationActionOrder.fromMedicationOrder(
          regimen.toMedicationOrder().copyWith(
            orderKind: MedicationOrderKind.prescription,
            supplySource: PrescriptionSupply.pharmacy,
          ),
          requestedBy: currentUserName,
          requestedById: currentUserId,
        );
      } else if (preset.category == ActionCategory.laboratory) {
        action = LabActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          planId: '',
          requestedBy: currentUserName,
          requestedById: currentUserId,
          createdAt: now,
          updatedAt: now,
          priority: ActionPriority.routine,
          tests: [preset.title],
          clinicalNotes: preset.subtitle,
        );
      } else {
        action = RadiologyActionOrder(
          id: '',
          patientId: widget.patient.id,
          encounterId: widget.encounter.id,
          planId: '',
          requestedBy: currentUserName,
          requestedById: currentUserId,
          createdAt: now,
          updatedAt: now,
          priority: ActionPriority.routine,
          modality: 'Radiology',
          bodySite: preset.title,
          clinicalIndication: preset.subtitle,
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
        actions: [action],
      );
      if (saved == null) return;

      if (mounted) {
        AppToast.snackbar(
          'Order Placed',
          '${preset.title} added to outpatient chart',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar('Order Error', 'Failed to place order: $e', backgroundColor: Colors.red, colorText: Colors.white);
      }
    } finally {
      if (mounted) setState(() => _isPlacingOrder = false);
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
        AppToast.snackbar('Dispensed / Completed', '${action.title} marked complete', backgroundColor: const Color(0xFF10B981), colorText: Colors.white);
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar('Error', 'Could not update status: $e', backgroundColor: Colors.red, colorText: Colors.white);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final filteredPresets = _selectedGroup == 'All'
        ? _presets
        : _presets.where((p) => p.group == _selectedGroup).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Presets Card
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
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
                    const Row(
                      children: [
                        Icon(LucideIcons.pill, size: 18, color: Color(0xFF0D9488)),
                        SizedBox(width: 8),
                        Text(
                          'Outpatient Prescriptions & Orders',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                        ),
                      ],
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
                        icon: const Icon(LucideIcons.plus, size: 13),
                        label: const Text('Custom Order'),
                        style: OutlinedButton.styleFrom(visualDensity: VisualDensity.compact, textStyle: const TextStyle(fontSize: 11)),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // Category Filter Pills
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: ['All', 'Antibiotics', 'Analgesics', 'GI', 'Supplements', 'Labs', 'Imaging'].map((grp) {
                      final isSelected = _selectedGroup == grp;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(grp, style: const TextStyle(fontSize: 11)),
                          selected: isSelected,
                          onSelected: (_) => setState(() => _selectedGroup = grp),
                          visualDensity: VisualDensity.compact,
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),

                // Presets Grid
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: filteredPresets.map((preset) {
                    return InkWell(
                      onTap: _canOrder && !_isPlacingOrder ? () => _orderPreset(preset) : null,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: preset.color.withValues(alpha: 0.08),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: preset.color.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(preset.icon, size: 14, color: preset.color),
                            const SizedBox(width: 6),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(preset.title, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: preset.color)),
                                Text(preset.subtitle, style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                              ],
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
        const SizedBox(height: 14),

        // Live Encounter Orders Tracker
        Card(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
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
                        const Icon(LucideIcons.listOrdered, size: 16, color: AppTheme.action),
                        const SizedBox(width: 8),
                        Text(
                          'Clinic Orders & Prescriptions (${widget.actions.length})',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    Text(
                      '${widget.actions.where((a) => a.isCompleted).length} Dispensed / Completed',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                if (widget.actions.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    child: Center(
                      child: Text(
                        'No prescriptions or investigations ordered yet for this visit',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade500),
                      ),
                    ),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: widget.actions.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, idx) {
                      final act = widget.actions[idx];
                      final isDone = act.isCompleted;

                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: isDone
                                    ? const Color(0xFF10B981).withValues(alpha: 0.1)
                                    : const Color(0xFF2563EB).withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                isDone ? LucideIcons.check : LucideIcons.clock,
                                size: 14,
                                color: isDone ? const Color(0xFF10B981) : const Color(0xFF2563EB),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    act.title,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      decoration: isDone ? TextDecoration.lineThrough : null,
                                      color: isDone ? Colors.grey : null,
                                    ),
                                  ),
                                  if (act.description != null && act.description!.isNotEmpty)
                                    Text(
                                      act.description!,
                                      style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                                    ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: isDone
                                    ? const Color(0xFF10B981).withValues(alpha: 0.1)
                                    : const Color(0xFFF59E0B).withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isDone ? 'COMPLETED' : 'ORDERED',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: isDone ? const Color(0xFF10B981) : const Color(0xFFF59E0B),
                                ),
                              ),
                            ),
                            // A standing order is discontinued, never done.
                            if (!isDone && widget.canEdit && !isStandingOrder(act)) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                icon: const Icon(LucideIcons.checkCircle2, size: 18, color: Color(0xFF10B981)),
                                tooltip: 'Mark Dispensed / Done',
                                onPressed: () => _completeAction(act),
                              ),
                            ],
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
