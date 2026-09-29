import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/anatomical_injury_selector.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../app/theme/app_theme.dart';

/// The ER Trauma section: handles ATLS `<C>ABCDE` primary resuscitation survey
/// and anatomical injury localization for acute trauma patients.
class ErTraumaSection extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final bool canEdit;

  const ErTraumaSection({
    super.key,
    required this.encounter,
    required this.patient,
    this.canEdit = true,
  });

  @override
  State<ErTraumaSection> createState() => _ErTraumaSectionState();
}

class _ErTraumaSectionState extends State<ErTraumaSection> {
  // ATLS <C>ABCDE status states
  String _hemorrhage = 'Controlled';
  String _airway = 'Patent';
  String _breathing = 'Normal';
  String _circulation = 'Pulse Palpable';
  String _disability = 'Alert (A)';
  String _exposure = 'Normothermic';

  late List<AnatomicalInjury> _injuries;
  bool _isSavingInjuries = false;
  bool _showInjurySelector = true;
  bool _isDirty = false;

  static const List<String> _hemorrhageOptions = [
    'Controlled',
    'Active Bleeding',
    'Tourniquet Applied',
    'Pressure Dressing',
  ];

  static const List<String> _airwayOptions = [
    'Patent',
    'Stridor / Compromised',
    'Obstructed',
    'Intubated / SGA',
  ];

  static const List<String> _breathingOptions = [
    'Normal',
    'Tachypneic',
    'Tension Pneumothorax',
    'Open Chest Wound',
    'BVM Assisted',
  ];

  static const List<String> _circulationOptions = [
    'Pulse Palpable',
    'Weak / Thready',
    'Absent Central',
    'Shock Index > 1.0',
  ];

  static const List<String> _disabilityOptions = [
    'Alert (A)',
    'Voice (V)',
    'Pain (P)',
    'Unresponsive (U)',
  ];

  static const List<String> _exposureOptions = [
    'Normothermic',
    'Hypothermic',
    'Active Warming On',
  ];

  @override
  void initState() {
    super.initState();
    _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
  }

