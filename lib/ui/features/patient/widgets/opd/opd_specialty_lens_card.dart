import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/clinical_module_page.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// The modules attached to an OPD visit, and the way to their records.
///
/// This card holds no clinical state and shows no findings. It used to carry
/// its own forms for each module, prefilled with normal findings and saved
/// nowhere, so a clinician could fill one in and believe it was on the chart.
/// A module's findings belong on that module's record — the same page the
/// full chart shows as its tab ([ClinicalModulePage]) — so the card only
/// names each module and opens that page. A general examination is written
/// in the SOAP note.
class OpdSpecialtyLensCard extends StatelessWidget {
  final ClinicalService encounter;
  final Patient patient;
  final List<ClinicalModule> activeModules;

  /// Whether the clinician may document on this visit. The module pages
  /// check their own permissions, so the card offers them either way: a
  /// record is still worth reading when it cannot be written.
  final bool canEdit;

  const OpdSpecialtyLensCard({
    super.key,
    required this.encounter,
    required this.patient,
    required this.activeModules,
    this.canEdit = true,
  });

  @override
  Widget build(BuildContext context) {
    if (activeModules.isEmpty) return const SizedBox.shrink();

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            icon: LucideIcons.layers,
            title: 'Specialty records',
            tintTitle: false,
            subtitle:
                'Each module keeps its own record on the chart. Nothing is '
                'written on this card.',
          ),
          for (final module in activeModules) ...[
            const SizedBox(height: AppSpacing.md),
            _ModuleRecordRow(
              module: module,
              patient: patient,
              encounter: encounter,
            ),
          ],
        ],
      ),
    );
  }
}

/// One attached module: what it records, and the buttons that open it.
class _ModuleRecordRow extends StatelessWidget {
  final ClinicalModule module;
  final Patient patient;
  final ClinicalService encounter;

  const _ModuleRecordRow({
    required this.module,
    required this.patient,
    required this.encounter,
  });

  @override
  Widget build(BuildContext context) {
    final definition = module.definition;
    final tab = definition.tab;
    return AppInset(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AppIconTile(icon: definition.icon, color: definition.accent),
              const SizedBox(width: AppSpacing.smPlus),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      definition.displayName,
                      style: context.text.cardTitle.copyWith(
                        color: definition.accent,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(definition.description, style: context.text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => _openRecord(context),
                icon: const Icon(
                  LucideIcons.squarePen,
                  size: AppDimensions.iconSm,
                ),
                label: Text('Open ${definition.displayName} record'),
              ),
              if (tab != null)
                TextButton.icon(
                  onPressed: () =>
                      context.go(AppLinks.encounter(encounter.id, tab: tab)),
                  icon: const Icon(
                    LucideIcons.externalLink,
                    size: AppDimensions.iconSm,
                  ),
                  label: const Text('Open chart tab'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openRecord(BuildContext context) {
    // A dialog's route sits above the chart, outside its PatientScope. Carry
    // the scope across so the page binds to this patient's session rather
    // than whichever chart happens to be focused.
    final scope = context.getInheritedWidgetOfExactType<PatientScope>();
    return showAppDialog<void>(
      context: context,
      builder: (_) {
        Widget page = ClinicalModulePage(
          module: module,
          patient: patient,
          encounter: encounter,
        );
        if (scope != null) {
          page = PatientScope(patientId: scope.patientId, child: page);
        }
        return _ModuleRecordDialog(definition: module.definition, page: page);
      },
    );
  }
}

/// A large dialog with a bounded height, for a module page that scrolls
/// itself.
///
/// Not an [AppDialog]: that one wraps its body in a scroll view, and a page
/// with its own scroll view needs a fixed height to live in. The shell is the
/// theme's `Dialog` (its colour and corners); the header is the same icon
/// tile, title and close button [AppDialog] draws.
class _ModuleRecordDialog extends StatelessWidget {
  final ClinicalModuleDefinition definition;
  final Widget page;

  const _ModuleRecordDialog({required this.definition, required this.page});

  /// How much of the screen's height the dialog takes.
  static const double _heightFraction = 0.88;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.all(AppSpacing.lg),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: math.min(size.width, AppDimensions.dialogXLarge),
        height: size.height * _heightFraction,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.xl,
                AppSpacing.lg,
                AppSpacing.sm,
                AppSpacing.md,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIconTile(
                    icon: definition.icon,
                    color: definition.accent,
                    size: AppIconTileSize.large,
                  ),
                  const SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${definition.displayName} record',
                          style: context.text.dialogTitle,
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          definition.description,
                          style: context.text.bodySmall.copyWith(
                            color: context.colors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close, size: AppDimensions.iconLg),
                    onPressed: () => Navigator.of(context).maybePop(),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: context.colors.border),
            Expanded(child: page),
          ],
        ),
      ),
    );
  }
}
