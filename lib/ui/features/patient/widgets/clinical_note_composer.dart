import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_narrative.dart';
import '../../../../data/models/smart_tools/smart_link_token.dart';
import '../../../../data/models/smart_tools/smart_phrase.dart';
import '../../../../data/services/device_settings.dart';
import '../../../../data/services/lexicon/clinical_spell_checker.dart';
import '../../../../data/services/lexicon/lexicon_service.dart';
import '../../../../data/services/smart_tools/smart_link_resolver.dart';
import '../../../../data/services/smart_tools/smart_list_parser.dart';
import '../controllers/clinical_note_composer_controller.dart';
import 'smart_tools/clinical_note_help_dialog.dart';
import 'smart_tools/smart_list_progress_hud.dart';
import 'smart_tools/smart_phrase_autocomplete_overlay.dart';
import 'clinical_markdown_pdf.dart';
import 'smart_tools/clinical_markdown_view.dart';
import 'smart_tools/note_document.dart';
import 'smart_tools/section_heading_catalog.dart';
import 'smart_tools/clinical_copy_forward_dialog.dart';
import 'smart_tools/smart_text_editing_controller.dart';
import 'smart_tools/smart_tools_action_bar.dart';
import '../controllers/patient_controller.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_authorship.dart';
import '../../../../data/models/clinical_note_type.dart';
import '../../../../data/models/patient_allergy.dart';
import '../../../../data/services/database_service.dart';
import '../../workspace/widgets/patient_scope.dart';
import 'allergies/patient_allergy_panel.dart';
import '../../../design_system/design_system.dart';
import '../controllers/patient_history_feed.dart';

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
List<NoteSectionSpec>? noteSectionTemplateOf(ClinicalEntry note) =>
    noteSectionTemplateFor(note.typeCode);

/// The catalogue's section template for note type [typeCode]: the loaded
/// catalogue's, else the seeded one, so a type the app relies on (the
/// trauma assessment) has its sections before the catalogue has loaded.
/// Null when neither has a template.
List<NoteSectionSpec>? noteSectionTemplateFor(String typeCode) {
  final loaded = Get.isRegistered<PatientController>()
      ? Get.find<PatientController>().noteTypes.firstWhereOrNull(
          (t) => t.code == typeCode,
        )
      : null;
  final match = loaded ??
      ClinicalNoteTypeDefinition.seeded().firstWhereOrNull(
        (t) => t.code == typeCode,
      );
  if (match == null || match.sections.isEmpty) return null;
  return match.sections;
}

/// A note type's structured body that is read before its written sections
/// rather than after them: the records the note is written from, such as a
/// trauma assessment's primary survey and injuries.
abstract interface class LeadingStructuredBody {}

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

  /// Bumped by a host that wants the cursor in the note — a chip tapped in
  /// another pane, say. The editor keeps its own focus node; this is the one
  /// way in from outside.
  final Listenable? focusRequests;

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
    this.focusRequests,
  });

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
      focusRequests: w.focusRequests,
      key: _editorKey,
      controller: w.controller,
      sections: w.sections,
      structuredBody: w.structuredBody,
      smartLinkContext: w.smartLinkContext,
      outline: _outline,
    );
    return Column(
      children: [
        _ComposerHeader(
          controller: w.controller,
          sections: w.sections,
          smartLinkContext: w.smartLinkContext,
          onSigned: w.onSigned,
          onAddAddendum: w.onAddAddendum,
          onRetract: w.onRetract,
          custom: w.header,
        ),
        Expanded(child: editor),
        _ComposerStatusBar(controller: w.controller),
      ],
    );
  }
}

