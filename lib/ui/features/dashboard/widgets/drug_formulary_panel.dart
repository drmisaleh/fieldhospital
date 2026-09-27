import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/allergen_catalog.dart';
import '../../../../data/models/drug_product.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Settings panel for the drug formulary (docs/pharmacy-portal-design.md
/// §3.1): the products offered when prescribing. Anyone can read it;
/// configure_facility adds, edits, archives and reactivates, each with a
/// reason that goes to the audit trail. Archived products stay, so orders
/// that named them still resolve.
class DrugFormularyPanel extends StatefulWidget {
  const DrugFormularyPanel({super.key});

  @override
  State<DrugFormularyPanel> createState() => _DrugFormularyPanelState();
}

class _DrugFormularyPanelState extends State<DrugFormularyPanel> {
  final _filter = TextEditingController();
  bool _showArchived = false;

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  bool _matches(DrugProduct p, String q) {
    if (q.isEmpty) return true;
    return p.label.toLowerCase().contains(q) ||
        (p.brandName?.toLowerCase().contains(q) ?? false) ||
        (p.code?.toLowerCase().contains(q) ?? false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final patientCtrl = Get.find<PatientController>();
    final canEdit = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().canAny([AppPermissions.configureFacility]);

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
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(LucideIcons.pill, size: 22, color: Color(0xFF7C3AED)),
                        const SizedBox(width: 8),
                        Text(
                          'Drug Formulary',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'The medicines offered when prescribing, and what the pharmacy dispenses. '
                      'Archived products stay on the orders that used them.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (canEdit)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add Product', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF7C3AED),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  ),
                  onPressed: () => _edit(context, patientCtrl),
                ),
            ],
          ),
          const Divider(height: 32),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('drug-filter'),
                  controller: _filter,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Filter by name, brand, strength or code',
                    prefixIcon: Icon(LucideIcons.search, size: 16),
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              FilterChip(
                label: const Text('Show archived', style: TextStyle(fontSize: 12)),
                selected: _showArchived,
                onSelected: (v) => setState(() => _showArchived = v),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Obx(() {
            final all = patientCtrl.drugProducts.toList();
            // Rows are built lazily, outside this builder; reading the tags
            // here is what redraws them when a product is tagged.
            patientCtrl.drugProductAllergens.length;
            if (all.isEmpty) {
              return const Text(
                'The drug formulary has not loaded; prescribers can still type a medicine by name.',
                style: TextStyle(fontSize: 13, color: Colors.grey, fontStyle: FontStyle.italic),
              );
            }
            final q = _filter.text.trim().toLowerCase();
            final shown = all.where((p) => (p.isActive || _showArchived) && _matches(p, q)).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${shown.length} of ${all.length} products',
                  style: TextStyle(fontSize: 11, color: isDark ? Colors.white54 : const Color(0xFF64748B)),
                ),
                const SizedBox(height: 4),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 520),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: shown.length,
                    itemBuilder: (_, i) => _row(context, patientCtrl, shown[i], canEdit, isDark),
                  ),
                ),
              ],
            );
          }),
        ],
      ),
    );
  }

  Widget _flag(String text, Color color) => Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Text(text, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
      );

  Widget _row(
    BuildContext context,
    PatientController ctrl,
    DrugProduct p,
    bool canEdit,
    bool isDark,
  ) {
    final details = [
      p.routes.join(', '),
      'dispensed by ${p.dispensingUnit}${p.packSize != null ? ' (pack of ${p.packSize})' : ''}',
      if (p.maxDailyDose != null) 'max ${_fmt(p.maxDailyDose!)} ${p.doseUnit} a day',
      if (p.storage != null) p.storage!.displayName.toLowerCase(),
      if (p.brandName != null) p.brandName!,
      if (p.code != null) 'code ${p.code}',
    ].join('  ·  ');
    return Padding(
      key: ValueKey('drug-product-${p.id.isEmpty ? p.identityKey : p.id}'),
      padding: const EdgeInsets.symmetric(vertical: 6),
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
                        p.label,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: p.isActive ? null : Colors.grey,
                          decoration: p.isActive ? null : TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                    if (!p.isActive) _flag('Archived', Colors.grey),
                    if (p.isControlled) _flag('Controlled', const Color(0xFFDC2626)),
                    if (p.isHighAlert) _flag('High alert', const Color(0xFFD97706)),
                    if (p.isActive && (ctrl.drugProductAllergens[p.id] ?? const []).isEmpty)
                      _flag('No allergen tags', const Color(0xFF64748B)),
                  ],
                ),
                Text(
                  details,
                  style: TextStyle(fontSize: 12, color: isDark ? Colors.white38 : Colors.grey.shade600),
                ),
              ],
            ),
          ),
          if (canEdit) ...[
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(LucideIcons.pencil, size: 16),
              onPressed: () => _edit(context, ctrl, p),
            ),
            TextButton(
              onPressed: () => _setActive(context, ctrl, p, !p.isActive),
              child: Text(p.isActive ? 'Archive' : 'Reactivate'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _edit(BuildContext context, PatientController ctrl, [DrugProduct? existing]) async {
    final taken = {
      for (final p in ctrl.drugProducts)
        if (p.id != existing?.id) p.identityKey,
    };
    final result = await showDialog<DrugProductEdit>(
      context: context,
      builder: (_) => DrugProductDialog(
        existing: existing,
        takenKeys: taken,
        allergenCodes: existing == null ? const [] : [...?ctrl.drugProductAllergens[existing.id]],
        catalog: ctrl.allergyCatalog,
      ),
    );
    if (result == null) return;
    if (existing == null) {
      await ctrl.addDrugProduct(result.product, allergenCodes: result.allergenCodes);
    } else {
      await ctrl.updateDrugProduct(
        result.product,
        reason: result.reason ?? 'Formulary entry updated',
        allergenCodes: result.allergenCodes,
      );
    }
  }

  Future<void> _setActive(
    BuildContext context,
    PatientController ctrl,
    DrugProduct p,
    bool active,
  ) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(active ? 'Reactivate ${p.label}?' : 'Archive ${p.label}?'),
        content: TextField(
          controller: reasonCtrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: 'Reason *',
            helperText: active
                ? 'It will be offered when prescribing again.'
                : 'It will no longer be offered. Existing orders keep it.',
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final r = reasonCtrl.text.trim();
              if (r.isNotEmpty) Navigator.of(ctx).pop(r);
            },
            child: Text(active ? 'Reactivate' : 'Archive'),
          ),
        ],
      ),
    );
    reasonCtrl.dispose();
    if (reason == null) return;
    await ctrl.setDrugProductActive(p, active: active, reason: reason);
  }
}

