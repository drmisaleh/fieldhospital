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
              DropdownButton<String>(
                value: _categoryFilter,
                underline: const SizedBox(),
                isDense: true,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All Categories')),
                  DropdownMenuItem(value: 'hematology', child: Text('Hematology')),
                  DropdownMenuItem(value: 'electrolytes', child: Text('Electrolytes')),
                  DropdownMenuItem(value: 'chemistry', child: Text('Chemistry')),
                  DropdownMenuItem(value: 'coagulation', child: Text('Coagulation')),
                  DropdownMenuItem(value: 'microbiology', child: Text('Microbiology')),
                  DropdownMenuItem(value: 'pathology', child: Text('Pathology')),
                ],
                onChanged: (v) => setState(() => _categoryFilter = v ?? 'all'),
              ),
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

  void _showEditDialog(BuildContext context, LabTest? existing) {
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final categoryCtrl = TextEditingController(text: existing?.category ?? 'Hematology');
    final subcategoryCtrl = TextEditingController(text: existing?.subcategory ?? '');
    final specimenCtrl = TextEditingController(text: existing?.specimenType ?? 'EDTA Whole Blood');
    final facilityCtrl = TextEditingController(text: existing?.sendOutFacility ?? '');
    final turnaroundCtrl = TextEditingController(text: (existing?.turnaroundHours ?? 2).toString());
    final instructionsCtrl = TextEditingController(text: existing?.instructions ?? '');
    bool isActive = existing?.isActive ?? true;
    LabProcessingType location = existing?.processingLocation ?? LabProcessingType.inHouse;

    showDialog(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(existing == null ? 'Add Laboratory Test' : 'Edit ${existing.name}'),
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
                              controller: nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Test / Panel Name *',
                                hintText: 'e.g. Complete Blood Count',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: codeCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Code *',
                                hintText: 'e.g. CBC',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: categoryCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Category *',
                                hintText: 'Hematology, Chemistry…',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: subcategoryCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Subcategory',
                                hintText: 'CBC, Electrolytes…',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: specimenCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Specimen Type',
                                hintText: 'EDTA Blood, Serum…',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: turnaroundCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Turnaround (Hours)',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      // Location Selector (In-House vs Send-Out)
                      const Text(
                        'Processing Location & Routing',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 6),
                      AppTabBar<LabProcessingType>(
                        selectedValue: location,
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
                        onSelected: (val) {
                          setDialogState(() => location = val);
                        },
                      ),
                      if (location.isSendOut) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: facilityCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Destination Facility / Reference Lab',
                            hintText: 'e.g. Regional Reference Hospital',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                      ],
                      const SizedBox(height: 14),
                      TextField(
                        controller: instructionsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Clinical Instructions',
                          hintText: 'e.g. Fasting 8h, Keep on ice',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                      const SizedBox(height: 14),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Active (offered in ordering menus)'),
                        value: isActive,
                        activeThumbColor: const Color(0xFF0D9488),
                        onChanged: (val) => setDialogState(() => isActive = val),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D9488),
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () {
                    final name = nameCtrl.text.trim();
                    final code = codeCtrl.text.trim();
                    final cat = categoryCtrl.text.trim();
                    if (name.isEmpty || code.isEmpty || cat.isEmpty) return;

                    final updated = LabTest(
                      id: existing?.id ?? 'lt_${DateTime.now().millisecondsSinceEpoch}',
                      code: code,
                      name: name,
                      category: cat,
                      subcategory: subcategoryCtrl.text.trim().isNotEmpty
                          ? subcategoryCtrl.text.trim()
                          : null,
                      specimenType: specimenCtrl.text.trim().isNotEmpty
                          ? specimenCtrl.text.trim()
                          : 'Blood (EDTA)',
                      isActive: isActive,
                      processingLocation: location,
                      sendOutFacility: location.isSendOut ? facilityCtrl.text.trim() : null,
                      turnaroundHours: int.tryParse(turnaroundCtrl.text.trim()) ?? 2,
                      instructions: instructionsCtrl.text.trim().isNotEmpty
                          ? instructionsCtrl.text.trim()
                          : null,
                      components: existing?.components ?? const [],
                    );

                    final patientCtrl = Get.find<PatientController>();
                    final idx = patientCtrl.labCatalog.indexWhere((t) => t.id == updated.id);
                    if (idx != -1) {
                      patientCtrl.labCatalog[idx] = updated;
                    } else {
                      patientCtrl.labCatalog.add(updated);
                    }

                    Navigator.of(dialogCtx).pop();
                  },
                  child: const Text('Save Test'),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
