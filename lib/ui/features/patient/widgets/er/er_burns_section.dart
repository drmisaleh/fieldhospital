import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/burn_tbsa.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/detailed_injury_map.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../allergy_plan_gate.dart';

/// The ER Burns section: provides rapid %TBSA assessment and the Parkland
/// resuscitation formula calculator for acute emergency burn management.
class ErBurnsSection extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  const ErBurnsSection({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
  });

  @override
  State<ErBurnsSection> createState() => _ErBurnsSectionState();
}

class _ErBurnsSectionState extends State<ErBurnsSection> {
  late List<AnatomicalInjury> _injuries;
  bool _saving = false;
  bool _dirty = false;
  bool _showMap = true;
  double _patientWeightKg = 70.0;
  bool _orderingFluids = false;

  @override
  void initState() {
    super.initState();
    _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
  }

  @override
  void didUpdateWidget(covariant ErBurnsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id) {
      setState(() {
        _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
        _dirty = false;
      });
    }
  }

  Future<void> _saveInjuries() async {
    if (!Get.isRegistered<DatabaseService>()) return;
    setState(() => _saving = true);
    try {
      await Get.find<DatabaseService>().setEncounterAnatomicalInjuries(
        widget.encounter.id,
        _injuries,
      );
      if (mounted) {
        setState(() => _dirty = false);
        AppToast.snackbar(
          'Burns Saved',
          'Updated %TBSA mapping',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _orderParklandFluids(double total24h, double first8hRate) async {
    if (_orderingFluids) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.flame, color: Color(0xFFEA580C)),
            SizedBox(width: 8),
            Text('Confirm Parkland Resuscitation'),
          ],
        ),
        content: Text(
          'Place STAT fluid resuscitation order:\n\n'
          '• Ringer\'s Lactate IV Infusion\n'
          '• 24-Hour Total: ${total24h.toStringAsFixed(0)} mL\n'
          '• Initial 8 Hours: ${(total24h / 2).toStringAsFixed(0)} mL @ ${first8hRate.toStringAsFixed(0)} mL/hr STAT\n'
          '• Next 16 Hours: ${(total24h / 2).toStringAsFixed(0)} mL @ ${(first8hRate / 2).toStringAsFixed(0)} mL/hr\n\n'
          'Patient: ${widget.patient.name} (${_patientWeightKg.toStringAsFixed(0)} kg)',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEA580C),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Place Fluid Order'),
          ),
        ],
      ),
    );

    if (confirm != true) return;

    setState(() => _orderingFluids = true);
    try {
      final db = Get.find<DatabaseService>();
      final auth = Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;
      final currentUserId = auth?.currentUser?.uid;
      final now = DateTime.now();

      final plan = ClinicalPlan(
        id: '',
        patientId: widget.patient.id,
        encounterId: widget.encounter.id,
        title: 'Parkland Burn Resuscitation Order',
        planType: PlanType.initialManagement,
        summary: 'Parkland formula fluid resuscitation: Total 24h ${total24h.toStringAsFixed(0)} mL Ringer\'s Lactate.',
        createdById: currentUserId,
        createdAt: now,
        updatedAt: now,
        status: PlanStatus.active,
      );

      final action = MedicationActionOrder(
        id: '',
        patientId: widget.patient.id,
        encounterId: widget.encounter.id,
        planId: '',
        orderType: 'start',
        medication: 'Ringer\'s Lactate (Parkland Resuscitation)',
        dose: '${total24h.toStringAsFixed(0)} mL (1st 8h: ${(total24h / 2).toStringAsFixed(0)} mL @ ${first8hRate.toStringAsFixed(0)} mL/hr IV STAT)',
        route: 'Intravenous',
        frequency: 'Continuous Infusion',
        indication: 'Severe Burn Resuscitation (Parkland Formula)',
        therapyCategory: TherapyCategory.medication,
        requestedById: currentUserId,
        createdAt: now,
        updatedAt: now,
        priority: ActionPriority.stat,
        status: 'active',
      );

      // Checks every new drug against the allergy record first; null when
      // the clinician chose not to go ahead, and nothing was saved.
      final saved = await submitClinicalPlanWithAllergyGate(
        context,
        db: db,
        plan: plan,
        actions: [action],
      );
      if (saved == null) return;

      if (mounted) {
        AppToast.snackbar(
          'Order Placed',
          'Parkland resuscitation order issued successfully',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Order Failed',
          'Failed to issue fluid order: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _orderingFluids = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final band = MciAgeBand.forAge(widget.patient.age);
    final tbsa = BurnTbsa.percentOf(_injuries);

    // Parkland Formula: 4 mL * kg * %TBSA
    final total24h = (4.0 * _patientWeightKg * tbsa).clamp(0.0, 30000.0);
    final first8hRate = total24h > 0 ? (total24h / 2.0) / 8.0 : 0.0;
    final next16hRate = total24h > 0 ? (total24h / 2.0) / 16.0 : 0.0;

    return Card(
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
                    color: const Color(0xFFEA580C).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    LucideIcons.flame,
                    color: Color(0xFFEA580C),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Text(
                            'Burns & Fluid Resuscitation',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: tbsa > 0
                                  ? const Color(0xFFEA580C)
                                  : Colors.grey.shade400,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '${tbsa.toStringAsFixed(1)}% TBSA',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Rule of Nines mapping & Parkland IV fluid protocol',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_dirty && widget.canEdit)
                  ElevatedButton.icon(
                    onPressed: _saving ? null : _saveInjuries,
                    icon: _saving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(LucideIcons.save, size: 14),
                    label: const Text('Save'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFEA580C),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // Parkland Calculator Banner
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFEA580C).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFFEA580C).withValues(alpha: 0.3),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(LucideIcons.calculator, size: 16, color: Color(0xFFEA580C)),
                          SizedBox(width: 6),
                          Text(
                            'Parkland Fluid Protocol',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: Color(0xFFEA580C),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const Text('Weight: ', style: TextStyle(fontSize: 12)),
                          SizedBox(
                            width: 60,
                            height: 28,
                            child: TextFormField(
                              initialValue: _patientWeightKg.toStringAsFixed(0),
                              keyboardType: TextInputType.number,
                              style: const TextStyle(fontSize: 12),
                              decoration: const InputDecoration(
                                suffixText: 'kg',
                                isDense: true,
                                contentPadding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                border: OutlineInputBorder(),
                              ),
                              onChanged: (val) {
                                final parsed = double.tryParse(val);
                                if (parsed != null && parsed > 0) {
                                  setState(() => _patientWeightKg = parsed);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Total 24h Fluids', style: TextStyle(fontSize: 11, color: Colors.grey)),
                            Text(
                              '${total24h.toStringAsFixed(0)} mL',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            const Text('4 mL × kg × %TBSA', style: TextStyle(fontSize: 10, color: Colors.grey)),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('First 8 Hours', style: TextStyle(fontSize: 11, color: Colors.grey)),
                            Text(
                              '${first8hRate.toStringAsFixed(0)} mL/hr',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFFEA580C)),
                            ),
                            Text('50% vol (${(total24h / 2).toStringAsFixed(0)} mL)', style: const TextStyle(fontSize: 10, color: Colors.grey)),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Next 16 Hours', style: TextStyle(fontSize: 11, color: Colors.grey)),
                            Text(
                              '${next16hRate.toStringAsFixed(0)} mL/hr',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            ),
                            Text('50% vol (${(total24h / 2).toStringAsFixed(0)} mL)', style: const TextStyle(fontSize: 10, color: Colors.grey)),
                          ],
                        ),
                      ),
                      if (tbsa >= 10 && widget.canEdit)
                        ElevatedButton.icon(
                          onPressed: _orderingFluids
                              ? null
                              : () => _orderParklandFluids(total24h, first8hRate),
                          icon: const Icon(LucideIcons.droplet, size: 14),
                          label: const Text('Order IV RL'),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFFEA580C),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            textStyle: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Map Toggle
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Rule of Nines Shading Map',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.grey.shade300 : Colors.grey.shade700,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _showMap = !_showMap),
                  icon: Icon(_showMap ? LucideIcons.chevronUp : LucideIcons.chevronDown, size: 16),
                  label: Text(_showMap ? 'Hide Map' : 'Show Map'),
                ),
              ],
            ),

            if (_showMap)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 380),
                child: DetailedInjuryMap(
                  initialInjuries: _injuries,
                  ageBand: band,
                  onChanged: (list) => setState(() {
                    _injuries = list;
                    _dirty = true;
                  }),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
