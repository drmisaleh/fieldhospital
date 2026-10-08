import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

/// Below this many logical pixels per text-size step, two form fields stop
/// sharing a row and stack: each keeps room for about 180px of label.
const double _pairMinWidth = 360;

/// Settings panel for the Laboratory Test & Diagnostic Catalog.
/// Allows staff to view orderable tests, subcategories, active/send-out routing,
/// and parameters with their normal ranges and units. Adding and editing tests
/// needs `manage_lab_catalog`, the same permission the table policies check,
/// so the button appears exactly when the server would accept the write.
///
/// The list is the site's own catalogue. Until it has loaded the panel says
/// so, rather than showing the built-in list in its place; and when the
/// database could only serve the built-in list
/// ([DatabaseService.labCatalogFallbackReason]), a banner says so and nothing
/// can be edited, since an edit would be made to a list the site does not run.
class LabCatalogPanel extends StatefulWidget {
  const LabCatalogPanel({super.key});

  @override
  State<LabCatalogPanel> createState() => _LabCatalogPanelState();
}

class _LabCatalogPanelState extends State<LabCatalogPanel> {
  final _searchCtrl = TextEditingController();
  String _categoryFilter = 'all';
  String _locationFilter = 'all';
  bool _showInactive = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _matches(LabTest test, String q) {
    if (_categoryFilter != 'all' && test.category.toLowerCase() != _categoryFilter.toLowerCase()) {
      return false;
    }
    if (_locationFilter == 'in_house' && !test.processingLocation.isInHouse) {
      return false;
    }
    if (_locationFilter == 'send_out' && !test.processingLocation.isSendOut) {
      return false;
    }
    if (!_showInactive && !test.isActive) {
      return false;
    }

    if (q.isEmpty) return true;
    final query = q.toLowerCase();
    if (test.name.toLowerCase().contains(query)) return true;
    if (test.code.toLowerCase().contains(query)) return true;
    if (test.category.toLowerCase().contains(query)) return true;
    if (test.subcategory?.toLowerCase().contains(query) ?? false) return true;
    if (test.specimenType.toLowerCase().contains(query)) return true;

    // Check if any component parameter matches the query (e.g. search "Hb" finds CBC!)
    for (final c in test.components) {
      if (c.name.toLowerCase().contains(query) || c.code.toLowerCase().contains(query)) {
        return true;
      }
    }

    return false;
  }

