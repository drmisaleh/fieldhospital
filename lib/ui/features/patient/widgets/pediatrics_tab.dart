import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/patient.dart';
import '../../../widgets/edit_anthropometrics_dialog.dart';

/// The Inpatient Paediatrics module's chart tab:
/// - WHO Malnutrition Screening (MUAC & Nutritional Oedema)
/// - Age-Adjusted Pediatric Normal Vital Sign Reference Ranges
/// - Holliday-Segar Maintenance Fluid Calculator
/// - Growth & Anthropometrics Tracking
class PediatricsTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const PediatricsTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<PediatricsTab> createState() => _PediatricsTabState();
}

class _PediatricsTabState extends State<PediatricsTab> {
  // MUAC Screening
  double _muacCm = 13.0;
  String _oedemaGrade = 'None (Grade 0)';

  // Fluid Calculator
  late double _calcWeightKg;

  @override
  void initState() {
    super.initState();
    final age = widget.patient.age;
    if (age <= 0) {
      _calcWeightKg = 5.0;
    } else if (age <= 10) {
      _calcWeightKg = (age * 2 + 8).toDouble();
    } else {
      _calcWeightKg = 30.0;
    }
  }

  // WHO MUAC Classification
  String get _muacCategory {
    if (_muacCm < 11.5) return 'Severe Acute Malnutrition (SAM)';
    if (_muacCm < 12.5) return 'Moderate Acute Malnutrition (MAM)';
    return 'Normal / Well-Nourished';
  }

  Color get _muacColor {
    if (_muacCm < 11.5) return const Color(0xFFDC2626); // Red
    if (_muacCm < 12.5) return const Color(0xFFF59E0B); // Yellow
    return const Color(0xFF10B981); // Green
  }

  // Holliday-Segar 4-2-1 Maintenance Fluid Calculation
  double get _dailyMaintenanceMl {
    final w = _calcWeightKg;
    if (w <= 10) return w * 100;
    if (w <= 20) return 1000 + (w - 10) * 50;
    return 1500 + (w - 20) * 20;
  }

  double get _hourlyMaintenanceMl => _dailyMaintenanceMl / 24.0;

  // Age Group Normal Vital Ranges
  String get _ageGroupLabel {
    final age = widget.patient.age;
    if (age == 0) return 'Neonate / Infant (< 1 year)';
    if (age <= 3) return 'Toddler (1 - 3 years)';
    if (age <= 5) return 'Preschool (3 - 5 years)';
    if (age <= 12) return 'School Age (6 - 12 years)';
    return 'Adolescent (13+ years)';
  }

