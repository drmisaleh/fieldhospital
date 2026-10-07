import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_module_record.dart';
import '../../../../data/models/clinical_service.dart' show ServiceType;
import '../../../../data/models/patient.dart';
import '../../../../data/models/service_line.dart';
import '../../../../data/services/clinical_plan_templates.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';
import '../../patient/widgets/module_register_card.dart' show CoordinatorField;
import 'care_unit_config_panels.dart' show careUnitPalette;

/// Settings panel for the clinical module catalogue (`clinical_modules`):
/// the specialised layers a chart can carry, which service lines bring them,
/// and the modules an administrator adds.
///
/// Anyone can read it; configure_facility edits, adds and switches off, the
/// permission the table's policies check, so the controls appear exactly
/// when the server would accept the write.
class ClinicalModulesConfigPanel extends StatelessWidget {
  const ClinicalModulesConfigPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PatientController>();
    final canEdit = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.configureFacility);

    return AppCard(
      key: const Key('clinical-module-catalog'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'Clinical Modules',
            icon: LucideIcons.blocks,
            subtitle:
                'The specialised layers a chart can carry. A service line '
                'brings its modules to every chart on it, and a clinician can '
                'add or take one off a single chart. Built-in modules have '
                'pages of their own; a module you add shows the forms, order '
                'sets and note types tagged with it.',
          ),
          if (canEdit) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                FilledButton.icon(
                  key: const Key('clinical-module-add'),
                  icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                  label: const Text('Add Module'),
                  onPressed: () => ClinicalModuleEditorDialog.show(context),
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.md),
          Obx(() {
            // Both read, so a renamed module or a ticked line redraws.
            ctrl.clinicalModules.length;
            final lines = ctrl.serviceLines.where((l) => l.isActive).toList()
              ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
            final defs = ClinicalModuleDefinition.all
                .where((d) => d.isKnown)
                .toList();
            final offered = defs.where((d) => d.isOffered).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (lines.isNotEmpty && offered.isNotEmpty) ...[
                  Text('Which lines carry which modules',
                      style: context.text.label),
                  const SizedBox(height: AppSpacing.xs),
                  _LineModuleMatrix(
                    lines: lines,
                    modules: offered,
                    canEdit: canEdit,
                    onToggle: (line, def, on) =>
                        _toggleLine(ctrl, line, def, on),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                ],
                for (final (i, def) in defs.indexed) ...[
                  if (i > 0)
                    Divider(height: AppSpacing.lg, color: context.colors.divider),
                  _ModuleRow(
                    definition: def,
                    lines: lines
                        .where((l) => l.hasCapability(def.module))
                        .toList(),
                    canEdit: canEdit,
                  ),
                ],
              ],
            );
          }),
        ],
      ),
    );
  }

  static Future<void> _toggleLine(
    PatientController ctrl,
    ServiceLine line,
    ClinicalModuleDefinition def,
    bool on,
  ) async {
    final next = {...line.capabilities};
    on ? next.add(def.module) : next.remove(def.module);
    await ctrl.saveServiceLine(
      line.copyWith(
        capabilities: ClinicalModule.parseList(ClinicalModule.toWire(next)),
      ),
      reason: on
          ? '${def.displayName} module added'
          : '${def.displayName} module removed',
    );
  }
}

/// Service lines down, modules across: a tick is "every chart on this line
/// carries this module". Scrolls sideways when the modules outgrow the card.
class _LineModuleMatrix extends StatelessWidget {
  final List<ServiceLine> lines;
  final List<ClinicalModuleDefinition> modules;
  final bool canEdit;
  final void Function(ServiceLine line, ClinicalModuleDefinition def, bool on)
      onToggle;