  /// Why the database served the built-in list instead of the site's, or
  /// null when the list is the site's own.
  static String? _fallbackReason() => Get.isRegistered<DatabaseService>()
      ? Get.find<DatabaseService>().labCatalogFallbackReason
      : null;

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final mayManage = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.manageLabCatalog);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth / AppDimensions.textFactor(context) < AppBreakpoints.compact;
        return AppCard(
          padding: compact ? AppInsets.pageCompact : AppInsets.page,
          child: Obx(() {
            // The catalog stream's first value is the database's answer;
            // until it arrives the list is empty and still loading.
            final catalog = patientCtrl.labCatalog.toList();
            final loading = catalog.isEmpty;
            final fallback = loading ? null : _fallbackReason();
            final canEdit = mayManage && fallback == null;

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, compact: compact, canEdit: canEdit),
                const Divider(height: AppSpacing.xxl),
                if (fallback != null) ...[
                  _CatalogFallbackBanner(reason: fallback),
                  const SizedBox(height: AppSpacing.lg),
                ],
                _toolbar(context, catalog, compact: compact),
                const SizedBox(height: AppSpacing.lg),
                if (loading)
                  const AppLoadingState(message: 'Loading the laboratory catalog…')
                else
                  _list(context, catalog, canEdit: canEdit),
              ],
            );
          }),
        );
      },
    );
  }

  Widget _header(BuildContext context, {required bool compact, required bool canEdit}) {
    const title = 'Laboratory Test & Diagnostic Catalog';
    const subtitle = 'The orderable tests, panels, and parameters available in-house or referred outside. '
        'Displays normal ranges, units, and panic thresholds.';
    final add = canEdit
        ? FilledButton.icon(
            icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
            label: const Text('Add Lab Test'),
            onPressed: () => _showEditDialog(context, null),
          )
        : null;
    // Beside the title when there is room; under it on a narrow view or at
    // a large text size, so the title is not squeezed.
    if (add == null || !compact) {
      return AppSectionHeader(
        title: title,
        subtitle: subtitle,
        icon: LucideIcons.flaskConical,
        tintTitle: false,
        trailing: add,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const AppSectionHeader(
          title: title,
          subtitle: subtitle,
          icon: LucideIcons.flaskConical,
          tintTitle: false,
        ),
        const SizedBox(height: AppSpacing.md),
        add,
      ],
    );
  }

  Widget _toolbar(BuildContext context, List<LabTest> catalog, {required bool compact}) {
    final categories = LabTestCategories.withExtras(catalog.map((t) => t.category));
    // On a narrow view, or at a large text size, each filter takes the full
    // width, so a long category name does not push it off the edge.
    Widget filter(DropdownButton<String> button) =>
        compact ? SizedBox(width: double.infinity, child: button) : button;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(
          controller: _searchCtrl,
          hintText: 'Search test, analyte (Hb, WBC…)',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.md,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            filter(DropdownButton<String>(
              key: const Key('lab-catalog-category-filter'),
              value: _categoryFilter,
              underline: const SizedBox(),
              isDense: true,
              isExpanded: compact,
              items: [
                const DropdownMenuItem(value: 'all', child: Text('All Categories')),
                for (final c in categories) DropdownMenuItem(value: c.toLowerCase(), child: Text(c)),
              ],
              onChanged: (v) => setState(() => _categoryFilter = v ?? 'all'),
            )),
            filter(DropdownButton<String>(
              value: _locationFilter,
              underline: const SizedBox(),
              isDense: true,
              isExpanded: compact,
              items: const [
                DropdownMenuItem(value: 'all', child: Text('All Locations')),
                DropdownMenuItem(value: 'in_house', child: Text('In-House Only')),
                DropdownMenuItem(value: 'send_out', child: Text('Send-Out Only')),
              ],
              onChanged: (v) => setState(() => _locationFilter = v ?? 'all'),
            )),
            InkWell(
              onTap: () => setState(() => _showInactive = !_showInactive),
              borderRadius: AppRadius.buttonAll,
              child: Padding(
                padding: const EdgeInsets.only(right: AppSpacing.sm),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Checkbox(
                      value: _showInactive,
                      onChanged: (v) => setState(() => _showInactive = v ?? false),
                      visualDensity: VisualDensity.compact,
                    ),
                    Flexible(child: Text('Show inactive', style: context.text.bodySmall)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _list(BuildContext context, List<LabTest> catalog, {required bool canEdit}) {
    final query = _searchCtrl.text.trim();
    final filtered = catalog.where((t) => _matches(t, query)).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

    if (filtered.isEmpty) {
      return AppEmptyState(
        icon: LucideIcons.flaskConical,
        title: query.isEmpty ? 'No lab tests found.' : 'No tests matching "$query".',
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: filtered.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.lg),
      itemBuilder: (context, idx) => _buildTestCard(context, filtered[idx], canEdit),
    );
  }

  Widget _buildTestCard(BuildContext context, LabTest test, bool canEdit) {
    final colors = context.colors;
    return AppInset(
      padding: AppInsets.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: Name, Code, Badges, Routing
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xsPlus,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(test.name, style: context.text.cardTitle),
                    AppBadge(label: test.code, color: colors.accent),
                    // Location Badge
                    if (test.isSendOut)
                      AppBadge(
                        icon: LucideIcons.truck,
                        label: test.sendOutFacility != null && test.sendOutFacility!.isNotEmpty
                            ? 'Send-Out (${test.sendOutFacility})'
                            : 'Send-Out (External Lab)',
                        color: colors.warningStrong,
                        outlined: true,
                      )
                    else
                      AppBadge(
                        icon: LucideIcons.building,
                        label: 'In-House',
                        color: colors.success,
                        outlined: true,
                      ),
                    // Status Badge
                    if (test.isActive)
                      AppBadge(label: 'Active', color: colors.success)
                    else
                      AppBadge.neutral(context, 'Inactive'),
                  ],
                ),
              ),
              if (canEdit)
                IconButton(
                  icon: const Icon(LucideIcons.edit, size: AppDimensions.iconSm),
                  tooltip: 'Edit Test',
                  onPressed: () => _showEditDialog(context, test),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),

          // Metadata line: Category, Subcategory, Specimen, Turnaround
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.xsPlus,
            children: [
              _metadataItem(
                context,
                LucideIcons.folder,
                '${test.category}${test.subcategory != null ? " › ${test.subcategory}" : ""}',
              ),
              _metadataItem(context, LucideIcons.testTube, test.specimenType),
              _metadataItem(context, LucideIcons.clock, 'Turnaround: ${test.turnaroundHours}h'),
              if (test.instructions != null && test.instructions!.isNotEmpty)
                _metadataItem(context, LucideIcons.info, test.instructions!),
            ],
          ),

          if (test.components.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            _ComponentsTable(test: test),
          ],
        ],
      ),
    );
  }

  Widget _metadataItem(BuildContext context, IconData icon, String label) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: AppDimensions.iconXs, color: colors.textMuted),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(label, style: context.text.bodySmall.copyWith(color: colors.textMuted)),
        ),
      ],
    );
  }

  Future<void> _showEditDialog(BuildContext context, LabTest? existing) async {
    final patientCtrl = Get.find<PatientController>();
    final result = await showAppDialog<LabTest>(
      context: context,
      builder: (_) => LabTestEditDialog(
        existing: existing,
        categories: LabTestCategories.withExtras([
          ...patientCtrl.labCatalog.map((t) => t.category),
          if (existing != null) existing.category,
        ]),
      ),
    );
    if (result == null) return;
    await patientCtrl.saveLabTest(result);
  }
}

