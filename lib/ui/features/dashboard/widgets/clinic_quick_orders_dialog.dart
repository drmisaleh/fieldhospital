import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/opd_quick_order.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/preset_dose_guard.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../../../data/models/imaging_models.dart';
import '../../radiology/widgets/imaging_study_picker.dart';
import '../../patient/controllers/patient_controller.dart';

ActionCategory _categoryOf(OpdQuickOrderKind kind) => switch (kind) {
      OpdQuickOrderKind.medication => ActionCategory.medication,
      OpdQuickOrderKind.laboratory => ActionCategory.laboratory,
      OpdQuickOrderKind.radiology => ActionCategory.radiology,
    };

/// A clinic's quick orders, as an administrator sets them up: the one-tap
/// prescriptions and investigations its consultation screen offers, in the
/// order shown there. A drug is picked from the formulary, a test from the
/// lab catalog.
class ClinicQuickOrdersDialog extends StatefulWidget {
  final OutpatientClinic clinic;

  const ClinicQuickOrdersDialog({super.key, required this.clinic});

  static Future<void> show(BuildContext context, OutpatientClinic clinic) =>
      showAppDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ClinicQuickOrdersDialog(clinic: clinic),
      );

  @override
  State<ClinicQuickOrdersDialog> createState() => _ClinicQuickOrdersDialogState();
}

class _ClinicQuickOrdersDialogState extends State<ClinicQuickOrdersDialog> {
  late final List<OpdQuickOrder> _orders = List.of(widget.clinic.quickOrders);
  bool _saving = false;

  PatientController? get _patients =>
      Get.isRegistered<PatientController>() ? Get.find<PatientController>() : null;

  void _move(int from, int to) => setState(() {
        final entry = _orders.removeAt(from);
        _orders.insert(to, entry);
      });

  Future<void> _edit({OpdQuickOrderKind? kind, int? index}) async {
    final existing = index == null ? null : _orders[index];
    final result = await showAppDialog<OpdQuickOrder>(
      context: context,
      barrierDismissible: false,
      builder: (_) => QuickOrderEditorDialog(
        kind: existing?.kind ?? kind!,
        initial: existing,
        takenIds: [
          for (var i = 0; i < _orders.length; i++)
            if (i != index) _orders[i].id,
        ],
        groups: {
          for (final o in _orders)
            if (o.group.trim().isNotEmpty) o.group.trim(),
        }.toList(),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (index == null) {
        _orders.add(result);
      } else {
        _orders[index] = result;
      }
    });
  }

  Future<void> _save() async {
    final patients = _patients;
    if (patients == null) return;
    setState(() => _saving = true);
    final latest =
        patients.outpatientClinics.firstWhereOrNull((c) => c.id == widget.clinic.id) ?? widget.clinic;
    await patients.updateOutpatientClinic(
      latest.copyWith(quickOrders: List.of(_orders)),
      reason: 'Quick orders updated',
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return AppDialog(
      title: 'Quick orders',
      subtitle: '${widget.clinic.name}: the one-tap orders its consultation screen offers, '
          'in this order.',
      icon: LucideIcons.zap,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('quick-orders-save'),
          onPressed: _saving || _patients == null ? null : _save,
          child: const Text('Save'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_orders.isEmpty)
            const AppEmptyState(
              icon: LucideIcons.zap,
              title: 'No quick orders yet',
              message: 'Add the prescriptions and investigations this clinic orders most.',
            )
          else
            _list(context),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final kind in OpdQuickOrderKind.values)
                OutlinedButton.icon(
                  key: Key('quick-orders-add-${kind.name}'),
                  onPressed: _saving ? null : () => _edit(kind: kind),
                  icon: Icon(_categoryOf(kind).icon, size: AppDimensions.iconSm),
                  label: Text('Add ${kind.displayName.toLowerCase()}'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context) {
    Widget rows(List<DrugProduct> products) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < _orders.length; i++) ...[
              if (i > 0) const Divider(height: AppSpacing.lg),
              _row(context, i, products),
            ],
          ],
        );
    final patients = _patients;
    if (patients == null) return rows(const []);
    return Obx(() => rows(patients.drugProducts.toList()));
  }

