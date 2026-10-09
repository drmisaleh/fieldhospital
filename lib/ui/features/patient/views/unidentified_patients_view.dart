import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/routes/app_links.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/mci_incident.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/pharmacy_queue.dart';
import '../../../../data/models/unidentified_registry.dart';
import '../../../design_system/design_system.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../dashboard/widgets/schedule_visit_dialog.dart';
import '../../mci/controllers/mci_controller.dart';
import '../../mci/widgets/mci_tag_stock_dialog.dart';
import '../controllers/patient_controller.dart';
import '../widgets/profile/find_patient_by_code_dialog.dart';
import '../widgets/profile/identify_patient_dialogs.dart';
import '../widgets/wristband_print.dart';

/// Every patient in the hospital whose identity is not yet confirmed,
/// wherever they came in, until they are identified. One list, so the ER's
/// unknowns, an MCI's and a ward's are not looked for in three places.
class UnidentifiedPatientsView extends StatefulWidget {
  const UnidentifiedPatientsView({super.key});

  @override
  State<UnidentifiedPatientsView> createState() => _UnidentifiedPatientsViewState();
}

class _UnidentifiedPatientsViewState extends State<UnidentifiedPatientsView> {
  final _searchCtrl = TextEditingController();
  UnidentifiedQuery _query = const UnidentifiedQuery();
  String _search = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  bool _can(String permission) =>
      Get.isRegistered<AuthController>() && Get.find<AuthController>().can(permission);

  void _setQuery(UnidentifiedQuery q) => setState(() => _query = q);

  void _clearAll() {
    _searchCtrl.clear();
    setState(() {
      _search = '';
      _query = _query.cleared;
    });
  }

