import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_narrative.dart';
import '../../../../data/models/smart_tools/smart_phrase.dart';
import '../../../../data/services/smart_tools/smart_link_resolver.dart';
import '../../../../data/services/smart_tools/smart_list_parser.dart';
import '../controllers/clinical_note_composer_controller.dart';
import 'smart_tools/smart_list_picker_sheet.dart';
import 'smart_tools/smart_phrase_autocomplete_overlay.dart';
import 'clinical_markdown_pdf.dart';
import 'smart_tools/clinical_markdown_view.dart';
import 'smart_tools/note_document.dart';
import 'smart_tools/clinical_copy_forward_dialog.dart';
import 'smart_tools/smart_text_editing_controller.dart';
import 'smart_tools/smart_tools_action_bar.dart';
import '../controllers/patient_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_authorship.dart';
import '../../../../data/models/clinical_note_type.dart';
import '../../common/widgets/app_toast.dart';

/// One writable section of a note.
class ComposerSection {
  /// The payload field this writes to.
  final String key;
  final String title;
  final String? hint;

  /// Tall sections get a multi-line field; a chief complaint does not need one.
  final int minLines;

  const ComposerSection({
    required this.key,
    required this.title,
    this.hint,
    this.minLines = 3,
  });
}

/// Human titles for the payload fields the eight note types use.
///
/// A field with no entry here still gets a section, titled from its own key —
/// a note type added to the catalogue after this build shipped should be
/// writable, not invisible.
const Map<String, String> _sectionTitles = {
  'chiefComplaint': 'Chief Complaint',
  'hpi': 'History of Present Illness',
  'pastMedicalHistory': 'Past Medical History',
  'allergies': 'Allergies',
  'currentMedications': 'Current Medications',
  'initialImpression': 'Initial Impression',
  'differentialDiagnosis': 'Differential Diagnosis',
  'subjective': 'Subjective',
  'objective': 'Objective',
  'assessment': 'Assessment',
  'plan': 'Plan',
  'patientCondition': 'Patient Condition',
  'title': 'Title',
  'content': 'Note',
  'notes': 'Notes',
  'summary': 'Summary',
  'recommendations': 'Recommendations',
  'familySocialHistory': 'Family & Social History',
  'rosNarrative': 'Review of Systems',
  'physicalExamNarrative': 'Physical Examination',
  'clinicalImpression': 'Clinical Impression',
  'assessmentAndPlan': 'Assessment & Plan',
  'nursingPlanHandover': 'Nursing Plan / Handover',
  'vitalSignsSummary': 'Vital Signs Summary',
  'reasonForConsultation': 'Reason for Consultation',
  'followUpDetails': 'Follow-up Details',
};

/// Fields short enough that a tall box would only invite a paragraph.
const Set<String> _singleLineKeys = {
  'title',
  'chiefComplaint',
  'shift',
  'specialty',
  'consultantName',
  'patientCondition',
};

/// Turns a key like `pastMedicalHistory` into `Past Medical History`.
String _titleFor(String key) {
  final known = _sectionTitles[key];
  if (known != null) return known;
  final spaced = key.replaceAllMapped(
    RegExp(r'(?<=[a-z0-9])([A-Z])'),
    (m) => ' ${m[1]}',
  );
  return spaced.isEmpty ? key : spaced[0].toUpperCase() + spaced.substring(1);
}

/// String fields that are codes, not prose.
///
/// A consultation's `status` serialises as the enum's name. Offered as a
/// section it would be free text, and `requestd` would silently fall back
/// to the default on the next read.
const Set<String> _codedKeys = {'status'};

/// Whether the composer is the editor for notes of this type.
///
/// True for every note type: the narrative ones outright, and initial
/// assessment and Full Hx & Ex with their examination and linked diagnoses
/// in a structured body beneath the sections. Diagnosis and plan/orders are
/// records, not notes, and keep their own editors.
bool composerAuthorsType(ClinicalEntryType type) => switch (type) {
  ClinicalEntryType.clinicalProgress ||
  ClinicalEntryType.nurseProgress ||
  ClinicalEntryType.consultation ||
  ClinicalEntryType.genericNote ||
  ClinicalEntryType.initialAssessment ||
  ClinicalEntryType.fullHxEx => true,
  ClinicalEntryType.diagnosis || ClinicalEntryType.planOrders => false,
};

/// An unsaved draft of [type] with every field blank, or null for a type
/// the composer does not author.
///
/// Blank rather than defaulted: a shift or a patient condition the
/// clinician did not choose would otherwise be signed as if they had.
ClinicalEntry? blankNoteDraft({
  required ClinicalEntryType type,
  required String encounterId,
  required String patientId,
  required ClinicalAuthor author,
  String? typeCode,
  List<NoteSectionSpec> sections = const [],
}) {
  // A catalogue-only type starts with an empty string under each of its
  // template's keys, so the composer shows every section from the first
  // keystroke; with no template, the generic narrative.
  if (typeCode != null && !ClinicalEntryType.isKnownCode(typeCode)) {
    return ClinicalEntry(
      id: '',
      encounterId: encounterId,
      patientId: patientId,
      type: ClinicalEntryType.genericNote,
      typeCode: typeCode,
      authorId: author.id,
      authorName: author.name,
      authorRole: author.role,
      status: ClinicalNoteStatus.draft,
      createdAt: DateTime.now(),
      freePayload: {
        if (sections.isEmpty) 'content': '',
        for (final s in sections) s.key: '',
      },
    );
  }
  ClinicalEntry base({
    InitialAssessmentData? initialAssessment,
    FullHxExData? fullHxEx,
    ClinicalProgressNoteData? clinicalProgress,
    NurseProgressNoteData? nurseProgress,
    ConsultationData? consultation,
    GenericNoteData? genericNote,
  }) => ClinicalEntry(
    id: '',
    encounterId: encounterId,
    patientId: patientId,
    type: type,
    typeCode: typeCode,
    authorId: author.id,
    authorName: author.name,
    authorRole: author.role,
    status: ClinicalNoteStatus.draft,
    createdAt: DateTime.now(),
    initialAssessment: initialAssessment,
    fullHxEx: fullHxEx,
    clinicalProgress: clinicalProgress,
    nurseProgress: nurseProgress,
    consultation: consultation,
    genericNote: genericNote,
  );

  switch (type) {
    case ClinicalEntryType.clinicalProgress:
      return base(
        clinicalProgress: ClinicalProgressNoteData(
          subjective: '',
          objective: '',
          assessment: '',
          plan: '',
          patientCondition: '',
        ),
      );
    case ClinicalEntryType.nurseProgress:
      return base(
        nurseProgress: NurseProgressNoteData(
          shift: '',
          nursingAssessment: '',
          interventions: '',
          vitalSignsSummary: '',
          nursingPlanHandover: '',
          patientCondition: '',
        ),
      );
    case ClinicalEntryType.consultation:
      return base(
        consultation: ConsultationData(
          specialty: '',
          consultantName: '',
          reasonForConsultation: '',
          assessment: '',
          recommendations: '',
          followUpDetails: '',
          status: ConsultationStatus.requested,
        ),
      );
    case ClinicalEntryType.genericNote:
      return base(
        genericNote: GenericNoteData(title: '', content: ''),
      );
    case ClinicalEntryType.initialAssessment:
      return base(
        initialAssessment: InitialAssessmentData(
          chiefComplaint: '',
          hpi: '',
          pastMedicalHistory: '',
          allergies: '',
          currentMedications: '',
          physicalExam: PhysicalExamData(generalAppearance: ''),
          initialImpression: '',
          differentialDiagnosis: '',
        ),
      );
    case ClinicalEntryType.fullHxEx:
      return base(
        fullHxEx: FullHxExData(
          chiefComplaint: '',
          hpi: '',
          pastMedicalHistory: '',
          familySocialHistory: '',
          allergies: '',
          currentMedications: '',
          rosNarrative: '',
          physicalExamNarrative: '',
          physicalExam: PhysicalExamData(generalAppearance: ''),
          clinicalImpression: '',
          differentialDiagnosis: '',
          assessmentAndPlan: '',
        ),
      );
    case ClinicalEntryType.diagnosis:
    case ClinicalEntryType.planOrders:
      return null;
  }
}

