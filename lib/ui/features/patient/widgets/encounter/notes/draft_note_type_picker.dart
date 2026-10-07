import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_authorship.dart';
import '../../../../../../data/models/clinical_entry.dart';
import '../../../../../../data/models/clinical_note_type.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../controllers/encounter_draft_workspace.dart';
import '../../../controllers/patient_controller.dart';
import '../../clinical_note_composer.dart' show offeredNoteTypes;
import '../../../../../design_system/design_system.dart';

/// A clear, seamless dropdown on the draft tab heading that allows clinicians
/// to inspect available clinical note types and switch templates instantly.
class DraftNoteTypePicker extends StatelessWidget {
  final ClinicalEntry note;
  final EncounterDraftWorkspace workspace;
  final bool isDark;
  final bool canEdit;
  final ClinicalAuthor? author;

  const DraftNoteTypePicker({
    super.key,
    required this.note,
    required this.workspace,
    required this.isDark,
    this.canEdit = true,
    this.author,
  });

  IconData _iconForCode(String code) {
    if (ClinicalEntryType.isKnownCode(code)) {
      return ClinicalEntryType.fromString(code).icon;
    }
    return LucideIcons.fileText;
  }

  /// The note type's own hue (a meaning hue kept on the model), or muted for
  /// a type the app does not know.
  Color _colorForCode(BuildContext context, String code) {
    if (ClinicalEntryType.isKnownCode(code)) {
      return ClinicalEntryType.fromString(code).color;
    }
    return context.colors.textMuted;
  }

  String _currentTypeName(List<ClinicalNoteTypeDefinition> catalogue) {
    final match = catalogue.firstWhereOrNull((t) => t.code == note.typeCode);
    if (match != null) return match.name;
    return note.type.displayName;
  }

  String _subtitleForType(ClinicalNoteTypeDefinition def) {
    if (def.description != null && def.description!.trim().isNotEmpty) {
      return def.description!;
    }
    switch (def.code) {
      case 'clinicalProgress':
        return 'SOAP format: Subjective, Objective, Assessment, Plan';
      case 'nurseProgress':
        return 'Shift handover, nursing assessment & interventions';
      case 'initialAssessment':
        return 'First clinical assessment, triage & initial impression';
      case 'fullHxEx':
        return 'Comprehensive H&P, review of systems & physical exam';
      case 'consultation':
        return 'Specialty opinion, referral question & recommendations';
      case 'genericNote':
        return 'Flexible freeform clinical note with custom sections';
      default:
        if (def.sections.isNotEmpty) {
          return def.sections.map((s) => s.title).join(' • ');
        }
        return 'Clinical note template';
    }
  }

