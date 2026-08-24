import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../../data/models/anthropometric_measurement.dart';
import '../../data/models/patient.dart';
import '../features/auth/controllers/auth_controller.dart';
import '../features/patient/controllers/patient_controller.dart';

Color getBmiColor(String? category) {
  if (category == null) return Colors.grey;
  if (category == 'Underweight') return Colors.blue;
  if (category == 'Normal weight') return const Color(0xFF10B981);
  if (category == 'Overweight') return Colors.orange;
  return Colors.red;
}

Color getMuacColor(String? category) {
  if (category == null) return Colors.grey;
  if (category.contains('SAM')) return Colors.red;
  if (category.contains('MAM')) return Colors.orange;
  return const Color(0xFF10B981);
}

void showEditAnthropometricsDialog(
  BuildContext context,
  Patient patient, {
  String? encounterId,
  AnthropometricMeasurement? existing,
}) {
  final weightCtrl = TextEditingController(text: existing?.weight?.toString() ?? '');
  final heightCtrl = TextEditingController(text: existing?.height?.toString() ?? '');
  final muacCtrl = TextEditingController(text: existing?.muac?.toString() ?? '');
  final headCtrl = TextEditingController(text: existing?.headCircumference?.toString() ?? '');
  final waistCtrl = TextEditingController(text: existing?.waistCircumference?.toString() ?? '');
  final hipCtrl = TextEditingController(text: existing?.hipCircumference?.toString() ?? '');
  final skinfoldCtrl = TextEditingController(text: existing?.skinfoldThickness?.toString() ?? '');
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');

  final patientCtrl = Get.find<PatientController>();
  final authCtrl = Get.find<AuthController>();

  double? currentWeight = existing?.weight;
  double? currentHeight = existing?.height;
  double? currentMuac = existing?.muac;
  DateTime selectedDateTime = existing?.timestamp ?? DateTime.now();

  bool isSaving = false;

  showDialog(
    context: context,
    builder: (dialogContext) {
      return StatefulBuilder(
        builder: (context, setState) {
          final double? bmi = (currentHeight != null && currentWeight != null && currentHeight! > 0 && currentWeight! > 0)
              ? (currentWeight! / ((currentHeight! / 100.0) * (currentHeight! / 100.0)))
              : null;

          String? bmiCategory;
          if (bmi != null) {
            if (bmi < 18.5) {
              bmiCategory = 'Underweight';
            } else if (bmi < 25.0) {
              bmiCategory = 'Normal weight';
            } else if (bmi < 30.0) {
              bmiCategory = 'Overweight';
            } else {
              bmiCategory = 'Obese';
            }
          }

          String? muacCategory;
          if (currentMuac != null) {
            if (currentMuac! < 11.5) {
              muacCategory = 'SAM (Severe Acute Malnutrition)';
            } else if (currentMuac! <= 12.5) {
              muacCategory = 'MAM (Moderate Acute Malnutrition)';
            } else {
              muacCategory = 'Normal / Well Nourished';
            }
          }

          return AlertDialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(LucideIcons.scale, color: Color(0xFF0D9488), size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    existing != null
                        ? 'Edit Anthropometrics - ${patient.name}'
                        : 'Log Anthropometrics - ${patient.name}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Date & Time Picker Row
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFF0D9488).withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(LucideIcons.calendar, size: 18, color: Color(0xFF0D9488)),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Measurement Date & Time',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF0D9488),
                                    ),
                                  ),
                                  Text(
                                    DateFormat('EEEE, MMM dd, yyyy • HH:mm').format(selectedDateTime),
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(LucideIcons.clock, size: 14),
                            label: const Text('Change', style: TextStyle(fontSize: 11)),
                            onPressed: () async {
                              final picked = await showBoardDateTimePicker(
                                context: context,
                                pickerType: DateTimePickerType.datetime,
                                initialDate: selectedDateTime,
                              );
                              if (picked != null) {
                                setState(() {
                                  selectedDateTime = picked;
                                });
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    const Text(
                      'Primary Body Measurements',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Color(0xFF0D9488),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: weightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Weight (kg)',
                              hintText: 'e.g. 75.5',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(LucideIcons.weight, size: 16),
                            ),
                            onChanged: (val) {
                              setState(() {
                                currentWeight = double.tryParse(val.trim());
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: heightCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Height (cm)',
                              hintText: 'e.g. 178',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(LucideIcons.ruler, size: 16),
                            ),
                            onChanged: (val) {
                              setState(() {
                                currentHeight = double.tryParse(val.trim());
                              });
                            },
                          ),
                        ),
                      ],
                    ),
                    if (bmi != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: getBmiColor(bmiCategory).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: getBmiColor(bmiCategory).withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Calculated BMI: ${bmi.toStringAsFixed(1)} kg/m²',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            Text(
                              bmiCategory ?? '',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: getBmiColor(bmiCategory),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    const Text(
                      'Nutritional Screening & Circumferences',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Color(0xFF0D9488),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: muacCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'MUAC (cm)',
                              hintText: 'e.g. 28.5',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(LucideIcons.heartPulse, size: 16),
                            ),
                            onChanged: (val) {
                              setState(() {
                                currentMuac = double.tryParse(val.trim());
                              });
                            },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: headCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Head Circ. (cm)',
                              hintText: 'e.g. 51.5',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(LucideIcons.circleDashed, size: 16),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (muacCategory != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: getMuacColor(muacCategory).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: getMuacColor(muacCategory).withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'MUAC Screening Status:',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                            ),
                            Text(
                              muacCategory,
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: getMuacColor(muacCategory),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: waistCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Waist Circ. (cm)',
                              hintText: 'e.g. 84',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: hipCtrl,
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            decoration: const InputDecoration(
                              labelText: 'Hip Circ. (cm)',
                              hintText: 'e.g. 98',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: skinfoldCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Triceps Skinfold (mm - Optional)',
                        hintText: 'e.g. 14.5',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Assessor Notes / Clinical Comments',
                        hintText: 'e.g. baseline assessment, nutritional counseling advised...',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9488),
                  foregroundColor: Colors.white,
                ),
                onPressed: isSaving
                    ? null
                    : () async {
                        final weight = double.tryParse(weightCtrl.text.trim());
                        final height = double.tryParse(heightCtrl.text.trim());
                        final muac = double.tryParse(muacCtrl.text.trim());
                        final head = double.tryParse(headCtrl.text.trim());
                        final waist = double.tryParse(waistCtrl.text.trim());
                        final hip = double.tryParse(hipCtrl.text.trim());
                        final skinfold = double.tryParse(skinfoldCtrl.text.trim());
                        final notes = notesCtrl.text.trim();

                        if (weight == null && height == null && muac == null && head == null && waist == null) {
                          Get.snackbar(
                            'Input Required',
                            'Please enter at least one measurement (Weight, Height, MUAC, etc.).',
                          );
                          return;
                        }

                        setState(() => isSaving = true);
                        try {
                          final measurement = AnthropometricMeasurement(
                            id: existing?.id ?? '',
                            patientId: patient.id,
                            encounterId: encounterId ?? existing?.encounterId,
                            timestamp: selectedDateTime,
                            height: height,
                            weight: weight,
                            muac: muac,
                            headCircumference: head,
                            waistCircumference: waist,
                            hipCircumference: hip,
                            skinfoldThickness: skinfold,
                            notes: notes.isNotEmpty ? notes : null,
                            recordedBy: existing?.recordedBy ?? (authCtrl.user.value?.name ?? 'Clinician'),
                            recordedById: existing?.recordedById ?? authCtrl.user.value?.uid,
                          );

                          if (existing != null) {
                            await patientCtrl.updateAnthropometricMeasurement(measurement);
                          } else {
                            await patientCtrl.addAnthropometricMeasurement(measurement);
                          }
                          if (context.mounted) {
                            Navigator.pop(dialogContext);
                          }
                        } finally {
                          if (context.mounted) {
                            setState(() => isSaving = false);
                          }
                        }
                      },
                child: isSaving
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                      )
                    : Text(existing != null ? 'Update Record' : 'Save Measurement'),
              ),
            ],
          );
        },
      );
    },
  );
}
