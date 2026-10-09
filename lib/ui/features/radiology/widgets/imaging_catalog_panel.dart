import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/imaging_models.dart';
import '../../../../data/services/database_service.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../patient/controllers/patient_controller.dart';

/// Below this many logical pixels per text-size step, two form fields stop
/// sharing a row and stack.
const double _pairMinWidth = 360;

/// Which studies the catalog panel lists.
enum ImagingCatalogFilter {
  all('All'),
  radiographer('Radiographer'),
  doctor('Doctor-performed'),
  referral('Referral');

  final String label;
  const ImagingCatalogFilter(this.label);

  bool admits(ImagingStudy s) => switch (this) {
        ImagingCatalogFilter.all => true,
        ImagingCatalogFilter.radiographer => s.isRadiographerWork,
        ImagingCatalogFilter.doctor => !s.isReferral && s.isDoctorPerformed,
        ImagingCatalogFilter.referral => s.isReferral,
      };
}

/// The imaging study catalog: every study that may be ordered, who performs
/// it, whether it can be done at the bedside, and which are referred to
/// another hospital. Adding and editing needs manage_imaging_catalog, the
/// permission the table's policy checks, so the buttons appear exactly when
/// the server would accept the write.
///
/// When the database could only serve the built-in list
/// ([DatabaseService.imagingCatalogFallbackReason]) a banner says so and
/// nothing can be edited: an edit would go to a list the site does not run.
class ImagingCatalogPanel extends StatefulWidget {
  const ImagingCatalogPanel({super.key});

  @override
  State<ImagingCatalogPanel> createState() => _ImagingCatalogPanelState();
}

class _ImagingCatalogPanelState extends State<ImagingCatalogPanel> {
  final _searchCtrl = TextEditingController();
  ImagingCatalogFilter _filter = ImagingCatalogFilter.all;
  bool _showInactive = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  static String? _fallbackReason() => Get.isRegistered<DatabaseService>()
      ? Get.find<DatabaseService>().imagingCatalogFallbackReason
      : null;