  List<PopupMenuEntry<ClinicalNoteTypeDefinition>> _buildMenuItems(
    BuildContext context,
    List<ClinicalNoteTypeDefinition> offered,
  ) {
    final colors = context.colors;
    final items = <PopupMenuEntry<ClinicalNoteTypeDefinition>>[];

    // Header Item
    items.add(
      PopupMenuItem<ClinicalNoteTypeDefinition>(
        enabled: false,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.mdPlus),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Icon(
                  LucideIcons.filePenLine,
                  size: AppDimensions.iconXs,
                  color: colors.accent,
                ),
                const SizedBox(width: AppSpacing.xsPlus),
                Flexible(
                  child: Text(
                    'CHANGE NOTE TYPE',
                    style: context.text.overline.copyWith(color: colors.accent),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Select template format and structure for this draft',
              style: context.text.caption,
            ),
          ],
        ),
      ),
    );

    items.add(const PopupMenuDivider(height: 1));

    // Note types list
    for (final typeDef in offered) {
      final isCurrent = typeDef.code == note.typeCode;
      final icon = _iconForCode(typeDef.code);
      final color = _colorForCode(context, typeDef.code);
      final subtitle = _subtitleForType(typeDef);

      items.add(
        PopupMenuItem<ClinicalNoteTypeDefinition>(
          value: typeDef,
          height: 48,
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.smPlus,
            vertical: AppSpacing.xxs,
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: isCurrent ? colors.selected : null,
              borderRadius: AppRadius.badgeAll,
              border: isCurrent
                  ? Border.all(color: AppColors.tintBorder(colors.accent))
                  : null,
            ),
            child: Row(
              children: [
                AppIconTile(
                  icon: icon,
                  color: color,
                  size: AppIconTileSize.small,
                ),
                const SizedBox(width: AppSpacing.smPlus),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Wrap(
                        spacing: AppSpacing.xsPlus,
                        runSpacing: AppSpacing.xxs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            typeDef.name,
                            style: context.text.label.copyWith(
                              fontWeight: isCurrent
                                  ? FontWeight.w700
                                  : FontWeight.w600,
                              color: isCurrent
                                  ? colors.accent
                                  : colors.textPrimary,
                            ),
                          ),
                          if (isCurrent)
                            AppBadge(label: 'Active', color: colors.accent),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(subtitle, style: context.text.caption),
                    ],
                  ),
                ),
                if (isCurrent) ...[
                  const SizedBox(width: AppSpacing.sm),
                  Icon(
                    LucideIcons.check,
                    size: AppDimensions.iconSm,
                    color: colors.success,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    return items;
  }

  Future<void> _handleSelect(
    BuildContext context,
    ClinicalNoteTypeDefinition selectedType,
  ) async {
    if (selectedType.code == note.typeCode) return;

    if (!canEdit) {
      AppToast.warning(
        'Read-only',
        'You do not have permission to edit this encounter.',
      );
      return;
    }

    final effectiveAuthor =
        author ??
        (Get.isRegistered<AuthController>()
            ? ClinicalAuthor.of(Get.find<AuthController>().user.value)
            : null);

    if (effectiveAuthor == null) {
      AppToast.error('Cannot change note type', ClinicalAuthor.refusalMessage);
      return;
    }

    // If substantial text was written, confirm before switching templates
    final currentDoc = workspace.composer.value?.note.document ?? '';
    final hasContent = currentDoc.trim().length > 30;

    if (hasContent && context.mounted) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              Icon(
                LucideIcons.sparkles,
                size: AppDimensions.iconMd,
                color: ctx.colors.accent,
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(child: Text('Switch to ${selectedType.name}?')),
            ],
          ),
          content: Text(
            'Changing to "${selectedType.name}" will update the section headings to this template format.\n\nYour existing written text will be preserved in the draft.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Switch Template'),
            ),
          ],
        ),
      );

      if (confirmed != true) return;
    }

    // The workspace says why when it could not; only a change that happened
    // is reported as one.
    if (!await workspace.switchNoteType(
      selectedType,
      author: effectiveAuthor,
    )) {
      return;
    }

    AppToast.success(
      'Note template changed',
      'Switched to ${selectedType.name}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.isRegistered<PatientController>()
        ? Get.find<PatientController>()
        : null;
    final catalogue = (patientCtrl != null && patientCtrl.noteTypes.isNotEmpty)
        ? patientCtrl.noteTypes.toList()
        : ClinicalNoteTypeDefinition.seeded();

    final authCtrl = Get.isRegistered<AuthController>()
        ? Get.find<AuthController>()
        : null;
    final offered = offeredNoteTypes(
      catalogue,
      can: (p) => authCtrl?.can(p) ?? true,
    );

    final currentName = _currentTypeName(catalogue);
    final currentIcon = _iconForCode(note.typeCode);
    final currentColor = _colorForCode(context, note.typeCode);
    final colors = context.colors;

    return PopupMenuButton<ClinicalNoteTypeDefinition>(
      tooltip: 'Change note type (Current: $currentName)',
      offset: const Offset(0, 26),
      elevation: 8,
      constraints: const BoxConstraints(minWidth: 320, maxWidth: 360),
      onSelected: (selectedType) => _handleSelect(context, selectedType),
      itemBuilder: (context) => _buildMenuItems(context, offered),
      child: MouseRegion(
        cursor: canEdit ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xsPlus,
            vertical: AppSpacing.xxs,
          ),
          decoration: BoxDecoration(
            color: colors.inset,
            borderRadius: AppRadius.badgeAll,
            border: Border.all(color: colors.borderStrong),
          ),
          // The name gives way before the row overflows; at most its cap,
          // which grows with the text. The full name is in the tooltip.
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                currentIcon,
                size: AppDimensions.iconXs,
                color: currentColor,
              ),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: AppDimensions.scaled(context, 130),
                  ),
                  child: Text(
                    currentName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label.copyWith(
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xxs),
              Icon(
                LucideIcons.chevronDown,
                size: AppDimensions.iconXs,
                color: colors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
