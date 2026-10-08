import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/mci_intake.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/services/database_service.dart';
import '../../mci/widgets/anatomical_injury_selector.dart';

/// The Inpatient Trauma module's chart tab:
/// - Serial ATLS `<C>ABCDE` primary & secondary survey re-evaluations
/// - Interactive Anatomical Injury Map with localized findings
/// - Inpatient damage control surgical status & resuscitation checklist
class TraumaTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const TraumaTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<TraumaTab> createState() => _TraumaTabState();
}

class _TraumaTabState extends State<TraumaTab> {
  late List<AnatomicalInjury> _injuries;
  bool _saving = false;
  bool _dirty = false;

  // ATLS Survey Status Tracking
  String _hemorrhageStatus = 'Controlled';
  String _airwayStatus = 'Patent';
  String _breathingStatus = 'Spontaneous / Equal';
  String _circulationStatus = 'Hemodynamically Stable';
  String _disabilityStatus = 'Alert (GCS 15)';
  String _exposureStatus = 'Normothermic';

  // Trauma Inpatient Checklist
  bool _fastUltrasoundNegative = false;
  bool _pelvicBinderInSitu = false;
  bool _chestTubeFunctioning = false;
  bool _tetanusAdministered = false;
  bool _txaGiven = false;
  bool _damageControlOrPlanned = false;

  @override
  void initState() {
    super.initState();
    _injuries = List.of(widget.encounter.anatomicalInjuries ?? const []);
  }

