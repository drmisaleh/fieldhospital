import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/ros_models.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';

class RosNormalByDefaultWidget extends StatefulWidget {
  final String chiefComplaint;
  final int? patientAge;
  final String? departmentSpecialty;
  final Map<String, dynamic>? initialStructuredData;
  final String? initialNarrative;
  final ValueChanged<Map<String, RosSystemState>> onChanged;
  final ValueChanged<String> onNarrativeGenerated;

  const RosNormalByDefaultWidget({
    super.key,
    required this.chiefComplaint,
    this.patientAge,
    this.departmentSpecialty,
    this.initialStructuredData,
    this.initialNarrative,
    required this.onChanged,
    required this.onNarrativeGenerated,
  });

  @override
  State<RosNormalByDefaultWidget> createState() =>
      _RosNormalByDefaultWidgetState();
}

class _RosNormalByDefaultWidgetState extends State<RosNormalByDefaultWidget> {
  final Map<String, RosSystemState> _systemStates = {};
  final Set<String> _expandedSystemIds = {};
  String _currentFilter = 'all'; // 'all', 'suggested', 'abnormal'
  bool _showNarrativePreview = true;

  @override
  void initState() {
    super.initState();
    _initializeStates();
  }

  @override
  void didUpdateWidget(covariant RosNormalByDefaultWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chiefComplaint != widget.chiefComplaint) {
      _reevaluateSuggestions();
    }
  }

  void _initializeStates() {
    for (final sysDef in RosSystemDefinition.allSystems) {
      _systemStates[sysDef.id] = RosSystemState(systemId: sysDef.id);
    }

    if (widget.initialStructuredData != null) {
      widget.initialStructuredData!.forEach((key, value) {
        if (value is Map<String, dynamic>) {
          final state = RosSystemState.fromMap(value);
          _systemStates[state.systemId] = state;
          if (state.status == RosSystemStatus.positive) {
            _expandedSystemIds.add(state.systemId);
          }
        }
      });
    } else {
      // Re-evaluate suggestions for default selection
      _reevaluateSuggestions();
    }

    _notifyParent();
  }

  void _reevaluateSuggestions() {
    final suggestedIds = RosContextEngine.getSuggestedSystemIds(
      chiefComplaint: widget.chiefComplaint,
      patientAge: widget.patientAge,
      departmentSpecialty: widget.departmentSpecialty,
    );

    // If initial, expand positive or suggested systems for visibility
    for (final id in suggestedIds) {
      if (_systemStates[id]?.status == RosSystemStatus.positive) {
        _expandedSystemIds.add(id);
      }
    }
  }

  void _notifyParent() {
    final narrative = RosNarrativeGenerator.generateNarrative(_systemStates);
    widget.onChanged(_systemStates);
    widget.onNarrativeGenerated(narrative);
  }

  void _setSystemStatus(String systemId, RosSystemStatus status) {
    setState(() {
      final state = _systemStates[systemId]!;
      state.status = status;
      if (status == RosSystemStatus.positive) {
        _expandedSystemIds.add(systemId);
      } else {
        _expandedSystemIds.remove(systemId);
        state.positiveSymptomIds.clear();
        state.freeTextNotes = '';
      }
      _notifyParent();
    });
  }

  void _markAllSuggestedNormal() {
    final suggested = RosContextEngine.getSuggestedSystemIds(
      chiefComplaint: widget.chiefComplaint,
      patientAge: widget.patientAge,
      departmentSpecialty: widget.departmentSpecialty,
    );

    setState(() {
      for (final id in suggested) {
        final state = _systemStates[id];
        if (state != null && state.status != RosSystemStatus.positive) {
          state.status = RosSystemStatus.negative;
        }
      }
      _notifyParent();
    });
  }

  void _markAllSystemsNormal() {
    setState(() {
      for (final state in _systemStates.values) {
        state.status = RosSystemStatus.negative;
        state.positiveSymptomIds.clear();
        state.freeTextNotes = '';
      }
      _expandedSystemIds.clear();
      _notifyParent();
    });
  }

  void _resetAll() {
    setState(() {
      for (final state in _systemStates.values) {
        state.status = RosSystemStatus.unreviewed;
        state.positiveSymptomIds.clear();
        state.freeTextNotes = '';
      }
      _expandedSystemIds.clear();
      _notifyParent();
    });
  }

  void _toggleSymptom(String systemId, String symptomId) {
    setState(() {
      final state = _systemStates[systemId]!;
      if (state.positiveSymptomIds.contains(symptomId)) {
        state.positiveSymptomIds.remove(symptomId);
      } else {
        state.positiveSymptomIds.add(symptomId);
      }
      state.status = RosSystemStatus.positive;
      _notifyParent();
    });
  }

  void _updateFreeText(String systemId, String text) {
    final state = _systemStates[systemId]!;
    state.freeTextNotes = text;
    state.status = RosSystemStatus.positive;
    _notifyParent();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final suggestedIds = RosContextEngine.getSuggestedSystemIds(
      chiefComplaint: widget.chiefComplaint,
      patientAge: widget.patientAge,
      departmentSpecialty: widget.departmentSpecialty,
    );

    final generatedNarrative = RosNarrativeGenerator.generateNarrative(_systemStates);

    int normalCount = 0;
    int abnormalCount = 0;

    for (final s in _systemStates.values) {
      if (s.status == RosSystemStatus.negative) {
        normalCount++;
      } else if (s.status == RosSystemStatus.positive) {
        abnormalCount++;
      }
    }

    final filteredSystems = RosSystemDefinition.allSystems.where((sys) {
      if (_currentFilter == 'suggested') return suggestedIds.contains(sys.id);
      if (_currentFilter == 'abnormal') return _systemStates[sys.id]?.status == RosSystemStatus.positive;
      return true;
    }).toList();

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
          // HEADER ROW
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  LucideIcons.listCheck,
                  color: Color(0xFF6366F1),
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Review of Systems (ROS) - Normal by Default',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      'Tap Negative for normal • Tap Positive to expand & select symptoms',
                      style: TextStyle(
                        fontSize: 12,
                        color: isDark ? Colors.grey[400] : const Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              // STATS BADGES
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$normalCount Normal',
                  style: const TextStyle(
                    color: Color(0xFF10B981),
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (abnormalCount > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEF4444).withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '$abnormalCount Abnormal',
                    style: const TextStyle(
                      color: Color(0xFFEF4444),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 14),

          // CONTEXT-AWARE SUGGESTION BANNER
          if (suggestedIds.isNotEmpty) ...[
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF6366F1).withValues(alpha: isDark ? 0.2 : 0.08),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: const Color(0xFF6366F1).withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                children: [
                  const Icon(LucideIcons.sparkles, color: Color(0xFF6366F1), size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Suggested Systems based on Chief Complaint: ${suggestedIds.map((id) => RosSystemDefinition.allSystems.firstWhere((s) => s.id == id).name.split(" ").first).join(", ")}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: isDark ? const Color(0xFFC7D2FE) : const Color(0xFF4338CA),
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: _markAllSuggestedNormal,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF6366F1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: const Text(
                        'Mark Suggested Normal',
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],

          // QUICK ACTION CONTROLS & FILTERS
          // A wrap, not a row: inside the composer the widget has less width
          // than a page of its own, and the buttons flow to a second line
          // rather than overflowing.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              // Filters
              Wrap(
                spacing: 6,
                children: [
                  ChoiceChip(
                    label: Text('All (12)', style: TextStyle(fontSize: 11, color: _currentFilter == 'all' ? Colors.white : null)),
                    selected: _currentFilter == 'all',
                    color: AppChip.fill(context, selected: const Color(0xFF6366F1)),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _currentFilter = 'all'),
                  ),
                  if (suggestedIds.isNotEmpty)
                    ChoiceChip(
                      label: Text('Suggested (${suggestedIds.length})', style: TextStyle(fontSize: 11, color: _currentFilter == 'suggested' ? Colors.white : null)),
                      selected: _currentFilter == 'suggested',
                      color: AppChip.fill(context, selected: const Color(0xFF6366F1)),
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() => _currentFilter = 'suggested'),
                    ),
                  ChoiceChip(
                    label: Text('Abnormal ($abnormalCount)', style: TextStyle(fontSize: 11, color: _currentFilter == 'abnormal' ? Colors.white : null)),
                    selected: _currentFilter == 'abnormal',
                    color: AppChip.fill(context, selected: const Color(0xFFEF4444)),
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => setState(() => _currentFilter = 'abnormal'),
                  ),
                ],
              ),
              // Quick action buttons
              OutlinedButton.icon(
                onPressed: _markAllSystemsNormal,
                icon: const Icon(LucideIcons.checkCheck, size: 14, color: Color(0xFF10B981)),
                label: const Text('Mark All Normal', style: TextStyle(fontSize: 11, color: Color(0xFF10B981))),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  side: const BorderSide(color: Color(0xFF10B981)),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                icon: const Icon(LucideIcons.rotateCcw, size: 16),
                tooltip: 'Reset ROS',
                onPressed: _resetAll,
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),

          const SizedBox(height: 12),

          // ROS SYSTEM CARDS LIST
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: filteredSystems.length,
            separatorBuilder: (context, index) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final sysDef = filteredSystems[index];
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

          // AUTOMATIC NARRATIVE PREVIEW CARD
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1E293B) : Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFF6366F1).withValues(alpha: 0.3),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(LucideIcons.fileText, color: Color(0xFF6366F1), size: 16),
                    const SizedBox(width: 8),
                    const Text(
                      'Auto-Generated Narrative ROS',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF6366F1),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(
                        _showNarrativePreview ? LucideIcons.chevronUp : LucideIcons.chevronDown,
                        size: 16,
                      ),
                      onPressed: () {
                        setState(() => _showNarrativePreview = !_showNarrativePreview);
                      },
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
                      color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      generatedNarrative,
                      style: TextStyle(
                        fontSize: 12,
                        fontFamily: 'monospace',
                        height: 1.4,
                        color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF334155),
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
    required RosSystemDefinition sysDef,
    required RosSystemState state,
    required bool isSuggested,
    required bool isExpanded,
    required bool isDark,
  }) {
    Color cardBorderColor;
    if (state.status == RosSystemStatus.positive) {
      cardBorderColor = const Color(0xFFEF4444);
    } else if (state.status == RosSystemStatus.negative) {
      cardBorderColor = const Color(0xFF10B981).withValues(alpha: 0.6);
    } else {
      cardBorderColor = isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0);
    }

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardBorderColor, width: state.status != RosSystemStatus.unreviewed ? 1.5 : 1),
        boxShadow: state.status == RosSystemStatus.positive
            ? [
                BoxShadow(
                  color: const Color(0xFFEF4444).withValues(alpha: 0.08),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null,
      ),
      child: Column(
        children: [
          // CARD HEADER / COLLAPSED BAR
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
                            color: isDark ? Colors.white : const Color(0xFF0F172A),
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (isSuggested) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF6366F1).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: const Text(
                            'Suggested',
                            style: TextStyle(
                              fontSize: 10,
                              color: Color(0xFF6366F1),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),

                // FAST WORKFLOW SINGLE-TAP BUTTONS
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Single-Tap Negative Button
                    InkWell(
                      onTap: () => _setSystemStatus(sysDef.id, RosSystemStatus.negative),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: state.status == RosSystemStatus.negative
                              ? const Color(0xFF10B981)
                              : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: state.status == RosSystemStatus.negative
                                ? const Color(0xFF10B981)
                                : (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.check,
                              size: 13,
                              color: state.status == RosSystemStatus.negative
                                  ? Colors.white
                                  : (isDark ? Colors.grey[300] : const Color(0xFF475569)),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Negative',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: state.status == RosSystemStatus.negative
                                    ? Colors.white
                                    : (isDark ? Colors.grey[300] : const Color(0xFF475569)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),

                    // Single-Tap Positive Button
                    InkWell(
                      onTap: () => _setSystemStatus(sysDef.id, RosSystemStatus.positive),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: state.status == RosSystemStatus.positive
                              ? const Color(0xFFEF4444)
                              : (isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9)),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: state.status == RosSystemStatus.positive
                                ? const Color(0xFFEF4444)
                                : (isDark ? const Color(0xFF475569) : const Color(0xFFCBD5E1)),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              LucideIcons.plus,
                              size: 13,
                              color: state.status == RosSystemStatus.positive
                                  ? Colors.white
                                  : (isDark ? Colors.grey[300] : const Color(0xFF475569)),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Positive',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: state.status == RosSystemStatus.positive
                                    ? Colors.white
                                    : (isDark ? Colors.grey[300] : const Color(0xFF475569)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(width: 4),
                    IconButton(
                      icon: Icon(
                        isExpanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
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

          // EXPANDED PANEL (STRUCTURED SYMPTOMS + FREE TEXT)
          if (isExpanded) ...[
            const Divider(height: 1),
            Container(
              padding: const EdgeInsets.all(12),
              color: isDark ? const Color(0xFF0F172A).withValues(alpha: 0.5) : const Color(0xFFF8FAFC),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (state.status == RosSystemStatus.negative)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Baseline: ${sysDef.normalBaselineDescription}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          color: Color(0xFF10B981),
                        ),
                      ),
                    ),

                  Text(
                    'Select Positive Symptoms:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isDark ? Colors.grey[300] : const Color(0xFF334155),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: sysDef.commonSymptoms.map((sym) {
                      final isSelected = state.positiveSymptomIds.contains(sym.id);
                      return FilterChip(
                        label: Text(
                          sym.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                            color: isSelected
                                ? Colors.white
                                : (isDark ? Colors.grey[300] : const Color(0xFF334155)),
                          ),
                        ),
                        selected: isSelected,
                        color: AppChip.fill(context, selected: const Color(0xFFEF4444), unselected: isDark ? const Color(0xFF1E293B) : Colors.white),
                        side: BorderSide(
                          color: isSelected
                              ? const Color(0xFFEF4444)
                              : (isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1)),
                        ),
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => _toggleSymptom(sysDef.id, sym.id),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),

                  // Optional Free Text
                  TextFormField(
                    initialValue: state.freeTextNotes,
                    onChanged: (text) => _updateFreeText(sysDef.id, text),
                    style: const TextStyle(fontSize: 12),
                    decoration: InputDecoration(
                      hintText: 'Additional details or nuances for ${sysDef.name}...',
                      hintStyle: const TextStyle(fontSize: 11),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      filled: true,
                      fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide(
                          color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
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