  @override
  Widget build(BuildContext context) {
    final patientCtrl = Get.find<PatientController>();
    final mci = Get.isRegistered<MciController>() ? Get.find<MciController>() : null;
    return LayoutBuilder(builder: (context, constraints) {
      return Obx(() {
        final now = DateTime.now();
        final incidents = mci?.allIncidents.toList() ?? const <MciIncident>[];
        final rows = UnidentifiedRegistry.rows(
          patients: patientCtrl.patients,
          encounters: patientCtrl.allEncounters,
          incidents: incidents,
          now: now,
        );
        final counts = UnidentifiedRegistry.counts(rows);
        final shown = rows.where((r) => _query.admits(r, now) && r.matches(_search)).toList();
        final places = PharmacyPlaces(wards: patientCtrl.wards, erRooms: patientCtrl.erRooms);
        final withIncident = <String, MciIncident>{
          for (final r in rows)
            if (r.incident != null) r.incident!.id: r.incident!,
        };
        final narrowed = _query.isNarrowed || _search.isNotEmpty;
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: AppInsets.pageFor(constraints.maxWidth).copyWith(bottom: 0),
              sliver: SliverList.list(children: [
                _header(counts[UnidentifiedView.notIdentified] ?? 0),
                const SizedBox(height: AppSpacing.lg),
                _toolbar(counts, withIncident),
                const SizedBox(height: AppSpacing.lg),
                if (shown.isEmpty)
                  AppEmptyState.card(
                    icon: LucideIcons.userCheck,
                    title: narrowed ? 'Nobody matches' : 'Nobody here',
                    message: narrowed ? 'Clear the filters to see the whole list.' : null,
                  ),
              ]),
            ),
            SliverPadding(
              padding: AppInsets.pageFor(constraints.maxWidth).copyWith(top: 0),
              sliver: SliverList.builder(
                itemCount: shown.length,
                itemBuilder: (context, i) => Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: _UnknownPatientCard(
                    row: shown[i],
                    place: _placeOf(shown[i].openVisit, places),
                    canIdentify: _can(AppPermissions.editEncounter),
                  ),
                ),
              ),
            ),
          ],
        );
      });
    });
  }

  static String _placeOf(ClinicalService? visit, PharmacyPlaces places) {
    if (visit == null) return 'No open visit';
    final name = places.of(visit).name;
    final bed = visit.type == ServiceType.admission && (visit.bedNumber ?? '').trim().isNotEmpty
        ? ' · Bed ${visit.bedNumber!.trim()}'
        : '';
    return '$name$bed';
  }

  Widget _header(int notIdentified) {
    return AppPageHeader(
      title: 'Unidentified Patients',
      subtitle: notIdentified == 1
          ? '1 patient not yet identified, from the ER, an MCI or a ward.'
          : '$notIdentified patients not yet identified, from the ER, an MCI or a ward.',
      icon: LucideIcons.userX,
      color: context.colors.warningStrong,
      actions: [
        if (_can(AppPermissions.declareMci) || _can(AppPermissions.accessErPortal))
          OutlinedButton.icon(
            key: const Key('unidentified-tag-stock'),
            onPressed: () => showMciTagStockDialog(context),
            icon: const Icon(LucideIcons.tags, size: AppDimensions.iconSm),
            label: const Text('Pre-made tags'),
          ),
        OutlinedButton.icon(
          key: const Key('unidentified-scan'),
          onPressed: () => showFindPatientByCodeDialog(context),
          icon: const Icon(LucideIcons.scanLine, size: AppDimensions.iconSm),
          label: const Text('Scan band or tag'),
        ),
        if (_can(AppPermissions.createEncounter))
          FilledButton.icon(
            key: const Key('unidentified-register'),
            onPressed: () => showScheduleVisitDialog(context, initialServiceType: ServiceType.er),
            icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
            label: const Text('Register in the ER'),
          ),
      ],
    );
  }

  Widget _toolbar(Map<UnidentifiedView, int> counts, Map<String, MciIncident> incidents) {
    final colors = context.colors;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppTabBar<UnidentifiedView>(
            tabKey: const Key('unidentified-view'),
            selectedValue: _query.view,
            items: [
              for (final v in UnidentifiedView.values)
                AppTabItem(
                  value: v,
                  label: v.label,
                  customTab: Text('${v.label} · ${counts[v] ?? 0}', key: Key('unidentified-view-${v.name}')),
                ),
            ],
            onSelected: (v) => _setQuery(_query.copyWith(view: v)),
          ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: AppDimensions.dialogMedium),
                child: AppSearchField(
                  key: const Key('unidentified-search'),
                  controller: _searchCtrl,
                  hintText: 'Alias, description, MRN or tag',
                  onChanged: (v) => setState(() => _search = v),
                ),
              ),
              _filterMenu(colors, incidents),
              if (_query.isNarrowed || _search.isNotEmpty)
                TextButton.icon(
                  key: const Key('unidentified-clear'),
                  onPressed: _clearAll,
                  icon: const Icon(LucideIcons.funnelX, size: AppDimensions.iconSm),
                  label: const Text('Clear all'),
                ),
            ],
          ),
          ..._activeFilters(colors, incidents),
        ],
      ),
    );
  }

  Widget _filterMenu(AppColors colors, Map<String, MciIncident> incidents) {
    final on = _query.narrowing;
    return MenuAnchor(
      menuChildren: [
        SubmenuButton(
          key: const Key('unidentified-filter-incident'),
          leadingIcon: const Icon(LucideIcons.shieldAlert, size: AppDimensions.iconSm),
          menuChildren: [
            _option(const Key('unidentified-incident-any'), 'Any', _query.incident == null,
                () => _setQuery(_query.copyWith(clearIncident: true))),
            _option(const Key('unidentified-incident-none'), 'Not in an MCI',
                _query.incident == UnidentifiedQuery.noIncident,
                () => _setQuery(_query.copyWith(incident: UnidentifiedQuery.noIncident))),
            for (final i in incidents.values)
              _option(Key('unidentified-incident-${i.id}'), i.name, _query.incident == i.id,
                  () => _setQuery(_query.copyWith(incident: i.id))),
          ],
          child: const Text('MCI'),
        ),
        SubmenuButton(
          key: const Key('unidentified-filter-place'),
          leadingIcon: const Icon(LucideIcons.mapPin, size: AppDimensions.iconSm),
          menuChildren: [
            _option(const Key('unidentified-place-any'), 'Anywhere', _query.place == null,
                () => _setQuery(_query.copyWith(clearPlace: true))),
            for (final p in UnidentifiedPlace.values)
              _option(Key('unidentified-place-${p.name}'), p.label, _query.place == p,
                  () => _setQuery(_query.copyWith(place: p))),
          ],
          child: const Text('Where'),
        ),
        SubmenuButton(
          key: const Key('unidentified-filter-sex'),
          leadingIcon: const Icon(LucideIcons.user, size: AppDimensions.iconSm),
          menuChildren: [
            _option(const Key('unidentified-sex-any'), 'Any', _query.sex == null,
                () => _setQuery(_query.copyWith(clearSex: true))),
            for (final g in Gender.values)
              _option(Key('unidentified-sex-${g.name}'), _sexLabel(g), _query.sex == g,
                  () => _setQuery(_query.copyWith(sex: g))),
          ],
          child: const Text('Sex'),
        ),
        SubmenuButton(
          key: const Key('unidentified-filter-age'),
          leadingIcon: const Icon(LucideIcons.cake, size: AppDimensions.iconSm),
          menuChildren: [
            _option(const Key('unidentified-age-any'), 'Any age', _query.age == null,
                () => _setQuery(_query.copyWith(clearAge: true))),
            for (final a in UnidentifiedAgeBand.values)
              _option(Key('unidentified-age-${a.name}'), a.label, _query.age == a,
                  () => _setQuery(_query.copyWith(age: a))),
          ],
          child: const Text('Estimated age'),
        ),
        SubmenuButton(
          key: const Key('unidentified-filter-arrival'),
          leadingIcon: const Icon(LucideIcons.clock, size: AppDimensions.iconSm),
          menuChildren: [
            _option(const Key('unidentified-arrival-any'), 'Any time', _query.arrival == null,
                () => _setQuery(_query.copyWith(clearArrival: true))),
            for (final a in UnidentifiedArrival.values)
              _option(Key('unidentified-arrival-${a.name}'), a.label, _query.arrival == a,
                  () => _setQuery(_query.copyWith(arrival: a))),
          ],
          child: const Text('Arrived'),
        ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        key: const Key('unidentified-filters'),
        onPressed: () => controller.isOpen ? controller.close() : controller.open(),
        style: on == 0
            ? null
            : OutlinedButton.styleFrom(foregroundColor: colors.accent, side: BorderSide(color: colors.accent)),
        icon: const Icon(LucideIcons.listFilter, size: AppDimensions.iconSm),
        label: Text(on == 0 ? 'Filters' : 'Filters · $on'),
      ),
    );
  }

  static String _sexLabel(Gender g) => g == Gender.other ? 'Not known' : g.displayName;

  Widget _option(Key key, String label, bool selected, VoidCallback onPressed) {
    final colors = context.colors;
    return MenuItemButton(
      key: key,
      onPressed: onPressed,
      leadingIcon: Icon(
        selected ? LucideIcons.circleCheck : LucideIcons.circle,
        size: AppDimensions.iconSm,
        color: selected ? colors.accent : colors.textMuted,
      ),
      child: Text(label, style: selected ? const TextStyle(fontWeight: FontWeight.w600) : null),
    );
  }

  List<Widget> _activeFilters(AppColors colors, Map<String, MciIncident> incidents) {
    final q = _query;
    final chips = [
      if (q.incident != null)
        _chip(
          const Key('unidentified-active-incident'),
          q.incident == UnidentifiedQuery.noIncident ? 'Not in an MCI' : (incidents[q.incident]?.name ?? 'MCI'),
          () => _setQuery(q.copyWith(clearIncident: true)),
        ),
      if (q.place case final p?)
        _chip(const Key('unidentified-active-place'), p.label, () => _setQuery(q.copyWith(clearPlace: true))),
      if (q.sex case final g?)
        _chip(const Key('unidentified-active-sex'), _sexLabel(g), () => _setQuery(q.copyWith(clearSex: true))),
      if (q.age case final a?)
        _chip(const Key('unidentified-active-age'), a.label, () => _setQuery(q.copyWith(clearAge: true))),
      if (q.arrival case final a?)
        _chip(const Key('unidentified-active-arrival'), 'Arrived: ${a.label.toLowerCase()}',
            () => _setQuery(q.copyWith(clearArrival: true))),
    ];
    if (chips.isEmpty) return const [];
    return [
      const SizedBox(height: AppSpacing.md),
      Wrap(spacing: AppSpacing.sm, runSpacing: AppSpacing.sm, children: chips),
    ];
  }

  Widget _chip(Key key, String label, VoidCallback onDeleted) {
    final colors = context.colors;
    return InputChip(
      key: key,
      label: Text(label),
      onDeleted: onDeleted,
      deleteIcon: const Icon(LucideIcons.x, size: AppDimensions.iconXs),
      deleteButtonTooltipMessage: 'Remove this filter',
      labelStyle: context.text.bodySmall.copyWith(fontWeight: FontWeight.w600, color: colors.textPrimary),
      color: AppChip.fill(context, unselected: AppColors.tint(colors.accent)),
      side: BorderSide(color: colors.accent),
      visualDensity: VisualDensity.compact,
    );
  }
}

