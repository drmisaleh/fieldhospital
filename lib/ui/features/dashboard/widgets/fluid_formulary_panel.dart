import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Settings panel for the fluid formulary (docs/fluid-therapy-design.md
/// §3.6): the fluids, colloids and blood components offered when
/// prescribing. Anyone can read it; configure_facility adds, edits, archives
/// and reactivates, each with a reason that goes to the audit trail.
/// Archived fluids stay, so orders that named them still resolve.
class FluidFormularyPanel extends StatelessWidget {
  const FluidFormularyPanel({super.key});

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
                        const Icon(LucideIcons.droplets, size: 22, color: Color(0xFF0891B2)),
                        const SizedBox(width: 8),
                        Text(
                          'IV Fluid & Blood Formulary',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'The fluids, colloids and blood components offered when prescribing. '
                      'Archived fluids stay on the orders that used them.',
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
              if (canEdit)
                ElevatedButton.icon(
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: const Text('Add Fluid', style: TextStyle(fontSize: 12)),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0891B2),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  ),
                  onPressed: () => _edit(context, patientCtrl),
                ),
            ],
          ),
          const Divider(height: 32),
          Obx(() {
            final products = patientCtrl.fluidProducts.toList();
            if (products.isEmpty) {
              return const Text(
                'The formulary has not loaded; prescribing offers the built-in list.',
                style: TextStyle(fontSize: 13, color: Colors.grey, fontStyle: FontStyle.italic),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final fluidClass in FluidClass.values)
                  if (products.any((p) => p.fluidClass == fluidClass)) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 4),
                      child: Text(
                        fluidClass.displayName.toUpperCase(),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                          color: isDark ? Colors.white54 : const Color(0xFF64748B),
                        ),
                      ),
                    ),
                    for (final p in products.where((p) => p.fluidClass == fluidClass))
                      _row(context, patientCtrl, p, canEdit, isDark),
                  ],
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
    FluidProduct p,
    bool canEdit,
    bool isDark,
  ) {
    final volumes = p.component != null
        ? '${p.volumesMl.isEmpty ? '?' : _fmt(p.volumesMl.first)} mL a unit'
        : '${p.volumesMl.map(_fmt).join(' / ')} mL';
    final contents = [
      if (p.concentrationPercent != null) '${_fmt(p.concentrationPercent!)}%',
      if (p.sodiumMmolPerL != null) 'Na ${_fmt(p.sodiumMmolPerL!)}',
      if (p.potassiumMmolPerL != null) 'K ${_fmt(p.potassiumMmolPerL!)}',
      if (p.chlorideMmolPerL != null) 'Cl ${_fmt(p.chlorideMmolPerL!)}',
      if (p.glucoseGPerL != null) 'glucose ${_fmt(p.glucoseGPerL!)} g/L',
      if (p.osmolarity != null) '${_fmt(p.osmolarity!)} mOsm/L',
    ].join(' · ');
    return Padding(
      key: ValueKey('fluid-product-${p.id.isEmpty ? p.name : p.id}'),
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
                        p.name,
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                          color: p.isActive ? null : Colors.grey,
                          decoration: p.isActive ? null : TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                    if (!p.isActive) ...[
                      const SizedBox(width: 8),
                      const Text('Archived', style: TextStyle(fontSize: 11, color: Colors.grey)),
                    ],
                    if (p.isHes) ...[
                      const SizedBox(width: 8),
                      const Text('Needs justification',
                          style: TextStyle(fontSize: 11, color: Color(0xFFDC2626))),
                    ],
                  ],
                ),
                Text(
                  [volumes, if (contents.isNotEmpty) contents].join('  ·  '),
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

  Future<void> _edit(BuildContext context, PatientController ctrl, [FluidProduct? existing]) async {
    final taken = {
      for (final p in ctrl.fluidProducts)
        if (p.id != existing?.id) p.name.trim().toLowerCase(),
    };
    final result = await showDialog<FluidProductEdit>(
      context: context,
      builder: (_) => FluidProductDialog(existing: existing, takenNames: taken),
    );
    if (result == null) return;
    if (existing == null) {
      await ctrl.addFluidProduct(result.product);
    } else {
      await ctrl.updateFluidProduct(result.product, reason: result.reason ?? 'Formulary entry updated');
    }
  }

  Future<void> _setActive(
    BuildContext context,
    PatientController ctrl,
    FluidProduct p,
    bool active,
  ) async {
    final reasonCtrl = TextEditingController();
    final reason = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(active ? 'Reactivate ${p.name}?' : 'Archive ${p.name}?'),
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
    await ctrl.setFluidProductActive(p, active: active, reason: reason);
  }
}

/// What [FluidProductDialog] returns: the fluid as entered, and for an edit
/// the reason for the change.
class FluidProductEdit {
  final FluidProduct product;
  final String? reason;

  const FluidProductEdit(this.product, {this.reason});
}

/// Adds or edits one formulary fluid. [takenNames] (lower case) are the
/// other fluids' names, which a name may not repeat.
class FluidProductDialog extends StatefulWidget {
  final FluidProduct? existing;
  final Set<String> takenNames;

  const FluidProductDialog({super.key, this.existing, this.takenNames = const {}});

  @override
  State<FluidProductDialog> createState() => _FluidProductDialogState();
}