/// The catalogue types a clinician may start a note of, in catalogue order.
///
/// Active, authored by the composer — the eight built-in shapes minus
/// diagnosis and plan/orders, which are records — or added by the facility,
/// which document through the generic shape. A type that names an authoring
/// permission is offered only to somebody who holds it.
List<ClinicalNoteTypeDefinition> offeredNoteTypes(
  List<ClinicalNoteTypeDefinition> catalogue, {
  required bool Function(String permission) can,
}) {
  return [
    for (final t in catalogue)
      if (t.active &&
          (!t.hasBespokeShape ||
              composerAuthorsType(ClinicalEntryType.fromString(t.code))) &&
          (t.allowedPermission == null || can(t.allowedPermission!)))
        t,
  ]..sort(ClinicalNoteTypeDefinition.compare);
}

/// What to call [note]'s type: the catalogue's name when the catalogue is
/// loaded and knows the code, else the built-in name.
String noteTypeNameOf(ClinicalEntry note) {
  if (Get.isRegistered<PatientController>()) {
    final match = Get.find<PatientController>().noteTypes.firstWhereOrNull(
      (t) => t.code == note.typeCode,
    );
    if (match != null) return match.name;
  }
  return note.type.displayName;
}

/// A heading for [note]: a generic note's own title if it has one, else
/// its type's name. A transfer note with no title reads "Transfer Note",
/// not "Generic Note".
String noteTitleOf(ClinicalEntry note) {
  final title = note.genericNote?.title.trim() ?? '';
  if (note.type == ClinicalEntryType.genericNote && title.isNotEmpty) {
    return title;
  }
  return noteTypeNameOf(note);
}

/// The text sections of [note], in the order its payload lists them.
///
/// Only string fields. A payload also carries structured objects — an
/// examination, a set of orders — which have their own editors and are not
/// free text; those are shown by whatever the host puts in `structuredBody`.
List<ComposerSection> composerSectionsFor(
  ClinicalEntry note, {
  List<NoteSectionSpec>? template,
}) {
  // The shape's own fields, in the app's order: what the note can store.
  // Listed rather than read off the payload because a stored payload drops
  // its null fields — an assessment with no review of systems recorded
  // must still open with somewhere to write one.
  // A catalogue-only type stores a free map, so its template is its whole
  // shape: any keys, any number. Without a template, what the note holds.
  final free = note.hasCatalogueOnlyType;
  final shape = free
      ? <NoteSectionSpec>[
          for (final entry in note.payload.entries)
            if (entry.value is String)
              NoteSectionSpec(entry.key, _titleFor(entry.key)),
        ]
      : NoteSectionSpec.builtInFor(note.type);
  final shapeKeys = {for (final s in shape) s.key};

  // The catalogue's template decides order and headings. On a built-in
  // shape a key the shape cannot store is left out: the typed payload class
  // would drop the text on the next save, and a section that silently
  // loses what was typed is worse than one that is missing.
  final ordered = template == null || template.isEmpty
      ? List<NoteSectionSpec>.of(shape)
      : [
          for (final s in template)
            if (free || shapeKeys.contains(s.key)) s,
        ];
  final listed = {for (final s in ordered) s.key};

  // A template that hides a shape field hides it only while it is empty:
  // text a clinician wrote under it must still be shown. And anything the
  // note holds that neither list names — a field written under an older
  // template — stays visible, titled from its key.
  for (final s in shape) {
    final value = note.payload[s.key];
    if (!listed.contains(s.key) && value is String && value.isNotEmpty) {
      ordered.add(s);
      listed.add(s.key);
    }
  }
  for (final entry in note.payload.entries) {
    if (entry.value is String &&
        !_codedKeys.contains(entry.key) &&
        !shapeKeys.contains(entry.key) &&
        !listed.contains(entry.key)) {
      ordered.add(NoteSectionSpec(entry.key, _titleFor(entry.key)));
      listed.add(entry.key);
    }
  }

  return [
    for (final s in ordered)
      ComposerSection(
        key: s.key,
        title: s.title,
        hint: s.hint,
        minLines: _singleLineKeys.contains(s.key) ? 1 : 3,
      ),
  ];
}

/// The catalogue's section template for [note]'s type, or null when the
/// catalogue is not loaded or has none: the composer then shows the
/// built-in list.
List<NoteSectionSpec>? noteSectionTemplateOf(ClinicalEntry note) {
  if (!Get.isRegistered<PatientController>()) return null;
  final match = Get.find<PatientController>().noteTypes.firstWhereOrNull(
    (t) => t.code == note.typeCode,
  );
  if (match == null || match.sections.isEmpty) return null;
  return match.sections;
}