/// One unknown patient: who they look like, where they are, where their
/// identification stands.
class _UnknownPatientCard extends StatelessWidget {
  final UnidentifiedRow row;
  final String place;
  final bool canIdentify;

  const _UnknownPatientCard({required this.row, required this.place, required this.canIdentify});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final p = row.patient;
    final (statusLabel, statusColor) = switch (row.status) {
      PatientIdentityStatus.verificationPending => ('Awaiting second check', colors.info),
      PatientIdentityStatus.disputed => ('Identity disputed', colors.dangerStrong),
      PatientIdentityStatus.confirmed => ('Identified', colors.success),
      PatientIdentityStatus.suspected => ('Possible match', colors.warning),
      PatientIdentityStatus.unidentified => ('Unidentified', colors.warningStrong),
    };
    final sex = p.gender == Gender.other ? 'Sex not known' : p.gender.displayName;
    final age = p.dobIsEstimated ? 'about ${p.age}' : '${p.age}';
    final label = p.unidentifiedLabel?.trim() ?? '';
    final source = row.incident == null ? 'Emergency' : 'MCI · ${row.incident!.name}';
    final mayIdentify = canIdentify &&
        p.isUnidentified &&
        row.status != PatientIdentityStatus.verificationPending;
    return AppCard(
      key: Key('unidentified-row-${p.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(p.name, style: context.text.sectionTitle),
              AppBadge(label: statusLabel, color: statusColor),
              if (row.deceased) AppBadge(label: 'Deceased', color: colors.textMuted),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text('$sex · $age years · ${p.mrnLabel}', style: context.text.body),
          if (label.isNotEmpty) Text(label, style: context.text.body.copyWith(color: colors.textSecondary)),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Arrived ${DateFormat('d MMM HH:mm').format(row.arrivedAt)} · $source · $place'
            '${row.tags.isEmpty ? '' : ' · Tag ${row.tags.toSet().join(', ')}'}',
            style: context.text.caption,
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                key: Key('unidentified-open-${p.id}'),
                onPressed: () => context.go(AppLinks.patient(p.id)),
                icon: const Icon(LucideIcons.arrowRight, size: AppDimensions.iconSm),
                label: const Text('Open record'),
              ),
              if (p.mrn != null)
                OutlinedButton.icon(
                  key: Key('unidentified-print-${p.id}'),
                  onPressed: () => printPatientWristband(p),
                  icon: const Icon(LucideIcons.printer, size: AppDimensions.iconSm),
                  label: const Text('Print band'),
                ),
              if (mayIdentify)
                OutlinedButton.icon(
                  key: Key('unidentified-identify-${p.id}'),
                  onPressed: () => showIdentifyPatientDialog(context, p),
                  icon: const Icon(LucideIcons.userCheck, size: AppDimensions.iconSm),
                  label: const Text('Identify'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