/// What [DrugProductDialog] returns: the product as entered, its allergen
/// tags, and for an edit the reason for the change.
class DrugProductEdit {
  final DrugProduct product;
  final String? reason;
  final List<String> allergenCodes;

  const DrugProductEdit(this.product, {this.reason, this.allergenCodes = const []});
}

/// Adds or edits one formulary product. [takenKeys] are the other products'
/// [DrugProduct.identityKey]s, which a product may not repeat.
/// [allergenCodes] are its current allergen tags, chosen from [catalog].
class DrugProductDialog extends StatefulWidget {
  final DrugProduct? existing;
  final Set<String> takenKeys;
  final List<String> allergenCodes;
  final AllergyCatalog? catalog;

  const DrugProductDialog({
    super.key,
    this.existing,
    this.takenKeys = const {},
    this.allergenCodes = const [],
    this.catalog,
  });

  @override
  State<DrugProductDialog> createState() => _DrugProductDialogState();
}

class _DrugProductDialogState extends State<DrugProductDialog> {
  late final TextEditingController _generic;
  late final TextEditingController _brand;
  late final TextEditingController _code;
  late final TextEditingController _strength;
  late final TextEditingController _dispensingUnit;
  late final TextEditingController _packSize;
  late final TextEditingController _maxDaily;
  final _reason = TextEditingController();
  late DrugForm _form;
  late String _doseUnit;
  late List<String> _routes; // in the order ticked; the first is the default
  DrugStorage? _storage;
  late bool _isControlled;
  late bool _isHighAlert;
  late TherapeuticClass _therapeuticClass;
  late final List<String> _allergenCodes = [...widget.allergenCodes];
  late final AllergyCatalog _catalog = widget.catalog ?? AllergyCatalog.seeded;
  String? _error;