/// The clinical note composer (§7).
///
/// Deliberately a widget that takes a controller rather than making its own:
/// the state machine is tested on its own, and a host that already has a
/// controller — an encounter tab, a dialog, a full screen — passes it in.
///
/// Responsive per §48, and not by shrinking one layout: narrow lays the
/// sections out in a single column with the actions pinned to the bottom,
/// wide puts a section list beside them. Both are the same section widgets.
class ClinicalNoteComposer extends StatefulWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;

  /// Shown above the sections — the patient strip, an MCI banner, whatever
  /// the host wants there.
  final Widget? header;

  /// Called after a successful signature.
  final VoidCallback? onSigned;

  /// Offered on a signed note. The host creates the addendum — the composer
  /// does not assume it knows where the new draft should then open.
  final Future<void> Function(String reason)? onAddAddendum;

  /// Offered on a note that has not already been retracted.
  final Future<void> Function(String reason)? onRetract;

  /// Structured editors the host wants inside the composer — an examination
  /// card, an order set. Shown after the free-text sections.
  ///
  /// Structured editors the host wants inside the composer — an examination
  /// card, an order set. Shown after the free-text sections.
  ///
  /// The composer deliberately does not build these itself: they already
  /// exist, they are specific to a note type, and §55 says to reuse the
  /// clinical domain rather than grow a second one beside it.
  final Widget? structuredBody;

  /// Live clinical patient context for resolving @SMARTLINKS@ tokens.
  final SmartLinkContext? smartLinkContext;

  /// If false, the 220px outline sidebar is not shown even on wide screens.
  /// Defaults to true (which follows wide breakpoint >= 900px).
  final bool? showSidebar;

  const ClinicalNoteComposer({
    super.key,
    required this.controller,
    required this.sections,
    this.header,
    this.onSigned,
    this.onAddAddendum,
    this.onRetract,
    this.structuredBody,
    this.smartLinkContext,
    this.showSidebar,
  });

  /// The width at which a side list earns its place. Below this it would eat
  /// the writing area, which is the thing the clinician came for.
  static const double _wideBreakpoint = 900;

  @override
  State<ClinicalNoteComposer> createState() => _ClinicalNoteComposerState();
}

class _ClinicalNoteComposerState extends State<ClinicalNoteComposer> {
  /// The one editor, so the navigator can put the cursor at a section.
  final _editorKey = GlobalKey<_NoteDocumentEditorState>();

  /// The headings the document holds right now. Written by the editor as
  /// the text changes, read by the navigator: the outline is the note's
  /// own table of contents, not the template's.
  final _outline = ValueNotifier<List<NoteHeading>>(const []);

  @override
  void initState() {
    super.initState();
    // Seeded from the document the editor is about to compose, so the
    // navigator has its headings on the first frame and the editor's own
    // publish, in the same frame, finds nothing to change. Publishing
    // during that build would mark the navigator dirty mid-build.
    final specs = [
      for (final s in widget.sections) NoteSectionSpec(s.key, s.title),
    ];
    _outline.value = NoteDocument.keyedHeadings(
      NoteDocument.compose(
        specs,
        (k) => widget.controller.sections[k]?.narrative ?? '',
      ),
      specs,
    );
  }

  @override
  void dispose() {
    _outline.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final editor = _NoteDocumentEditor(
      key: _editorKey,
      controller: w.controller,
      sections: w.sections,
      structuredBody: w.structuredBody,
      smartLinkContext: w.smartLinkContext,
      outline: _outline,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide =
            (w.showSidebar ?? true) &&
            constraints.maxWidth >= ClinicalNoteComposer._wideBreakpoint;
        return Column(
          children: [
            _ComposerHeader(controller: w.controller, custom: w.header),
            Expanded(
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 220,
                          child: _SectionNav(
                            controller: w.controller,
                            sections: w.sections,
                            outline: _outline,
                            onJumpTo: (offset) =>
                                _editorKey.currentState?.jumpToOffset(offset),
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(child: editor),
                      ],
                    )
                  : editor,
            ),
            _ComposerActions(
              controller: w.controller,
              sections: w.sections,
              smartLinkContext: w.smartLinkContext,
              onSigned: w.onSigned,
              onAddAddendum: w.onAddAddendum,
              onRetract: w.onRetract,
            ),
          ],
        );
      },
    );
  }
}

/// Title, and the status line §38 asks for: subtle, inline, never a dialog.
class _ComposerHeader extends StatelessWidget {
  final ClinicalNoteComposerController controller;
  final Widget? custom;

  const _ComposerHeader({required this.controller, this.custom});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      final note = controller.note;
      final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
      return Container(
        padding: EdgeInsets.fromLTRB(
          16,
          keyboardOpen ? 6 : 12,
          16,
          keyboardOpen ? 6 : 12,
        ),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: theme.dividerColor)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    noteTitleOf(note),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                _StatusChip(controller: controller),
              ],
            ),
            if (!keyboardOpen) ...[
              const SizedBox(height: 4),
              _AttributionLine(note: note),
            ],
            if (note.isAddendum) ...[
              const SizedBox(height: 8),
              _Banner(
                icon: LucideIcons.cornerDownRight,
                tone: _BannerTone.neutral,
                // §31: an addendum says what it is and why, wherever it is read.
                text: 'Addendum — ${note.addendumReason ?? ''}',
              ),
            ],
            if (note.status.isRetracted) ...[
              const SizedBox(height: 8),
              _Banner(
                icon: LucideIcons.circleAlert,
                tone: _BannerTone.danger,
                text: 'Entered in error — ${note.errorReason ?? ''}',
              ),
            ],
            if (custom != null) ...[const SizedBox(height: 8), custom!],
          ],
        ),
      );
    });
  }
}

/// §4: who documented this, and who signed it, are different questions.
class _AttributionLine extends StatelessWidget {
  final ClinicalEntry note;

  const _AttributionLine({required this.note});

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final parts = <String>[
      'Documented by ${note.authorName} — ${note.authorRole}',
      if (note.signedBy != null && note.signedBy!.isNotEmpty)
        'Signed by ${note.signedBy}',
      if (note.cosignedBy != null && note.cosignedBy!.isNotEmpty)
        'Cosigned by ${note.cosignedBy}',
    ];
    return Text(parts.join(' · '), style: style);
  }
}

class _StatusChip extends StatelessWidget {
  final ClinicalNoteComposerController controller;

  const _StatusChip({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final label = controller.statusLabel;
      if (label.isEmpty) return const SizedBox.shrink();

      final status = controller.status.value;
      final failed = status == ComposerStatus.error;
      final isSaving =
          status == ComposerStatus.saving || status == ComposerStatus.signing;
      final isSaved = status == ComposerStatus.saved;

      final Color bgColor = failed
          ? (isDark ? const Color(0xFF450A0A) : const Color(0xFFFEF2F2))
          : isSaved
          ? (isDark
                ? const Color(0xFF064E3B).withValues(alpha: 0.5)
                : const Color(0xFFECFDF5))
          : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9));

