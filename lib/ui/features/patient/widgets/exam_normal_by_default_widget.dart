import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/exam_models.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

/// Physical Examination widget with Normal-by-Default workflow.
/// Mirrors [RosNormalByDefaultWidget] design for physical exam systems.
/// - One tap = Normal (auto-generates standard narrative)
/// - Abnormal = expands categorized finding chips
/// - Auto-generates physical examination narrative in real time
class ExamNormalByDefaultWidget extends StatefulWidget {
  final String chiefComplaint;
  final String? departmentSpecialty;
  final Map<String, dynamic>? initialStructuredData;
  final ValueChanged<Map<String, ExamSystemState>> onChanged;
  final ValueChanged<String> onNarrativeGenerated;

  const ExamNormalByDefaultWidget({
    super.key,
    required this.chiefComplaint,
    this.departmentSpecialty,
    this.initialStructuredData,
    required this.onChanged,
    required this.onNarrativeGenerated,
  });

  @override
  State<ExamNormalByDefaultWidget> createState() =>
      _ExamNormalByDefaultWidgetState();
}

class _ExamNormalByDefaultWidgetState
    extends State<ExamNormalByDefaultWidget> {
  final Map<String, ExamSystemState> _systemStates = {};
  final Set<String> _expandedSystemIds = {};
  bool _showNarrativePreview = true;

  @override
  void initState() {
    super.initState();
    _initializeStates();
  }

  @override
  void didUpdateWidget(covariant ExamNormalByDefaultWidget old) {
    super.didUpdateWidget(old);
    if (old.chiefComplaint != widget.chiefComplaint) {
      setState(() {}); // re-evaluate suggested systems in build()
    }
  }

  void _initializeStates() {
    for (final sysDef in ExamSystemDefinition.allSystems) {
      _systemStates[sysDef.id] = ExamSystemState(systemId: sysDef.id);
    }

    if (widget.initialStructuredData != null) {
      widget.initialStructuredData!.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          final state = ExamSystemState.fromMap(value);
          _systemStates[state.systemId] = state;
          if (state.status == ExamSystemStatus.abnormal) {
            _expandedSystemIds.add(state.systemId);
          }
        }
      });
    }

    _notifyParent();
  }

  void _notifyParent() {
    final narrative = ExamNarrativeGenerator.generate(_systemStates);
    widget.onChanged(_systemStates);
    widget.onNarrativeGenerated(narrative);
  }

  void _setSystemStatus(String systemId, ExamSystemStatus status) {
    setState(() {
      final state = _systemStates[systemId]!;
      state.status = status;
      if (status == ExamSystemStatus.abnormal) {
        _expandedSystemIds.add(systemId);
      } else {
        _expandedSystemIds.remove(systemId);
        if (status == ExamSystemStatus.normal) {
          state.selectedFindings.clear();
          state.freeTextNotes = '';
        }
      }
      _notifyParent();
    });
  }

  void _markAllSuggestedNormal(Set<String> suggestedIds) {
    setState(() {
      for (final id in suggestedIds) {
        final state = _systemStates[id];
        if (state != null && state.status != ExamSystemStatus.abnormal) {
          state.status = ExamSystemStatus.normal;
        }
      }
      _notifyParent();
    });
  }

  void _markAllNormal() {
    setState(() {
      for (final state in _systemStates.values) {
        state.status = ExamSystemStatus.normal;
        state.selectedFindings.clear();
        state.freeTextNotes = '';
      }
      _expandedSystemIds.clear();
      _notifyParent();
    });
  }

  void _resetAll() {
    setState(() {
      for (final state in _systemStates.values) {
        state.status = ExamSystemStatus.notExamined;
        state.selectedFindings.clear();
        state.freeTextNotes = '';
      }
      _expandedSystemIds.clear();
      _notifyParent();
    });
  }

  void _toggleFinding(String systemId, String categoryId, String findingId,
      bool multiSelect) {
    setState(() {
      final state = _systemStates[systemId]!;
      state.status = ExamSystemStatus.abnormal;
      _expandedSystemIds.add(systemId);

      final catFindings = state.selectedFindings[categoryId] ?? {};

      if (multiSelect) {
        if (catFindings.contains(findingId)) {
          catFindings.remove(findingId);
        } else {
          catFindings.add(findingId);
        }
      } else {
        // Single-select: toggle or clear
        if (catFindings.contains(findingId)) {
          catFindings.clear();
        } else {
          catFindings
            ..clear()
            ..add(findingId);
        }
      }
      state.selectedFindings[categoryId] = catFindings;
      _notifyParent();
    });
  }

  void _updateFreeText(String systemId, String text) {
    final state = _systemStates[systemId]!;
    state.freeTextNotes = text;
    if (state.status == ExamSystemStatus.notExamined) {
      state.status = ExamSystemStatus.abnormal;
    }
    _notifyParent();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final suggestedIds = ExamContextEngine.getSuggestedSystemIds(
      chiefComplaint: widget.chiefComplaint,
      departmentSpecialty: widget.departmentSpecialty,
    );
    final narrative = ExamNarrativeGenerator.generate(_systemStates);

    int normalCount = 0;
    int abnormalCount = 0;
    int notExaminedCount = 0;
    for (final s in _systemStates.values) {
      if (s.status == ExamSystemStatus.normal) {
        normalCount++;
      } else if (s.status == ExamSystemStatus.abnormal) {
        abnormalCount++;
      } else {
        notExaminedCount++;
      }
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ─── HEADER ──────────────────────────────────────────────────────
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppTheme.action.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(LucideIcons.stethoscope,
                    color: AppTheme.action, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Physical Examination — Normal by Default',
                      style: TextStyle(
                          fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Tap Normal for one-click • Tap Abnormal to expand structured findings',
                      style: TextStyle(
                          fontSize: 12,
                          color: isDark
                              ? Colors.grey[400]
                              : const Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 10),

          // ─── STAT BADGES ─────────────────────────────────────────────────
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _StatBadge(
                  label: '$normalCount Normal',
                  color: const Color(0xFF10B981)),
              if (abnormalCount > 0)
                _StatBadge(
                    label: '$abnormalCount Abnormal',
                    color: const Color(0xFFEF4444)),
              if (notExaminedCount > 0)
                _StatBadge(
                    label: '$notExaminedCount Not Examined',
                    color: const Color(0xFF94A3B8)),
            ],
          ),

          const SizedBox(height: 14),

          // ─── SUGGESTION BANNER ───────────────────────────────────────────
          if (suggestedIds.length > 1) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppTheme.action
                    .withValues(alpha: isDark ? 0.2 : 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: AppTheme.action.withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.sparkles,
                      color: AppTheme.action, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Suggested based on chief complaint: '
                      '${suggestedIds.take(4).map((id) {
                        return ExamSystemDefinition.allSystems
                            .firstWhere((s) => s.id == id)
                            .name
                            .split(' ')
                            .first;
                      }).join(', ')}',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: isDark
                              ? const Color(0xFFBFDBFE)
                              : const Color(0xFF1D4ED8)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _markAllSuggestedNormal(suggestedIds),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppTheme.action,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text('Mark Suggested Normal',
                          style: TextStyle(
                              fontSize: 11,
                              color: Colors.white,
                              fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // ─── QUICK ACTIONS ───────────────────────────────────────────────
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton.icon(
                onPressed: _markAllNormal,
                icon: const Icon(LucideIcons.checkCheck,
                    size: 14, color: Color(0xFF10B981)),
                label: const Text('Mark All Normal',
                    style:
                        TextStyle(fontSize: 11, color: Color(0xFF10B981))),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  side: const BorderSide(color: Color(0xFF10B981)),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: const Icon(LucideIcons.rotateCcw, size: 16),
                tooltip: 'Reset Exam',
                onPressed: _resetAll,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),

          const SizedBox(height: 8),

          // ─── SYSTEM CARDS ────────────────────────────────────────────────
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: ExamSystemDefinition.allSystems.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final sysDef = ExamSystemDefinition.allSystems[index];
              final isSuggested = suggestedIds.contains(sysDef.id);
              final state = _systemStates[sysDef.id]!;
              final isExpanded = _expandedSystemIds.contains(sysDef.id);

              return _buildSystemCard(
                context: context,
                sysDef: sysDef,
                state: state,
                isSuggested: isSuggested,
                isExpanded: isExpanded,
                isDark: isDark,
              );
            },
          ),

          const SizedBox(height: 16),

          // ─── NARRATIVE PREVIEW ───────────────────────────────────────────
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: AppTheme.action.withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.fileText,
                        color: AppTheme.action, size: 16),
                    const SizedBox(width: 8),
                    const Text(
                      'Auto-Generated Examination Narrative',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.action),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(
                        _showNarrativePreview
                            ? LucideIcons.chevronUp
                            : LucideIcons.chevronDown,
                        size: 16,
                      ),
                      onPressed: () => setState(() =>
                          _showNarrativePreview = !_showNarrativePreview),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                if (_showNarrativePreview) ...[
                  const Divider(),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      narrative,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        height: 1.4,
                        color: isDark
                            ? const Color(0xFFE2E8F0)
                            : const Color(0xFF334155),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSystemCard({
    required BuildContext context,
    required ExamSystemDefinition sysDef,
    required ExamSystemState state,
    required bool isSuggested,
    required bool isExpanded,
    required bool isDark,
  }) {
    Color borderColor;
    if (state.status == ExamSystemStatus.abnormal) {
      borderColor = const Color(0xFFEF4444);
    } else if (state.status == ExamSystemStatus.normal) {
      borderColor = const Color(0xFF10B981).withValues(alpha: 0.6);
    } else {
      borderColor = isDark
          ? const Color(0xFF334155)
          : const Color(0xFFE2E8F0);
    }

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: borderColor,
          width: state.status != ExamSystemStatus.notExamined ? 1.5 : 1,
        ),
        boxShadow: state.status == ExamSystemStatus.abnormal
            ? [
                BoxShadow(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.07),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Column(
        children: [
          // ── CARD HEADER ──────────────────────────────────────────────
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                Icon(sysDef.icon, size: 18, color: state.status.color),
                const SizedBox(width: 10),
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          sysDef.name,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF0F172A),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isSuggested) ...[
                        const SizedBox(width: 6),
                        _SuggestedBadge(),
                      ],
                      if (state.status == ExamSystemStatus.normal) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Normal',
                            style: TextStyle(
                              fontSize: 10,
                              color: Color(0xFF10B981),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // ── STATUS BUTTONS ────────────────────────────────────
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _StatusButton(
                      label: 'Normal',
                      icon: LucideIcons.check,
                      isSelected: state.status == ExamSystemStatus.normal,
                      activeColor: const Color(0xFF10B981),
                      isDark: isDark,
                      onTap: () => _setSystemStatus(
                          sysDef.id, ExamSystemStatus.normal),
                    ),
                    const SizedBox(width: 6),
                    _StatusButton(
                      label: 'Abnormal',
                      icon: LucideIcons.alertCircle,
                      isSelected: state.status == ExamSystemStatus.abnormal,
                      activeColor: const Color(0xFFEF4444),
                      isDark: isDark,
                      onTap: () => _setSystemStatus(
                          sysDef.id, ExamSystemStatus.abnormal),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      icon: Icon(
                        isExpanded
                            ? LucideIcons.chevronUp
                            : LucideIcons.chevronDown,
                        size: 16,
                      ),
                      onPressed: () {
                        setState(() {
                          if (isExpanded) {
                            _expandedSystemIds.remove(sysDef.id);
                          } else {
                            _expandedSystemIds.add(sysDef.id);
                          }
                        });
                      },
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
              ],
            ),
          ),

          // ── NORMAL BASELINE ──────────────────────────────────────────
          if (state.status == ExamSystemStatus.normal && !isExpanded)
            Padding(
              padding: const EdgeInsets.only(
                  left: 40, right: 12, bottom: 10),
              child: Text(
                sysDef.normalNarrative,
                style: TextStyle(
                  fontSize: 11,
                  fontStyle: FontStyle.italic,
                  color: isDark
                      ? const Color(0xFF6EE7B7)
                      : const Color(0xFF059669),
                  height: 1.4,
                ),
              ),
            ),

          // ── EXPANDED PANEL ───────────────────────────────────────────
          if (isExpanded) ...[
            const Divider(height: 1),
            Container(
              padding: const EdgeInsets.all(12),
              color: isDark
                  ? const Color(0xFF0F172A).withValues(alpha: 0.5)
                  : const Color(0xFFF8FAFC),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Normal narrative shown collapsed in expanded state
                  if (state.status == ExamSystemStatus.normal) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981)
                            .withValues(alpha: isDark ? 0.15 : 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: const Color(0xFF10B981)
                              .withValues(alpha: 0.3),
                        ),
                      ),
                      child: Text(
                        sysDef.normalNarrative,
                        style: const TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: Color(0xFF059669),
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Abnormal structured finding categories
                  ...sysDef.abnormalCategories.map((cat) {
                    final selectedInCat =
                        state.selectedFindings[cat.id] ?? {};
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cat.title,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isDark
                                  ? Colors.grey[300]
                                  : const Color(0xFF334155),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: cat.options.map((option) {
                              final isSelected =
                                  selectedInCat.contains(option.id);
                              return FilterChip(
                                label: Text(
                                  option.label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w500,
                                    color: isSelected
                                        ? Colors.white
                                        : (isDark
                                            ? Colors.grey[300]
                                            : const Color(0xFF334155)),
                                  ),
                                ),
                                selected: isSelected,
                                color: AppChip.fill(context, selected: const Color(0xFFEF4444), unselected: isDark
                                    ? const Color(0xFF1E293B)
                                    : Colors.white),
                                side: BorderSide(
                                  color: isSelected
                                      ? const Color(0xFFEF4444)
                                      : (isDark
                                          ? const Color(0xFF334155)
                                          : const Color(0xFFCBD5E1)),
                                ),
                                visualDensity: VisualDensity.compact,
                                onSelected: (_) => _toggleFinding(
                                  sysDef.id,
                                  cat.id,
                                  option.id,
                                  cat.multiSelect,
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    );
                  }),

                  // Free text notes
                  TextFormField(
                    initialValue: state.freeTextNotes,
                    onChanged: (text) =>
                        _updateFreeText(sysDef.id, text),
                    style: const TextStyle(fontSize: 12),
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText:
                          'Additional notes for ${sysDef.name}...',
                      hintStyle: const TextStyle(fontSize: 11),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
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
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ─── SHARED HELPER WIDGETS ────────────────────────────────────────────────────

class _StatBadge extends StatelessWidget {
  final String label;
  final Color color;
  const _StatBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        label,
        style: TextStyle(
            color: color, fontSize: 11, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _SuggestedBadge extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppTheme.action.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
      ),
      child: const Text(
        'Suggested',
        style: TextStyle(
            fontSize: 10,
            color: AppTheme.action,
            fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _StatusButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final Color activeColor;
  final bool isDark;
  final VoidCallback onTap;

  const _StatusButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.activeColor,
    required this.isDark,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? activeColor
              : (isDark
                  ? const Color(0xFF334155)
                  : const Color(0xFFF1F5F9)),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected
                ? activeColor
                : (isDark
                    ? const Color(0xFF475569)
                    : const Color(0xFFCBD5E1)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 13,
              color: isSelected
                  ? Colors.white
                  : (isDark
                      ? Colors.grey[300]
                      : const Color(0xFF475569)),
            ),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isSelected
                    ? Colors.white
                    : (isDark
                        ? Colors.grey[300]
                        : const Color(0xFF475569)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