  Widget _row(BuildContext context, int index, List<DrugProduct> products) {
    final colors = context.colors;
    final text = context.text;
    final entry = _orders[index];
    final category = _categoryOf(entry.kind);
    final listed = entry.formularyMatch(products).listed;
    return Column(
      key: Key('quick-order-row-${entry.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIconTile(icon: category.icon, color: category.color, size: AppIconTileSize.small),
            const SizedBox(width: AppSpacing.smPlus),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(entry.label, style: text.cardTitle),
                  if (entry.detail.trim().isNotEmpty)
                    Text(entry.detail, style: text.bodySmall.copyWith(color: colors.textMuted)),
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.xsPlus,
                    runSpacing: AppSpacing.xs,
                    children: [
                      AppBadge(label: entry.kind.displayName, color: category.color),
                      if (entry.group.trim().isNotEmpty) AppBadge.neutral(context, entry.group.trim()),
                      if (entry.opensForm) AppBadge.neutral(context, 'Opens the order form'),
                      if (entry.isNurseProtocol) AppBadge.neutral(context, 'Nurse protocol'),
                      if (entry.cautions.contains(PresetCaution.notInPregnancy))
                        AppBadge(label: 'Not in pregnancy', color: colors.warningStrong),
                      if (!listed) AppBadge(label: 'Not in the formulary', color: colors.dangerStrong),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            IconButton(
              tooltip: 'Move up',
              icon: const Icon(LucideIcons.arrowUp, size: AppDimensions.iconSm),
              onPressed: index == 0 || _saving ? null : () => _move(index, index - 1),
            ),
            IconButton(
              tooltip: 'Move down',
              icon: const Icon(LucideIcons.arrowDown, size: AppDimensions.iconSm),
              onPressed:
                  index == _orders.length - 1 || _saving ? null : () => _move(index, index + 1),
            ),
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(LucideIcons.pencil, size: AppDimensions.iconSm),
              onPressed: _saving ? null : () => _edit(index: index),
            ),
            IconButton(
              tooltip: 'Remove',
              icon: Icon(LucideIcons.trash2, size: AppDimensions.iconSm, color: colors.dangerStrong),
              onPressed: _saving ? null : () => setState(() => _orders.removeAt(index)),
            ),
          ],
        ),
      ],
    );
  }
}

/// One quick order, added or edited: a drug from the formulary with its
/// dose, route, frequency and course; tests from the lab catalog; or an
/// imaging study. Pops with the quick order, or nothing when cancelled.
class QuickOrderEditorDialog extends StatefulWidget {
  final OpdQuickOrderKind kind;
  final OpdQuickOrder? initial;

  /// The other quick orders' ids, which a new one's must differ from.
  final List<String> takenIds;

  /// The clinic's groups so far, offered as a start.
  final List<String> groups;

  const QuickOrderEditorDialog({
    super.key,
    required this.kind,
    this.initial,
    this.takenIds = const [],
    this.groups = const [],
  });

  @override
  State<QuickOrderEditorDialog> createState() => _QuickOrderEditorDialogState();
}

class _QuickOrderEditorDialogState extends State<QuickOrderEditorDialog> {
  /// How often, as the order takes it. As needed is not here: a drug given
  /// as needed has an interval and a daily limit a quick order cannot carry,
  /// so it is left without a dose and opens the order form.
  static const _frequencies = <(String, String)>[
    ('QD', 'Once a day'),
    ('BID', 'Twice a day'),
    ('TID', '3 times a day'),
    ('QID', '4 times a day'),
    ('QHS', 'At bedtime'),
    ('Q6H', 'Every 6 hours'),
    ('Q8H', 'Every 8 hours'),
    ('Q12H', 'Every 12 hours'),
    ('QOD', 'Every other day'),
    ('QWEEKLY', 'Once a week'),
    ('AD LIB', 'As much as needed'),
  ];

  late final OpdQuickOrder? _initial = widget.initial;
  late final _label = TextEditingController(text: _initial?.label ?? '');
  late final _detail = TextEditingController(text: _initial?.detail ?? '');
  late final _group = TextEditingController(text: _initial?.group ?? _defaultGroup);
  late final _dose = TextEditingController(text: _initial?.dose ?? '');
  late final _duration = TextEditingController(text: _initial?.duration ?? '');
  late final _indication = TextEditingController(text: _initial?.indication ?? '');
  /// The imaging study, from the catalog, and its side.
  late ImagingStudy? _study = _initial?.imagingStudyIn(imagingCatalogNow());
  late String? _side = _initial?.laterality;
  late final _studyText = TextEditingController(text: _study?.name ?? '');
  final _studyFocus = FocusNode();
  final _search = TextEditingController();

