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
class ClinicalNoteComposer extends StatelessWidget {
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
  });

  /// The width at which a side list earns its place. Below this it would eat
  /// the writing area, which is the thing the clinician came for.
  static const double _wideBreakpoint = 900;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= _wideBreakpoint;
        return Column(
          children: [
            _ComposerHeader(controller: controller, custom: header),
            Expanded(
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 220,
                          child: _SectionNav(
                            controller: controller,
                            sections: sections,
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        Expanded(
                          child: _SectionList(
                            controller: controller,
                            sections: sections,
                            structuredBody: structuredBody,
                            smartLinkContext: smartLinkContext,
                          ),
                        ),
                      ],
                    )
                  : _SectionList(
                      controller: controller,
                      sections: sections,
                      structuredBody: structuredBody,
                      smartLinkContext: smartLinkContext,
                    ),
            ),
            _ComposerActions(
              controller: controller,
              sections: sections,
              smartLinkContext: smartLinkContext,
              onSigned: onSigned,
              onAddAddendum: onAddAddendum,
              onRetract: onRetract,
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
      return Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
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
            const SizedBox(height: 4),
            _AttributionLine(note: note),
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
    return Obx(() {
      final label = controller.statusLabel;
      if (label.isEmpty) return const SizedBox.shrink();

      final failed = controller.status.value == ComposerStatus.error;
      final theme = Theme.of(context);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (controller.status.value == ComposerStatus.saving ||
              controller.status.value == ComposerStatus.signing)
            const Padding(
              padding: EdgeInsets.only(right: 6),
              child: SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          Text(
            label,
            key: const Key('composer-status'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: failed ? theme.colorScheme.error : null,
              fontWeight: failed ? FontWeight.bold : null,
            ),
          ),
        ],
      );
    });
  }
}

