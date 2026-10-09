import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:icrc_fieldhospital/data/models/anthropometric_measurement.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/lab_models.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/app/utils/clinical_number.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';

/// The patient's most recent urine dipstick, as the laboratory reported it.
///
/// Read from real results only. The bar used to show "Protein: Nil | Glu:
/// Nil" for every patient, tested or not, which reads exactly like a
/// screened, normal urine.
class OpdUrinalysis {
  final DateTime reportedAt;

  /// The dipstick's protein and glucose results, whichever were reported.
  final List<LabResult> values;

  const OpdUrinalysis({required this.reportedAt, required this.values});

  static const _components = {'protein', 'glucose'};

  /// The latest dipstick among [orders] that has protein or glucose in
  /// [results], or null when the patient has none.
  static OpdUrinalysis? latestFrom(
    List<LabActionOrder> orders,
    List<LabResult> results,
  ) {
    final dipstickOrders = {
      for (final o in orders)
        if (o.tests.any((t) => t.toLowerCase().contains('urinalysis'))) o.id,
    };
    if (dipstickOrders.isEmpty) return null;

    final byOrder = <String, List<LabResult>>{};
    for (final r in results) {
      if (!dipstickOrders.contains(r.actionId)) continue;
      if (!_components.contains(r.componentCode.toLowerCase())) continue;
      byOrder.putIfAbsent(r.actionId, () => []).add(r);
    }

    OpdUrinalysis? latest;
    for (final values in byOrder.values) {
      final at = values
          .map((v) => v.reportedAt)
          .reduce((a, b) => a.isAfter(b) ? a : b);
      if (latest == null || at.isAfter(latest.reportedAt)) {
        values.sort((a, b) => a.componentCode.compareTo(b.componentCode));
        latest = OpdUrinalysis(reportedAt: at, values: values);
      }
    }
    return latest;
  }
}

/// OPD Vitals Intake Bar: the visit's latest vital signs, the patient's
/// recorded height and the BMI they make, and their last urine dipstick,
/// with a rapid-entry dialog.
class OpdVitalsIntakeBar extends StatelessWidget {
  final ClinicalService encounter;
  final Patient patient;

  /// This visit's most recent set of vitals.
  final VitalEntry? latestVitals;

  /// The patient's most recently recorded height, in cm.
  final double? heightCm;

  /// The patient's most recent dipstick, from any visit.
  final OpdUrinalysis? urinalysis;

  final bool canEdit;

  const OpdVitalsIntakeBar({
    super.key,
    required this.encounter,
    required this.patient,
    this.latestVitals,
    this.heightCm,
    this.urinalysis,
    this.canEdit = true,
  });

  double? get _bmi {
    final weight = latestVitals?.weight;
    final height = heightCm;
    if (weight == null || height == null || height <= 0) return null;
    final metres = height / 100.0;
    return weight / (metres * metres);
  }

  static String _bmiCategory(double bmi) {
    if (bmi < 18.5) return 'Underweight';
    if (bmi < 25.0) return 'Normal weight';
    if (bmi < 30.0) return 'Overweight';
    return 'Obese';
  }

