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
import '../../clinical_entry_form_dialog.dart';
import '../../clinical_entry_history_dialog.dart';
import '../../clinical_note_composer.dart' show composerAuthorsType;
import '../../clinical_note_composer_sheet.dart';
import '../../smart_tools/clinical_copy_forward_dialog.dart';
import '../../../controllers/patient_controller.dart';
import '../encounter_detail_shared.dart';
import '../timeline/encounter_clinical_entry_card.dart';

/// Chronological relationship between an encounter and the currently viewed encounter.
enum EncounterChronology { current, future, previous }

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

  const EncounterNotesTab({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
    required this.authCtrl,
  });

  @override
  State<EncounterNotesTab> createState() => _EncounterNotesTabState();
}

class _EncounterNotesTabState extends State<EncounterNotesTab> {
  final RxString _selectedCategoryFilter = 'all'.obs;
  final RxString _searchQuery = ''.obs;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _listScrollController = ScrollController();
  final ScrollController _detailScrollController = ScrollController();

  /// Encounter IDs that are expanded in the master list.
  /// Current encounter is expanded by default.
  final Set<String> _expandedEncounterIds = <String>{};

  @override
  void initState() {
    super.initState();
    _expandedEncounterIds.add(widget.encounter.id);
  }

  @override
  void didUpdateWidget(EncounterNotesTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.encounter.id != widget.encounter.id) {
      _expandedEncounterIds.add(widget.encounter.id);
    }
  }

  void _toggleEncounterExpansion(String encounterId) {
    setState(() {
      if (_expandedEncounterIds.contains(encounterId)) {
        _expandedEncounterIds.remove(encounterId);
      } else {
        _expandedEncounterIds.add(encounterId);
      }
    });
  }

  void _expandAllEncounters(Iterable<String> ids) {
    setState(() {
      _expandedEncounterIds.addAll(ids);
    });
  }

  void _collapseAllEncounters() {
    setState(() {
      _expandedEncounterIds.clear();
      _expandedEncounterIds.add(widget.encounter.id);
    });
  }

  /// Explicitly chosen note ID. When null, the first note in the filtered
  /// list is displayed by default on wide viewports.
  String? _selectedEntryId;

  Patient get patient => widget.patient;
  ClinicalService get encounter => widget.encounter;
  bool get canEdit => widget.canEdit;
  PatientController get patientCtrl => widget.patientCtrl;
  AuthController get authCtrl => widget.authCtrl;

  @override
  void dispose() {
    _searchController.dispose();
    _listScrollController.dispose();
    _detailScrollController.dispose();
    super.dispose();
  }

  Future<void> _copyNoteToCurrentDraft(
    BuildContext context,
    ClinicalEntry previousNote,
  ) async {
    if (!canEdit) {
      showEncounterPermissionDenied();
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
      ClinicalNoteComposerSheet.show(context: context, note: draft);
    }
  }

  /// Starts a new note of [type] in the editor that owns it: the composer
  /// for narrative types, the per-type form for the two that still carry a
  /// structured examination.
  void _startEntry(BuildContext context, ClinicalEntryType type) {
    if (composerAuthorsType(type)) {
      _openNewSmartNote(context, type);
    } else {
      ClinicalEntryFormDialog.show(
        context: context,
        encounter: encounter,
        patient: patient,
        entryType: type,
      );
    }
  }

  void _openNewSmartNote(BuildContext context, ClinicalEntryType type) {
    // Refused rather than attributed to an invented clinician: a note signed
    // by nobody reads as somebody's judgement and cannot be followed up.
    final author = ClinicalAuthor.of(authCtrl.user.value);
    if (author == null) {
      AppToast.error('Cannot start a note', ClinicalAuthor.refusalMessage);
      return;
    }

    final draft = _emptyDraft(type, author);
    if (draft == null) {
      AppToast.error(
        'Cannot start a note',
        '${type.displayName} is not written in the composer.',
      );
      return;
    }
    ClinicalNoteComposerSheet.show(context: context, note: draft);
  }

  /// An unsaved draft of [type] with every field blank.
  ///
  /// Blank rather than defaulted: a shift or a patient condition the
  /// clinician did not choose would otherwise be signed as if they had.
  /// Null for a type the composer does not author.
  ClinicalEntry? _emptyDraft(ClinicalEntryType type, ClinicalAuthor author) {
    ClinicalEntry base({
      ClinicalProgressNoteData? clinicalProgress,
      NurseProgressNoteData? nurseProgress,
      ConsultationData? consultation,
      GenericNoteData? genericNote,
    }) => ClinicalEntry(
      id: '',
      encounterId: encounter.id,
      patientId: patient.id,
      type: type,
      authorId: author.id,
      authorName: author.name,
      authorRole: author.role,
      status: ClinicalNoteStatus.draft,
      createdAt: DateTime.now(),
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
      case ClinicalEntryType.fullHxEx:
      case ClinicalEntryType.diagnosis:
      case ClinicalEntryType.planOrders:
        return null;
    }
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

  Widget _buildStatusChip(ClinicalEntry entry, bool isDark) {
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
      onTap: () => _selectedCategoryFilter.value = key,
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

      // Determine effective selected note: prefer first note in current encounter
      final effectiveSelectedId =
          _selectedEntryId ??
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
            // TOP HEADER & ACTION TOOLBAR
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 12,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(
                            0xFF0D9488,
                          ).withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          LucideIcons.fileText,
                          color: Color(0xFF0D9488),
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Clinical Documentation & Notes',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: isDark
                                  ? Colors.white
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            'Progress notes, consultations, nursing handover & assessments',
                            style: TextStyle(
                              fontSize: 12,
                              color: isDark
                                  ? Colors.grey[400]
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),

                  // PRIMARY ACTIONS
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      // Compose Smart Note
                      FilledButton.icon(
                        key: const Key('btn-compose-note-workspace'),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF0D9488),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                        icon: const Icon(LucideIcons.penLine, size: 15),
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
                            Icon(LucideIcons.sparkles, size: 13),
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

                      // Structured Form Entry Menu
                      PopupMenuButton<ClinicalEntryType>(
                        icon: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6366F1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.plus,
                                size: 15,
                                color: Colors.white,
                              ),
                              SizedBox(width: 6),
                              Text(
                                '+ Clinical Entry',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              SizedBox(width: 4),
                              Icon(
                                LucideIcons.chevronDown,
                                size: 14,
                                color: Colors.white,
                              ),
                            ],
                          ),
                        ),
                        onSelected: (entryType) {
                          if (!canEdit) {
                            showEncounterPermissionDenied();
                            return;
                          }
                          _startEntry(context, entryType);
                        },
                        itemBuilder: (context) => [
                          const PopupMenuItem(
                            value: ClinicalEntryType.clinicalProgress,
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.trendingUp,
                                  size: 16,
                                  color: Color(0xFF3B82F6),
                                ),
                                SizedBox(width: 8),
                                Text('Clinical Progress Note'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: ClinicalEntryType.nurseProgress,
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.heartPulse,
                                  size: 16,
                                  color: Color(0xFFEC4899),
                                ),
                                SizedBox(width: 8),
                                Text('Nurse Progress Note'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: ClinicalEntryType.consultation,
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.userCheck,
                                  size: 16,
                                  color: Color(0xFF0284C7),
                                ),
                                SizedBox(width: 8),
                                Text('Consultation'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: ClinicalEntryType.initialAssessment,
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.stethoscope,
                                  size: 16,
                                  color: Color(0xFF6366F1),
                                ),
                                SizedBox(width: 8),
                                Text('Initial Assessment'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: ClinicalEntryType.fullHxEx,
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.clipboardCheck,
                                  size: 16,
                                  color: Color(0xFF2563EB),
                                ),
                                SizedBox(width: 8),
                                Text('Full Hx & Ex'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: ClinicalEntryType.genericNote,
                            child: Row(
                              children: [
                                Icon(
                                  LucideIcons.fileText,
                                  size: 16,
                                  color: Color(0xFFF59E0B),
                                ),
                                SizedBox(width: 8),
                                Text('Generic Note'),
                              ],
                            ),
                          ),
                        ],
                      ),

                      // Generate Document
                      OutlinedButton.icon(
                        onPressed: () {
                          GenerateDocumentDialog.show(
                            context: context,
                            encounter: encounter,
                            patient: patient,
                            entries: notes,
                          );
                        },
                        icon: const Icon(LucideIcons.fileDown, size: 15),
                        label: const Text('Export Document'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF6366F1),
                          side: const BorderSide(color: Color(0xFF6366F1)),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            // FILTER & SEARCH STRIP
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _buildFilterChip(
                            'all',
                            'All Notes (${notes.length})',
                            activeFilter,
                            isDark,
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'progress',
                            'Medical ($progressCount)',
                            activeFilter,
                            isDark,
                            activeColor: const Color(0xFF3B82F6),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'nurse',
                            'Nursing ($nurseCount)',
                            activeFilter,
                            isDark,
                            activeColor: const Color(0xFFEC4899),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'consult',
                            'Consults ($consultCount)',
                            activeFilter,
                            isDark,
                            activeColor: const Color(0xFF0284C7),
                          ),
                          const SizedBox(width: 8),
                          _buildFilterChip(
                            'assessment',
                            'Assessments ($assessCount)',
                            activeFilter,
                            isDark,
                            activeColor: const Color(0xFF6366F1),
                          ),
                          if (draftsCount > 0) ...[
                            const SizedBox(width: 8),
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
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 220,
                    height: 36,
                    child: TextField(
                      controller: _searchController,
                      onChanged: (val) => _searchQuery.value = val.trim(),
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                        hintText: 'Search notes...',
                        prefixIcon: const Icon(LucideIcons.search, size: 15),
                        suffixIcon: query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(LucideIcons.x, size: 14),
                                onPressed: () {
                                  _searchController.clear();
                                  _searchQuery.value = '';
                                },
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 0,
                        ),
                        filled: true,
                        fillColor: isDark
                            ? const Color(0xFF1E293B)
                            : Colors.white,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(
                            color: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFE2E8F0),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            const Divider(height: 1),

            // MASTER-DETAIL CONTENT AREA
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 768;

                  if (notes.isEmpty) {
                    return _buildEmptyState(context, isDark);
                  }

                  if (isWide) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // LEFT PANE: NOTES LIST
                        SizedBox(
                          width: 360,
                          child: _buildNotesListPane(
                            context: context,
                            groups: encounterGroups,
                            selectedId: effectiveSelectedId,
                            isDark: isDark,
                            searchQuery: query,
                          ),
                        ),

                        // VERTICAL DIVIDER
                        VerticalDivider(
                          width: 1,
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),

                        // RIGHT PANE: NOTE READER
                        Expanded(
                          child: selectedEntry != null
                              ? _buildNoteReaderPane(
                                  context: context,
                                  entry: selectedEntry,
                                  addenda: addenda,
                                  isDark: isDark,
                                )
                              : _buildNoSelectionPlaceholder(isDark),
                        ),
                      ],
                    );
                  } else {
                    // MOBILE / NARROW: Stacked view
                    if (_selectedEntryId != null && selectedEntry != null) {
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
                                  onPressed: () {
                                    setState(() {
                                      _selectedEntryId = null;
                                    });
                                  },
                                ),
                              ],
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
                      return _buildNotesListPane(
                        context: context,
                        groups: encounterGroups,
                        selectedId: null,
                        isDark: isDark,
                        searchQuery: query,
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

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          setState(() {
            _selectedEntryId = entry.id;
          });
        },
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: isSelected
                ? (isDark ? const Color(0xFF1E293B) : const Color(0xFFEFF6FF))
                : (isDark ? const Color(0xFF131C2E) : Colors.white),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF3B82F6)
                  : (isDark
                        ? const Color(0xFF1E293B)
                        : const Color(0xFFE2E8F0)),
              width: isSelected ? 1.5 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: const Color(0xFF3B82F6).withValues(alpha: 0.1),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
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
                        color: isDark ? Colors.white : const Color(0xFF0F172A),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  _buildStatusChip(entry, isDark),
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
                      if (group.notes.isEmpty)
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
                              _buildStatusChip(entry, isDark),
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
                            'Signed: ${DateFormat('MMM dd, HH:mm').format(entry.signedAt ?? entry.createdAt)}',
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
                      if (isDraft && canEdit) ...[
                        FilledButton.icon(
                          key: const Key('btn-sign-review-draft'),
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF0D9488),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                          ),
                          icon: const Icon(LucideIcons.checkSquare, size: 14),
                          label: const Text('Review & Sign Note'),
                          onPressed: () {
                            ClinicalNoteComposerSheet.show(
                              context: context,
                              note: entry,
                            );
                          },
                        ),
                        // The composer beside this is the editor for the
                        // narrative types; the form is only for the two that
                        // still carry a structured examination.
                        if (!composerAuthorsType(entry.type))
                          OutlinedButton.icon(
                            icon: const Icon(LucideIcons.edit2, size: 14),
                            label: const Text('Edit Content'),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 8,
                              ),
                            ),
                            onPressed: () {
                              ClinicalEntryFormDialog.show(
                                context: context,
                                encounter: encounter,
                                patient: patient,
                                entryType: entry.type,
                                existingEntry: entry,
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
                  'Signed Addenda (${addenda.length})',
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
                          'Addendum by ${addendum.authorName} (${addendum.authorRole})',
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
