import 'package:flutter/material.dart';
import 'package:icrc_fieldhospital/app/utils/clinical_number.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:board_datetime_picker/board_datetime_picker.dart';
import '../../data/models/anthropometric_measurement.dart';
import '../../data/models/patient.dart';
import '../../data/models/user_profile.dart';
import '../../data/repositories/auth_repository.dart';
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
  String? selectedRecorderId = existing?.recordedById ?? authCtrl.user.value?.uid;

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
                    const SizedBox(height: 12),                    // Dual Author Card: Measured By (Clinician / Nurse) & Created By (Session User)
                    Builder(
                      builder: (context) {
                        final isDark = Theme.of(context).brightness == Brightness.dark;
                        final currentUserId = authCtrl.user.value?.uid;
                        final currentUserName = authCtrl.user.value?.name ?? 'Authenticated Staff';
                        final recorderId = selectedRecorderId ?? currentUserId;
                        final recorderProfile = recorderId != null ? authCtrl.userById(recorderId) : authCtrl.user.value;
                        final takenByName = authCtrl.getUserName(recorderId, fallback: recorderProfile?.name ?? 'Authenticated Staff');
                        final takenByRole = authCtrl.getRoleDisplayName(recorderProfile?.role ?? authCtrl.user.value?.role);
                        final creatorName = existing?.createdBy != null
                            ? authCtrl.getUserName(existing!.createdBy)
                            : currentUserName;

                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          decoration: BoxDecoration(
                            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                            ),
                          ),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      recorderProfile?.isDoctor == true ? LucideIcons.stethoscope : LucideIcons.userCheck,
                                      size: 16,
                                      color: const Color(0xFF0D9488),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'Measurements Taken By',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                                          ),
                                        ),
                                        const SizedBox(height: 1),
                                        Wrap(
                                          spacing: 6,
                                          runSpacing: 2,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              takenByName,
                                              style: TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: isDark ? Colors.white : const Color(0xFF0F172A),
                                              ),
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFF0D9488).withValues(alpha: 0.15),
                                                borderRadius: BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                takenByRole,
                                                style: const TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.w700,
                                                  color: Color(0xFF0D9488),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      foregroundColor: const Color(0xFF0D9488),
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                    ),
                                    icon: const Icon(LucideIcons.users, size: 13),
                                    label: const Text('Change', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600)),
                                    onPressed: () async {
                                      List<UserProfile> users = authCtrl.userCache.values.toList();
                                      if (users.isEmpty) {
                                        try {
                                          final fetched = await Get.find<AuthRepository>().getAllUsers();
                                          users = fetched;
                                        } catch (_) {}
                                      }
                                      if (!context.mounted) return;

                                      final picked = await showModalBottomSheet<UserProfile>(
                                        context: context,
                                        isScrollControlled: true,
                                        backgroundColor: Colors.transparent,
                                        builder: (sheetContext) {
                                          String searchQuery = '';
                                          String selectedRoleFilter = 'all';

                                          return StatefulBuilder(
                                            builder: (context, setSheetState) {
                                              final filtered = users.where((u) {
                                                if (selectedRoleFilter == 'nurse' && !u.isNurse) return false;
                                                if (selectedRoleFilter == 'doctor' && !u.isDoctor) return false;
                                                if (searchQuery.trim().isEmpty) return true;
                                                final q = searchQuery.toLowerCase().trim();
                                                final rName = authCtrl.getRoleDisplayName(u.role).toLowerCase();
                                                return u.displayName.toLowerCase().contains(q) ||
                                                    u.email.toLowerCase().contains(q) ||
                                                    rName.contains(q);
                                              }).toList();

                                              return Container(
                                                height: MediaQuery.of(context).size.height * 0.7,
                                                decoration: BoxDecoration(
                                                  color: isDark ? const Color(0xFF0F172A) : Colors.white,
                                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                                                ),
                                                child: Column(
                                                  children: [
                                                    Padding(
                                                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                                                      child: Column(
                                                        children: [
                                                          Container(
                                                            width: 40,
                                                            height: 4,
                                                            decoration: BoxDecoration(
                                                              color: isDark ? Colors.grey[700] : Colors.grey[300],
                                                              borderRadius: BorderRadius.circular(2),
                                                            ),
                                                          ),
                                                          const SizedBox(height: 12),
                                                          Row(
                                                            children: [
                                                              const Icon(LucideIcons.userCheck, size: 20, color: Color(0xFF0D9488)),
                                                              const SizedBox(width: 8),
                                                              const Text(
                                                                'Select Clinician or Nurse',
                                                                style: TextStyle(
                                                                  fontSize: 16,
                                                                  fontWeight: FontWeight.bold,
                                                                ),
                                                              ),
                                                              const Spacer(),
                                                              IconButton(
                                                                icon: const Icon(LucideIcons.x, size: 20),
                                                                onPressed: () => Navigator.of(context).pop(),
                                                              ),
                                                            ],
                                                          ),
                                                          const SizedBox(height: 8),
                                                          TextField(
                                                            decoration: InputDecoration(
                                                              hintText: 'Search clinician or nurse by name...',
                                                              prefixIcon: const Icon(LucideIcons.search, size: 18),
                                                              isDense: true,
                                                              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                                                            ),
                                                            onChanged: (v) => setSheetState(() => searchQuery = v),
                                                          ),
                                                          const SizedBox(height: 8),
                                                          Row(
                                                            children: [
                                                              FilterChip(
                                                                label: const Text('All Staff', style: TextStyle(fontSize: 11)),
                                                                selected: selectedRoleFilter == 'all',
                                                                onSelected: (_) => setSheetState(() => selectedRoleFilter == 'all'),
                                                              ),
                                                              const SizedBox(width: 6),
                                                              FilterChip(
                                                                label: const Text('Nurses', style: TextStyle(fontSize: 11)),
                                                                selected: selectedRoleFilter == 'nurse',
                                                                onSelected: (_) => setSheetState(() => selectedRoleFilter == 'nurse'),
                                                              ),
                                                              const SizedBox(width: 6),
                                                              FilterChip(
                                                                label: const Text('Doctors / Clinicians', style: TextStyle(fontSize: 11)),
                                                                selected: selectedRoleFilter == 'doctor',
                                                                onSelected: (_) => setSheetState(() => selectedRoleFilter == 'doctor'),
                                                              ),
                                                            ],
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    const Divider(height: 1),
                                                    Expanded(
                                                      child: filtered.isEmpty
                                                          ? Center(
                                                              child: Text(
                                                                'No matching staff found',
                                                                style: TextStyle(color: isDark ? Colors.grey[400] : Colors.grey[600]),
                                                              ),
                                                            )
                                                          : ListView.separated(
                                                              itemCount: filtered.length,
                                                              separatorBuilder: (_, __) => const Divider(height: 1),
                                                              itemBuilder: (context, i) {
                                                                final u = filtered[i];
                                                                return ListTile(
                                                                  leading: CircleAvatar(
                                                                    backgroundColor: const Color(0xFF0D9488).withValues(alpha: 0.15),
                                                                    child: Icon(
                                                                      u.isDoctor ? LucideIcons.stethoscope : LucideIcons.userCheck,
                                                                      size: 18,
                                                                      color: const Color(0xFF0D9488),
                                                                    ),
                                                                  ),
                                                                  title: Text(
                                                                    u.displayName,
                                                                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                                                                  ),
                                                                  subtitle: Text(
                                                                    '${authCtrl.getRoleDisplayName(u.role)} • ${u.email}',
                                                                    style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[400] : Colors.grey[600]),
                                                                  ),
                                                                  onTap: () => Navigator.of(context).pop(u),
                                                                );
                                                              },
                                                            ),
                                                    ),
                                                  ],
                                                ),
                                              );
                                            },
                                          );
                                        },
                                      );

                                      if (picked != null) {
                                        setState(() {
                                          selectedRecorderId = picked.uid;
                                        });
                                      }
                                    },
                                  ),
                                ],
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 6),
                                child: Divider(height: 1),
                              ),
                              Row(
                                children: [
                                  Icon(
                                    LucideIcons.shieldCheck,
                                    size: 13,
                                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'Entry Created By: ',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                                    ),
                                  ),
                                  Text(
                                    creatorName,
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w600,
                                      color: isDark ? Colors.grey[200] : const Color(0xFF334155),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        );
                      },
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
                                currentWeight = ClinicalNumber.parse(val);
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
                                currentHeight = ClinicalNumber.parse(val);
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
                                currentMuac = ClinicalNumber.parse(val);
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
                        // A decimal comma is read ("12,5"); anything else
                        // that is not a number is refused by name, not saved
                        // as if the field were empty.
                        final unreadable = ClinicalNumber.unreadable(decimals: {
                          'Weight': weightCtrl.text,
                          'Height': heightCtrl.text,
                          'MUAC': muacCtrl.text,
                          'Head circumference': headCtrl.text,
                          'Waist': waistCtrl.text,
                          'Hip': hipCtrl.text,
                          'Skinfold': skinfoldCtrl.text,
                        });
                        if (unreadable.isNotEmpty) {
                          AppToast.error('Check the numbers', ClinicalNumber.unreadableMessage(unreadable));
                          return;
                        }
                        final weight = ClinicalNumber.parse(weightCtrl.text);
                        final height = ClinicalNumber.parse(heightCtrl.text);
                        final muac = ClinicalNumber.parse(muacCtrl.text);
                        final head = ClinicalNumber.parse(headCtrl.text);
                        final waist = ClinicalNumber.parse(waistCtrl.text);
                        final hip = ClinicalNumber.parse(hipCtrl.text);
                        final skinfold = ClinicalNumber.parse(skinfoldCtrl.text);
                        final notes = notesCtrl.text.trim();

                        if (weight == null && height == null && muac == null && head == null && waist == null) {
                          AppToast.snackbar(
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
                            recordedById: selectedRecorderId ?? existing?.recordedById ?? authCtrl.user.value?.uid,
                            createdBy: existing?.createdBy ?? authCtrl.user.value?.uid,
                          );

                          if (existing != null) {
                            await patientCtrl.updateAnthropometricMeasurement(measurement);
                          } else {
                            await patientCtrl.addAnthropometricMeasurement(measurement);
                          }
                          if (context.mounted) {
                            Navigator.pop(dialogContext);
                          }
                        } on Object {
                          // The controller said why; the dialog stays open
                          // with the measurements in it.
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