      final Color borderColor = failed
          ? const Color(0xFFEF4444)
          : isSaved
          ? const Color(0xFF10B981)
          : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1));

      final Color textColor = failed
          ? const Color(0xFFEF4444)
          : isSaved
          ? const Color(0xFF10B981)
          : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B));

      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isSaving)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: SizedBox(
                  width: 10,
                  height: 10,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.5,
                    valueColor: AlwaysStoppedAnimation<Color>(textColor),
                  ),
                ),
              )
            else if (isSaved)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(LucideIcons.check, size: 12, color: textColor),
              )
            else if (failed)
              Padding(
                padding: const EdgeInsets.only(right: 4),
                child: Icon(
                  LucideIcons.circleAlert,
                  size: 12,
                  color: textColor,
                ),
              ),
            Text(
              label,
              key: const Key('composer-status'),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ],
        ),
      );
    });
  }
}

/// The note's outline: every heading the document holds, in order, with
/// what is waiting under it. A tap puts the cursor at that heading's text.
class _SectionNav extends StatelessWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;
  final ValueListenable<List<NoteHeading>> outline;

  /// Puts the cursor at an offset: the outline is a way in, not a list.
  final void Function(int offset)? onJumpTo;

  const _SectionNav({
    required this.controller,
    required this.sections,
    required this.outline,
    this.onJumpTo,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<NoteHeading>>(
      valueListenable: outline,
      builder: (context, headings, _) {
        if (headings.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Headings you write appear here.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.symmetric(vertical: 8),
          itemCount: headings.length,
          itemBuilder: (context, i) {
            final h = headings[i];
            final key = h.key;
            return Obx(() {
              final state = controller.sections[key];
              final needsAttention =
                  controller.pendingNarrative.containsKey(key) ||
                  (state?.isUnreviewedAiDraft ?? false);
              return ListTile(
                key: ValueKey('outline-${h.start}'),
                dense: true,
                contentPadding: EdgeInsets.only(
                  // A deeper heading sits under its parent.
                  left: 16.0 + 12.0 * (h.level - 2).clamp(0, 4),
                  right: 8,
                ),
                onTap: onJumpTo == null ? null : () => onJumpTo!(h.bodyStart),
                title: Text(h.title),
                // Not colour alone (§50): an icon carries the same meaning.
                trailing: needsAttention
                    ? const Icon(LucideIcons.circleAlert, size: 16)
                    : (state?.narrative.trim().isNotEmpty ?? false)
                    ? const Icon(LucideIcons.check, size: 16)
                    : null,
              );
            });
          },
        );
      },
    );
  }
}

/// The note as one field.
///
/// One markdown document holds the note — see [NoteDocument]. The
/// clinician writes in one place and moves through it as through a page,
/// and the headings are theirs: the template is what a new note opens
/// with, and a heading renamed, added or removed is a section renamed,
/// added or removed. Signing points out template headings the note lacks;
/// it does not refuse.
///
/// Underneath, the keyed sections remain. Every edit re-reads the regions
/// between the headings and writes the ones that moved into the
/// controller's sections — a template title to its field, anything else to
/// a key of its own — with their provenance, regeneration rule and storage
/// as before. A regeneration or dictation landing is folded back into the
/// document around the cursor.
class _NoteDocumentEditor extends StatefulWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;
  final Widget? structuredBody;
  final SmartLinkContext? smartLinkContext;

  /// Where the editor publishes the document's headings for the outline.
  final ValueNotifier<List<NoteHeading>>? outline;

  const _NoteDocumentEditor({
    super.key,
    required this.controller,
    required this.sections,
    this.structuredBody,
    this.smartLinkContext,
    this.outline,
  });

  @override
  State<_NoteDocumentEditor> createState() => _NoteDocumentEditorState();
}

class _NoteDocumentEditorState extends State<_NoteDocumentEditor> {
  /// The suffix on this editor's keys. There is one field, not one per
  /// section, so it is named for the note.
  static const String _key = 'note';

  late final SmartTextEditingController _text;
  late final FocusNode _focus;
  final LayerLink _layerLink = LayerLink();
  final OverlayPortalController _overlayController = OverlayPortalController();
  DotTriggerMatch? _currentDotTrigger;
  Worker? _sync;

  /// Whether the rendering is shown instead of the editor.
  bool _previewing = false;

  /// The text the outline was last built from, so a cursor move alone does
  /// not rebuild it.
  String? _outlinedText;

  /// Each section's text as the document last wrote it or adopted it,
  /// trimmed. The document writes a section only when its own region moved
  /// away from this, and adopts a section only when the section moved
  /// away from this: the two directions cannot then overwrite each other.
  final Map<String, String> _lastSynced = {};

  ClinicalNoteComposerController get _c => widget.controller;

  List<NoteSectionSpec> get _specs => [
    for (final s in widget.sections)
      NoteSectionSpec(s.key, s.title, hint: s.hint),
  ];

  /// The document as stored, or — for a note written before documents
  /// were kept — its fields composed into one under the template's
  /// headings.
  String _initialDocument() {
    final stored = _c.note.document;
    if (stored == null) {
      return NoteDocument.compose(
        _specs,
        (k) => _c.sections[k]?.narrative ?? '',
      );
    }
    // A field with text but no heading in the stored document — written
    // under a template this note no longer follows — is appended under
    // one, so nothing the note holds is invisible on the page.
    var doc = stored;
    final present = NoteDocument.regionsByHeading(doc, _specs).keys.toSet();
    for (final spec in _specs) {
      final text = (_c.sections[spec.key]?.narrative ?? '').trim();
      if (present.contains(spec.key) || text.isEmpty) continue;
      final sep = doc.isEmpty || doc.endsWith('\n\n')
          ? ''
          : doc.endsWith('\n')
          ? '\n'
          : '\n\n';
      doc = '$doc$sep${NoteDocument.heading(spec.title)}\n$text';
    }
    return doc;
  }

  Map<String, String> _sectionsOf(String doc) =>
      NoteDocument.sectionsByHeading(doc, _specs);

  @override
  void initState() {
    super.initState();
    final initial = _initialDocument();
    // Every key the page can speak for: the template's and the document's.
    // A field neither names — a consultation's status code — is not prose
    // and is never written into the page.
    for (final key in {
      for (final spec in _specs) spec.key,
      ..._sectionsOf(initial).keys,
    }) {
      _lastSynced[key] = (_c.sections[key]?.narrative ?? '').trim();
    }
    _text = SmartTextEditingController(text: initial);
    _focus = FocusNode(
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.f2) {
          _jumpToNextSmartList();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    )..addListener(_onFocusChange);
    _text.addListener(_onTextChanged);
    _publishOutline();
    // Adopting external changes happens here rather than in build():
    // assigning to a TextEditingController notifies its listeners, and
    // doing that during a build schedules another build that assigns again.
    _sync = ever(_c.sections, (_) => _adoptExternalText());
  }