  String _query = '';
  DrugProduct? _product;
  String? _drug;
  String? _route;
  late String _frequency = _initial?.frequency ?? 'QD';
  late bool _notInPregnancy =
      _initial?.cautions.contains(PresetCaution.notInPregnancy) ?? false;
  late final List<String> _tests = List.of(_initial?.tests ?? const []);
  late bool _nurseProtocol = _initial?.nurseProtocol ?? false;
  Future<List<LabTest>>? _catalog;
  String? _error;

  String get _defaultGroup => switch (widget.kind) {
        OpdQuickOrderKind.medication => '',
        OpdQuickOrderKind.laboratory => 'Labs',
        OpdQuickOrderKind.radiology => 'Imaging',
      };

  List<DrugProduct> get _products =>
      Get.isRegistered<PatientController>() ? Get.find<PatientController>().drugProducts : const [];

  @override
  void initState() {
    super.initState();
    _drug = _initial?.drug;
    _route = _initial?.route;
    if (widget.kind == OpdQuickOrderKind.medication) {
      _product = DrugFormulary.byId(_initial?.drugProductId, _products);
    }
    if (widget.kind == OpdQuickOrderKind.laboratory && Get.isRegistered<DatabaseService>()) {
      _catalog = Get.find<DatabaseService>().getLabCatalog();
    }
  }

  @override
  void dispose() {
    for (final c in [_label, _detail, _group, _dose, _duration, _indication, _studyText, _search]) {
      c.dispose();
    }
    _studyFocus.dispose();
    super.dispose();
  }

  void _pick(DrugProduct product) => setState(() {
        _product = product;
        _drug = product.genericName.trim();
        _route = product.defaultRoute ?? _route;
        _query = '';
        _search.clear();
        if (_dose.text.trim().isEmpty) {
          final parsed = DrugProduct.parseStrength(product.strength, product.doseUnit);
          if (parsed != null) _dose.text = '${parsed.dose} ${parsed.unit}';
        }
        if (_label.text.trim().isEmpty) _label.text = product.label;
      });

  String? _text(TextEditingController c) {
    final s = c.text.trim();
    return s.isEmpty ? null : s;
  }

