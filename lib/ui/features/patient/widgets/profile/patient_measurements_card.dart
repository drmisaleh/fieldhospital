import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/anthropometric_measurement.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/widgets/edit_anthropometrics_dialog.dart';

/// The patient's latest body measurements. The trend chart and the full
/// table live on the measurements screen, a tap away; the patient page
/// shows only what was last measured, and when.
class PatientMeasurementsCard extends StatelessWidget {
  final Patient patient;
  final List<AnthropometricMeasurement> measurements;

  const PatientMeasurementsCard({
    super.key,
    required this.patient,
    required this.measurements,
  });

  /// The newest measurement, if any.
  static AnthropometricMeasurement? latestOf(Iterable<AnthropometricMeasurement> all) {
    AnthropometricMeasurement? latest;
    for (final m in all) {
      if (latest == null || m.timestamp.isAfter(latest.timestamp)) latest = m;
    }
    return latest;
  }

  /// A BMI class in the hue of what it means.
  static Color bmiHue(BuildContext context, String? category) {
    final colors = context.colors;
    return switch (category) {
      null => colors.textMuted,
      'Underweight' => colors.info,
      'Normal weight' => colors.successStrong,
      'Overweight' => colors.warningStrong,
      _ => colors.dangerStrong,
    };
  }

  /// A MUAC screen in the hue of what it means: SAM, MAM or normal.
  static Color muacHue(BuildContext context, String? category) {
    final colors = context.colors;
    if (category == null) return colors.textMuted;
    if (category.contains('SAM')) return colors.dangerStrong;
    if (category.contains('MAM')) return colors.warningStrong;
    return colors.successStrong;
  }

  @override
  Widget build(BuildContext context) {
    final latest = latestOf(measurements);
    final canLog = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.recordAnthropometrics);
    return AppCard(
      key: const Key('patient-measurements'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: 'Measurements',
            icon: LucideIcons.scale,
            tintTitle: false,
            subtitle: latest == null
                ? null
                : 'Last measured ${DateFormat('MMM d, yyyy').format(latest.timestamp)}',
            trailing: Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                if (measurements.isNotEmpty)
                  TextButton(
                    key: const Key('patient-measurements-history'),
                    onPressed: () => context.go(
                      AppLinks.patientAnthropometrics(patient.id),
                      extra: {'patient': patient},
                    ),
                    child: Text('History (${measurements.length})'),
                  ),
                if (canLog)
                  OutlinedButton.icon(
                    key: const Key('patient-measurements-log'),
                    onPressed: () => showEditAnthropometricsDialog(context, patient),
                    icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                    label: const Text('Log'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (latest == null)
            Text('No measurements recorded', style: context.text.bodySmall)
          else
            Wrap(
              spacing: AppSpacing.xl,
              runSpacing: AppSpacing.md,
              children: [
                _Measure(
                  label: 'Weight',
                  value: latest.weight == null ? '—' : '${latest.weight!.toStringAsFixed(1)} kg',
                ),
                _Measure(
                  label: 'Height',
                  value: latest.height == null ? '—' : '${latest.height!.toStringAsFixed(1)} cm',
                ),
                _Measure(
                  label: 'BMI',
                  value: latest.bmi == null ? '—' : '${latest.bmi!.toStringAsFixed(1)} kg/m²',
                  category: latest.bmiCategory,
                  hue: bmiHue(context, latest.bmiCategory),
                ),
                _Measure(
                  label: 'MUAC',
                  value: latest.muac == null ? '—' : '${latest.muac!.toStringAsFixed(1)} cm',
                  category: latest.muacCategory,
                  hue: muacHue(context, latest.muacCategory),
                ),
                if (latest.headCircumference != null)
                  _Measure(
                    label: 'Head circumference',
                    value: '${latest.headCircumference!.toStringAsFixed(1)} cm',
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _Measure extends StatelessWidget {
  final String label;
  final String value;
  final String? category;
  final Color? hue;

  const _Measure({required this.label, required this.value, this.category, this.hue});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: context.text.label),
        const SizedBox(height: AppSpacing.xxs),
        Text(value, style: context.text.clinicalValue),
        if (category != null && category!.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.xxs),
          AppBadge(label: category!, color: hue ?? context.colors.textMuted),
        ],
      ],
    );
  }
}