  @override
  void dispose() {
    _sync?.dispose();
    _text.removeListener(_onTextChanged);
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// Puts the cursor at the start of [key]'s text and focuses the field.
  void jumpTo(String key) {
    final range = NoteDocument.regionsByHeading(_text.text, _specs)[key];
    if (range == null) return;
    jumpToOffset(range.start);
  }

  /// Puts the cursor at [offset] and focuses the field — what a tap on
  /// the outline does.
  void jumpToOffset(int offset) {
    if (_previewing) setState(() => _previewing = false);
    _focus.requestFocus();
    _text.selection = TextSelection.collapsed(
      offset: offset.clamp(0, _text.text.length),
    );
  }

  void _publishOutline() {
    final outline = widget.outline;
    if (outline == null || _outlinedText == _text.text) return;
    _outlinedText = _text.text;
    final next = NoteDocument.keyedHeadings(_text.text, _specs);
    final prev = outline.value;
    final same =
        prev.length == next.length &&
        [
          for (var i = 0; i < next.length; i++)
            prev[i].level == next[i].level &&
                prev[i].title == next[i].title &&
                prev[i].start == next[i].start &&
                prev[i].key == next[i].key,
        ].every((b) => b);
    if (!same) outline.value = next;
  }

  void _onTextChanged() {
    if (!mounted) return;
    _publishOutline();
    if (!_c.isEditable) return;
    final trigger = _text.getActiveDotTrigger();
    if (trigger != null) {
      setState(() => _currentDotTrigger = trigger);
      if (!_overlayController.isShowing) _overlayController.show();
    } else {
      if (_overlayController.isShowing) _overlayController.hide();
      if (_currentDotTrigger != null) {
        setState(() => _currentDotTrigger = null);
      }
    }
    _syncSections();
  }

  /// Writes each region the document changed into its section. Only the
  /// regions that moved since the last sync: a section changed from
  /// outside — a regeneration accepted, a dictation landing — is not
  /// overwritten by a document that has not caught up with it yet.
  void _syncSections() {
    if (!_c.isEditable) return;
    final doc = _text.text;
    // The document is the truth; the fields follow from its headings.
    _c.setDocument(doc);
    final parsed = _sectionsOf(doc);
    for (final entry in parsed.entries) {
      if (_lastSynced[entry.key] == entry.value) continue;
      _lastSynced[entry.key] = entry.value;
      _c.onNarrativeTyped(entry.key, entry.value);
    }
    // A heading renamed or removed takes its text with it: the key it had
    // is emptied, so a stale field is not saved under a heading the note
    // no longer has. The text is still in the document, under its new key.
    for (final key in _lastSynced.keys.toList()) {
      if (parsed.containsKey(key) || (_lastSynced[key] ?? '').isEmpty) {
        continue;
      }
      _lastSynced[key] = '';
      _c.onNarrativeTyped(key, '');
    }
  }

  /// Rebuilds the document around the sections that changed from outside,
  /// keeping the clinician's text — whitespace and all — in every other
  /// region, and keeping the cursor where it was. In the region that
  /// changed, the cursor goes to the end of the new text.
  void _adoptExternalText() {
    if (!mounted) return;
    final specs = _specs;
    final doc = _text.text;
    final ranges = NoteDocument.regionsByHeading(doc, specs);
    final changed = <String>{};
    for (final key in {..._lastSynced.keys, ...ranges.keys}) {
      final stored = (_c.sections[key]?.narrative ?? '').trim();
      if (stored != (_lastSynced[key] ?? '')) changed.add(key);
    }
    if (changed.isEmpty) return;

    // Replace each changed region's text in place, from the last backwards
    // so earlier offsets stay valid; a section the document has no heading
    // for yet is appended under one.
    final sel = _text.selection;
    var cursor = sel.isValid ? sel.baseOffset : -1;
    var rebuilt = doc;
    final ordered = ranges.entries.toList()
      ..sort((a, b) => b.value.start.compareTo(a.value.start));
    for (final e in ordered) {
      if (!changed.contains(e.key)) continue;
      final r = e.value;
      // A region runs up to the next heading line, so it owns the blank
      // line before that heading; the replacement must end with one too,
      // or the heading is glued onto the new text and stops being one.
      final isLast = r.end >= rebuilt.length;
      final body = (_c.sections[e.key]?.narrative ?? '').trimRight();
      final text = isLast ? body : '$body\n\n';
      rebuilt = rebuilt.replaceRange(r.start, r.end, text);
      if (cursor >= r.start && cursor <= r.end) {
        cursor = r.start + body.length;
      } else if (cursor > r.end) {
        cursor += text.length - (r.end - r.start);
      }
    }
    for (final key in changed) {
      if (ranges.containsKey(key)) continue;
      final text = _c.sections[key]?.narrative ?? '';
      if (text.trim().isEmpty) continue;
      final title = NoteDocument.titleForKey(key, specs);
      final sep = rebuilt.isEmpty
          ? ''
          : rebuilt.endsWith('\n\n')
          ? ''
          : rebuilt.endsWith('\n')
          ? '\n'
          : '\n\n';
      rebuilt = '$rebuilt$sep${NoteDocument.heading(title)}\n$text';
    }
    for (final key in changed) {
      _lastSynced[key] = (_c.sections[key]?.narrative ?? '').trim();
    }
    _text.value = TextEditingValue(
      text: rebuilt,
      selection: TextSelection.collapsed(
        offset: cursor < 0 ? -1 : math.min(cursor, rebuilt.length),
      ),
    );
    _c.setDocument(rebuilt);
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) {
      if (_overlayController.isShowing) _overlayController.hide();
      // Losing focus is a checkpoint (§29): the clinician has moved on,
      // which is a better moment to tell the server than an arbitrary timer.
      _c.checkpointNow();
    }
  }

  /// A change made by a tool rather than a keystroke: applied, then the
  /// sections brought up to date with it.
  bool _mutate(void Function() change) {
    change();
    _syncSections();
    return true;
  }

  Future<void> _jumpToNextSmartList() async {
    final from = _text.selection.baseOffset < 0
        ? 0
        : _text.selection.baseOffset;
    // From the cursor, then from the top: the note is one page, and the
    // next placeholder may be above.
    final match =
        SmartListParser.findNext(_text.text, from) ??
        SmartListParser.findNext(_text.text, 0);
    if (match == null) return;

    _text.selection = TextSelection(
      baseOffset: match.start,
      extentOffset: match.end,
    );

    final selected = await SmartListPickerSheet.show(context, match);
    if (selected == null || !mounted) return;
    var applied = false;
    _mutate(() => applied = _text.replaceSmartList(match, selected));
    if (!applied) {
      AppToast.warning(
        'Not applied',
        'The text changed while the list was open and the placeholder is gone.',
      );
    }
  }

