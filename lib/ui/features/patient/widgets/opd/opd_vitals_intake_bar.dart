import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../../app/theme/app_theme.dart';

/// OPD Vitals Intake Bar: Displays outpatient triage measurements (BP, Pulse,
/// Temp, Resp, SpO2, Weight, calculated BMI, and Urinalysis) with a rapid-entry dialog.
class OpdVitalsIntakeBar extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;
  final VitalEntry? latestVitals;
  final bool canEdit;

  const OpdVitalsIntakeBar({
    super.key,
    required this.encounter,
    required this.patient,
    this.latestVitals,
    this.canEdit = true,
  });

  @override
  State<OpdVitalsIntakeBar> createState() => _OpdVitalsIntakeBarState();
}

class _OpdVitalsIntakeBarState extends State<OpdVitalsIntakeBar> {
  // Local urinalysis state (outpatient screening)
  final String _urineProtein = 'Nil';
  final String _urineGlucose = 'Nil';
  double? _heightCm;

  double? get _weightKg => widget.latestVitals?.weight;

  double? get _bmi {
    if (_weightKg == null || _heightCm == null || _heightCm! <= 0) return null;
    final heightM = _heightCm! / 100.0;
    return _weightKg! / (heightM * heightM);
  }

  String get _bmiCategory {
    final bmi = _bmi;
    if (bmi == null) return '--';
    if (bmi < 18.5) return 'Underweight';
    if (bmi < 25.0) return 'Normal weight';
    if (bmi < 30.0) return 'Overweight';
    return 'Obese';
  }

  Color get _bmiColor {
    final bmi = _bmi;
    if (bmi == null) return Colors.grey;
    if (bmi < 18.5) return const Color(0xFFF59E0B);
    if (bmi < 25.0) return const Color(0xFF10B981);
    if (bmi < 30.0) return const Color(0xFFEA580C);
    return const Color(0xFFDC2626);
  }