/// Says the list below is the built-in one, because the site's catalogue
/// could not be read, and why.
class _CatalogFallbackBanner extends StatelessWidget {
  const _CatalogFallbackBanner({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      key: const Key('lab-catalog-fallback-banner'),
      padding: AppInsets.cardDense,
      decoration: BoxDecoration(
        color: AppColors.tint(colors.warning),
        borderRadius: AppRadius.insetAll,
        border: Border.all(color: AppColors.tintBorder(colors.warning)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(LucideIcons.triangleAlert, size: AppDimensions.iconMd, color: colors.warningStrong),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("This site's laboratory catalogue could not be read", style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'The built-in test list is shown for reference only. It is not the '
                  'list this laboratory runs, and it cannot be edited here.',
                  style: context.text.body,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(reason, style: context.text.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A test's parameters with their units, ranges and critical limits: a table
/// where there is room for its four columns at the user's text size, and one
/// block per parameter where there is not.
class _ComponentsTable extends StatelessWidget {
  const _ComponentsTable({required this.test});

  final LabTest test;

  static const _cellPadding = EdgeInsets.symmetric(horizontal: AppSpacing.sm, vertical: AppSpacing.sm);
  static const _firstCellPadding = EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm);
  static const _radius = BorderRadius.all(Radius.circular(AppRadius.md));

  Widget _name(BuildContext context, LabTestComponent comp) => Text.rich(
        TextSpan(
          text: comp.name,
          style: context.text.tableCell.copyWith(
            fontWeight: FontWeight.w600,
            color: context.colors.textPrimary,
          ),
          children: [
            const TextSpan(text: ' '),
            TextSpan(text: '(${comp.code})', style: context.text.clinicalMeta),
          ],
        ),
      );

  Widget _unit(BuildContext context, LabTestComponent comp) =>
      Text(comp.unit ?? '-', style: context.text.tableCell);

  Widget _range(BuildContext context, LabTestComponent comp) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(comp.displayRefRange, style: context.text.tableCell),
          if (comp.refMaleLow != null || comp.refFemaleLow != null)
            Text(
              '♂ ${comp.refMaleLow ?? "-"}-${comp.refMaleHigh ?? "-"} | ♀ ${comp.refFemaleLow ?? "-"}-${comp.refFemaleHigh ?? "-"}',
              style: context.text.clinicalMeta,
            ),
          if (comp.ranges.isNotEmpty)
            Text(
              '${comp.ranges.length} age band${comp.ranges.length == 1 ? '' : 's'}: '
              '${comp.ranges.map((r) => '${r.label} ${r.displayRange}').join('; ')}',
              style: context.text.clinicalMeta,
            ),
        ],
      );

  Widget _critical(BuildContext context, LabTestComponent comp) {
    final colors = context.colors;
    if (comp.criticalLow == null && comp.criticalHigh == null) {
      return Text('-', style: context.text.tableCell.copyWith(color: colors.textFaint));
    }
    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: [
        if (comp.criticalLow != null)
          AppBadge(label: '< ${comp.criticalLow} ${comp.unit ?? ""}', color: colors.dangerStrong),
        if (comp.criticalHigh != null)
          AppBadge(label: '> ${comp.criticalHigh} ${comp.unit ?? ""}', color: colors.dangerStrong),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth / AppDimensions.textFactor(context) < AppBreakpoints.compact;
        return DecoratedBox(
          decoration: BoxDecoration(
            color: colors.card,
            borderRadius: _radius,
            border: Border.all(color: colors.border),
          ),
          child: ClipRRect(
            borderRadius: _radius,
            child: stacked ? _blocks(context) : _table(context),
          ),
        );
      },
    );
  }

  Widget _blocks(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < test.components.length; i++) ...[
          if (i > 0) Divider(height: 1, color: colors.border),
          Padding(
            padding: AppInsets.cardDense,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _name(context, test.components[i]),
                const SizedBox(height: AppSpacing.xs),
                AppDetailRow.custom(label: 'Unit', valueWidget: _unit(context, test.components[i])),
                const SizedBox(height: AppSpacing.xxs),
                AppDetailRow.custom(label: 'Normal Range', valueWidget: _range(context, test.components[i])),
                const SizedBox(height: AppSpacing.xxs),
                AppDetailRow.custom(
                  label: 'Critical Limits',
                  valueWidget: _critical(context, test.components[i]),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _table(BuildContext context) {
    final colors = context.colors;
    Widget header(String text, {bool first = false}) => Padding(
          padding: first ? _firstCellPadding : _cellPadding,
          child: Text(text, style: context.text.tableHeader),
        );
    return Table(
      columnWidths: const {
        0: FlexColumnWidth(2.2), // Analyte Name
        1: FlexColumnWidth(1.2), // Unit
        2: FlexColumnWidth(2.5), // Normal Range
        3: FlexColumnWidth(2.0), // Panic Limits
      },
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        TableRow(
          decoration: BoxDecoration(color: colors.fill),
          children: [
            header('Parameter / Analyte', first: true),
            header('Unit'),
            header('Normal Range'),
            header('Critical Limits'),
          ],
        ),
        for (final comp in test.components)
          TableRow(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: colors.border)),
            ),
            children: [
              Padding(padding: _firstCellPadding, child: _name(context, comp)),
              Padding(padding: _cellPadding, child: _unit(context, comp)),
              Padding(padding: _cellPadding, child: _range(context, comp)),
              Padding(padding: _cellPadding, child: _critical(context, comp)),
            ],
          ),
      ],
    );
  }
}

/// Two form fields side by side, or one above the other when the dialog is
/// too narrow for both at the user's text size.
class _FieldPair extends StatelessWidget {
  const _FieldPair({
    required this.first,
    required this.second,
    this.firstFlex = 1,
    this.secondFlex = 1,
  });

  final Widget first;
  final Widget second;
  final int firstFlex;
  final int secondFlex;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth / AppDimensions.textFactor(context) < _pairMinWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: AppSpacing.field), second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: firstFlex, child: first),
            const SizedBox(width: AppSpacing.md),
            Expanded(flex: secondFlex, child: second),
          ],
        );
      },
    );
  }
}

/// One entry of an editor's list (a parameter, an age band): its title, a
/// line of detail that wraps and is never cut, and its buttons - beside it
/// when there is room, under it when there is not.
class _EntryRow extends StatelessWidget {
  const _EntryRow({super.key, required this.title, required this.detail, required this.actions});

  final String title;
  final String detail;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: context.text.cardTitle),
        const SizedBox(height: AppSpacing.xxs),
        Text(detail, style: context.text.clinicalMeta),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth / AppDimensions.textFactor(context) < AppDimensions.dialogSmall) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                text,
                Wrap(alignment: WrapAlignment.end, children: actions),
              ],
            );
          }
          return Row(
            children: [
              Expanded(child: text),
              ...actions,
            ],
          );
        },
      ),
    );
  }
}