/// Title, top action controls, and status line: subtle, inline, never a dialog.
class _ComposerHeader extends StatelessWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;
  final SmartLinkContext? smartLinkContext;
  final VoidCallback? onSigned;
  final Future<void> Function(String reason)? onAddAddendum;
  final Future<void> Function(String reason)? onRetract;
  final Widget? custom;

  const _ComposerHeader({
    required this.controller,
    required this.sections,
    this.smartLinkContext,
    this.onSigned,
    this.onAddAddendum,
    this.onRetract,
    this.custom,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final note = controller.note;
      final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
      final blocked = controller.signingBlockedReason;

      return Container(
        padding: EdgeInsets.fromLTRB(
          16,
          keyboardOpen ? 6 : 10,
          16,
          keyboardOpen ? 6 : 10,
        ),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : Colors.white,
          border: Border(bottom: BorderSide(color: theme.dividerColor)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                // A Wrap, not a Row: at large text the title wraps and the
                // status chip moves under it rather than pushing past the
                // edge.
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      noteTitleOf(note),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    _StatusChip(controller: controller),
                  ],
                ),
                _ComposerTopActions(
                  controller: controller,
                  sections: sections,
                  smartLinkContext: smartLinkContext,
                  onSigned: onSigned,
                  onAddAddendum: onAddAddendum,
                  onRetract: onRetract,
                ),
              ],
            ),
            if (controller.errorMessage.value != null) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.errorContainer.withValues(
                    alpha: 0.5,
                  ),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  controller.errorMessage.value!,
                  key: const Key('composer-error'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            ],
            if (blocked != null && controller.isEditable) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.3),
                  ),
                ),
                child: Text(
                  blocked,
                  key: const Key('composer-sign-blocked'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: isDark
                        ? const Color(0xFFFCD34D)
                        : const Color(0xFFB45309),
                  ),
                ),
              ),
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
  final TextStyle? style;

  const _AttributionLine({required this.note, this.style});

  @override
  Widget build(BuildContext context) {
    final style = this.style ?? Theme.of(context).textTheme.bodySmall;
    final parts = <String>[
      'Documented by ${note.authorName} — ${note.authorRole}',
      if (note.signedBy != null && note.signedBy!.isNotEmpty)
        'Signed by ${note.signedBy}',
      if (note.cosignedBy != null && note.cosignedBy!.isNotEmpty)
        'Cosigned by ${note.cosignedBy}',
    ];
    return Text(
      parts.join(' · '),
      style: style,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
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
            Flexible(
              child: Text(
                label,
                key: const Key('composer-status'),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
            ),
          ],
        ),
      );
    });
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

  /// See [ClinicalNoteComposer.focusRequests].
  final Listenable? focusRequests;

  const _NoteDocumentEditor({
    super.key,
    required this.controller,
    required this.sections,
    this.structuredBody,
    this.smartLinkContext,
    this.outline,
    this.focusRequests,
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
  final OverlayPortalController _overlayController = OverlayPortalController();
  final GlobalKey _fieldKey = GlobalKey();
  final GlobalKey _targetKey = GlobalKey();
  DotTriggerMatch? _currentTrigger;
  SmartListMatch? _activeSmartList;

  /// In a multi-choice SmartList, the options ticked so far.
  final Set<String> _smartListChecked = {};

  int _selectedPhraseIndex = 0;
  Worker? _sync;

  /// The misspelled word the spelling menu is open on, the text it was
  /// found in — any edit makes it stale — and the corrections on offer,
  /// worked out once when the menu opened.
  Misspelling? _activeMisspelling;
  String? _misspellingText;
  List<String> _spellingSuggestions = const [];
  final List<Worker> _spellingWorkers = [];

  /// The value [_onTextChanged] last acted on. A redraw for spelling
  /// notifies without changing the value, and must not re-run the menus.
  TextEditingValue? _lastSeenValue;

  /// Spellcheck's on/off where no device settings are registered (tests).
  bool _localSpellCheck = true;

  /// The word being typed that clinical words are on offer for, and those
  /// words. Null when the menu is not offering any.
  DotTriggerMatch? _wordPrefix;
  List<String> _wordCompletions = const [];

  /// Where the word starts that completion was turned away from — Escape,
  /// or a word just chosen — so it does not offer again until the next.
  int? _dismissedWordAt;

  /// Word completion's on/off where no device settings are registered.
  bool _localWordCompletion = true;

  bool get _completionOn =>
      _settings?.wordCompletion.value ?? _localWordCompletion;

  LexiconService? get _lexicon =>
      Get.isRegistered<LexiconService>() ? Get.find<LexiconService>() : null;

  DeviceSettings? get _settings =>
      Get.isRegistered<DeviceSettings>() ? Get.find<DeviceSettings>() : null;

  bool get _spellCheckOn => _settings?.spellCheck.value ?? _localSpellCheck;

  /// Whether this device can spellcheck at all: the word lists loaded.
  bool get _spellCheckAvailable => _lexicon?.isLoaded ?? false;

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

  Timer? _syncDebounceTimer;
  Timer? _previewDebounceTimer;
  bool _isInternalSync = false;
  bool _isLocalTyping = false;
  bool _isAdoptingExternal = false;
  late final ValueNotifier<List<String>> _missingHeadings;
  late final ValueNotifier<String> _previewText;

  Duration get _syncDebounceDelay => _c.checkpointDelay == Duration.zero
      ? Duration.zero
      : const Duration(milliseconds: 250);

  Duration get _previewDebounceDelay => _c.checkpointDelay == Duration.zero
      ? Duration.zero
      : const Duration(milliseconds: 300);

  ClinicalNoteComposerController get _c => widget.controller;

  List<NoteSectionSpec> get _specs => [
    for (final s in widget.sections)
      NoteSectionSpec(s.key, s.title, hint: s.hint),
  ];

  /// The rows the menu offers for what is being typed: tokens after `@`,
  /// phrases after `.`, section headings after `##`, each narrowed to the
  /// query.
  List<SmartAutocompleteEntry> _menuEntries(DotTriggerMatch trigger) {
    if (trigger.isHeading) return _headingEntries(trigger);
    if (trigger.isToken) {
      return [
        for (final t in SmartLinkCatalog.search(trigger.query))
          SmartAutocompleteEntry(
            chip: t.token,
            title: t.title,
            category: t.category,
            detail: t.description,
            value: t,
          ),
      ];
    }
    final phrases = _c.smartPhrases.isNotEmpty
        ? _c.smartPhrases
        : SmartPhraseCatalog.defaults;
    return [
      for (final p in _filterPhrases(phrases, trigger.query))
        SmartAutocompleteEntry(
          chip: p.trigger,
          title: p.title,
          category:
              p.ownerFor(_c.currentUserId) == SmartPhraseOwner.colleague &&
                  p.authorName != null
              ? '${p.category} · ${p.authorName}'
              : p.category,
          detail: (p.description ?? p.content).replaceAll('\n', ' ').trim(),
          value: p,
        ),
    ];
  }

  /// The sections a `##` can open: the same offers the toolbar's menu and
  /// the strip's `+` make, narrowed to what was typed.
  List<SmartAutocompleteEntry> _headingEntries(DotTriggerMatch trigger) {
    return [
      for (final o in SectionHeadingCatalog.offer(
        _text.text,
        _specs,
        query: trigger.query,
      ))
        SmartAutocompleteEntry(
          chip: '##',
          title: o.title,
          category: o.fromTemplate ? 'Template' : 'Common',
          detail:
              o.hint ??
              (o.fromTemplate
                  ? 'A section of this note type'
                  : 'A new section'),
          value: o,
        ),
    ];
  }

  /// The one way a section is added, whichever surface asked: a heading on
  /// its own line with the cursor beneath it, ready to write the section.
  /// [replacing] is the `## ass` typed to find it, which the heading takes
  /// the place of; without it the section goes in at the cursor.
  void _insertHeading(String title, {DotTriggerMatch? replacing}) {
    var doc = _text.text;
    var at = _text.selection.baseOffset < 0
        ? doc.length
        : _text.selection.start;
    if (replacing != null) {
      final from = replacing.start.clamp(0, doc.length);
      final to = replacing.end.clamp(from, doc.length);
      doc = doc.replaceRange(from, to, '');
      at = from;
    }
    final res = NoteDocument.insertSection(doc, title, atOffset: at);
    _mutate(() {
      _text.value = TextEditingValue(
        text: res.doc,
        selection: TextSelection.collapsed(offset: res.caretOffset),
      );
    });
  }

  /// A chosen row: a phrase expands, a token resolves, a heading opens a
  /// section, each in place of what was typed to find it.
  void _onSelectEntry(SmartAutocompleteEntry entry) {
    final value = entry.value;
    final trigger = _currentTrigger;
    if (value is _SmartListChoice) {
      _chooseSmartListEntry(entry);
    } else if (value is SmartPhrase) {
      _onSelectPhrase(value);
    } else if (value is SectionHeadingOffer && trigger != null) {
      _insertHeading(value.title, replacing: trigger);
      if (_overlayController.isShowing) _overlayController.hide();
      setState(() {
        _currentTrigger = null;
        _selectedPhraseIndex = 0;
      });
    } else if (value is SmartLinkToken) {
      _insertToken(value.token, replacing: _currentTrigger);
      if (_overlayController.isShowing) _overlayController.hide();
      setState(() {
        _currentTrigger = null;
        _selectedPhraseIndex = 0;
      });
    } else if (value is _SpellingFix) {
      _applySpellingFix(value.replacement);
    } else if (value is _SpellingIgnore) {
      _ignoreMisspelling();
    } else if (value is _SpellingAddToDictionary) {
      _addMisspellingToDictionary();
    } else if (value is _WordChoice) {
      _acceptCompletion(value.word);
    }
  }

  // ------------------------------------------------------------ spelling

  /// Hands the field the checker for the current lexicon and this note's
  /// ignored words, or takes it away: spellcheck turned off, the lists not
  /// loaded, or a note that can no longer be edited.
  void _pushSpelling() {
    final lexicon = _lexicon;
    final on =
        lexicon != null && lexicon.isLoaded && _spellCheckOn && _c.isEditable;
    _text.setSpelling(
      on ? lexicon.checker : null,
      ignored: _c.ignoredWords.toSet(),
    );
    if (!on) _closeSpelling();
  }

  /// The corrections for [m], then a way to leave it alone.
  List<SmartAutocompleteEntry> _spellingEntries(Misspelling m) => [
    for (final (i, s) in _spellingSuggestions.indexed)
      SmartAutocompleteEntry(
        chip: '${i + 1}',
        title: s,
        category: 'Replace',
        detail: 'Replace "${m.word}"',
        value: _SpellingFix(s),
      ),
    SmartAutocompleteEntry(
      chip: '–',
      title: 'Ignore in this note',
      category: 'Ignore',
      detail: 'Stop flagging "${m.word}" in this note',
      value: const _SpellingIgnore(),
    ),
    SmartAutocompleteEntry(
      chip: '+',
      title: 'Add to my dictionary',
      category: 'Dictionary',
      detail: 'Never flag "${m.word}" in your notes again',
      value: const _SpellingAddToDictionary(),
    ),
  ];

  /// The word goes into the clinician's own dictionary. The lexicon knows
  /// it at once, and the note ignores it, so the underline goes now even
  /// if the device is offline and the database answers later or not at all.
  Future<void> _addMisspellingToDictionary() async {
    final m = _activeMisspelling;
    if (m == null) return;
    _closeSpelling();
    _lexicon?.learnWord(m.word);
    try {
      await _c.addToDictionary(m.word);
    } catch (e) {
      AppToast.error(
        'Not saved to your dictionary',
        '"${m.word}" is ignored in this note, but could not be saved: $e',
      );
    }
  }

  /// Opens the spelling menu on the misspelling at [offset]. False when
  /// there is none there.
  bool _openSpellingAt(int offset) {
    final m = _text.misspellingAt(offset);
    if (m == null) return false;
    final suggestions = _lexicon?.lexicon.value.suggest(m.word) ?? const [];
    setState(() {
      _activeMisspelling = m;
      _misspellingText = _text.text;
      _spellingSuggestions = suggestions;
      _selectedPhraseIndex = 0;
      _currentTrigger = null;
      _activeSmartList = null;
    });
    if (!_overlayController.isShowing) _overlayController.show();
    return true;
  }

  /// F7 and the toolbar's "Next misspelling": selects the next flagged
  /// word after the cursor, round to the first, and opens its menu.
  void _jumpToNextMisspelling() {
    if (!_c.isEditable) return;
    final sel = _text.selection;
    final from = !sel.isValid
        ? -1
        : sel.isCollapsed
        ? sel.baseOffset - 1
        : sel.end;
    final m = _text.nextMisspelling(from);
    if (m == null) return;
    if (!_focus.hasFocus) _focus.requestFocus();
    _text.selection = TextSelection(baseOffset: m.start, extentOffset: m.end);
    _openSpellingAt(m.start);
  }

  /// Whether the open menu still describes the text: nothing edited since,
  /// and the cursor still on the word.
  bool get _spellingStillApplies {
    final m = _activeMisspelling;
    if (m == null) return false;
    final sel = _text.selection;
    return _text.text == _misspellingText &&
        sel.isValid &&
        sel.start >= m.start &&
        sel.end <= m.end;
  }

  void _applySpellingFix(String replacement) {
    final m = _activeMisspelling;
    if (m == null) return;
    _closeSpelling();
    // A corrected word is finished; completion is not to offer a longer one.
    _dismissedWordAt = m.start;
    _mutate(() => _text.replaceWord(m.range, m.word, replacement));
  }

  void _ignoreMisspelling() {
    final m = _activeMisspelling;
    if (m == null) return;
    _closeSpelling();
    _c.ignoreWord(m.word);
  }

  void _closeSpelling() {
    if (_activeMisspelling == null) return;
    if (mounted) {
      setState(() {
        _activeMisspelling = null;
        _spellingSuggestions = const [];
        _selectedPhraseIndex = 0;
      });
    }
    if (_currentTrigger == null &&
        _activeSmartList == null &&
        _overlayController.isShowing) {
      _overlayController.hide();
    }
  }

  // ----------------------------------------------------- word completion

  /// The clinical words on offer for the word being typed, if any. Only
  /// while typing — a click at the end of a word is not asking for one —
  /// and never again for a word already turned away or just completed.
  (DotTriggerMatch, List<String>)? _completionFor() {
    if (!_completionOn || !_text.isTyping) return null;
    final lexicon = _lexicon;
    if (lexicon == null || !lexicon.isLoaded) return null;
    final prefix = _text.activeWordPrefix();
    if (prefix == null) {
      _dismissedWordAt = null;
      return null;
    }
    if (_dismissedWordAt == prefix.start) return null;
    _dismissedWordAt = null;
    final words = lexicon.lexicon.value.complete(prefix.query);
    return words.isEmpty ? null : (prefix, words);
  }

  List<SmartAutocompleteEntry> _wordEntries() => [
    for (final (i, w) in _wordCompletions.indexed)
      SmartAutocompleteEntry(
        chip: '${i + 1}',
        title: w,
        category: '',
        detail: '',
        value: _WordChoice(w),
      ),
  ];

  /// Puts [word] in place of what was typed of it.
  void _acceptCompletion(String word) {
    final prefix = _wordPrefix;
    if (prefix == null) return;
    _dismissCompletion();
    _mutate(
      () => _text.replaceWord(
        TextRange(start: prefix.start, end: prefix.end),
        prefix.query,
        word,
      ),
    );
  }

  /// Closes the word menu and keeps it closed for this word.
  void _dismissCompletion() {
    final prefix = _wordPrefix;
    if (prefix == null) return;
    _dismissedWordAt = prefix.start;
    setState(() {
      _wordPrefix = null;
      _wordCompletions = const [];
      _selectedPhraseIndex = 0;
    });
    if (_currentTrigger == null &&
        _activeSmartList == null &&
        _activeMisspelling == null &&
        _overlayController.isShowing) {
      _overlayController.hide();
    }
  }

  Future<void> _toggleWordCompletion() async {
    final settings = _settings;
    if (settings != null) {
      await settings.setWordCompletion(!settings.wordCompletion.value);
    } else {
      setState(() => _localWordCompletion = !_localWordCompletion);
    }
    if (!_completionOn) _dismissCompletion();
  }

  Future<void> _toggleSpellCheck() async {
    final settings = _settings;
    if (settings != null) {
      await settings.setSpellCheck(!settings.spellCheck.value);
    } else {
      setState(() => _localSpellCheck = !_localSpellCheck);
      _pushSpelling();
    }
  }

  List<SmartPhrase> _filterPhrases(List<SmartPhrase> phrases, String query) {
    final q = query.toLowerCase();
    return phrases.where((p) {
      if (q.isEmpty) return true;
      return p.code.toLowerCase().contains(q) ||
          p.title.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q);
    }).toList();
  }

  /// Where the menu goes, in the overlay's coordinates.
  ///
  /// Worked out during the overlay child's layout, which runs after the
  /// field has laid out this frame's text, so the caret is where it is now
  /// — not where a build, one frame behind, would think it is. Nothing
  /// between the field and the portal is a follower layer, so the transform
  /// up to it is known at layout time.
  ({double x, double y, bool showUp})? _menuPlacement(
    BuildContext context,
    int anchorOffset,
    OverlayChildLayoutInfo info,
  ) {
    // The portal's child is not visible: draw nothing.
    if (info.childPaintTransform.determinant() == 0.0) return null;
    final portalBox =
        _targetKey.currentContext?.findRenderObject() as RenderBox?;
    if (portalBox == null || !portalBox.attached || !portalBox.hasSize) {
      return null;
    }

    final renderEditable = _findRenderEditable(
      _fieldKey.currentContext?.findRenderObject(),
    );
    if (renderEditable == null ||
        !renderEditable.attached ||
        !renderEditable.hasSize) {
      // No field to anchor to: under whatever the portal wraps.
      final childRect = MatrixUtils.transformRect(
        info.childPaintTransform,
        Offset.zero & info.childSize,
      );
      return (x: childRect.left, y: childRect.bottom + 4, showUp: false);
    }

    final Rect caretLocal;
    try {
      caretLocal = renderEditable.getLocalRectForCaret(
        TextPosition(offset: anchorOffset.clamp(0, _text.text.length)),
      );
    } catch (_) {
      return null;
    }
    // Field -> portal child -> overlay.
    final caret = MatrixUtils.transformRect(
      info.childPaintTransform,
      MatrixUtils.transformRect(
        renderEditable.getTransformTo(portalBox),
        caretLocal,
      ),
    );

    final availableBelow =
        info.overlaySize.height -
        MediaQuery.viewInsetsOf(context).bottom -
        caret.bottom;
    final availableAbove = caret.top - MediaQuery.paddingOf(context).top;
    final showUp = availableBelow < 290 && availableAbove > availableBelow;

    // Clamped so the 390px menu stays 16px inside the overlay.
    const overlayWidth = 390.0;
    final maxX = math.max(16.0, info.overlaySize.width - overlayWidth - 16.0);
    final x = caret.left.clamp(16.0, maxX);
    return showUp
        // A distance from the overlay's bottom edge: the menu's bottom lands
        // 6px above the caret without knowing the menu's height.
        ? (x: x, y: info.overlaySize.height - (caret.top - 6), showUp: true)
        : (x: x, y: caret.bottom + 4, showUp: false);
  }

  RenderEditable? _findRenderEditable(RenderObject? root) {
    if (root == null) return null;
    if (root is RenderEditable) return root;
    RenderEditable? found;
    root.visitChildren((child) {
      if (found != null) return;
      found = _findRenderEditable(child);
    });
    return found;
  }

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
        // Keys typed in a box that hangs under this node — the menu's custom
        // value — are that box's, not the field's.
        if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.f2) {
            // Shift walks back, as it does with Tab.
            HardwareKeyboard.instance.isShiftPressed
                ? _jumpToPrevSmartList()
                : _jumpToNextSmartList();
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.f7) {
            _jumpToNextMisspelling();
            return KeyEventResult.handled;
          }
          final misspelling = _activeMisspelling;
          if (_overlayController.isShowing &&
              misspelling != null &&
              _currentTrigger == null &&
              _activeSmartList == null) {
            final rows = _spellingEntries(misspelling);
            final key = event.logicalKey;
            final digit = int.tryParse(key.keyLabel);
            if (key == LogicalKeyboardKey.arrowDown) {
              setState(() {
                _selectedPhraseIndex = (_selectedPhraseIndex + 1) % rows.length;
              });
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.arrowUp) {
              setState(() {
                _selectedPhraseIndex =
                    (_selectedPhraseIndex - 1 + rows.length) % rows.length;
              });
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.tab) {
              _onSelectEntry(
                rows[_selectedPhraseIndex.clamp(0, rows.length - 1)],
              );
              return KeyEventResult.handled;
            } else if (digit != null &&
                digit >= 1 &&
                digit <= _spellingSuggestions.length) {
              _onSelectEntry(rows[digit - 1]);
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.escape) {
              _closeSpelling();
              return KeyEventResult.handled;
            }
          }
          // Word completion: Tab takes the word, the arrows choose, Escape
          // turns it away. Enter is not taken — it is a new line.
          if (_overlayController.isShowing &&
              _wordPrefix != null &&
              _currentTrigger == null &&
              _activeSmartList == null &&
              _activeMisspelling == null &&
              _wordCompletions.isNotEmpty) {
            final key = event.logicalKey;
            final count = _wordCompletions.length;
            if (key == LogicalKeyboardKey.tab) {
              _acceptCompletion(
                _wordCompletions[_selectedPhraseIndex.clamp(0, count - 1)],
              );
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.arrowDown) {
              setState(() {
                _selectedPhraseIndex = (_selectedPhraseIndex + 1) % count;
              });
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.arrowUp) {
              setState(() {
                _selectedPhraseIndex =
                    (_selectedPhraseIndex - 1 + count) % count;
              });
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.escape) {
              _dismissCompletion();
              return KeyEventResult.handled;
            }
          }
          final smartList = _activeSmartList;
          if (_overlayController.isShowing &&
              smartList != null &&
              _currentTrigger == null) {
            final rows = _smartListEntries(smartList);
            final key = event.logicalKey;
            final digit = int.tryParse(key.keyLabel);
            if (key == LogicalKeyboardKey.arrowDown) {
              setState(() {
                _selectedPhraseIndex = (_selectedPhraseIndex + 1) % rows.length;
              });
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.arrowUp) {
              setState(() {
                _selectedPhraseIndex =
                    (_selectedPhraseIndex - 1 + rows.length) % rows.length;
              });
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.enter ||
                key == LogicalKeyboardKey.tab) {
              // In a multi-choice list Enter applies what is ticked; with
              // nothing ticked it takes the highlighted row alone.
              if (smartList.isMultiSelect && _smartListChecked.isNotEmpty) {
                _applySmartListChecked();
              } else {
                final row =
                    rows[_selectedPhraseIndex.clamp(0, rows.length - 1)];
                final value = row.value;
                if (value is _SmartListChoice) {
                  _onSelectSmartListOption(value.option);
                }
              }
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.space &&
                smartList.isMultiSelect) {
              final row = rows[_selectedPhraseIndex.clamp(0, rows.length - 1)];
              if (row.value is _SmartListChoice) {
                _toggleSmartListChoice((row.value as _SmartListChoice).option);
              }
              return KeyEventResult.handled;
            } else if (digit != null &&
                digit >= 1 &&
                digit <= smartList.options.length) {
              _chooseSmartListEntry(rows[digit - 1]);
              return KeyEventResult.handled;
            } else if (key == LogicalKeyboardKey.escape) {
              _closeSmartList();
              return KeyEventResult.handled;
            }
          }
          if (_overlayController.isShowing && _currentTrigger != null) {
            final matches = _menuEntries(_currentTrigger!);
            if (matches.isNotEmpty) {
              if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
                setState(() {
                  _selectedPhraseIndex =
                      (_selectedPhraseIndex + 1) % matches.length;
                });
                return KeyEventResult.handled;
              } else if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
                setState(() {
                  _selectedPhraseIndex =
                      (_selectedPhraseIndex - 1 + matches.length) %
                      matches.length;
                });
                return KeyEventResult.handled;
              } else if (event.logicalKey == LogicalKeyboardKey.enter ||
                  event.logicalKey == LogicalKeyboardKey.tab) {
                _onSelectEntry(
                  matches[_selectedPhraseIndex.clamp(0, matches.length - 1)],
                );
                return KeyEventResult.handled;
              } else if (event.logicalKey == LogicalKeyboardKey.escape) {
                _closeSmartList();
                _overlayController.hide();
                setState(() {
                  _currentTrigger = null;
                  _selectedPhraseIndex = 0;
                });
                return KeyEventResult.handled;
              }
            }
          }
        }
        return KeyEventResult.ignored;
      },
    )..addListener(_onFocusChange);
    _missingHeadings = ValueNotifier<List<String>>(
      NoteDocument.missingTemplateHeadings(_text.text, _specs),
    );
    _previewText = ValueNotifier<String>(_text.text);
    // Spellcheck follows the lexicon as it loads and grows, the device's
    // on/off, and what this note ignores. Given before the listener is
    // added, so opening a note does not run the menus as if typed into.
    final lexicon = _lexicon;
    if (lexicon != null) {
      _spellingWorkers.add(ever(lexicon.lexicon, (_) => _pushSpelling()));
    }
    final settings = _settings;
    if (settings != null) {
      _spellingWorkers.add(ever(settings.spellCheck, (_) => _pushSpelling()));
      _spellingWorkers.add(
        ever(settings.wordCompletion, (bool on) {
          if (!on) _dismissCompletion();
          // The toolbar's tick follows the setting.
          if (mounted) setState(() {});
        }),
      );
    }
    _spellingWorkers.add(ever(_c.ignoredWords, (_) => _pushSpelling()));
    _pushSpelling();
    _lastSeenValue = _text.value;
    _text.addListener(_onTextChanged);
    widget.focusRequests?.addListener(_onFocusRequested);
    _publishOutline();
    // Adopting external changes happens here rather than in build():
    // assigning to a TextEditingController notifies its listeners, and
    // doing that during a build schedules another build that assigns again.
    _sync = ever(_c.sections, (_) => _adoptExternalText());
  }

  @override
  void dispose() {
    // Text typed since the last sync still has to reach the fields. Not
    // inside dispose, where syncing notifies widgets being torn down: just
    // after. What it needs - the text, its sections, the controller - is
    // read now, while the field and the widget are still alive.
    final hadPendingSync = _syncDebounceTimer != null;
    _syncDebounceTimer?.cancel();
    _syncDebounceTimer = null;
    _previewDebounceTimer?.cancel();
    _previewDebounceTimer = null;
    if (hadPendingSync) {
      final controller = _c;
      final document = _text.text;
      final parsed = _sectionsOf(document);
      scheduleMicrotask(
        () => _syncSections(
          controller: controller,
          document: document,
          parsed: parsed,
        ),
      );
    }
    _missingHeadings.dispose();
    _previewText.dispose();
    _sync?.dispose();
    for (final w in _spellingWorkers) {
      w.dispose();
    }
    widget.focusRequests?.removeListener(_onFocusRequested);
    _text.removeListener(_onTextChanged);
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant _NoteDocumentEditor old) {
    super.didUpdateWidget(old);
    if (old.focusRequests != widget.focusRequests) {
      old.focusRequests?.removeListener(_onFocusRequested);
      widget.focusRequests?.addListener(_onFocusRequested);
    }
    if (old.sections != widget.sections) {
      _updateMissingHeadings();
    }
  }

  void _onFocusRequested() {
    if (mounted) _focus.requestFocus();
  }

  /// Puts the cursor at the start of [key]'s text and focuses the field.
  void jumpTo(String key) {
    _flushPendingSync();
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

  /// Inserts a modular markdown section with heading [title] and places
  /// the cursor in its body.
  void addSection(String title) {
    if (!_c.isEditable) return;
    _insertHeading(title);
    // The buttons are on a toolbar, so pressing one takes focus off the
    // field. Giving it back is what makes adding then typing work.
    _focus.requestFocus();
  }

  /// Reorders the markdown section at [oldIndex] to [newIndex] in outline
  /// order, cleanly moving its body text with it.
  void reorderSections(int oldIndex, int newIndex) {
    if (!_c.isEditable) return;
    final updated = NoteDocument.reorderHeadings(
      _text.text,
      _specs,
      oldIndex,
      newIndex,
    );
    if (updated == _text.text) return;
    _mutate(() {
      _text.value = TextEditingValue(
        text: updated,
        selection: const TextSelection.collapsed(offset: 0),
      );
    });
  }

  bool _hasAllergiesHeading(String doc) {
    final headings = NoteDocument.headings(doc);
    for (final h in headings) {
      final norm = h.title.trim().toLowerCase().replaceAll(
        RegExp(r'[^a-z0-9]'),
        '',
      );
      if (norm == 'allergies' ||
          norm == 'allergy' ||
          norm == 'knownallergies') {
        return true;
      }
    }
    return false;
  }

  Future<void> _handleOpenAllergiesFromEditor() async {
    Patient? patient;
    if (context.mounted) {
      try {
        final session = PatientScope.sessionOrFocused(context);
        patient = session.selectedPatient.value;
      } catch (_) {}
    }
    if (patient == null && Get.isRegistered<PatientController>()) {
      patient = Get.find<PatientController>().selectedPatient.value;
    }
    if (patient != null && context.mounted) {
      await showAllergyRecord(context, patient);
      if (context.mounted) {
        await syncAllergiesToNote();
      }
    }
  }

  /// The note's history headings the structured history can fill
  /// (PatientHistoryNoteText.noteKeys), with the heading each is under.
  Map<String, NoteHeading> _historyHeadings(String doc) {
    final found = <String, NoteHeading>{};
    for (final h in NoteDocument.keyedHeadings(doc, _specs)) {
      for (final key in PatientHistoryNoteText.noteKeys) {
        if (found.containsKey(key)) continue;
        final title = _sectionTitles[key] ?? key;
        if (h.sectionKey == key || NoteDocument.titlesMatch(h.title, title)) found[key] = h;
      }
    }
    return found;
  }

  /// Writes the patient's history into the note's history sections, from
  /// the structured record (20261229100000). Asks first before replacing
  /// anything already written there.
  Future<void> syncHistoryToNote() async {
    if (!_c.isEditable || !Get.isRegistered<DatabaseService>()) return;
    Patient? patient;
    try {
      patient = PatientScope.sessionOrFocused(context).selectedPatient.value;
    } catch (_) {}
    if (patient == null && Get.isRegistered<PatientController>()) {
      patient = Get.find<PatientController>().selectedPatient.value;
    }
    if (patient == null) return;

    final Map<String, String> texts;
    try {
      texts = PatientHistoryNoteText.build(
        await PatientHistoryFeed.contentsOnce(Get.find<DatabaseService>(), patient.id),
      );
    } catch (e) {
      AppToast.error('History not loaded', '$e'.replaceFirst('Bad state: ', ''));
      return;
    }
    if (!mounted) return;

    final doc = _text.text;
    final headings = _historyHeadings(doc);
    final regions = NoteDocument.regionsByHeading(doc, _specs);
    final overwritten = <String>[
      for (final e in headings.entries)
        if (regions[e.value.key] case final r?)
          if (doc.substring(r.start, r.end).trim() case final body when body.isNotEmpty && body != texts[e.key]!.trim())
            e.value.title,
    ];
    if (overwritten.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace what is written?'),
          content: Text('${overwritten.join(', ')} already has text. Replace it with the patient\'s recorded history?'),
          actions: [
            TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep')),
            FilledButton(
              key: const Key('history-sync-replace'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Replace'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }

    var updated = _text.text;
    for (final e in headings.entries) {
      updated = NoteDocument.replaceOrInsertSection(updated, e.value.title, texts[e.key]!, template: _specs);
    }
    if (updated != _text.text) {
      _mutate(() {
        _text.value = TextEditingValue(text: updated, selection: _text.selection);
      });
      AppToast.success('History inserted', 'The recorded history is in the note.');
    }
  }

  Future<void> syncAllergiesToNote() async {
    if (!_c.isEditable) return;
    Patient? patient;
    if (context.mounted) {
      try {
        final session = PatientScope.sessionOrFocused(context);
        patient = session.selectedPatient.value;
      } catch (_) {}
    }
    if (patient == null && Get.isRegistered<PatientController>()) {
      patient = Get.find<PatientController>().selectedPatient.value;
    }
    if (patient == null) return;

    Patient currentPatient = patient;
    if (Get.isRegistered<PatientController>()) {
      final pFromCtrl = Get.find<PatientController>().patientsById[patient.id];
      if (pFromCtrl != null) currentPatient = pFromCtrl;
    }

    List<PatientAllergy> rows = const [];
    try {
      if (Get.isRegistered<DatabaseService>()) {
        rows = await Get.find<DatabaseService>().getPatientAllergiesOnce(
          currentPatient.id,
        );
      }
    } catch (_) {}

    final profile = PatientAllergyProfile(
      status: currentPatient.allergyStatus,
      highRisk: currentPatient.allergyHighRisk,
      reviewedAt: currentPatient.allergyReviewedAt,
      reviewedByName: currentPatient.allergyReviewedByName,
      entries: rows,
    );

    final allergyText = profile.noteText;

    final updated = NoteDocument.replaceOrInsertSection(
      _text.text,
      'Allergies',
      allergyText,
      template: _specs,
    );

    if (updated != _text.text) {
      _mutate(() {
        _text.value = TextEditingValue(
          text: updated,
          selection: _text.selection,
        );
      });
      if (mounted) {
        AppToast.snackbar('Allergies Synced', 'Allergies updated in note');
      }
    }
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

  void _scheduleDebouncedSync() {
    final delay = _syncDebounceDelay;
    if (delay == Duration.zero) {
      _flushPendingSync();
      return;
    }
    _syncDebounceTimer?.cancel();
    _syncDebounceTimer = Timer(delay, () {
      if (!mounted) return;
      _flushPendingSync();
    });
  }

  void _flushPendingSync() {
    _syncDebounceTimer?.cancel();
    _syncDebounceTimer = null;
    if (!mounted) return;
    _publishOutline();
    _syncSections();
    _updateMissingHeadings();
    _schedulePreviewUpdate(immediate: true);
    _isLocalTyping = false;
  }

  /// Manually flush any pending section sync, outline updates, and missing checks.
  void flush() => _flushPendingSync();

  void _updateMissingHeadings() {
    if (!mounted) return;
    final next = NoteDocument.missingTemplateHeadings(_text.text, _specs);
    if (!listEquals(_missingHeadings.value, next)) {
      _missingHeadings.value = next;
    }
  }

  void _schedulePreviewUpdate({bool immediate = false}) {
    if (!_previewing && _c.isEditable) return;
    final delay = _previewDebounceDelay;
    if (immediate || delay == Duration.zero) {
      _previewDebounceTimer?.cancel();
      _previewDebounceTimer = null;
      if (mounted && _previewText.value != _text.text) {
        _previewText.value = _text.text;
      }
      return;
    }
    _previewDebounceTimer?.cancel();
    _previewDebounceTimer = Timer(delay, () {
      if (mounted && _previewText.value != _text.text) {
        _previewText.value = _text.text;
      }
    });
  }

  void _onTextChanged() {
    if (!mounted || _isAdoptingExternal) return;
    if (!_c.isEditable) return;
    // A spelling redraw notifies with the value unchanged; nothing was
    // typed and nothing moved.
    final seen = _text.value;
    if (seen == _lastSeenValue) return;
    _lastSeenValue = seen;
    _isLocalTyping = true;
    if (_activeMisspelling != null && !_spellingStillApplies) {
      setState(() {
        _activeMisspelling = null;
        _spellingSuggestions = const [];
      });
    }
    final trigger = _text.getActiveTrigger();
    if (trigger != null) {
      final queryChanged =
          _currentTrigger?.query != trigger.query ||
          _currentTrigger?.sigil != trigger.sigil;
      setState(() {
        _currentTrigger = trigger;
        _activeSmartList = null;
        _wordPrefix = null;
        if (queryChanged) _selectedPhraseIndex = 0;
      });
      if (!_overlayController.isShowing) _overlayController.show();
    } else {
      // Check if cursor or selection is positioned inside an unresolved SmartList
      final sel = _text.selection;
      SmartListMatch? tappedMatch;
      if (sel.isValid) {
        final all = SmartListParser.findAll(_text.text);
        for (final m in all) {
          if (sel.start >= m.start && sel.end <= m.end) {
            tappedMatch = m;
            break;
          }
        }
      }

      if (tappedMatch != null) {
        if (_activeSmartList?.start != tappedMatch.start ||
            _activeSmartList?.end != tappedMatch.end ||
            !_overlayController.isShowing) {
          setState(() {
            _wordPrefix = null;
            _activateSmartList(tappedMatch!);
          });
          if (!_overlayController.isShowing) _overlayController.show();
        }
      } else {
        // Nothing with a sigil is being typed: perhaps a clinical word.
        final completion = _completionFor();
        if (_currentTrigger != null ||
            _activeSmartList != null ||
            completion != null ||
            _wordPrefix != null) {
          setState(() {
            if (_currentTrigger != null ||
                _activeSmartList != null ||
                _wordPrefix?.query != completion?.$1.query) {
              _selectedPhraseIndex = 0;
            }
            _currentTrigger = null;
            _activeSmartList = null;
            _wordPrefix = completion?.$1;
            _wordCompletions = completion?.$2 ?? const [];
          });
        }
        if (completion != null) {
          if (!_overlayController.isShowing) _overlayController.show();
        } else if (_activeMisspelling == null && _overlayController.isShowing) {
          _overlayController.hide();
        }
      }
    }
    _scheduleDebouncedSync();
    _schedulePreviewUpdate();
  }

  /// Writes each region the document changed into its section. Only the
  /// regions that moved since the last sync: a section changed from
  /// outside — a regeneration accepted, a dictation landing — is not
  /// overwritten by a document that has not caught up with it yet.
  ///
  /// [controller], [document] and [parsed] are given when the sync runs after
  /// the editor is gone, and must not reach for its field or widget.
  void _syncSections({
    ClinicalNoteComposerController? controller,
    String? document,
    Map<String, String>? parsed,
  }) {
    final c = controller ?? _c;
    if (!c.isEditable) return;
    _isInternalSync = true;
    try {
      final doc = document ?? _text.text;
      // The document is the truth; the fields follow from its headings.
      c.setDocument(doc);
      parsed ??= _sectionsOf(doc);
      for (final entry in parsed.entries) {
        if (_lastSynced[entry.key] == entry.value) continue;
        _lastSynced[entry.key] = entry.value;
        c.onNarrativeTyped(entry.key, entry.value);
      }
      // A heading renamed or removed takes its text with it: the key it had
      // is emptied, so a stale field is not saved under a heading the note
      // no longer has. The text is still in the document, under its new key.
      for (final key in _lastSynced.keys.toList()) {
        if (parsed.containsKey(key) || (_lastSynced[key] ?? '').isEmpty) {
          continue;
        }
        _lastSynced[key] = '';
        c.onNarrativeTyped(key, '');
      }
    } finally {
      _isInternalSync = false;
    }
  }

  /// Rebuilds the document around the sections that changed from outside,
  /// keeping the clinician's text — whitespace and all — in every other
  /// region, and keeping the cursor where it was. In the region that
  /// changed, the cursor goes to the end of the new text.
  void _adoptExternalText() {
    if (!mounted || _isInternalSync || _isLocalTyping) return;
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
    _isAdoptingExternal = true;
    try {
      _text.value = TextEditingValue(
        text: rebuilt,
        selection: TextSelection.collapsed(
          offset: cursor < 0 ? -1 : math.min(cursor, rebuilt.length),
        ),
      );
      _c.setDocument(rebuilt);
      _missingHeadings.value = NoteDocument.missingTemplateHeadings(
        rebuilt,
        specs,
      );
      if (_previewing || !_c.isEditable) {
        _previewText.value = rebuilt;
      }
      _publishOutline();
    } finally {
      _isAdoptingExternal = false;
    }
  }

  void _onFocusChange() {
    if (!_focus.hasFocus) {
      _isLocalTyping = false;
      _flushPendingSync();
      _closeSmartList();
      _activeMisspelling = null;
      _wordPrefix = null;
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
    _flushPendingSync();
    return true;
  }

  void _jumpToNextSmartList({int? fromOffset}) {
    final from =
        fromOffset ??
        (_text.selection.baseOffset < 0 ? 0 : _text.selection.baseOffset);
    final match =
        SmartListParser.findNext(_text.text, from) ??
        SmartListParser.findNext(_text.text, 0);
    if (match == null) {
      _closeSmartList();
      return;
    }
    _openSmartList(match);
  }

  void _jumpToPrevSmartList() {
    final all = SmartListParser.findAll(_text.text);
    if (all.isEmpty) return;
    final cur = _text.selection.baseOffset < 0 ? 0 : _text.selection.baseOffset;
    SmartListMatch? target;
    for (var i = all.length - 1; i >= 0; i--) {
      if (all[i].end < cur) {
        target = all[i];
        break;
      }
    }
    target ??= all.last;
    _openSmartList(target);
  }

  void _openSmartList(SmartListMatch match) {
    if (_text.selection.start != match.start ||
        _text.selection.end != match.end) {
      _text.selection = TextSelection(
        baseOffset: match.start,
        extentOffset: match.end,
      );
    }
    setState(() => _activateSmartList(match));
    if (!_overlayController.isShowing) _overlayController.show();
  }

  /// Makes [match] the SmartList the menu is about. Inside a setState.
  void _activateSmartList(SmartListMatch match) {
    _activeSmartList = match;
    _currentTrigger = null;
    _selectedPhraseIndex = 0;
    _smartListChecked.clear();
    if (match.isMultiSelect && match.hasDefault) {
      _smartListChecked.add(match.defaultOption!);
    }
  }

  /// The menu for a `{choice|choice}`: one row per option, numbered as the
  /// digit that picks it. In a multi-choice list a row ticks rather than
  /// inserts; the header's button applies what is ticked, joined in order.
  List<SmartAutocompleteEntry> _smartListEntries(SmartListMatch match) {
    final multi = match.isMultiSelect;
    return [
      for (var i = 0; i < match.options.length; i++)
        SmartAutocompleteEntry(
          chip: _smartListChecked.contains(match.options[i]) ? '✓' : '${i + 1}',
          title: match.options[i],
          category: match.options[i] == match.defaultOption
              ? 'Default'
              : multi
              ? 'Multi'
              : 'Option',
          detail: match.options[i].contains('{')
              ? 'Opens further choices'
              : multi
              ? 'Space or tap to tick'
              : 'Enter or tap to insert',
          value: _SmartListChoice(match.options[i]),
        ),
    ];
  }

  void _toggleSmartListChoice(String option) {
    setState(() {
      if (!_smartListChecked.remove(option)) _smartListChecked.add(option);
    });
  }

  /// Puts the ticked options in, joined as prose, in the list's own order.
  void _applySmartListChecked() {
    final match = _activeSmartList;
    if (match == null) return;
    final ordered = [
      for (final o in match.options)
        if (_smartListChecked.contains(o)) o,
    ];
    if (ordered.isEmpty) return;
    _onSelectSmartListOption(SmartListParser.joinOptions(ordered));
  }

  /// The row chosen from a SmartList menu, by tap, Enter or digit.
  void _chooseSmartListEntry(SmartAutocompleteEntry entry) {
    final match = _activeSmartList;
    final value = entry.value;
    if (match == null) return;
    if (value is _SmartListChoice) {
      if (match.isMultiSelect) {
        _toggleSmartListChoice(value.option);
      } else {
        _onSelectSmartListOption(value.option);
      }
    }
  }

  void _closeSmartList() {
    if (_activeSmartList != null || _overlayController.isShowing) {
      setState(() => _activeSmartList = null);
      if (_currentTrigger == null && _overlayController.isShowing) {
        _overlayController.hide();
      }
    }
  }

  void _onSelectSmartListOption(String chosen) {
    final match = _activeSmartList;
    if (match == null) return;
    var applied = false;
    _mutate(() => applied = _text.replaceSmartList(match, chosen));
    // Chosen from the menu, possibly typed in its box: writing carries on
    // in the note.
    if (!_focus.hasPrimaryFocus) _focus.requestFocus();
    if (!applied) {
      _closeSmartList();
      return;
    }
    // Auto-advance to next SmartList if one exists
    final nextFrom = match.start + chosen.length;
    final nextMatch = SmartListParser.findNext(_text.text, nextFrom);
    if (nextMatch != null && nextMatch.start >= nextFrom) {
      _openSmartList(nextMatch);
    } else {
      _closeSmartList();
    }
  }

  void _acceptAllDefaults() {
    final resolved = SmartListParser.resolveAllDefaults(_text.text);
    if (resolved != _text.text) {
      _mutate(() {
        _text.value = TextEditingValue(
          text: resolved,
          selection: TextSelection.collapsed(
            offset: _text.selection.baseOffset.clamp(0, resolved.length),
          ),
        );
      });
      _closeSmartList();
      AppToast.success(
        'Applied Defaults',
        'All default template values accepted.',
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
        case SmartFormat.highlight:
          _text.toggleHighlight();
        case SmartFormat.subscript:
          _text.toggleSubscript();
        case SmartFormat.superscript:
          _text.toggleSuperscript();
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

  void _onInsertToken(String token) => _insertToken(token);

  /// Puts the token's current value at the cursor, or over [replacing] when
  /// the token was picked from the menu the `@` opened.
  void _insertToken(String token, {DotTriggerMatch? replacing}) {
    final resolved = SmartLinkResolver.resolve(
      token,
      widget.smartLinkContext ?? const SmartLinkContext(),
    );
    _mutate(() {
      final cur = _text.selection.baseOffset < 0
          ? _text.text.length
          : _text.selection.baseOffset;
      final len = _text.text.length;
      final from = (replacing?.start ?? cur).clamp(0, len);
      final to = (replacing?.end ?? cur).clamp(from, len);
      var prefix = _text.text.substring(0, from);
      var suffix = _text.text.substring(to);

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
      if (_currentTrigger != null) {
        _text.expandTrigger(_currentTrigger!, resolved);
        return;
      }
      final cur = _text.selection.baseOffset < 0
          ? _text.text.length
          : _text.selection.baseOffset;
      final prefix = _text.text.substring(0, cur);
      final suffix = _text.text.substring(cur);
      final sep = prefix.isEmpty || prefix.endsWith('\n') ? '' : '\n';
      _text.text = prefix + sep + resolved + suffix;

      final firstMatch = SmartListParser.findFirst(resolved);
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

    setState(() {
      _currentTrigger = null;
      _selectedPhraseIndex = 0;
    });

    final sel = _text.selection;
    SmartListMatch? targetMatch;
    if (sel.isValid) {
      final all = SmartListParser.findAll(_text.text);
      for (final m in all) {
        if (sel.start >= m.start && sel.end <= m.end) {
          targetMatch = m;
          break;
        }
      }
    }
    if (targetMatch != null) {
      _openSmartList(targetMatch);
    } else {
      _closeSmartList();
    }
  }

  void _insertSnippetAtCursor(String snippet) {
    _mutate(() {
      final cur = _text.selection.baseOffset < 0
          ? _text.text.length
          : _text.selection.baseOffset;
      final end = _text.selection.extentOffset < 0
          ? cur
          : _text.selection.extentOffset;
      final start = math.min(cur, end);
      final stop = math.max(cur, end);

      final prefix = _text.text.substring(0, start);
      final suffix = _text.text.substring(stop);
      final sep = prefix.isEmpty || prefix.endsWith('\n') ? '' : '\n';
      _text.text = prefix + sep + snippet + suffix;

      final firstMatch = SmartListParser.findFirst(snippet);
      if (firstMatch != null) {
        _text.selection = TextSelection(
          baseOffset: prefix.length + sep.length + firstMatch.start,
          extentOffset: prefix.length + sep.length + firstMatch.end,
        );
      } else {
        _text.selection = TextSelection.collapsed(
          offset: prefix.length + sep.length + snippet.length,
        );
      }
    });

    final sel = _text.selection;
    SmartListMatch? targetMatch;
    if (sel.isValid) {
      final all = SmartListParser.findAll(_text.text);
      for (final m in all) {
        if (sel.start >= m.start && sel.end <= m.end) {
          targetMatch = m;
          break;
        }
      }
    }
    if (targetMatch != null) {
      _openSmartList(targetMatch);
    } else {
      _closeSmartList();
    }
    AppToast.success('Inserted', 'Inserted example into note');
  }

  void _openHelpGuide() {
    ClinicalNoteHelpDialog.show(
      context: context,
      onInsertSnippet: _c.isEditable ? _insertSnippetAtCursor : null,
    );
  }

  /// The editor, its rendering, or both side by side.
  ///
  /// Markdown is styled as it is typed, so the preview is there for what
  /// inline styling cannot show — a table as a grid. On a wide screen both
  /// fit, and nobody has to toggle to check a table came out right.
  Widget _editorOrPreview(
    ThemeData theme,
    bool editable, {
    double? fieldMinHeight,
  }) {
    if (!editable) return _rendered(theme);
    if (!_previewing) return _field(theme, minHeight: fieldMinHeight);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _splitBreakpoint) return _rendered(theme);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _field(theme, minHeight: fieldMinHeight)),
            const SizedBox(width: 12),
            Expanded(child: _rendered(theme)),
          ],
        );
      },
    );
  }

  /// Below this the split view is two columns too narrow to write in.
  static const double _splitBreakpoint = 900;

  /// Space between the section prompts and the field.
  static const double _promptGap = 4;

  void _checkSmartListOnTap() {
    if (!mounted || !_c.isEditable) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final sel = _text.selection;
      if (!sel.isValid) return;
      final all = SmartListParser.findAll(_text.text);
      for (final m in all) {
        if (sel.start >= m.start && sel.end <= m.end) {
          setState(() => _activateSmartList(m));
          if (!_overlayController.isShowing) _overlayController.show();
          return;
        }
      }
      // A tap on an underlined word offers its corrections: the one way to
      // reach them with a finger, and the natural one with a mouse.
      if (sel.isCollapsed && _currentTrigger == null) {
        _openSpellingAt(sel.baseOffset);
      }
    });
  }

  /// The field reaches at least [minHeight] so the writing area is the whole
  /// panel, not eight lines with blank panel beneath: a tap anywhere in it
  /// starts typing, and the note still grows past it and scrolls.
  Widget _field(ThemeData theme, {double? minHeight}) {
    final field = TextField(
      key: const Key('composer-field-$_key'),
      controller: _text,
      focusNode: _focus,
      minLines: 8,
      maxLines: null,
      scrollPadding: const EdgeInsets.only(bottom: 120),
      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14.5, height: 1.6),
      decoration: _fieldDecoration,
      onTap: _checkSmartListOnTap,
    );
    return KeyedSubtree(
      key: _fieldKey,
      child: minHeight == null
          ? field
          : ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: field,
            ),
    );
  }

  /// Plain text on the panel, no box. Every state's border is set because
  /// the collapsed decoration only clears the resting one; the app theme
  /// would otherwise draw its outline around the field whenever it has focus.
  static const InputDecoration _fieldDecoration = InputDecoration(
    isCollapsed: true,
    filled: false,
    contentPadding: EdgeInsets.zero,
    border: InputBorder.none,
    enabledBorder: InputBorder.none,
    focusedBorder: InputBorder.none,
    disabledBorder: InputBorder.none,
    errorBorder: InputBorder.none,
    focusedErrorBorder: InputBorder.none,
  );

  Widget _rendered(ThemeData theme) {
    return Container(
      key: const Key('composer-rendered-$_key'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ValueListenableBuilder<String>(
        valueListenable: _previewText,
        builder: (context, previewSource, _) {
          return ClinicalMarkdownView(
            source: previewSource,
            collapsibleSections: true,
            onUpdateAllergies: _handleOpenAllergiesFromEditor,
            onSyncAllergies: syncAllergiesToNote,
          );
        },
      ),
    );
  }

  Widget _buildEditorBody(
    ThemeData theme,
    bool editable,
    List<SmartPhrase> phrases, {
    double? fieldMinHeight,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (editable) ...[
          ValueListenableBuilder<List<String>>(
            valueListenable: _missingHeadings,
            builder: (context, missing, _) {
              return _MissingSectionsBar(missing: missing, onAdd: addSection);
            },
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _text,
            builder: (context, val, _) {
              if (!_hasAllergiesHeading(val.text)) {
                return const SizedBox.shrink();
              }
              return _AllergiesSyncBar(
                onUpdate: _handleOpenAllergiesFromEditor,
                onSync: syncAllergiesToNote,
              );
            },
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: _text,
            builder: (context, val, _) {
              if (_historyHeadings(val.text).isEmpty) return const SizedBox.shrink();
              return _HistorySyncBar(onSync: syncHistoryToNote);
            },
          ),
        ],
        // A body that leads comes before the written sections, where the
        // clinician starts: the trauma survey and injuries were under Plan,
        // at the bottom of the note.
        if (widget.structuredBody case final LeadingStructuredBody body) ...[
          RepaintBoundary(child: body as Widget),
          const SizedBox(height: 16),
        ],
        _SectionPrompts(controller: _c, template: _specs),
        const SizedBox(height: _promptGap),
        // Anchored with the layout-builder portal rather than a follower
        // layer: a follower only knows its transform once composited, and a
        // Tooltip inside the menu — which places itself the same way during
        // layout — asserts on finding one between itself and the overlay.
        OverlayPortal.overlayChildLayoutBuilder(
          // The box that `info.childPaintTransform` describes.
          key: _targetKey,
          controller: _overlayController,
          overlayChildBuilder: (context, info) {
            // A SmartList the cursor is in: the same menu as the triggers,
            // anchored at the placeholder, its options as the rows.
            final activeSmartList = _activeSmartList;
            if (activeSmartList != null) {
              final place = _menuPlacement(
                context,
                activeSmartList.start,
                info,
              );
              if (place == null) return const SizedBox.shrink();
              final menu = TextFieldTapRegion(
                child: SmartAutocompleteOverlay(
                  trigger: DotTriggerMatch(
                    start: activeSmartList.start,
                    end: activeSmartList.end,
                    query: '',
                    sigil: '{',
                  ),
                  entries: _smartListEntries(activeSmartList),
                  onSelect: _onSelectEntry,
                  onDismiss: _closeSmartList,
                  selectedIndex: _selectedPhraseIndex,
                  showUp: place.showUp,
                  extraHints: [
                    (key: '1-9', action: 'pick'),
                    if (activeSmartList.isMultiSelect)
                      (key: 'Space', action: 'tick'),
                  ],
                  // A value the list does not offer. The box's focus hangs
                  // under the field's, so typing there is still being in
                  // the note: the menu stays, and no checkpoint fires.
                  onCustomValue: _onSelectSmartListOption,
                  customFocusParent: _focus,
                  headerAction:
                      activeSmartList.isMultiSelect &&
                          _smartListChecked.isNotEmpty
                      ? (
                          label: 'Apply ${_smartListChecked.length}',
                          onPressed: _applySmartListChecked,
                        )
                      : null,
                ),
              );
              return place.showUp
                  ? Positioned(left: place.x, bottom: place.y, child: menu)
                  : Positioned(left: place.x, top: place.y, child: menu);
            }

            // 2. Autocomplete Trigger Menu
            final trigger = _currentTrigger;

            // 3. A misspelled word's corrections, when nothing is being
            // typed to trigger a menu of its own.
            final misspelling = _activeMisspelling;
            if (trigger == null && misspelling != null) {
              final place = _menuPlacement(context, misspelling.start, info);
              if (place == null) return const SizedBox.shrink();
              final menu = TextFieldTapRegion(
                child: SmartAutocompleteOverlay(
                  key: const Key('composer-spelling-menu'),
                  trigger: DotTriggerMatch(
                    start: misspelling.start,
                    end: misspelling.end,
                    query: misspelling.word,
                    sigil: '~',
                  ),
                  entries: _spellingEntries(misspelling),
                  onSelect: _onSelectEntry,
                  onDismiss: _closeSpelling,
                  selectedIndex: _selectedPhraseIndex,
                  showUp: place.showUp,
                  extraHints: [
                    if (_spellingSuggestions.isNotEmpty)
                      (key: '1-9', action: 'pick'),
                    (key: 'F7', action: 'next'),
                  ],
                ),
              );
              return place.showUp
                  ? Positioned(left: place.x, bottom: place.y, child: menu)
                  : Positioned(left: place.x, top: place.y, child: menu);
            }

            // 4. Clinical words to finish the one being typed.
            final wordPrefix = _wordPrefix;
            if (trigger == null &&
                wordPrefix != null &&
                _wordCompletions.isNotEmpty) {
              final place = _menuPlacement(context, wordPrefix.start, info);
              if (place == null) return const SizedBox.shrink();
              final menu = TextFieldTapRegion(
                child: SmartAutocompleteOverlay(
                  key: const Key('composer-word-menu'),
                  trigger: wordPrefix,
                  entries: _wordEntries(),
                  onSelect: _onSelectEntry,
                  onDismiss: _dismissCompletion,
                  selectedIndex: _selectedPhraseIndex,
                  showUp: place.showUp,
                ),
              );
              return place.showUp
                  ? Positioned(left: place.x, bottom: place.y, child: menu)
                  : Positioned(left: place.x, top: place.y, child: menu);
            }
            if (trigger == null) return const SizedBox.shrink();
            final place = _menuPlacement(context, trigger.start, info);
            if (place == null) return const SizedBox.shrink();

            final menu = TextFieldTapRegion(
              child: SmartAutocompleteOverlay(
                trigger: trigger,
                entries: _menuEntries(trigger),
                onSelect: _onSelectEntry,
                onDismiss: () {
                  _overlayController.hide();
                  setState(() {
                    _currentTrigger = null;
                    _selectedPhraseIndex = 0;
                  });
                },
                selectedIndex: _selectedPhraseIndex,
                showUp: place.showUp,
              ),
            );
            return place.showUp
                ? Positioned(left: place.x, bottom: place.y, child: menu)
                : Positioned(left: place.x, top: place.y, child: menu);
          },
          // A note that can no longer be edited is read, not typed into,
          // and a disabled field can only show a table as a column of
          // pipes: the reader gets the rendering.
          child: _editorOrPreview(
            theme,
            editable,
            fieldMinHeight: fieldMinHeight,
          ),
        ),
        if (widget.structuredBody != null && widget.structuredBody is! LeadingStructuredBody) ...[
          const SizedBox(height: 16),
          RepaintBoundary(child: widget.structuredBody!),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final editable = _c.isEditable;
    final phrases = _c.smartPhrases.isNotEmpty
        ? _c.smartPhrases
        : SmartPhraseCatalog.defaults;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactMode = constraints.maxHeight < 240;

        final toolbar = Obx(() {
          // Reads the sections so the bar's placeholder count and the
          // provenance strip follow what is typed.
          _c.sections.length;
          return Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
              border: Border(
                bottom: BorderSide(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFE2E8F0),
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (editable) ...[
                  Row(
                    children: [
                      Expanded(
                        child: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _text,
                          builder: (context, val, _) {
                            return SmartToolsActionBar(
                              sectionKey: _key,
                              onFormat: _onFormat,
                              unresolvedCount: SmartListParser.findAll(
                                val.text,
                              ).length,
                              availablePhrases: phrases,
                              onJumpNextSmartList: _jumpToNextSmartList,
                              onSelectPhrase: _onSelectPhrase,
                              onInsertToken: _onInsertToken,
                              onAddSection: addSection,
                              sectionOffers: SectionHeadingCatalog.offer(
                                val.text,
                                _specs,
                              ),
                              onOpenHelp: _openHelpGuide,
                              spelling: _spellCheckAvailable
                                  ? SpellingToolState(
                                      enabled: _text.spellCheckEnabled,
                                      misspelledCount:
                                          _text.shownMisspellings.length,
                                      onNext: _jumpToNextMisspelling,
                                      onToggle: _toggleSpellCheck,
                                      completionEnabled: _completionOn,
                                      onToggleCompletion: _toggleWordCompletion,
                                    )
                                  : null,
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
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
                        onPressed: () {
                          setState(() {
                            _previewing = !_previewing;
                            if (_previewing) {
                              _previewText.value = _text.text;
                            }
                          });
                        },
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        key: Key('composer-guide-btn-$_key'),
                        tooltip: 'What You Can Do (Guide & Cheatsheet)',
                        icon: const Icon(LucideIcons.helpCircle, size: 15),
                        visualDensity: VisualDensity.compact,
                        onPressed: _openHelpGuide,
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                _ProvenanceStrip(
                  controller: _c,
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
                  outline: widget.outline,
                  onJumpTo: jumpTo,
                  onReorder: editable ? reorderSections : null,
                  onAddSection: editable ? addSection : null,
                  sectionOffers: SectionHeadingCatalog.offer(
                    _text.text,
                    _specs,
                  ),
                ),
              ],
            ),
          );
        });

        if (compactMode) {
          return Stack(
            children: [
              ListView(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                children: [
                  toolbar,
                  const SizedBox(height: 8),
                  _buildEditorBody(theme, editable, phrases),
                ],
              ),
              if (editable && !_previewing)
                Positioned(
                  right: 16,
                  bottom: 12,
                  child: ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _text,
                    builder: (context, val, _) {
                      final all = SmartListParser.findAll(val.text);
                      if (all.isEmpty) return const SizedBox.shrink();
                      final defaultCount = all
                          .where((m) => m.hasDefault)
                          .length;
                      return SmartListProgressHud(
                        totalCount: all.length,
                        currentIndex: 0,
                        defaultCount: defaultCount,
                        onPrev: _jumpToPrevSmartList,
                        onNext: _jumpToNextSmartList,
                        onAcceptNormals: defaultCount > 0
                            ? _acceptAllDefaults
                            : null,
                      );
                    },
                  ),
                ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // At large text in a short pane the toolbar can be taller than
            // the room it has. It never takes more than half: past that it
            // scrolls on its own and the document keeps the rest.
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
              child: SingleChildScrollView(primary: false, child: toolbar),
            ),
            Expanded(
              child: Stack(
                children: [
                  LayoutBuilder(
                    builder: (context, inner) {
                      const padding = EdgeInsets.fromLTRB(20, 12, 20, 40);
                      // What is left under the toolbar is the field's floor,
                      // less the list's padding and the gap above the field.
                      final fieldMinHeight = inner.maxHeight.isFinite
                          ? inner.maxHeight - padding.vertical - _promptGap
                          : null;
                      return ListView(
                        padding: padding,
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        children: [
                          _buildEditorBody(
                            theme,
                            editable,
                            phrases,
                            fieldMinHeight:
                                fieldMinHeight != null && fieldMinHeight > 0
                                ? fieldMinHeight
                                : null,
                          ),
                        ],
                      );
                    },
                  ),
                  if (editable && !_previewing)
                    Positioned(
                      right: 20,
                      bottom: 12,
                      child: ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _text,
                        builder: (context, val, _) {
                          final all = SmartListParser.findAll(val.text);
                          if (all.isEmpty) return const SizedBox.shrink();
                          final defaultCount = all
                              .where((m) => m.hasDefault)
                              .length;
                          return SmartListProgressHud(
                            totalCount: all.length,
                            currentIndex: 0,
                            defaultCount: defaultCount,
                            onPrev: _jumpToPrevSmartList,
                            onNext: _jumpToNextSmartList,
                            onAcceptNormals: defaultCount > 0
                                ? _acceptAllDefaults
                                : null,
                          );
                        },
                      ),
                    ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Where each section's text came from, named in words beside its title.
/// Interactive pills allow quick jumping to any section with live completion status,
/// adding modular headings, and modal reordering of section blocks.
class _ProvenanceStrip extends StatelessWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;
  final ValueListenable<List<NoteHeading>>? outline;
  final void Function(String key)? onJumpTo;
  final void Function(int oldIndex, int newIndex)? onReorder;
  final void Function(String title)? onAddSection;

  /// What the `+` offers: the same list the toolbar and `##` get.
  final List<SectionHeadingOffer> sectionOffers;

  const _ProvenanceStrip({
    required this.controller,
    required this.sections,
    this.outline,
    this.onJumpTo,
    this.onReorder,
    this.onAddSection,
    this.sectionOffers = const [],
  });

  void _showReorderDialog(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    showDialog<void>(
      context: context,
      builder: (ctx) {
        return Dialog(
          backgroundColor: isDark ? const Color(0xFF1E293B) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420, maxHeight: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 14),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.12,
                          ),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          LucideIcons.arrowUpDown,
                          size: 16,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Reorder Sections',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'Drag handles to change section order in note',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.hintColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(LucideIcons.x, size: 16),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.of(ctx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Divider(height: 1),
                  Flexible(
                    child: outline != null
                        ? ValueListenableBuilder<List<NoteHeading>>(
                            valueListenable: outline!,
                            builder: (context, headings, _) {
                              if (headings.isEmpty) {
                                return const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Text('No headings to reorder'),
                                  ),
                                );
                              }
                              return Theme(
                                data: theme.copyWith(
                                  canvasColor: Colors.transparent,
                                ),
                                child: ReorderableListView.builder(
                                  shrinkWrap: true,
                                  buildDefaultDragHandles: false,
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                  ),
                                  itemCount: headings.length,
                                  onReorder: (oldIndex, newIndex) {
                                    onReorder?.call(oldIndex, newIndex);
                                  },
                                  itemBuilder: (context, i) {
                                    final h = headings[i];
                                    final key = h.key;
                                    return KeyedSubtree(
                                      key: ValueKey(
                                        'reorder-${h.key}-${h.start}',
                                      ),
                                      child: Obx(() {
                                        final state = controller.sections[key];
                                        final needsAttention =
                                            controller.pendingNarrative
                                                .containsKey(key) ||
                                            (state?.isUnreviewedAiDraft ??
                                                false);
                                        final hasContent =
                                            state?.narrative
                                                .trim()
                                                .isNotEmpty ??
                                            false;
                                        return Container(
                                          margin: const EdgeInsets.symmetric(
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isDark
                                                ? const Color(0xFF0F172A)
                                                : const Color(0xFFF8FAFC),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(
                                              color: isDark
                                                  ? const Color(0xFF334155)
                                                  : const Color(0xFFE2E8F0),
                                            ),
                                          ),
                                          child: ListTile(
                                            dense: true,
                                            contentPadding: EdgeInsets.only(
                                              left:
                                                  8.0 +
                                                  8.0 *
                                                      (h.level - 2).clamp(0, 4),
                                              right: 12,
                                            ),
                                            leading:
                                                ReorderableDragStartListener(
                                                  index: i,
                                                  child: MouseRegion(
                                                    cursor:
                                                        SystemMouseCursors.grab,
                                                    child: Padding(
                                                      padding:
                                                          const EdgeInsets.all(
                                                            6,
                                                          ),
                                                      child: Icon(
                                                        LucideIcons
                                                            .gripVertical,
                                                        size: 16,
                                                        color: theme.hintColor,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            title: Text(
                                              h.title,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: h.level <= 2
                                                    ? FontWeight.w600
                                                    : FontWeight.normal,
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            trailing: needsAttention
                                                ? const Icon(
                                                    LucideIcons.circleAlert,
                                                    size: 15,
                                                    color: Color(0xFFF59E0B),
                                                  )
                                                : hasContent
                                                ? const Icon(
                                                    LucideIcons.check,
                                                    size: 15,
                                                    color: Color(0xFF10B981),
                                                  )
                                                : null,
                                          ),
                                        );
                                      }),
                                    );
                                  },
                                ),
                              );
                            },
                          )
                        : const SizedBox.shrink(),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton.tonal(
                      onPressed: () => Navigator.of(ctx).pop(),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canReorder =
        onReorder != null && controller.isEditable && sections.length > 1;
    final canAdd = onAddSection != null && controller.isEditable;

    return Wrap(
      spacing: 6,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final s in sections)
          _SectionPill(
            section: s,
            controller: controller,
            onTap: onJumpTo == null ? null : () => onJumpTo!(s.key),
          ),
        if (canReorder)
          IconButton.outlined(
            key: const Key('composer-reorder-sections'),
            tooltip: 'Reorder sections',
            onPressed: () => _showReorderDialog(context),
            icon: const Icon(LucideIcons.arrowUpDown, size: 12),
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.all(5),
            constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
            style: IconButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        if (canAdd)
          PopupMenuButton<String>(
            key: const Key('composer-add-section-menu'),
            tooltip: 'Add section heading',
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onSelected: (val) {
              if (val == '__custom__') {
                SmartToolsActionBar.promptCustomSection(context, onAddSection!);
              } else {
                onAddSection!(val);
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: '__custom__',
                child: Row(
                  children: [
                    Icon(LucideIcons.penLine, size: 14),
                    SizedBox(width: 8),
                    Text('Custom Section...'),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              for (final o in sectionOffers)
                PopupMenuItem(
                  value: o.title,
                  child: Text(
                    o.title,
                    style: o.fromTemplate
                        ? const TextStyle(fontWeight: FontWeight.w600)
                        : null,
                  ),
                ),
            ],
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isDark
                      ? const Color(0xFF334155)
                      : const Color(0xFFCBD5E1),
                  style: BorderStyle.solid,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    LucideIcons.plus,
                    size: 11,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'Section',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SectionPill extends StatelessWidget {
  final ComposerSection section;
  final ClinicalNoteComposerController controller;
  final VoidCallback? onTap;

  const _SectionPill({
    required this.section,
    required this.controller,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final state = controller.sections[section.key];
    final hasContent = state?.narrative.trim().isNotEmpty ?? false;
    final needsAttention =
        controller.pendingNarrative.containsKey(section.key) ||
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

    return Tooltip(
      message: 'Jump to ${section.title}',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('section-pill-${section.key}'),
          onTap: onTap,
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
                    section.title,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: hasContent
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: textColor,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                // The origin is words as well as an icon, so at large text
                // it gives way too instead of pushing the pill past the edge.
                Flexible(child: _OriginBadge(origin: origin)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Quick-add chip row showing template sections currently missing from the note.
class _MissingSectionsBar extends StatelessWidget {
  final List<String> missing;
  final ValueChanged<String> onAdd;

  const _MissingSectionsBar({required this.missing, required this.onAdd});

  @override
  Widget build(BuildContext context) {
    if (missing.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F2922) : const Color(0xFFF0FDFA),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: const Color(0xFF0D9488).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.sparkles, size: 13, color: Color(0xFF0D9488)),
          const SizedBox(width: 6),
          // The label scrolls with the chips: at large text a label held
          // outside the scroller would leave them no room.
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  Text(
                    'Missing sections:',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF0D9488),
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (final title in missing)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ActionChip(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        avatar: const Icon(
                          LucideIcons.plus,
                          size: 12,
                          color: Color(0xFF0D9488),
                        ),
                        label: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0D9488),
                          ),
                        ),
                        backgroundColor: isDark
                            ? const Color(0xFF134E4A)
                            : Colors.white,
                        side: BorderSide(
                          color: const Color(0xFF0D9488).withValues(alpha: 0.4),
                        ),
                        onPressed: () => onAdd(title),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Banner displayed in editor mode when an Allergies section is detected,
/// allowing the clinician to open the allergy form or sync patient allergies directly into the note.
class _AllergiesSyncBar extends StatelessWidget {
  final Future<void> Function() onUpdate;
  final Future<void> Function() onSync;

  const _AllergiesSyncBar({required this.onUpdate, required this.onSync});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF13222B) : const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: const Color(0xFF0D9488).withValues(alpha: 0.3),
        ),
      ),
      child: Row(
        children: [
          const Icon(
            LucideIcons.shieldAlert,
            size: 14,
            color: Color(0xFF0D9488),
          ),
          const SizedBox(width: 8),
          // The message on the left and the two buttons on the right while
          // they fit on one line; when they do not (a narrow panel, large
          // text) the buttons wrap under the message.
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Text(
                  'Allergies section detected in note',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: isDark
                        ? const Color(0xFFE2E8F0)
                        : const Color(0xFF0F172A),
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    InkWell(
                      key: const Key('btn-sync-bar-update-allergies'),
                      onTap: onUpdate,
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF0284C7).withValues(alpha: 0.2)
                              : const Color(0xFFE0F2FE),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: const Color(
                              0xFF0284C7,
                            ).withValues(alpha: 0.4),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.shield,
                              size: 12,
                              color: Color(0xFF0284C7),
                            ),
                            SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                'Update Allergies',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF0284C7),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    InkWell(
                      key: const Key('btn-sync-bar-sync-allergies'),
                      onTap: onSync,
                      borderRadius: BorderRadius.circular(5),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0D9488,
                          ).withValues(alpha: isDark ? 0.2 : 0.12),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(
                            color: const Color(
                              0xFF0D9488,
                            ).withValues(alpha: 0.5),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.refreshCw,
                              size: 12,
                              color: Color(0xFF0D9488),
                            ),
                            SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                'Sync to Note',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF0D9488),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown while the note has a history section (past medical, medications,
/// family and social): fills them from the patient's recorded history.
class _HistorySyncBar extends StatelessWidget {
  final Future<void> Function() onSync;

  const _HistorySyncBar({required this.onSync});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpacing.sm),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.smPlus, vertical: AppSpacing.xsPlus),
      decoration: BoxDecoration(
        color: AppColors.tint(colors.accent),
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: AppColors.tintBorder(colors.accent)),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.history, size: AppDimensions.iconXs, color: colors.accent),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xsPlus,
              children: [
                Text('History sections in note', style: context.text.label.copyWith(color: colors.textPrimary)),
                TextButton.icon(
                  key: const Key('btn-sync-bar-insert-history'),
                  onPressed: onSync,
                  icon: const Icon(LucideIcons.download, size: AppDimensions.iconXs),
                  label: const Text('Insert from history'),
                ),
              ],
            ),
          ),
        ],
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
          Flexible(
            child: Text(origin.displayName, style: theme.textTheme.labelSmall),
          ),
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

class _ComposerTopActions extends StatelessWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;
  final SmartLinkContext? smartLinkContext;
  final VoidCallback? onSigned;
  final Future<void> Function(String reason)? onAddAddendum;
  final Future<void> Function(String reason)? onRetract;

  const _ComposerTopActions({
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
    final document = controller.note.document;
    final missing = document == null
        ? const <String>[]
        : NoteDocument.missingTemplateHeadings(document, [
            for (final s in sections) NoteSectionSpec(s.key, s.title),
          ]);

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
      final busy =
          controller.status.value == ComposerStatus.saving ||
          controller.status.value == ComposerStatus.signing;

      if (controller.note.status.isRetracted) {
        return const SizedBox.shrink();
      }

      return Wrap(
        alignment: WrapAlignment.end,
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          IconButton.outlined(
            key: const Key('composer-print'),
            tooltip: 'Print note (PDF)',
            onPressed: busy ? null : () => _print(),
            icon: const Icon(LucideIcons.printer, size: 14),
            style: IconButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.all(6),
              minimumSize: const Size(32, 32),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
          if (onRetract != null)
            IconButton.outlined(
              key: const Key('composer-retract'),
              tooltip: 'Mark entered in error',
              onPressed: busy ? null : () => _retract(context),
              icon: const Icon(LucideIcons.undo2, size: 14),
              style: IconButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: theme.colorScheme.error,
                side: BorderSide(
                  color: theme.colorScheme.error.withValues(alpha: 0.5),
                ),
                padding: const EdgeInsets.all(6),
                minimumSize: const Size(32, 32),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
          if (controller.isEditable) ...[
            IconButton.outlined(
              key: const Key('composer-copy-forward'),
              tooltip: 'Import Context (Copy Forward)',
              icon: const Icon(LucideIcons.copy, size: 14),
              style: IconButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                minimumSize: const Size(32, 32),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              onPressed: busy ? null : () => _openCopyForward(context),
            ),
            IconButton.outlined(
              key: const Key('composer-save'),
              tooltip: 'Save draft',
              onPressed: busy ? null : controller.checkpointNow,
              icon: const Icon(LucideIcons.save, size: 14),
              style: IconButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.all(6),
                minimumSize: const Size(32, 32),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
            Tooltip(
              message: controller.canSign ? 'Sign note' : 'Signing blocked',
              child: FilledButton.icon(
                key: const Key('composer-sign'),
                onPressed: busy || !controller.canSign
                    ? null
                    : () => _confirmAndSign(context),
                icon: const Icon(LucideIcons.penLine, size: 13),
                label: const Text('Sign'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0D9488),
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ] else if (onAddAddendum != null) ...[
            Tooltip(
              message: 'Add addendum to signed note',
              child: FilledButton.icon(
                key: const Key('composer-addendum'),
                onPressed: busy ? null : () => _addendum(context),
                icon: const Icon(LucideIcons.cornerDownRight, size: 13),
                label: const Text('Addendum'),
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 32),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    });
  }
}

class _ComposerStatusBar extends StatelessWidget {
  final ClinicalNoteComposerController controller;

  const _ComposerStatusBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Obx(() {
      final note = controller.note;
      final docText = note.document ?? '';
      final wordCount = docText.trim().isEmpty
          ? 0
          : RegExp(r'\S+').allMatches(docText.trim()).length;

      final countStyle = TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B),
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      // A floor rather than a fixed height, and a Wrap rather than a Row:
      // at large text the counts move under the attribution instead of
      // running off the edge.
      return Container(
        constraints: const BoxConstraints(minHeight: 28),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          border: Border(
            top: BorderSide(
              color: isDark
                  ? const Color(0xFF334155).withValues(alpha: 0.6)
                  : const Color(0xFFE2E8F0),
            ),
          ),
        ),
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              _AttributionLine(
                note: note,
                style: TextStyle(
                  fontSize: 11,
                  color: isDark
                      ? const Color(0xFF94A3B8)
                      : const Color(0xFF64748B),
                ),
              ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('$wordCount words', style: countStyle),
                  Text(
                    '·',
                    style: TextStyle(
                      fontSize: 11,
                      color: isDark
                          ? const Color(0xFF64748B)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
                  Text('${docText.length} chars', style: countStyle),
                ],
              ),
            ],
          ),
        ),
      );
    });
  }
}

/// One option of the SmartList the menu is about.
/// A spelling menu row: put this word in place of the misspelled one.
class _SpellingFix {
  final String replacement;
  const _SpellingFix(this.replacement);
}

/// A spelling menu row: stop flagging the word in this note.
class _SpellingIgnore {
  const _SpellingIgnore();
}

/// A spelling menu row: add the word to the clinician's own dictionary.
class _SpellingAddToDictionary {
  const _SpellingAddToDictionary();
}

/// A word menu row: finish the word being typed as this one.
class _WordChoice {
  final String word;
  const _WordChoice(this.word);
}

class _SmartListChoice {
  final String option;
  const _SmartListChoice(this.option);
}
