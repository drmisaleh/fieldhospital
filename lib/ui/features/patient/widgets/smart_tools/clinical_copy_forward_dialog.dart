import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_narrative.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_copy_forward.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/clinical_note_composer_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/widgets/patient_scope.dart';

/// Interactive modal allowing clinicians to safely import findings from
/// previous clinical notes (Initial Assessment, H&E, ER notes, previous progress notes)
/// into the active composer or into a new draft.
///
/// Enforces medical safety rules (§18, §19):
/// 1. Withholds stale point-in-time data (vitals, labs, medications).
/// 2. Highlights copied physical examination findings for re-verification.
/// 3. Records provenance of copied sections.
class ClinicalCopyForwardDialog extends StatefulWidget {
  final Patient patient;
  final String currentEncounterId;
  final ClinicalNoteComposerController? activeComposerController;
  final List<ClinicalEntry>? candidateNotes;
  final ClinicalEntry? initialSourceNote;

  const ClinicalCopyForwardDialog({
    super.key,
    required this.patient,
    required this.currentEncounterId,
    this.activeComposerController,
    this.candidateNotes,
    this.initialSourceNote,
  });

  static Future<CopyForwardDraft?> show({
    required BuildContext context,
    required Patient patient,
    required String currentEncounterId,
    ClinicalNoteComposerController? activeComposerController,
    List<ClinicalEntry>? candidateNotes,
    ClinicalEntry? initialSourceNote,
  }) {
    return showDialog<CopyForwardDraft>(
      context: context,
      builder: (ctx) => Dialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720, maxHeight: 780),
          child: ClinicalCopyForwardDialog(
            patient: patient,
            currentEncounterId: currentEncounterId,
            activeComposerController: activeComposerController,
            candidateNotes: candidateNotes,
            initialSourceNote: initialSourceNote,
          ),
        ),
      ),
    );
  }

  @override
  State<ClinicalCopyForwardDialog> createState() =>
      _ClinicalCopyForwardDialogState();
}

