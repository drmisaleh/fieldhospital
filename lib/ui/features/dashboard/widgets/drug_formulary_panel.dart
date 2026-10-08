import 'package:flutter/material.dart';
import '../../patient/widgets/witness_badge_check.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/allergen_catalog.dart';
import '../../../../data/models/drug.dart';
import '../../../../data/models/drug_product.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Settings panel for the drug formulary (docs/pharmacy-portal-design.md
/// §3.1): the drugs, and under each the products the hospital stocks, which
/// are what is offered when prescribing. Anyone can read it;
/// configure_facility adds and edits drugs and products and archives and
/// reactivates products, each with a reason that goes to the audit trail.
/// Archived products stay, so orders that named them still resolve.
class DrugFormularyPanel extends StatefulWidget {
  const DrugFormularyPanel({super.key});

  @override
  State<DrugFormularyPanel> createState() => _DrugFormularyPanelState();
}

class _DrugFormularyPanelState extends State<DrugFormularyPanel> {
  final _filter = TextEditingController();
  bool _showArchived = false;
  TherapeuticClass? _class;

  /// The drugs whose reference text is open, by [Drug.key].
  final Set<String> _infoOpen = {};

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  bool _productMatches(DrugProduct p, String q) =>
      p.label.toLowerCase().contains(q) ||
      (p.brandName?.toLowerCase().contains(q) ?? false) ||
      (p.code?.toLowerCase().contains(q) ?? false);