  Map<String, String> get _normalVitalRanges {
    final age = widget.patient.age;
    if (age == 0) {
      return {'HR': '100 - 160 bpm', 'RR': '30 - 50 /min', 'Systolic BP': '70 - 100 mmHg'};
    } else if (age <= 3) {
      return {'HR': '90 - 150 bpm', 'RR': '24 - 40 /min', 'Systolic BP': '80 - 110 mmHg'};
    } else if (age <= 5) {
      return {'HR': '80 - 140 bpm', 'RR': '22 - 34 /min', 'Systolic BP': '80 - 110 mmHg'};
    } else if (age <= 12) {
      return {'HR': '70 - 120 bpm', 'RR': '18 - 30 /min', 'Systolic BP': '90 - 120 mmHg'};
    } else {
      return {'HR': '60 - 100 bpm', 'RR': '12 - 20 /min', 'Systolic BP': '100 - 130 mmHg'};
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
                color: const Color(0xFF0284C7).withValues(alpha: 0.3),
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
                    color: const Color(0xFF0284C7).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(LucideIcons.toyBrick, color: Color(0xFF0284C7), size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Inpatient Paediatrics & Growth Workstation',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'WHO Growth Screening • Age-Adjusted Vitals • Holliday-Segar Fluids',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  key: const ValueKey('paediatrics-record-growth-btn'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0284C7),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  icon: const Icon(LucideIcons.scale, size: 16),
                  label: const Text('Record Anthropometrics'),
                  // A closed visit is read-only.
                  onPressed: widget.encounter.isClosed
                      ? null
                      : () => showEditAnthropometricsDialog(
                            context,
                            widget.patient,
                            encounterId: widget.encounter.id,
                          ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Two-Column Layout
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 900;
              if (isWide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: Column(
                        children: [
                          _buildMalnutritionScreeningCard(isDark),
                          const SizedBox(height: 16),
                          _buildAgeVitalsReferenceCard(isDark),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      flex: 5,
                      child: _buildFluidMaintenanceCard(isDark),
                    ),
                  ],
                );
              } else {
                return Column(
                  children: [
                    _buildMalnutritionScreeningCard(isDark),
                    const SizedBox(height: 16),
                    _buildFluidMaintenanceCard(isDark),
                    const SizedBox(height: 16),
                    _buildAgeVitalsReferenceCard(isDark),
                  ],
                );
              }
            },
          ),
        ],
      ),
    );
  }

  // --- 1. MALNUTRITION SCREENING CARD ---
  Widget _buildMalnutritionScreeningCard(bool isDark) {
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
              const Icon(LucideIcons.ruler, size: 16, color: Color(0xFF0284C7)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'WHO Malnutrition Screening (MUAC)',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _muacColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: _muacColor.withValues(alpha: 0.4)),
                ),
                child: Text(
                  _muacCategory,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: _muacColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                flex: 4,
                child: TextFormField(
                  initialValue: '$_muacCm',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'MUAC (cm)',
                    suffixText: 'cm',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final val = double.tryParse(v);
                    if (val != null) setState(() => _muacCm = val);
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 6,
                child: DropdownButtonFormField<String>(
                  initialValue: _oedemaGrade,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Bilateral Pitting Oedema',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  items: const [
                    'None (Grade 0)',
                    'Grade + (Both Feet)',
                    'Grade ++ (Feet & Lower Legs)',
                    'Grade +++ (Generalized / Kwashiorkor)',
                  ].map((e) => DropdownMenuItem(value: e, child: Text(e, style: const TextStyle(fontSize: 12)))).toList(),
                  onChanged: (val) {
                    if (val != null) setState(() => _oedemaGrade = val);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.grey.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const Wrap(
              alignment: WrapAlignment.spaceAround,
              spacing: 12,
              runSpacing: 6,
              children: [
                _MuacLegendChip(color: Color(0xFFDC2626), label: '< 11.5 cm (SAM)'),
                _MuacLegendChip(color: Color(0xFFF59E0B), label: '11.5 - 12.5 cm (MAM)'),
                _MuacLegendChip(color: Color(0xFF10B981), label: '> 12.5 cm (Normal)'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- 2. HOLLIDAY-SEGAR FLUID MAINTENANCE CALCULATOR ---
  Widget _buildFluidMaintenanceCard(bool isDark) {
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
              Icon(LucideIcons.droplets, size: 16, color: Color(0xFF0284C7)),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Holliday-Segar Fluid Maintenance Calculator',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  initialValue: '$_calcWeightKg',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Patient Weight (kg)',
                    suffixText: 'kg',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                  onChanged: (v) {
                    final val = double.tryParse(v);
                    if (val != null && val > 0) setState(() => _calcWeightKg = val);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFF0284C7).withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF0284C7).withValues(alpha: 0.25)),
            ),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'Total 24-Hour Maintenance:',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_dailyMaintenanceMl.toStringAsFixed(0)} mL / 24h',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Color(0xFF0284C7)),
                    ),
                  ],
                ),
                const Divider(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Expanded(
                      child: Text(
                        'IV Infusion Hourly Drip Rate:',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_hourlyMaintenanceMl.toStringAsFixed(1)} mL / hr',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: Color(0xFF0284C7)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            'Holliday-Segar Rule: 100 mL/kg for 1st 10kg, 50 mL/kg for next 10kg, 20 mL/kg for remaining weight.',
            style: TextStyle(fontSize: 10, color: Colors.grey.shade600, fontStyle: FontStyle.italic),
          ),
        ],
      ),
    );
  }

  // --- 3. AGE-ADJUSTED NORMAL VITAL RANGES CARD ---
  Widget _buildAgeVitalsReferenceCard(bool isDark) {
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
              const Icon(LucideIcons.activity, size: 16, color: Color(0xFF0284C7)),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Normal Pediatric Vitals Reference',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                _ageGroupLabel,
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0284C7)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: _normalVitalRanges.entries.map((e) {
              return Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 4),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.grey.withValues(alpha: 0.15)),
                  ),
                  child: Column(
                    children: [
                      Text(e.key, style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                      const SizedBox(height: 2),
                      Text(e.value, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _MuacLegendChip extends StatelessWidget {
  final Color color;
  final String label;

  const _MuacLegendChip({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 4),
        Text(label, style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w500)),
      ],
    );
  }
}
