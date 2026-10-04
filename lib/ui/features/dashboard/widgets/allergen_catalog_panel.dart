import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/allergen_catalog.dart';
import '../../../../data/models/app_permissions.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

/// The allergen catalog (docs/allergy-design.md): what an allergy can be
/// recorded as, and what a drug is matched on when it is prescribed.
/// Anyone can read it; configure_facility adds and edits, with a reason
/// for every edit. Codes never change once saved: they are on patients'
/// records.
class AllergenCatalogPanel extends StatefulWidget {
  const AllergenCatalogPanel({super.key});

  @override
  State<AllergenCatalogPanel> createState() => _AllergenCatalogPanelState();
}

class _AllergenCatalogPanelState extends State<AllergenCatalogPanel> {
  final _filter = TextEditingController();
  bool _showInactive = false;
  AllergenKind? _kind;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  bool _matches(Allergen a, String q) =>
      q.isEmpty || AllergyCatalog.termsOf(a).any((t) => t.contains(q)) || a.code.contains(q);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final ctrl = Get.find<PatientController>();
    final canEdit = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().canAny([AppPermissions.configureFacility]);

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: isDark ? const Color(0xFF334155) : const Color(0xFFE2E8F0)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.shieldAlert, size: 22, color: Color(0xFFDC2626)),
                        const SizedBox(width: 8),
                        Text(
                          'Allergen Catalog',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'What an allergy can be recorded as, and what prescribing matches a drug on. '
                      'An allergy to one member of a class marked "whole class" counts for all of them.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (canEdit)
                ElevatedButton.icon(
                  key: const Key('allergen-add'),
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add Allergen', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  ),
                  onPressed: () => _edit(context, ctrl),
                ),
            ],
          ),
          const Divider(height: 32),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 320,
                child: TextField(
                  key: const Key('allergen-filter'),
                  controller: _filter,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Filter by name, synonym or code',
                    prefixIcon: Icon(LucideIcons.search, size: 16),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              DropdownButton<AllergenKind?>(
                value: _kind,
                hint: const Text('All kinds', style: TextStyle(fontSize: 13)),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All kinds')),
                  for (final k in AllergenKind.values) DropdownMenuItem(value: k, child: Text(k.displayName)),
                ],
                onChanged: (k) => setState(() => _kind = k),
              ),
              FilterChip(
                label: const Text('Show inactive', style: TextStyle(fontSize: 12)),
                selected: _showInactive,
                onSelected: (v) => setState(() => _showInactive = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Obx(() {
            final catalog = ctrl.allergyCatalog;
            ctrl.allergens.length;
            final all = catalog.all.toList()..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
            final q = _filter.text.trim().toLowerCase();
            final shown = all
                .where((a) => (a.isActive || _showInactive) && (_kind == null || a.kind == _kind) && _matches(a, q))
                .toList();
            // Every product containing it: its drug's tags and its own.
            ctrl.drugProductAllergens.length;
            ctrl.drugAllergens.length;
            final productCounts = <String, int>{};
            for (final codes in catalog.productAllergens.values) {
              for (final c in codes) {
                productCounts[c] = (productCounts[c] ?? 0) + 1;
              }
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${shown.length} of ${all.length} allergens',
                  style: TextStyle(fontSize: 11, color: isDark ? Colors.white54 : const Color(0xFF64748B)),
                ),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 520),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: shown.length,
                    itemBuilder: (_, i) =>
                        _row(context, ctrl, catalog, shown[i], productCounts[shown[i].code] ?? 0, canEdit, isDark),
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    PatientController ctrl,
    AllergyCatalog catalog,
    Allergen a,
    int products,
    bool canEdit,
    bool isDark,
  ) {
    final depth = catalog.ancestors(a.code).length;
    final details = [
      a.kind.displayName,
      if (a.parentCode != null) 'in ${catalog.byCode(a.parentCode)?.name ?? a.parentCode}',
      if (a.synonyms.isNotEmpty) 'also: ${a.synonyms.join(', ')}',
      if (products > 0) '$products formulary product${products == 1 ? '' : 's'}',
      a.code,
    ].join('  ·  ');
    return Padding(
      key: ValueKey('allergen-${a.code}'),
      padding: EdgeInsets.only(top: 6, bottom: 6, left: 16.0 * depth),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        a.name,
                        style: TextStyle(
                          fontWeight: a.kind == AllergenKind.drugClass ? FontWeight.w700 : FontWeight.w600,
                          fontSize: 14,
                          color: a.isActive ? null : Colors.grey,
                          decoration: a.isActive ? null : TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                    if (a.classEffect)
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Text('Whole class',
                            style: TextStyle(fontSize: 11, color: Color(0xFFDC2626), fontWeight: FontWeight.w600)),
                      ),
                    if (!a.isActive)
                      const Padding(
                        padding: EdgeInsets.only(left: 8),
                        child: Text('Inactive', style: TextStyle(fontSize: 11, color: Colors.grey)),
                      ),
                  ],
                ),
                Text(
                  details,
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white38 : Colors.grey.shade600),
                ),
              ],
            ),
          ),
          if (canEdit)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(LucideIcons.pencil, size: 16),
              onPressed: () => _edit(context, ctrl, a),
            ),
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, PatientController ctrl, [Allergen? existing]) async {
    final result = await showDialog<(Allergen, String?)>(
      context: context,
      builder: (_) => AllergenDialog(existing: existing, catalog: ctrl.allergyCatalog),
    );
    if (result == null) return;
    final (allergen, reason) = result;
    if (existing == null) {
      await ctrl.addAllergen(allergen);
    } else {
      await ctrl.updateAllergen(allergen, reason: reason ?? 'Catalog entry updated');
    }
  }
}