/// A sub-heading inside an editor, with an optional button at its end.
class _EditorSectionLabel extends StatelessWidget {
  const _EditorSectionLabel(this.text, {this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final label = Text(text, style: context.text.label.copyWith(color: context.colors.textPrimary));
    if (action == null) return label;
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      children: [label, action!],
    );
  }
}

/// Adds or edits one catalog test: its identity, routing, and the parameters
/// (analytes) it reports. Pops with the [LabTest] to save, or null.
class LabTestEditDialog extends StatefulWidget {
  const LabTestEditDialog({super.key, this.existing, required this.categories});

  final LabTest? existing;
  final List<String> categories;

  @override
  State<LabTestEditDialog> createState() => _LabTestEditDialogState();
}

class _LabTestEditDialogState extends State<LabTestEditDialog> {
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _subcategory;
  late final TextEditingController _specimen;
  late final TextEditingController _facility;
  late final TextEditingController _turnaround;
  late final TextEditingController _instructions;
  late String _category;
  late bool _isActive;
  late LabProcessingType _location;
  late List<LabTestComponent> _components;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _code = TextEditingController(text: e?.code ?? '');
    _name = TextEditingController(text: e?.name ?? '');
    _subcategory = TextEditingController(text: e?.subcategory ?? '');
    _specimen = TextEditingController(text: e?.specimenType ?? 'EDTA Whole Blood');
    _facility = TextEditingController(text: e?.sendOutFacility ?? '');
    _turnaround = TextEditingController(text: (e?.turnaroundHours ?? 2).toString());
    _instructions = TextEditingController(text: e?.instructions ?? '');
    _category = e?.category ?? widget.categories.first;
    if (!widget.categories.contains(_category)) _category = widget.categories.first;
    _isActive = e?.isActive ?? true;
    _location = e?.processingLocation ?? LabProcessingType.inHouse;
    _components = [...?e?.components]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  @override
  void dispose() {
    for (final c in [_code, _name, _subcategory, _specimen, _facility, _turnaround, _instructions]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _editComponent(LabTestComponent? existing, int? index) async {
    final result = await showAppDialog<LabTestComponent>(
      context: context,
      builder: (_) => LabComponentEditDialog(
        existing: existing,
        takenCodes: {
          for (var i = 0; i < _components.length; i++)
            if (i != index) _components[i].code.toLowerCase(),
        },
      ),
    );
    if (result == null) return;
    setState(() {
      if (index == null) {
        _components.add(result);
      } else {
        _components[index] = result;
      }
    });
  }

  void _move(int index, int delta) {
    final to = index + delta;
    if (to < 0 || to >= _components.length) return;
    setState(() {
      final c = _components.removeAt(index);
      _components.insert(to, c);
    });
  }

  void _save() {
    final name = _name.text.trim();
    final code = _code.text.trim();
    if (name.isEmpty || code.isEmpty) {
      setState(() => _error = 'A test needs a name and a code.');
      return;
    }
    if (_location.isSendOut && _facility.text.trim().isEmpty) {
      setState(() => _error = 'A send-out test needs a destination facility.');
      return;
    }
    final e = widget.existing;
    var order = 0;
    Navigator.of(context).pop(LabTest(
      id: e?.id ?? '',
      code: code,
      name: name,
      category: _category,
      subcategory: _subcategory.text.trim().isEmpty ? null : _subcategory.text.trim(),
      specimenType: _specimen.text.trim().isEmpty ? 'Blood (EDTA)' : _specimen.text.trim(),
      isActive: _isActive,
      processingLocation: _location,
      sendOutFacility: _location.isSendOut ? _facility.text.trim() : null,
      turnaroundHours: int.tryParse(_turnaround.text.trim()) ?? 2,
      isPanel: _components.length > 1,
      sortOrder: e?.sortOrder ?? 0,
      instructions: _instructions.text.trim().isEmpty ? null : _instructions.text.trim(),
      components: [
        for (final c in _components)
          c.copyWith(labTestId: e?.id ?? '', sortOrder: order++),
      ],
    ));
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
      );

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return AppDialog(
      title: existing == null ? 'Add Laboratory Test' : 'Edit ${existing.name}',
      icon: LucideIcons.flaskConical,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('lt-save'),
          onPressed: _save,
          child: const Text('Save Test'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FieldPair(
            firstFlex: 2,
            first: TextField(
              key: const Key('lt-name'),
              controller: _name,
              decoration: _dec('Test / Panel Name *', hint: 'e.g. Complete Blood Count'),
            ),
            second: TextField(
              key: const Key('lt-code'),
              controller: _code,
              decoration: _dec('Code *', hint: 'e.g. CBC'),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          _FieldPair(
            first: DropdownButtonFormField<String>(
              key: const Key('lt-category'),
              isExpanded: true,
              initialValue: _category,
              decoration: _dec('Category *'),
              items: [
                for (final c in widget.categories) DropdownMenuItem(value: c, child: Text(c)),
              ],
              onChanged: (v) => setState(() => _category = v ?? _category),
            ),
            second: TextField(
              controller: _subcategory,
              decoration: _dec('Subcategory', hint: 'CBC, Liver…'),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          _FieldPair(
            first: TextField(
              controller: _specimen,
              decoration: _dec('Specimen Type', hint: 'EDTA Blood, Serum…'),
            ),
            second: TextField(
              controller: _turnaround,
              keyboardType: TextInputType.number,
              decoration: _dec('Turnaround (Hours)'),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          const _EditorSectionLabel('Processing Location & Routing'),
          const SizedBox(height: AppSpacing.xsPlus),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppTabBar<LabProcessingType>(
              selectedValue: _location,
              items: const [
                AppTabItem(
                  value: LabProcessingType.inHouse,
                  label: 'In-House',
                  icon: LucideIcons.building,
                ),
                AppTabItem(
                  value: LabProcessingType.sendOut,
                  label: 'Send-Out',
                  icon: LucideIcons.truck,
                ),
                AppTabItem(
                  value: LabProcessingType.pointOfCare,
                  label: 'Point of Care',
                  icon: LucideIcons.activity,
                ),
              ],
              onSelected: (val) => setState(() => _location = val),
            ),
          ),
          if (_location.isSendOut) ...[
            const SizedBox(height: AppSpacing.field),
            TextField(
              controller: _facility,
              decoration: _dec(
                'Destination Facility / Reference Lab',
                hint: 'e.g. Regional Reference Hospital',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.field),
          TextField(
            controller: _instructions,
            decoration: _dec('Clinical Instructions', hint: 'e.g. Fasting 8h, Keep on ice'),
          ),
          const SizedBox(height: AppSpacing.field),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Active (offered in ordering menus)'),
            value: _isActive,
            onChanged: (val) => setState(() => _isActive = val),
          ),
          const Divider(height: AppSpacing.xl),
          _EditorSectionLabel(
            'Parameters / Analytes',
            action: TextButton.icon(
              key: const Key('lt-add-parameter'),
              icon: const Icon(LucideIcons.plus, size: AppDimensions.iconXs),
              label: const Text('Add parameter'),
              onPressed: () => _editComponent(null, null),
            ),
          ),
          if (_components.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Text(
                'No parameters yet. A test with none takes a single free-text '
                'result; add one per value the laboratory reports.',
                style: context.text.helper,
              ),
            )
          else
            for (var i = 0; i < _components.length; i++) _componentRow(i, _components[i]),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, style: context.text.error),
          ],
        ],
      ),
    );
  }

  Widget _componentRow(int i, LabTestComponent c) {
    final range = c.resultType == LabResultTypes.select
        ? c.options.join(' / ')
        : c.resultType == LabResultTypes.text
            ? (c.refRangeText ?? 'free text')
            : c.displayRefRange;
    final critical = [
      if (c.criticalLow != null) '< ${c.criticalLow}',
      if (c.criticalHigh != null) '> ${c.criticalHigh}',
    ].join(', ');
    return _EntryRow(
      key: Key('lt-parameter-${c.code}'),
      title: '${c.name}  (${c.code})',
      detail: [
        if (c.unit != null && c.unit!.isNotEmpty) c.unit!,
        range,
        if (critical.isNotEmpty) 'critical $critical',
      ].join(' · '),
      actions: [
        IconButton(
          icon: const Icon(LucideIcons.chevronUp, size: AppDimensions.iconSm),
          tooltip: 'Move up',
          onPressed: i == 0 ? null : () => _move(i, -1),
        ),
        IconButton(
          icon: const Icon(LucideIcons.chevronDown, size: AppDimensions.iconSm),
          tooltip: 'Move down',
          onPressed: i == _components.length - 1 ? null : () => _move(i, 1),
        ),
        IconButton(
          icon: const Icon(LucideIcons.edit, size: AppDimensions.iconSm),
          tooltip: 'Edit parameter',
          onPressed: () => _editComponent(c, i),
        ),
        IconButton(
          icon: const Icon(LucideIcons.trash2, size: AppDimensions.iconSm),
          tooltip: 'Remove parameter',
          onPressed: () => setState(() => _components.removeAt(i)),
        ),
      ],
    );
  }
}

/// Adds or edits one parameter of a test: its code, unit, how it is
/// entered, and the ranges a value is flagged against. Pops with the
/// [LabTestComponent], or null.
class LabComponentEditDialog extends StatefulWidget {
  const LabComponentEditDialog({super.key, this.existing, this.takenCodes = const {}});

  final LabTestComponent? existing;

  /// Lower-cased codes already used by the test's other parameters.
  final Set<String> takenCodes;

  @override
  State<LabComponentEditDialog> createState() => _LabComponentEditDialogState();
}

class _LabComponentEditDialogState extends State<LabComponentEditDialog> {
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _unit;
  late final TextEditingController _low;
  late final TextEditingController _high;
  late final TextEditingController _maleLow;
  late final TextEditingController _maleHigh;
  late final TextEditingController _femaleLow;
  late final TextEditingController _femaleHigh;
  late final TextEditingController _criticalLow;
  late final TextEditingController _criticalHigh;
  late final TextEditingController _refText;
  late final TextEditingController _options;
  late final TextEditingController _abnormal;
  late final TextEditingController _critical;
  late final TextEditingController _decimals;
  late String _resultType;
  late bool _required;
  late List<LabReferenceRange> _ranges;
  String? _error;

  static String _num(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _code = TextEditingController(text: e?.code ?? '');
    _name = TextEditingController(text: e?.name ?? '');
    _unit = TextEditingController(text: e?.unit ?? '');
    _low = TextEditingController(text: _num(e?.refRangeLow));
    _high = TextEditingController(text: _num(e?.refRangeHigh));
    _maleLow = TextEditingController(text: _num(e?.refMaleLow));
    _maleHigh = TextEditingController(text: _num(e?.refMaleHigh));
    _femaleLow = TextEditingController(text: _num(e?.refFemaleLow));
    _femaleHigh = TextEditingController(text: _num(e?.refFemaleHigh));
    _criticalLow = TextEditingController(text: _num(e?.criticalLow));
    _criticalHigh = TextEditingController(text: _num(e?.criticalHigh));
    _refText = TextEditingController(text: e?.refRangeText ?? '');
    _options = TextEditingController(text: e?.options.join(', ') ?? '');
    _abnormal = TextEditingController(text: e?.abnormalOptions.join(', ') ?? '');
    _critical = TextEditingController(text: e?.criticalOptions.join(', ') ?? '');
    _decimals = TextEditingController(text: (e?.decimalPlaces ?? 1).toString());
    _resultType = e?.resultType ?? LabResultTypes.numeric;
    if (!LabResultTypes.all.contains(_resultType)) _resultType = LabResultTypes.numeric;
    _required = e?.isRequired ?? true;
    _ranges = [...?e?.ranges]..sort((a, b) => a.minAgeDays.compareTo(b.minAgeDays));
  }

  Future<void> _editRange(LabReferenceRange? existing, int? index) async {
    final result = await showAppDialog<LabReferenceRange>(
      context: context,
      builder: (_) => LabRangeEditDialog(existing: existing, unit: _unit.text.trim()),
    );
    if (result == null) return;
    setState(() {
      if (index == null) {
        _ranges.add(result);
      } else {
        _ranges[index] = result;
      }
      _ranges.sort((a, b) => a.minAgeDays.compareTo(b.minAgeDays));
    });
  }

  @override
  void dispose() {
    for (final c in [
      _code, _name, _unit, _low, _high, _maleLow, _maleHigh, _femaleLow,
      _femaleHigh, _criticalLow, _criticalHigh, _refText, _options, _abnormal, _critical, _decimals,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _parse(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : double.tryParse(t);
  }

  void _save() {
    final code = _code.text.trim().toLowerCase();
    final name = _name.text.trim();
    if (code.isEmpty || name.isEmpty) {
      setState(() => _error = 'A parameter needs a name and a code.');
      return;
    }
    if (widget.takenCodes.contains(code)) {
      setState(() => _error = 'Code $code is already used by another parameter of this test.');
      return;
    }
    final numeric = _resultType == LabResultTypes.numeric;
    if (numeric) {
      for (final c in [_low, _high, _maleLow, _maleHigh, _femaleLow, _femaleHigh, _criticalLow, _criticalHigh]) {
        if (c.text.trim().isNotEmpty && double.tryParse(c.text.trim()) == null) {
          setState(() => _error = 'Ranges must be numbers.');
          return;
        }
      }
      final low = _parse(_low), high = _parse(_high);
      if (low != null && high != null && low > high) {
        setState(() => _error = 'The low end of the range is above the high end.');
        return;
      }
    }
    final options = [
      for (final o in _options.text.split(RegExp(r'[,\n]')))
        if (o.trim().isNotEmpty) o.trim(),
    ];
    if (_resultType == LabResultTypes.select && options.length < 2) {
      setState(() => _error = 'A choice needs at least two options, separated by commas.');
      return;
    }
    // Which answers are abnormal, and which critical: the server flags by
    // them (evaluate_lab_flag), and a critical one raises the alert.
    List<String> answers(TextEditingController c) => [
          for (final o in c.text.split(RegExp(r'[,\n]')))
            if (o.trim().isNotEmpty) o.trim(),
        ];
    final abnormal = answers(_abnormal), critical = answers(_critical);
    if (_resultType == LabResultTypes.select) {
      final unknown = [...abnormal, ...critical].where((a) => !options.contains(a)).toList();
      if (unknown.isNotEmpty) {
        setState(() => _error = 'Abnormal and critical answers must be among the options: '
            '${unknown.join(', ')} is not.');
        return;
      }
      if (abnormal.any(critical.contains)) {
        setState(() => _error = 'An answer is either abnormal or critical, not both.');
        return;
      }
    }
    final e = widget.existing;
    Navigator.of(context).pop(LabTestComponent(
      id: e?.id ?? '',
      labTestId: e?.labTestId ?? '',
      code: code,
      name: name,
      unit: _unit.text.trim().isEmpty ? null : _unit.text.trim(),
      refRangeLow: numeric ? _parse(_low) : null,
      refRangeHigh: numeric ? _parse(_high) : null,
      refRangeText: _refText.text.trim().isEmpty ? null : _refText.text.trim(),
      refMaleLow: numeric ? _parse(_maleLow) : null,
      refMaleHigh: numeric ? _parse(_maleHigh) : null,
      refFemaleLow: numeric ? _parse(_femaleLow) : null,
      refFemaleHigh: numeric ? _parse(_femaleHigh) : null,
      criticalLow: numeric ? _parse(_criticalLow) : null,
      criticalHigh: numeric ? _parse(_criticalHigh) : null,
      resultType: _resultType,
      options: _resultType == LabResultTypes.select ? options : const [],
      abnormalOptions: _resultType == LabResultTypes.select ? abnormal : const [],
      criticalOptions: _resultType == LabResultTypes.select ? critical : const [],
      decimalPlaces: int.tryParse(_decimals.text.trim()) ?? 1,
      sortOrder: e?.sortOrder ?? 0,
      isRequired: _required,
      ranges: numeric ? _ranges : const [],
    ));
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
      );

  Widget _pair(TextEditingController low, TextEditingController high, String label) => _FieldPair(
        first: TextField(
          controller: low,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: _dec('$label low'),
        ),
        second: TextField(
          controller: high,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: _dec('$label high'),
        ),
      );

  String _bandDetail(LabReferenceRange r) =>
      '${LabReferenceRange.describeAgeDays(r.minAgeDays)} to '
      '${r.maxAgeDays == null ? 'any age' : LabReferenceRange.describeAgeDays(r.maxAgeDays!)}'
      ' · ${r.displayRange}'
      '${r.criticalLow == null && r.criticalHigh == null ? '' : ' · critical ${[if (r.criticalLow != null) '< ${r.criticalLow}', if (r.criticalHigh != null) '> ${r.criticalHigh}'].join(', ')}'}';

  @override
  Widget build(BuildContext context) {
    final numeric = _resultType == LabResultTypes.numeric;
    return AppDialog(
      title: widget.existing == null ? 'Add Parameter' : 'Edit ${widget.existing!.name}',
      icon: LucideIcons.testTube,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('lc-save'),
          onPressed: _save,
          child: const Text('Save Parameter'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _FieldPair(
            firstFlex: 2,
            first: TextField(
              key: const Key('lc-name'),
              controller: _name,
              decoration: _dec('Parameter Name *', hint: 'e.g. Hemoglobin (Hb)'),
            ),
            second: TextField(
              key: const Key('lc-code'),
              controller: _code,
              decoration: _dec('Code *', hint: 'e.g. hb'),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          _FieldPair(
            first: DropdownButtonFormField<String>(
              key: const Key('lc-result-type'),
              isExpanded: true,
              initialValue: _resultType,
              decoration: _dec('Entered as'),
              items: const [
                DropdownMenuItem(value: LabResultTypes.numeric, child: Text('Number')),
                DropdownMenuItem(value: LabResultTypes.text, child: Text('Free text')),
                DropdownMenuItem(value: LabResultTypes.select, child: Text('One of a list')),
              ],
              onChanged: (v) => setState(() => _resultType = v ?? _resultType),
            ),
            second: TextField(
              controller: _unit,
              decoration: _dec('Unit', hint: 'g/dL, mmol/L…'),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          if (numeric) ...[
            _pair(_low, _high, 'Normal'),
            const SizedBox(height: AppSpacing.field),
            _pair(_maleLow, _maleHigh, '♂ Male'),
            const SizedBox(height: AppSpacing.field),
            _pair(_femaleLow, _femaleHigh, '♀ Female'),
            const SizedBox(height: AppSpacing.field),
            _pair(_criticalLow, _criticalHigh, 'Critical'),
            const SizedBox(height: AppSpacing.field),
            _FieldPair(
              first: TextField(
                controller: _decimals,
                keyboardType: TextInputType.number,
                decoration: _dec('Decimal places'),
              ),
              second: TextField(
                controller: _refText,
                decoration: _dec('Range shown as', hint: 'overrides the numbers'),
              ),
            ),
            const Divider(height: AppSpacing.xl),
            _EditorSectionLabel(
              'Age bands',
              action: TextButton.icon(
                key: const Key('lc-add-band'),
                icon: const Icon(LucideIcons.plus, size: AppDimensions.iconXs),
                label: const Text('Add band'),
                onPressed: () => _editRange(null, null),
              ),
            ),
            if (_ranges.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                child: Text(
                  'The ranges above are adult ranges. A band gives a different '
                  'range for an age (and, if needed, a sex); the most specific '
                  'band that fits the patient is used.',
                  style: context.text.helper,
                ),
              )
            else
              for (var i = 0; i < _ranges.length; i++)
                _EntryRow(
                  key: Key('lc-band-$i'),
                  title: '${_ranges[i].label}${_ranges[i].sex == null ? '' : ' · ${_ranges[i].sex}'}',
                  detail: _bandDetail(_ranges[i]),
                  actions: [
                    IconButton(
                      icon: const Icon(LucideIcons.edit, size: AppDimensions.iconSm),
                      tooltip: 'Edit band',
                      onPressed: () => _editRange(_ranges[i], i),
                    ),
                    IconButton(
                      icon: const Icon(LucideIcons.trash2, size: AppDimensions.iconSm),
                      tooltip: 'Remove band',
                      onPressed: () => setState(() => _ranges.removeAt(i)),
                    ),
                  ],
                ),
          ] else ...[
            if (_resultType == LabResultTypes.select) ...[
              TextField(
                key: const Key('lc-options'),
                controller: _options,
                decoration: _dec('Options (comma separated)', hint: 'Negative, Positive'),
              ),
              const SizedBox(height: AppSpacing.field),
              TextField(
                key: const Key('lc-abnormal-options'),
                controller: _abnormal,
                decoration: _dec('Abnormal answers (comma separated)', hint: 'e.g. Reactive'),
              ),
              const SizedBox(height: AppSpacing.field),
              TextField(
                key: const Key('lc-critical-options'),
                controller: _critical,
                decoration: _dec(
                  'Critical answers (comma separated)',
                  hint: 'e.g. P. falciparum - raises the critical-result alert',
                ),
              ),
              const SizedBox(height: AppSpacing.field),
            ],
            TextField(
              controller: _refText,
              decoration: _dec('Expected result', hint: 'e.g. Negative'),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Required to report the test'),
            value: _required,
            onChanged: (v) => setState(() => _required = v),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, style: context.text.error),
          ],
        ],
      ),
    );
  }
}

/// One age band of a parameter's reference range. Pops with the
/// [LabReferenceRange], or null.
class LabRangeEditDialog extends StatefulWidget {
  const LabRangeEditDialog({super.key, this.existing, this.unit = ''});

  final LabReferenceRange? existing;
  final String unit;

  @override
  State<LabRangeEditDialog> createState() => _LabRangeEditDialogState();
}

class _LabRangeEditDialogState extends State<LabRangeEditDialog> {
  static const _units = {'days': 1, 'months': 30, 'years': 365};

  late final TextEditingController _label;
  late final TextEditingController _from;
  late final TextEditingController _to;
  late final TextEditingController _low;
  late final TextEditingController _high;
  late final TextEditingController _criticalLow;
  late final TextEditingController _criticalHigh;
  late String _fromUnit;
  late String _toUnit;
  String? _sex;
  String? _error;

  static (String, String) _split(int? days) {
    if (days == null) return ('', 'years');
    if (days == 0) return ('0', 'years');
    if (days % 365 == 0) return ('${days ~/ 365}', 'years');
    if (days % 30 == 0) return ('${days ~/ 30}', 'months');
    return ('$days', 'days');
  }

  static String _num(double? v) =>
      v == null ? '' : (v == v.roundToDouble() ? v.toInt().toString() : v.toString());

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _label = TextEditingController(text: e?.label ?? '');
    final from = _split(e?.minAgeDays ?? 0);
    final to = _split(e?.maxAgeDays);
    _from = TextEditingController(text: from.$1);
    _fromUnit = from.$2;
    _to = TextEditingController(text: to.$1);
    _toUnit = to.$2;
    _low = TextEditingController(text: _num(e?.low));
    _high = TextEditingController(text: _num(e?.high));
    _criticalLow = TextEditingController(text: _num(e?.criticalLow));
    _criticalHigh = TextEditingController(text: _num(e?.criticalHigh));
    _sex = e?.sex;
  }

  @override
  void dispose() {
    for (final c in [_label, _from, _to, _low, _high, _criticalLow, _criticalHigh]) {
      c.dispose();
    }
    super.dispose();
  }

  int? _days(TextEditingController c, String unit) {
    final t = c.text.trim();
    if (t.isEmpty) return null;
    final n = double.tryParse(t);
    if (n == null) return null;
    return (n * _units[unit]!).round();
  }

  double? _parse(TextEditingController c) {
    final t = c.text.trim();
    return t.isEmpty ? null : double.tryParse(t);
  }

  void _save() {
    final label = _label.text.trim();
    if (label.isEmpty) {
      setState(() => _error = 'A band needs a name, such as "Child 1–12 y".');
      return;
    }
    final min = _days(_from, _fromUnit);
    if (min == null) {
      setState(() => _error = 'The band needs an age it starts at (0 for birth).');
      return;
    }
    final max = _to.text.trim().isEmpty ? null : _days(_to, _toUnit);
    if (_to.text.trim().isNotEmpty && max == null) {
      setState(() => _error = 'The age it ends at must be a number.');
      return;
    }
    if (max != null && max <= min) {
      setState(() => _error = 'The band ends before it starts.');
      return;
    }
    for (final c in [_low, _high, _criticalLow, _criticalHigh]) {
      if (c.text.trim().isNotEmpty && double.tryParse(c.text.trim()) == null) {
        setState(() => _error = 'Ranges must be numbers.');
        return;
      }
    }
    final low = _parse(_low), high = _parse(_high);
    if (low == null && high == null) {
      setState(() => _error = 'A band needs a low or a high value.');
      return;
    }
    if (low != null && high != null && low > high) {
      setState(() => _error = 'The low end of the range is above the high end.');
      return;
    }
    final e = widget.existing;
    Navigator.of(context).pop(LabReferenceRange(
      id: e?.id ?? '',
      componentId: e?.componentId ?? '',
      label: label,
      minAgeDays: min,
      maxAgeDays: max,
      sex: _sex,
      low: low,
      high: high,
      criticalLow: _parse(_criticalLow),
      criticalHigh: _parse(_criticalHigh),
    ));
  }

  InputDecoration _dec(String label, {String? hint, String? suffix}) => InputDecoration(
        labelText: label,
        hintText: hint,
        suffixText: suffix,
        isDense: true,
      );

  Widget _age(String label, TextEditingController c, String unit, void Function(String) onUnit) => _FieldPair(
        firstFlex: 3,
        secondFlex: 2,
        first: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: _dec(label),
        ),
        second: DropdownButtonFormField<String>(
          initialValue: unit,
          isExpanded: true,
          decoration: const InputDecoration(isDense: true),
          items: [for (final u in _units.keys) DropdownMenuItem(value: u, child: Text(u))],
          onChanged: (v) => onUnit(v ?? unit),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit.isEmpty ? null : widget.unit;
    return AppDialog(
      title: widget.existing == null ? 'Add Age Band' : 'Edit ${widget.existing!.label}',
      icon: LucideIcons.calendarRange,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('lr-save'),
          onPressed: _save,
          child: const Text('Save Band'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('lr-label'),
            controller: _label,
            decoration: _dec('Band name *', hint: 'e.g. Child (1–12 y)'),
          ),
          const SizedBox(height: AppSpacing.field),
          _age('From age', _from, _fromUnit, (u) => setState(() => _fromUnit = u)),
          const SizedBox(height: AppSpacing.field),
          _age('To age (exclusive, blank for none)', _to, _toUnit, (u) => setState(() => _toUnit = u)),
          const SizedBox(height: AppSpacing.field),
          DropdownButtonFormField<String?>(
            key: const Key('lr-sex'),
            initialValue: _sex,
            isExpanded: true,
            decoration: _dec('Applies to'),
            items: const [
              DropdownMenuItem(value: null, child: Text('Either sex')),
              DropdownMenuItem(value: 'male', child: Text('Male only')),
              DropdownMenuItem(value: 'female', child: Text('Female only')),
            ],
            onChanged: (v) => setState(() => _sex = v),
          ),
          const SizedBox(height: AppSpacing.field),
          _FieldPair(
            first: TextField(
              key: const Key('lr-low'),
              controller: _low,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Normal low', suffix: unit),
            ),
            second: TextField(
              key: const Key('lr-high'),
              controller: _high,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Normal high', suffix: unit),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          _FieldPair(
            first: TextField(
              controller: _criticalLow,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Critical low', hint: "parameter's if blank"),
            ),
            second: TextField(
              controller: _criticalHigh,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('Critical high', hint: "parameter's if blank"),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, style: context.text.error),
          ],
        ],
      ),
    );
  }
}