  void _onFormat(SmartFormat format) {
    if (!_c.isEditable) return;
    _mutate(() {
      switch (format) {
        case SmartFormat.bold:
          _text.toggleBold();
        case SmartFormat.italic:
          _text.toggleItalic();
        case SmartFormat.bulletList:
          _text.toggleBulletList();
        case SmartFormat.numberedList:
          _text.toggleNumberedList();
        case SmartFormat.heading:
          _text.toggleHeading(2);
        case SmartFormat.quote:
          _text.toggleQuote();
        case SmartFormat.table:
          _text.insertTable();
      }
    });
    // The buttons are on a toolbar, so pressing one takes focus off the
    // field. Giving it back is what makes formatting then typing work.
    _focus.requestFocus();
  }

  void _onInsertToken(String token) {
    final resolved = SmartLinkResolver.resolve(
      token,
      widget.smartLinkContext ?? const SmartLinkContext(),
    );
    _mutate(() {
      final cur = _text.selection.baseOffset < 0
          ? _text.text.length
          : _text.selection.baseOffset;
      var prefix = _text.text.substring(0, cur);
      var suffix = _text.text.substring(cur);

      // A generated table is a block: markdown reads it as a grid only when
      // it starts its own line and is not run into whatever follows.
      if (resolved.contains('\n')) {
        if (prefix.isNotEmpty && !prefix.endsWith('\n\n')) {
          prefix += prefix.endsWith('\n') ? '\n' : '\n\n';
        }
        if (suffix.isNotEmpty && !suffix.startsWith('\n')) {
          suffix = '\n\n$suffix';
        }
      }

      _text.text = prefix + resolved + suffix;
      _text.selection = TextSelection.collapsed(
        offset: prefix.length + resolved.length,
      );
    });
  }

  void _onSelectPhrase(SmartPhrase phrase) {
    final resolved = SmartLinkResolver.resolve(
      phrase.content,
      widget.smartLinkContext ?? const SmartLinkContext(),
    );

    _mutate(() {
      if (_currentDotTrigger != null) {
        _text.expandTrigger(_currentDotTrigger!, resolved);
        return;
      }
      final cur = _text.selection.baseOffset < 0
          ? _text.text.length
          : _text.selection.baseOffset;
      final prefix = _text.text.substring(0, cur);
      final suffix = _text.text.substring(cur);
      final sep = prefix.isEmpty || prefix.endsWith('\n') ? '' : '\n';
      _text.text = prefix + sep + resolved + suffix;

      final firstMatch = SmartListParser.regex.firstMatch(resolved);
      if (firstMatch != null) {
        _text.selection = TextSelection(
          baseOffset: prefix.length + sep.length + firstMatch.start,
          extentOffset: prefix.length + sep.length + firstMatch.end,
        );
      } else {
        _text.selection = TextSelection.collapsed(
          offset: prefix.length + sep.length + resolved.length,
        );
      }
    });

    if (_overlayController.isShowing) _overlayController.hide();
    setState(() => _currentDotTrigger = null);
  }

  /// The editor, its rendering, or both side by side.
  ///
  /// Markdown is styled as it is typed, so the preview is there for what
  /// inline styling cannot show — a table as a grid. On a wide screen both
  /// fit, and nobody has to toggle to check a table came out right.
  Widget _editorOrPreview(ThemeData theme, bool editable) {
    if (!editable) return _rendered(theme);
    if (!_previewing) return _field(theme);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _splitBreakpoint) return _rendered(theme);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _field(theme)),
            const SizedBox(width: 12),
            Expanded(child: _rendered(theme)),
          ],
        );
      },
    );
  }

  /// Below this the split view is two columns too narrow to write in.
  static const double _splitBreakpoint = 900;

  Widget _field(ThemeData theme) {
    return TextField(
      key: const Key('composer-field-$_key'),
      controller: _text,
      focusNode: _focus,
      minLines: 8,
      maxLines: null,
      scrollPadding: const EdgeInsets.only(bottom: 120),
      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14.5, height: 1.6),
      decoration: const InputDecoration.collapsed(hintText: null),
    );
  }

  Widget _rendered(ThemeData theme) {
    return Container(
      key: const Key('composer-rendered-$_key'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ClinicalMarkdownView(source: _text.text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editable = _c.isEditable;
    final phrases = _c.smartPhrases.isNotEmpty
        ? _c.smartPhrases
        : SmartPhraseCatalog.defaults;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        Obx(() {
          // Reads the sections so the bar's placeholder count and the
          // provenance strip follow what is typed.
          _c.sections.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (editable) ...[
                SmartToolsActionBar(
                  sectionKey: _key,
                  onFormat: _onFormat,
                  unresolvedCount: SmartListParser.findAll(_text.text).length,
                  availablePhrases: phrases,
                  onJumpNextSmartList: _jumpToNextSmartList,
                  onSelectPhrase: _onSelectPhrase,
                  onInsertToken: _onInsertToken,
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: _ProvenanceStrip(
                      controller: _c,
                      // The document's sections right now, template or
                      // invented, so a heading the clinician added has a
                      // pill like any other.
                      sections: [
                        for (final key in NoteDocument.regionsByHeading(
                          _text.text,
                          _specs,
                        ).keys)
                          ComposerSection(
                            key: key,
                            title: key == NoteDocument.preambleKey
                                ? 'Preamble'
                                : NoteDocument.titleForKey(key, _specs),
                          ),
                      ],
                      onJumpTo: jumpTo,
                    ),
                  ),
                  if (editable)
                    IconButton(
                      key: const Key('composer-preview-toggle-$_key'),
                      tooltip: _previewing
                          ? 'Back to editing'
                          : 'Preview how this will read',
                      icon: Icon(
                        _previewing ? LucideIcons.pencil : LucideIcons.eye,
                        size: 15,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          setState(() => _previewing = !_previewing),
                    ),
                ],
              ),
            ],
          );
        }),
        // What is waiting on a decision sits above the document, where a
        // long note cannot push it out of sight.
        _SectionPrompts(controller: _c, template: _specs),
        const SizedBox(height: 4),
        CompositedTransformTarget(
          link: _layerLink,
          child: OverlayPortal(
            controller: _overlayController,
            overlayChildBuilder: (context) {
              if (_currentDotTrigger == null) return const SizedBox.shrink();
              return CompositedTransformFollower(
                link: _layerLink,
                targetAnchor: Alignment.bottomLeft,
                followerAnchor: Alignment.topLeft,
                offset: const Offset(0, 4),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: SmartPhraseAutocompleteOverlay(
                    trigger: _currentDotTrigger!,
                    phrases: phrases,
                    onSelect: _onSelectPhrase,
                    onDismiss: () {
                      _overlayController.hide();
                      setState(() => _currentDotTrigger = null);
                    },
                  ),
                ),
              );
            },
            // A note that can no longer be edited is read, not typed into,
            // and a disabled field can only show a table as a column of
            // pipes: the reader gets the rendering.
            child: _editorOrPreview(theme, editable),
          ),
        ),
        if (widget.structuredBody != null) ...[
          const SizedBox(height: 16),
          RepaintBoundary(child: widget.structuredBody!),
        ],
      ],
    );
  }
}

