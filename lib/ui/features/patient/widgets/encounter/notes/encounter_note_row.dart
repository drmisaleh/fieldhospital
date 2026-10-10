import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_entry.dart';
import '../../../../../design_system/design_system.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../../controllers/encounter_draft_workspace.dart';
import '../../../controllers/patient_controller.dart';
import '../../clinical_note_composer_sheet.dart';
import '../../embedded_clinical_note_composer.dart' show openDraftOf;

/// One note in a short list: its type, who wrote it and when, and whether
/// it is signed. Tapping it opens it. An addendum sits indented under the
/// note it adds to.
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
        padding: EdgeInsetsDirectional.only(
          top: AppSpacing.xs,
          bottom: AppSpacing.xs,
          start: note.isAddendum ? AppSpacing.lg : 0,
        ),
        child: Row(
          children: [
            if (note.isAddendum) ...[
              Icon(
                LucideIcons.cornerDownRight,
                size: AppDimensions.iconSm,
                color: colors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xs),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    note.isAddendum ? 'Addendum' : typeName,
                    style: context.text.cardTitle,
                  ),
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

/// Opens [note]: a draft in the composer, to carry on writing it; a signed
/// note to be read where it is, with an addendum or a withdrawal offered to
/// whoever may make one.
void openEncounterNote(
  BuildContext context,
  EncounterDraftWorkspace workspace,
  ClinicalEntry note,
) {
  if (note.status == ClinicalNoteStatus.draft) {
    workspace.open(note, screenWidth: MediaQuery.sizeOf(context).width);
    return;
  }
  ClinicalNoteComposerSheet.show(context: context, note: note);
}

/// The latest notes written on an encounter, newest first, each with its
/// addenda under it, and the way to all of them.
///
/// For a board that writes one note in place (the ER assessment, the clinic
/// SOAP note) and needs the rest of the visit's notes in view: the one it
/// signed, the nurse's, a consult. A signed note opens to be read, and is
/// where an addendum to it is written. Notes entered in error are left out,
/// as the Notes tab leaves them out of its list.
class EncounterRecentNotes extends StatelessWidget {
  final String encounterId;

  /// How many are listed; the rest are a tap away.
  final int limit;

  /// Opens the encounter's Notes, where every note is read.
  final VoidCallback onOpenNotes;

  /// The type of note the board writes in place, in its own composer. The
  /// draft that composer is editing is left out, not listed twice; once
  /// signed it is listed like any other. Null to list every note.
  final ClinicalEntryType? inPlaceType;

  /// The catalogue code of the note written in place, when it is a
  /// catalogue type (the trauma assessment), which [inPlaceType] alone
  /// cannot tell from another generic-shaped note.
  final String? inPlaceTypeCode;

  const EncounterRecentNotes({
    super.key,
    required this.encounterId,
    required this.onOpenNotes,
    this.limit = 3,
    this.inPlaceType,
    this.inPlaceTypeCode,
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
        final entries = session.selectedEncounterClinicalEntries.toList();
        final type = inPlaceType;
        final inPlace = type == null
            ? null
            : openDraftOf(entries, type, encounterId,
                typeCode: inPlaceTypeCode);
        final listed = [
          for (final n in entries)
            if (n.encounterId == encounterId &&
                n.status != ClinicalNoteStatus.enteredInError &&
                !identical(n, inPlace))
              n,
        ];
        final notes = [
          for (final n in listed)
            if (!n.isAddendum) n,
        ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        // Under each note, its addenda in the order they were written.
        final addenda = <String, List<ClinicalEntry>>{};
        for (final n in listed) {
          final parent = n.parentNoteId;
          if (parent != null) (addenda[parent] ??= []).add(n);
        }
        for (final list in addenda.values) {
          list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
        }
        final shown = notes.take(limit).toList();
        Widget row(ClinicalEntry n) => EncounterNoteRow(
          note: n,
          typeName: typeNameOf(n),
          onOpen: () => openEncounterNote(
            context,
            session.draftWorkspace(encounterId),
            n,
          ),
        );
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
              for (final n in shown) ...[
                row(n),
                for (final a in addenda[n.id] ?? const <ClinicalEntry>[])
                  row(a),
              ],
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
