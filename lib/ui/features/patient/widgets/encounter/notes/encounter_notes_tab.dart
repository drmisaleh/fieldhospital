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
import '../../../../common/widgets/app_toast.dart';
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
import '../../../../../../app/theme/app_theme.dart';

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

  Widget _buildStatusChip(
    ClinicalEntry entry,
    bool isDark, {
    bool isEditing = false,
  }) {
    if (isEditing) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF0D9488).withValues(alpha: 0.15),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF0D9488)),
        ),
        child: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.penLine,
              size: 11,
              color: Color(0xFF0D9488),
            ),
            SizedBox(width: 4),
            Text(
              'EDITING',
              style: TextStyle(
                color: Color(0xFF0D9488),
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      );
    }

    Color bg;
    Color fg;
    String label;

    switch (entry.status) {
      case ClinicalNoteStatus.draft:
        bg = const Color(0xFFF59E0B).withValues(alpha: 0.15);
        fg = const Color(0xFFD97706);
        label = 'DRAFT';
        break;
      case ClinicalNoteStatus.signed:
        bg = const Color(0xFF10B981).withValues(alpha: 0.15);
        fg = const Color(0xFF059669);
        label = 'SIGNED';
        break;
      case ClinicalNoteStatus.enteredInError:
        bg = const Color(0xFFEF4444).withValues(alpha: 0.15);
        fg = const Color(0xFFDC2626);
        label = 'RETRACTED';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: fg.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: fg,
          fontSize: 10,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildChronologyBadge(EncounterChronology chronology, bool isDark) {
    Color bg;
    Color fg;
    String label;

    switch (chronology) {
      case EncounterChronology.current:
        bg = const Color(0xFF0D9488);
        fg = Colors.white;
        label = 'CURRENT';
        break;
      case EncounterChronology.future:
        bg = const Color(0xFF6366F1);
        fg = Colors.white;
        label = 'FUTURE';
        break;
      case EncounterChronology.previous:
        bg = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
        fg = isDark ? Colors.grey[300]! : const Color(0xFF475569);
        label = 'PREVIOUS';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
          color: fg,
        ),
      ),
    );
  }

  Widget _buildFilterChip(
    String key,
    String label,
    String activeKey,
    bool isDark, {
    Color? activeColor,
  }) {
    final isSelected = activeKey == key;
    final color = activeColor ?? const Color(0xFF0D9488);

    return InkWell(
      onTap: () => _setFilter(key),
      borderRadius: BorderRadius.circular(20),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? color
              : (isDark ? const Color(0xFF1E293B) : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? color
                : (isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected
                ? Colors.white
                : (isDark ? Colors.grey[300] : const Color(0xFF334155)),
          ),
        ),
      ),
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

      return Container(
        width: double.infinity,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
        child: Column(
          children: [
            // UNIFIED CLINICAL TOOLBAR (Filters, Search & Actions in a Single Compact Bar)
            if (!_isViewingDraft &&
                MediaQuery.viewInsetsOf(context).bottom == 0)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                child: LayoutBuilder(
                  builder: (context, toolbarConstraints) {
                    final isNarrowToolbar = toolbarConstraints.maxWidth < 750;
                    final searchWidget = SizedBox(
                      width: isNarrowToolbar ? 140 : 180,
                      child: TextField(
                        controller: _searchController,
                        onChanged: _setSearch,
                        style: const TextStyle(fontSize: 12),
                        decoration: InputDecoration(
                          // 32px at 100%; taller, not clipped, as the text grows.
                          isDense: true,
                          constraints: const BoxConstraints(minHeight: 32),
                          prefixIconConstraints: _fieldIconBox(context, 32),
                          suffixIconConstraints: _fieldIconBox(context, 32),
                          hintText: 'Search notes...',
                          prefixIcon: const Icon(LucideIcons.search, size: 14),
                          suffixIcon: query.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(LucideIcons.x, size: 12),
                                  padding: EdgeInsets.zero,
                                  onPressed: () {
                                    _searchController.clear();
                                    _setSearch('');
                                  },
                                )
                              : null,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 0,
                          ),
                          filled: true,
                          fillColor: isDark
                              ? const Color(0xFF1E293B)
                              : const Color(0xFFF1F5F9),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155)
                                  : const Color(0xFFCBD5E1),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: const BorderSide(
                              color: Color(0xFF0D9488),
                            ),
                          ),
                        ),
                      ),
                    );

                    final filterChipsWidget = SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterChip(
                            'all',
                            'All (${notes.length})',
                            activeFilter,
                            isDark,
                          ),
                          const SizedBox(width: 6),
                          _buildFilterChip(
                            'progress',
                            'Medical ($progressCount)',
                            activeFilter,
                            isDark,
                            activeColor: AppTheme.actionBright,
                          ),
                          const SizedBox(width: 6),
                          _buildFilterChip(
                            'nurse',
                            'Nursing ($nurseCount)',
                            activeFilter,
                            isDark,
                            activeColor: const Color(0xFFEC4899),
                          ),
                          const SizedBox(width: 6),
                          _buildFilterChip(
                            'consult',
                            'Consults ($consultCount)',
                            activeFilter,
                            isDark,
                            activeColor: const Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 6),
                          _buildFilterChip(
                            'assessment',
                            'Assessments ($assessCount)',
                            activeFilter,
                            isDark,
                            activeColor: const Color(0xFF6366F1),
                          ),
                          if (draftsCount > 0) ...[
                            const SizedBox(width: 6),
                            _buildFilterChip(
                              'drafts',
                              'Drafts ($draftsCount)',
                              activeFilter,
                              isDark,
                              activeColor: const Color(0xFFD97706),
                            ),
                          ],
                        ],
                      ),
                    );

                    final actionsWidget = Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        // Compose Smart Note
                        FilledButton.icon(
                          key: const Key('btn-compose-note-workspace'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          icon: const Icon(LucideIcons.penLine, size: 13),
                          label: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Compose Note',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(width: 4),
                              Icon(LucideIcons.sparkles, size: 11),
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
                        const SizedBox(width: 6),

                        // Generate Document
                        IconButton(
                          tooltip: 'Export Document',
                          icon: const Icon(LucideIcons.fileDown, size: 15),
                          color: const Color(0xFF6366F1),
                          style: IconButton.styleFrom(
                            padding: const EdgeInsets.all(6),
                            visualDensity: VisualDensity.compact,
                            side: BorderSide(
                              color: const Color(
                                0xFF6366F1,
                              ).withValues(alpha: 0.4),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(6),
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
                          Row(
                            children: [
                              Expanded(child: searchWidget),
                              const SizedBox(width: 8),
                              actionsWidget,
                            ],
                          ),
                          const SizedBox(height: 6),
                          filterChipsWidget,
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(child: filterChipsWidget),
                        const SizedBox(width: 10),
                        searchWidget,
                        const SizedBox(width: 10),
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
                    return _buildEmptyState(context, isDark);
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
                            isDark: isDark,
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
                              color: isDark
                                  ? const Color(0xFF1E293B)
                                  : const Color(0xFFF1F5F9),
                              alignment: Alignment.center,
                              child: Container(
                                width: 1,
                                color: isDark
                                    ? const Color(0xFF334155)
                                    : const Color(0xFFE2E8F0),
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
                                          : _buildNoSelectionPlaceholder(
                                              isDark,
                                            )),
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
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
                            child: Row(
                              children: [
                                TextButton.icon(
                                  icon: const Icon(
                                    LucideIcons.arrowLeft,
                                    size: 16,
                                  ),
                                  label: const Text('Back to Notes'),
                                  // The draft stays open; the chip in the tab
                                  // strip brings it back.
                                  onPressed: workspace.hide,
                                ),
                                const Spacer(),
                                Text(
                                  'Draft:',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isDark
                                        ? const Color(0xFFCBD5E1)
                                        : const Color(0xFF334155),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                DraftNoteTypePicker(
                                  note: workspace.note!,
                                  workspace: workspace,
                                  isDark: isDark,
                                  canEdit: canEdit,
                                  author: ClinicalAuthor.of(authCtrl.user.value),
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
                              horizontal: 16,
                              vertical: 8,
                            ),
                            color: isDark
                                ? const Color(0xFF1E293B)
                                : const Color(0xFFF1F5F9),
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
                                            size: 16,
                                          ),
                                          label: const Text('Back to Notes'),
                                          onPressed: () {
                                            _selectEntry(null);
                                          },
                                        ),
                                        const SizedBox(width: 8),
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
                                          const SizedBox(width: 8),
                                          OutlinedButton.icon(
                                            icon: const Icon(
                                              LucideIcons.filePenLine,
                                              size: 13,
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
                                horizontal: 16,
                                vertical: 8,
                              ),
                              color: isDark
                                  ? const Color(
                                      0xFF134E4A,
                                    ).withValues(alpha: 0.3)
                                  : const Color(0xFFF0FDFA),
                              child: Row(
                                children: [
                                  const Icon(
                                    LucideIcons.filePenLine,
                                    size: 14,
                                    color: Color(0xFF0D9488),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Draft in progress: ${draftNoteTitle(workspace.note!)}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Color(0xFF0D9488),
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
                              isDark: isDark,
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
      );
    });
  }

  Widget _buildWorkspaceTabBar({
    required BuildContext context,
    required ClinicalEntry? selectedEntry,
    required List<ClinicalEntry> orderedNotes,
    required bool isDark,
  }) {
    final readerTitle = selectedEntry != null
        ? _getNoteTitle(selectedEntry)
        : 'Note Reader';

    return Container(
      height: 40,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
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
              isDark: isDark,
            ),
            if (!_isViewingDraft && selectedEntry != null) ...[
              const SizedBox(width: 6),
              _buildNoteNavigationControl(
                context: context,
                notes: orderedNotes,
                currentNote: selectedEntry,
                isDark: isDark,
              ),
            ],
            const SizedBox(width: 8),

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
    required bool isDark,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isActive
                ? (isDark ? const Color(0xFF1E293B) : Colors.white)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isActive
                  ? (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1))
                  : Colors.transparent,
            ),
            boxShadow: isActive
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: isDark ? 0.2 : 0.05,
                      ),
                      blurRadius: 3,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 13,
                color: isActive
                    ? const Color(0xFF0D9488)
                    : (isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B)),
              ),
              const SizedBox(width: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isActive ? FontWeight.w600 : FontWeight.w500,
                    color: isActive
                        ? (isDark ? Colors.white : const Color(0xFF0F172A))
                        : (isDark
                              ? const Color(0xFF94A3B8)
                              : const Color(0xFF64748B)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.fromLTRB(10, 4, 6, 4),
          decoration: BoxDecoration(
            color: isActive
                ? (isDark
                      ? const Color(0xFF134E4A).withValues(alpha: 0.4)
                      : const Color(0xFFF0FDFA))
                : (isDark
                      ? const Color(0xFF1E293B).withValues(alpha: 0.5)
                      : const Color(0xFFE2E8F0).withValues(alpha: 0.6)),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isActive
                  ? const Color(0xFF0D9488)
                  : (isDark
                        ? const Color(0xFF334155)
                        : const Color(0xFFCBD5E1)),
              width: isActive ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                LucideIcons.filePenLine,
                size: 13,
                color: Color(0xFF0D9488),
              ),
              const SizedBox(width: 5),
              Text(
                'Draft:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                  color: isActive
                      ? const Color(0xFF0D9488)
                      : (isDark
                            ? const Color(0xFFCBD5E1)
                            : const Color(0xFF334155)),
                ),
              ),
              const SizedBox(width: 4),
              DraftNoteTypePicker(
                note: note,
                workspace: workspace,
                isDark: isDark,
                canEdit: canEdit,
                author: ClinicalAuthor.of(authCtrl.user.value),
              ),
              const SizedBox(width: 6),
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
                        padding: EdgeInsets.only(right: 4),
                        child: SizedBox(
                          width: 8,
                          height: 8,
                          child: CircularProgressIndicator(strokeWidth: 1.5),
                        ),
                      )
                    else if (isSaved)
                      const Padding(
                        padding: EdgeInsets.only(right: 2),
                        child: Icon(
                          LucideIcons.check,
                          size: 10,
                          color: Color(0xFF10B981),
                        ),
                      )
                    else if (isError)
                      const Padding(
                        padding: EdgeInsets.only(right: 2),
                        child: Icon(
                          LucideIcons.circleAlert,
                          size: 10,
                          color: Color(0xFFEF4444),
                        ),
                      )
                    else
                      Padding(
                        padding: const EdgeInsets.only(right: 2),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: Color(0xFFF59E0B),
                          ),
                        ),
                      ),
                  ],
                );
              }),
              const SizedBox(width: 4),
              // Dock to the right: a column beside the chart.
              if (onPinSide != null) ...[
                Tooltip(
                  message: 'Dock to the right — beside the chart',
                  child: InkWell(
                    key: const Key('btn-pin-side-draft'),
                    onTap: onPinSide,
                    borderRadius: BorderRadius.circular(10),
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Icon(
                        LucideIcons.panelRight,
                        size: 12,
                        color: isDark
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF64748B),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
              ],
              // Undock: float the composer over the whole chart.
              Tooltip(
                message: 'Undock — write while reading the chart',
                child: InkWell(
                  key: const Key('btn-undock-draft'),
                  onTap: onUndock,
                  borderRadius: BorderRadius.circular(10),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(
                      LucideIcons.pictureInPicture2,
                      size: 12,
                      color: isDark
                          ? const Color(0xFF94A3B8)
                          : const Color(0xFF64748B),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 2),
              // Close button
              InkWell(
                onTap: onClose,
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    LucideIcons.x,
                    size: 12,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context, bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: const Color(0xFF0D9488).withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                LucideIcons.fileText,
                size: 48,
                color: Color(0xFF0D9488),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'No Clinical Notes Recorded',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Document clinical progress, nursing observations, or consultation reports for this encounter.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF0D9488),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 12,
                ),
              ),
              icon: const Icon(LucideIcons.penLine, size: 16),
              label: const Text('Compose First Note'),
              onPressed: () {
                if (!canEdit) {
                  showEncounterPermissionDenied();
                  return;
                }
                _openNewSmartNote(context, ClinicalEntryType.clinicalProgress);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoSelectionPlaceholder(bool isDark) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LucideIcons.fileSearch, size: 40, color: Colors.grey[400]),
            const SizedBox(height: 12),
            Text(
              'Select a Note to Read',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: isDark ? Colors.white : const Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Pick an entry from the list on the left to inspect its full narrative and version trail.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
              ),
            ),
          ],
        ),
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

  Widget _buildNoteCard({
    required BuildContext context,
    required ClinicalEntry entry,
    required bool isSelected,
    required bool isDark,
  }) {
    final title = _getNoteTitle(entry);
    final snippet = _getNoteSnippet(entry);
    final timeStr = DateFormat('MMM dd, yyyy • HH:mm').format(entry.createdAt);
    final isCurrentlyEditing = workspace.hasDraft &&
        workspace.note != null &&
        workspace.note!.id.isNotEmpty &&
        workspace.note!.id == entry.id;

    return Material(
      color: Colors.transparent,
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
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isCurrentlyEditing
                ? (isSelected
                    ? (isDark
                        ? const Color(0xFF0D9488).withValues(alpha: 0.2)
                        : const Color(0xFFCCFBF1))
                    : (isDark
                        ? const Color(0xFF0D9488).withValues(alpha: 0.12)
                        : const Color(0xFFF0FDFA)))
                : (isSelected
                    ? (isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFEFF6FF))
                    : (isDark ? const Color(0xFF131C2E) : Colors.white)),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isCurrentlyEditing
                  ? const Color(0xFF0D9488)
                  : (isSelected
                      ? AppTheme.actionBright
                      : (isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFE2E8F0))),
              width: (isCurrentlyEditing || isSelected) ? 1.5 : 1,
            ),
            boxShadow: isCurrentlyEditing
                ? [
                    BoxShadow(
                      color: const Color(0xFF0D9488).withValues(alpha: 0.2),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : (isSelected
                    ? [
                        BoxShadow(
                          color: AppTheme.actionBright.withValues(alpha: 0.1),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: entry.type.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      entry.type.icon,
                      size: 14,
                      color: entry.type.color,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: isCurrentlyEditing
                            ? const Color(0xFF0D9488)
                            : (isDark ? Colors.white : const Color(0xFF0F172A)),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _buildStatusChip(entry, isDark, isEditing: isCurrentlyEditing),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                '${entry.authorName} (${entry.authorRole}) • $timeStr',
                style: TextStyle(
                  fontSize: 10,
                  color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (snippet.isNotEmpty) ...[
                const SizedBox(height: 5),
                Text(
                  snippet,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.grey[300] : const Color(0xFF475569),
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
    required bool isDark,
    required String searchQuery,
  }) {
    final totalNotesCount = groups.fold<int>(
      0,
      (sum, g) => sum + g.notes.length,
    );
    if (totalNotesCount == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(LucideIcons.filterX, size: 32, color: Colors.grey[400]),
              const SizedBox(height: 10),
              Text(
                'No notes matching filter',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.grey[300] : const Color(0xFF475569),
                ),
              ),
            ],
          ),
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
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${groups.length} Encounters • $totalNotesCount Notes',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                  ),
                ),
                InkWell(
                  onTap: () {
                    if (allExpanded) {
                      _collapseAllEncounters();
                    } else {
                      _expandAllEncounters(groups.map((g) => g.encounter.id));
                    }
                  },
                  borderRadius: BorderRadius.circular(6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          allExpanded
                              ? LucideIcons.chevronsUp
                              : LucideIcons.chevronsDown,
                          size: 13,
                          color: const Color(0xFF0D9488),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          allExpanded ? 'Collapse All' : 'Expand All',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF0D9488),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        Expanded(
          child: ListView.builder(
            controller: _listScrollController,
            padding: const EdgeInsets.all(12),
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

              Color cardBg;
              Color cardBorderColor;
              if (group.isCurrent) {
                cardBg = isDark
                    ? const Color(0xFF0F2328)
                    : const Color(0xFFF0FDFA);
                cardBorderColor = const Color(
                  0xFF0D9488,
                ).withValues(alpha: 0.6);
              } else if (group.isFuture) {
                cardBg = isDark
                    ? const Color(0xFF1E1B4B).withValues(alpha: 0.35)
                    : const Color(0xFFEEF2FF);
                cardBorderColor = const Color(
                  0xFF6366F1,
                ).withValues(alpha: 0.45);
              } else {
                cardBg = isDark ? const Color(0xFF131C2E) : Colors.white;
                cardBorderColor = isDark
                    ? const Color(0xFF1E293B)
                    : const Color(0xFFE2E8F0);
              }

              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(12),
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
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () =>
                            _toggleEncounterExpansion(group.encounter.id),
                        borderRadius: BorderRadius.vertical(
                          top: const Radius.circular(11),
                          bottom: Radius.circular(isExpanded ? 0 : 11),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              AnimatedRotation(
                                turns: isExpanded ? 0 : -0.25,
                                duration: const Duration(milliseconds: 200),
                                child: Icon(
                                  LucideIcons.chevronDown,
                                  size: 16,
                                  color: group.isCurrent
                                      ? const Color(0xFF0D9488)
                                      : (group.isFuture
                                            ? const Color(0xFF6366F1)
                                            : (isDark
                                                  ? Colors.grey[400]
                                                  : const Color(0xFF64748B))),
                                ),
                              ),
                              const SizedBox(width: 8),
                              // ENCOUNTER CHRONOLOGY BADGE (CURRENT, FUTURE, PREVIOUS)
                              _buildChronologyBadge(group.chronology, isDark),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      encTitle,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    Text(
                                      encDate,
                                      style: TextStyle(
                                        fontSize: 10,
                                        color: isDark
                                            ? Colors.grey[400]
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: group.isCurrent
                                      ? const Color(
                                          0xFF0D9488,
                                        ).withValues(alpha: 0.15)
                                      : (group.isFuture
                                            ? const Color(
                                                0xFF6366F1,
                                              ).withValues(alpha: 0.15)
                                            : (isDark
                                                  ? const Color(0xFF1E293B)
                                                  : const Color(0xFFF1F5F9))),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: group.isCurrent
                                        ? const Color(
                                            0xFF0D9488,
                                          ).withValues(alpha: 0.3)
                                        : (group.isFuture
                                              ? const Color(
                                                  0xFF6366F1,
                                                ).withValues(alpha: 0.3)
                                              : (isDark
                                                    ? const Color(0xFF334155)
                                                    : const Color(0xFFCBD5E1))),
                                  ),
                                ),
                                child: Text(
                                  '${group.notes.length}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: group.isCurrent
                                        ? const Color(0xFF0D9488)
                                        : (group.isFuture
                                              ? const Color(0xFF6366F1)
                                              : (isDark
                                                    ? Colors.grey[300]
                                                    : const Color(0xFF475569))),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    // EXPANDED NOTES LIST
                    if (isExpanded) ...[
                      Divider(
                        height: 1,
                        color: isDark
                            ? const Color(0xFF1E293B)
                            : const Color(0xFFE2E8F0),
                      ),
                      if (group.notes.isEmpty &&
                          !(group.isCurrent && workspace.hasDraft))
                        Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            'No notes recorded in this encounter',
                            style: TextStyle(
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                              color: isDark
                                  ? Colors.grey[500]
                                  : Colors.grey[400],
                            ),
                            textAlign: TextAlign.center,
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.all(8),
                          child: Column(
                            children: [
                              if (group.isCurrent &&
                                  workspace.hasDraft &&
                                  workspace.note != null &&
                                  (workspace.note!.id.isEmpty ||
                                      !group.notes.any((n) => n.id == workspace.note!.id))) ...[
                                _buildActiveUnsavedDraftCard(
                                  context: context,
                                  note: workspace.note!,
                                  isDark: isDark,
                                ),
                                const SizedBox(height: 6),
                              ],
                              for (final entry in group.notes) ...[
                                _buildNoteCard(
                                  context: context,
                                  entry: entry,
                                  isSelected: entry.id == selectedId,
                                  isDark: isDark,
                                ),
                                const SizedBox(height: 6),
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
    required bool isDark,
  }) {
    final title = draftNoteTitle(note);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          if (workspace.dock.value == DraftDock.hidden) {
            workspace.dockBack();
          }
          workspace.focusComposer();
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isDark
                ? const Color(0xFF0D9488).withValues(alpha: 0.12)
                : const Color(0xFFF0FDFA),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: const Color(0xFF0D9488),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF0D9488).withValues(alpha: 0.18),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: note.type.color.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Icon(
                      note.type.icon,
                      size: 14,
                      color: note.type.color,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0D9488),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _buildStatusChip(note, isDark, isEditing: true),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                'Draft in progress • Unsaved',
                style: TextStyle(
                  fontSize: 10,
                  fontStyle: FontStyle.italic,
                  color: isDark
                      ? const Color(0xFF2DD4BF)
                      : const Color(0xFF0D9488),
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
    final isCurrentEncounter = entry.encounterId == encounter.id;
    final title = _getNoteTitle(entry);
    final isDraft = entry.status == ClinicalNoteStatus.draft;
    final isSigned = entry.status == ClinicalNoteStatus.signed;
    final timeStr = DateFormat(
      'EEEE, MMMM d, yyyy • HH:mm',
    ).format(entry.createdAt);

    return SingleChildScrollView(
      controller: _detailScrollController,
      padding: const EdgeInsets.all(24),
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
                    ? const Color(0xFF6366F1)
                    : const Color(0xFFD97706);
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
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    color: bannerColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: bannerColor.withValues(alpha: 0.35),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(bannerIcon, size: 18, color: bannerColor),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              bannerTitle,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: isDark
                                    ? (isFutureNote
                                          ? const Color(0xFFA5B4FC)
                                          : const Color(0xFFFCD34D))
                                    : (isFutureNote
                                          ? const Color(0xFF4338CA)
                                          : const Color(0xFF92400E)),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              bannerDesc,
                              style: TextStyle(
                                fontSize: 11,
                                color: isDark
                                    ? (isFutureNote
                                          ? const Color(0xFFC7D2FE)
                                          : const Color(0xFFFDE68A))
                                    : (isFutureNote
                                          ? const Color(0xFF4F46E5)
                                          : const Color(0xFFB45309)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: bannerColor,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          textStyle: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: const Icon(LucideIcons.copy, size: 14),
                        label: const Text('Copy to Draft'),
                        onPressed: () =>
                            _copyNoteToCurrentDraft(context, entry),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],

          // READER HEADER CARD
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: entry.type.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        entry.type.icon,
                        size: 24,
                        color: entry.type.color,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  title,
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: isDark
                                        ? Colors.white
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                              _buildStatusChip(
                                entry,
                                isDark,
                                isEditing: workspace.hasDraft &&
                                    workspace.note != null &&
                                    workspace.note!.id.isNotEmpty &&
                                    workspace.note!.id == entry.id,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            timeStr,
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? Colors.grey[400]
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 12),

                // METADATA & SIGNATURE DETAILS
                Wrap(
                  spacing: 20,
                  runSpacing: 8,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.user,
                          size: 14,
                          color: isDark ? Colors.grey[400] : Colors.grey[600],
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Author: ${entry.authorName} (${entry.authorRole})',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (entry.signedBy != null) ...[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            LucideIcons.shieldCheck,
                            size: 14,
                            color: Color(0xFF10B981),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            entry.signedAt == null
                                ? 'Signed by ${entry.signedBy} (time not recorded)'
                                : 'Signed by ${entry.signedBy} · ${DateFormat('MMM dd, HH:mm').format(entry.signedAt!)}',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF10B981),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (entry.version > 1) ...[
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            LucideIcons.history,
                            size: 14,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'Revision: v${entry.version}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),

                const SizedBox(height: 14),

                // LIFECYCLE ACTION BUTTONS
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (isCurrentEncounter) ...[
                      // Only the author signs their own draft; another
                      // clinician's is theirs to finish.
                      if (isDraft &&
                          canEdit &&
                          entry.authorId == authCtrl.user.value?.uid) ...[
                        Builder(
                          builder: (context) {
                            final isCurrentlyEditing = workspace.hasDraft &&
                                workspace.note != null &&
                                workspace.note!.id.isNotEmpty &&
                                workspace.note!.id == entry.id;
                            return FilledButton.icon(
                              key: const Key('btn-sign-review-draft'),
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFF0D9488),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              icon: Icon(
                                isCurrentlyEditing
                                    ? LucideIcons.penLine
                                    : LucideIcons.checkSquare,
                                size: 14,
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
                          icon: const Icon(LucideIcons.plusCircle, size: 14),
                          label: const Text('Add Addendum'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0D9488),
                            side: const BorderSide(color: Color(0xFF0D9488)),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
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
                        icon: const Icon(LucideIcons.copy, size: 14),
                        label: const Text('Copy into Current Encounter Draft'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                        onPressed: () =>
                            _copyNoteToCurrentDraft(context, entry),
                      ),
                    ],
                    if (entry.version > 1) ...[
                      TextButton.icon(
                        icon: const Icon(LucideIcons.history, size: 14),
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

          const SizedBox(height: 18),

          // FULL RENDERED BODY
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            child: buildClinicalEntryCardBodyContent(
              context,
              patient,
              entry,
              isDark,
            ),
          ),

          // ADDENDA SECTION
          if (addenda.isNotEmpty) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                const Icon(
                  LucideIcons.filePlus,
                  size: 18,
                  color: Color(0xFF0D9488),
                ),
                const SizedBox(width: 8),
                Text(
                  'Addenda (${addenda.length})',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: isDark ? Colors.white : const Color(0xFF0F172A),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...addenda.map((addendum) {
              return Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDark
                      ? const Color(0xFF1E293B).withValues(alpha: 0.7)
                      : const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF0D9488).withValues(alpha: 0.3),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          addendum.status == ClinicalNoteStatus.signed
                              ? 'Addendum by ${addendum.authorName} (${addendum.authorRole})'
                              : 'Draft addendum by ${addendum.authorName} (${addendum.authorRole}) - not signed',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0D9488),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          DateFormat(
                            'MMM dd, yyyy • HH:mm',
                          ).format(addendum.createdAt),
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.grey[400] : Colors.grey[600],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    buildClinicalEntryCardBodyContent(
                      context,
                      patient,
                      addendum,
                      isDark,
                    ),
                  ],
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

    final canGoPrev = currentIndex > 0;
    final canGoNext = currentIndex < notes.length - 1;

    final prevNote = canGoPrev ? notes[currentIndex - 1] : null;
    final nextNote = canGoNext ? notes[currentIndex + 1] : null;

    final borderColor = isDark
        ? const Color(0xFF334155)
        : const Color(0xFFCBD5E1);
    final bgColor = isDark ? const Color(0xFF0F172A) : Colors.white;

    return Container(
      key: const Key('note-navigation-control'),
      height: 28,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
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
                left: Radius.circular(5),
              ),
              child: SizedBox(
                width: 26,
                height: 26,
                child: Icon(
                  LucideIcons.chevronLeft,
                  size: 14,
                  color: canGoPrev
                      ? (isDark ? Colors.white : const Color(0xFF0F172A))
                      : (isDark
                            ? const Color(0xFF475569)
                            : const Color(0xFF94A3B8)),
                ),
              ),
            ),
          ),

          // VERTICAL DIVIDER
          Container(
            width: 1,
            height: 16,
            color: borderColor,
          ),

          // QUICK-JUMP DROPDOWN MENU ("Note 3 of 8 ▾")
          PopupMenuButton<String>(
            key: const Key('btn-jump-note-dropdown'),
            tooltip: 'Jump to note',
            offset: const Offset(0, 32),
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(color: borderColor),
            ),
            onSelected: onSelectNote,
            itemBuilder: (context) {
              return notes.asMap().entries.map((entry) {
                final idx = entry.key;
                final note = entry.value;
                final isCurrent = note.id == currentNote.id;
                final isEditing = activeDraftNoteId != null &&
                    activeDraftNoteId!.isNotEmpty &&
                    note.id == activeDraftNoteId;
                final dateStr =
                    DateFormat('MMM d, HH:mm').format(note.createdAt);
                final noteTitle = _titleOf(note);

                return PopupMenuItem<String>(
                  value: note.id,
                  height: 40,
                  child: Row(
                    children: [
                      Icon(
                        note.type.icon,
                        size: 14,
                        color: note.type.color,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '${idx + 1}. $noteTitle',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: isCurrent || isEditing
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isEditing
                                    ? const Color(0xFF0D9488)
                                    : (isCurrent
                                        ? AppTheme.actionBright
                                        : (isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A))),
                              ),
                            ),
                            Text(
                              dateStr,
                              style: TextStyle(
                                fontSize: 10,
                                color: isDark
                                    ? const Color(0xFF94A3B8)
                                    : const Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isEditing) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0D9488).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(
                              color: const Color(0xFF0D9488).withValues(alpha: 0.4),
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.penLine,
                                size: 10,
                                color: Color(0xFF0D9488),
                              ),
                              SizedBox(width: 3),
                              Text(
                                'EDITING',
                                style: TextStyle(
                                  fontSize: 9,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0D9488),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      if (isCurrent) ...[
                        const SizedBox(width: 6),
                        const Icon(
                          LucideIcons.check,
                          size: 14,
                          color: Color(0xFF0D9488),
                        ),
                      ],
                    ],
                  ),
                );
              }).toList();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${currentIndex + 1} of ${notes.length}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color:
                          isDark ? Colors.grey[300] : const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(width: 3),
                  Icon(
                    LucideIcons.chevronDown,
                    size: 11,
                    color: isDark
                        ? const Color(0xFF94A3B8)
                        : const Color(0xFF64748B),
                  ),
                ],
              ),
            ),
          ),

          // VERTICAL DIVIDER
          Container(
            width: 1,
            height: 16,
            color: borderColor,
          ),

          // NEXT NOTE BUTTON (>)
          Tooltip(
            message: canGoNext
                ? 'Next note: ${_titleOf(nextNote!)}'
                : 'No next note',
            child: InkWell(
              key: const Key('btn-next-note'),
              onTap: canGoNext ? () => onSelectNote(nextNote!.id) : null,
              borderRadius: const BorderRadius.horizontal(
                right: Radius.circular(5),
              ),
              child: SizedBox(
                width: 26,
                height: 26,
                child: Icon(
                  LucideIcons.chevronRight,
                  size: 14,
                  color: canGoNext
                      ? (isDark ? Colors.white : const Color(0xFF0F172A))
                      : (isDark
                            ? const Color(0xFF475569)
                            : const Color(0xFF94A3B8)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The box a compact field's prefix or suffix icon sits in: the usual
/// density-adjusted width, and exactly [height] tall, so the icon does not
/// force a 40/48px row. The field then keeps its designed height at 100% text
/// and only grows when the text does.
BoxConstraints _fieldIconBox(BuildContext context, double height) =>
    BoxConstraints(
      minWidth: kMinInteractiveDimension +
          Theme.of(context).visualDensity.baseSizeAdjustment.dx,
      minHeight: height,
      maxHeight: height,
    );