/// Where each section's text came from, named in words beside its title.
/// Interactive pills allow quick jumping to any section with live completion status.
class _ProvenanceStrip extends StatelessWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;
  final void Function(String key)? onJumpTo;

  const _ProvenanceStrip({
    required this.controller,
    required this.sections,
    this.onJumpTo,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(
      () => Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final s in sections) _buildPill(context, theme, isDark, s),
        ],
      ),
    );
  }

  Widget _buildPill(
    BuildContext context,
    ThemeData theme,
    bool isDark,
    ComposerSection s,
  ) {
    final state = controller.sections[s.key];
    final hasContent = state?.narrative.trim().isNotEmpty ?? false;
    final needsAttention =
        controller.pendingNarrative.containsKey(s.key) ||
        (state?.isUnreviewedAiDraft ?? false);

    final origin = state?.origin ?? NarrativeOrigin.human;

    final Color chipBg = needsAttention
        ? (isDark ? const Color(0xFF451A03) : const Color(0xFFFEF3C7))
        : hasContent
        ? (isDark
              ? const Color(0xFF064E3B).withValues(alpha: 0.3)
              : const Color(0xFFECFDF5))
        : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9));

    final Color chipBorder = needsAttention
        ? const Color(0xFFF59E0B)
        : hasContent
        ? const Color(0xFF10B981)
        : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0));

    final Color textColor = needsAttention
        ? (isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309))
        : hasContent
        ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF047857))
        : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onJumpTo == null ? null : () => onJumpTo!(s.key),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: chipBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: chipBorder, width: 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (needsAttention)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Icon(
                    LucideIcons.circleAlert,
                    size: 11,
                    color: Color(0xFFF59E0B),
                  ),
                )
              else if (hasContent)
                const Padding(
                  padding: EdgeInsets.only(right: 4),
                  child: Icon(
                    LucideIcons.check,
                    size: 11,
                    color: Color(0xFF10B981),
                  ),
                ),
              Flexible(
                child: Text(
                  s.title,
                  overflow: TextOverflow.ellipsis,
                  softWrap: false,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: hasContent ? FontWeight.w600 : FontWeight.w500,
                    color: textColor,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _OriginBadge(origin: origin),
            ],
          ),
        ),
      ),
    );
  }
}

/// What is waiting on a decision, section by section, above the document:
/// an AI draft to review, a regenerated sentence to take or leave.
class _SectionPrompts extends StatelessWidget {
  final ClinicalNoteComposerController controller;
  final List<NoteSectionSpec> template;

  const _SectionPrompts({required this.controller, required this.template});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      final children = <Widget>[];
      // Whatever section has something waiting, template or invented.
      final keys = {
        ...controller.pendingNarrative.keys,
        for (final e in controller.sections.entries)
          if (e.value.isUnreviewedAiDraft) e.key,
      };
      for (final key in keys) {
        final state = controller.sections[key];
        final pending = controller.pendingNarrative[key];
        children.add(
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              NoteDocument.titleForKey(key, template),
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        );
        if (state?.isUnreviewedAiDraft ?? false) {
          children.add(
            _AiReviewPrompt(
              onAccept: () => controller.markSectionReviewed(key),
            ),
          );
        }
        if (pending != null) {
          children.add(
            _RegenerationPrompt(
              proposed: pending,
              onAccept: () => controller.acceptPendingNarrative(key),
              onDismiss: () => controller.dismissPendingNarrative(key),
            ),
          );
        }
      }
      if (children.isEmpty) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      );
    });
  }
}

/// §21: AI-drafted text is identified wherever it is read, not just where it
/// was produced.
class _OriginBadge extends StatelessWidget {
  final NarrativeOrigin origin;

  const _OriginBadge({required this.origin});

  @override
  Widget build(BuildContext context) {
    if (origin == NarrativeOrigin.human) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Tooltip(
      message: origin.displayName,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(switch (origin) {
            NarrativeOrigin.ai => LucideIcons.sparkles,
            NarrativeOrigin.dictated => LucideIcons.mic,
            NarrativeOrigin.generated => LucideIcons.wand,
            _ => LucideIcons.clock,
          }, size: 13),
          const SizedBox(width: 4),
          // Text as well as an icon: §50, no meaning carried by shape alone.
          Text(origin.displayName, style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}

/// The diff §12 asks for: the generator has new wording, and the clinician's
/// own words are in the way. Offered, never imposed.
class _RegenerationPrompt extends StatelessWidget {
  final String proposed;
  final VoidCallback onAccept;
  final VoidCallback onDismiss;

  const _RegenerationPrompt({
    required this.proposed,
    required this.onAccept,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('composer-regeneration-prompt'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: theme.dividerColor),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(LucideIcons.wand, size: 14),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'The findings changed. Your wording has been kept.',
                  style: theme.textTheme.labelMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(proposed, style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              TextButton(
                key: const Key('composer-accept-regeneration'),
                onPressed: onAccept,
                child: const Text('Use this instead'),
              ),
              TextButton(
                key: const Key('composer-dismiss-regeneration'),
                onPressed: onDismiss,
                child: const Text('Keep mine'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AiReviewPrompt extends StatelessWidget {
  final VoidCallback onAccept;

  const _AiReviewPrompt({required this.onAccept});

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('composer-ai-review-prompt'),
      margin: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          const Icon(LucideIcons.sparkles, size: 14),
          const SizedBox(width: 6),
          const Expanded(
            child: Text('This was drafted by AI and has not been reviewed.'),
          ),
          TextButton(
            key: const Key('composer-mark-reviewed'),
            onPressed: onAccept,
            child: const Text('I have read it'),
          ),
        ],
      ),
    );
  }
}

enum _BannerTone { neutral, danger }

class _Banner extends StatelessWidget {
  final IconData icon;
  final String text;
  final _BannerTone tone;

  const _Banner({required this.icon, required this.text, required this.tone});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = tone == _BannerTone.danger ? theme.colorScheme.error : null;
    return Row(
      children: [
        Icon(icon, size: 14, color: colour),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(color: colour),
          ),
        ),
      ],
    );
  }
}

/// Save and Sign, pinned to the bottom so they are reachable on a phone
/// without scrolling to the end of a long note (§48).
/// Asks for a reason, and will not take an empty one.
///
/// Both acts that use this — appending to a signed note and withdrawing one —
/// are only legible later if the record says why they happened.
Future<String?> _askForReason(
  BuildContext context, {
  required String title,
  required String body,
  required String confirmLabel,
  required String fieldLabel,
}) async {
  final controller = TextEditingController();
  final reason = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        final text = controller.text.trim();
        return AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(body),
              const SizedBox(height: 12),
              TextField(
                key: const Key('composer-reason-field'),
                controller: controller,
                autofocus: true,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: fieldLabel,
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('composer-reason-confirm'),
              onPressed: text.isEmpty
                  ? null
                  : () => Navigator.of(ctx).pop(text),
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    ),
  );
  controller.dispose();
  return reason;
}

class _ComposerActions extends StatelessWidget {
  final ClinicalNoteComposerController controller;