class _SectionNav extends StatelessWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;

  const _SectionNav({required this.controller, required this.sections});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: sections.length,
      itemBuilder: (context, i) {
        final section = sections[i];
        return Obx(() {
          final state = controller.sections[section.key];
          final needsAttention =
              controller.pendingNarrative.containsKey(section.key) ||
              (state?.isUnreviewedAiDraft ?? false);
          return ListTile(
            dense: true,
            title: Text(section.title),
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
  }
}

/// The canvas: one document whose headings are fixed lines and whose text
/// between them is the sections.
///
/// Each region is still its own keyed editor underneath — same provenance,
/// same regeneration rule, same storage — so this is presentation, not a
/// change of model. What makes it read as one page: no boxes, headings
/// styled as headings, fields that grow with their text, and the cursor
/// crossing from the end of one region into the start of the next with the
/// arrow keys, the way it would in a single field. Focus nodes live here
/// rather than in the editors so a region can hand the cursor to its
/// neighbour.
class _SectionList extends StatefulWidget {
  final ClinicalNoteComposerController controller;
  final List<ComposerSection> sections;
  final Widget? structuredBody;
  final SmartLinkContext? smartLinkContext;

  const _SectionList({
    required this.controller,
    required this.sections,
    this.structuredBody,
    this.smartLinkContext,
  });

  @override
  State<_SectionList> createState() => _SectionListState();
}

class _SectionListState extends State<_SectionList> {
  final Map<String, FocusNode> _nodes = {};

  /// Where the cursor should land in the region about to receive focus:
  /// the start when arriving from above, the end when arriving from below.
  /// Read once by that region, then cleared.
  _CursorLanding? _landing;

  FocusNode _nodeFor(String key) =>
      _nodes.putIfAbsent(key, () => FocusNode(debugLabel: 'section:$key'));

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _moveFocus(int from, int delta) {
    final to = from + delta;
    if (to < 0 || to >= widget.sections.length) return;
    _landing = delta > 0 ? _CursorLanding.start : _CursorLanding.end;
    _nodeFor(widget.sections[to].key).requestFocus();
  }

  _CursorLanding? _takeLanding() {
    final l = _landing;
    _landing = null;
    return l;
  }

  @override
  Widget build(BuildContext context) {
    // ListView.builder rather than a Column in a scroll view (§28): a note
    // type with many sections should not build them all to show three.
    final sections = widget.sections;
    final count = sections.length + (widget.structuredBody != null ? 1 : 0);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      itemCount: count,
      itemBuilder: (context, i) {
        if (i >= sections.length) {
          return RepaintBoundary(child: widget.structuredBody!);
        }
        return RepaintBoundary(
          child: _SectionEditor(
            controller: widget.controller,
            section: sections[i],
            smartLinkContext: widget.smartLinkContext,
            focusNode: _nodeFor(sections[i].key),
            onMoveFocus: (delta) => _moveFocus(i, delta),
            takeLanding: _takeLanding,
          ),
        );
      },
    );
  }
}

enum _CursorLanding { start, end }

/// One section: its text, its provenance, and anything waiting on a decision.
class _SectionEditor extends StatefulWidget {
  final ClinicalNoteComposerController controller;
  final ComposerSection section;
  final SmartLinkContext? smartLinkContext;

  /// Owned by the list, so a neighbour can be given the cursor.
  final FocusNode focusNode;
  final void Function(int delta) onMoveFocus;
  final _CursorLanding? Function() takeLanding;

  const _SectionEditor({
    required this.controller,
    required this.section,
    required this.focusNode,
    required this.onMoveFocus,
    required this.takeLanding,
    this.smartLinkContext,
  });

  @override
  State<_SectionEditor> createState() => _SectionEditorState();
}

class _SectionEditorState extends State<_SectionEditor> {
  late final SmartTextEditingController _text;
  FocusNode get _focus => widget.focusNode;
  final LayerLink _layerLink = LayerLink();
  final OverlayPortalController _overlayController = OverlayPortalController();
  DotTriggerMatch? _currentDotTrigger;
  Worker? _sync;

  /// The pointer is over this region. With focus, decides whether the
  /// smart-tools bar is shown: on a page of prose the bar belongs to the
  /// region being written, not to every heading at once.
  bool _hovering = false;

  /// Whether this section is showing the rendering instead of the editor.
  ///
  /// Per section rather than per note: a clinician checking how one table came
  /// out should not lose their place in the section they were writing.
  bool _previewing = false;

  @override
  void initState() {
    super.initState();
    _text = SmartTextEditingController(
      text: widget.controller.sections[widget.section.key]?.narrative ?? '',
    );
    _focus
      ..onKeyEvent = _onKey
      ..addListener(_onFocusChange);

    _text.addListener(_onTextChanged);

    // Adopting external changes — a dictation landing, a regeneration being
    // accepted — happens here rather than in build(). Assigning to a
    // TextEditingController notifies its listeners, and doing that during a
    // build schedules another build, which assigns again: the widget never
    // settles and the frame loop spins forever.
    _sync = ever(widget.controller.sections, (_) => _adoptExternalText());
  }

  void _onTextChanged() {
    if (!mounted || !widget.controller.isEditable) return;
    final trigger = _text.getActiveDotTrigger();
    if (trigger != null) {
      setState(() {
        _currentDotTrigger = trigger;
      });
      if (!_overlayController.isShowing) {
        _overlayController.show();
      }
    } else {
      if (_overlayController.isShowing) {
        _overlayController.hide();
      }
      if (_currentDotTrigger != null) {
        setState(() {
          _currentDotTrigger = null;
        });
      }
    }
  }

  /// Only while the field is not being typed in, so a clinician is never
  /// interrupted mid-word.
  void _adoptExternalText() {
    if (!mounted || _focus.hasFocus) return;
    final text =
        widget.controller.sections[widget.section.key]?.narrative ?? '';
    if (_text.text != text) _text.text = text;
  }

  /// F2 jumps to the next smart list. The arrow keys, at the very end or
  /// the very start of a region, carry the cursor into the neighbouring
  /// region — what a single field would do, and what makes the sections
  /// read as one document rather than five boxes.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.f2) {
      _jumpToNextSmartList();
      return KeyEventResult.handled;
    }
    final sel = _text.selection;
    if (!sel.isValid || !sel.isCollapsed) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowDown &&
        sel.baseOffset >= _text.text.length) {
      widget.onMoveFocus(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp && sel.baseOffset == 0) {
      widget.onMoveFocus(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _onFocusChange() {
    if (_focus.hasFocus) {
      switch (widget.takeLanding()) {
        case _CursorLanding.start:
          _text.selection = const TextSelection.collapsed(offset: 0);
        case _CursorLanding.end:
          _text.selection = TextSelection.collapsed(offset: _text.text.length);
        case null:
          break;
      }
    } else {
      if (_overlayController.isShowing) {
        _overlayController.hide();
      }
      // Losing focus is a checkpoint (§29): the clinician has moved on from
      // this section, which is a better moment to tell the server than an
      // arbitrary timer.
      widget.controller.checkpointNow();
    }
    // The smart-tools bar follows focus.
    if (mounted) setState(() {});
  }

  Future<void> _jumpToNextSmartList() async {
    final match = SmartListParser.findNext(
      _text.text,
      _text.selection.baseOffset,
    );
    if (match == null) return;

    _text.selection = TextSelection(
      baseOffset: match.start,
      extentOffset: match.end,
    );

    final selected = await SmartListPickerSheet.show(context, match);
    if (selected != null && mounted) {
      if (!_text.replaceSmartList(match, selected)) {
        AppToast.warning(
          'Not applied',
          'The text changed while the list was open and the placeholder is gone.',
        );
        return;
      }
      widget.controller.onNarrativeTyped(widget.section.key, _text.text);
    }
  }

  void _onSelectPhrase(SmartPhrase phrase) {
    final resolved = SmartLinkResolver.resolve(
      phrase.content,
      widget.smartLinkContext ?? const SmartLinkContext(),
    );

    if (_currentDotTrigger != null) {
      _text.expandTrigger(_currentDotTrigger!, resolved);
    } else {
      final cur = _text.selection.baseOffset < 0
          ? _text.text.length
          : _text.selection.baseOffset;
      final prefix = _text.text.substring(0, cur);
      final suffix = _text.text.substring(cur);
      final sep = prefix.isEmpty || prefix.endsWith('\n') ? '' : '\n';
      final newText = prefix + sep + resolved + suffix;
      _text.text = newText;

      final firstMatch = SmartListParser.regex.firstMatch(resolved);
      if (firstMatch != null) {
        final selStart = prefix.length + sep.length + firstMatch.start;
        final selEnd = prefix.length + sep.length + firstMatch.end;
        _text.selection = TextSelection(
          baseOffset: selStart,
          extentOffset: selEnd,
        );
      } else {
        _text.selection = TextSelection.collapsed(
          offset: prefix.length + sep.length + resolved.length,
        );
      }
    }

    widget.controller.onNarrativeTyped(widget.section.key, _text.text);
    if (_overlayController.isShowing) {
      _overlayController.hide();
    }
    setState(() {
      _currentDotTrigger = null;
    });
  }

  /// The editor, its rendering, or both side by side.
  ///
  /// Markdown is styled as it is typed, so the preview is not there to reveal
  /// what the text means — it is there for the things inline styling cannot
  /// show: a table as a grid, a checkbox as a box. On a wide screen both fit,
  /// and nobody has to toggle to check a table came out right.
  Widget _editorOrPreview(
    BuildContext context,
    ThemeData theme,
    String key,
    SectionNarrative state,
  ) {
    if (!widget.controller.isEditable) {
      return _rendered(theme, key, state);
    }
    if (_previewing) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= _splitBreakpoint;
          if (!wide) return _rendered(theme, key, state);

          return IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _field(key)),
                const SizedBox(width: 12),
                Expanded(child: _rendered(theme, key, state)),
              ],
            ),
          );
        },
      );
    }
    return _field(key);
  }

  /// Below this the split view is two columns too narrow to write in, so the
  /// preview replaces the editor rather than sitting beside it.
  static const double _splitBreakpoint = 900;

  /// The prose of one region: no border, no fill, growing with its text.
  /// The heading above it is the only chrome, which is what lets the
  /// regions read as one page.
  Widget _field(String key) {
    final theme = Theme.of(context);
    return TextField(
      key: Key('composer-field-$key'),
      controller: _text,
      focusNode: _focus,
      minLines: widget.section.minLines,
      maxLines: null,
      style: theme.textTheme.bodyMedium?.copyWith(fontSize: 14.5, height: 1.55),
      decoration: InputDecoration.collapsed(
        hintText: widget.section.hint ?? 'Write here, or type . for a phrase',
        hintStyle: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
          fontSize: 14.5,
          height: 1.55,
        ),
      ),
      onChanged: (value) => widget.controller.onNarrativeTyped(key, value),
    );
  }

  Widget _rendered(ThemeData theme, String key, SectionNarrative state) {
    return Container(
      key: Key('composer-rendered-$key'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: state.narrative.trim().isEmpty
          ? Text(
              widget.section.hint ?? '',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          : ClinicalMarkdownView(source: state.narrative),
    );
  }

  void _onFormat(SmartFormat format) {
    if (!widget.controller.isEditable) return;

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

    widget.controller.onNarrativeTyped(widget.section.key, _text.text);
    // The buttons are on a toolbar, so pressing one takes focus off the
    // field. Giving it back is what makes formatting then typing work.
    _focus.requestFocus();
  }

  void _onInsertToken(String token) {
    final resolved = SmartLinkResolver.resolve(
      token,
      widget.smartLinkContext ?? const SmartLinkContext(),
    );
    final cur = _text.selection.baseOffset < 0
        ? _text.text.length
        : _text.selection.baseOffset;
    var prefix = _text.text.substring(0, cur);
    var suffix = _text.text.substring(cur);

    // A generated table is a block: markdown reads it as a grid only when it
    // starts its own line and is not run into whatever follows. Dropped at the
    // cursor mid-sentence it would stay a row of pipes, so a multi-line token
    // opens and closes its own paragraph.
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
    widget.controller.onNarrativeTyped(widget.section.key, _text.text);
  }

  @override
  void dispose() {
    _sync?.dispose();
    _text.removeListener(_onTextChanged);
    _focus
      ..removeListener(_onFocusChange)
      ..onKeyEvent = null;
    // The node is the list's; it outlives this region being scrolled away.
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final key = widget.section.key;

    return Obx(() {
      final state = widget.controller.sections[key] ?? const SectionNarrative();
      final pending = widget.controller.pendingNarrative[key];

      final active = _focus.hasFocus || _hovering;
      final headingColor = _focus.hasFocus
          ? theme.colorScheme.primary
          : theme.colorScheme.onSurface;

      return MouseRegion(
        onEnter: (_) => setState(() => _hovering = true),
        onExit: (_) => setState(() => _hovering = false),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // The heading is a fixed line: a clinician can neither delete
              // nor retype it, so the key beneath it can never be wrong.
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      widget.section.title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: headingColor,
                      ),
                    ),
                  ),
                  _OriginBadge(origin: state.origin),
                  if (widget.controller.isEditable)
                    IconButton(
                      key: Key('composer-preview-toggle-$key'),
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
              Container(
                height: 1,
                margin: const EdgeInsets.only(top: 2, bottom: 8),
                color: theme.dividerColor.withValues(alpha: 0.6),
              ),
              if (widget.controller.isEditable && active) ...[
                SmartToolsActionBar(
                  sectionKey: key,
                  onFormat: _onFormat,
                  unresolvedCount: SmartListParser.findAll(_text.text).length,
                  availablePhrases: widget.controller.smartPhrases.isNotEmpty
                      ? widget.controller.smartPhrases
                      : SmartPhraseCatalog.defaults,
                  onJumpNextSmartList: _jumpToNextSmartList,
                  onSelectPhrase: _onSelectPhrase,
                  onInsertToken: _onInsertToken,
                ),
                const SizedBox(height: 6),
              ],
              CompositedTransformTarget(
                link: _layerLink,
                child: OverlayPortal(
                  controller: _overlayController,
                  overlayChildBuilder: (context) {
                    if (_currentDotTrigger == null) {
                      return const SizedBox.shrink();
                    }
                    return CompositedTransformFollower(
                      link: _layerLink,
                      targetAnchor: Alignment.bottomLeft,
                      followerAnchor: Alignment.topLeft,
                      offset: const Offset(0, 4),
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: SmartPhraseAutocompleteOverlay(
                          trigger: _currentDotTrigger!,
                          phrases: widget.controller.smartPhrases.isNotEmpty
                              ? widget.controller.smartPhrases
                              : SmartPhraseCatalog.defaults,
                          onSelect: _onSelectPhrase,
                          onDismiss: () {
                            _overlayController.hide();
                            setState(() {
                              _currentDotTrigger = null;
                            });
                          },
                        ),
                      ),
                    );
                  },
                  // A note that can no longer be edited is read, not typed
                  // into, and a disabled TextField can only show a table as a
                  // column of pipes. The editor keeps the field; the reader
                  // gets the rendering.
                  child: _editorOrPreview(context, theme, key, state),
                ),
              ),
              if (state.isUnreviewedAiDraft)
                _AiReviewPrompt(
                  onAccept: () => widget.controller.markSectionReviewed(key),
                ),
              if (pending != null)
                _RegenerationPrompt(
                  proposed: pending,
                  onAccept: () => widget.controller.acceptPendingNarrative(key),
                  onDismiss: () =>
                      widget.controller.dismissPendingNarrative(key),
                ),
            ],
          ),
        ),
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
    // §30: concise, and honest about what signing costs.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign clinical note?'),
        content: const Text(
          'After signing, this note cannot be edited. A correction is recorded '
          'as an addendum, which names you and says why.',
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

      return Container(
        padding: const EdgeInsets.all(12),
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