  /// What the generic name says the product contains, for a product with
  /// no tags yet: "Amoxicillin + clavulanic acid" is both.
  List<String> get _suggestedAllergens => [
        for (final c in _catalog.resolveCodes(_generic.text, collapse: false))
          if (_catalog.byCode(c)?.kind == AllergenKind.drugIngredient) c,
      ];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    // The allergen suggestion follows the name as it is typed.
    _generic = TextEditingController(text: e?.genericName ?? '')..addListener(() => setState(() {}));
    _brand = TextEditingController(text: e?.brandName ?? '');
    _code = TextEditingController(text: e?.code ?? '');
    _strength = TextEditingController(text: e?.strength ?? '');
    _dispensingUnit = TextEditingController(text: e?.dispensingUnit ?? '');
    _packSize = TextEditingController(text: e?.packSize?.toString() ?? '');
    _maxDaily = TextEditingController(text: e?.maxDailyDose == null ? '' : _fmt(e!.maxDailyDose!));
    _form = e?.form ?? DrugForm.tablet;
    _doseUnit = e != null && DrugFormulary.doseUnits.contains(e.doseUnit) ? e.doseUnit : 'mg';
    _routes = [...?e?.routes.where(DrugFormulary.routes.contains)];
    _storage = e?.storage;
    _isControlled = e?.isControlled ?? false;
    _isHighAlert = e?.isHighAlert ?? false;
    _therapeuticClass = e?.therapeuticClass ?? TherapeuticClass.other;
  }

  @override
  void dispose() {
    for (final c in [_generic, _brand, _code, _strength, _dispensingUnit, _packSize, _maxDaily, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) {
    final s = c.text.trim();
    return s.isEmpty ? null : s;
  }

  void _save() {
    final generic = _generic.text.trim();
    final strength = _strength.text.trim();
    final packText = _packSize.text.trim();
    final maxText = _maxDaily.text.trim();
    final pack = int.tryParse(packText);
    final maxDaily = double.tryParse(maxText);
    final e = widget.existing;
    final product = DrugProduct(
      id: e?.id ?? '',
      code: _text(_code),
      genericName: generic,
      brandName: _text(_brand),
      form: _form,
      strength: strength,
      doseUnit: _doseUnit,
      routes: List.unmodifiable(_routes),
      dispensingUnit: _dispensingUnit.text.trim(),
      packSize: pack,
      isControlled: _isControlled,
      isHighAlert: _isHighAlert,
      storage: _storage,
      therapeuticClass: _therapeuticClass,
      maxDailyDose: maxDaily,
      reorderLevel: e?.reorderLevel, // the pharmacy's to set, from its Stock view
      isActive: e?.isActive ?? true,
      sortOrder: e?.sortOrder ?? 1000,
      createdAt: e?.createdAt,
      history: e?.history ?? const [],
    );
    String? error;
    if (generic.isEmpty) {
      error = 'Enter the generic name.';
    } else if (strength.isEmpty) {
      error = 'Enter the strength, e.g. 500 mg or 40 mg/mL (2 mL).';
    } else if (widget.takenKeys.contains(product.identityKey)) {
      error = '${product.label} is already in the formulary.';
    } else if (_routes.isEmpty) {
      error = 'Choose at least one route.';
    } else if (product.dispensingUnit.isEmpty) {
      error = 'Enter what is dispensed, e.g. tablet, vial or ampoule.';
    } else if (packText.isNotEmpty && (pack == null || pack <= 0)) {
      error = 'The pack size must be a whole number above zero.';
    } else if (maxText.isNotEmpty && (maxDaily == null || maxDaily <= 0)) {
      error = 'The daily maximum must be a number above zero.';
    } else if (e != null && _reason.text.trim().isEmpty) {
      error = 'Give a reason for the change.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(DrugProductEdit(
      product,
      reason: e != null ? _reason.text.trim() : null,
      allergenCodes: List.unmodifiable(_allergenCodes),
    ));
  }

  Widget _field(TextEditingController c, String label, {Key? key, String? helper, bool number = false, String? suffix}) {
    return TextField(
      key: key,
      controller: c,
      keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
      inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        suffixText: suffix,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  Widget _dropdown<T>(String label, T? value, List<T?> items, String Function(T?) itemLabel,
      ValueChanged<T?> onChanged, {Key? key}) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T?>(
          key: key,
          isExpanded: true,
          value: value,
          items: [for (final i in items) DropdownMenuItem(value: i, child: Text(itemLabel(i)))],
          onChanged: (v) => setState(() => onChanged(v)),
        ),
      ),
    );
  }

  /// The allergens this product contains, which is what an allergy on a
  /// patient's record is matched against when it is prescribed.
  Widget _allergenSection() {
    final suggested = _suggestedAllergens.where((c) => !_allergenCodes.contains(c)).toList();
    return InputDecorator(
      decoration: const InputDecoration(
        labelText: 'Allergens it contains',
        helperText: 'Each ingredient, so prescribing can check it against the patient\'s allergies.',
        border: OutlineInputBorder(),
        isDense: true,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_allergenCodes.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 6),
              child: Text(
                'None tagged: allergies will be matched on the name only.',
                style: TextStyle(fontSize: 12, color: Color(0xFFD97706)),
              ),
            ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final code in _allergenCodes)
                InputChip(
                  key: Key('dp-allergen-$code'),
                  label: Text(_catalog.describe(code), style: const TextStyle(fontSize: 12)),
                  onDeleted: () => setState(() => _allergenCodes.remove(code)),
                ),
            ],
          ),
          if (suggested.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: TextButton.icon(
                key: const Key('dp-allergen-suggest'),
                icon: const Icon(LucideIcons.sparkles, size: 14),
                label: Text(
                  'Add ${suggested.map((c) => _catalog.byCode(c)?.name ?? c).join(', ')} from the name',
                  style: const TextStyle(fontSize: 12),
                ),
                onPressed: () => setState(() => _allergenCodes.addAll(suggested)),
              ),
            ),
          const SizedBox(height: 6),
          Autocomplete<Allergen>(
            key: const Key('dp-allergen-search'),
            displayStringForOption: (a) => a.name,
            optionsBuilder: (v) => _catalog
                .search(v.text)
                .where((a) => a.kind.isDrug && !_allergenCodes.contains(a.code)),
            onSelected: (a) => setState(() => _allergenCodes.add(a.code)),
            fieldViewBuilder: (context, controller, focusNode, onSubmitted) => TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: const InputDecoration(
                hintText: 'Add an ingredient or excipient',
                prefixIcon: Icon(LucideIcons.search, size: 14),
                isDense: true,
                border: InputBorder.none,
              ),
              onSubmitted: (_) {
                onSubmitted();
                controller.clear();
              },
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    Widget pair(Widget a, Widget b) =>
        Row(children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
    return AlertDialog(
      title: Text(editing ? 'Edit ${widget.existing!.label}' : 'Add a Product'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _field(_generic, 'Generic name *', key: const Key('dp-generic')),
              const SizedBox(height: 12),
              pair(
                _dropdown<DrugForm>('Form *', _form, DrugForm.values, (f) => f!.displayName,
                    (f) => _form = f ?? _form),
                _field(_strength, 'Strength *', key: const Key('dp-strength'), helper: 'e.g. 500 mg'),
              ),
              const SizedBox(height: 12),
              pair(
                _dropdown<String>('Prescribed in *', _doseUnit, DrugFormulary.doseUnits, (u) => u!,
                    (u) => _doseUnit = u ?? _doseUnit),
                _field(_dispensingUnit, 'Dispensed as *', key: const Key('dp-dispensing-unit'),
                    helper: 'tablet, vial, ampoule'),
              ),
              const SizedBox(height: 12),
              const Text('Routes * (the first ticked is the default)', style: TextStyle(fontSize: 12)),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final r in DrugFormulary.routes)
                    FilterChip(
                      key: Key('dp-route-$r'),
                      label: Text(
                        _routes.isNotEmpty && _routes.first == r ? '$r (default)' : r,
                        style: const TextStyle(fontSize: 12),
                      ),
                      selected: _routes.contains(r),
                      onSelected: (on) => setState(() => on ? _routes.add(r) : _routes.remove(r)),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              pair(
                _field(_maxDaily, 'Max a day', key: const Key('dp-max-daily'), number: true, suffix: _doseUnit),
                _field(_packSize, 'Pack size', key: const Key('dp-pack-size'), number: true),
              ),
              const SizedBox(height: 12),
              _dropdown<DrugStorage>('Storage', _storage, [null, ...DrugStorage.values],
                  (s) => s?.displayName ?? 'Not specified', (s) => _storage = s),
              const SizedBox(height: 12),
              _dropdown<TherapeuticClass>('Therapeutic class', _therapeuticClass, TherapeuticClass.values,
                  (c) => c!.displayName, (c) => _therapeuticClass = c ?? TherapeuticClass.other),
              const SizedBox(height: 12),
              _allergenSection(),
              const SizedBox(height: 12),
              pair(
                _field(_brand, 'Brand name'),
                _field(_code, 'Item code'),
              ),
              CheckboxListTile(
                key: const Key('dp-controlled'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('Controlled drug'),
                value: _isControlled,
                onChanged: (v) => setState(() => _isControlled = v ?? false),
              ),
              CheckboxListTile(
                key: const Key('dp-high-alert'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('High-alert medicine'),
                value: _isHighAlert,
                onChanged: (v) => setState(() => _isHighAlert = v ?? false),
              ),
              if (editing) ...[
                const SizedBox(height: 12),
                _field(_reason, 'Reason for the change *', key: const Key('dp-reason')),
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
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