  /// Needed for printing: the footer has the note, but only the caller knows
  /// which sections it is showing and what each is called.
  final List<ComposerSection> sections;
  final SmartLinkContext? smartLinkContext;
  final VoidCallback? onSigned;
  final Future<void> Function(String reason)? onAddAddendum;
  final Future<void> Function(String reason)? onRetract;

  const _ComposerActions({
    required this.controller,
    required this.sections,
    this.smartLinkContext,
    this.onSigned,
    this.onAddAddendum,
    this.onRetract,
  });

  void _openCopyForward(BuildContext context) {
    Patient? p = smartLinkContext?.patient;
    if (p == null && Get.isRegistered<PatientController>()) {
      p = Get.find<PatientController>().patientsById[controller.note.patientId];
    }
    if (p != null) {
      ClinicalCopyForwardDialog.show(
        context: context,
        patient: p,
        currentEncounterId: controller.note.encounterId,
        activeComposerController: controller,
      );
    } else {
      AppToast.error(
        'Patient Missing',
        'Cannot copy forward without active patient context',
      );
    }
  }

  Future<void> _confirmAndSign(BuildContext context) async {
    // The template's headings this note lacks. Pointed out, not enforced:
    // the headings are the clinician's, and a note without a Plan may be
    // exactly the note they meant. A note never opened in the composer has
    // no document, and so nothing to point out.
    final document = controller.note.document;
    final missing = document == null
        ? const <String>[]
        : NoteDocument.missingTemplateHeadings(document, [
            for (final s in sections) NoteSectionSpec(s.key, s.title),
          ]);

    // §30: concise, and honest about what signing costs.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign clinical note?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'After signing, this note cannot be edited. A correction is '
              'recorded as an addendum, which names you and says why.',
            ),
            if (missing.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                key: const Key('composer-sign-missing-headings'),
                missing.length == 1
                    ? 'This note has no ${missing.single} heading.'
                    : 'This note has no heading for: ${missing.join(', ')}.',
                style: Theme.of(
                  ctx,
                ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('composer-confirm-sign'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Sign'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;
    final ok = await controller.sign();
    if (ok) onSigned?.call();
  }

  Future<void> _addendum(BuildContext context) async {
    final reason = await _askForReason(
      context,
      title: 'Add an addendum',
      body:
          'The signed note is not changed. Your addendum is recorded '
          'beneath it, under your name.',
      confirmLabel: 'Add addendum',
      fieldLabel: 'Why are you adding to this note?',
    );
    if (reason == null) return;
    await onAddAddendum!(reason);
  }

  Future<void> _print() async {
    final note = controller.note;
    final signed = note.status == ClinicalNoteStatus.signed;

    await printClinicalNote(
      title: sections.length == 1 ? sections.single.title : 'Clinical note',
      patientLine: 'Patient ${note.patientId}',
      authorLine: '${note.authorName} (${note.authorRole})',
      // The status goes on the page because a printout outlives the screen
      // that said it was a draft.
      statusLine: signed
          ? 'Signed by ${note.signedBy ?? note.authorName}'
          : 'DRAFT - not signed',
      sections: [
        for (final section in sections)
          PrintableNoteSection(
            title: section.title,
            narrative: controller.sections[section.key]?.narrative ?? '',
          ),
      ],
    );
  }

  Future<void> _retract(BuildContext context) async {
    final reason = await _askForReason(
      context,
      title: 'Mark entered in error?',
      body:
          'The note stays on the chart, struck through, with your reason. '
          'It is left out of clinical summaries. Nothing is deleted.',
      confirmLabel: 'Mark entered in error',
      fieldLabel: 'Why is this being withdrawn?',
    );
    if (reason == null) return;
    await onRetract!(reason);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      final blocked = controller.signingBlockedReason;
      final busy =
          controller.status.value == ComposerStatus.saving ||
          controller.status.value == ComposerStatus.signing;

      final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: keyboardOpen ? 6 : 12,
        ),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: theme.dividerColor)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (controller.errorMessage.value != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  controller.errorMessage.value!,
                  key: const Key('composer-error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            // The reason sits above the buttons rather than beside them: on a
            // phone there is not room for both on one line, and a blocking
            // reason squeezed to two words is worse than no reason at all.
            if (blocked != null && controller.isEditable)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  blocked,
                  key: const Key('composer-sign-blocked'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            // Wrap, not Row: adding one more action must push a button onto
            // the next line rather than overflow the footer off the screen.
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                // A retracted note offers nothing: it has been withdrawn, and
                // appending to or re-signing a withdrawal says nothing useful.
                if (!controller.note.status.isRetracted) ...[
                  // Print is offered whatever the state, with the state
                  // printed on the page: a draft leaving the building must
                  // say it is a draft rather than look final on paper.
                  TextButton(
                    key: const Key('composer-print'),
                    onPressed: busy ? null : () => _print(),
                    child: const Text('Print'),
                  ),
                  if (onRetract != null)
                    TextButton(
                      key: const Key('composer-retract'),
                      onPressed: busy ? null : () => _retract(context),
                      child: const Text('Entered in error'),
                    ),
                  if (controller.isEditable) ...[
                    OutlinedButton.icon(
                      key: const Key('composer-copy-forward'),
                      icon: const Icon(LucideIcons.copy, size: 14),
                      label: const Text('Import Context'),
                      onPressed: busy ? null : () => _openCopyForward(context),
                    ),
                    TextButton(
                      key: const Key('composer-save'),
                      onPressed: busy ? null : controller.checkpointNow,
                      child: const Text('Save draft'),
                    ),
                    FilledButton.icon(
                      key: const Key('composer-sign'),
                      onPressed: busy || !controller.canSign
                          ? null
                          : () => _confirmAndSign(context),
                      icon: const Icon(LucideIcons.penLine, size: 16),
                      label: const Text('Sign'),
                    ),
                  ] else if (onAddAddendum != null) ...[
                    FilledButton.icon(
                      key: const Key('composer-addendum'),
                      onPressed: busy ? null : () => _addendum(context),
                      icon: const Icon(LucideIcons.cornerDownRight, size: 16),
                      label: const Text('Add addendum'),
                    ),
                  ],
                ],
              ],
            ),
          ],
        ),
      );
    });
  }
}