  static Color _bmiHue(AppColors colors, double bmi) {
    if (bmi < 18.5) return colors.warning;
    if (bmi < 25.0) return colors.success;
    if (bmi < 30.0) return colors.warningStrong;
    return colors.dangerStrong;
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
    showAppDialog<void>(
      context: context,
      builder: (_) => _QuickVitalsDialog(encounter: encounter, patient: patient),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final v = latestVitals;
    final bmi = _bmi;
    final ua = urinalysis;

    return AppCard(
      padding: AppInsets.cardDense,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Icon(
                    LucideIcons.clipboardCheck,
                    size: AppDimensions.iconMd,
                    color: colors.accent,
                  ),
                  Text('OPD Triage & Anthropometrics', style: context.text.cardTitle),
                  if (v != null)
                    Text(
                      'Recorded ${DateFormat('HH:mm').format(v.timestamp)}'
                      '${v.takenBy == null ? '' : ' by ${v.takenBy}'}',
                      style: context.text.caption,
                    ),
                ],
              ),
              if (canEdit)
                TextButton.icon(
                  onPressed: () => _showQuickVitalsDialog(context),
                  style: AppButtonStyles.dense(),
                  icon: const Icon(LucideIcons.plusCircle, size: AppDimensions.iconSm),
                  label: const Text('Update Vitals'),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _VitalPill(
                icon: LucideIcons.gauge,
                label: 'Blood Pressure',
                value: v?.bloodPressure,
                unit: 'mmHg',
              ),
              _VitalPill(
                icon: LucideIcons.heartPulse,
                label: 'Pulse',
                value: v?.heartRate?.toString(),
                unit: 'bpm',
              ),
              _VitalPill(
                icon: LucideIcons.thermometer,
                label: 'Temp',
                value: v?.temperature?.toString(),
                unit: '°C',
              ),
              _VitalPill(
                icon: LucideIcons.wind,
                label: 'Resp Rate',
                value: v?.respiratoryRate?.toString(),
                unit: '/min',
              ),
              _VitalPill(
                icon: LucideIcons.activity,
                label: 'SpO2',
                value: v?.spo2?.toString(),
                unit: '%',
              ),
              _VitalPill(
                icon: LucideIcons.scale,
                label: 'Weight',
                value: v?.weight?.toString(),
                unit: 'kg',
              ),
              _VitalPill(
                icon: LucideIcons.ruler,
                label: 'Height',
                value: heightCm?.toStringAsFixed(0),
                unit: 'cm',
              ),
              if (bmi != null)
                _VitalPill(
                  icon: LucideIcons.smile,
                  label: 'BMI: ${_bmiCategory(bmi)}',
                  value: bmi.toStringAsFixed(1),
                  unit: 'kg/m²',
                  hue: _bmiHue(colors, bmi),
                ),
              // Only a dipstick somebody actually read.
              if (ua != null) _UrinalysisPill(urinalysis: ua),
            ],
          ),
        ],
      ),
    );
  }
}

