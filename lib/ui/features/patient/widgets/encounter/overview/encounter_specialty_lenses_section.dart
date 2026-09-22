import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/clinical_module.dart';
import '../../../controllers/patient_controller.dart';

/// A card per clinical module attached to this chart - burns, maternity,
/// trauma - each one a door to the tab that module brought with it.
///
/// The row only appears when a module is attached, so on an ordinary chart it
/// costs nothing.

Widget buildEncounterSpecialtyLensesSection(
  BuildContext context,
  Patient patient,
  ClinicalService encounter,
  PatientController patientCtrl,
  void Function(EncounterTab) onGoToTab,
) {
  final modules = patientCtrl.modulesFor(encounter, patient);
  if (modules.isEmpty) return const SizedBox.shrink();

  final isDark = Theme.of(context).brightness == Brightness.dark;

  return Container(
    width: double.infinity,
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
            const Icon(LucideIcons.sparkles, size: 16, color: Color(0xFF0D9488)),
            const SizedBox(width: 8),
            const Text(
              'Active Specialty Care Modules',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '${modules.length} Active',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0D9488),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: modules.map((mod) {
            return _buildModuleLensCard(mod, isDark, onGoToTab);
          }).toList(),
        ),
      ],
    ),
  );
}

Widget _buildModuleLensCard(ClinicalModule mod, bool isDark,
    void Function(EncounterTab) onGoToTab) {
  final def = mod.definition;
  return Container(
    width: 280,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: def.accent.withValues(alpha: isDark ? 0.12 : 0.05),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: def.accent.withValues(alpha: 0.25)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(def.icon, size: 16, color: def.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                def.displayName,
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: def.accent,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (def.tab != null)
              TextButton(
                key: ValueKey('open-${mod.name}-tab-btn'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  visualDensity: VisualDensity.compact,
                  foregroundColor: def.accent,
                ),
                onPressed: () => onGoToTab(def.tab!),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Open Tab', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                    SizedBox(width: 2),
                    Icon(LucideIcons.arrowRight, size: 12),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          def.description,
          style: TextStyle(fontSize: 11, color: isDark ? Colors.grey[300] : Colors.grey[700]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );
}