  @override
  void didUpdateWidget(covariant ErTraumaSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id) {
      setState(() {
        _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
        _isDirty = false;
      });
    }
  }

  Future<void> _saveInjuries() async {
    if (!Get.isRegistered<DatabaseService>()) return;
    setState(() => _isSavingInjuries = true);
    try {
      await Get.find<DatabaseService>().setEncounterAnatomicalInjuries(
        widget.encounter.id,
        _injuries,
      );
      if (mounted) {
        setState(() => _isDirty = false);
        AppToast.snackbar(
          'Injuries Saved',
          '${_injuries.length} trauma injuries updated',
          backgroundColor: const Color(0xFF10B981),
          colorText: Colors.white,
        );
      }
    } catch (e) {
      if (mounted) {
        AppToast.snackbar(
          'Save Failed',
          'Could not save injuries: $e',
          backgroundColor: Colors.red,
          colorText: Colors.white,
        );
      }
    } finally {
      if (mounted) setState(() => _isSavingInjuries = false);
    }
  }

  Widget _buildSurveyPill({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onChanged,
    required Color activeColor,
    required IconData icon,
  }) {
    final isCritical = value != options.first;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isCritical
            ? activeColor.withValues(alpha: 0.12)
            : Colors.grey.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isCritical
              ? activeColor.withValues(alpha: 0.5)
              : Colors.grey.withValues(alpha: 0.2),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: 14,
            color: isCritical ? activeColor : Colors.grey.shade600,
          ),
          const SizedBox(width: 6),
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: isCritical ? activeColor : Colors.grey.shade700,
            ),
          ),
          DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: value,
              isDense: true,
              style: TextStyle(
                fontSize: 12,
                fontWeight: isCritical ? FontWeight.bold : FontWeight.normal,
                color: isCritical ? activeColor : null,
              ),
              items: options.map((opt) {
                return DropdownMenuItem<String>(
                  value: opt,
                  child: Text(opt),
                );
              }).toList(),
              onChanged: widget.canEdit ? (val) {
                if (val != null) onChanged(val);
              } : null,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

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
                    color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    LucideIcons.shieldAlert,
                    color: Color(0xFFDC2626),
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
                            'Trauma Assessment',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'ATLS <C>ABCDE',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFDC2626),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Primary resuscitation survey & anatomical injury localization',
                        style: TextStyle(
                          fontSize: 12,
                          color: isDark ? Colors.grey.shade400 : Colors.grey.shade600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isDirty && widget.canEdit)
                  ElevatedButton.icon(
                    onPressed: _isSavingInjuries ? null : _saveInjuries,
                    icon: _isSavingInjuries
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(LucideIcons.save, size: 14),
                    label: const Text('Save Injuries'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      textStyle: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),

            // <C>ABCDE Rapid Status Bar
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildSurveyPill(
                  label: '<C> Hemorrhage',
                  value: _hemorrhage,
                  options: _hemorrhageOptions,
                  activeColor: const Color(0xFFDC2626),
                  icon: LucideIcons.droplets,
                  onChanged: (val) => setState(() => _hemorrhage = val),
                ),
                _buildSurveyPill(
                  label: 'A Airway',
                  value: _airway,
                  options: _airwayOptions,
                  activeColor: const Color(0xFFEA580C),
                  icon: LucideIcons.wind,
                  onChanged: (val) => setState(() => _airway = val),
                ),
                _buildSurveyPill(
                  label: 'B Breathing',
                  value: _breathing,
                  options: _breathingOptions,
                  activeColor: AppTheme.action,
                  icon: LucideIcons.activity,
                  onChanged: (val) => setState(() => _breathing = val),
                ),
                _buildSurveyPill(
                  label: 'C Circulation',
                  value: _circulation,
                  options: _circulationOptions,
                  activeColor: const Color(0xFFD97706),
                  icon: LucideIcons.heartPulse,
                  onChanged: (val) => setState(() => _circulation = val),
                ),
                _buildSurveyPill(
                  label: 'D Disability',
                  value: _disability,
                  options: _disabilityOptions,
                  activeColor: const Color(0xFF7C3AED),
                  icon: LucideIcons.brain,
                  onChanged: (val) => setState(() => _disability = val),
                ),
                _buildSurveyPill(
                  label: 'E Exposure',
                  value: _exposure,
                  options: _exposureOptions,
                  activeColor: const Color(0xFF0D9488),
                  icon: LucideIcons.thermometer,
                  onChanged: (val) => setState(() => _exposure = val),
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),

            // Injury Selector toggle header
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.crosshair, size: 16),
                    const SizedBox(width: 8),
                    Text(
                      'Anatomical Wounds (${_injuries.length})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                TextButton.icon(
                  onPressed: () => setState(() => _showInjurySelector = !_showInjurySelector),
                  icon: Icon(
                    _showInjurySelector
                        ? LucideIcons.chevronUp
                        : LucideIcons.chevronDown,
                    size: 16,
                  ),
                  label: Text(_showInjurySelector ? 'Hide Map' : 'Show Map'),
                ),
              ],
            ),

            if (_showInjurySelector) ...[
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 480),
                child: SingleChildScrollView(
                  child: AnatomicalInjurySelector(
                    initialInjuries: _injuries,
                    onChanged: (updated) {
                      setState(() {
                        _injuries = updated;
                        _isDirty = true;
                      });
                    },
                  ),
                ),
              ),
            ] else if (_injuries.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _injuries.map((inj) {
                  return Chip(
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    visualDensity: VisualDensity.compact,
                    avatar: const Icon(LucideIcons.alertTriangle, size: 14, color: Color(0xFFDC2626)),
                    label: Text(
                      '${inj.bodyRegion}: ${inj.finding}',
                      style: const TextStyle(fontSize: 12),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