  void _showQuickVitalsDialog(BuildContext context) {
    // Every field starts empty, and none carries a prior reading over.
    //
    // A form that opens already holding 120/80, a pulse of 75 and 68 kg can be
    // saved in two taps, and what lands in the chart is indistinguishable from
    // eight observations somebody made — signed by a named clinician who made
    // none of them. Weight is the sharpest: it feeds Parkland, paediatric
    // dosing and maintenance fluids, so a defaulted 68 kg on a child is wrong
    // in a way that reaches the bedside.
    //
    // Last visit's numbers are no safer a default. Recording them again today
    // is the same fabrication, only harder to spot. What was measured before
    // is already on the bar behind this dialog, which is where a comparison
    // belongs.
    final sysCtrl = TextEditingController();
    final diaCtrl = TextEditingController();
    final hrCtrl = TextEditingController();
    final tempCtrl = TextEditingController();
    final rrCtrl = TextEditingController();
    final spo2Ctrl = TextEditingController();
    final wtCtrl = TextEditingController();
    final htCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(LucideIcons.heartPulse, color: AppTheme.action, size: 20),
            SizedBox(width: 8),
            Text('Record Outpatient Triage Vitals', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: sysCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Systolic BP (mmHg)', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: diaCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Diastolic BP', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: hrCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Pulse (bpm)', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: tempCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Temp (°C)', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: rrCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Resp Rate (/min)', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: spo2Ctrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'SpO2 (%)', isDense: true),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: wtCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Weight (kg)', isDense: true),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: htCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Height (cm)', isDense: true),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              final sys = int.tryParse(sysCtrl.text.trim());
              final dia = int.tryParse(diaCtrl.text.trim());
              final hr = int.tryParse(hrCtrl.text.trim());
              final temp = double.tryParse(tempCtrl.text.trim());
              final rr = int.tryParse(rrCtrl.text.trim());
              final spo2 = int.tryParse(spo2Ctrl.text.trim());
              final wt = double.tryParse(wtCtrl.text.trim());
              final ht = double.tryParse(htCtrl.text.trim());

              // A pressure is one reading, not two numbers. Half of one says
              // nothing, and '120/' or '/80' in the chart is worse than a gap.
              final bp = (sys != null && dia != null) ? '$sys/$dia' : null;

              // An untouched field is an observation not taken. Writing a row
              // of nulls would put a timestamped set of vitals on the chart
              // that records nothing at all.
              final measuredSomething = bp != null ||
                  hr != null ||
                  temp != null ||
                  rr != null ||
                  spo2 != null ||
                  wt != null;
              if (!measuredSomething) {
                AppToast.snackbar(
                  'Nothing to Record',
                  'Enter at least one measurement before saving.',
                  backgroundColor: const Color(0xFFF59E0B),
                  colorText: Colors.white,
                );
                return;
              }

              final auth = Get.find<AuthController>();
              final patientCtrl = Get.find<PatientController>();

              final entry = VitalEntry(
                id: '',
                patientId: widget.patient.id,
                encounterId: widget.encounter.id,
                timestamp: DateTime.now(),
                bloodPressure: bp,
                heartRate: hr,
                temperature: temp,
                respiratoryRate: rr,
                spo2: spo2,
                weight: wt,
                // Whoever is signed in took these. There is no fallback name:
                // a generic one reads like an attribution while telling you
                // nothing, and an observation nobody is accountable for should
                // look unattributed rather than plausible.
                takenBy: auth.user.value?.name,
              );

              await patientCtrl.addVitalEntry(entry);
              if (ctx.mounted) {
                Navigator.of(ctx).pop();
              }
              if (mounted) {
                // Height is not a vital sign and is not saved with them; it is
                // kept only so the bar can work out a BMI.
                if (ht != null && ht > 0) setState(() => _heightCm = ht);
                AppToast.snackbar('Vitals Saved', 'Clinic vitals recorded successfully', backgroundColor: const Color(0xFF10B981), colorText: Colors.white);
              }
            },
            child: const Text('Save Vitals'),
          ),
        ],
      ),
    ).whenComplete(() {
      // These belong to the dialog, not to the State, so there is no dispose()
      // that would reach them — every open would otherwise leak eight.
      for (final c in [
        sysCtrl,
        diaCtrl,
        hrCtrl,
        tempCtrl,
        rrCtrl,
        spo2Ctrl,
        wtCtrl,
        htCtrl,
      ]) {
        c.dispose();
      }
    });
  }

  Widget _buildVitalPill({
    required IconData icon,
    required String label,
    required String value,
    Color? color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: (color ?? AppTheme.action).withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: (color ?? AppTheme.action).withValues(alpha: 0.25),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color ?? AppTheme.action),
          const SizedBox(width: 6),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 10, color: Colors.grey.shade600, fontWeight: FontWeight.w500),
              ),
              Text(
                value,
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: color ?? Colors.black87),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final v = widget.latestVitals;
    final bmiVal = _bmi;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(LucideIcons.clipboardCheck, size: 16, color: AppTheme.action),
                  const SizedBox(width: 8),
                  const Text(
                    'OPD Triage & Anthropometrics',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
                  ),
                  if (v != null) ...[
                    const SizedBox(width: 8),
                    Text(
                      'Recorded: ${v.takenBy ?? "Nurse"}',
                      style: TextStyle(fontSize: 11, color: Colors.grey.shade500),
                    ),
                  ],
                ],
              ),
              if (widget.canEdit)
                InkWell(
                  onTap: () => _showQuickVitalsDialog(context),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.action.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(LucideIcons.plusCircle, size: 13, color: AppTheme.action),
                        SizedBox(width: 4),
                        Text(
                          'Update Vitals',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.action),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),

          // Vitals & Measurements Row
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildVitalPill(
                icon: LucideIcons.gauge,
                label: 'Blood Pressure',
                value: v?.bloodPressure ?? '-- / --',
                color: const Color(0xFFDC2626),
              ),
              _buildVitalPill(
                icon: LucideIcons.heartPulse,
                label: 'Pulse',
                value: v?.heartRate != null ? '${v!.heartRate} bpm' : '-- bpm',
                color: const Color(0xFFE11D48),
              ),
              _buildVitalPill(
                icon: LucideIcons.thermometer,
                label: 'Temp',
                value: v?.temperature != null ? '${v!.temperature}°C' : '-- °C',
                color: const Color(0xFFEA580C),
              ),
              _buildVitalPill(
                icon: LucideIcons.wind,
                label: 'Resp Rate',
                value: v?.respiratoryRate != null ? '${v!.respiratoryRate} /min' : '-- /min',
                color: const Color(0xFF0D9488),
              ),
              _buildVitalPill(
                icon: LucideIcons.activity,
                label: 'SpO2',
                value: v?.spo2 != null ? '${v!.spo2}%' : '-- %',
                color: const Color(0xFF2563EB),
              ),
              _buildVitalPill(
                icon: LucideIcons.scale,
                label: 'Weight',
                value: v?.weight != null ? '${v!.weight} kg' : '-- kg',
                color: const Color(0xFF7C3AED),
              ),
              if (bmiVal != null)
                _buildVitalPill(
                  icon: LucideIcons.smile,
                  label: 'BMI: $_bmiCategory',
                  value: '${bmiVal.toStringAsFixed(1)} kg/m²',
                  color: _bmiColor,
                ),

              // Urinalysis quick indicator
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.grey.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: Colors.grey.withValues(alpha: 0.25)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.flaskConical, size: 14, color: Color(0xFFD97706)),
                    const SizedBox(width: 6),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Urine Dipstick', style: TextStyle(fontSize: 10, color: Colors.grey.shade600, fontWeight: FontWeight.w500)),
                        Text('Protein: $_urineProtein | Glu: $_urineGlucose', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
