import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/clinical_service.dart';
import '../../controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// How the patient reached the hospital: who sent them, what they arrived in,
/// how they were moving, and who came with them.
///
/// Each field is a fixed set of choices rather than free text, because these
/// four answers are counted across every encounter in the reports.

void showEncounterEditArrivalInfoDialog(
  BuildContext context,
  ClinicalService encounter,
) {
  const List<Map<String, dynamic>> referralSources = [
    {'label': 'Home', 'icon': LucideIcons.house},
    {'label': 'Self-referred', 'icon': LucideIcons.user},
    {'label': 'Primary Care Clinic', 'icon': LucideIcons.building2},
    {'label': 'Outpatient Clinic', 'icon': LucideIcons.stethoscope},
    {'label': 'Other Hospital', 'icon': LucideIcons.hospital},
    {'label': 'Other', 'icon': LucideIcons.ellipsis},
  ];

  const List<Map<String, dynamic>> arrivalModes = [
    {'label': 'Walk-in', 'icon': LucideIcons.footprints},
    {'label': 'Private Vehicle', 'icon': LucideIcons.car},
    {'label': 'Ambulance', 'icon': LucideIcons.ambulance},
    {'label': 'Wheelchair Transport', 'icon': LucideIcons.accessibility},
    {'label': 'Police Vehicle', 'icon': LucideIcons.shieldCheck},
    {'label': 'Other', 'icon': LucideIcons.ellipsis},
  ];

  const List<Map<String, dynamic>> arrivalMobilities = [
    {'label': 'Walking independently', 'icon': LucideIcons.userCheck},
    {'label': 'Walking with assistance', 'icon': LucideIcons.hand},
    {'label': 'Wheelchair', 'icon': LucideIcons.accessibility},
    {'label': 'Stretcher', 'icon': LucideIcons.bed},
    {'label': 'Carried by Family', 'icon': LucideIcons.users},
    {'label': 'Carried by EMS', 'icon': LucideIcons.cross},
    {'label': 'Spine Board', 'icon': LucideIcons.square},
    {'label': 'Scoop Stretcher', 'icon': LucideIcons.layers},
    {'label': 'Bed Transfer', 'icon': LucideIcons.bedDouble},
    {'label': 'Other', 'icon': LucideIcons.ellipsis},
  ];

  const List<Map<String, dynamic>> accompaniedByOptions = [
    {'label': 'Alone', 'icon': LucideIcons.user},
    {'label': 'Family / Relative', 'icon': LucideIcons.users},
    {'label': 'Friends / Neighbor', 'icon': LucideIcons.userPlus},
    {'label': 'Police / Security', 'icon': LucideIcons.shieldCheck},
    {'label': 'EMS / Paramedics', 'icon': LucideIcons.ambulance},
    {'label': 'Bystander / Good Samaritan', 'icon': LucideIcons.heart},
    {'label': 'Other', 'icon': LucideIcons.ellipsis},
  ];

  final referralDetailsCtrl = TextEditingController();
  final modeDetailsCtrl = TextEditingController();
  final mobilityDetailsCtrl = TextEditingController();
  final accompaniedDetailsCtrl = TextEditingController();

  String parseSelection(
    String? raw,
    List<Map<String, dynamic>> options,
    TextEditingController detailsCtrl,
  ) {
    if (raw == null || raw.isEmpty) return '';
    final match = options.firstWhereOrNull((opt) => opt['label'] == raw);
    if (match != null) return raw;
    if (raw.startsWith('Other: ')) {
      detailsCtrl.text = raw.substring('Other: '.length);
      return 'Other';
    }
    if (raw.startsWith('Referred from ')) {
      detailsCtrl.text = raw.substring('Referred from '.length);
      return 'Other Hospital';
    }
    detailsCtrl.text = raw;
    return 'Other';
  }

  String? selectedReferral = parseSelection(
    encounter.referralSource,
    referralSources,
    referralDetailsCtrl,
  );
  String? selectedMode = parseSelection(
    encounter.arrivalMode,
    arrivalModes,
    modeDetailsCtrl,
  );
  String? selectedMobility = parseSelection(
    encounter.arrivalMobility,
    arrivalMobilities,
    mobilityDetailsCtrl,
  );
  String? selectedAccompanied = parseSelection(
    encounter.accompaniedBy,
    accompaniedByOptions,
    accompaniedDetailsCtrl,
  );

  final isDark = Theme.of(context).brightness == Brightness.dark;

  showDialog(
    context: context,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (context, setState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.actionBright.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    LucideIcons.truck,
                    color: AppTheme.actionBright,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                const Text('Edit Arrival Information'),
              ],
            ),
            content: SingleChildScrollView(
              child: SizedBox(
                width: 520,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Referral Source
                    Text(
                      '1. Referral Source (Where patient is arriving from)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.grey[300]
                            : const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: referralSources.map((item) {
                        final String label = item['label'] as String;
                        final IconData icon = item['icon'] as IconData;
                        final isSelected = selectedReferral == label;
                        return ChoiceChip(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icon,
                                size: 13,
                                color: isSelected
                                    ? Colors.white
                                    : (isDark
                                          ? Colors.grey[400]
                                          : const Color(0xFF64748B)),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.grey[200]
                                            : Colors.grey[800]),
                                ),
                              ),
                            ],
                          ),
                          selected: isSelected,
                          color: AppChip.fill(context, selected: AppTheme.actionBright, unselected: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF1F5F9)),
                          side: BorderSide(
                            color: isSelected
                                ? AppTheme.action
                                : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1)),
                          ),
                          onSelected: (selected) {
                            if (selected)
                              setState(() => selectedReferral = label);
                          },
                        );
                      }).toList(),
                    ),
                    if (selectedReferral == 'Other Hospital' ||
                        selectedReferral == 'Other') ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: referralDetailsCtrl,
                        decoration: InputDecoration(
                          labelText: selectedReferral == 'Other Hospital'
                              ? 'Specify Hospital Name *'
                              : 'Specify Referral Details *',
                          hintText: selectedReferral == 'Other Hospital'
                              ? 'e.g. Al-Shifa Hospital / Nasser Hospital'
                              : 'Enter details...',
                          prefixIcon: const Icon(
                            LucideIcons.hospital,
                            size: 16,
                          ),
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),

                    // 2. Mode of Arrival
                    Text(
                      '2. Mode of Arrival (Transport vehicle/method used)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.grey[300]
                            : const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: arrivalModes.map((item) {
                        final String label = item['label'] as String;
                        final IconData icon = item['icon'] as IconData;
                        final isSelected = selectedMode == label;
                        return ChoiceChip(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icon,
                                size: 13,
                                color: isSelected
                                    ? Colors.white
                                    : (isDark
                                          ? Colors.grey[400]
                                          : const Color(0xFF64748B)),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.grey[200]
                                            : Colors.grey[800]),
                                ),
                              ),
                            ],
                          ),
                          selected: isSelected,
                          color: AppChip.fill(context, selected: const Color(0xFF0D9488), unselected: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF1F5F9)),
                          side: BorderSide(
                            color: isSelected
                                ? const Color(0xFF0F766E)
                                : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1)),
                          ),
                          onSelected: (selected) {
                            if (selected)
                              setState(() => selectedMode = label);
                          },
                        );
                      }).toList(),
                    ),
                    if (selectedMode == 'Other') ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: modeDetailsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Specify Mode of Arrival Details *',
                          hintText: 'e.g. Helicopter / Boat / Scooter',
                          prefixIcon: Icon(LucideIcons.truck, size: 16),
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),

                    // 3. Arrival Mobility
                    Text(
                      '3. Arrival Mobility (Physical status upon entry)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.grey[300]
                            : const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: arrivalMobilities.map((item) {
                        final String label = item['label'] as String;
                        final IconData icon = item['icon'] as IconData;
                        final isSelected = selectedMobility == label;
                        return ChoiceChip(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icon,
                                size: 13,
                                color: isSelected
                                    ? Colors.white
                                    : (isDark
                                          ? Colors.grey[400]
                                          : const Color(0xFF64748B)),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.grey[200]
                                            : Colors.grey[800]),
                                ),
                              ),
                            ],
                          ),
                          selected: isSelected,
                          color: AppChip.fill(context, selected: const Color(0xFF8B5CF6), unselected: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF1F5F9)),
                          side: BorderSide(
                            color: isSelected
                                ? const Color(0xFF7C3AED)
                                : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1)),
                          ),
                          onSelected: (selected) {
                            if (selected)
                              setState(() => selectedMobility = label);
                          },
                        );
                      }).toList(),
                    ),
                    if (selectedMobility == 'Other') ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: mobilityDetailsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Specify Mobility Details *',
                          hintText: 'e.g. Immobile / Support device',
                          prefixIcon: Icon(LucideIcons.activity, size: 16),
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),

                    // 4. Accompanied By
                    Text(
                      '4. Accompanied By',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? Colors.grey[300]
                            : const Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: accompaniedByOptions.map((item) {
                        final String label = item['label'] as String;
                        final IconData icon = item['icon'] as IconData;
                        final isSelected = selectedAccompanied == label;
                        return ChoiceChip(
                          label: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                icon,
                                size: 13,
                                color: isSelected
                                    ? Colors.white
                                    : (isDark
                                          ? Colors.grey[400]
                                          : const Color(0xFF64748B)),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                label,
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: isSelected
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: isSelected
                                      ? Colors.white
                                      : (isDark
                                            ? Colors.grey[200]
                                            : Colors.grey[800]),
                                ),
                              ),
                            ],
                          ),
                          selected: isSelected,
                          color: AppChip.fill(context, selected: const Color(0xFFE11D48), unselected: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF1F5F9)),
                          side: BorderSide(
                            color: isSelected
                                ? const Color(0xFFBE123C)
                                : (isDark
                                      ? const Color(0xFF334155)
                                      : const Color(0xFFCBD5E1)),
                          ),
                          onSelected: (selected) {
                            if (selected)
                              setState(() => selectedAccompanied = label);
                          },
                        );
                      }).toList(),
                    ),
                    if (selectedAccompanied == 'Other') ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: accompaniedDetailsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Specify Accompanied Details *',
                          hintText: 'e.g. Neighbor / Bystander',
                          prefixIcon: Icon(LucideIcons.users, size: 16),
                          isDense: true,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
              ElevatedButton.icon(
                icon: const Icon(LucideIcons.check, size: 16),
                label: const Text('Save Arrival Info'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.actionBright,
                  foregroundColor: Colors.white,
                ),
                onPressed: () async {
                  String? computeVal(
                    String? selected,
                    TextEditingController details,
                  ) {
                    if (selected == null || selected.isEmpty) return null;
                    if (selected == 'Other' &&
                        details.text.trim().isNotEmpty) {
                      return 'Other: ${details.text.trim()}';
                    }
                    if (selected == 'Other Hospital' &&
                        details.text.trim().isNotEmpty) {
                      return 'Referred from ${details.text.trim()}';
                    }
                    return selected;
                  }

                  final updatedEncounter = encounter.copyWith(
                    referralSource: computeVal(
                      selectedReferral,
                      referralDetailsCtrl,
                    ),
                    arrivalMode: computeVal(selectedMode, modeDetailsCtrl),
                    arrivalMobility: computeVal(
                      selectedMobility,
                      mobilityDetailsCtrl,
                    ),
                    accompaniedBy: computeVal(
                      selectedAccompanied,
                      accompaniedDetailsCtrl,
                    ),
                  );

                  final patientCtrl = Get.find<PatientController>();
                  await patientCtrl.updateEncounter(
                    updatedEncounter,
                    before: encounter,
                  );

                  if (dialogCtx.mounted) {
                    Navigator.pop(dialogCtx);
                  }
                  AppToast.snackbar(
                    'Arrival Info Saved',
                    'Encounter arrival information updated successfully.',
                    snackPosition: SnackPosition.BOTTOM,
                  );
                },
              ),
            ],
          );
        },
      );
    },
  );
}

// --- HELPER: ACTIVE SPECIALTY MODULES (WARD ROUND SUMMARY) ---
