import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_service.dart' show ServiceType;
import '../../../../data/models/presenting_complaint.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

/// Settings panel for the complaint list (`presenting_complaints`,
/// docs/presenting-complaints-design.md): why a patient comes, what a planned
/// visit is for, and the modules each complaint brings to the chart.
///
/// Anyone can read it; configure_facility adds, edits and retires, the
/// permission the tables' policies check. A complaint is retired, never
/// deleted, and its code never changes: visits name it by code. The database
/// writes every edit to the audit trail.
class PresentingComplaintCatalogPanel extends StatefulWidget {
  const PresentingComplaintCatalogPanel({super.key});

  @override
  State<PresentingComplaintCatalogPanel> createState() =>
      _PresentingComplaintCatalogPanelState();
}

class _PresentingComplaintCatalogPanelState
    extends State<PresentingComplaintCatalogPanel> {
  String _query = '';
  ComplaintKind? _kind;
  bool _showRetired = false;

  bool _matches(PresentingComplaint c) {
    if (_kind != null && c.kind != _kind) return false;
    if (!_showRetired && !c.isActive) return false;
    final words = _query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty);
    final terms = PresentingComplaintCatalog.termsOf(c);
    return words.every(
      (w) =>
          terms.any((t) => t.contains(w)) || c.group.toLowerCase().contains(w),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PatientController>();
    final canEdit =
        Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.configureFacility);

    return AppCard(
      key: const Key('complaint-catalog'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(
            title: 'Presenting complaints',
            icon: LucideIcons.messageSquareText,
            subtitle:
                'What the registration desk picks from: why a patient came, '
                'or what a planned visit is for. A complaint can add a module '
                'to the chart when the visit is registered, or suggest one to '
                'the clinician. Retire a complaint rather than delete it: '
                'visits keep naming it.',
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: AppSearchField(
                  key: const Key('complaint-catalog-search'),
                  hintText: 'Search name, code or term',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
              for (final (kind, label) in const [
                (null, 'All'),
                (ComplaintKind.complaint, 'Complaints'),
                (ComplaintKind.purpose, 'Visit purposes'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _kind == kind,
                  onSelected: (_) => setState(() => _kind = kind),
                ),
              FilterChip(
                key: const Key('complaint-catalog-show-retired'),
                label: const Text('Show retired'),
                selected: _showRetired,
                onSelected: (v) => setState(() => _showRetired = v),
              ),
              if (canEdit)
                FilledButton.icon(
                  key: const Key('complaint-add'),
                  icon: const Icon(
                    LucideIcons.plus,
                    size: AppDimensions.iconSm,
                  ),
                  label: const Text('Add complaint'),
                  onPressed: () =>
                      PresentingComplaintEditorDialog.show(context),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Obx(() {
            // Both read, so an edited complaint or link redraws.
            ctrl.presentingComplaints.length;
            ctrl.complaintModuleLinks.length;
            final catalog = ctrl.complaintCatalog;
            final shown = catalog.complaints.where(_matches).toList();
            if (shown.isEmpty) {
              return const AppEmptyState(
                icon: LucideIcons.messageSquareText,
                title: 'No complaints match',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (group, rows) in PresentingComplaintCatalog.grouped(
                  shown,
                )) ...[
                  Padding(
                    padding: const EdgeInsets.only(
                      top: AppSpacing.md,
                      bottom: AppSpacing.xs,
                    ),
                    child: Semantics(
                      header: true,
                      child: Text(
                        '${group.toUpperCase()}  ·  ${rows.length}',
                        style: context.text.overline,
                      ),
                    ),
                  ),
                  for (final (i, c) in rows.indexed) ...[
                    if (i > 0)
                      Divider(
                        height: AppSpacing.md,
                        color: context.colors.divider,
                      ),
                    _ComplaintRow(
                      complaint: c,
                      links: catalog.linksFor(c.code),
                      canEdit: canEdit,
                    ),
                  ],
                ],
              ],
            );
          }),
        ],
      ),
    );
  }
}

String _servicesLabel(Set<ServiceType> services) => [
  for (final (s, label) in const [
    (ServiceType.er, 'ER'),
    (ServiceType.opd, 'OPD'),
    (ServiceType.admission, 'Inpatient'),
  ])
    if (services.contains(s)) label,
].join(' • ');

/// One complaint: its name, code and where it is offered, what it brings,
/// and - for an administrator - edit and retire.
class _ComplaintRow extends StatelessWidget {
  final PresentingComplaint complaint;
  final List<ComplaintModuleLink> links;
  final bool canEdit;

  const _ComplaintRow({
    required this.complaint,
    required this.links,
    required this.canEdit,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final c = complaint;
    return Padding(
      key: ValueKey('complaint-${c.code}'),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                c.name,
                style: context.text.cardTitle.copyWith(
                  color: c.isActive ? null : colors.textMuted,
                ),
              ),
              if (c.nameAr != null)
                Text(
                  c.nameAr!,
                  style: context.text.body,
                  textDirection: TextDirection.rtl,
                ),
              Text(c.code, style: context.text.caption),
              if (c.kind == ComplaintKind.purpose)
                AppBadge.neutral(context, 'Visit purpose'),
              if (c.confidential)
                AppBadge(
                  label: 'Confidential',
                  color: colors.dangerStrong,
                  icon: LucideIcons.eyeOff,
                ),
              if (!c.isActive) AppBadge.neutral(context, 'Retired'),
            ],
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Offered in: ${_servicesLabel(c.services)}'
            '${c.searchTerms.isEmpty ? '' : '  ·  Also found by: ${c.searchTerms.join(', ')}'}',
            style: context.text.caption,
          ),
          if (links.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (final l in links)
                  if (l.module case final module?)
                    AppBadge(
                      label: '${l.mode.label} ${module.definition.displayName}',
                      color: l.mode == ComplaintModuleMode.attach
                          ? module.definition.accent
                          : colors.textMuted,
                      icon: module.definition.icon,
                      outlined: l.mode == ComplaintModuleMode.offer,
                    ),
              ],
            ),
          ],
          if (canEdit)
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                TextButton.icon(
                  key: ValueKey('complaint-edit-${c.code}'),
                  style: AppButtonStyles.dense(),
                  icon: const Icon(
                    LucideIcons.pencil,
                    size: AppDimensions.iconXs,
                  ),
                  label: const Text('Edit'),
                  onPressed: () => PresentingComplaintEditorDialog.show(
                    context,
                    complaint: c,
                  ),
                ),
                TextButton.icon(
                  key: ValueKey('complaint-toggle-${c.code}'),
                  style: AppButtonStyles.dense(),
                  icon: Icon(
                    c.isActive
                        ? LucideIcons.archive
                        : LucideIcons.archiveRestore,
                    size: AppDimensions.iconXs,
                  ),
                  label: Text(c.isActive ? 'Retire' : 'Restore'),
                  onPressed: () =>
                      Get.find<PatientController>().savePresentingComplaint(
                        c.copyWith(isActive: !c.isActive),
                        isNew: false,
                      ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

/// Adds a complaint, or edits one: its words, where it is offered, and the
/// modules it brings. The code is fixed once saved.
class PresentingComplaintEditorDialog extends StatefulWidget {
  /// The complaint to edit, or null to add one.
  final PresentingComplaint? complaint;

  const PresentingComplaintEditorDialog({super.key, this.complaint});

  static Future<void> show(
    BuildContext context, {
    PresentingComplaint? complaint,
  }) => showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PresentingComplaintEditorDialog(complaint: complaint),
  );

  @override
  State<PresentingComplaintEditorDialog> createState() =>
      _PresentingComplaintEditorDialogState();
}

class _PresentingComplaintEditorDialogState
    extends State<PresentingComplaintEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final PatientController _ctrl = Get.find<PatientController>();
  late final PresentingComplaint? _existing = widget.complaint;

  late final _code = TextEditingController(text: _existing?.code ?? '');
  late final _name = TextEditingController(text: _existing?.name ?? '');
  late final _nameAr = TextEditingController(text: _existing?.nameAr ?? '');
  late final _terms = TextEditingController(
    text: (_existing?.searchTerms ?? const []).join(', '),
  );
  late final _group = TextEditingController(text: _existing?.group ?? '');
  late final _sortOrder = TextEditingController(
    text: '${_existing?.sortOrder ?? _nextSortOrder()}',
  );
  late ComplaintKind _kind = _existing?.kind ?? ComplaintKind.complaint;
  late final Set<ServiceType> _services = {
    ...?_existing?.services,
    if (_existing == null) ...{ServiceType.er, ServiceType.opd},
  };
  late bool _confidential = _existing?.confidential ?? false;

  /// Module key -> what this complaint does with it; absent is nothing.
  late final Map<String, ComplaintModuleMode> _modes = {
    if (_existing != null)
      for (final l in _ctrl.complaintCatalog.linksFor(_existing.code))
        l.moduleKey: l.mode,
  };

  bool _saving = false;

  bool get _isNew => _existing == null;

  int _nextSortOrder() =>
      _ctrl.presentingComplaints.fold<int>(
        0,
        (m, c) => c.sortOrder > m ? c.sortOrder : m,
      ) +
      10;

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _nameAr.dispose();
    _terms.dispose();
    _group.dispose();
    _sortOrder.dispose();
    super.dispose();
  }

  String? _codeError(String? value) {
    if (!_isNew) return null;
    final code = (value ?? '').trim();
    final problem = PresentingComplaint.codeProblem(code);
    if (problem != null) return problem;
    return _ctrl.complaintCatalog.byCode(code) != null
        ? 'Another complaint has this code'
        : null;
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_services.isEmpty) return;
    setState(() => _saving = true);
    final base =
        _existing ??
        PresentingComplaint(
          code: _code.text.trim(),
          name: _name.text.trim(),
          group: _group.text.trim(),
        );
    final complaint = base.copyWith(
      name: _name.text.trim(),
      nameAr: _nameAr.text.trim(),
      clearNameAr: _nameAr.text.trim().isEmpty,
      searchTerms: [
        for (final t in _terms.text.split(RegExp(r'[,\n]')))
          if (t.trim().isNotEmpty) t.trim(),
      ],
      group: _group.text.trim(),
      kind: _kind,
      services: {..._services},
      confidential: _confidential,
      sortOrder: int.tryParse(_sortOrder.text.trim()) ?? base.sortOrder,
    );
    var ok = await _ctrl.savePresentingComplaint(complaint, isNew: _isNew);
    final links = [
      for (final e in _modes.entries)
        ComplaintModuleLink(
          complaintCode: complaint.code,
          moduleKey: e.key,
          mode: e.value,
        ),
    ];
    final before = _isNew
        ? const <ComplaintModuleLink>[]
        : _ctrl.complaintCatalog.linksFor(complaint.code);
    final changed =
        links.length != before.length || !links.every(before.contains);
    if (ok && changed) {
      ok = await _ctrl.setComplaintModuleLinks(complaint.code, links);
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final groups = _ctrl.complaintCatalog.groups;
    final modules = ClinicalModuleDefinition.all
        .where((d) => d.isOffered)
        .toList();
    return AppDialog(
      title: _isNew ? 'Add a complaint' : 'Edit ${_existing!.name}',
      subtitle: _isNew
          ? 'The code is stored on every visit that picks it and never changes.'
          : 'Code ${_existing!.code}. Renaming it changes what every visit shows; '
                'the visits keep their complaint.',
      icon: LucideIcons.messageSquareText,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('complaint-save'),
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
              key: const Key('complaint-name'),
              controller: _name,
              decoration: const InputDecoration(labelText: 'Name'),
              textCapitalization: TextCapitalization.sentences,
              validator: (v) =>
                  (v ?? '').trim().isEmpty ? 'A complaint needs a name' : null,
            ),
            const SizedBox(height: AppSpacing.field),
            if (_isNew) ...[
              TextFormField(
                key: const Key('complaint-code'),
                controller: _code,
                decoration: const InputDecoration(
                  labelText: 'Code',
                  hintText: 'e.g. TRAU_GSW',
                  helperText:
                      'Stored on every visit that picks it. It never changes once saved.',
                  helperMaxLines: 2,
                ),
                textCapitalization: TextCapitalization.characters,
                validator: _codeError,
              ),
              const SizedBox(height: AppSpacing.field),
            ],
            TextFormField(
              key: const Key('complaint-name-ar'),
              controller: _nameAr,
              decoration: const InputDecoration(
                labelText: 'Arabic name (optional)',
              ),
              textDirection: TextDirection.rtl,
            ),
            const SizedBox(height: AppSpacing.field),
            TextFormField(
              key: const Key('complaint-terms'),
              controller: _terms,
              decoration: const InputDecoration(
                labelText: 'Also found by',
                hintText: 'e.g. GSW, bullet',
                helperText:
                    'Other words the desk may type, separated by commas',
              ),
            ),
            const SizedBox(height: AppSpacing.field),
            Autocomplete<String>(
              initialValue: TextEditingValue(text: _group.text),
              optionsBuilder: (v) => groups.where(
                (g) => g.toLowerCase().contains(v.text.toLowerCase()),
              ),
              onSelected: (g) => _group.text = g,
              fieldViewBuilder: (context, controller, focusNode, onSubmit) =>
                  TextFormField(
                    key: const Key('complaint-group'),
                    controller: controller,
                    focusNode: focusNode,
                    decoration: const InputDecoration(
                      labelText: 'Group',
                      helperText:
                          'The heading it is listed under; pick one or type a new one',
                    ),
                    onChanged: (v) => _group.text = v,
                    validator: (v) => (v ?? '').trim().isEmpty
                        ? 'A complaint needs a group'
                        : null,
                  ),
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Kind', style: context.text.label),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                for (final k in ComplaintKind.values)
                  ChoiceChip(
                    label: Text(k.label),
                    selected: _kind == k,
                    onSelected: (_) => setState(() => _kind = k),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Text('Offered in', style: context.text.label),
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
                    key: ValueKey('complaint-service-${type.name}'),
                    label: Text(label),
                    selected: _services.contains(type),
                    onSelected: (on) => setState(
                      () => on ? _services.add(type) : _services.remove(type),
                    ),
                  ),
              ],
            ),
            if (_services.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xs),
                child: Text('Pick at least one', style: context.text.error),
              ),
            const SizedBox(height: AppSpacing.md),
            SwitchListTile(
              key: const Key('complaint-confidential'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Confidential'),
              subtitle: const Text(
                'Boards and lists show "Confidential complaint". Only someone '
                'who can open the chart sees what it was.',
              ),
              value: _confidential,
              onChanged: (v) => setState(() => _confidential = v),
            ),
            const SizedBox(height: AppSpacing.md),
            Text('What it brings to the chart', style: context.text.label),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Adds: the module is ticked when the visit is registered, and '
              'the desk can untick it. Suggests: the clinician is offered it '
              'on the chart. MHPSS is only ever suggested.',
              style: context.text.helper,
            ),
            const SizedBox(height: AppSpacing.xs),
            for (final def in modules)
              _ModuleModeRow(
                definition: def,
                mode: _modes[def.module.wire],
                onChanged: (mode) => setState(() {
                  mode == null
                      ? _modes.remove(def.module.wire)
                      : _modes[def.module.wire] = mode;
                }),
              ),
            const SizedBox(height: AppSpacing.lg),
            TextFormField(
              controller: _sortOrder,
              decoration: const InputDecoration(
                labelText: 'Display order',
                helperText: 'Lower comes first within its group',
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

/// One module in the editor: nothing, adds or suggests.
class _ModuleModeRow extends StatelessWidget {
  final ClinicalModuleDefinition definition;
  final ComplaintModuleMode? mode;
  final ValueChanged<ComplaintModuleMode?> onChanged;

  const _ModuleModeRow({
    required this.definition,
    required this.mode,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final def = definition;
    final mayAdd = def.module != ClinicalModule.mhpss;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 160),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(def.icon, size: AppDimensions.iconSm, color: def.accent),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(def.displayName, style: context.text.body),
                ),
              ],
            ),
          ),
          for (final (value, label) in [
            (null, 'Nothing'),
            if (mayAdd) (ComplaintModuleMode.attach, 'Adds'),
            (ComplaintModuleMode.offer, 'Suggests'),
          ])
            ChoiceChip(
              key: ValueKey(
                'complaint-module-${def.module.wire}-${value?.wire ?? 'none'}',
              ),
              label: Text(label),
              selected: mode == value,
              onSelected: (_) => onChanged(value),
            ),
        ],
      ),
    );
  }
}
