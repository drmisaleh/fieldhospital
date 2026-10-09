import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/lab_models.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/services/database_service.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../workspace/widgets/patient_scope.dart';
import '../../controllers/patient_controller.dart';
import '../../models/lab_flowsheet_models.dart';
import '../../../../design_system/design_system.dart';
import '../enter_outside_lab_dialog.dart';
import '../lab_trend_sheet.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';

/// Epic-style Laboratory Results Flowsheet (Time-Series Matrix Grid).
///
/// Features:
/// - Sticky analyte row headers on the left with reference ranges.
/// - Reverse-chronological timestamp columns across the top.
/// - Accordion grouping by laboratory panel/discipline (Hematology, Chemistry, etc.).
/// - Abnormal and Panic/Critical value color coding (`[H]`, `[L]`, `!!`).
/// - An amended value carries a pencil mark; the cell detail lists what it
///   replaced.
/// - A column from another encounter than the one opened is shaded and
///   badged with that encounter's type; its tooltip and the cell detail name it.
/// - Quick filters: Time range (24h, 48h, 7d, Admission, All), "Abnormal Only" switch, Analyte Search.
/// - Cell tap for comprehensive result detail and audit metadata.
/// - Multi-analyte selection for comparative overlay trend graphing.
class LabFlowsheetWidget extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool canEdit;
  final PatientController patientCtrl;
  final DatabaseService? database;

  /// Whether the user may enter an outside lab's results: create_clinical_plan,
  /// which record_outside_lab_results asks for. Null reads it from the
  /// signed-in user.
  final bool? canEnterOutsideResults;

  /// The patient's encounters, to name the one a result from another
  /// encounter belongs to. Null reads them from the chart's patient session.
  final List<ClinicalService>? encounters;

  const LabFlowsheetWidget({
    super.key,
    required this.patient,
    required this.encounter,
    required this.canEdit,
    required this.patientCtrl,
    this.database,
    this.canEnterOutsideResults,
    this.encounters,
  });

  @override
  State<LabFlowsheetWidget> createState() => _LabFlowsheetWidgetState();
}

class _LabFlowsheetWidgetState extends State<LabFlowsheetWidget> {
  late final DatabaseService _db;
  late Stream<List<LabResult>> _resultsStream;

  LabFlowsheetTimeRange _timeRange = LabFlowsheetTimeRange.all;
  bool _abnormalOnly = false;
  String _searchQuery = '';
  final TextEditingController _searchCtrl = TextEditingController();

  final Set<String> _collapsedPanels = {};
  final Set<String> _selectedComponents = {};

  final ScrollController _headerHScrollCtrl = ScrollController();
  final ScrollController _bodyHScrollCtrl = ScrollController();
  bool _syncingScroll = false;
  List<LabTest> _catalog = [];

  Future<void> _loadCatalog() async {
    try {
      final tests = await _db.getLabCatalog();
      if (mounted) {
        setState(() {
          _catalog = tests.isNotEmpty ? tests : BuiltInLabCatalog.standard;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _catalog = BuiltInLabCatalog.standard;
        });
      }
    }
  }

  bool get _canEnterOutside =>
      widget.canEnterOutsideResults ??
      (Get.isRegistered<AuthController>() &&
          Get.find<AuthController>().can(AppPermissions.createClinicalPlan));

  /// The encounter [encounterId] names, when the patient's encounters are
  /// known.
  ClinicalService? _encounterFor(String? encounterId) {
    if (encounterId == null) return null;
    final encounters = widget.encounters ??
        PatientScope.maybeOf(context)?.selectedPatientEncounters ??
        const <ClinicalService>[];
    return encounters.firstWhereOrNull((e) => e.id == encounterId);
  }

  /// "ER Visit, 12 Sep 2026", or a plain "Another encounter" when the
  /// encounter is not loaded.
  String _encounterLabel(ClinicalService? encounter) {
    if (encounter == null) return 'Another encounter';
    final start = encounter.admissionDateTime ?? encounter.timestamp;
    return '${encounter.type.displayName}, ${DateFormat('d MMM yyyy').format(start)}';
  }

