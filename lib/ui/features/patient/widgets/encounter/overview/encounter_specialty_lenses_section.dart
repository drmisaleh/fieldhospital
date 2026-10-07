import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../app/routes/app_links.dart';
import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/clinical_module.dart';
import '../../../controllers/patient_controller.dart';
import '../../../../../design_system/design_system.dart';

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

  final colors = context.colors;

  return SizedBox(
    width: double.infinity,
    child: AppCard(
      padding: const EdgeInsets.all(AppSpacing.mdPlus),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppSectionHeader(
            icon: LucideIcons.sparkles,
            title: 'Active Specialty Care Modules',
            color: colors.accent,
            tintTitle: false,
            trailing: AppBadge(
              label: '${modules.length} Active',
              color: colors.accent,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.smPlus,
            children: modules.map((mod) {
              return _buildModuleLensCard(context, mod, onGoToTab);
            }).toList(),
          ),
        ],
      ),
    ),
  );
}

Widget _buildModuleLensCard(
  BuildContext context,
  ClinicalModule mod,
  void Function(EncounterTab) onGoToTab,
) {
  final def = mod.definition;
  // The module's own hue says which module it is. A fixed width: the lens
  // cards sit in a Wrap, and the overview's column minimums assume 280.
  return Container(
    width: 280,
    padding: AppInsets.cardDense,
    decoration: BoxDecoration(
      color: AppColors.tint(def.accent),
      borderRadius: AppRadius.buttonAll,
      border: Border.all(color: AppColors.tintBorder(def.accent)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(def.icon, size: AppDimensions.iconSm, color: def.accent),
            const SizedBox(width: AppSpacing.xsPlus),
            Expanded(
              child: Text(
                def.displayName,
                style: AppTypography.cardTitle.copyWith(color: def.accent),
              ),
            ),
            if (def.tab != null)
              TextButton(
                key: ValueKey('open-${mod.wire}-tab-btn'),
                style: AppButtonStyles.dense().merge(
                  TextButton.styleFrom(foregroundColor: def.accent),
                ),
                onPressed: () => onGoToTab(def.tab!),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Open Tab'),
                    SizedBox(width: AppSpacing.xxs),
                    Icon(LucideIcons.arrowRight, size: AppDimensions.iconXs),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          def.description,
          style: context.text.caption.copyWith(color: context.colors.textBody),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );
}