  @override
  void didUpdateWidget(covariant TraumaTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id ||
        (!_dirty &&
            widget.encounter.anatomicalInjuries != null &&
            widget.encounter.anatomicalInjuries!.length != _injuries.length)) {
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
      await Get.find<DatabaseService>()
          .setEncounterAnatomicalInjuries(widget.encounter.id, _injuries);
      if (mounted) setState(() => _dirty = false);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: const Color(0xFFDC2626).withValues(alpha: 0.3),
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(LucideIcons.siren, color: Color(0xFFDC2626), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Inpatient Trauma & Damage Control',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Serial ATLS Survey • Anatomical Injury Map • Damage Control Resuscitation',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                if (_dirty)
                  ElevatedButton.icon(
                    key: const ValueKey('trauma-save-btn'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFDC2626),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    ),
                    icon: _saving
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Icon(LucideIcons.save, size: 16),
                    label: const Text('Save Changes'),
                    // A closed visit is read-only.
                    onPressed: _saving || widget.encounter.isClosed
                        ? null
                        : _saveInjuries,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // ATLS Serial Survey Section
          _buildAtlsSurveySection(isDark),
          const SizedBox(height: 16),

          // Two-Column Layout: Anatomical Injury Map & Inpatient Checklist
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 900;
              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 6,
                      child: _buildInjuryMapCard(isDark),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 4,
                      child: _buildTraumaChecklistCard(isDark),
                    ),
                  ],
                );
              } else {
                return Column(
                  children: [
                    _buildInjuryMapCard(isDark),
                    const SizedBox(height: 16),
                    _buildTraumaChecklistCard(isDark),
                  ],
                );
              }
            },
          ),
        ],
      ),
    );
  }

  // --- ATLS SERIAL SURVEY SECTION ---
  Widget _buildAtlsSurveySection(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.activity, size: 16, color: Color(0xFFDC2626)),
              const SizedBox(width: 8),
              const Text(
                'ATLS Primary Survey Serial Status',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const Spacer(),
              Text(
                'Ward Re-evaluation',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _buildSurveyDropdown(
                label: '<C> Hemorrhage',
                value: _hemorrhageStatus,
                options: const ['Controlled', 'Tourniquet in situ', 'Pelvic binder', 'Bleeding concern'],
                onChanged: (v) => setState(() => _hemorrhageStatus = v),
              ),
              _buildSurveyDropdown(
                label: 'A Airway',
                value: _airwayStatus,
                options: const ['Patent', 'ETT in situ', 'Tracheostomy', 'Difficult airway alert'],
                onChanged: (v) => setState(() => _airwayStatus = v),
              ),
              _buildSurveyDropdown(
                label: 'B Breathing',
                value: _breathingStatus,
                options: const ['Spontaneous / Equal', 'Chest tube right', 'Chest tube left', 'Bilateral chest tubes', 'Mechanically ventilated'],
                onChanged: (v) => setState(() => _breathingStatus = v),
              ),
              _buildSurveyDropdown(
                label: 'C Circulation',
                value: _circulationStatus,
                options: const ['Hemodynamically Stable', 'Resuscitation ongoing', 'Vasopressors running', 'MTP Transfusion active'],
                onChanged: (v) => setState(() => _circulationStatus = v),
              ),
              _buildSurveyDropdown(
                label: 'D Disability',
                value: _disabilityStatus,
                options: const ['Alert (GCS 15)', 'Voice (GCS 12-14)', 'Pain (GCS 9-11)', 'Unresponsive (GCS <9)'],
                onChanged: (v) => setState(() => _disabilityStatus = v),
              ),
              _buildSurveyDropdown(
                label: 'E Exposure',
                value: _exposureStatus,
                options: const ['Normothermic', 'Active warming (Bair Hugger)', 'Hypothermic precaution'],
                onChanged: (v) => setState(() => _exposureStatus = v),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSurveyDropdown({
    required String label,
    required String value,
    required List<String> options,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      width: 175,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFDC2626).withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFDC2626).withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFFDC2626))),
          const SizedBox(height: 4),
          DropdownButton<String>(
            value: options.contains(value) ? value : options.first,
            isDense: true,
            isExpanded: true,
            underline: const SizedBox.shrink(),
            style: const TextStyle(fontSize: 11, color: Colors.black87, fontWeight: FontWeight.w500),
            items: options.map((opt) => DropdownMenuItem(value: opt, child: Text(opt, style: const TextStyle(fontSize: 11)))).toList(),
            onChanged: (v) {
              if (v != null) onChanged(v);
            },
          ),
        ],
      ),
    );
  }

  // --- ANATOMICAL INJURY MAP CARD ---
  Widget _buildInjuryMapCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.crosshair, size: 16, color: Color(0xFFDC2626)),
              const SizedBox(width: 8),
              const Text(
                'Documented Anatomical Injuries',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFFDC2626).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${_injuries.length} Injuries',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFDC2626)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AnatomicalInjurySelector(
            initialInjuries: _injuries,
            onChanged: (updated) {
              setState(() {
                _injuries = updated;
                _dirty = true;
              });
            },
          ),
        ],
      ),
    );
  }

  // --- INPATIENT TRAUMA CHECKLIST CARD ---
  Widget _buildTraumaChecklistCard(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(LucideIcons.checkSquare, size: 16, color: Color(0xFFDC2626)),
              SizedBox(width: 8),
              Text(
                'Inpatient Trauma Checklist',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildCheckboxTile(
            title: 'FAST Ultrasound Complete',
            subtitle: 'Pericardial, RUQ, LUQ, and pelvis clear',
            value: _fastUltrasoundNegative,
            onChanged: (v) => setState(() => _fastUltrasoundNegative = v),
          ),
          _buildCheckboxTile(
            title: 'Pelvic Binder In Situ',
            subtitle: 'Positioned at greater trochanters',
            value: _pelvicBinderInSitu,
            onChanged: (v) => setState(() => _pelvicBinderInSitu = v),
          ),
          _buildCheckboxTile(
            title: 'Chest Tube Functioning',
            subtitle: 'Underwater seal bubbling / oscillating',
            value: _chestTubeFunctioning,
            onChanged: (v) => setState(() => _chestTubeFunctioning = v),
          ),
          _buildCheckboxTile(
            title: 'Prophylactic Tetanus Given',
            subtitle: 'Tetanus toxoid / immunoglobulin recorded',
            value: _tetanusAdministered,
            onChanged: (v) => setState(() => _tetanusAdministered = v),
          ),
          _buildCheckboxTile(
            title: 'Tranexamic Acid (TXA) Given',
            subtitle: '1g IV loading dose + 1g infusion completed',
            value: _txaGiven,
            onChanged: (v) => setState(() => _txaGiven = v),
          ),
          _buildCheckboxTile(
            title: 'Planned Return to OT / Re-look',
            subtitle: 'Damage control pack removal / definitive surgery',
            value: _damageControlOrPlanned,
            onChanged: (v) => setState(() => _damageControlOrPlanned = v),
          ),
        ],
      ),
    );
  }

  Widget _buildCheckboxTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return InkWell(
      onTap: () => onChanged(!value),
      borderRadius: BorderRadius.circular(6),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: value,
              activeColor: const Color(0xFFDC2626),
              onChanged: (v) => onChanged(v ?? false),
              visualDensity: VisualDensity.compact,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  Text(subtitle, style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