  bool _matches(ImagingStudy s, String q) {
    if (!_filter.admits(s)) return false;
    if (!_showInactive && !s.isActive) return false;
    if (q.isEmpty) return true;
    final query = q.toLowerCase();
    return s.name.toLowerCase().contains(query) ||
        s.code.toLowerCase().contains(query) ||
        s.modality.label.toLowerCase().contains(query) ||
        (s.bodyRegion?.toLowerCase().contains(query) ?? false) ||
        (s.referralFacility?.toLowerCase().contains(query) ?? false);
  }

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final mayManage = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.manageImagingCatalog);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth / AppDimensions.textFactor(context) < AppBreakpoints.compact;
        return AppCard(
          padding: compact ? AppInsets.pageCompact : AppInsets.page,
          child: Obx(() {
            // The stream's first value is the database's answer; until it
            // arrives the list is empty and still loading.
            final catalog = patientCtrl.imagingCatalog.toList();
            final loading = catalog.isEmpty;
            final fallback = loading ? null : _fallbackReason();
            final canEdit = mayManage && fallback == null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(context, catalog, compact: compact, canEdit: canEdit),
                const Divider(height: AppSpacing.xxl),
                if (fallback != null) ...[
                  _FallbackBanner(reason: fallback),
                  const SizedBox(height: AppSpacing.lg),
                ],
                _toolbar(context),
                const SizedBox(height: AppSpacing.lg),
                if (loading)
                  const AppLoadingState(message: 'Loading the imaging catalog…')
                else
                  _list(context, catalog, canEdit: canEdit),
              ],
            );
          }),
        );
      },
    );
  }

  Widget _header(
    BuildContext context,
    List<ImagingStudy> catalog, {
    required bool compact,
    required bool canEdit,
  }) {
    const title = 'Imaging Study Catalog';
    const subtitle = 'The studies that may be ordered: who performs each, which can be done '
        'at the bedside, and which are referred to another hospital.';
    final add = canEdit
        ? FilledButton.icon(
            key: const Key('imaging-catalog-add'),
            icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
            label: const Text('Add Study'),
            onPressed: () => _edit(context, catalog, null),
          )
        : null;
    if (add == null || !compact) {
      return AppSectionHeader(
        title: title,
        subtitle: subtitle,
        icon: LucideIcons.scanLine,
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
          icon: LucideIcons.scanLine,
          tintTitle: false,
        ),
        const SizedBox(height: AppSpacing.md),
        add,
      ],
    );
  }

  Widget _toolbar(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSearchField(
          controller: _searchCtrl,
          hintText: 'Search study, region, facility…',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final f in ImagingCatalogFilter.values)
              ChoiceChip(
                key: Key('imaging-catalog-filter-${f.name}'),
                label: Text(f.label, softWrap: true),
                selected: _filter == f,
                showCheckmark: false,
                onSelected: (_) => setState(() => _filter = f),
              ),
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

  Widget _list(BuildContext context, List<ImagingStudy> catalog, {required bool canEdit}) {
    final query = _searchCtrl.text.trim();
    final shown = catalog.where((s) => _matches(s, query)).toList()
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    if (shown.isEmpty) {
      return AppEmptyState(
        icon: LucideIcons.scanLine,
        title: query.isEmpty ? 'No imaging studies here.' : 'No studies matching "$query".',
      );
    }
    // Grouped by modality, in catalog order.
    final groups = <ImagingModality, List<ImagingStudy>>{};
    for (final s in shown) {
      groups.putIfAbsent(s.modality, () => []).add(s);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final entry in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              '${entry.key.label} · ${entry.value.length}',
              style: context.text.label.copyWith(color: context.colors.textPrimary),
            ),
          ),
          for (final s in entry.value) ...[
            ImagingStudyCard(
              study: s,
              onEdit: canEdit ? () => _edit(context, catalog, s) : null,
            ),
            const SizedBox(height: AppSpacing.md),
          ],
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    );
  }

  Future<void> _edit(BuildContext context, List<ImagingStudy> catalog, ImagingStudy? existing) async {
    final patientCtrl = Get.find<PatientController>();
    final result = await showAppDialog<ImagingStudy>(
      context: context,
      builder: (_) => ImagingStudyEditDialog(
        existing: existing,
        takenCodes: {
          for (final s in catalog)
            if (s.id != existing?.id) s.code,
        },
        nextSortOrder: catalog.fold<int>(0, (m, s) => s.sortOrder > m ? s.sortOrder : m) + 10,
      ),
    );
    if (result == null) return;
    await patientCtrl.saveImagingStudy(result);
  }
}

/// One study of the catalog: its name and modality, then what decides where
/// it goes - who performs it, bedside or department, here or referred.
class ImagingStudyCard extends StatelessWidget {
  const ImagingStudyCard({super.key, required this.study, this.onEdit});

