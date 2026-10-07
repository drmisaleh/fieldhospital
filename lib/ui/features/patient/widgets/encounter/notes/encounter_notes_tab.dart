import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../../data/models/clinical_service.dart';
import '../../../../../../data/models/patient.dart';
import '../../../../../../data/models/clinical_entry.dart';
import '../../../../../../data/models/clinical_authorship.dart';
import '../../../../auth/controllers/auth_controller.dart';
import '../../../../workspace/widgets/patient_scope.dart';
import '../../generate_document_dialog.dart';
import '../../clinical_entry_history_dialog.dart';
import '../../../../../../data/models/clinical_note_type.dart';
import '../../../../../../data/services/device_settings.dart';
import '../../clinical_note_composer.dart';
import '../../clinical_note_composer_sheet.dart';
import '../../../controllers/clinical_note_composer_controller.dart';
import '../../../controllers/draft_persistence.dart';
import '../../../controllers/encounter_draft_workspace.dart';
import 'draft_note_type_picker.dart';
import 'encounter_draft_panel.dart';
import '../../smart_tools/clinical_copy_forward_dialog.dart';
import '../../../controllers/patient_controller.dart';
import '../encounter_detail_shared.dart';
import '../timeline/encounter_clinical_entry_card.dart';
import '../../../../../design_system/design_system.dart';

/// Chronological relationship between an encounter and the currently viewed encounter.
enum EncounterChronology { current, future, previous }

/// How the notes list was left — which encounters open, which filter, what
/// search — kept per patient on this device.
///
/// Held in [DraftPersistence] under a scope of its own, beside — not inside —
/// the patient's form drafts: it must not read as unsaved work on the tab
/// chip, and it must survive the chart closing, which a form draft does not.
/// It goes with everything else there on sign-out or a user switch, since on
/// a shared tablet it is a trace of whose chart was open.
class NotesListMemory {
  static const _expandedForm = 'expanded';
  static const _encountersField = 'encounters';
  static const _viewForm = 'view';
  static const _filterField = 'filter';
  static const _searchField = 'search';
  static const _selectedField = 'selected';
  static const _listScrollField = 'listScroll';
  static const _readerScrollField = 'readerScroll';

  static const String defaultFilter = 'all';

  static String scopeFor(String patientId) => 'notes_list.$patientId';

  /// The encounters to show open: what was left open last time, or, for a
  /// chart never opened here, just [currentEncounterId].
  static Set<String> load(String patientId, String currentEncounterId) {
    final saved = DraftPersistence.instance.read(scopeFor(patientId));
    final raw = saved[_expandedForm]?[_encountersField];
    if (raw is List) {
      return {
        for (final id in raw)
          if (id is String) id,
      };
    }
    return {currentEncounterId};
  }

  static void save(String patientId, Set<String> expanded) =>
      _put(patientId, _expandedForm, {_encountersField: expanded.toList()});

  /// The filter chip that was selected, or [defaultFilter].
  static String loadFilter(String patientId) {
    final raw = DraftPersistence.instance.read(
      scopeFor(patientId),
    )[_viewForm]?[_filterField];
    return raw is String && raw.isNotEmpty ? raw : defaultFilter;
  }

  /// The search text that was in the box, or nothing.
  static String loadSearch(String patientId) {
    final raw = DraftPersistence.instance.read(
      scopeFor(patientId),
    )[_viewForm]?[_searchField];
    return raw is String ? raw : '';
  }

  /// The note that was open in the reader, or null. Whether it still exists
  /// is the tab's to check: a note can be deleted between visits.
  static String? loadSelected(String patientId) {
    final raw = DraftPersistence.instance.read(
      scopeFor(patientId),
    )[_viewForm]?[_selectedField];
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  /// How far the list was scrolled, or 0.
  static double loadListScroll(String patientId) =>
      _double(patientId, _listScrollField);

  /// How far the reader was scrolled — meaningful only with the note it was
  /// saved beside, which [loadSelected] gives.
  static double loadReaderScroll(String patientId) =>
      _double(patientId, _readerScrollField);

  static double _double(String patientId, String field) {
    final raw = DraftPersistence.instance.read(
      scopeFor(patientId),
    )[_viewForm]?[field];
    return raw is num && raw.isFinite && raw >= 0 ? raw.toDouble() : 0;
  }

  static void saveView(
    String patientId, {
    required String filter,
    required String search,
    String? selected,
    double listScroll = 0,
    double readerScroll = 0,
  }) => _put(patientId, _viewForm, {
    _filterField: filter,
    _searchField: search,
    _selectedField: selected,
    _listScrollField: listScroll,
    _readerScrollField: readerScroll,
  });

  /// Replace one form in the scope, keeping the others: the store writes a
  /// scope whole.
  static void _put(String patientId, String form, Map<String, Object?> fields) {
    final scope = scopeFor(patientId);
    final forms = DraftPersistence.instance.read(scope);
    forms[form] = fields;
    DraftPersistence.instance.write(scope, forms);
  }
}

/// How the Notes tab's wide layout is split: the list on the left, the
/// reader or docked draft on the right.
class NotesSplit {
  final double list;
  final double draft;
  const NotesSplit({required this.list, required this.draft});

  static const double dividerWidth = 8;
  static const double minListWidth = 240;

  /// The composer's own minimum: narrower squeezes its action row.
  static const double minDraftWidth = 400;

  /// The split for a body [total] wide. With no [draftWidth] dragged yet the
  /// list takes about a third, clamped as it always did; otherwise the right
  /// pane takes what was dragged, kept between the composer's minimum and
  /// what leaves the list its own.
  static NotesSplit fit(double total, double? draftWidth) {
    final usable = total - dividerWidth;
    if (draftWidth == null) {
      final list = (total * 0.32).clamp(260.0, 340.0);
      return NotesSplit(list: list, draft: usable - list);
    }
    final maxDraft = usable - minListWidth;
    final draft = maxDraft < minDraftWidth
        ? maxDraft
        : draftWidth.clamp(minDraftWidth, maxDraft);
    return NotesSplit(list: usable - draft, draft: draft);
  }
}

/// Groups clinical notes by their associated encounter.
class _EncounterNoteGroup {
  final ClinicalService encounter;
  final EncounterChronology chronology;
  final List<ClinicalEntry> notes;

  bool get isCurrent => chronology == EncounterChronology.current;
  bool get isFuture => chronology == EncounterChronology.future;
  bool get isPrevious => chronology == EncounterChronology.previous;

  const _EncounterNoteGroup({
    required this.encounter,
    required this.chronology,
    required this.notes,
  });
}

/// Dedicated documentation workspace for an encounter.
///
/// Provides a responsive Master-Detail split view on desktop/tablet and a
/// stacked list-detail view on mobile. Enables filtering by clinical note type
/// (Medical Progress, Nursing, Consultation, Initial Assessment, Drafts),
/// drafting with SmartTools, reviewing audit trails, adding addenda, and signing.
class EncounterNotesTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;
  final AuthController authCtrl;

  /// The draft being written on this encounter, owned by the patient's
  /// session so it outlives this tab. The tab shows its composer in the
  /// right pane while the draft is docked; undocked, the encounter view
  /// floats it over every tab.
  final EncounterDraftWorkspace workspace;

  const EncounterNotesTab({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
    required this.authCtrl,
    required this.workspace,
  });

  @override
  State<EncounterNotesTab> createState() => _EncounterNotesTabState();
}

class _EncounterNotesTabState extends State<EncounterNotesTab> {
  final RxString _selectedCategoryFilter = 'all'.obs;
  final RxString _searchQuery = ''.obs;
  final TextEditingController _searchController = TextEditingController();

  /// Start where they were left. A saved offset past the end is clamped by
  /// the scroll position itself on attach.
  late final ScrollController _listScrollController = ScrollController(
    initialScrollOffset: NotesListMemory.loadListScroll(widget.patient.id),
  );
  late final ScrollController _detailScrollController = ScrollController(
    initialScrollOffset: NotesListMemory.loadReaderScroll(widget.patient.id),
  );

  /// Scrolling is continuous; the memory is written once it settles.
  Timer? _scrollSaveTimer;

  void _onScrolled() {
    _scrollSaveTimer?.cancel();
    _scrollSaveTimer = Timer(const Duration(milliseconds: 250), _rememberView);
  }

  double _offsetOf(ScrollController c) => c.hasClients ? c.offset : 0;

  /// Encounter IDs that are expanded in the master list.
  /// Current encounter is expanded by default.
  final Set<String> _expandedEncounterIds = <String>{};

  /// The right pane's width as dragged, raw; [NotesSplit.fit] clamps it on
  /// use. Seeded from this device's last drag and written back on release.
  double? _draftPaneWidth;