  /// The badge on a column from another encounter: its type in short.
  String _encounterBadge(ClinicalService? encounter) => switch (encounter?.type) {
        ServiceType.er => 'ER',
        ServiceType.opd => 'OPD',
        ServiceType.admission => 'ADM',
        null => 'Other',
      };

  void _openEnterOutsideLabDialog() {
    EnterOutsideLabDialog.show(
      context,
      patient: widget.patient,
      encounter: widget.encounter,
      catalog: _catalog.isNotEmpty ? _catalog : BuiltInLabCatalog.standard,
      database: _db,
    );
  }

  @override
  void initState() {
    super.initState();
    _db = widget.database ?? Get.find<DatabaseService>();
    // Memoize the stream to strictly avoid inline stream creation in build()
    _resultsStream = LiveFeeds.stream('Lab results', () => _db.getLabResultsForPatientStream(widget.patient.id));
    _loadCatalog();

    _headerHScrollCtrl.addListener(() {
      if (_syncingScroll) return;
      _syncingScroll = true;
      if (_bodyHScrollCtrl.hasClients &&
          _bodyHScrollCtrl.offset != _headerHScrollCtrl.offset) {
        _bodyHScrollCtrl.jumpTo(_headerHScrollCtrl.offset);
      }
      _syncingScroll = false;
    });

    _bodyHScrollCtrl.addListener(() {
      if (_syncingScroll) return;
      _syncingScroll = true;
      if (_headerHScrollCtrl.hasClients &&
          _headerHScrollCtrl.offset != _bodyHScrollCtrl.offset) {
        _headerHScrollCtrl.jumpTo(_bodyHScrollCtrl.offset);
      }
      _syncingScroll = false;
    });
  }

