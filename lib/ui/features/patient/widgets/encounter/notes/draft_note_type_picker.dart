import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../common/widgets/app_toast.dart';
import '../../../../../../data/models/clinical_authorship.dart';
import '../../../../../../data/models/clinical_entry.dart';
import '../../../../../../data/models/clinical_note_type.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../controllers/encounter_draft_workspace.dart';
import '../../../controllers/patient_controller.dart';
import '../../clinical_note_composer.dart' show offeredNoteTypes;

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

  Color _colorForCode(String code) {
    if (ClinicalEntryType.isKnownCode(code)) {
      return ClinicalEntryType.fromString(code).color;
    }
    return const Color(0xFF64748B);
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
    final items = <PopupMenuEntry<ClinicalNoteTypeDefinition>>[];

    // Header Item
    items.add(
      PopupMenuItem<ClinicalNoteTypeDefinition>(
        enabled: false,
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Row(
              children: [
                Icon(
                  LucideIcons.filePenLine,
                  size: 12,
                  color: Color(0xFF0D9488),
                ),
                SizedBox(width: 6),
                Text(
                  'CHANGE NOTE TYPE',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: Color(0xFF0D9488),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              'Select template format and structure for this draft',
              style: TextStyle(
                fontSize: 10.5,
                color:
                    isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
              ),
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
      final color = _colorForCode(typeDef.code);
      final subtitle = _subtitleForType(typeDef);

      items.add(
        PopupMenuItem<ClinicalNoteTypeDefinition>(
          value: typeDef,
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: isCurrent
                  ? (isDark
                        ? const Color(0xFF0D9488).withValues(alpha: 0.15)
                        : const Color(0xFFF0FDFA))
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              border: isCurrent
                  ? Border.all(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.4),
                      width: 1,
                    )
                  : null,
            ),
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Center(
                    child: Icon(icon, size: 14, color: color),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              typeDef.name,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: isCurrent
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: isCurrent
                                    ? const Color(0xFF0D9488)
                                    : (isDark
                                          ? Colors.white
                                          : const Color(0xFF0F172A)),
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isCurrent) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF0D9488,
                                ).withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'Active',
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0D9488),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (isCurrent) ...[
                  const SizedBox(width: 8),
                  const Icon(
                    LucideIcons.check,
                    size: 15,
                    color: Color(0xFF10B981),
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
              const Icon(
                LucideIcons.sparkles,
                size: 18,
                color: Color(0xFF0D9488),
              ),
              const SizedBox(width: 8),
              Text('Switch to ${selectedType.name}?'),
            ],
          ),
          content: Text(
            'Changing to "${selectedType.name}" will update the section headings to this template format.\n\nYour existing written text will be preserved in the draft.',
            style: const TextStyle(fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
              ),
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
    if (!await workspace.switchNoteType(selectedType, author: effectiveAuthor)) {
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
    final currentColor = _colorForCode(note.typeCode);

    return PopupMenuButton<ClinicalNoteTypeDefinition>(
      tooltip: 'Change note type (Current: $currentName)',
      offset: const Offset(0, 26),
      elevation: 8,
      constraints: const BoxConstraints(minWidth: 320, maxWidth: 360),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
        ),
      ),
      color: isDark ? const Color(0xFF1E293B) : Colors.white,
      onSelected: (selectedType) => _handleSelect(context, selectedType),
      itemBuilder: (context) => _buildMenuItems(context, offered),
      child: MouseRegion(
        cursor: canEdit ? SystemMouseCursors.click : SystemMouseCursors.basic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFCBD5E1),
              width: 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(currentIcon, size: 11.5, color: currentColor),
              const SizedBox(width: 4.5),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 130),
                child: Text(
                  currentName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Icon(
                LucideIcons.chevronDown,
                size: 10.5,
                color: isDark
                    ? const Color(0xFF94A3B8)
                    : const Color(0xFF64748B),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