  @override
  void initState() {
    super.initState();
    _expandedEncounterIds.addAll(
      NotesListMemory.load(widget.patient.id, widget.encounter.id),
    );
    _selectedCategoryFilter.value = NotesListMemory.loadFilter(
      widget.patient.id,
    );
    final search = NotesListMemory.loadSearch(widget.patient.id);
    _searchQuery.value = search.trim();
    _searchController.text = search;
    _selectedEntryId = NotesListMemory.loadSelected(widget.patient.id);
    _listScrollController.addListener(_onScrolled);
    _detailScrollController.addListener(_onScrolled);
    if (Get.isRegistered<DeviceSettings>()) {
      _draftPaneWidth = Get.find<DeviceSettings>().notesDraftPaneWidth.value;
    }
  }

  void _commitDraftPaneWidth(double total) {
    if (!Get.isRegistered<DeviceSettings>()) return;
    final fitted = NotesSplit.fit(total, _draftPaneWidth).draft;
    _draftPaneWidth = fitted;
    Get.find<DeviceSettings>().setNotesDraftPaneWidth(fitted);
  }

  @override
  void didUpdateWidget(EncounterNotesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patient.id != widget.patient.id) {
      _expandedEncounterIds
        ..clear()
        ..addAll(NotesListMemory.load(widget.patient.id, widget.encounter.id));
    } else if (oldWidget.encounter.id != widget.encounter.id) {
      _expandedEncounterIds.add(widget.encounter.id);
      _rememberExpanded();
    }
  }

  void _rememberExpanded() =>
      NotesListMemory.save(widget.patient.id, _expandedEncounterIds);

  void _rememberView() {
    if (!mounted) return;
    NotesListMemory.saveView(
      widget.patient.id,
      filter: _selectedCategoryFilter.value,
      search: _searchController.text,
      selected: _selectedEntryId,
      listScroll: _offsetOf(_listScrollController),
      readerScroll: _offsetOf(_detailScrollController),
    );
  }

  void _selectEntry(String? id) {
    final changed = _selectedEntryId != id;
    setState(() {
      _selectedEntryId = id;
    });
    if (changed && _detailScrollController.hasClients) {
      _detailScrollController.jumpTo(0);
    }
    _rememberView();
  }

  void _setFilter(String key) {
    _selectedCategoryFilter.value = key;
    _rememberView();
  }

  void _setSearch(String text) {
    _searchQuery.value = text.trim();
    _rememberView();
  }

  void _toggleEncounterExpansion(String encounterId) {
    setState(() {
      if (_expandedEncounterIds.contains(encounterId)) {
        _expandedEncounterIds.remove(encounterId);
      } else {
        _expandedEncounterIds.add(encounterId);
      }
    });
    _rememberExpanded();
  }

  void _expandAllEncounters(Iterable<String> ids) {
    setState(() {
      _expandedEncounterIds.addAll(ids);
    });
    _rememberExpanded();
  }

  void _collapseAllEncounters() {
    setState(() {
      _expandedEncounterIds.clear();
      _expandedEncounterIds.add(widget.encounter.id);
    });
    _rememberExpanded();
  }

  /// Explicitly chosen note ID. When null, the first note in the filtered
  /// list is displayed by default on wide viewports.
  String? _selectedEntryId;

  EncounterDraftWorkspace get workspace => widget.workspace;

  /// Whether the right pane is showing the draft composer. It is, exactly
  /// when a draft is open and docked here; floating or hidden, the encounter
  /// view owns its display and this pane reads notes.
  bool get _isViewingDraft =>
      workspace.hasDraft && workspace.dock.value == DraftDock.docked;

  Patient get patient => widget.patient;
  ClinicalService get encounter => widget.encounter;
  bool get canEdit => widget.canEdit;
  PatientController get patientCtrl => widget.patientCtrl;
  AuthController get authCtrl => widget.authCtrl;

  @override
  void dispose() {
    _scrollSaveTimer?.cancel();
    _searchController.dispose();
    _listScrollController.dispose();
    _detailScrollController.dispose();
    super.dispose();
  }

  /// Start writing [draft] in this tab's right pane, or bring it back there.
  void _openDraftInWorkspace(ClinicalEntry draft) {
    // The width decides where a first note goes on this device: beside the
    // chart where there is room, in this tab where there is not.
    workspace.open(draft, screenWidth: MediaQuery.sizeOf(context).width);
  }

  Future<void> _copyNoteToCurrentDraft(
    BuildContext context,
    ClinicalEntry previousNote,
  ) async {
    if (!canEdit) {
      showEncounterPermissionDenied();
      return;
    }
    // Only a signed note is carried forward: a draft was never the record,
    // and a note withdrawn as entered in error is not to be repeated.
    if (previousNote.status != ClinicalNoteStatus.signed) {
      AppToast.warning(
        'Not copied',
        previousNote.status == ClinicalNoteStatus.enteredInError
            ? 'This note was withdrawn as entered in error.'
            : 'Only a signed note can be copied forward.',
      );
      return;
    }
    final author = ClinicalAuthor.of(authCtrl.user.value);
    if (author == null) {
      AppToast.error('Cannot start a note', ClinicalAuthor.refusalMessage);
      return;
    }

    final draftResult = await ClinicalCopyForwardDialog.show(
      context: context,
      patient: patient,
      currentEncounterId: encounter.id,
      initialSourceNote: previousNote,
    );

    if (draftResult != null && context.mounted) {
      final draft = draftResult.draft.copyWith(
        encounterId: encounter.id,
        patientId: patient.id,
        authorId: author.id,
        authorName: author.name,
        authorRole: author.role,
      );
      _openDraftInWorkspace(draft);
    }
  }

  void _openNewSmartNote(
    BuildContext context,
    ClinicalEntryType type, {
    String? typeCode,
    List<NoteSectionSpec> sections = const [],
  }) {
    // Refused rather than attributed to an invented clinician: a note signed
    // by nobody reads as somebody's judgement and cannot be followed up.
    final author = ClinicalAuthor.of(authCtrl.user.value);
    if (author == null) {
      AppToast.error('Cannot start a note', ClinicalAuthor.refusalMessage);
      return;
    }

    if (workspace.hasDraft) {
      if (workspace.dock.value == DraftDock.hidden) {
        workspace.dockBack();
      } else {
        workspace.focusComposer();
      }
      return;
    }

    final draft = blankNoteDraft(
      type: type,
      typeCode: typeCode,
      sections: sections,
      encounterId: encounter.id,
      patientId: patient.id,
      author: author,
    );
    if (draft == null) {
      AppToast.error(
        'Cannot start a note',
        '${type.displayName} is not written in the composer.',
      );
      return;
    }
    _openDraftInWorkspace(draft);
  }

  bool _matchesCategory(ClinicalEntry entry, String category) {
    switch (category) {
      case 'progress':
        return entry.type == ClinicalEntryType.clinicalProgress;
      case 'nurse':
        return entry.type == ClinicalEntryType.nurseProgress;
      case 'consult':
        return entry.type == ClinicalEntryType.consultation;
      case 'assessment':
        return entry.type == ClinicalEntryType.initialAssessment ||
            entry.type == ClinicalEntryType.fullHxEx;
      case 'drafts':
        return entry.status == ClinicalNoteStatus.draft;
      case 'generic':
        return entry.type == ClinicalEntryType.genericNote;
      default:
        return true;
    }
  }

  bool _matchesSearch(ClinicalEntry entry, String query) {
    if (query.isEmpty) return true;
    final q = query.toLowerCase();

    if (entry.document?.toLowerCase().contains(q) == true) return true;
    if (entry.authorName.toLowerCase().contains(q)) return true;
    if (entry.authorRole.toLowerCase().contains(q)) return true;
    if (entry.type.displayName.toLowerCase().contains(q)) return true;

    final genericTitle = entry.genericNote?.title;
    if (genericTitle != null && genericTitle.toLowerCase().contains(q)) {
      return true;
    }
    if (entry.genericNote?.content.toLowerCase().contains(q) == true) {
      return true;
    }
    if (entry.clinicalProgress?.subjective.toLowerCase().contains(q) == true) {
      return true;
    }
    if (entry.clinicalProgress?.assessment.toLowerCase().contains(q) == true) {
      return true;
    }
    if (entry.clinicalProgress?.plan.toLowerCase().contains(q) == true) {
      return true;
    }
    if (entry.nurseProgress?.nursingAssessment.toLowerCase().contains(q) ==
        true) {
      return true;
    }
    if (entry.consultation?.specialty.toLowerCase().contains(q) == true) {
      return true;
    }
    if (entry.consultation?.reasonForConsultation.toLowerCase().contains(q) ==
        true) {
      return true;
    }
    if (entry.initialAssessment?.chiefComplaint.toLowerCase().contains(q) ==
        true) {
      return true;
    }
    if (entry.fullHxEx?.chiefComplaint.toLowerCase().contains(q) == true) {
      return true;
    }

    return false;
  }

  String _getNoteTitle(ClinicalEntry entry) {
    switch (entry.type) {
      case ClinicalEntryType.genericNote:
        final t = entry.genericNote?.title;
        return (t != null && t.trim().isNotEmpty) ? t : 'Clinical Note';
      case ClinicalEntryType.clinicalProgress:
        return 'Clinical Progress Note';
      case ClinicalEntryType.nurseProgress:
        final shift = entry.nurseProgress?.shift;
        return shift != null ? 'Nurse Note ($shift)' : 'Nurse Progress Note';
      case ClinicalEntryType.consultation:
        final spec = entry.consultation?.specialty;
        return spec != null ? '$spec Consultation' : 'Consultation Note';
      case ClinicalEntryType.initialAssessment:
        return 'Initial Assessment';
      case ClinicalEntryType.fullHxEx:
        return 'Full History & Physical';
      case ClinicalEntryType.diagnosis:
        return 'Diagnosis Record';
      case ClinicalEntryType.planOrders:
        return 'Care Plan & Orders';
    }
  }

  String _getNoteSnippet(ClinicalEntry entry) {
    if (entry.document != null && entry.document!.trim().isNotEmpty) {
      final snippet = extractSnippetFromDocument(entry.document!);
      if (snippet.isNotEmpty) return snippet;
    }

    switch (entry.type) {
      case ClinicalEntryType.genericNote:
        return entry.genericNote?.content ?? '';
      case ClinicalEntryType.clinicalProgress:
        final p = entry.clinicalProgress;
        if (p == null) return '';
        if (p.assessment.isNotEmpty) return 'A: ${p.assessment}';
        if (p.subjective.isNotEmpty) return 'S: ${p.subjective}';
        return p.plan;
      case ClinicalEntryType.nurseProgress:
        final n = entry.nurseProgress;
        if (n == null) return '';
        if (n.nursingAssessment.isNotEmpty) return n.nursingAssessment;
        return n.interventions;
      case ClinicalEntryType.consultation:
        final c = entry.consultation;
        return c?.reasonForConsultation ?? '';
      case ClinicalEntryType.initialAssessment:
        return entry.initialAssessment?.chiefComplaint ?? '';
      case ClinicalEntryType.fullHxEx:
        return entry.fullHxEx?.chiefComplaint ?? '';
      case ClinicalEntryType.diagnosis:
        return entry.diagnosis?.diagnosisName ?? '';
      case ClinicalEntryType.planOrders:
        return entry.planOrders?.admissionDispositionPlan ?? '';
    }
  }

  Widget _buildStatusChip(ClinicalEntry entry, {bool isEditing = false}) {
    final colors = context.colors;
    if (isEditing) {
      return AppBadge(
        label: 'EDITING',
        color: colors.accent,
        icon: LucideIcons.penLine,
        outlined: true,
      );
    }

    final (Color hue, String label) = switch (entry.status) {
      ClinicalNoteStatus.draft => (colors.warningStrong, 'DRAFT'),
      ClinicalNoteStatus.signed => (colors.successStrong, 'SIGNED'),
      ClinicalNoteStatus.enteredInError => (colors.dangerStrong, 'RETRACTED'),
    };
    return AppBadge(label: label, color: hue, outlined: true);
  }

  /// The hue an encounter group is drawn in: the accent for this one, info
  /// for a later one, muted for an earlier one.
  Color _chronologyHue(EncounterChronology chronology) {
    final colors = context.colors;
    return switch (chronology) {
      EncounterChronology.current => colors.accent,
      EncounterChronology.future => colors.info,
      EncounterChronology.previous => colors.textMuted,
    };
  }

  Widget _buildChronologyBadge(EncounterChronology chronology) {
    final label = switch (chronology) {
      EncounterChronology.current => 'CURRENT',
      EncounterChronology.future => 'FUTURE',
      EncounterChronology.previous => 'PREVIOUS',
    };
    return AppBadge(label: label, color: _chronologyHue(chronology));
  }

  Widget _buildFilterChip(
    String key,
    String label,
    String activeKey, {
    Color? activeColor,
  }) {
    final colors = context.colors;
    final isSelected = activeKey == key;
    final color = activeColor ?? colors.accent;

    return ChoiceChip(
      label: Text(
        label,
        style: AppTypography.bodySmall.copyWith(
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          color: isSelected ? colors.onAccent : colors.textBody,
        ),
      ),
      selected: isSelected,
      showCheckmark: false,
      visualDensity: VisualDensity.compact,
      color: AppChip.fill(context, selected: color, unselected: colors.fill),
      side: BorderSide(color: isSelected ? color : colors.border),
      onSelected: (_) => _setFilter(key),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Obx(() {
      final session = PatientScope.sessionOrFocused(context);
      final currentEncounterEntries = session.selectedEncounterClinicalEntries
          .toList();
      final patientAllEntries = session.selectedPatientClinicalEntries.toList();

      // Combine entries, ensuring current encounter entries take precedence if both present
      final Map<String, ClinicalEntry> entriesMap = {};
      for (final e in patientAllEntries) {
        entriesMap[e.id] = e;
      }
      for (final e in currentEncounterEntries) {
        entriesMap[e.id] = e;
      }
      final allEntries = entriesMap.values.toList();

      // Clinical notes are non-diagnosis and non-planEntries (which have their own dedicated tabs)
      // and top-level notes (not addenda to another note).
      final notes = allEntries.where((e) {
        return e.type != ClinicalEntryType.diagnosis &&
            e.type != ClinicalEntryType.planOrders &&
            !e.isAddendum;
      }).toList();

      // Sort newest first
      notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));

      final activeFilter = _selectedCategoryFilter.value;
      final query = _searchQuery.value;

      final filteredNotes = notes.where((e) {
        return _matchesCategory(e, activeFilter) && _matchesSearch(e, query);
      }).toList();

      // Group encounters for the master list
      final allEncounters = session.selectedPatientEncounters.toList();
      if (!allEncounters.any((enc) => enc.id == encounter.id)) {
        allEncounters.insert(0, encounter);
      }

      final currentNotes = filteredNotes
          .where((e) => e.encounterId == encounter.id)
          .toList();
      final currentGroup = _EncounterNoteGroup(
        encounter: encounter,
        chronology: EncounterChronology.current,
        notes: currentNotes,
      );

      final otherEncounters =
          allEncounters.where((enc) => enc.id != encounter.id).toList()
            ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

      final futureGroups = <_EncounterNoteGroup>[];
      final previousGroups = <_EncounterNoteGroup>[];

      for (final enc in otherEncounters) {
        final encNotes = filteredNotes
            .where((e) => e.encounterId == enc.id)
            .toList();
        if (encNotes.isNotEmpty) {
          final isFuture = enc.timestamp.isAfter(encounter.timestamp);
          final group = _EncounterNoteGroup(
            encounter: enc,
            chronology: isFuture
                ? EncounterChronology.future
                : EncounterChronology.previous,
            notes: encNotes,
          );
          if (isFuture) {
            futureGroups.add(group);
          } else {
            previousGroups.add(group);
          }
        }
      }

      final knownEncounterIds = allEncounters.map((e) => e.id).toSet();
      final orphanNotes = filteredNotes
          .where((e) => !knownEncounterIds.contains(e.encounterId))
          .toList();
      if (orphanNotes.isNotEmpty) {
        final Map<String, List<ClinicalEntry>> orphanMap = {};
        for (final note in orphanNotes) {
          orphanMap.putIfAbsent(note.encounterId, () => []).add(note);
        }
        for (final entry in orphanMap.entries) {
          final firstNote = entry.value.first;
          final isFuture = firstNote.createdAt.isAfter(encounter.timestamp);
          final group = _EncounterNoteGroup(
            encounter: ClinicalService(
              id: entry.key,
              patientId: patient.id,
              type: ServiceType.opd,
              timestamp: firstNote.createdAt,
            ),
            chronology: isFuture
                ? EncounterChronology.future
                : EncounterChronology.previous,
            notes: entry.value,
          );
          if (isFuture) {
            futureGroups.add(group);
          } else {
            previousGroups.add(group);
          }
        }
      }

      // Group encounters: Active encounter is pinned first, followed by future/subsequent encounters, then previous encounters
      final List<_EncounterNoteGroup> encounterGroups = [
        currentGroup,
        ...futureGroups,
        ...previousGroups,
      ];
      final orderedNotes = encounterGroups.expand((g) => g.notes).toList();

      // Counts for filter chips
      final progressCount = notes
          .where((e) => e.type == ClinicalEntryType.clinicalProgress)
          .length;
      final nurseCount = notes
          .where((e) => e.type == ClinicalEntryType.nurseProgress)
          .length;
      final consultCount = notes
          .where((e) => e.type == ClinicalEntryType.consultation)
          .length;
      final assessCount = notes
          .where(
            (e) =>
                e.type == ClinicalEntryType.initialAssessment ||
                e.type == ClinicalEntryType.fullHxEx,
          )
          .length;
      final draftsCount = notes
          .where((e) => e.status == ClinicalNoteStatus.draft)
          .length;

      // The remembered choice counts only while that note still exists: it
      // may have been deleted, or be another patient's if the id is stale.
      final chosenId =
          _selectedEntryId != null && notes.any((e) => e.id == _selectedEntryId)
          ? _selectedEntryId
          : null;
      // Determine effective selected note: prefer first note in current encounter
      final effectiveSelectedId =
          chosenId ??
          (currentNotes.isNotEmpty
              ? currentNotes.first.id
              : (filteredNotes.isNotEmpty ? filteredNotes.first.id : null));
      final selectedEntry = notes.firstWhereOrNull(
        (e) => e.id == effectiveSelectedId,
      );

      // Chronological addenda attached to selected entry
      final addenda = selectedEntry != null
          ? allEntries.where((e) => e.parentNoteId == selectedEntry.id).toList()
          : <ClinicalEntry>[];

      final colors = context.colors;
      return SizedBox(
        width: double.infinity,
        child: AppCard(
          // Inside the border, as the panel always laid its content.
          padding: const EdgeInsets.all(1),
          color: colors.inset,
          child: Column(
            children: [
              // UNIFIED CLINICAL TOOLBAR (Filters, Search & Actions in a Single Compact Bar)
              if (!_isViewingDraft &&
                  MediaQuery.viewInsetsOf(context).bottom == 0)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.mdPlus,
                    vertical: AppSpacing.sm,
                  ),
                  child: LayoutBuilder(
                    builder: (context, toolbarConstraints) {
                      // Large text needs the room a narrower bar would.
                      final roomy =
                          toolbarConstraints.maxWidth /
                          AppDimensions.textFactor(context);
                      final isNarrowToolbar = roomy < 750;
                      final stackSearch = roomy < 420;
                      final searchWidget = SizedBox(
                        width: isNarrowToolbar
                            ? 140
                            : AppDimensions.scaled(context, 180),
                        child: AppSearchField(
                          controller: _searchController,
                          onChanged: _setSearch,
                          hintText: 'Search notes...',
                        ),
                      );

                      final filterChipsWidget = Wrap(
                        spacing: AppSpacing.xsPlus,
                        runSpacing: AppSpacing.xsPlus,
                        children: [
                          _buildFilterChip(
                            'all',
                            'All (${notes.length})',
                            activeFilter,
                          ),
                          _buildFilterChip(
                            'progress',
                            'Medical ($progressCount)',
                            activeFilter,
                            activeColor: AppTheme.actionBright,
                          ),
                          _buildFilterChip(
                            'nurse',
                            'Nursing ($nurseCount)',
                            activeFilter,
                            activeColor: ClinicalEntryType.nurseProgress.color,
                          ),
                          _buildFilterChip(
                            'consult',
                            'Consults ($consultCount)',
                            activeFilter,
                            activeColor: ClinicalEntryType.consultation.color,
                          ),
                          _buildFilterChip(
                            'assessment',
                            'Assessments ($assessCount)',
                            activeFilter,
                            activeColor:
                                ClinicalEntryType.initialAssessment.color,
                          ),
                          if (draftsCount > 0)
                            _buildFilterChip(
                              'drafts',
                              'Drafts ($draftsCount)',
                              activeFilter,
                              activeColor: colors.warningStrong,
                            ),
                        ],
                      );

                      final actionsWidget = Wrap(
                        spacing: AppSpacing.xsPlus,
                        runSpacing: AppSpacing.xsPlus,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          // Compose Smart Note
                          FilledButton.icon(
                            key: const Key('btn-compose-note-workspace'),
                            style: AppButtonStyles.dense(),
                            icon: const Icon(
                              LucideIcons.penLine,
                              size: AppDimensions.iconXs,
                            ),
                            label: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text('Compose Note'),
                                SizedBox(width: AppSpacing.xs),
                                Icon(
                                  LucideIcons.sparkles,
                                  size: AppDimensions.iconXs,
                                ),
                              ],
                            ),
                            onPressed: () {
                              if (!canEdit) {
                                showEncounterPermissionDenied();
                                return;
                              }
                              _openNewSmartNote(
                                context,
                                ClinicalEntryType.clinicalProgress,
                              );
                            },
                          ),

                          // Generate Document
                          IconButton(
                            tooltip: 'Export Document',
                            icon: const Icon(
                              LucideIcons.fileDown,
                              size: AppDimensions.iconSm,
                            ),
                            color: colors.accent,
                            style: IconButton.styleFrom(
                              visualDensity: VisualDensity.standard,
                              minimumSize: const Size.square(
                                AppDimensions.minControlHeight,
                              ),
                              side: BorderSide(color: colors.borderStrong),
                              shape: const RoundedRectangleBorder(
                                borderRadius: AppRadius.buttonAll,
                              ),
                            ),
                            onPressed: () {
                              GenerateDocumentDialog.show(
                                context: context,
                                encounter: encounter,
                                patient: patient,
                                entries: notes,
                              );
                            },
                          ),
                        ],
                      );

                      if (isNarrowToolbar) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (stackSearch) ...[
                              searchWidget,
                              const SizedBox(height: AppSpacing.sm),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: actionsWidget,
                              ),
                            ] else
                              Row(
                                children: [
                                  Expanded(child: searchWidget),
                                  const SizedBox(width: AppSpacing.sm),
                                  actionsWidget,
                                ],
                              ),
                            const SizedBox(height: AppSpacing.xsPlus),
                            filterChipsWidget,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          Expanded(child: filterChipsWidget),
                          const SizedBox(width: AppSpacing.smPlus),
                          searchWidget,
                          const SizedBox(width: AppSpacing.smPlus),
                          actionsWidget,
                        ],
                      );
                    },
                  ),
                ),

              if (!_isViewingDraft &&
                  MediaQuery.viewInsetsOf(context).bottom == 0)
                const Divider(height: 1),

              // MASTER-DETAIL CONTENT AREA
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 768;

                    // A first note on an encounter with none: the composer must
                    // show even though there is nothing to list yet.
                    if (notes.isEmpty && !_isViewingDraft) {
                      return _buildEmptyState(context);
                    }

                    if (isWide) {
                      final total = constraints.maxWidth;
                      final split = NotesSplit.fit(total, _draftPaneWidth);
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // LEFT PANE: NOTES LIST
                          SizedBox(
                            width: split.list,
                            child: _buildNotesListPane(
                              context: context,
                              groups: encounterGroups,
                              selectedId: effectiveSelectedId,
                              searchQuery: query,
                            ),
                          ),

                          // DIVIDER: drag to resize the right pane. It is on
                          // the right, so dragging left widens it.
                          MouseRegion(
                            cursor: SystemMouseCursors.resizeLeftRight,
                            child: GestureDetector(
                              key: const Key('notes-split-divider'),
                              behavior: HitTestBehavior.opaque,
                              dragStartBehavior: DragStartBehavior.down,
                              onHorizontalDragUpdate: (d) => setState(() {
                                _draftPaneWidth = split.draft - d.delta.dx;
                              }),
                              onHorizontalDragEnd: (_) =>
                                  _commitDraftPaneWidth(total),
                              child: Container(
                                width: NotesSplit.dividerWidth,
                                color: colors.fill,
                                alignment: Alignment.center,
                                child: Container(
                                  width: 1,
                                  color: colors.border,
                                ),
                              ),
                            ),
                          ),

                          // RIGHT PANE: NOTE READER OR DRAFT WORKSPACE
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (workspace.hasDraft)
                                  _buildWorkspaceTabBar(
                                    context: context,
                                    selectedEntry: selectedEntry,
                                    orderedNotes: orderedNotes,
                                    isDark: isDark,
                                  ),
                                Expanded(
                                  child: _isViewingDraft
                                      ? buildDraftComposer(workspace)
                                      : (selectedEntry != null
                                            ? _buildNoteReaderPane(
                                                context: context,
                                                entry: selectedEntry,
                                                addenda: addenda,
                                                isDark: isDark,
                                              )
                                            : _buildNoSelectionPlaceholder()),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    } else {
                      // MOBILE / NARROW: Stacked view
                      if (_isViewingDraft) {
                        return Column(
                          children: [
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.sm,
                              ),
                              color: colors.fill,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: AppSpacing.sm,
                                runSpacing: AppSpacing.xs,
                                children: [
                                  TextButton.icon(
                                    icon: const Icon(
                                      LucideIcons.arrowLeft,
                                      size: AppDimensions.iconSm,
                                    ),
                                    label: const Text('Back to Notes'),
                                    // The draft stays open; the chip in the tab
                                    // strip brings it back.
                                    onPressed: workspace.hide,
                                  ),
                                  Wrap(
                                    spacing: AppSpacing.xs,
                                    runSpacing: AppSpacing.xxs,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        'Draft:',
                                        style: AppTypography.label.copyWith(
                                          color: colors.textBody,
                                        ),
                                      ),
                                      DraftNoteTypePicker(
                                        note: workspace.note!,
                                        workspace: workspace,
                                        isDark: isDark,
                                        canEdit: canEdit,
                                        author: ClinicalAuthor.of(
                                          authCtrl.user.value,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Expanded(child: buildDraftComposer(workspace)),
                          ],
                        );
                      } else if (chosenId != null && selectedEntry != null) {
                        return Column(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.sm,
                              ),
                              color: colors.fill,
                              child: LayoutBuilder(
                                builder: (context, barConstraints) {
                                  return SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    physics: const ClampingScrollPhysics(),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        minWidth: barConstraints.maxWidth,
                                      ),
                                      child: Row(
                                        children: [
                                          TextButton.icon(
                                            icon: const Icon(
                                              LucideIcons.arrowLeft,
                                              size: AppDimensions.iconSm,
                                            ),
                                            label: const Text('Back to Notes'),
                                            onPressed: () {
                                              _selectEntry(null);
                                            },
                                          ),
                                          const SizedBox(width: AppSpacing.sm),
                                          _buildNoteNavigationControl(
                                            context: context,
                                            notes: orderedNotes,
                                            currentNote: selectedEntry,
                                            isDark: isDark,
                                          ),
                                          if (workspace.hasDraft &&
                                              workspace.dock.value ==
                                                  DraftDock.hidden) ...[
                                            const Spacer(),
                                            const SizedBox(
                                              width: AppSpacing.sm,
                                            ),
                                            OutlinedButton.icon(
                                              icon: const Icon(
                                                LucideIcons.filePenLine,
                                                size: AppDimensions.iconXs,
                                              ),
                                              label: const Text('Resume Draft'),
                                              onPressed: workspace.dockBack,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                            Expanded(
                              child: _buildNoteReaderPane(
                                context: context,
                                entry: selectedEntry,
                                addenda: addenda,
                                isDark: isDark,
                              ),
                            ),
                          ],
                        );
                      } else {
                        return Column(
                          children: [
                            if (workspace.hasDraft &&
                                workspace.dock.value == DraftDock.hidden)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.lg,
                                  vertical: AppSpacing.sm,
                                ),
                                color: colors.selected,
                                child: Row(
                                  children: [
                                    Icon(
                                      LucideIcons.filePenLine,
                                      size: AppDimensions.iconXs,
                                      color: colors.accent,
                                    ),
                                    const SizedBox(width: AppSpacing.sm),
                                    Expanded(
                                      child: Text(
                                        'Draft in progress: ${draftNoteTitle(workspace.note!)}',
                                        style: AppTypography.label.copyWith(
                                          color: colors.accent,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: workspace.dockBack,
                                      child: const Text('Resume'),
                                    ),
                                  ],
                                ),
                              ),
                            Expanded(
                              child: _buildNotesListPane(
                                context: context,
                                groups: encounterGroups,
                                selectedId: null,
                                searchQuery: query,
                              ),
                            ),
                          ],
                        );
                      }
                    }
                  },
                ),
              ),
            ],
          ),
        ),
      );
    });
  }

  Widget _buildWorkspaceTabBar({
    required BuildContext context,
    required ClinicalEntry? selectedEntry,
    required List<ClinicalEntry> orderedNotes,
    required bool isDark,
  }) {
    final colors = context.colors;
    final readerTitle = selectedEntry != null
        ? _getNoteTitle(selectedEntry)
        : 'Note Reader';

    return Container(
      constraints: const BoxConstraints(
        minHeight: AppDimensions.minControlHeight,
      ),
      decoration: BoxDecoration(
        color: colors.fill,
        border: Border(bottom: BorderSide(color: colors.border)),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xxs,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // TAB 1: NOTE READER TAB
            _buildWorkspaceTabItem(
              icon: LucideIcons.bookOpen,
              label: readerTitle,
              isActive: !_isViewingDraft,
              onTap: () {
                if (_isViewingDraft) workspace.hide();
              },
            ),
            if (!_isViewingDraft && selectedEntry != null) ...[
              const SizedBox(width: AppSpacing.xsPlus),
              _buildNoteNavigationControl(
                context: context,
                notes: orderedNotes,
                currentNote: selectedEntry,
                isDark: isDark,
              ),
            ],
            const SizedBox(width: AppSpacing.sm),

            // TAB 2: ACTIVE DRAFT TAB
            if (workspace.composer.value != null)
              _buildWorkspaceDraftTabItem(
                context: context,
                note: workspace.note!,
                controller: workspace.composer.value!,
                isActive: _isViewingDraft,
                onTap: () {
                  if (_isViewingDraft) return;
                  // Beside or over the chart, the note is already on screen:
                  // the chip puts the cursor in it rather than pulling it
                  // back here. Hidden, it comes back into this pane.
                  switch (workspace.dock.value) {
                    case DraftDock.side:
                    case DraftDock.floating:
                      workspace.focusComposer();
                    case DraftDock.docked:
                    case DraftDock.hidden:
                      workspace.dockBack();
                  }
                },
                onUndock: workspace.undock,
                // Beside the chart is offered only where a column and the
                // chart both fit; narrower, the side dock would float anyway.
                onPinSide:
                    MediaQuery.sizeOf(context).width >=
                        EncounterDraftWorkspace.sideDockMinScreenWidth
                    ? workspace.pinSide
                    : null,
                onClose: () => confirmCloseDraft(context, workspace),
                isDark: isDark,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoteNavigationControl({
    required BuildContext context,
    required List<ClinicalEntry> notes,
    required ClinicalEntry currentNote,
    required bool isDark,
  }) {
    return NoteNavigationControl(
      notes: notes,
      currentNote: currentNote,
      onSelectNote: _selectEntry,
      getNoteTitle: _getNoteTitle,
      isDark: isDark,
      activeDraftNoteId: workspace.hasDraft ? workspace.note?.id : null,
    );
  }

  Widget _buildWorkspaceTabItem({
    required IconData icon,
    required String label,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    final colors = context.colors;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.badgeAll,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.smPlus,
            vertical: AppSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: isActive ? colors.card : null,
            borderRadius: AppRadius.badgeAll,
            // Transparent, not absent, when inactive: the tab keeps its size.
            border: Border.all(
              color: isActive ? colors.borderStrong : Colors.transparent,
            ),
            boxShadow: isActive ? AppShadows.raised(colors) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: AppDimensions.iconXs,
                color: isActive ? colors.accent : colors.textMuted,
              ),
              const SizedBox(width: AppSpacing.xsPlus),
              // A tab title: capped, with the whole note a tap away.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: AppDimensions.scaled(context, 180),
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label.copyWith(
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    color: isActive ? colors.textPrimary : colors.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A small icon action on the draft tab, at a full touch target.
  Widget _draftTabAction({
    Key? key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      visualDensity: VisualDensity.standard,
      constraints: const BoxConstraints(
        minWidth: AppDimensions.minControlHeight,
        minHeight: AppDimensions.minControlHeight,
      ),
      padding: EdgeInsets.zero,
      iconSize: AppDimensions.iconXs,
      color: context.colors.textMuted,
      onPressed: onPressed,
      icon: Icon(icon),
    );
  }

  Widget _buildWorkspaceDraftTabItem({
    required BuildContext context,
    required ClinicalEntry note,
    required ClinicalNoteComposerController controller,
    required bool isActive,
    required VoidCallback onTap,
    required VoidCallback onUndock,
    VoidCallback? onPinSide,
    required VoidCallback onClose,
    required bool isDark,
  }) {
    final colors = context.colors;
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        borderRadius: AppRadius.badgeAll,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.only(left: AppSpacing.smPlus),
          decoration: BoxDecoration(
            color: isActive ? colors.selected : colors.inset,
            borderRadius: AppRadius.badgeAll,
            border: Border.all(
              color: isActive ? colors.accent : colors.borderStrong,
              width: isActive ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.filePenLine,
                size: AppDimensions.iconXs,
                color: colors.accent,
              ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                'Draft:',
                style: AppTypography.label.copyWith(
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                  color: isActive ? colors.accent : colors.textBody,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              DraftNoteTypePicker(
                note: note,
                workspace: workspace,
                isDark: isDark,
                canEdit: canEdit,
                author: ClinicalAuthor.of(authCtrl.user.value),
              ),
              const SizedBox(width: AppSpacing.xsPlus),
              // Reactive live status indicator
              Obx(() {
                final status = controller.status.value;
                final isSaving =
                    status == ComposerStatus.saving ||
                    status == ComposerStatus.signing;
                final isSaved = status == ComposerStatus.saved;
                final isError = status == ComposerStatus.error;

                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (isSaving)
                      const Padding(
                        padding: EdgeInsets.only(right: AppSpacing.xs),
                        child: SizedBox(
                          width: 8,
                          height: 8,
                          child: CircularProgressIndicator(strokeWidth: 1.5),
                        ),
                      )
                    else if (isSaved)
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.xxs),
                        child: Icon(
                          LucideIcons.check,
                          size: 10,
                          color: colors.success,
                        ),
                      )
                    else if (isError)
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.xxs),
                        child: Icon(
                          LucideIcons.circleAlert,
                          size: 10,
                          color: colors.danger,
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(right: AppSpacing.xxs),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: colors.warning,
                          ),
                        ),
                      ),
                  ],
                );
              }),
              // Dock to the right: a column beside the chart.
              if (onPinSide != null)
                _draftTabAction(
                  key: const Key('btn-pin-side-draft'),
                  tooltip: 'Dock to the right — beside the chart',
                  icon: LucideIcons.panelRight,
                  onPressed: onPinSide,
                ),
              // Undock: float the composer over the whole chart.
              _draftTabAction(
                key: const Key('btn-undock-draft'),
                tooltip: 'Undock — write while reading the chart',
                icon: LucideIcons.pictureInPicture2,
                onPressed: onUndock,
              ),
              // Close button
              _draftTabAction(
                tooltip: 'Close draft',
                icon: LucideIcons.x,
                onPressed: onClose,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// [child] centred in the pane, and scrollable once large text makes it
  /// taller than the pane.
  Widget _centredInPane(Widget child) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(child: child),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return _centredInPane(
      AppEmptyState(
        icon: LucideIcons.fileText,
        title: 'No Clinical Notes Recorded',
        message:
            'Document clinical progress, nursing observations, or consultation reports for this encounter.',
        action: FilledButton.icon(
          icon: const Icon(LucideIcons.penLine, size: AppDimensions.iconSm),
          label: const Text('Compose First Note'),
          onPressed: () {
            if (!canEdit) {
              showEncounterPermissionDenied();
              return;
            }
            _openNewSmartNote(context, ClinicalEntryType.clinicalProgress);
          },
        ),
      ),
    );
  }

  Widget _buildNoSelectionPlaceholder() {
    return _centredInPane(
      const AppEmptyState(
        icon: LucideIcons.fileSearch,
        title: 'Select a Note to Read',
        message:
            'Pick an entry from the list on the left to inspect its full narrative and version trail.',
      ),
    );
  }

  String _getEncounterTitle(ClinicalService enc) {
    final base = enc.type.displayName;
    if (enc.clinicName != null && enc.clinicName!.trim().isNotEmpty) {
      return '$base • ${enc.clinicName}';
    }
    if (enc.wardNumber != null && enc.wardNumber!.trim().isNotEmpty) {
      return '$base • Ward ${enc.wardNumber}';
    }
    return base;
  }

  /// A note's title and its status pill: on one line when they fit, the pill
  /// at the end; otherwise the title wraps and the pill goes beneath it.
  Widget _titleWithBadge(Widget title, Widget badge) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [title, badge],
    );
  }

  Widget _buildNoteCard({
    required BuildContext context,
    required ClinicalEntry entry,
    required bool isSelected,
  }) {
    final colors = context.colors;
    final title = _getNoteTitle(entry);
    final snippet = _getNoteSnippet(entry);
    final timeStr = DateFormat('MMM dd, yyyy • HH:mm').format(entry.createdAt);
    final isCurrentlyEditing =
        workspace.hasDraft &&
        workspace.note != null &&
        workspace.note!.id.isNotEmpty &&
        workspace.note!.id == entry.id;
    final highlighted = isCurrentlyEditing || isSelected;

    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () {
          if (isCurrentlyEditing) {
            if (workspace.dock.value == DraftDock.hidden) {
              workspace.dockBack();
            }
            workspace.focusComposer();
            return;
          }
          // Reading a note takes the pane; a docked draft steps aside but
          // stays open.
          if (_isViewingDraft) workspace.hide();
          _selectEntry(entry.id);
        },
        borderRadius: AppRadius.insetAll,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(AppSpacing.smPlus),
          decoration: BoxDecoration(
            color: highlighted ? colors.selected : colors.card,
            borderRadius: AppRadius.insetAll,
            border: Border.all(
              color: highlighted ? colors.accent : colors.border,
              width: highlighted ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIconTile(
                    icon: entry.type.icon,
                    color: entry.type.color,
                    size: AppIconTileSize.small,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _titleWithBadge(
                      Text(
                        title,
                        style: context.text.cardTitle.copyWith(
                          color: isCurrentlyEditing ? colors.accent : null,
                        ),
                      ),
                      _buildStatusChip(entry, isEditing: isCurrentlyEditing),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsPlus),
              Text(
                '${entry.authorName} (${entry.authorRole}) • $timeStr',
                style: context.text.caption,
              ),
              if (snippet.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xsPlus),
                // A preview: the whole note is a tap away.
                Text(
                  snippet,
                  style: context.text.caption.copyWith(
                    color: colors.textSecondary,
                    height: 1.25,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNotesListPane({
    required BuildContext context,
    required List<_EncounterNoteGroup> groups,
    required String? selectedId,
    required String searchQuery,
  }) {
    final colors = context.colors;
    final totalNotesCount = groups.fold<int>(
      0,
      (sum, g) => sum + g.notes.length,
    );
    if (totalNotesCount == 0) {
      return _centredInPane(
        const AppEmptyState(
          icon: LucideIcons.filterX,
          title: 'No notes matching filter',
        ),
      );
    }

    final isSearching = searchQuery.trim().isNotEmpty;
    final allExpanded = groups.every(
      (g) => _expandedEncounterIds.contains(g.encounter.id),
    );

    return Column(
      children: [
        if (groups.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.xs,
              AppSpacing.sm,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${groups.length} Encounters • $totalNotesCount Notes',
                    style: context.text.caption.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () {
                    if (allExpanded) {
                      _collapseAllEncounters();
                    } else {
                      _expandAllEncounters(groups.map((g) => g.encounter.id));
                    }
                  },
                  icon: Icon(
                    allExpanded
                        ? LucideIcons.chevronsUp
                        : LucideIcons.chevronsDown,
                    size: AppDimensions.iconXs,
                  ),
                  label: Text(
                    allExpanded ? 'Collapse All' : 'Expand All',
                    style: AppTypography.caption.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView.builder(
            controller: _listScrollController,
            padding: const EdgeInsets.all(AppSpacing.md),
            itemCount: groups.length,
            itemBuilder: (context, groupIndex) {
              final group = groups[groupIndex];
              final isExpanded =
                  isSearching ||
                  _expandedEncounterIds.contains(group.encounter.id) ||
                  (selectedId != null &&
                      group.notes.any((n) => n.id == selectedId));
              final encTitle = _getEncounterTitle(group.encounter);
              final encDate = DateFormat(
                'MMM dd, yyyy • HH:mm',
              ).format(group.encounter.timestamp);
              final hue = _chronologyHue(group.chronology);

              final Color cardBg;
              final Color cardBorderColor;
              if (group.isPrevious) {
                cardBg = colors.card;
                cardBorderColor = colors.border;
              } else {
                cardBg = AppColors.tint(hue);
                cardBorderColor = AppColors.tintBorder(hue);
              }

              return Container(
                margin: const EdgeInsets.only(bottom: AppSpacing.md),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: AppRadius.insetAll,
                  border: Border.all(
                    color: cardBorderColor,
                    width: group.isCurrent ? 1.5 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // COLLAPSIBLE ENCOUNTER HEADER
                    Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: () =>
                            _toggleEncounterExpansion(group.encounter.id),
                        borderRadius: BorderRadius.vertical(
                          top: const Radius.circular(AppRadius.inset),
                          bottom: isExpanded
                              ? Radius.zero
                              : const Radius.circular(AppRadius.inset),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.smPlus,
                          ),
                          child: Row(
                            children: [
                              AnimatedRotation(
                                turns: isExpanded ? 0 : -0.25,
                                duration: const Duration(milliseconds: 200),
                                child: Icon(
                                  LucideIcons.chevronDown,
                                  size: AppDimensions.iconSm,
                                  color: hue,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Wrap(
                                      spacing: AppSpacing.sm,
                                      runSpacing: AppSpacing.xxs,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        // ENCOUNTER CHRONOLOGY BADGE (CURRENT, FUTURE, PREVIOUS)
                                        _buildChronologyBadge(group.chronology),
                                        Text(
                                          encTitle,
                                          style: context.text.cardTitle,
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: AppSpacing.xxs),
                                    Text(encDate, style: context.text.caption),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              AppBadge(
                                label: '${group.notes.length}',
                                color: hue,
                                outlined: true,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // EXPANDED NOTES LIST
                    if (isExpanded) ...[
                      const Divider(height: 1),
                      if (group.notes.isEmpty &&
                          !(group.isCurrent && workspace.hasDraft))
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.md),
                          child: Text(
                            'No notes recorded in this encounter',
                            style: context.text.caption.copyWith(
                              fontStyle: FontStyle.italic,
                              color: colors.textFaint,
                            ),
                            textAlign: TextAlign.center,
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.all(AppSpacing.sm),
                          child: Column(
                            children: [
                              if (group.isCurrent &&
                                  workspace.hasDraft &&
                                  workspace.note != null &&
                                  (workspace.note!.id.isEmpty ||
                                      !group.notes.any(
                                        (n) => n.id == workspace.note!.id,
                                      ))) ...[
                                _buildActiveUnsavedDraftCard(
                                  context: context,
                                  note: workspace.note!,
                                ),
                                const SizedBox(height: AppSpacing.xsPlus),
                              ],
                              for (final entry in group.notes) ...[
                                _buildNoteCard(
                                  context: context,
                                  entry: entry,
                                  isSelected: entry.id == selectedId,
                                ),
                                const SizedBox(height: AppSpacing.xsPlus),
                              ],
                            ],
                          ),
                        ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildActiveUnsavedDraftCard({
    required BuildContext context,
    required ClinicalEntry note,
  }) {
    final colors = context.colors;
    final title = draftNoteTitle(note);
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: () {
          if (workspace.dock.value == DraftDock.hidden) {
            workspace.dockBack();
          }
          workspace.focusComposer();
        },
        borderRadius: AppRadius.insetAll,
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.smPlus),
          decoration: BoxDecoration(
            color: colors.selected,
            borderRadius: AppRadius.insetAll,
            border: Border.all(color: colors.accent, width: 1.5),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AppIconTile(
                    icon: note.type.icon,
                    color: note.type.color,
                    size: AppIconTileSize.small,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: _titleWithBadge(
                      Text(
                        title,
                        style: context.text.cardTitle.copyWith(
                          color: colors.accent,
                        ),
                      ),
                      _buildStatusChip(note, isEditing: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.xsPlus),
              Text(
                'Draft in progress • Unsaved',
                style: context.text.caption.copyWith(
                  fontStyle: FontStyle.italic,
                  color: colors.accent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoteReaderPane({
    required BuildContext context,
    required ClinicalEntry entry,
    required List<ClinicalEntry> addenda,
    required bool isDark,
  }) {
    final colors = context.colors;
    final isCurrentEncounter = entry.encounterId == encounter.id;
    final title = _getNoteTitle(entry);
    final isDraft = entry.status == ClinicalNoteStatus.draft;
    final isSigned = entry.status == ClinicalNoteStatus.signed;
    final timeStr = DateFormat(
      'EEEE, MMMM d, yyyy • HH:mm',
    ).format(entry.createdAt);

    // One fact beside its icon; the text wraps rather than overflow.
    Widget metaItem(IconData icon, Color iconColor, String text, Color fg) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: AppDimensions.iconXs, color: iconColor),
          const SizedBox(width: AppSpacing.xsPlus),
          Flexible(
            child: Text(text, style: context.text.label.copyWith(color: fg)),
          ),
        ],
      );
    }

    return SingleChildScrollView(
      controller: _detailScrollController,
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // HISTORICAL / FUTURE NOTE BANNER
          if (!isCurrentEncounter) ...[
            Builder(
              builder: (ctx) {
                final isFutureNote = entry.createdAt.isAfter(
                  encounter.timestamp,
                );
                final bannerColor = isFutureNote
                    ? colors.info
                    : colors.warningStrong;
                final bannerTitle = isFutureNote
                    ? 'Future / Subsequent Encounter Note (Read-Only)'
                    : 'Previous Encounter Note (Read-Only)';
                final bannerDesc = isFutureNote
                    ? 'Recorded during a subsequent encounter (${DateFormat('MMM dd, yyyy • HH:mm').format(entry.createdAt)}). Cannot be edited or signed in this older encounter.'
                    : 'Recorded during a past encounter (${DateFormat('MMM dd, yyyy • HH:mm').format(entry.createdAt)}). Cannot be edited or signed in this encounter.';
                final bannerIcon = isFutureNote
                    ? LucideIcons.calendarClock
                    : LucideIcons.history;

                return Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: AppSpacing.lg),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.mdPlus,
                    vertical: AppSpacing.md,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.tint(bannerColor),
                    borderRadius: AppRadius.insetAll,
                    border: Border.all(
                      color: AppColors.tintBorder(bannerColor),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        bannerIcon,
                        size: AppDimensions.iconMd,
                        color: bannerColor,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(bannerTitle, style: context.text.cardTitle),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(bannerDesc, style: context.text.bodySmall),
                            const SizedBox(height: AppSpacing.sm),
                            FilledButton.icon(
                              style: AppButtonStyles.filledIn(
                                bannerColor,
                                foreground: colors.onAccent,
                              ),
                              icon: const Icon(
                                LucideIcons.copy,
                                size: AppDimensions.iconXs,
                              ),
                              label: const Text('Copy to Draft'),
                              onPressed: () =>
                                  _copyNoteToCurrentDraft(context, entry),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],

          // READER HEADER CARD
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppIconTile(
                      icon: entry.type.icon,
                      color: entry.type.color,
                      size: AppIconTileSize.large,
                    ),
                    const SizedBox(width: AppSpacing.mdPlus),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _titleWithBadge(
                            Text(title, style: context.text.dialogTitle),
                            _buildStatusChip(
                              entry,
                              isEditing:
                                  workspace.hasDraft &&
                                  workspace.note != null &&
                                  workspace.note!.id.isNotEmpty &&
                                  workspace.note!.id == entry.id,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            timeStr,
                            style: context.text.bodySmall.copyWith(
                              color: colors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: AppSpacing.md),
                const Divider(height: 1),
                const SizedBox(height: AppSpacing.md),

                // METADATA & SIGNATURE DETAILS
                Wrap(
                  spacing: AppSpacing.lgPlus,
                  runSpacing: AppSpacing.sm,
                  children: [
                    metaItem(
                      LucideIcons.user,
                      colors.textMuted,
                      'Author: ${entry.authorName} (${entry.authorRole})',
                      colors.textBody,
                    ),
                    if (entry.signedBy != null) ...[
                      metaItem(
                        LucideIcons.shieldCheck,
                        colors.success,
                        entry.signedAt == null
                            ? 'Signed by ${entry.signedBy} (time not recorded)'
                            : 'Signed by ${entry.signedBy} · ${DateFormat('MMM dd, HH:mm').format(entry.signedAt!)}',
                        colors.successStrong,
                      ),
                    ],
                    if (entry.version > 1) ...[
                      metaItem(
                        LucideIcons.history,
                        colors.textMuted,
                        'Revision: v${entry.version}',
                        colors.textBody,
                      ),
                    ],
                  ],
                ),

                const SizedBox(height: AppSpacing.mdPlus),

                // LIFECYCLE ACTION BUTTONS
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    if (isCurrentEncounter) ...[
                      // Only the author signs their own draft; another
                      // clinician's is theirs to finish.
                      if (isDraft &&
                          canEdit &&
                          entry.authorId == authCtrl.user.value?.uid) ...[
                        Builder(
                          builder: (context) {
                            final isCurrentlyEditing =
                                workspace.hasDraft &&
                                workspace.note != null &&
                                workspace.note!.id.isNotEmpty &&
                                workspace.note!.id == entry.id;
                            return FilledButton.icon(
                              key: const Key('btn-sign-review-draft'),
                              icon: Icon(
                                isCurrentlyEditing
                                    ? LucideIcons.penLine
                                    : LucideIcons.checkSquare,
                                size: AppDimensions.iconXs,
                              ),
                              label: Text(
                                isCurrentlyEditing
                                    ? 'Resume Editing'
                                    : 'Review & Sign Note',
                              ),
                              onPressed: () {
                                if (isCurrentlyEditing &&
                                    workspace.dock.value == DraftDock.hidden) {
                                  workspace.dockBack();
                                }
                                _openDraftInWorkspace(entry);
                              },
                            );
                          },
                        ),
                      ],
                      if (isSigned) ...[
                        OutlinedButton.icon(
                          icon: const Icon(
                            LucideIcons.plusCircle,
                            size: AppDimensions.iconXs,
                          ),
                          label: const Text('Add Addendum'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.accent,
                            side: BorderSide(color: colors.accent),
                          ),
                          onPressed: () {
                            ClinicalNoteComposerSheet.show(
                              context: context,
                              note: entry,
                            );
                          },
                        ),
                      ],
                    ] else ...[
                      FilledButton.icon(
                        icon: const Icon(
                          LucideIcons.copy,
                          size: AppDimensions.iconXs,
                        ),
                        label: const Text('Copy into Current Encounter Draft'),
                        onPressed: () =>
                            _copyNoteToCurrentDraft(context, entry),
                      ),
                    ],
                    if (entry.version > 1) ...[
                      TextButton.icon(
                        icon: const Icon(
                          LucideIcons.history,
                          size: AppDimensions.iconXs,
                        ),
                        label: Text('Audit History (v${entry.version})'),
                        onPressed: () {
                          ClinicalEntryHistoryDialog.show(
                            context: context,
                            entry: entry,
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: AppSpacing.lg),

          // FULL RENDERED BODY
          SizedBox(
            width: double.infinity,
            child: AppCard(
              padding: const EdgeInsets.all(AppSpacing.lgPlus),
              child: buildClinicalEntryCardBodyContent(
                context,
                patient,
                entry,
                isDark,
              ),
            ),
          ),

          // ADDENDA SECTION
          if (addenda.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xl),
            AppSectionHeader(
              icon: LucideIcons.filePlus,
              title: 'Addenda (${addenda.length})',
              tintTitle: false,
            ),
            const SizedBox(height: AppSpacing.md),
            ...addenda.map((addendum) {
              return Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: SizedBox(
                  width: double.infinity,
                  child: AppInset(
                    padding: AppInsets.card,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.xxs,
                          children: [
                            Text(
                              addendum.status == ClinicalNoteStatus.signed
                                  ? 'Addendum by ${addendum.authorName} (${addendum.authorRole})'
                                  : 'Draft addendum by ${addendum.authorName} (${addendum.authorRole}) - not signed',
                              style: AppTypography.clinicalValue.copyWith(
                                color: colors.accent,
                              ),
                            ),
                            Text(
                              DateFormat(
                                'MMM dd, yyyy • HH:mm',
                              ).format(addendum.createdAt),
                              style: context.text.caption,
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        buildClinicalEntryCardBodyContent(
                          context,
                          patient,
                          addendum,
                          isDark,
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

/// Compact note navigation control: [ < ] [ Note 3 of 8 ▾ ] [ > ]
///
/// Allows clinicians to quickly browse sequential notes (Previous / Next)
/// or jump directly to any note via the dropdown menu without leaving
/// the note reader or returning to the notes list.
class NoteNavigationControl extends StatelessWidget {
  final List<ClinicalEntry> notes;
  final ClinicalEntry currentNote;
  final ValueChanged<String> onSelectNote;
  final String Function(ClinicalEntry)? getNoteTitle;
  final bool isDark;
  final String? activeDraftNoteId;

  const NoteNavigationControl({
    super.key,
    required this.notes,
    required this.currentNote,
    required this.onSelectNote,
    this.getNoteTitle,
    this.isDark = false,
    this.activeDraftNoteId,
  });

  String _titleOf(ClinicalEntry entry) {
    if (getNoteTitle != null) {
      return getNoteTitle!(entry);
    }
    switch (entry.type) {
      case ClinicalEntryType.genericNote:
        final t = entry.genericNote?.title;
        return (t != null && t.trim().isNotEmpty) ? t : 'Clinical Note';
      case ClinicalEntryType.clinicalProgress:
        return 'Clinical Progress Note';
      case ClinicalEntryType.nurseProgress:
        final shift = entry.nurseProgress?.shift;
        return shift != null ? 'Nurse Note ($shift)' : 'Nurse Progress Note';
      case ClinicalEntryType.consultation:
        final spec = entry.consultation?.specialty;
        return spec != null ? '$spec Consultation' : 'Consultation Note';
      case ClinicalEntryType.initialAssessment:
        return 'Initial Assessment';
      case ClinicalEntryType.fullHxEx:
        return 'Full History & Physical';
      default:
        return entry.type.displayName;
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = notes.indexWhere((e) => e.id == currentNote.id);
    if (notes.length <= 1 || currentIndex == -1) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final canGoPrev = currentIndex > 0;
    final canGoNext = currentIndex < notes.length - 1;

    final prevNote = canGoPrev ? notes[currentIndex - 1] : null;
    final nextNote = canGoNext ? notes[currentIndex + 1] : null;

    final borderColor = colors.borderStrong;
    const target = AppDimensions.minControlHeight;

    Widget separator() =>
        Container(width: 1, height: AppDimensions.iconSm, color: borderColor);

    return Container(
      key: const Key('note-navigation-control'),
      decoration: BoxDecoration(
        color: colors.card,
        borderRadius: AppRadius.badgeAll,
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // PREVIOUS NOTE BUTTON (<)
          Tooltip(
            message: canGoPrev
                ? 'Previous note: ${_titleOf(prevNote!)}'
                : 'No previous note',
            child: InkWell(
              key: const Key('btn-prev-note'),
              onTap: canGoPrev ? () => onSelectNote(prevNote!.id) : null,
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(AppRadius.badge),
              ),
              child: SizedBox(
                width: target,
                height: target,
                child: Icon(
                  LucideIcons.chevronLeft,
                  size: AppDimensions.iconXs,
                  color: canGoPrev ? colors.textPrimary : colors.textDisabled,
                ),
              ),
            ),
          ),

          // VERTICAL DIVIDER
          separator(),

          // QUICK-JUMP DROPDOWN MENU ("Note 3 of 8 ▾")
          PopupMenuButton<String>(
            key: const Key('btn-jump-note-dropdown'),
            tooltip: 'Jump to note',
            offset: const Offset(0, 32),
            onSelected: onSelectNote,
            itemBuilder: (context) {
              return notes.asMap().entries.map((entry) {
                final idx = entry.key;
                final note = entry.value;
                final isCurrent = note.id == currentNote.id;
                final isEditing =
                    activeDraftNoteId != null &&
                    activeDraftNoteId!.isNotEmpty &&
                    note.id == activeDraftNoteId;
                final dateStr = DateFormat(
                  'MMM d, HH:mm',
                ).format(note.createdAt);
                final noteTitle = _titleOf(note);

                return PopupMenuItem<String>(
                  value: note.id,
                  height: 40,
                  child: Row(
                    children: [
                      Icon(
                        note.type.icon,
                        size: AppDimensions.iconXs,
                        color: note.type.color,
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${idx + 1}. $noteTitle',
                              style: AppTypography.label.copyWith(
                                fontWeight: isCurrent || isEditing
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isCurrent || isEditing
                                    ? colors.accent
                                    : colors.textPrimary,
                              ),
                            ),
                            Text(dateStr, style: context.text.caption),
                          ],
                        ),
                      ),
                      if (isEditing) ...[
                        const SizedBox(width: AppSpacing.xsPlus),
                        AppBadge(
                          label: 'EDITING',
                          color: colors.accent,
                          icon: LucideIcons.penLine,
                          outlined: true,
                        ),
                      ],
                      if (isCurrent) ...[
                        const SizedBox(width: AppSpacing.xsPlus),
                        Icon(
                          LucideIcons.check,
                          size: AppDimensions.iconXs,
                          color: colors.accent,
                        ),
                      ],
                    ],
                  ),
                );
              }).toList();
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: target),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${currentIndex + 1} of ${notes.length}',
                    style: AppTypography.caption.copyWith(
                      fontWeight: FontWeight.w600,
                      color: colors.textBody,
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

          // VERTICAL DIVIDER
          separator(),

          // NEXT NOTE BUTTON (>)
          Tooltip(
            message: canGoNext
                ? 'Next note: ${_titleOf(nextNote!)}'
                : 'No next note',
            child: InkWell(
              key: const Key('btn-next-note'),
              onTap: canGoNext ? () => onSelectNote(nextNote!.id) : null,
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(AppRadius.badge),
              ),
              child: SizedBox(
                width: target,
                height: target,
                child: Icon(
                  LucideIcons.chevronRight,
                  size: AppDimensions.iconXs,
                  color: canGoNext ? colors.textPrimary : colors.textDisabled,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
