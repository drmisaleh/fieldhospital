import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/lab_models.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../common/widgets/app_tab_bar.dart';

/// Settings panel for the Laboratory Test & Diagnostic Catalog.
/// Allows staff to view orderable tests, subcategories, active/send-out routing,
/// and parameters with their normal ranges and units. Adding and editing tests
/// needs `manage_lab_catalog`, the same permission the table policies check,
/// so the button appears exactly when the server would accept the write.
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final patientCtrl = Get.find<PatientController>();
    final canEdit = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.manageLabCatalog);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.flaskConical, size: 22, color: Color(0xFF0D9488)),
                        const SizedBox(width: 10),
                        Text(
                          'Laboratory Test & Diagnostic Catalog',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'The orderable tests, panels, and parameters available in-house or referred outside. '
                      'Displays normal ranges, units, and panic thresholds.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (canEdit)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add Lab Test', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  ),
                  onPressed: () => _showEditDialog(context, null),
                ),
            ],
          ),
          const Divider(height: 32),

          // Search & Filter Toolbar
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(LucideIcons.search, size: 16),
                    hintText: 'Search test, analyte (Hb, WBC…)',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              Obx(() {
                final categories = LabTestCategories.withExtras(
                  patientCtrl.labCatalog.map((t) => t.category),
                );
                return DropdownButton<String>(
                  key: const Key('lab-catalog-category-filter'),
                  value: _categoryFilter,
                  underline: const SizedBox(),
                  isDense: true,
                  items: [
                    const DropdownMenuItem(value: 'all', child: Text('All Categories')),
                    for (final c in categories)
                      DropdownMenuItem(value: c.toLowerCase(), child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => _categoryFilter = v ?? 'all'),
                );
              }),
              DropdownButton<String>(
                value: _locationFilter,
                underline: const SizedBox(),
                isDense: true,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All Locations')),
                  DropdownMenuItem(value: 'in_house', child: Text('In-House Only')),
                  DropdownMenuItem(value: 'send_out', child: Text('Send-Out Only')),
                ],
                onChanged: (v) => setState(() => _locationFilter = v ?? 'all'),
              ),
              InkWell(
                onTap: () => setState(() => _showInactive = !_showInactive),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        value: _showInactive,
                        onChanged: (v) => setState(() => _showInactive = v ?? false),
                        visualDensity: VisualDensity.compact,
                        activeColor: const Color(0xFF0D9488),
                      ),
                      const Text('Show inactive', style: TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Main Catalog Listing
          Obx(() {
            // Source from patientCtrl.labCatalog or fallback to BuiltInLabCatalog.standard
            final source = patientCtrl.labCatalog.isNotEmpty
                ? patientCtrl.labCatalog
                : BuiltInLabCatalog.standard;

            final query = _searchCtrl.text.trim();
            final filtered = source.where((t) => _matches(t, query)).toList()
              ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));

            if (filtered.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 32),
                child: Center(
                  child: Column(
                    children: [
                      Icon(LucideIcons.flaskConical, size: 36, color: Colors.grey.shade400),
                      const SizedBox(height: 8),
                      Text(
                        query.isEmpty ? 'No lab tests found.' : 'No tests matching "$query".',
                        style: const TextStyle(color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              );
            }

            return ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 16),
              itemBuilder: (context, idx) {
                final test = filtered[idx];
                return _buildTestCard(context, test, isDark, canEdit);
              },
            );
          }),
        ],
      ),
    );
  }

  Widget _buildTestCard(BuildContext context, LabTest test, bool isDark, bool canEdit) {
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Name, Code, Badges, Routing
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      test.name,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF0D9488).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        test.code,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0D9488),
                        ),
                      ),
                    ),
                    // Location Badge
                    if (test.isSendOut)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD97706).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFD97706).withValues(alpha: 0.5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(LucideIcons.truck, size: 12, color: Color(0xFFD97706)),
                            const SizedBox(width: 4),
                            Text(
                              test.sendOutFacility != null && test.sendOutFacility!.isNotEmpty
                                  ? 'Send-Out (${test.sendOutFacility})'
                                  : 'Send-Out (External Lab)',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFFD97706),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.4)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.building, size: 12, color: Color(0xFF10B981)),
                            SizedBox(width: 4),
                            Text(
                              'In-House',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF10B981),
                              ),
                            ),
                          ],
                        ),
                      ),
                    // Status Badge
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: test.isActive
                            ? Colors.green.withValues(alpha: 0.1)
                            : Colors.grey.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        test.isActive ? 'Active' : 'Inactive',
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: test.isActive ? Colors.green : Colors.grey,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (canEdit)
                IconButton(
                  icon: const Icon(LucideIcons.edit, size: 16),
                  tooltip: 'Edit Test',
                  onPressed: () => _showEditDialog(context, test),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Metadata line: Category, Subcategory, Specimen, Turnaround
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              _metadataItem(LucideIcons.folder, '${test.category}${test.subcategory != null ? " › ${test.subcategory}" : ""}'),
              _metadataItem(LucideIcons.testTube, test.specimenType),
              _metadataItem(LucideIcons.clock, 'Turnaround: ${test.turnaroundHours}h'),
              if (test.instructions != null && test.instructions!.isNotEmpty)
                _metadataItem(LucideIcons.info, test.instructions!),
            ],
          ),

          // Components Table
          if (test.components.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: isDark ? const Color(0xFF1E293B) : Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Table(
                  columnWidths: const {
                    0: FlexColumnWidth(2.2), // Analyte Name
                    1: FlexColumnWidth(1.2), // Unit
                    2: FlexColumnWidth(2.5), // Normal Range
                    3: FlexColumnWidth(2.0), // Panic Limits
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    TableRow(
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF334155).withValues(alpha: 0.5)
                            : const Color(0xFFF1F5F9),
                      ),
                      children: const [
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          child: Text(
                            'Parameter / Analyte',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          child: Text(
                            'Unit',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          child: Text(
                            'Normal Range',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                          child: Text(
                            'Critical Limits',
                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    ...test.components.map((comp) {
                      return TableRow(
                        decoration: BoxDecoration(
                          border: Border(
                            top: BorderSide(
                              color: isDark
                                  ? const Color(0xFF334155).withValues(alpha: 0.5)
                                  : const Color(0xFFE2E8F0),
                            ),
                          ),
                        ),
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                            child: Text.rich(
                              TextSpan(
                                text: comp.name,
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                children: [
                                  const TextSpan(text: ' '),
                                  TextSpan(
                                    text: '(${comp.code})',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Colors.grey,
                                      fontWeight: FontWeight.normal,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            child: Text(
                              comp.unit ?? '-',
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  comp.displayRefRange,
                                  style: const TextStyle(fontSize: 12),
                                ),
                                if (comp.refMaleLow != null || comp.refFemaleLow != null)
                                  Text(
                                    '♂ ${comp.refMaleLow ?? "-"}-${comp.refMaleHigh ?? "-"} | ♀ ${comp.refFemaleLow ?? "-"}-${comp.refFemaleHigh ?? "-"}',
                                    style: const TextStyle(fontSize: 10, color: Colors.grey),
                                  ),
                                if (comp.ranges.isNotEmpty)
                                  Text(
                                    '${comp.ranges.length} age band${comp.ranges.length == 1 ? '' : 's'}: '
                                    '${comp.ranges.map((r) => '${r.label} ${r.displayRange}').join('; ')}',
                                    style: const TextStyle(fontSize: 10, color: Colors.grey),
                                  ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                            child: (comp.criticalLow != null || comp.criticalHigh != null)
                                ? Wrap(
                                    spacing: 4,
                                    children: [
                                      if (comp.criticalLow != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: Colors.red.withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            '< ${comp.criticalLow} ${comp.unit ?? ""}',
                                            style: const TextStyle(fontSize: 10, color: Colors.red, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                      if (comp.criticalHigh != null)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: Colors.red.withValues(alpha: 0.1),
                                            borderRadius: BorderRadius.circular(4),
                                          ),
                                          child: Text(
                                            '> ${comp.criticalHigh} ${comp.unit ?? ""}',
                                            style: const TextStyle(fontSize: 10, color: Colors.red, fontWeight: FontWeight.bold),
                                          ),
                                        ),
                                    ],
                                  )
                                : const Text('-', style: TextStyle(fontSize: 11, color: Colors.grey)),
                          ),
                        ],
                      );
                    }),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _metadataItem(IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 13, color: Colors.grey),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: Colors.grey),
        ),
      ],
    );
  }

  Future<void> _showEditDialog(BuildContext context, LabTest? existing) async {
    final patientCtrl = Get.find<PatientController>();
    final result = await showDialog<LabTest>(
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
    final result = await showDialog<LabTestComponent>(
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
        border: const OutlineInputBorder(),
        isDense: true,
      );

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    const accent = Color(0xFF0D9488);
    return AlertDialog(
      title: Text(existing == null ? 'Add Laboratory Test' : 'Edit ${existing.name}'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      key: const Key('lt-name'),
                      controller: _name,
                      decoration: _dec('Test / Panel Name *', hint: 'e.g. Complete Blood Count'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const Key('lt-code'),
                      controller: _code,
                      decoration: _dec('Code *', hint: 'e.g. CBC'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: const Key('lt-category'),
                      isExpanded: true,
                      initialValue: _category,
                      decoration: _dec('Category *'),
                      items: [
                        for (final c in widget.categories)
                          DropdownMenuItem(value: c, child: Text(c)),
                      ],
                      onChanged: (v) => setState(() => _category = v ?? _category),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _subcategory,
                      decoration: _dec('Subcategory', hint: 'CBC, Liver…'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _specimen,
                      decoration: _dec('Specimen Type', hint: 'EDTA Blood, Serum…'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _turnaround,
                      keyboardType: TextInputType.number,
                      decoration: _dec('Turnaround (Hours)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Text(
                'Processing Location & Routing',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              AppTabBar<LabProcessingType>(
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
              if (_location.isSendOut) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _facility,
                  decoration: _dec(
                    'Destination Facility / Reference Lab',
                    hint: 'e.g. Regional Reference Hospital',
                  ),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _instructions,
                decoration: _dec('Clinical Instructions', hint: 'e.g. Fasting 8h, Keep on ice'),
              ),
              const SizedBox(height: 14),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active (offered in ordering menus)'),
                value: _isActive,
                activeThumbColor: accent,
                onChanged: (val) => setState(() => _isActive = val),
              ),
              const Divider(height: 24),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Parameters / Analytes',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ),
                  TextButton.icon(
                    key: const Key('lt-add-parameter'),
                    icon: const Icon(LucideIcons.plus, size: 14),
                    label: const Text('Add parameter'),
                    onPressed: () => _editComponent(null, null),
                  ),
                ],
              ),
              if (_components.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No parameters yet. A test with none takes a single free-text '
                    'result; add one per value the laboratory reports.',
                    style: TextStyle(fontSize: 12, color: Colors.grey),
                  ),
                )
              else
                for (var i = 0; i < _components.length; i++)
                  _componentRow(i, _components[i]),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('lt-save'),
          style: ElevatedButton.styleFrom(backgroundColor: accent, foregroundColor: Colors.white),
          onPressed: _save,
          child: const Text('Save Test'),
        ),
      ],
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
    return ListTile(
      key: Key('lt-parameter-${c.code}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      title: Text('${c.name}  (${c.code})',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
      subtitle: Text(
        [
          if (c.unit != null && c.unit!.isNotEmpty) c.unit!,
          range,
          if (critical.isNotEmpty) 'critical $critical',
        ].join(' · '),
        style: const TextStyle(fontSize: 11),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(LucideIcons.chevronUp, size: 16),
            tooltip: 'Move up',
            onPressed: i == 0 ? null : () => _move(i, -1),
          ),
          IconButton(
            icon: const Icon(LucideIcons.chevronDown, size: 16),
            tooltip: 'Move down',
            onPressed: i == _components.length - 1 ? null : () => _move(i, 1),
          ),
          IconButton(
            icon: const Icon(LucideIcons.edit, size: 16),
            tooltip: 'Edit parameter',
            onPressed: () => _editComponent(c, i),
          ),
          IconButton(
            icon: const Icon(LucideIcons.trash2, size: 16),
            tooltip: 'Remove parameter',
            onPressed: () => setState(() => _components.removeAt(i)),
          ),
        ],
      ),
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
    final result = await showDialog<LabReferenceRange>(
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
        border: const OutlineInputBorder(),
        isDense: true,
      );

  Widget _pair(TextEditingController low, TextEditingController high, String label) => Row(
        children: [
          Expanded(
            child: TextField(
              controller: low,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('$label low'),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: high,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec('$label high'),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final numeric = _resultType == LabResultTypes.numeric;
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Parameter' : 'Edit ${widget.existing!.name}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: TextField(
                      key: const Key('lc-name'),
                      controller: _name,
                      decoration: _dec('Parameter Name *', hint: 'e.g. Hemoglobin (Hb)'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const Key('lc-code'),
                      controller: _code,
                      decoration: _dec('Code *', hint: 'e.g. hb'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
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
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _unit,
                      decoration: _dec('Unit', hint: 'g/dL, mmol/L…'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (numeric) ...[
                _pair(_low, _high, 'Normal'),
                const SizedBox(height: 14),
                _pair(_maleLow, _maleHigh, '♂ Male'),
                const SizedBox(height: 14),
                _pair(_femaleLow, _femaleHigh, '♀ Female'),
                const SizedBox(height: 14),
                _pair(_criticalLow, _criticalHigh, 'Critical'),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _decimals,
                        keyboardType: TextInputType.number,
                        decoration: _dec('Decimal places'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _refText,
                        decoration: _dec('Range shown as', hint: 'overrides the numbers'),
                      ),
                    ),
                  ],
                ),
                const Divider(height: 24),
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Age bands',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('lc-add-band'),
                      icon: const Icon(LucideIcons.plus, size: 14),
                      label: const Text('Add band'),
                      onPressed: () => _editRange(null, null),
                    ),
                  ],
                ),
                if (_ranges.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      'The ranges above are adult ranges. A band gives a different '
                      'range for an age (and, if needed, a sex); the most specific '
                      'band that fits the patient is used.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                  )
                else
                  for (var i = 0; i < _ranges.length; i++)
                    ListTile(
                      key: Key('lc-band-$i'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${_ranges[i].label}${_ranges[i].sex == null ? '' : ' · ${_ranges[i].sex}'}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${LabReferenceRange.describeAgeDays(_ranges[i].minAgeDays)} to '
                        '${_ranges[i].maxAgeDays == null ? 'any age' : LabReferenceRange.describeAgeDays(_ranges[i].maxAgeDays!)}'
                        ' · ${_ranges[i].displayRange}'
                        '${_ranges[i].criticalLow == null && _ranges[i].criticalHigh == null ? '' : ' · critical ${[if (_ranges[i].criticalLow != null) '< ${_ranges[i].criticalLow}', if (_ranges[i].criticalHigh != null) '> ${_ranges[i].criticalHigh}'].join(', ')}'}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(LucideIcons.edit, size: 16),
                            tooltip: 'Edit band',
                            onPressed: () => _editRange(_ranges[i], i),
                          ),
                          IconButton(
                            icon: const Icon(LucideIcons.trash2, size: 16),
                            tooltip: 'Remove band',
                            onPressed: () => setState(() => _ranges.removeAt(i)),
                          ),
                        ],
                      ),
                    ),
              ] else ...[
                if (_resultType == LabResultTypes.select) ...[
                  TextField(
                    key: const Key('lc-options'),
                    controller: _options,
                    decoration: _dec('Options (comma separated)', hint: 'Negative, Positive'),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const Key('lc-abnormal-options'),
                    controller: _abnormal,
                    decoration: _dec('Abnormal answers (comma separated)', hint: 'e.g. Reactive'),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    key: const Key('lc-critical-options'),
                    controller: _critical,
                    decoration: _dec(
                      'Critical answers (comma separated)',
                      hint: 'e.g. P. falciparum - raises the critical-result alert',
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                TextField(
                  controller: _refText,
                  decoration: _dec('Expected result', hint: 'e.g. Negative'),
                ),
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Required to report the test'),
                value: _required,
                activeThumbColor: const Color(0xFF0D9488),
                onChanged: (v) => setState(() => _required = v),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('lc-save'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0D9488),
            foregroundColor: Colors.white,
          ),
          onPressed: _save,
          child: const Text('Save Parameter'),
        ),
      ],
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
        border: const OutlineInputBorder(),
        isDense: true,
      );

  Widget _age(String label, TextEditingController c, String unit, void Function(String) onUnit) => Row(
        children: [
          Expanded(
            child: TextField(
              controller: c,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: _dec(label),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: DropdownButtonFormField<String>(
              initialValue: unit,
              isExpanded: true,
              decoration: _dec(''),
              items: [for (final u in _units.keys) DropdownMenuItem(value: u, child: Text(u))],
              onChanged: (v) => onUnit(v ?? unit),
            ),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final unit = widget.unit.isEmpty ? null : widget.unit;
    return AlertDialog(
      title: Text(widget.existing == null ? 'Add Age Band' : 'Edit ${widget.existing!.label}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('lr-label'),
                controller: _label,
                decoration: _dec('Band name *', hint: 'e.g. Child (1–12 y)'),
              ),
              const SizedBox(height: 14),
              _age('From age', _from, _fromUnit, (u) => setState(() => _fromUnit = u)),
              const SizedBox(height: 14),
              _age('To age (exclusive, blank for none)', _to, _toUnit, (u) => setState(() => _toUnit = u)),
              const SizedBox(height: 14),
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
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('lr-low'),
                      controller: _low,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _dec('Normal low', suffix: unit),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const Key('lr-high'),
                      controller: _high,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _dec('Normal high', suffix: unit),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _criticalLow,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _dec('Critical low', hint: "parameter's if blank"),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _criticalHigh,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: _dec('Critical high', hint: "parameter's if blank"),
                    ),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('lr-save'),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0D9488),
            foregroundColor: Colors.white,
          ),
          onPressed: _save,
          child: const Text('Save Band'),
        ),
      ],
    );
  }
}