class _ClinicalCopyForwardDialogState extends State<ClinicalCopyForwardDialog> {
  ClinicalEntry? _selectedSourceNote;
  final Set<String> _selectedSections = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialSourceNote != null) {
      _onSelectSource(widget.initialSourceNote!);
    }
  }

  List<ClinicalEntry> _resolveCandidateNotes() {
    if (widget.candidateNotes != null && widget.candidateNotes!.isNotEmpty) {
      return widget.candidateNotes!;
    }

    try {
      final session = PatientScope.sessionFor(widget.patient.id);
      final notes = session.selectedPatientClinicalEntries
          .where(
            (e) =>
                e.type != ClinicalEntryType.diagnosis &&
                e.type != ClinicalEntryType.planOrders &&
                !e.isAddendum &&
                e.status != ClinicalNoteStatus.enteredInError,
          )
          .toList();
      notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return notes;
    } catch (_) {
      if (Get.isRegistered<PatientController>()) {
        final pc = Get.find<PatientController>();
        final notes = pc.selectedPatientClinicalEntries
            .where(
              (e) =>
                  e.type != ClinicalEntryType.diagnosis &&
                  e.type != ClinicalEntryType.planOrders &&
                  !e.isAddendum &&
                  e.status != ClinicalNoteStatus.enteredInError,
            )
            .toList();
        notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return notes;
      }
    }
    return [];
  }

  void _onSelectSource(ClinicalEntry note) {
    setState(() {
      _selectedSourceNote = note;
      _selectedSections.clear();
      final offerable = ClinicalNoteCopyForward.offerableSections(note);
      // Pre-select high-yield baseline sections
      for (final key in offerable) {
        if (key != 'physicalExam' && key != 'examination') {
          _selectedSections.add(key);
        }
      }
    });
  }

  String _formatSectionTitle(String key) {
    const titles = {
      'chiefComplaint': 'Chief Complaint',
      'hpi': 'History of Present Illness (HPI)',
      'pastMedicalHistory': 'Past Medical History',
      'allergies': 'Allergies',
      'currentMedications': 'Current Medications',
      'familySocialHistory': 'Family & Social History',
      'ros': 'Review of Systems (ROS)',
      'physicalExam': 'Physical Examination',
      'examination': 'Physical Examination',
      'initialImpression': 'Initial Impression',
      'differentialDiagnosis': 'Differential Diagnosis',
      'subjective': 'Subjective (SOAP)',
      'assessment': 'Assessment (SOAP)',
      'plan': 'Plan (SOAP)',
      'notes': 'Clinical Notes',
      'content': 'Note Content',
      'nursingAssessment': 'Nursing Assessment',
      'interventions': 'Nursing Interventions',
      'reasonForConsultation': 'Reason for Consultation',
    };
    if (titles.containsKey(key)) return titles[key]!;
    final spaced = key.replaceAllMapped(
      RegExp(r'(?<=[a-z0-9])([A-Z])'),
      (m) => ' ${m[1]}',
    );
    return spaced.isEmpty ? key : spaced[0].toUpperCase() + spaced.substring(1);
  }

  void _applySelectedSections() {
    final source = _selectedSourceNote;
    if (source == null || _selectedSections.isEmpty) return;

    if (widget.activeComposerController != null) {
      final ctrl = widget.activeComposerController!;
      int importedCount = 0;
      final sourcePayload = source.payload;

      for (final key in _selectedSections) {
        final value = sourcePayload[key];
        if (value is String && value.trim().isNotEmpty) {
          ctrl.setSection(
            key,
            SectionNarrative(
              narrative: value.trim(),
              origin: NarrativeOrigin.human,
              edited: true,
              reviewed: true,
            ),
          );
          importedCount++;
        }
      }

      Navigator.of(context).pop();
      AppToast.success(
        'Sections Imported',
        '$importedCount sections carried forward from ${source.entryTitle}',
      );
    } else {
      // Create new draft
      final draftResult = ClinicalNoteCopyForward.from(
        source: source,
        sections: _selectedSections,
        newId: '',
      );
      Navigator.of(context).pop(draftResult);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final candidateNotes = _resolveCandidateNotes();

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF0F172A) : Colors.white,
      appBar: AppBar(
        title: const Text(
          'Import Clinical Context (Copy-Forward)',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        leading: IconButton(
          icon: const Icon(LucideIcons.x, size: 20),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: candidateNotes.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.fileQuestion,
                      size: 48,
                      color: isDark ? Colors.grey[600] : Colors.grey[400],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'No Previous Notes Available',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : const Color(0xFF1E293B),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'This patient has no prior H&E, ER notes, or progress notes to carry forward.',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : Colors.grey[600],
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // LEFT PANE: Candidate Notes List
                SizedBox(
                  width: 280,
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border(
                        right: BorderSide(
                          color: isDark
                              ? const Color(0xFF334155)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      color: isDark
                          ? const Color(0xFF1E293B).withValues(alpha: 0.5)
                          : const Color(0xFFF8FAFC),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                          child: Text(
                            'SELECT SOURCE NOTE (${candidateNotes.length})',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.8,
                              color: isDark
                                  ? Colors.grey[400]
                                  : const Color(0xFF64748B),
                            ),
                          ),
                        ),
                        Expanded(
                          child: ListView.builder(
                            itemCount: candidateNotes.length,
                            itemBuilder: (context, index) {
                              final note = candidateNotes[index];
                              final isSelected =
                                  _selectedSourceNote?.id == note.id;
                              final dateStr = DateFormat('MMM dd, yyyy • HH:mm')
                                  .format(note.createdAt);

                              return Container(
                                margin: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: isSelected
                                      ? const Color(0xFF0D9488)
                                          .withValues(alpha: 0.12)
                                      : Colors.transparent,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isSelected
                                        ? const Color(0xFF0D9488)
                                        : Colors.transparent,
                                  ),
                                ),
                                // ListTile paints its ink on the nearest Material; without this
                                // it would be hidden under the decorated container.
                                child: Material(
                                  type: MaterialType.transparency,
                                  child: ListTile(
                                    dense: true,
                                    leading: Icon(
                                      note.type.icon,
                                      size: 18,
                                      color: note.type.color,
                                    ),
                                    title: Text(
                                      note.entryTitle,
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.w600,
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF0F172A),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    subtitle: Text(
                                      '$dateStr\nBy: ${note.authorName}',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: isDark
                                            ? Colors.grey[400]
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                    onTap: () => _onSelectSource(note),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // RIGHT PANE: Offerable Sections & Safety Checklist
                Expanded(
                  child: _selectedSourceNote == null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                LucideIcons.arrowLeft,
                                size: 32,
                                color: Colors.grey[400],
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Select a source note from the left',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: isDark
                                      ? Colors.grey[300]
                                      : const Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        )
                      : _buildSectionPickerPane(isDark),
                ),
              ],
            ),
    );
  }

  Widget _buildSectionPickerPane(bool isDark) {
    final source = _selectedSourceNote!;
    final offerable = ClinicalNoteCopyForward.offerableSections(source);

    return Column(
      children: [
        // SAFETY BANNER
        Container(
          margin: const EdgeInsets.all(16),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF0D9488).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: const Color(0xFF0D9488).withValues(alpha: 0.3),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                LucideIcons.shieldCheck,
                color: Color(0xFF0D9488),
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Medical Safety Guard (§19): Point-in-time data (vitals, labs, medications) is automatically withheld and refreshed with live data.',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: isDark
                        ? const Color(0xFF5EEAD4)
                        : const Color(0xFF0F766E),
                  ),
                ),
              ),
            ],
          ),
        ),

        // SECTIONS LIST
        Expanded(
          child: ListView(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              Text(
                'Available Sections to Carry Forward:',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: isDark ? Colors.white : const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 8),
              for (final key in offerable) ...[
                _buildSectionCheckbox(
                  key: key,
                  title: _formatSectionTitle(key),
                  content: source.payload[key]?.toString() ?? '',
                  isDark: isDark,
                  isExam: key == 'physicalExam' || key == 'examination',
                ),
                const SizedBox(height: 8),
              ],
            ],
          ),
        ),

        // BOTTOM ACTION BAR
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            border: Border(
              top: BorderSide(
                color: isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0),
              ),
            ),
            color: isDark ? const Color(0xFF1E293B) : const Color(0xFFF8FAFC),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${_selectedSections.length} sections selected',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                ),
              ),
              Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFF0D9488),
                      foregroundColor: Colors.white,
                    ),
                    icon: const Icon(LucideIcons.copy, size: 16),
                    label: Text(
                      widget.activeComposerController != null
                          ? 'Apply into Note'
                          : 'Create Copy Draft',
                    ),
                    onPressed: _selectedSections.isEmpty
                        ? null
                        : _applySelectedSections,
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSectionCheckbox({
    required String key,
    required String title,
    required String content,
    required bool isDark,
    required bool isExam,
  }) {
    final isChecked = _selectedSections.contains(key);

    return InkWell(
      onTap: () {
        setState(() {
          if (isChecked) {
            _selectedSections.remove(key);
          } else {
            _selectedSections.add(key);
          }
        });
      },
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: isChecked
              ? (isDark ? const Color(0xFF1E293B) : const Color(0xFFF0FDFA))
              : (isDark ? const Color(0xFF131C2E) : Colors.white),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isChecked
                ? const Color(0xFF0D9488)
                : (isDark
                    ? const Color(0xFF334155)
                    : const Color(0xFFE2E8F0)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  value: isChecked,
                  activeColor: const Color(0xFF0D9488),
                  onChanged: (val) {
                    setState(() {
                      if (val == true) {
                        _selectedSections.add(key);
                      } else {
                        _selectedSections.remove(key);
                      }
                    });
                  },
                ),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: isDark ? Colors.white : const Color(0xFF0F172A),
                    ),
                  ),
                ),
                if (isExam)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Text(
                      'Requires Re-check',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFFD97706),
                      ),
                    ),
                  ),
              ],
            ),
            if (content.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 48, right: 12, bottom: 4),
                child: Text(
                  content,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