/// Adds or edits one catalog entry. Returns the entry and, for an edit, the
/// reason.
class AllergenDialog extends StatefulWidget {
  final Allergen? existing;
  final AllergyCatalog catalog;

  const AllergenDialog({super.key, this.existing, required this.catalog});

  @override
  State<AllergenDialog> createState() => _AllergenDialogState();
}

class _AllergenDialogState extends State<AllergenDialog> {
  late final TextEditingController _code;
  late final TextEditingController _name;
  late final TextEditingController _synonyms;
  final _reason = TextEditingController();
  late AllergenKind _kind;
  String? _parent;
  late bool _classEffect;
  late bool _isActive;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _code = TextEditingController(text: e?.code ?? '');
    _name = TextEditingController(text: e?.name ?? '');
    _synonyms = TextEditingController(text: e?.synonyms.join(', ') ?? '');
    _kind = e?.kind ?? AllergenKind.drugIngredient;
    _parent = e?.parentCode;
    _classEffect = e?.classEffect ?? false;
    _isActive = e?.isActive ?? true;
  }

  @override
  void dispose() {
    for (final c in [_code, _name, _synonyms, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  /// A code from a name: "Co-trimoxazole 480" -> "co_trimoxazole_480".
  static String codeFor(String name) => name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');

  void _save() {
    final e = widget.existing;
    final name = _name.text.trim();
    final code = e?.code ?? (_code.text.trim().isEmpty ? codeFor(name) : _code.text.trim());
    final synonyms = {
      for (final s in _synonyms.text.split(',')) if (s.trim().isNotEmpty) s.trim().toLowerCase(),
    }.toList();
    String? error;
    if (name.isEmpty) {
      error = 'Enter the name.';
    } else if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(code)) {
      error = 'The code is lower case letters, digits and underscores, starting with a letter.';
    } else if (e == null && widget.catalog.byCode(code) != null) {
      error = '$code is already in the catalog.';
    } else if (_parent != null && widget.catalog.lineage(_parent!).contains(code)) {
      error = '$name cannot sit under ${widget.catalog.byCode(_parent)?.name}: that would make a loop.';
    } else if (e != null && _reason.text.trim().isEmpty) {
      error = 'Give a reason for the change.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final allergen = Allergen(
      code: code,
      name: name,
      kind: _kind,
      parentCode: _parent,
      classEffect: _kind == AllergenKind.drugClass && _classEffect,
      synonyms: synonyms,
      snomedCode: e?.snomedCode,
      isActive: _isActive,
      sortOrder: e?.sortOrder ?? 5000,
    );
    Navigator.of(context).pop((allergen, e == null ? null : _reason.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final classes = widget.catalog.all
        .where((a) => a.kind == AllergenKind.drugClass && a.code != widget.existing?.code)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    return AlertDialog(
      title: Text(editing ? 'Edit ${widget.existing!.name}' : 'Add an Allergen'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('allergen-name'),
                controller: _name,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Name *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('allergen-code'),
                controller: _code,
                enabled: !editing,
                decoration: InputDecoration(
                  labelText: 'Code',
                  helperText: editing
                      ? 'Codes never change: they are on patients\' records.'
                      : 'Left blank: ${codeFor(_name.text).isEmpty ? 'made from the name' : codeFor(_name.text)}',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<AllergenKind>(
                initialValue: _kind,
                decoration: const InputDecoration(labelText: 'Kind', border: OutlineInputBorder(), isDense: true),
                items: [for (final k in AllergenKind.values) DropdownMenuItem(value: k, child: Text(k.displayName))],
                onChanged: (k) => setState(() => _kind = k ?? _kind),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _parent,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Belongs to class',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  const DropdownMenuItem(value: null, child: Text('None')),
                  for (final c in classes) DropdownMenuItem(value: c.code, child: Text(widget.catalog.describe(c.code))),
                ],
                onChanged: (p) => setState(() => _parent = p),
              ),
              if (_kind == AllergenKind.drugClass)
                CheckboxListTile(
                  key: const Key('allergen-class-effect'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Whole class'),
                  subtitle: const Text('An allergy to one member counts for all of them.'),
                  value: _classEffect,
                  onChanged: (v) => setState(() => _classEffect = v ?? false),
                ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('allergen-synonyms'),
                controller: _synonyms,
                decoration: const InputDecoration(
                  labelText: 'Other names',
                  helperText: 'Brands, spellings, what patients say; separated by commas.',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (editing)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Offered when recording allergies'),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v ?? true),
                ),
              if (editing) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('allergen-reason'),
                  controller: _reason,
                  decoration: const InputDecoration(
                    labelText: 'Reason for the change *',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!, style: const TextStyle(color: Color(0xFFDC2626), fontSize: 12)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('allergen-save'), onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