  final ImagingStudy study;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final s = study;
    return AppInset(
      key: Key('imaging-study-${s.code}'),
      padding: AppInsets.card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xsPlus,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(s.name, style: context.text.cardTitle),
                    AppBadge(label: s.modality.label, color: ActionCategory.radiology.color),
                    if (s.isReferral)
                      AppBadge(
                        icon: LucideIcons.truck,
                        label: s.referralFacility == null
                            ? 'Referral'
                            : 'Referral · ${s.referralFacility}',
                        color: colors.warningStrong,
                        outlined: true,
                      )
                    else if (s.isDoctorPerformed)
                      AppBadge(
                        icon: LucideIcons.stethoscope,
                        label: s.pointOfCare ? 'Recorded by the doctor' : 'Doctor-performed',
                        color: colors.info,
                        outlined: true,
                      )
                    else
                      AppBadge(
                        icon: LucideIcons.building,
                        label: 'Radiographer',
                        color: colors.success,
                        outlined: true,
                      ),
                    if (s.portableCapable)
                      AppBadge(icon: LucideIcons.bed, label: 'Available bedside', color: colors.accent),
                    if (!s.isActive) AppBadge.neutral(context, 'Inactive'),
                  ],
                ),
              ),
              if (onEdit != null)
                IconButton(
                  key: Key('imaging-study-edit-${s.code}'),
                  icon: const Icon(LucideIcons.edit, size: AppDimensions.iconSm),
                  tooltip: 'Edit study',
                  onPressed: onEdit,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.lg,
            runSpacing: AppSpacing.xsPlus,
            children: [
              _meta(context, LucideIcons.hash, s.code),
              if (s.bodyRegion != null) _meta(context, LucideIcons.scanLine, s.bodyRegion!),
              if (s.requiresLaterality) _meta(context, LucideIcons.arrowLeftRight, 'Side required'),
              if (s.contrastAvailable) _meta(context, LucideIcons.syringe, 'Contrast available'),
              if (s.findingsForm != null)
                _meta(context, LucideIcons.clipboardList, '${s.findingsForm!.label} findings form'),
              if (s.instructions != null) _meta(context, LucideIcons.info, s.instructions!),
            ],
          ),
        ],
      ),
    );
  }

  Widget _meta(BuildContext context, IconData icon, String label) {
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
}

/// Says the list is the built-in one because the site's catalog could not be
/// read, and why.
class _FallbackBanner extends StatelessWidget {
  const _FallbackBanner({required this.reason});

  final String reason;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      key: const Key('imaging-catalog-fallback-banner'),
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
                Text("This site's imaging catalog could not be read", style: context.text.cardTitle),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'The built-in study list is shown for reference only, and it cannot be edited here.',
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

/// Adds or edits one imaging study. Pops with the [ImagingStudy] to save, or
/// null.
///
/// Holds the rules the table enforces (20261224300000), so a study the
/// server would refuse cannot be built: a referral is neither portable nor
/// recorded at the bedside, and only a doctor's study is recorded by the
/// doctor. A study's code is kept on every order of it, so it is fixed once
/// the study exists.
class ImagingStudyEditDialog extends StatefulWidget {
  const ImagingStudyEditDialog({
    super.key,
    this.existing,
    this.takenCodes = const {},
    this.nextSortOrder = 0,
  });

  final ImagingStudy? existing;

  /// The codes other studies already use.
  final Set<String> takenCodes;

  /// Where a new study goes in the list.
  final int nextSortOrder;

  @override
  State<ImagingStudyEditDialog> createState() => _ImagingStudyEditDialogState();
}

class _ImagingStudyEditDialogState extends State<ImagingStudyEditDialog> {
  static final _codePattern = RegExp(r'^[a-z0-9_]+$');

  late final TextEditingController _name;
  late final TextEditingController _code;
  late final TextEditingController _region;
  late final TextEditingController _facility;
  late final TextEditingController _instructions;
  late ImagingModality _modality;
  late ImagingPerformer _performer;
  late ImagingAvailability _availability;
  late bool _portable;
  late bool _pointOfCare;
  late bool _laterality;
  late bool _contrast;
  late bool _active;
  ImagingFindingsForm? _findingsForm;
  String? _error;

  bool get _isNew => widget.existing == null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _name = TextEditingController(text: e?.name ?? '');
    _code = TextEditingController(text: e?.code ?? '');
    _region = TextEditingController(text: e?.bodyRegion ?? '');
    _facility = TextEditingController(text: e?.referralFacility ?? '');
    _instructions = TextEditingController(text: e?.instructions ?? '');
    _modality = e?.modality ?? ImagingModality.xray;
    _performer = e?.performedBy ?? ImagingPerformer.radiographer;
    _availability = e?.availability ?? ImagingAvailability.inHouse;
    _portable = e?.portableCapable ?? false;
    _pointOfCare = e?.pointOfCare ?? false;
    _laterality = e?.requiresLaterality ?? false;
    _contrast = e?.contrastAvailable ?? false;
    _active = e?.isActive ?? true;
    _findingsForm = e?.findingsForm;
  }