  /// [g] as the filter shows it: all its products when its name or class
  /// matches, else the products that do; null when nothing does.
  DrugGroup? _filtered(DrugGroup g, String q) {
    if (_class != null && g.therapeuticClass != _class) return null;
    if (q.isEmpty ||
        g.name.toLowerCase().contains(q) ||
        g.therapeuticClass.displayName.toLowerCase().contains(q)) {
      return g;
    }
    final products = g.products.where((p) => _productMatches(p, q)).toList();
    return products.isEmpty ? null : DrugGroup(name: g.name, drug: g.drug, products: products);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final patientCtrl = Get.find<PatientController>();
    final canEdit = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().canAny([AppPermissions.configureFacility]);

    return AppCard(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppSectionHeader(
            title: 'Drug Formulary',
            icon: LucideIcons.pill,
            tintTitle: false,
            subtitle: 'Each drug, and under it the forms the hospital stocks: what is offered when '
                'prescribing and what the pharmacy dispenses. Archived forms stay on the orders that used them.',
            trailing: canEdit
                ? FilledButton.icon(
                    key: const Key('formulary-add-drug'),
                    icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                    label: const Text('Add drug'),
                    onPressed: () => _addDrug(context, patientCtrl),
                  )
                : null,
          ),
          const SizedBox(height: AppSpacing.lg),
          AppSearchField(
            key: const Key('drug-filter'),
            controller: _filter,
            hintText: 'Filter by drug, class, strength, brand or code',
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.md),
          Obx(() {
            final products = patientCtrl.drugProducts.toList();
            final drugs = patientCtrl.drugs.toList();
            // Rows are built here; reading the tags is what redraws them
            // when a product is tagged.
            patientCtrl.drugProductAllergens.length;
            patientCtrl.drugAllergens.length;
            if (products.isEmpty && drugs.isEmpty) {
              return const AppEmptyState(
                icon: LucideIcons.pill,
                title: 'The drug formulary has not loaded',
                message: 'Prescribers can still type a medicine by name.',
              );
            }
            final all = DrugFormulary.groups(products, drugs: drugs, includeArchived: _showArchived);
            final classes = {
              for (final g in DrugFormulary.groups(products, drugs: drugs, includeArchived: true)) g.therapeuticClass,
            }.toList()
              ..sort((a, b) => a.index.compareTo(b.index));
            final q = _filter.text.trim().toLowerCase();
            final shown = [for (final g in all) ?_filtered(g, q)];
            final formCount = shown.fold(0, (n, g) => n + g.products.length);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ChoiceChip(
                      key: const Key('drug-class-all'),
                      label: const Text('All classes'),
                      selected: _class == null,
                      onSelected: (_) => setState(() => _class = null),
                    ),
                    for (final c in classes)
                      ChoiceChip(
                        key: Key('drug-class-${c.name}'),
                        label: Text(c.displayName),
                        selected: _class == c,
                        onSelected: (_) => setState(() => _class = _class == c ? null : c),
                      ),
                    FilterChip(
                      key: const Key('drug-show-archived'),
                      label: const Text('Show archived'),
                      selected: _showArchived,
                      onSelected: (v) => setState(() => _showArchived = v),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.md),
                Text(
                  '${shown.length} ${shown.length == 1 ? 'drug' : 'drugs'}, '
                  '$formCount ${formCount == 1 ? 'form' : 'forms'}',
                  style: context.text.caption,
                ),
                const SizedBox(height: AppSpacing.sm),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                    child: Text('Nothing matches.', style: context.text.bodySmall.copyWith(color: colors.textMuted)),
                  )
                else
                  for (final g in shown) _drugCard(context, patientCtrl, g, canEdit),
              ],
            );
          }),
        ],
      ),
    );
  }

  /// One drug: its name, class, ceiling and flags, its reference text when
  /// opened, and its forms.
  Widget _drugCard(BuildContext context, PatientController ctrl, DrugGroup g, bool canEdit) {
    final colors = context.colors;
    final drug = g.drug;
    final key = g.name.trim().toLowerCase();
    final infoOpen = _infoOpen.contains(key);
    final activeForms = g.products.where((p) => p.isActive).length;
    final contains = [
      for (final c in drug == null ? const <String>[] : ctrl.drugAllergens[drug.id] ?? const <String>[])
        ctrl.allergyCatalog.describe(c),
    ];
    final summary = [
      if (contains.isNotEmpty) 'contains ${contains.join(', ')}',
      g.products.isEmpty
          ? 'No forms yet'
          : '$activeForms ${activeForms == 1 ? 'form' : 'forms'}'
              '${g.products.length > activeForms ? ', ${g.products.length - activeForms} archived' : ''}',
      if (drug?.maxDailyLabel != null) 'max ${drug!.maxDailyLabel} (all forms)',
    ].join('  ·  ');
    return Padding(
      key: ValueKey('drug-group-$key'),
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: AppCard(
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: AppInsets.card,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Wrap(
                        spacing: AppSpacing.sm,
                        runSpacing: AppSpacing.xs,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(g.name, style: context.text.cardTitle),
                          AppBadge.neutral(context, g.therapeuticClass.displayName),
                          if (g.isControlled) AppBadge(label: 'Controlled', color: colors.dangerStrong),
                          if (g.isHighAlert) AppBadge(label: 'High alert', color: colors.warningStrong),
                          if (!g.isActive && g.products.isNotEmpty) AppBadge.neutral(context, 'Archived'),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(summary, style: context.text.caption),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (drug != null && (drug.hasInfo || canEdit))
                        TextButton.icon(
                          key: ValueKey('drug-info-$key'),
                          style: AppButtonStyles.dense(),
                          icon: Icon(infoOpen ? LucideIcons.chevronUp : LucideIcons.bookOpen, size: AppDimensions.iconXs),
                          label: Text(drug.hasInfo ? 'About' : 'No notes'),
                          onPressed: () => setState(() => infoOpen ? _infoOpen.remove(key) : _infoOpen.add(key)),
                        ),
                      if (canEdit && drug != null) ...[
                        IconButton(
                          key: ValueKey('drug-edit-$key'),
                          tooltip: 'Edit ${g.name}',
                          icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconSm),
                          onPressed: () => _editDrug(context, ctrl, drug),
                        ),
                        TextButton.icon(
                          key: ValueKey('drug-add-form-$key'),
                          style: AppButtonStyles.dense(),
                          icon: const Icon(LucideIcons.plus, size: AppDimensions.iconXs),
                          label: const Text('Add form'),
                          onPressed: () => _editProduct(context, ctrl, drug: drug),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            if (infoOpen && drug != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.md),
                child: AppInset(
                  key: ValueKey('drug-info-body-$key'),
                  child: drug.hasInfo
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            for (final (heading, text) in drug.info) ...[
                              Text(heading, style: context.text.label),
                              const SizedBox(height: AppSpacing.xxs),
                              Text(text, style: context.text.bodySmall),
                              const SizedBox(height: AppSpacing.sm),
                            ],
                          ],
                        )
                      : Text(
                          'Nothing written yet. Edit the drug to add its indications, dosing, '
                          'contraindications, cautions and interactions.',
                          style: context.text.bodySmall,
                        ),
                ),
              ),
            for (final p in g.products) ...[
              Divider(height: 1, thickness: 1, color: colors.divider),
              _productRow(context, ctrl, p, drug, canEdit),
            ],
          ],
        ),
      ),
    );
  }

  Widget _productRow(BuildContext context, PatientController ctrl, DrugProduct p, Drug? drug, bool canEdit) {
    final colors = context.colors;
    final details = [
      p.routes.join(', '),
      'dispensed by ${p.dispensingUnit}${p.packSize != null ? ' (pack of ${p.packSize})' : ''}',
      if (p.storage != null) p.storage!.displayName.toLowerCase(),
      if (p.brandName != null) p.brandName!,
      if (p.code != null) 'code ${p.code}',
    ].join('  ·  ');
    return Padding(
      key: ValueKey('drug-product-${p.id.isEmpty ? p.identityKey : p.id}'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg, vertical: AppSpacing.sm),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    p.formulation.isEmpty ? p.label : p.formulation,
                    style: context.text.clinicalValue.copyWith(
                      color: p.isActive ? null : colors.textMuted,
                      decoration: p.isActive ? null : TextDecoration.lineThrough,
                    ),
                  ),
                  if (!p.isActive) AppBadge.neutral(context, 'Archived'),
                  if (p.isControlled) AppBadge(label: 'Controlled', color: colors.dangerStrong),
                  if (p.isHighAlert) AppBadge(label: 'High alert', color: colors.warningStrong),
                  if (p.isActive &&
                      (ctrl.drugProductAllergens[p.id] ?? const []).isEmpty &&
                      (ctrl.drugAllergens[p.drugId] ?? const []).isEmpty)
                    AppBadge.neutral(context, 'No allergen tags'),
                  for (final code in ctrl.drugProductAllergens[p.id] ?? const <String>[])
                    AppBadge.neutral(context, '+ ${ctrl.allergyCatalog.describe(code)}'),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(details, style: context.text.caption),
            ],
          ),
          if (canEdit)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Edit ${p.label}',
                  icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconSm),
                  onPressed: () => _editProduct(context, ctrl, drug: drug, existing: p),
                ),
                TextButton(
                  style: AppButtonStyles.dense(),
                  onPressed: () => _setActive(context, ctrl, p, !p.isActive),
                  child: Text(p.isActive ? 'Archive' : 'Reactivate'),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Set<String> _takenDrugNames(PatientController ctrl, [Drug? except]) => {
        for (final d in ctrl.drugs)
          if (d.id != except?.id) d.key,
      };

  /// A new drug, then its first form.
  Future<void> _addDrug(BuildContext context, PatientController ctrl) async {
    final result = await showDialog<DrugEdit>(
      context: context,
      builder: (_) => DrugDialog(takenNames: _takenDrugNames(ctrl), catalog: ctrl.allergyCatalog),
    );
    if (result == null) return;
    final id = await ctrl.addDrug(result.drug, allergenCodes: result.allergenCodes);
    if (id == null || !context.mounted) return;
    await _editProduct(context, ctrl, drug: result.drug.copyWith(id: id));
  }

  Future<void> _editDrug(BuildContext context, PatientController ctrl, Drug drug) async {
    final result = await showDialog<DrugEdit>(
      context: context,
      builder: (_) => DrugDialog(
        existing: drug,
        takenNames: _takenDrugNames(ctrl, drug),
        allergenCodes: [...?ctrl.drugAllergens[drug.id]],
        catalog: ctrl.allergyCatalog,
      ),
    );
    if (result == null) return;
    await ctrl.updateDrug(result.drug, reason: result.reason ?? 'Drug updated', allergenCodes: result.allergenCodes);
  }

  Future<void> _editProduct(
    BuildContext context,
    PatientController ctrl, {
    Drug? drug,
    DrugProduct? existing,
  }) async {
    final taken = {
      for (final p in ctrl.drugProducts)
        if (p.id != existing?.id) p.identityKey,
    };
    final result = await showDialog<DrugProductEdit>(
      context: context,
      builder: (_) => DrugProductDialog(
        drug: drug,
        drugAllergenCodes: [...?ctrl.drugAllergens[drug?.id]],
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
      // A controlled drug stops being controlled through its own witnessed
      // step first; the rest of the edit follows it.
      final release = result.releaseWitnessAttestationId;
      if (release != null &&
          !await ctrl.releaseControlledProduct(existing,
              reason: result.reason ?? 'No longer controlled', witnessAttestationId: release)) {
        return;
      }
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

  /// The witness's badge-and-PIN check when a controlled drug stops being
  /// controlled (release_controlled_product, 20261220200006).
  final String? releaseWitnessAttestationId;

  const DrugProductEdit(this.product, {this.reason, this.allergenCodes = const [], this.releaseWitnessAttestationId});
}

/// Adds or edits one formulary product. [takenKeys] are the other products'
/// [DrugProduct.identityKey]s, which a product may not repeat.
/// [allergenCodes] are its current allergen tags, chosen from [catalog].
/// Given its [drug], it is a form of that drug: the name, class and daily
/// ceiling are the drug's and are not asked for. Without one, the product is
/// named here and the database links it to the drug of that name.
class DrugProductDialog extends StatefulWidget {
  final Drug? drug;

  /// What [drug] contains, which every form inherits.
  final List<String> drugAllergenCodes;
  final DrugProduct? existing;
  final Set<String> takenKeys;
  final List<String> allergenCodes;
  final AllergyCatalog? catalog;

  const DrugProductDialog({
    super.key,
    this.drug,
    this.drugAllergenCodes = const [],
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

  /// A controlled drug being made uncontrolled, and its witness.
  bool get _releasing => (widget.existing?.isControlled ?? false) && !_isControlled;
  String? _releaseWitness;
  late bool _isHighAlert;
  late TherapeuticClass _therapeuticClass;
  late final List<String> _allergenCodes = [...widget.allergenCodes];
  late final AllergyCatalog _catalog = widget.catalog ?? AllergyCatalog.seeded;
  String? _error;

  /// What the generic name says the product contains, for a product with
  /// no tags yet: "Amoxicillin + clavulanic acid" is both.
  List<String> get _suggestedAllergens => [
        for (final c in _catalog.resolveCodes(widget.drug?.name ?? _generic.text, collapse: false))
          if (_catalog.byCode(c)?.kind == AllergenKind.drugIngredient) c,
      ];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    // The allergen suggestion follows the name as it is typed.
    _generic = TextEditingController(text: widget.drug?.name ?? e?.genericName ?? '')
      ..addListener(() => setState(() {}));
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
    _therapeuticClass = widget.drug?.therapeuticClass ?? e?.therapeuticClass ?? TherapeuticClass.other;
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
    final drug = widget.drug;
    // A form of a drug keeps whatever ceiling it had; the drug's comes first.
    final maxDaily = drug == null ? double.tryParse(maxText) : widget.existing?.maxDailyDose;
    final e = widget.existing;
    final product = DrugProduct(
      id: e?.id ?? '',
      code: _text(_code),
      drugId: drug?.id ?? e?.drugId,
      genericName: drug?.name ?? generic,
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
    } else if (drug == null && maxText.isNotEmpty && (maxDaily == null || maxDaily <= 0)) {
      error = 'The daily maximum must be a number above zero.';
    } else if (e != null && _reason.text.trim().isEmpty) {
      error = 'Give a reason for the change.';
    } else if (_releasing && _releaseWitness == null) {
      error = 'A controlled drug stops being controlled with a witness: ask them to scan their badge.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(DrugProductEdit(
      product,
      reason: e != null ? _reason.text.trim() : null,
      allergenCodes: List.unmodifiable(_allergenCodes),
      releaseWitnessAttestationId: _releasing ? _releaseWitness : null,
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
  /// patient's record is matched against when it is prescribed. A form of a
  /// drug lists only what it adds: the drug's own are on the drug.
  Widget _allergenSection() {
    final drug = widget.drug;
    if (drug == null) {
      return AllergenTagsField(
        keyPrefix: 'dp',
        codes: _allergenCodes,
        catalog: _catalog,
        suggested: _suggestedAllergens,
        label: 'Allergens it contains',
        helper: 'Each ingredient, so prescribing can check it against the patient\'s allergies.',
        emptyNote: 'None tagged: allergies will be matched on the name only.',
        onChanged: () => setState(() {}),
      );
    }
    final inherited = widget.drugAllergenCodes.map(_catalog.describe).join(', ');
    return AllergenTagsField(
      keyPrefix: 'dp',
      codes: _allergenCodes,
      catalog: _catalog,
      label: 'Further allergens in this form',
      helper: inherited.isEmpty
          ? 'What this form adds, such as an excipient or a latex stopper. ${drug.name} itself has no allergens tagged yet.'
          : 'Every form contains $inherited. Add only what this form adds, such as an excipient or a latex stopper.',
      onChanged: () => setState(() {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final drug = widget.drug;
    Widget pair(Widget a, Widget b) =>
        Row(children: [Expanded(child: a), const SizedBox(width: 12), Expanded(child: b)]);
    return AlertDialog(
      title: Text(editing
          ? 'Edit ${widget.existing!.label}'
          : drug != null
              ? 'Add a form of ${drug.name}'
              : 'Add a Product'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (drug == null) ...[
                _field(_generic, 'Generic name *', key: const Key('dp-generic')),
                const SizedBox(height: 12),
              ] else ...[
                Text(
                  'A form of ${drug.name}. Its class and daily maximum are the drug\'s.',
                  key: const Key('dp-drug'),
                  style: context.text.bodySmall,
                ),
                const SizedBox(height: 12),
              ],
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
              if (drug == null)
                pair(
                  _field(_maxDaily, 'Max a day', key: const Key('dp-max-daily'), number: true, suffix: _doseUnit),
                  _field(_packSize, 'Pack size', key: const Key('dp-pack-size'), number: true),
                )
              else
                _field(_packSize, 'Pack size', key: const Key('dp-pack-size'), number: true),
              const SizedBox(height: 12),
              _dropdown<DrugStorage>('Storage', _storage, [null, ...DrugStorage.values],
                  (s) => s?.displayName ?? 'Not specified', (s) => _storage = s),
              const SizedBox(height: 12),
              if (drug == null) ...[
                _dropdown<TherapeuticClass>('Therapeutic class', _therapeuticClass, TherapeuticClass.values,
                    (c) => c!.displayName, (c) => _therapeuticClass = c ?? TherapeuticClass.other),
                const SizedBox(height: 12),
              ],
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
              if (_releasing) ...[
                const SizedBox(height: AppSpacing.sm),
                WitnessBadgeCheck(
                  key: const Key('dp-release-witness'),
                  orderId: widget.existing!.id,
                  purpose: 'pharmacy',
                  required: true,
                  label: 'Witness: it is no longer controlled',
                  onChanged: (a) => setState(() => _releaseWitness = a?.id),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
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

/// What [DrugDialog] returns: the drug as entered and, for an edit, the
/// reason for the change.
class DrugEdit {
  final Drug drug;
  final String? reason;

  /// What the drug contains, every form of it included.
  final List<String> allergenCodes;

  const DrugEdit(this.drug, {this.reason, this.allergenCodes = const []});
}

/// Adds or edits a drug: its name, class, 24-hour ceiling across every form,
/// and its reference text. [takenNames] are the other drugs' [Drug.key]s,
/// which a drug may not repeat.
class DrugDialog extends StatefulWidget {
  final Drug? existing;
  final Set<String> takenNames;

  /// Its current allergen tags, chosen from [catalog].
  final List<String> allergenCodes;
  final AllergyCatalog? catalog;

  const DrugDialog({
    super.key,
    this.existing,
    this.takenNames = const {},
    this.allergenCodes = const [],
    this.catalog,
  });

  @override
  State<DrugDialog> createState() => _DrugDialogState();
}

class _DrugDialogState extends State<DrugDialog> {
  late final Drug? _e = widget.existing;
  late final _name = TextEditingController(text: _e?.name ?? '');
  late final _maxDaily = TextEditingController(text: _e?.maxDailyDose == null ? '' : _fmt(_e!.maxDailyDose!));
  late final _indications = TextEditingController(text: _e?.indications ?? '');
  late final _dosing = TextEditingController(text: _e?.dosing ?? '');
  late final _contraindications = TextEditingController(text: _e?.contraindications ?? '');
  late final _cautions = TextEditingController(text: _e?.cautions ?? '');
  late final _interactions = TextEditingController(text: _e?.interactions ?? '');
  final _reason = TextEditingController();
  late TherapeuticClass _class = _e?.therapeuticClass ?? TherapeuticClass.other;
  late String _maxUnit = _e?.maxDailyDoseUnit ?? 'mg';
  late final List<String> _allergenCodes = [...widget.allergenCodes];
  late final AllergyCatalog _catalog = widget.catalog ?? AllergyCatalog.seeded;
  String? _error;

  @override
  void initState() {
    super.initState();
    // The allergen suggestion follows the name as it is typed.
    _name.addListener(() => setState(() {}));
  }

  /// What the name says the drug contains: "Amoxicillin + clavulanic acid"
  /// is both.
  List<String> get _suggestedAllergens => [
        for (final c in _catalog.resolveCodes(_name.text, collapse: false))
          if (_catalog.byCode(c)?.kind == AllergenKind.drugIngredient) c,
      ];

  @override
  void dispose() {
    for (final c in [_name, _maxDaily, _indications, _dosing, _contraindications, _cautions, _interactions, _reason]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _text(TextEditingController c) {
    final s = c.text.trim();
    return s.isEmpty ? null : s;
  }

  void _save() {
    final name = _name.text.trim();
    final maxText = _maxDaily.text.trim();
    final max = double.tryParse(maxText);
    String? error;
    if (name.isEmpty) {
      error = 'Enter the drug\'s generic name.';
    } else if (widget.takenNames.contains(name.toLowerCase())) {
      error = '$name is already in the formulary.';
    } else if (maxText.isNotEmpty && (max == null || max <= 0)) {
      error = 'The daily maximum must be a number above zero.';
    } else if (_e != null && _reason.text.trim().isEmpty) {
      error = 'Give a reason for the change.';
    }
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(DrugEdit(
      Drug(
        id: _e?.id ?? '',
        name: name,
        therapeuticClass: _class,
        maxDailyDose: max,
        maxDailyDoseUnit: max == null ? null : _maxUnit,
        indications: _text(_indications),
        dosing: _text(_dosing),
        contraindications: _text(_contraindications),
        cautions: _text(_cautions),
        interactions: _text(_interactions),
        createdAt: _e?.createdAt,
        history: _e?.history ?? const [],
      ),
      reason: _e != null ? _reason.text.trim() : null,
      allergenCodes: List.unmodifiable(_allergenCodes),
    ));
  }

  Widget _field(TextEditingController c, String label, {Key? key, String? helper, bool number = false, int lines = 1}) =>
      TextField(
        key: key,
        controller: c,
        minLines: lines,
        maxLines: lines == 1 ? 1 : null,
        keyboardType: number
            ? const TextInputType.numberWithOptions(decimal: true)
            : (lines > 1 ? TextInputType.multiline : null),
        inputFormatters: number ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))] : null,
        decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2),
      );

  @override
  Widget build(BuildContext context) {
    final editing = _e != null;
    return AppDialog(
      title: editing ? 'Edit ${_e.name}' : 'Add a drug',
      subtitle: 'What is true of the medicine whatever its form. Its forms are added under it.',
      icon: LucideIcons.pill,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('drug-save'), onPressed: _save, child: const Text('Save')),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _field(_name, 'Generic name *', key: const Key('drug-name'),
              helper: editing ? 'Renaming it renames every form.' : 'e.g. Paracetamol, without the strength'),
          const SizedBox(height: AppSpacing.field),
          DropdownButtonFormField<TherapeuticClass>(
            key: const Key('drug-class'),
            initialValue: _class,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Therapeutic class'),
            items: [for (final c in TherapeuticClass.values) DropdownMenuItem(value: c, child: Text(c.displayName))],
            onChanged: (c) => setState(() => _class = c ?? TherapeuticClass.other),
          ),
          const SizedBox(height: AppSpacing.field),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.field,
            crossAxisAlignment: WrapCrossAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 160, maxWidth: 240),
                child: _field(_maxDaily, 'Max in 24 h, all forms', key: const Key('drug-max-daily'), number: true),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 120, maxWidth: 160),
                child: DropdownButtonFormField<String>(
                  key: const Key('drug-max-unit'),
                  initialValue: _maxUnit,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: [for (final u in DrugFormulary.doseUnits) DropdownMenuItem(value: u, child: Text(u))],
                  onChanged: (u) => setState(() => _maxUnit = u ?? _maxUnit),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.field),
          AllergenTagsField(
            keyPrefix: 'drug',
            codes: _allergenCodes,
            catalog: _catalog,
            suggested: _suggestedAllergens,
            label: 'Allergens it contains',
            helper: 'Its ingredients, which every form contains; prescribing checks them against the patient\'s '
                'allergies. A form adds its own, such as an excipient.',
            emptyNote: 'None tagged: allergies will be matched on the name only.',
            onChanged: () => setState(() {}),
          ),
          const SizedBox(height: AppSpacing.section),
          Text('About the drug', style: context.text.sectionTitle),
          const SizedBox(height: AppSpacing.xs),
          Text('Optional. Shown with the drug in the formulary.', style: context.text.caption),
          const SizedBox(height: AppSpacing.field),
          _field(_indications, 'Indications', key: const Key('drug-indications'), lines: 2),
          const SizedBox(height: AppSpacing.field),
          _field(_dosing, 'Dosing', key: const Key('drug-dosing'), lines: 2,
              helper: 'Usual adult and paediatric doses, loading doses, renal adjustment'),
          const SizedBox(height: AppSpacing.field),
          _field(_contraindications, 'Contraindications', key: const Key('drug-contraindications'), lines: 2),
          const SizedBox(height: AppSpacing.field),
          _field(_cautions, 'Cautions', key: const Key('drug-cautions'), lines: 2,
              helper: 'Renal and hepatic impairment, pregnancy and breastfeeding, the elderly'),
          const SizedBox(height: AppSpacing.field),
          _field(_interactions, 'Interactions', key: const Key('drug-interactions'), lines: 2),
          if (editing) ...[
            const SizedBox(height: AppSpacing.section),
            _field(_reason, 'Reason for the change *', key: const Key('drug-reason')),
          ],
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.field),
            Text(_error!, key: const Key('drug-error'), style: context.text.error),
          ],
        ],
      ),
    );
  }
}

/// The allergens a drug or a product contains, picked from [catalog]: chips
/// to take one off, one tap to add what the name suggests, and a search of
/// the catalog. Edits [codes] in place and calls [onChanged].
class AllergenTagsField extends StatelessWidget {
  final List<String> codes;
  final AllergyCatalog catalog;
  final List<String> suggested;
  final String label;
  final String helper;

  /// Said when nothing is tagged; nothing when null.
  final String? emptyNote;
  final VoidCallback onChanged;

  /// Starts each key: "dp-allergen-paracetamol".
  final String keyPrefix;

  const AllergenTagsField({
    super.key,
    required this.codes,
    required this.catalog,
    this.suggested = const [],
    required this.label,
    required this.helper,
    this.emptyNote,
    required this.onChanged,
    required this.keyPrefix,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final toAdd = suggested.where((c) => !codes.contains(c)).toList();
    return InputDecorator(
      decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (codes.isEmpty && emptyNote != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xsPlus),
              child: Text(emptyNote!, style: context.text.bodySmall.copyWith(color: colors.warningStrong)),
            ),
          Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              for (final code in codes)
                InputChip(
                  key: Key('$keyPrefix-allergen-$code'),
                  label: Text(catalog.describe(code)),
                  onDeleted: () {
                    codes.remove(code);
                    onChanged();
                  },
                ),
            ],
          ),
          if (toAdd.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.xsPlus),
              child: TextButton.icon(
                key: Key('$keyPrefix-allergen-suggest'),
                style: AppButtonStyles.dense(),
                icon: const Icon(LucideIcons.sparkles, size: AppDimensions.iconXs),
                label: Text('Add ${toAdd.map((c) => catalog.byCode(c)?.name ?? c).join(', ')} from the name'),
                onPressed: () {
                  codes.addAll(toAdd);
                  onChanged();
                },
              ),
            ),
          const SizedBox(height: AppSpacing.xsPlus),
          Autocomplete<Allergen>(
            key: Key('$keyPrefix-allergen-search'),
            displayStringForOption: (a) => a.name,
            optionsBuilder: (v) => catalog.search(v.text).where((a) => a.kind.isDrug && !codes.contains(a.code)),
            onSelected: (a) {
              codes.add(a.code);
              onChanged();
            },
            fieldViewBuilder: (context, controller, focusNode, onSubmitted) => TextField(
              controller: controller,
              focusNode: focusNode,
              decoration: const InputDecoration(
                hintText: 'Add an ingredient or excipient',
                prefixIcon: Icon(LucideIcons.search, size: AppDimensions.iconXs),
                isDense: true,
                border: InputBorder.none,
                filled: false,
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
}
