import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_entry.dart';
import '../../../../../design_system/design_system.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../../controllers/encounter_draft_workspace.dart';
import '../../../controllers/patient_controller.dart';

/// One note in a short list: its type, who wrote it and when, and whether
/// it is signed. Tapping it opens it.
class EncounterNoteRow extends StatelessWidget {
  final ClinicalEntry note;
  final String typeName;
  final VoidCallback onOpen;

  const EncounterNoteRow({
    super.key,
    required this.note,
    required this.typeName,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isDraft = note.status == ClinicalNoteStatus.draft;
    return InkWell(
      key: ValueKey('encounter-note-${note.id}'),
      onTap: onOpen,
      borderRadius: AppRadius.buttonAll,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(typeName, style: context.text.cardTitle),
                  Text(
                    '${note.authorName} · '
                    '${DateFormat('d MMM yyyy, HH:mm').format(note.createdAt)}',
                    style: context.text.caption,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            AppBadge(
              label: note.status.displayName,
              color: isDraft ? colors.warningStrong : colors.successStrong,
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens [note]: a draft in the composer, to carry on writing it; anything
/// else through [onRead], where a note is read.
void openEncounterNote(
  BuildContext context,
  EncounterDraftWorkspace workspace,
  ClinicalEntry note, {
  required VoidCallback onRead,
}) {
  if (note.status == ClinicalNoteStatus.draft) {
    workspace.open(note, screenWidth: MediaQuery.sizeOf(context).width);
    return;
  }
  onRead();
}

/// The latest notes written on an encounter, newest first, with the way to
/// all of them.
///
/// For a board that writes one note in place (the ER assessment) and needs
/// the rest of the visit's notes in view: the nurse's, a consult, an
/// addendum. Notes entered in error are left out, as the Notes tab leaves
/// them out of its list.
class EncounterRecentNotes extends StatelessWidget {
  final String encounterId;

  /// How many are listed; the rest are a tap away.
  final int limit;

  /// Opens the encounter's Notes, where every note is read.
  final VoidCallback onOpenNotes;

  /// A note the board already shows itself, left out of this list. Null to
  /// list every note.
  final bool Function(ClinicalEntry note)? exclude;

  const EncounterRecentNotes({
    super.key,
    required this.encounterId,
    required this.onOpenNotes,
    this.limit = 3,
    this.exclude,
  });

  /// What a note is called: the hospital's name for its type when the
  /// catalogue has one, the app's own otherwise.
  static String typeNameOf(ClinicalEntry note) {
    if (Get.isRegistered<PatientController>()) {
      for (final t in Get.find<PatientController>().noteTypes) {
        if (t.code == note.typeCode) return t.name;
      }
    }
    return note.type.displayName;
  }

  @override
  Widget build(BuildContext context) {
    final session = PatientScope.sessionOrFocused(context);
    return AppCard(
      key: const Key('encounter-recent-notes'),
      child: Obx(() {
        final notes = [
          for (final n in session.selectedEncounterClinicalEntries)
            if (n.encounterId == encounterId &&
                n.status != ClinicalNoteStatus.enteredInError &&
                !(exclude?.call(n) ?? false))
              n,
        ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        final shown = notes.take(limit).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AppSectionHeader(
              title: 'Notes on this visit',
              icon: LucideIcons.fileText,
              trailing: Text('${notes.length}', style: context.text.caption),
            ),
            const SizedBox(height: AppSpacing.sm),
            if (notes.isEmpty)
              Text('None written yet.', style: context.text.caption)
            else
              for (final n in shown)
                EncounterNoteRow(
                  note: n,
                  typeName: typeNameOf(n),
                  onOpen: () => openEncounterNote(
                    context,
                    session.draftWorkspace(encounterId),
                    n,
                    onRead: onOpenNotes,
                  ),
                ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                key: const Key('encounter-recent-notes-all'),
                onPressed: onOpenNotes,
                icon: const Icon(
                  LucideIcons.fileText,
                  size: AppDimensions.iconSm,
                ),
                label: Text(
                  notes.length > shown.length
                      ? 'All ${notes.length} notes'
                      : 'Open Notes',
                ),
              ),
            ),
          ],
        );
      }),
    );
  }
}