  @override
  void dispose() {
    for (final c in [_name, _code, _region, _facility, _instructions]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _isReferral => _availability == ImagingAvailability.referral;
  bool get _mayRecordAtBedside => !_isReferral && _performer == ImagingPerformer.clinician;

  void _setModality(ImagingModality m) => setState(() {
        _modality = m;
        // Ultrasound and echo are a doctor's here; offered, not forced.
        if (_isNew && (m == ImagingModality.ultrasound || m == ImagingModality.echo)) {
          _performer = ImagingPerformer.clinician;
        }
      });

  void _save() {
    final name = _name.text.trim();
    final code = _code.text.trim();
    if (name.isEmpty || code.isEmpty) {
      setState(() => _error = 'A study needs a name and a code.');
      return;
    }
    if (!_codePattern.hasMatch(code)) {
      setState(() => _error = 'A code is lowercase letters, digits and underscores, e.g. xr_chest.');
      return;
    }
    if (widget.takenCodes.contains(code)) {
      setState(() => _error = 'Code $code is already used by another study.');
      return;
    }
    final pointOfCare = _mayRecordAtBedside && _pointOfCare;
    // Through the map, so blank text fields are saved as no value.
    Navigator.of(context).pop(ImagingStudy(
      id: widget.existing?.id ?? '',
      code: code,
      name: name,
      modality: _modality,
      bodyRegion: _region.text,
      performedBy: _performer,
      availability: _availability,
      portableCapable: !_isReferral && _portable,
      pointOfCare: pointOfCare,
      requiresLaterality: _laterality,
      contrastAvailable: _contrast,
      referralFacility: _isReferral ? _facility.text : null,
      instructions: _instructions.text,
      findingsForm: pointOfCare ? _findingsForm : null,
      isActive: _active,
      sortOrder: widget.existing?.sortOrder ?? widget.nextSortOrder,
    ).withId(widget.existing?.id ?? ''));
  }

  InputDecoration _dec(String label, {String? hint, String? helper}) => InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        isDense: true,
      );

  Widget _pair(Widget first, Widget second) => LayoutBuilder(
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
              Expanded(flex: 2, child: first),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: second),
            ],
          );
        },
      );

  Widget _sectionLabel(String text) =>
      Text(text, style: context.text.label.copyWith(color: context.colors.textPrimary));

  Widget _switch(String key, String title, bool value, ValueChanged<bool>? onChanged, {String? subtitle}) =>
      SwitchListTile(
        key: Key('imaging-edit-$key'),
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle, style: context.text.helper),
        value: value,
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    final existing = widget.existing;
    return AppDialog(
      title: existing == null ? 'Add Imaging Study' : 'Edit ${existing.name}',
      icon: LucideIcons.scanLine,
      maxWidth: AppDimensions.dialogLarge,
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(
          key: const Key('imaging-edit-save'),
          onPressed: _save,
          child: const Text('Save Study'),
        ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _pair(
            TextField(
              key: const Key('imaging-edit-name'),
              controller: _name,
              decoration: _dec('Study name *', hint: 'e.g. Chest X-ray'),
            ),
            TextField(
              key: const Key('imaging-edit-code'),
              controller: _code,
              readOnly: !_isNew,
              decoration: _dec(
                'Code *',
                hint: 'e.g. xr_chest',
                helper: _isNew ? null : 'Kept on every order of the study',
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          _pair(
            DropdownButtonFormField<ImagingModality>(
              key: const Key('imaging-edit-modality'),
              isExpanded: true,
              initialValue: _modality,
              decoration: _dec('Modality *'),
              items: [
                for (final m in ImagingModality.values) DropdownMenuItem(value: m, child: Text(m.label)),
              ],
              onChanged: (m) {
                if (m != null) _setModality(m);
              },
            ),
            TextField(
              key: const Key('imaging-edit-region'),
              controller: _region,
              decoration: _dec('Body region', hint: 'e.g. Chest'),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          _sectionLabel('Performed by'),
          const SizedBox(height: AppSpacing.xsPlus),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppTabBar<ImagingPerformer>(
              tabKey: const Key('imaging-edit-performer'),
              fitContent: true,
              selectedValue: _performer,
              items: const [
                AppTabItem(
                  value: ImagingPerformer.radiographer,
                  label: 'Radiographer',
                  icon: LucideIcons.building,
                ),
                AppTabItem(
                  value: ImagingPerformer.clinician,
                  label: 'Doctor',
                  icon: LucideIcons.stethoscope,
                ),
              ],
              onSelected: (p) => setState(() => _performer = p),
            ),
          ),
          const SizedBox(height: AppSpacing.field),
          _sectionLabel('Where it is done'),
          const SizedBox(height: AppSpacing.xsPlus),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: AppTabBar<ImagingAvailability>(
              tabKey: const Key('imaging-edit-availability'),
              fitContent: true,
              selectedValue: _availability,
              items: const [
                AppTabItem(
                  value: ImagingAvailability.inHouse,
                  label: 'In-house',
                  icon: LucideIcons.building,
                ),
                AppTabItem(
                  value: ImagingAvailability.referral,
                  label: 'Referral',
                  icon: LucideIcons.truck,
                ),
              ],
              onSelected: (a) => setState(() => _availability = a),
            ),
          ),
          if (_isReferral) ...[
            const SizedBox(height: AppSpacing.field),
            TextField(
              key: const Key('imaging-edit-facility'),
              controller: _facility,
              decoration: _dec(
                'Usual receiving hospital',
                hint: 'e.g. Regional Referral Hospital',
                helper: 'The order may name another.',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          _switch(
            'portable',
            'Available at the bedside',
            !_isReferral && _portable,
            _isReferral ? null : (v) => setState(() => _portable = v),
            subtitle: _isReferral
                ? 'A referral is done at the other hospital.'
                : 'Ordering it then asks whether it is done at the bedside or in the department; '
                    'only a bedside order is booked for a time.',
          ),
          if (_mayRecordAtBedside) ...[
            _switch(
              'point-of-care',
              'Recorded by the examining doctor',
              _pointOfCare,
              (v) => setState(() => _pointOfCare = v),
              subtitle: 'Offered as "Record findings" instead of a request, as eFAST is.',
            ),
            if (_pointOfCare) ...[
              const SizedBox(height: AppSpacing.xs),
              DropdownButtonFormField<ImagingFindingsForm?>(
                key: const Key('imaging-edit-findings-form'),
                isExpanded: true,
                initialValue: _findingsForm,
                decoration: _dec('Findings form'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Free-text report')),
                  for (final f in ImagingFindingsForm.values)
                    DropdownMenuItem(value: f, child: Text('${f.label} findings')),
                ],
                onChanged: (f) => setState(() => _findingsForm = f),
              ),
            ],
          ],
          _switch(
            'laterality',
            'The order names a side (left / right)',
            _laterality,
            (v) => setState(() => _laterality = v),
          ),
          _switch('contrast', 'May be done with contrast', _contrast, (v) => setState(() => _contrast = v)),
          const SizedBox(height: AppSpacing.xs),
          TextField(
            key: const Key('imaging-edit-instructions'),
            controller: _instructions,
            maxLines: null,
            decoration: _dec('Preparation / instructions', hint: 'e.g. Full bladder; name the level'),
          ),
          const SizedBox(height: AppSpacing.sm),
          _switch('active', 'Active (offered when ordering)', _active, (v) => setState(() => _active = v)),
          if (_error != null) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(_error!, key: const Key('imaging-edit-error'), style: context.text.error),
          ],
        ],
      ),
    );
  }
}