  @override
  void didUpdateWidget(covariant LabFlowsheetWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.patient.id != widget.patient.id) {
      _resultsStream = LiveFeeds.stream('Lab results', () => _db.getLabResultsForPatientStream(widget.patient.id));
      _selectedComponents.clear();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _headerHScrollCtrl.dispose();
    _bodyHScrollCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaces = AppSurfaces.of(context);

    return StreamBuilder<List<LabResult>>(
      stream: _resultsStream,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final allResults = snapshot.data ?? const <LabResult>[];
        final admissionDate = widget.encounter.admissionDateTime ??
            widget.encounter.timestamp;

        final matrix = LabFlowsheetMatrix.build(
          allResults: allResults,
          timeRange: _timeRange,
          abnormalOnly: _abnormalOnly,
          searchQuery: _searchQuery,
          admissionDate: admissionDate,
          currentEncounterId: widget.encounter.id,
        );

        return Column(
          children: [
            _buildControlToolbar(context, isDark, surfaces, matrix, allResults),
            Expanded(
              child: matrix.isEmpty
                  ? _buildEmptyState(context, isDark, surfaces, allResults.isNotEmpty)
                  : _buildMatrixTable(context, isDark, surfaces, matrix),
            ),
          ],
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Toolbar & Control Bar
  // ---------------------------------------------------------------------------

  Widget _buildControlToolbar(
    BuildContext context,
    bool isDark,
    AppSurfaces surfaces,
    LabFlowsheetMatrix matrix,
    List<LabResult> allResults,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // Search field
              Expanded(
                child: SizedBox(
                  height: 38,
                  child: TextField(
                    controller: _searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search analyte (e.g. Creatinine, Hb, K)...',
                      hintStyle: TextStyle(
                        fontSize: 13,
                        color: surfaces.mutedText,
                      ),
                      prefixIcon: const Icon(LucideIcons.search, size: 16),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              icon: const Icon(LucideIcons.x, size: 14),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      filled: true,
                      fillColor: isDark
                          ? const Color(0xFF0F172A)
                          : const Color(0xFFF8FAFC),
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
                    style: const TextStyle(fontSize: 13),
                    onChanged: (val) => setState(() => _searchQuery = val),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Abnormal Only filter toggle
              FilterChip(
                label: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.alertTriangle,
                      size: 14,
                      color: _abnormalOnly
                          ? Colors.white
                          : const Color(0xFFF59E0B),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Abnormal Only',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: _abnormalOnly
                            ? FontWeight.bold
                            : FontWeight.normal,
                        color: _abnormalOnly ? Colors.white : null,
                      ),
                    ),
                  ],
                ),
                selected: _abnormalOnly,
                color: AppChip.fill(context, selected: const Color(0xFFD97706), unselected: isDark
                    ? const Color(0xFF0F172A)
                    : const Color(0xFFFEF3C7)),
                checkmarkColor: Colors.white,
                onSelected: (val) => setState(() => _abnormalOnly = val),
              ),
              const SizedBox(width: 8),

              // Compare Graph button if analytes are selected
              if (_selectedComponents.isNotEmpty) ...[
                FilledButton.icon(
                  icon: const Icon(LucideIcons.lineChart, size: 14),
                  label: Text('Compare Graph (${_selectedComponents.length})'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onPressed: () => _openComparisonGraph(allResults),
                ),
                const SizedBox(width: 8),
              ],

              // Expand / Collapse all panels
              IconButton(
                tooltip: _collapsedPanels.isEmpty ? 'Collapse All' : 'Expand All',
                icon: Icon(
                  _collapsedPanels.isEmpty
                      ? LucideIcons.chevronsDownUp
                      : LucideIcons.chevronsUpDown,
                  size: 18,
                ),
                onPressed: () {
                  setState(() {
                    if (_collapsedPanels.isEmpty) {
                      _collapsedPanels.addAll(matrix.panels.map((p) => p.category));
                    } else {
                      _collapsedPanels.clear();
                    }
                  });
                },
              ),

              // Enter Outside Lab action
              if (_canEnterOutside) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  icon: const Icon(LucideIcons.filePlus2, size: 14),
                  label: const Text('Enter Outside Lab'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: _openEnterOutsideLabDialog,
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),

          // Time range filter segments
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: LabFlowsheetTimeRange.values.map((range) {
                final isSelected = _timeRange == range;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text(range.label),
                    labelStyle: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      color: isSelected ? Colors.white : null,
                    ),
                    selected: isSelected,
                    color: AppChip.fill(context, selected: AppTheme.action, unselected: isDark
                        ? const Color(0xFF0F172A)
                        : const Color(0xFFF1F5F9)),
                    onSelected: (val) {
                      if (val) setState(() => _timeRange = range);
                    },
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Empty State
  // ---------------------------------------------------------------------------

  Widget _buildEmptyState(
    BuildContext context,
    bool isDark,
    AppSurfaces surfaces,
    bool hasAnyDataInDb,
  ) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.flaskConical,
              size: 48,
              color: surfaces.mutedText.withValues(alpha: 0.5),
            ),
            const SizedBox(height: 16),
            Text(
              hasAnyDataInDb
                  ? 'No results match the current filters'
                  : 'No laboratory results recorded for this patient',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hasAnyDataInDb
                  ? 'Try clearing the search query or switching to "All Time".'
                  : 'Results will populate here automatically once reported.',
              style: TextStyle(fontSize: 13, color: surfaces.mutedText),
            ),
            if (_canEnterOutside) ...[
              const SizedBox(height: 16),
              FilledButton.icon(
                icon: const Icon(LucideIcons.filePlus2, size: 16),
                label: const Text('Enter Outside Lab Result'),
                onPressed: _openEnterOutsideLabDialog,
              ),
            ],
            if (hasAnyDataInDb) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(LucideIcons.filterX, size: 14),
                label: const Text('Reset Filters'),
                onPressed: () {
                  _searchCtrl.clear();
                  setState(() {
                    _searchQuery = '';
                    _abnormalOnly = false;
                    _timeRange = LabFlowsheetTimeRange.all;
                  });
                },
              ),
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Matrix Table Layout
  // ---------------------------------------------------------------------------

  Widget _buildMatrixTable(
    BuildContext context,
    bool isDark,
    AppSurfaces surfaces,
    LabFlowsheetMatrix matrix,
  ) {
    final dims = _FlowsheetDimensions.of(context);
    return Column(
      children: [
        // Frozen Header Row. It grows to its tallest column: an outside lab's
        // column carries a badge above its date and time.
        Container(
          constraints: BoxConstraints(minHeight: dims.headerHeight),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
            border: Border(
              bottom: BorderSide(
                color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                width: 1.5,
              ),
            ),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Frozen Top-Left Header: Test Name / Ref Range
                Container(
                  width: dims.rowHeaderWidth,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  alignment: Alignment.centerLeft,
                  decoration: BoxDecoration(
                    border: Border(
                      right: BorderSide(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.testTubes, size: 14),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Component (Analyte)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                        ),
                      ),
                      Text(
                        'Ref Range',
                        style: TextStyle(
                          fontSize: 11,
                          color: surfaces.mutedText,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),

                // Scrollable Top Header: Timestamps
                Expanded(
                  child: SingleChildScrollView(
                    controller: _headerHScrollCtrl,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: matrix.columns.map((col) {
                        final otherEncounter = col.isOtherEncounter
                            ? _encounterFor(col.encounterId)
                            : null;
                        final header = Container(
                          width: dims.colWidth,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: col.isOtherEncounter ? context.colors.fill : null,
                            border: Border(
                              right: BorderSide(
                                color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                              ),
                            ),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (col.isExternal || col.isOtherEncounter)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 2),
                                  child: Wrap(
                                    alignment: WrapAlignment.center,
                                    spacing: AppSpacing.xs,
                                    runSpacing: AppSpacing.xxs,
                                    children: [
                                      if (col.isExternal)
                                        AppBadge(
                                          label: 'EXT',
                                          color: context.colors.accent,
                                        ),
                                      if (col.isOtherEncounter)
                                        AppBadge(
                                          key: Key('lab-other-encounter-${col.actionId ?? col.timestamp.toIso8601String()}'),
                                          label: _encounterBadge(otherEncounter),
                                          color: context.colors.textMuted,
                                        ),
                                    ],
                                  ),
                                ),
                              Text(
                                col.formattedDate,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                col.formattedTime,
                                style: TextStyle(
                                  fontSize: 10,
                                  color: surfaces.mutedText,
                                ),
                              ),
                            ],
                          ),
                        );
                        if (!col.isOtherEncounter) return header;
                        return Tooltip(
                          message: 'From another encounter: ${_encounterLabel(otherEncounter)}',
                          child: header,
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),

        // Scrollable Body
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.vertical,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Frozen Left Rows (Analyte names & ref ranges)
                Container(
                  width: dims.rowHeaderWidth,
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF1E293B) : Colors.white,
                    border: Border(
                      right: BorderSide(
                        color: isDark ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
                      ),
                    ),
                  ),
                  child: Column(
                    children: matrix.panels.expand((panel) {
                      final isCollapsed = _collapsedPanels.contains(panel.category);
                      return [
                        _buildPanelSectionHeaderLeft(context, isDark, surfaces, dims, panel, isCollapsed),
                        if (!isCollapsed)
                          ...panel.rows.map((row) => _buildRowHeaderLeft(context, isDark, surfaces, dims, row)),
                      ];
                    }).toList(),
                  ),
                ),

                // Horizontally Scrollable Data Matrix Cells
                Expanded(
                  child: SingleChildScrollView(
                    controller: _bodyHScrollCtrl,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: matrix.columns.length * dims.colWidth,
                      child: Column(
                        children: matrix.panels.expand((panel) {
                          final isCollapsed = _collapsedPanels.contains(panel.category);
                          return [
                            _buildPanelSectionHeaderRight(context, isDark, dims, panel, isCollapsed, matrix.columns.length),
                            if (!isCollapsed)
                              ...panel.rows.map((row) => _buildRowCells(context, isDark, surfaces, dims, row, matrix.columns)),
                          ];
                        }).toList(),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Accordion Section Headers
  // ---------------------------------------------------------------------------

  Widget _buildPanelSectionHeaderLeft(
    BuildContext context,
    bool isDark,
    AppSurfaces surfaces,
    _FlowsheetDimensions dims,
    LabFlowsheetPanel panel,
    bool isCollapsed,
  ) {
    return InkWell(
      onTap: () {
        setState(() {
          if (isCollapsed) {
            _collapsedPanels.remove(panel.category);
          } else {
            _collapsedPanels.add(panel.category);
          }
        });
      },
      child: Container(
        height: dims.panelHeaderHeight,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
          border: Border(
            bottom: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
        ),
        child: Row(
          children: [
            Icon(
              isCollapsed ? LucideIcons.chevronRight : LucideIcons.chevronDown,
              size: 14,
              color: surfaces.mutedText,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                panel.title,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (panel.hasAbnormal)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: panel.hasCritical
                      ? const Color(0xFFEF4444)
                      : const Color(0xFFF59E0B),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${panel.abnormalCount} abn',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPanelSectionHeaderRight(
    BuildContext context,
    bool isDark,
    _FlowsheetDimensions dims,
    LabFlowsheetPanel panel,
    bool isCollapsed,
    int columnCount,
  ) {
    return InkWell(
      onTap: () {
        setState(() {
          if (isCollapsed) {
            _collapsedPanels.remove(panel.category);
          } else {
            _collapsedPanels.add(panel.category);
          }
        });
      },
      child: Container(
        height: dims.panelHeaderHeight,
        width: columnCount * dims.colWidth,
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF1F5F9),
          border: Border(
            bottom: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Row Headers (Left frozen column)
  // ---------------------------------------------------------------------------

  Widget _buildRowHeaderLeft(
    BuildContext context,
    bool isDark,
    AppSurfaces surfaces,
    _FlowsheetDimensions dims,
    LabFlowsheetRow row,
  ) {
    final isSelected = _selectedComponents.contains(row.componentCode);

    return Container(
      height: dims.rowHeight,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
          ),
        ),
      ),
      child: Row(
        children: [
          // Multi-analyte graph comparison checkbox
          SizedBox(
            width: 24,
            height: 24,
            child: Checkbox(
              value: isSelected,
              activeColor: const Color(0xFF7C3AED),
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: (val) {
                setState(() {
                  if (val == true) {
                    _selectedComponents.add(row.componentCode);
                  } else {
                    _selectedComponents.remove(row.componentCode);
                  }
                });
              },
            ),
          ),
          const SizedBox(width: 6),

          // Analyte name & unit
          Expanded(
            child: Tooltip(
              message: '${row.componentName} (${row.componentCode.toUpperCase()})',
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.componentName,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (row.unit != null && row.unit!.isNotEmpty)
                    Text(
                      row.unit!,
                      style: TextStyle(
                        fontSize: 10,
                        color: surfaces.mutedText,
                      ),
                      maxLines: 1,
                    ),
                ],
              ),
            ),
          ),

          // Reference range column
          Text(
            row.displayRefRange,
            style: TextStyle(
              fontSize: 10,
              color: surfaces.mutedText,
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Row Cells (Horizontally scrollable)
  // ---------------------------------------------------------------------------

  Widget _buildRowCells(
    BuildContext context,
    bool isDark,
    AppSurfaces surfaces,
    _FlowsheetDimensions dims,
    LabFlowsheetRow row,
    List<LabFlowsheetColumn> columns,
  ) {
    return Container(
      height: dims.rowHeight,
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        border: Border(
          bottom: BorderSide(
            color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
          ),
        ),
      ),
      child: Row(
        children: columns.map((col) {
          final cell = row.cells[col] ?? const LabFlowsheetCell();
          final built = _buildCell(context, isDark, surfaces, dims, row, col, cell);
          // A column from another encounter is shaded down its length, as
          // in its header.
          if (!col.isOtherEncounter) return built;
          return ColoredBox(color: context.colors.fill, child: built);
        }).toList(),
      ),
    );
  }

  Widget _buildCell(
    BuildContext context,
    bool isDark,
    AppSurfaces surfaces,
    _FlowsheetDimensions dims,
    LabFlowsheetRow row,
    LabFlowsheetColumn col,
    LabFlowsheetCell cell,
  ) {
    if (!cell.hasValue) {
      return Container(
        width: dims.colWidth,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
            ),
          ),
        ),
        child: Text(
          '—',
          style: TextStyle(
            color: surfaces.mutedText.withValues(alpha: 0.4),
            fontSize: 12,
          ),
        ),
      );
    }

    final res = cell.result!;
    final flag = res.flag;

    Color bgColor = Colors.transparent;
    Color textColor = isDark ? Colors.white : const Color(0xFF1E293B);
    Color borderColor = Colors.transparent;
    String badge = '';

    if (flag.isCritical) {
      // Critical Panic Value: Solid deep red background, white text
      bgColor = const Color(0xFFDC2626);
      textColor = Colors.white;
      badge = flag == LabResultFlag.criticalHigh ? ' [CH] !!' : ' [CL] !!';
    } else if (flag == LabResultFlag.high) {
      // High: Amber badge / subtle highlight
      bgColor = isDark ? const Color(0xFF78350F) : const Color(0xFFFEF3C7);
      textColor = isDark ? const Color(0xFFFDE68A) : const Color(0xFFB45309);
      borderColor = const Color(0xFFF59E0B).withValues(alpha: 0.5);
      badge = ' [H]';
    } else if (flag == LabResultFlag.low) {
      // Low: Blue badge / subtle highlight
      bgColor = isDark ? const Color(0xFF1E3A8A) : const Color(0xFFE0F2FE);
      textColor = isDark ? const Color(0xFF93C5FD) : const Color(0xFF0369A1);
      borderColor = const Color(0xFF38BDF8).withValues(alpha: 0.5);
      badge = ' [L]';
    }
    // Preliminary: it may still change.
    if (res.isPreliminary) badge = '$badge [P]';

    final cellBody = InkWell(
      onTap: () => _showCellDetailModal(row, col, res, cell.earlier),
      child: Container(
        width: dims.colWidth,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          border: Border(
            right: BorderSide(
              color: isDark ? const Color(0xFF334155) : const Color(0xFFF1F5F9),
            ),
          ),
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(6),
            border: Border.all(color: borderColor),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                cell.displayValue,
                style: TextStyle(
                  color: textColor,
                  fontSize: 12,
                  fontWeight: flag.isAbnormal ? FontWeight.bold : FontWeight.w500,
                ),
              ),
              if (badge.isNotEmpty)
                Text(
                  badge,
                  style: TextStyle(
                    color: textColor,
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              if (cell.isAmended) ...[
                const SizedBox(width: 3),
                Icon(
                  LucideIcons.pencilLine,
                  key: Key('lab-amended-${res.id}'),
                  size: 10,
                  color: textColor,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    if (!cell.isAmended) return cellBody;
    return Tooltip(
      message: 'Amended: was ${_valueWithUnit(cell.earlier.first)}',
      child: cellBody,
    );
  }

  /// "6.1 mmol/L", as a cell shows a value.
  String _valueWithUnit(LabResult r) {
    final value = LabFlowsheetCell(result: r).displayValue;
    final unit = r.unit?.trim() ?? '';
    return unit.isEmpty ? value : '$value $unit';
  }

  // ---------------------------------------------------------------------------
  // Cell Detail Dialog
  // ---------------------------------------------------------------------------

  void _showCellDetailModal(
    LabFlowsheetRow row,
    LabFlowsheetColumn col,
    LabResult res,
    List<LabResult> earlier,
  ) {
    final surfaces = AppSurfaces.of(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 580),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: res.flag.color.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(LucideIcons.flaskConical, color: res.flag.color, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            row.componentName,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'Code: ${res.componentCode.toUpperCase()}',
                            style: TextStyle(fontSize: 12, color: surfaces.mutedText),
                          ),
                        ],
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: res.flag.color,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        res.flagLabel,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 12),

                _detailRow('Result Value', '${res.numericValue ?? res.textValue} ${res.unit ?? ""}'),
                _detailRow('Reference Range', row.displayRefRange),
                _detailRow('Status', res.status.toUpperCase()),
                if (col.isOtherEncounter)
                  _detailRow(
                    'Encounter',
                    '${_encounterLabel(_encounterFor(col.encounterId))} (not this one)',
                  ),
                // An outside result was collected elsewhere and entered here
                // later: both times, never one under the other's name.
                if (res.isExternal) ...[
                  _detailRow('Source', 'Outside laboratory'),
                  if (res.externalFacility?.trim().isNotEmpty ?? false)
                    _detailRow('Performing Facility', res.externalFacility!.trim()),
                  _detailRow(
                    'Specimen Collected',
                    DateFormat('d MMM yyyy, HH:mm').format(res.externalCollectedAt ?? res.reportedAt),
                  ),
                  _detailRow('Entered', DateFormat('d MMM yyyy, HH:mm').format(res.createdAt)),
                ] else
                  _detailRow('Reported Timestamp', DateFormat('d MMM yyyy, HH:mm').format(res.reportedAt)),
                if (res.reportedBy != null && res.reportedBy!.isNotEmpty)
                  _detailRow('Reported By', res.reportedBy!),
                if (res.technicianNotes != null && res.technicianNotes!.trim().isNotEmpty)
                  _detailRow('Technician Notes', res.technicianNotes!.trim()),
                // What this value replaced, newest first.
                for (final (i, was) in earlier.indexed)
                  _detailRow(
                    i == 0 ? 'Amended, was' : 'Before that',
                    [
                      _valueWithUnit(was),
                      if (was.isPreliminary) 'preliminary',
                      DateFormat('d MMM yyyy, HH:mm').format(was.reportedAt),
                      if (was.reportedBy?.trim().isNotEmpty ?? false) 'by ${was.reportedBy!.trim()}',
                    ].join(' · '),
                  ),

                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(LucideIcons.trendingUp, size: 16),
                        label: const Text('View Historical Trend'),
                        onPressed: () {
                          Navigator.pop(ctx);
                          LabTrendSheet.show(
                            context,
                            patientId: widget.patient.id,
                            componentCode: res.componentCode,
                            componentName: row.componentName,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF64748B),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Multi-Analyte Comparison Graph Modal
  // ---------------------------------------------------------------------------

  void _openComparisonGraph(List<LabResult> allResults) {
    final selectedCodes = _selectedComponents.map((c) => c.toLowerCase()).toSet();
    final seriesMap = <String, List<LabResult>>{};

    for (final r in allResults) {
      final code = r.componentCode.toLowerCase();
      if (selectedCodes.contains(code) && r.numericValue != null) {
        seriesMap.putIfAbsent(code, () => []).add(r);
      }
    }

    for (final list in seriesMap.values) {
      list.sort((a, b) => a.reportedAt.compareTo(b.reportedAt));
    }

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 800),
      builder: (ctx) => _LabComparisonChartSheet(
        patientId: widget.patient.id,
        series: seriesMap,
        onClearSelection: () => setState(() => _selectedComponents.clear()),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Multi-Analyte Comparison Overlay Chart Sheet
// ---------------------------------------------------------------------------

class _LabComparisonChartSheet extends StatelessWidget {
  final String patientId;
  final Map<String, List<LabResult>> series;
  final VoidCallback onClearSelection;

  const _LabComparisonChartSheet({
    required this.patientId,
    required this.series,
    required this.onClearSelection,
  });

  static const List<Color> _palette = [
    Color(0xFF3B82F6), // Blue
    Color(0xFF10B981), // Emerald
    Color(0xFFF59E0B), // Amber
    Color(0xFFEC4899), // Pink
    Color(0xFF8B5CF6), // Purple
    Color(0xFF06B6D4), // Cyan
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaces = AppSurfaces.of(context);

    final seriesKeys = series.keys.toList();

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.lineChart, size: 20, color: Color(0xFF7C3AED)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Multi-Analyte Comparative Trend',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    onClearSelection();
                    Navigator.pop(context);
                  },
                  child: const Text('Clear All'),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Series Legend
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: seriesKeys.asMap().entries.map((entry) {
                final idx = entry.key;
                final code = entry.value;
                final color = _palette[idx % _palette.length];
                final results = series[code] ?? const [];
                final name = results.isNotEmpty ? results.first.componentName : code.toUpperCase();
                final unit = results.isNotEmpty && results.first.unit != null ? ' (${results.first.unit})' : '';

                return Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '$name$unit',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ],
                );
              }).toList(),
            ),
            const SizedBox(height: 16),

            // Chart area
            if (series.values.every((l) => l.isEmpty))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(
                    'No numeric values available for plotting selected analytes',
                    style: TextStyle(color: surfaces.mutedText),
                  ),
                ),
              )
            else
              SizedBox(
                height: 240,
                width: double.infinity,
                child: CustomPaint(
                  painter: _MultiTrendPainter(
                    series: series,
                    palette: _palette,
                    isDark: isDark,
                    lineColor: surfaces.border,
                    textColor: surfaces.mutedText,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _MultiTrendPainter extends CustomPainter {
  final Map<String, List<LabResult>> series;
  final List<Color> palette;
  final bool isDark;
  final Color lineColor;
  final Color textColor;

  _MultiTrendPainter({
    required this.series,
    required this.palette,
    required this.isDark,
    required this.lineColor,
    required this.textColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (series.isEmpty) return;

    // Collect all timestamps
    final allTimestamps = <DateTime>[];
    for (final list in series.values) {
      allTimestamps.addAll(list.map((r) => r.reportedAt));
    }
    if (allTimestamps.isEmpty) return;
    allTimestamps.sort();

    final minTime = allTimestamps.first.millisecondsSinceEpoch;
    final maxTime = allTimestamps.last.millisecondsSinceEpoch;
    final timeSpan = math.max(1, maxTime - minTime);

    final padLeft = 40.0;
    final padRight = 20.0;
    final padTop = 15.0;
    final padBottom = 30.0;

    final drawWidth = size.width - padLeft - padRight;
    final drawHeight = size.height - padTop - padBottom;

    // Draw baseline grid
    final gridPaint = Paint()
      ..color = lineColor
      ..strokeWidth = 1.0;

    canvas.drawLine(
      Offset(padLeft, size.height - padBottom),
      Offset(size.width - padRight, size.height - padBottom),
      gridPaint,
    );

    // Plot each series normalized within its own min/max range
    final seriesKeys = series.keys.toList();
    for (int sIdx = 0; sIdx < seriesKeys.length; sIdx++) {
      final code = seriesKeys[sIdx];
      final items = series[code] ?? const [];
      if (items.isEmpty) continue;

      final color = palette[sIdx % palette.length];
      final linePaint = Paint()
        ..color = color
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke;

      final dotPaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;

      final minVal = items.map((r) => r.numericValue!).reduce(math.min);
      final maxVal = items.map((r) => r.numericValue!).reduce(math.max);
      final valSpan = math.max(0.001, maxVal - minVal);

      final points = <Offset>[];
      for (final r in items) {
        final t = r.reportedAt.millisecondsSinceEpoch;
        final xNorm = timeSpan == 0 ? 0.5 : (t - minTime) / timeSpan;
        final yNorm = (r.numericValue! - minVal) / valSpan;

        final px = padLeft + xNorm * drawWidth;
        final py = (padTop + drawHeight) - (yNorm * (drawHeight - 20) + 10);
        points.add(Offset(px, py));
      }

      // Draw lines
      if (points.length > 1) {
        final path = Path()..moveTo(points.first.dx, points.first.dy);
        for (int i = 1; i < points.length; i++) {
          path.lineTo(points[i].dx, points[i].dy);
        }
        canvas.drawPath(path, linePaint);
      }

      // Draw point markers
      for (final pt in points) {
        canvas.drawCircle(pt, 4.0, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MultiTrendPainter oldDelegate) => true;
}

/// The sizes the flowsheet's frozen analyte column, its timestamp header and
/// the scrolled result grid must agree on, grown with the user's text size so
/// the text inside them fits. Computed once per build and passed down, so the
/// frozen column and the grid stay lined up.
class _FlowsheetDimensions {
  const _FlowsheetDimensions({
    required this.colWidth,
    required this.rowHeaderWidth,
    required this.rowHeight,
    required this.panelHeaderHeight,
    required this.headerHeight,
  });

  factory _FlowsheetDimensions.of(BuildContext context) {
    double s(double logical) => AppDimensions.scaled(context, logical);
    return _FlowsheetDimensions(
      colWidth: s(115),
      rowHeaderWidth: s(260),
      rowHeight: s(44),
      panelHeaderHeight: s(36),
      headerHeight: s(56),
    );
  }

  /// One result column (one collection time).
  final double colWidth;

  /// The frozen analyte name and reference range column.
  final double rowHeaderWidth;

  /// One analyte's row, in the frozen column and in the grid.
  final double rowHeight;

  /// A panel's collapsible section header.
  final double panelHeaderHeight;

  /// The frozen header row of timestamps.
  final double headerHeight;
}