class _VitalPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? value;
  final String unit;
  final Color? hue;

  const _VitalPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.unit,
    this.hue,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final c = hue ?? colors.accent;
    final measured = value != null;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smPlus,
        vertical: AppSpacing.xsPlus,
      ),
      decoration: BoxDecoration(
        color: measured ? AppColors.tint(c) : colors.inset,
        borderRadius: AppRadius.buttonAll,
        border: Border.all(
          color: measured ? AppColors.tintBorder(c) : colors.border,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: AppDimensions.iconXs,
            color: measured ? c : colors.textFaint,
          ),
          const SizedBox(width: AppSpacing.xsPlus),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: context.text.clinicalMeta),
              Text(
                measured ? '$value $unit' : '—',
                style: measured
                    ? context.text.clinicalValue
                    : context.text.clinicalValue.copyWith(color: colors.textFaint),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _UrinalysisPill extends StatelessWidget {
  final OpdUrinalysis urinalysis;

  const _UrinalysisPill({required this.urinalysis});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final abnormal = urinalysis.values.where((r) => r.isAbnormal).toList();
    final hue = abnormal.isEmpty ? colors.accent : abnormal.first.flag.color;
    return Container(
      key: const Key('opd-urinalysis-pill'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.smPlus,
        vertical: AppSpacing.xsPlus,
      ),
      decoration: BoxDecoration(
        color: AppColors.tint(hue),
        borderRadius: AppRadius.buttonAll,
        border: Border.all(color: AppColors.tintBorder(hue)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.flaskConical, size: AppDimensions.iconXs, color: hue),
          const SizedBox(width: AppSpacing.xsPlus),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Urine dipstick · ${DateFormat('d MMM').format(urinalysis.reportedAt)}',
                  style: context.text.clinicalMeta,
                ),
                Text(
                  urinalysis.values
                      .map((r) => '${r.componentName}: ${r.textValue}')
                      .join(' · '),
                  style: context.text.clinicalValue,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The rapid-entry form. Every field starts empty (see
/// [OpdVitalsIntakeBar._showQuickVitalsDialog]).
class _QuickVitalsDialog extends StatefulWidget {
  final ClinicalService encounter;
  final Patient patient;

  const _QuickVitalsDialog({required this.encounter, required this.patient});

  @override
  State<_QuickVitalsDialog> createState() => _QuickVitalsDialogState();
}

class _QuickVitalsDialogState extends State<_QuickVitalsDialog> {
  final _sys = TextEditingController();
  final _dia = TextEditingController();
  final _hr = TextEditingController();
  final _temp = TextEditingController();
  final _rr = TextEditingController();
  final _spo2 = TextEditingController();
  final _wt = TextEditingController();
  final _ht = TextEditingController();
  bool _saving = false;
  // Set once the vitals are saved, so saving again after the height failed
  // does not record them twice.
  bool _vitalsSaved = false;

  @override
  void dispose() {
    for (final c in [_sys, _dia, _hr, _temp, _rr, _spo2, _wt, _ht]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    // A decimal comma is read ("39,8"); anything else that is not a number
    // is refused by name, not saved as if the field were empty.
    final unreadable = ClinicalNumber.unreadable(
      wholes: {
        'Systolic': _sys.text,
        'Diastolic': _dia.text,
        'Heart rate': _hr.text,
        'Respiratory rate': _rr.text,
        'SpO2': _spo2.text,
      },
      decimals: {'Temperature': _temp.text, 'Weight': _wt.text, 'Height': _ht.text},
    );
    if (unreadable.isNotEmpty) {
      AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(unreadable));
      return;
    }
    final sys = ClinicalNumber.parseWhole(_sys.text);
    final dia = ClinicalNumber.parseWhole(_dia.text);
    final hr = ClinicalNumber.parseWhole(_hr.text);
    final temp = ClinicalNumber.parse(_temp.text);
    final rr = ClinicalNumber.parseWhole(_rr.text);
    final spo2 = ClinicalNumber.parseWhole(_spo2.text);
    final wt = ClinicalNumber.parse(_wt.text);
    final ht = ClinicalNumber.parse(_ht.text);

    // A pressure is one reading, not two numbers. Half of one says
    // nothing, and '120/' or '/80' in the chart is worse than a gap.
    final bp = (sys != null && dia != null) ? '$sys/$dia' : null;

    // An untouched field is an observation not taken. Writing a row
    // of nulls would put a timestamped set of vitals on the chart
    // that records nothing at all.
    final measuredVitals = bp != null ||
        hr != null ||
        temp != null ||
        rr != null ||
        spo2 != null ||
        wt != null;
    final measuredHeight = ht != null && ht > 0;
    if (!measuredVitals && !measuredHeight) {
      AppToast.warning(
        'Nothing to Record',
        'Enter at least one measurement before saving.',
      );
      return;
    }

    setState(() => _saving = true);
    final auth = Get.find<AuthController>();
    final patientCtrl = Get.find<PatientController>();
    final now = DateTime.now();
    try {
      if (measuredVitals && !_vitalsSaved) {
        await patientCtrl.addVitalEntry(
          VitalEntry(
            id: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            timestamp: now,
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
          ),
        );
        _vitalsSaved = true;
      }
      // Height is not a vital sign; it is an anthropometric measurement,
      // kept with the patient so the next visit's BMI has it too.
      if (measuredHeight) {
        await patientCtrl.addAnthropometricMeasurement(
          AnthropometricMeasurement(
            id: '',
            patientId: widget.patient.id,
            encounterId: widget.encounter.id,
            timestamp: now,
            height: ht,
            recordedById: auth.user.value?.uid,
            createdBy: auth.user.value?.uid,
          ),
        );
      }
      if (mounted) Navigator.of(context).pop();
      AppToast.success('Vitals Saved', 'Clinic measurements recorded');
    } catch (e) {
      AppToast.error('Vitals Not Saved', '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _field(String label, TextEditingController c, {bool decimal = false}) =>
      TextFormField(
        controller: c,
        keyboardType: TextInputType.numberWithOptions(decimal: decimal),
        decoration: InputDecoration(labelText: label, isDense: true),
      );

  Widget _pair(Widget a, Widget b) => Row(
        children: [
          Expanded(child: a),
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: b),
        ],
      );

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Record Outpatient Triage Vitals',
      icon: LucideIcons.heartPulse,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save Vitals'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pair(
            _field('Systolic BP (mmHg)', _sys),
            _field('Diastolic BP', _dia),
          ),
          const SizedBox(height: AppSpacing.field),
          _pair(
            _field('Pulse (bpm)', _hr),
            _field('Temp (°C)', _temp, decimal: true),
          ),
          const SizedBox(height: AppSpacing.field),
          _pair(
            _field('Resp Rate (/min)', _rr),
            _field('SpO2 (%)', _spo2),
          ),
          const SizedBox(height: AppSpacing.field),
          _pair(
            _field('Weight (kg)', _wt, decimal: true),
            _field('Height (cm)', _ht, decimal: true),
          ),
        ],
      ),
    );
  }
}