  const _LineModuleMatrix({
    required this.lines,
    required this.modules,
    required this.canEdit,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const cell = EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xs,
    );
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: colors.border),
        borderRadius: AppRadius.insetAll,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Table(
          key: const Key('clinical-module-matrix'),
          defaultColumnWidth: const IntrinsicColumnWidth(),
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          border: TableBorder(
            horizontalInside: BorderSide(color: colors.divider),
          ),
          children: [
            TableRow(
              children: [
                Padding(
                  padding: cell,
                  child: Text('SERVICE LINE', style: context.text.tableHeader),
                ),
                for (final def in modules)
                  Padding(
                    padding: cell,
                    child: Column(
                      children: [
                        Icon(def.icon,
                            size: AppDimensions.iconSm, color: def.accent),
                        Text(
                          def.displayName,
                          style: context.text.tableHeader,
                          textAlign: TextAlign.center,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            for (final line in lines)
              TableRow(
                children: [
                  Padding(
                    padding: cell,
                    child: Text(line.name, style: context.text.tableCell),
                  ),
                  for (final def in modules)
                    Center(
                      child: Tooltip(
                        message: '${def.displayName} on ${line.name}',
                        child: Checkbox(
                          key: ValueKey(
                              'matrix-${line.id}-${def.module.wire}'),
                          value: line.hasCapability(def.module),
                          onChanged: canEdit
                              ? (v) => onToggle(line, def, v ?? false)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// One module: what it is, where it is used, who it is for, which lines
/// bring it, and - for an administrator - edit and switch off.
class _ModuleRow extends StatelessWidget {
  final ClinicalModuleDefinition definition;
  final List<ServiceLine> lines;
  final bool canEdit;

  const _ModuleRow({
    required this.definition,
    required this.lines,
    required this.canEdit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final def = definition;
    final orderSets = ClinicalPlanTemplates.getModuleOrderSets([def.module]);
    return Padding(
      key: ValueKey('clinical-module-${def.module.wire}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIconTile(
            icon: def.icon,
            color: def.isActive ? def.accent : colors.textMuted,
            size: AppIconTileSize.medium,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      def.displayName,
                      style: context.text.cardTitle.copyWith(
                        color: def.isActive ? null : colors.textMuted,
                      ),
                    ),
                    def.isComposed
                        ? AppBadge(
                            label: 'Added here',
                            color: colors.accent,
                            icon: LucideIcons.blocks,
                          )
                        : AppBadge.neutral(context, 'Built-in'),
                    if (!def.isActive) AppBadge.neutral(context, 'Switched off'),
                  ],
                ),
                if (def.description.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(def.description, style: context.text.bodySmall),
                ],
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Used on: ${def.serviceScopeSummary}  ·  '
                  'For: ${def.eligibilitySummary}',
                  style: context.text.caption,
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  lines.isEmpty
                      ? 'Service lines: none - added chart by chart'
                      : 'Service lines: ${lines.map((l) => '${l.name} (${l.eligibilitySummary})').join(', ')}',
                  style: context.text.caption,
                ),
                if (orderSets.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'Order sets: ${orderSets.map((o) => o.title).join(', ')}',
                    style: context.text.caption,
                  ),
                ],
                if (canEdit) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Wrap(
                    spacing: AppSpacing.sm,
                    children: [
                      TextButton.icon(
                        key: ValueKey('clinical-module-edit-${def.module.wire}'),
                        icon: const Icon(LucideIcons.pencil,
                            size: AppDimensions.iconXs),
                        label: const Text('Edit'),
                        onPressed: () => ClinicalModuleEditorDialog.show(
                          context,
                          module: def.module,
                        ),
                      ),
                      TextButton.icon(
                        key: ValueKey(
                            'clinical-module-toggle-${def.module.wire}'),
                        icon: Icon(
                          def.isActive ? LucideIcons.powerOff : LucideIcons.power,
                          size: AppDimensions.iconXs,
                        ),
                        label: Text(def.isActive ? 'Switch off' : 'Switch on'),
                        onPressed: () => _toggleActive(context, def),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static Future<void> _toggleActive(
    BuildContext context,
    ClinicalModuleDefinition def,
  ) async {
    final ctrl = Get.find<PatientController>();
    final record = ctrl.clinicalModuleRecordFor(def.module);
    if (def.isActive) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Switch off ${def.displayName}?'),
          content: Text(
            '${def.displayName} disappears from every chart and service line '
            'that has it, and can no longer be added. Nothing recorded is '
            'lost: switching it back on brings it back where it was.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const Key('clinical-module-confirm-off'),
              style: AppButtonStyles.destructive(context),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Switch off'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    await ctrl.setClinicalModuleActive(record, !def.isActive);
  }
}

/// Adds a module, or edits one. A built-in module's page is code, so its
/// key is fixed and Maternity stays for women; everything else is the
/// administrator's.
class ClinicalModuleEditorDialog extends StatefulWidget {
  /// The module to edit, or null to add one.
  final ClinicalModule? module;

  const ClinicalModuleEditorDialog({super.key, this.module});

  static Future<void> show(BuildContext context, {ClinicalModule? module}) =>
      showAppDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ClinicalModuleEditorDialog(module: module),
      );

  @override
  State<ClinicalModuleEditorDialog> createState() =>
      _ClinicalModuleEditorDialogState();
}

class _ClinicalModuleEditorDialogState
    extends State<ClinicalModuleEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final PatientController _ctrl = Get.find<PatientController>();
  late final ClinicalModuleRecord? _existing = widget.module == null
      ? null
      : _ctrl.clinicalModuleRecordFor(widget.module!);

  late final _name = TextEditingController(text: _existing?.name ?? '');
  late final _description =
      TextEditingController(text: _existing?.description ?? '');
  late final _key = TextEditingController(text: _existing?.key ?? '');
  late final _sortOrder = TextEditingController(
    text: '${_existing?.sortOrder ?? _nextSortOrder()}',
  );
  late String _iconKey =
      _existing?.icon ?? widget.module?.definition.iconKey ?? 'blocks';
  late String? _color = _existing?.color;
  late final Set<ServiceType> _services = {
    ...?_existing?.services,
    if (_existing == null) ...ServiceType.values,
  };
  late final Set<Gender> _genders = {...?_existing?.genders};
  late bool _keepsRegister = _existing?.keepsRegister ?? false;
  late String? _registerCoordinator = _existing?.registerCoordinatorId;
  late final _phases = TextEditingController(
      text: (_existing?.registerPhases ?? const []).join(', '));

  /// A built-in module has its own pathway; only an added one keeps a
  /// register (20261208200000).
  bool get _mayKeepRegister => widget.module?.isBuiltIn != true;

  List<String> get _phaseList => [
        for (final p in _phases.text.split(RegExp(r'[,\n]')))
          if (p.trim().isNotEmpty) p.trim(),
      ];

  /// The key follows the name until somebody types in it.
  bool _keyTouched = false;
  bool _saving = false;

  bool get _isNew => _existing == null;

  /// Maternity's page is pregnancy and delivery; who it is for is not a
  /// setting (the database guard says the same).
  bool get _gendersLocked => widget.module == ClinicalModule.maternity;

  int _nextSortOrder() =>
      ClinicalModule.values
          .map((m) => m.definition.sortOrder)
          .where((o) => o < (1 << 20))
          .fold<int>(0, (m, o) => o > m ? o : m) +
      10;

  static String _slug(String name) {
    var s = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'_+'), '_')
        .replaceAll(RegExp(r'^_|_$'), '');
    s = s.replaceFirst(RegExp(r'^[0-9_]+'), '');
    return s.length > 40 ? s.substring(0, 40) : s;
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _key.dispose();
    _sortOrder.dispose();
    _phases.dispose();
    super.dispose();
  }

  String? _keyError(String? value) {
    if (!_isNew) return null;
    final key = (value ?? '').trim();
    final problem = ClinicalModule.keyProblem(key);
    if (problem != null) return problem;
    final taken = ClinicalModule.values.any((m) => m.wire == key);
    return taken ? 'Another module already has this key' : null;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_services.isEmpty) return;
    setState(() => _saving = true);
    final base = _existing ??
        ClinicalModuleRecord(key: _key.text.trim(), name: _name.text.trim());
    final record = base.copyWith(
      name: _name.text.trim(),
      description: _description.text.trim(),
      icon: _iconKey,
      color: _color,
      clearColor: _color == null,
      services: {..._services},
      genders: {..._genders},
      sortOrder: int.tryParse(_sortOrder.text.trim()) ?? base.sortOrder,
      keepsRegister: _mayKeepRegister && _keepsRegister,
      registerPhases: _mayKeepRegister && _keepsRegister ? _phaseList : const [],
      registerCoordinatorId:
          _mayKeepRegister && _keepsRegister ? _registerCoordinator : null,
      clearRegisterCoordinator:
          !(_mayKeepRegister && _keepsRegister) || _registerCoordinator == null,
    );
    final ok = await _ctrl.saveClinicalModule(record, isNew: _isNew);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final accent = parseHexColor(_color) ??
        widget.module?.definition.accent ??
        colors.accent;
    return AppDialog(
      title: _isNew ? 'Add a clinical module' : 'Edit ${_existing!.name}',
      subtitle: _isNew
          ? 'Its page shows the forms, order sets and note types you tag '
              'with it.'
          : (widget.module!.isBuiltIn
              ? 'Built-in: its page is part of the app. You can rename it, '
                  'change where it is used and switch it off.'
              : 'Added here: its page shows the forms, order sets and note '
                  'types tagged with it.'),
      icon: ClinicalModuleIcons.of(_iconKey),
      color: accent,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('clinical-module-save'),
          onPressed: _saving || _services.isEmpty ? null : _save,
          child: Text(_saving ? 'Saving…' : 'Save'),
        ),
      ],
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const Key('clinical-module-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              textCapitalization: TextCapitalization.sentences,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'A module needs a name' : null,
              onChanged: (v) {
                if (_isNew && !_keyTouched) {
                  setState(() => _key.text = _slug(v));
                }
              },
            ),
            const SizedBox(height: AppSpacing.field),
            if (_isNew) ...[
              TextFormField(
                key: const Key('clinical-module-key'),
                controller: _key,
                decoration: const InputDecoration(
                  labelText: 'Key',
                  helperText:
                      'Stored on every chart and line that carries it, and '
                      "the tab's address. It never changes once saved.",
                  helperMaxLines: 3,
                ),
                validator: _keyError,
                onChanged: (_) => _keyTouched = true,
              ),
              const SizedBox(height: AppSpacing.field),
            ],
            TextFormField(
              key: const Key('clinical-module-description'),
              controller: _description,
              decoration: const InputDecoration(
                labelText: 'Description',
                helperText: 'One line, shown in the + Module menu',
              ),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Used on', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final (type, label) in const [
                  (ServiceType.er, 'ER'),
                  (ServiceType.opd, 'Outpatients'),
                  (ServiceType.admission, 'Inpatients'),
                ])
                  FilterChip(
                    key: ValueKey('clinical-module-service-${type.name}'),
                    label: Text(label),
                    selected: _services.contains(type),
                    onSelected: (on) => setState(
                        () => on ? _services.add(type) : _services.remove(type)),
                  ),
              ],
            ),
            if (_services.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text('Pick at least one', style: context.text.error),
              ),
            const SizedBox(height: AppSpacing.lg),
            Text('For', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            if (_gendersLocked)
              Text(
                'Female patients only. Maternity is pregnancy and delivery, '
                'so this is not a setting.',
                style: context.text.bodySmall,
              )
            else ...[
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final g in Gender.values)
                    FilterChip(
                      label: Text(g.displayName),
                      selected: _genders.contains(g),
                      onSelected: (on) => setState(
                          () => on ? _genders.add(g) : _genders.remove(g)),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.xxs),
              Text(
                _genders.isEmpty
                    ? 'Nobody ticked: any patient. Age windows belong to the '
                        'service line.'
                    : 'Only these patients can have it on their chart.',
                style: context.text.helper,
              ),
            ],
            if (_mayKeepRegister) ...[
              const SizedBox(height: AppSpacing.lg),
              SwitchListTile(
                key: const Key('clinical-module-keeps-register'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Keeps a register'),
                subtitle: const Text(
                    'Follows its patients between visits: a phase, a next '
                    'due date, and a list in the Pathways portal.'),
                value: _keepsRegister,
                onChanged: (on) => setState(() => _keepsRegister = on),
              ),
              if (_keepsRegister)
                TextFormField(
                  key: const Key('clinical-module-register-phases'),
                  controller: _phases,
                  decoration: const InputDecoration(
                    labelText: 'Phases',
                    hintText: 'e.g. Newly diagnosed, Controlled, Not controlled',
                    helperText: 'In order, separated by commas. Leave empty '
                        'for a register without phases.',
                    helperMaxLines: 2,
                  ),
                  textCapitalization: TextCapitalization.sentences,
                ),
              if (_keepsRegister) ...[
                const SizedBox(height: AppSpacing.field),
                CoordinatorField(
                  fieldKey: const Key('clinical-module-register-coordinator'),
                  label: 'Usual coordinator',
                  helper: 'Named on each patient put on the register, unless '
                      'someone else is chosen.',
                  value: _registerCoordinator,
                  onChanged: (v) => setState(() => _registerCoordinator = v),
                ),
              ],
            ],
            const SizedBox(height: AppSpacing.lg),
            Text('Icon', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final entry in ClinicalModuleIcons.all.entries)
                  Tooltip(
                    message: entry.key.replaceAll('_', ' '),
                    child: ChoiceChip(
                      key: ValueKey('clinical-module-icon-${entry.key}'),
                      showCheckmark: false,
                      label: Icon(
                        entry.value,
                        size: AppDimensions.iconSm,
                        color: _iconKey == entry.key ? accent : null,
                      ),
                      selected: _iconKey == entry.key,
                      onSelected: (_) => setState(() => _iconKey = entry.key),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Colour', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            _SwatchPicker(
              value: _color,
              onChanged: (hex) => setState(() => _color = hex),
            ),
            const SizedBox(height: AppSpacing.lg),
            TextFormField(
              controller: _sortOrder,
              decoration: const InputDecoration(
                labelText: 'Display order',
                helperText: 'Lower comes first in menus and on the chart',
              ),
              keyboardType: TextInputType.number,
              validator: (v) => int.tryParse((v ?? '').trim()) == null
                  ? 'A whole number'
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// The module's colour: one of the care-unit swatches, or the default.
class _SwatchPicker extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;

  const _SwatchPicker({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final picked = value?.toUpperCase();
    return Wrap(
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.sm,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ChoiceChip(
          label: const Text('Default'),
          selected: value == null,
          onSelected: (_) => onChanged(null),
        ),
        for (final hex in careUnitPalette)
          Tooltip(
            message: hex,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => onChanged(hex),
              child: Container(
                width: AppDimensions.iconXl + AppSpacing.xs,
                height: AppDimensions.iconXl + AppSpacing.xs,
                decoration: BoxDecoration(
                  color: parseHexColor(hex),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: picked == hex ? colors.textPrimary : colors.border,
                    width: picked == hex ? 2.5 : 1,
                  ),
                ),
                child: picked == hex
                    ? Icon(LucideIcons.check,
                        size: AppDimensions.iconSm, color: colors.onAccent)
                    : null,
              ),
            ),
          ),
      ],
    );
  }
}