  void _done() {
    final label = _text(_label);
    final String? problem = switch (widget.kind) {
      _ when label == null => 'Give it a label: what the button says.',
      OpdQuickOrderKind.medication when _drug == null => 'Pick the drug from the formulary.',
      OpdQuickOrderKind.laboratory when _tests.isEmpty => 'Pick at least one test.',
      OpdQuickOrderKind.radiology when _pickedStudy == null => 'Pick the study from the imaging catalog.',
      OpdQuickOrderKind.radiology when _pickedStudy!.requiresLaterality && _side == null =>
        'Choose the side to image.',
      _ => null,
    };
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final medication = widget.kind == OpdQuickOrderKind.medication;
    final imaging = widget.kind == OpdQuickOrderKind.radiology;
    Navigator.of(context).pop(
      OpdQuickOrder(
        id: _initial?.id ?? OpdQuickOrder.newId(label!, widget.takenIds),
        kind: widget.kind,
        group: _group.text.trim(),
        label: label!,
        detail: _detail.text.trim(),
        drug: medication ? _drug : null,
        drugProductId: medication ? (_product?.id ?? _initial?.drugProductId) : null,
        dose: medication ? _text(_dose) : null,
        route: medication ? _route : null,
        frequency: medication ? _frequency : null,
        duration: medication ? _text(_duration) : null,
        indication: medication ? _text(_indication) : null,
        cautions: medication && _notInPregnancy ? const {PresetCaution.notInPregnancy} : const {},
        tests: widget.kind == OpdQuickOrderKind.laboratory ? List.of(_tests) : const [],
        nurseProtocol: widget.kind == OpdQuickOrderKind.laboratory && _nurseProtocol,
        modality: imaging ? _pickedStudy!.modality.label : null,
        bodySite: imaging ? _pickedStudy!.bodyRegion : null,
        studyCode: imaging ? _pickedStudy!.code : null,
        laterality: imaging && _pickedStudy!.requiresLaterality ? _side : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final category = _categoryOf(widget.kind);
    return AppDialog(
      title: '${_initial == null ? 'Add' : 'Edit'} ${widget.kind.displayName.toLowerCase()}',
      icon: category.icon,
      color: category.color,
      maxWidth: AppDimensions.dialogMedium,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('quick-order-done'),
          onPressed: _done,
          child: Text(_initial == null ? 'Add' : 'Done'),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...switch (widget.kind) {
            OpdQuickOrderKind.medication => _medicationFields(context),
            OpdQuickOrderKind.laboratory => _labFields(context),
            OpdQuickOrderKind.radiology => _imagingFields(context),
          },
          const SizedBox(height: AppSpacing.field),
          TextField(
            key: const Key('quick-order-label'),
            controller: _label,
            decoration: const InputDecoration(labelText: 'Label (the button)'),
          ),
          const SizedBox(height: AppSpacing.field),
          TextField(
            key: const Key('quick-order-detail'),
            controller: _detail,
            decoration: InputDecoration(
              labelText: widget.kind == OpdQuickOrderKind.medication
                  ? 'How it is taken (the instructions)'
                  : 'Clinical note',
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          TextField(
            key: const Key('quick-order-group'),
            controller: _group,
            decoration: InputDecoration(
              labelText: 'Group (filter chip)',
              helperText: widget.groups.isEmpty ? null : 'In use: ${widget.groups.join(', ')}',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.md),
            Text(_error!, key: const Key('quick-order-error'), style: context.text.error),
          ],
        ],
      ),
    );
  }

  List<Widget> _medicationFields(BuildContext context) {
    final colors = context.colors;
    final text = context.text;
    final product = _product;
    final results = DrugFormulary.search(_query, _products);
    final offered = (product?.routes.isNotEmpty ?? false) ? product!.routes : DrugFormulary.routes;
    final routes = [...offered, if (_route != null && !offered.contains(_route)) _route!];
    final frequencies = [
      ..._frequencies,
      if (!_frequencies.any((f) => f.$1 == _frequency)) (_frequency, _frequency),
    ];
    return [
      Text('Drug', style: text.label),
      const SizedBox(height: AppSpacing.xs),
      if (_drug != null)
        AppInset(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(product?.label ?? _drug!, style: text.cardTitle),
                    if (product == null)
                      Text(
                        _products.any((p) => p.isActive && p.drugKey == _drug!.trim().toLowerCase())
                            ? 'Matched by name; pick a product to tie it to one'
                            : 'Not in the formulary: pick a product',
                        style: text.caption.copyWith(color: colors.warningStrong),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      const SizedBox(height: AppSpacing.sm),
      AppSearchField(
        key: const Key('quick-order-drug-search'),
        controller: _search,
        hintText: _drug == null ? 'Search the formulary' : 'Search for another product',
        onChanged: (q) => setState(() => _query = q),
      ),
      for (final p in results)
        InkWell(
          key: Key('quick-order-product-${p.id}'),
          onTap: () => _pick(p),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm, horizontal: AppSpacing.xs),
            child: Row(
              children: [
                Icon(LucideIcons.pill, size: AppDimensions.iconXs, color: colors.textMuted),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(p.label, style: text.body)),
              ],
            ),
          ),
        ),
      if (_query.trim().isNotEmpty && results.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: AppSpacing.sm),
          child: Text('Nothing in the active formulary matches.', style: text.caption),
        ),
      const SizedBox(height: AppSpacing.field),
      TextField(
        key: const Key('quick-order-dose'),
        controller: _dose,
        decoration: const InputDecoration(
          labelText: 'Dose',
          helperText: 'e.g. 500 mg. Leave empty to open the full order form instead.',
        ),
      ),
      const SizedBox(height: AppSpacing.field),
      DropdownButtonFormField<String>(
        key: const Key('quick-order-route'),
        initialValue: _route != null && routes.contains(_route) ? _route : null,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Route'),
        items: [for (final r in routes) DropdownMenuItem(value: r, child: Text(r))],
        onChanged: (r) => setState(() => _route = r),
      ),
      const SizedBox(height: AppSpacing.field),
      DropdownButtonFormField<String>(
        key: const Key('quick-order-frequency'),
        initialValue: _frequency,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Frequency'),
        items: [
          for (final (code, words) in frequencies)
            DropdownMenuItem(value: code, child: Text('$code: $words')),
        ],
        onChanged: (f) => setState(() => _frequency = f ?? _frequency),
      ),
      const SizedBox(height: AppSpacing.field),
      TextField(
        key: const Key('quick-order-duration'),
        controller: _duration,
        decoration: const InputDecoration(labelText: 'Course', helperText: 'e.g. 5 days'),
      ),
      const SizedBox(height: AppSpacing.field),
      TextField(
        key: const Key('quick-order-indication'),
        controller: _indication,
        decoration: const InputDecoration(labelText: 'Indication (optional)'),
      ),
      const SizedBox(height: AppSpacing.sm),
      CheckboxListTile(
        key: const Key('quick-order-not-in-pregnancy'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _notInPregnancy,
        onChanged: (v) => setState(() => _notInPregnancy = v ?? false),
        title: const Text('Not in pregnancy'),
        subtitle: const Text('Opens the order form instead while pregnancy is possible'),
      ),
    ];
  }

  List<Widget> _labFields(BuildContext context) {
    final text = context.text;
    return [
      Text('Tests', style: text.label),
      const SizedBox(height: AppSpacing.xs),
      AppSearchField(
        key: const Key('quick-order-test-search'),
        controller: _search,
        hintText: 'Search the lab catalog',
        onChanged: (q) => setState(() => _query = q),
      ),
      const SizedBox(height: AppSpacing.sm),
      FutureBuilder<List<LabTest>>(
        future: _catalog,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const AppLoadingState(message: 'Loading the lab catalog');
          }
          final q = _query.trim().toLowerCase();
          final catalog = (snap.data ?? const <LabTest>[]).where((t) => t.isActive);
          final matches = [
            for (final t in catalog)
              if (q.isNotEmpty &&
                  !_tests.contains(t.name) &&
                  (t.name.toLowerCase().contains(q) || t.code.toLowerCase().contains(q)))
                t.name,
          ].take(12);
          return Wrap(
            spacing: AppSpacing.xsPlus,
            runSpacing: AppSpacing.xsPlus,
            children: [
              for (final name in [..._tests, ...matches])
                FilterChip(
                  key: Key('quick-order-test-$name'),
                  label: Text(name),
                  selected: _tests.contains(name),
                  onSelected: (on) => setState(() {
                    if (on) {
                      _tests.add(name);
                      if (_label.text.trim().isEmpty) _label.text = name;
                    } else {
                      _tests.remove(name);
                    }
                  }),
                ),
              if (_tests.isEmpty && matches.isEmpty)
                Text(
                  q.isEmpty ? 'Type to find a test.' : 'No active test matches.',
                  style: text.caption,
                ),
            ],
          );
        },
      ),
      const SizedBox(height: AppSpacing.sm),
      CheckboxListTile(
        key: const Key('quick-order-nurse-protocol'),
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        value: _nurseProtocol,
        onChanged: (v) => setState(() => _nurseProtocol = v ?? false),
        title: const Text('Nurse protocol'),
        subtitle: const Text(
          'Nursing may order it before the doctor sees the patient, '
          "in the attending's name, without a cosign",
        ),
      ),
    ];
  }

  /// The study picked, while the field still names it.
  ImagingStudy? get _pickedStudy =>
      _study != null && _studyText.text.trim() == _study!.name ? _study : null;

  /// A study from the imaging catalog, and its side. An outpatient goes to
  /// the department, so a quick order is never portable; a study the doctor
  /// records at the bedside (eFAST) is not requested at all.
  List<Widget> _imagingFields(BuildContext context) {
    final study = _pickedStudy;
    return [
      ImagingStudyPicker(
        controller: _studyText,
        focusNode: _studyFocus,
        fieldKey: const Key('quick-order-study'),
        onChanged: (_) => setState(() {}),
        onPicked: (picked) => setState(() {
          _study = picked;
          _side = null;
          if (_label.text.trim().isEmpty) _label.text = picked.name;
        }),
      ),
      if (study != null) ...[
        const SizedBox(height: AppSpacing.xs),
        Text(imagingStudyRoute(study), key: const Key('quick-order-study-route'), style: context.text.caption),
        if (study.requiresLaterality) ...[
          const SizedBox(height: AppSpacing.field),
          Text('Side', style: context.text.label),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final side in ImagingStudyOptions.sides)
                ChoiceChip(
                  key: Key('quick-order-side-$side'),
                  label: Text(side),
                  selected: _side == side,
                  onSelected: (on) => setState(() => _side = on ? side : null),
                ),
            ],
          ),
        ],
      ],
    ];
  }
}