class _FluidProductDialogState extends State<FluidProductDialog> {
  late final TextEditingController _name;
  late final TextEditingController _volumes;
  late final TextEditingController _concentration;
  late final TextEditingController _sodium;
  late final TextEditingController _potassium;
  late final TextEditingController _chloride;
  late final TextEditingController _glucose;
  late final TextEditingController _osmolarity;
  final _reason = TextEditingController();
  late FluidClass _class;
  BloodComponent? _component;
  late bool _isHes;
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    String text(double? v) => v == null ? '' : _fmt(v);
    _name = TextEditingController(text: e?.name ?? '');
    _volumes = TextEditingController(text: e?.volumesMl.map(_fmt).join(', ') ?? '');
    _concentration = TextEditingController(text: text(e?.concentrationPercent));
    _sodium = TextEditingController(text: text(e?.sodiumMmolPerL));
    _potassium = TextEditingController(text: text(e?.potassiumMmolPerL));
    _chloride = TextEditingController(text: text(e?.chlorideMmolPerL));
    _glucose = TextEditingController(text: text(e?.glucoseGPerL));
    _osmolarity = TextEditingController(text: text(e?.osmolarity));
    _class = e?.fluidClass ?? FluidClass.crystalloidIsotonic;
    _component = e?.component;
    _isHes = e?.isHes ?? false;
  }

  @override
  void dispose() {
    for (final c in [
      _name, _volumes, _concentration, _sodium, _potassium, _chloride, _glucose, _osmolarity, _reason,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c) => double.tryParse(c.text.trim());

  void _save() {
    final name = _name.text.trim();
    final volumes = _volumes.text
        .split(RegExp(r'[,/\s]+'))
        .where((s) => s.isNotEmpty)
        .map(double.tryParse)
        .toList();
    String? error;
    if (name.isEmpty) {
      error = 'Enter a name.';
    } else if (widget.takenNames.contains(name.toLowerCase())) {
      error = 'A fluid called "$name" is already in the formulary.';
    } else if (volumes.isEmpty || volumes.any((v) => v == null || v <= 0)) {
      error = 'Enter the volumes in mL, e.g. 500, 1000.';
    } else if (_class == FluidClass.bloodComponent && _component == null) {
      error = 'Choose the blood component.';
    } else if (_class == FluidClass.albumin && (_num(_concentration) ?? 0) <= 0) {
      error = 'Enter the albumin concentration (%).';
    } else if (widget.existing != null && _reason.text.trim().isEmpty) {
      error = 'Give a reason for the change.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final e = widget.existing;
    Navigator.of(context).pop(FluidProductEdit(
      FluidProduct(
        name,
        _class,
        [for (final v in volumes) v!],
        id: e?.id ?? '',
        component: _class == FluidClass.bloodComponent ? _component : null,
        concentrationPercent: _class == FluidClass.albumin ? _num(_concentration) : null,
        isHes: _class == FluidClass.colloidSynthetic && _isHes,
        sodiumMmolPerL: _num(_sodium),
        potassiumMmolPerL: _num(_potassium),
        chlorideMmolPerL: _num(_chloride),
        glucoseGPerL: _num(_glucose),
        osmolarity: _num(_osmolarity),
        isActive: e?.isActive ?? true,
        sortOrder: e?.sortOrder ?? 1000,
        createdAt: e?.createdAt,
        history: e?.history ?? const [],
      ),
      reason: e != null ? _reason.text.trim() : null,
    ));
  }

  Widget _numberField(TextEditingController c, String label, {String? suffix, Key? key}) {
    return TextField(
      key: key,
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      decoration: InputDecoration(
        labelText: label,
        suffixText: suffix,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  Widget _dropdown<T>(String label, T? value, List<T> items, String Function(T) itemLabel,
      ValueChanged<T> onChanged) {
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          isExpanded: true,
          value: value,
          items: [for (final i in items) DropdownMenuItem(value: i, child: Text(itemLabel(i)))],
          onChanged: (v) {
            if (v != null) setState(() => onChanged(v));
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    Widget pair(Widget a, Widget b) =>
        Row(children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
    return AlertDialog(
      title: Text(editing ? 'Edit ${widget.existing!.name}' : 'Add a Fluid'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('fp-name'),
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Name *',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              _dropdown<FluidClass>('Type *', _class,
                  FluidClass.values.where((c) => c != FluidClass.parenteralNutrition).toList(),
                  (c) => c.displayName, (c) => _class = c),
              if (_class == FluidClass.bloodComponent) ...[
                const SizedBox(height: 12),
                _dropdown<BloodComponent>('Component *', _component, BloodComponent.values,
                    (c) => c.displayName, (c) => _component = c),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const Key('fp-volumes'),
                controller: _volumes,
                decoration: InputDecoration(
                  labelText: _class == FluidClass.bloodComponent
                      ? 'Volume of one unit (mL) *'
                      : 'Bag sizes (mL) *',
                  helperText: _class == FluidClass.bloodComponent ? null : 'e.g. 500, 1000',
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              if (_class == FluidClass.albumin) ...[
                const SizedBox(height: 12),
                _numberField(_concentration, 'Concentration *', suffix: '%'),
              ],
              if (_class == FluidClass.colloidSynthetic)
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Hydroxyethyl starch (needs a written justification)'),
                  value: _isHes,
                  onChanged: (v) => setState(() => _isHes = v ?? false),
                ),
              if (_class != FluidClass.bloodComponent) ...[
                const SizedBox(height: 12),
                pair(_numberField(_sodium, 'Sodium', suffix: 'mmol/L'),
                    _numberField(_potassium, 'Potassium', suffix: 'mmol/L')),
                const SizedBox(height: 12),
                pair(_numberField(_chloride, 'Chloride', suffix: 'mmol/L'),
                    _numberField(_glucose, 'Glucose', suffix: 'g/L')),
                const SizedBox(height: 12),
                _numberField(_osmolarity, 'Osmolarity', suffix: 'mOsm/L'),
              ],
              if (editing) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('fp-reason'),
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
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
