import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:icrc_fieldhospital/app/routes/app_links.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter_opened_in_error.dart';

/// Which encounters the history shows.
enum EncounterHistoryFilter {
  all('All'),
  open('Open'),
  opd('Outpatient'),
  er('Emergency'),
  admissions('Admissions');

  const EncounterHistoryFilter(this.label);
  final String label;

  bool accepts(ClinicalService e) => switch (this) {
        all => true,
        open => e.isOpen,
        opd => e.type == ServiceType.opd,
        er => e.type == ServiceType.er,
        admissions => e.type == ServiceType.admission,
      };
}

/// One line of the history: an encounter, and under an admission the
/// encounters that happened during that stay.
class EncounterHistoryGroup {
  final ClinicalService encounter;
  final List<ClinicalService> during;

  const EncounterHistoryGroup(this.encounter, [this.during = const []]);
}

/// The patient's encounters, one compact row each, newest first. Each row
/// opens the encounter, where the work on it is done; the page keeps only
/// what is about the record itself (edit, check a booking in, opened in
/// error). Under "All", the visits made during an admission sit under it.
class PatientEncounterHistory extends StatefulWidget {
  final Patient patient;
  final List<ClinicalService> encounters;

  /// The encounter the clinician came from, marked "Current visit".
  final String? parentEncounterId;

  /// Beside the title: the page's "new encounter" menu.
  final Widget? trailing;

  const PatientEncounterHistory({
    super.key,
    required this.patient,
    required this.encounters,
    this.parentEncounterId,
    this.trailing,
  });

  /// How many groups show before "Show more".
  static const pageSize = 15;

  /// When an encounter began: an admission at its admission, anything else
  /// at its time.
  static DateTime startOf(ClinicalService e) =>
      e.type == ServiceType.admission ? (e.admissionDateTime ?? e.timestamp) : e.timestamp;

  /// [encounters] newest first, with each admission's stay gathered under
  /// it: an encounter of another kind whose time falls between the
  /// admission and its discharge (or now, while it is open). A booked
  /// admission, or one closed as opened in error, gathers nothing.
  static List<EncounterHistoryGroup> group(
    Iterable<ClinicalService> encounters, {
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final all = encounters.toList()..sort((a, b) => startOf(b).compareTo(startOf(a)));
    final stays = <String, List<ClinicalService>>{};
    final placed = <String>{};
    for (final adm in all) {
      if (adm.type != ServiceType.admission ||
          adm.cancelledAt != null ||
          adm.isAdmissionScheduled == true) {
        continue;
      }
      final start = startOf(adm);
      final end = adm.dischargeDateTime ?? at;
      final during = [
        for (final e in all)
          if (e.type != ServiceType.admission &&
              !placed.contains(e.id) &&
              !e.timestamp.isBefore(start) &&
              !e.timestamp.isAfter(end))
            e,
      ];
      stays[adm.id] = during;
      placed.addAll(during.map((e) => e.id));
    }
    return [
      for (final e in all)
        if (!placed.contains(e.id)) EncounterHistoryGroup(e, stays[e.id] ?? const []),
    ];
  }

  @override
  State<PatientEncounterHistory> createState() => _PatientEncounterHistoryState();
}

class _PatientEncounterHistoryState extends State<PatientEncounterHistory> {
  EncounterHistoryFilter _filter = EncounterHistoryFilter.all;
  int _shown = PatientEncounterHistory.pageSize;

  @override
  Widget build(BuildContext context) {
    final groups = _filter == EncounterHistoryFilter.all
        ? PatientEncounterHistory.group(widget.encounters)
        : [
            for (final e in (widget.encounters.where(_filter.accepts).toList()
              ..sort((a, b) => PatientEncounterHistory.startOf(b)
                  .compareTo(PatientEncounterHistory.startOf(a)))))
              EncounterHistoryGroup(e),
          ];
    final visible = groups.take(_shown).toList();
    final hidden = groups.length - visible.length;
    const page = PatientEncounterHistory.pageSize;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppSectionHeader(
          title: 'Encounters',
          icon: LucideIcons.history,
          tintTitle: false,
          subtitle: '${widget.encounters.length} in all',
          trailing: widget.trailing,
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.xsPlus,
          runSpacing: AppSpacing.xsPlus,
          children: [
            for (final f in EncounterHistoryFilter.values)
              ChoiceChip(
                key: ValueKey('encounter-filter-${f.name}'),
                label: Text(
                  f == EncounterHistoryFilter.all
                      ? f.label
                      : '${f.label} (${widget.encounters.where(f.accepts).length})',
                ),
                selected: _filter == f,
                onSelected: (_) => setState(() {
                  _filter = f;
                  _shown = page;
                }),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (groups.isEmpty)
          AppEmptyState.card(
            icon: LucideIcons.history,
            title: _filter == EncounterHistoryFilter.all
                ? 'No encounters yet'
                : 'No ${_filter.label.toLowerCase()} encounters',
          )
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, g) in visible.indexed) ...[
                  if (i > 0) Divider(height: 1, color: context.colors.divider),
                  _EncounterRow(
                    patient: widget.patient,
                    encounter: g.encounter,
                    isCurrent: g.encounter.id == widget.parentEncounterId,
                  ),
                  for (final d in g.during)
                    _EncounterRow(
                      patient: widget.patient,
                      encounter: d,
                      isCurrent: d.id == widget.parentEncounterId,
                      nested: true,
                    ),
                ],
              ],
            ),
          ),
        if (hidden > 0)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('encounter-history-more'),
                onPressed: () => setState(() => _shown += page),
                icon: const Icon(LucideIcons.chevronDown, size: AppDimensions.iconSm),
                label: Text('Show ${hidden < page ? hidden : page} more of $hidden'),
              ),
            ),
          ),
      ],
    );
  }
}

/// Where an encounter stands, in words and a hue.
(String, Color) encounterStanding(BuildContext context, ClinicalService e) {
  final colors = context.colors;
  if (e.cancelledAt != null) {
    return e.type == ServiceType.opd
        ? ('Cancelled', colors.textMuted)
        : ('Opened in error', colors.dangerStrong);
  }
  if (e.isNoShow == true) return ('No-show', colors.warningStrong);
  if (e.isAdmissionScheduled == true) return ('Booked', colors.warningStrong);
  if (e.dischargeDateTime != null) {
    return (e.type == ServiceType.admission ? 'Discharged' : 'Completed', colors.textMuted);
  }
  if (e.type == ServiceType.opd) return (e.opdState.label, colors.successStrong);
  return ('Open', colors.successStrong);
}

class _EncounterRow extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;
  final bool isCurrent;
  final bool nested;

  const _EncounterRow({
    required this.patient,
    required this.encounter,
    required this.isCurrent,
    this.nested = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final e = encounter;
    final (standing, standingHue) = encounterStanding(context, e);
    final closedInError = e.cancelledAt != null;

    final row = InkWell(
      key: ValueKey('encounter-row-${e.id}'),
      onTap: () => context.go(
        AppLinks.encounter(e.id),
        extra: {'patient': patient, 'encounter': e},
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          nested ? AppSpacing.xxl : AppSpacing.lg,
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.md,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppIconTile(
              icon: _icon(e),
              color: closedInError ? colors.textMuted : _hue(context, e),
              size: AppIconTileSize.small,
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
                        _title(e),
                        style: context.text.cardTitle.copyWith(
                          color: closedInError ? colors.textMuted : null,
                          decoration: closedInError ? TextDecoration.lineThrough : null,
                        ),
                      ),
                      AppBadge(label: standing, color: standingHue),
                      if (e.triageLevel != null)
                        AppBadge(
                          label: e.triageLevel!.shortName,
                          color: e.triageLevel!.color,
                          icon: e.triageLevel!.icon,
                        ),
                      if (isCurrent)
                        AppBadge(
                          label: 'Current visit',
                          color: colors.accent,
                          icon: LucideIcons.bookmarkCheck,
                          outlined: true,
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(_detail(e), style: context.text.bodySmall),
                  if (closedInError && (e.cancelReason ?? '').isNotEmpty)
                    Text('Reason: ${e.cancelReason}', style: context.text.caption),
                ],
              ),
            ),
            _RowMenu(patient: patient, encounter: e),
          ],
        ),
      ),
    );
    if (!nested) return row;
    // A visit during a stay hangs off the admission above it.
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: AppColors.tintBorder(colors.info), width: AppSpacing.xs),
        ),
      ),
      child: row,
    );
  }

  static Color _hue(BuildContext context, ClinicalService e) => switch (e.type) {
        ServiceType.opd => context.colors.accent,
        ServiceType.er => context.colors.dangerStrong,
        ServiceType.admission => context.colors.info,
      };

  static IconData _icon(ClinicalService e) => switch (e.type) {
        ServiceType.opd => LucideIcons.stethoscope,
        ServiceType.er => LucideIcons.activity,
        ServiceType.admission => e.isDaycare == true ? LucideIcons.scissors : LucideIcons.hotel,
      };

  static String _title(ClinicalService e) => switch (e.type) {
        ServiceType.opd => 'Outpatient visit',
        ServiceType.er => 'Emergency visit',
        ServiceType.admission => e.isDaycare == true ? 'Daycare admission' : 'Admission',
      };

  /// When, where, how it ended and who opened it.
  static String _detail(ClinicalService e) {
    final ctrl = Get.isRegistered<PatientController>() ? Get.find<PatientController>() : null;
    final auth = Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final parts = <String>[
      DateFormat('MMM d, yyyy · HH:mm').format(PatientEncounterHistory.startOf(e)),
    ];
    switch (e.type) {
      case ServiceType.opd:
        if ((e.clinicName ?? '').isNotEmpty) parts.add(e.clinicName!);
      case ServiceType.er:
        final room = ctrl?.erRoomById(e.erRoomId);
        if (room != null) parts.add(room.name);
      case ServiceType.admission:
        final ward = ctrl?.wards.firstWhereOrNull((w) => e.isOnWard(w));
        if (ward != null) {
          parts.add('Ward ${ward.code}');
        } else if ((e.wardNumber ?? '').isNotEmpty) {
          parts.add('Ward ${e.wardNumber}');
        }
        if ((e.bedNumber ?? '').isNotEmpty) parts.add('Bed ${e.bedNumber}');
    }
    final out = e.dischargeDateTime;
    if (out != null) {
      final disp = e.disposition;
      final how = disp == EncounterDisposition.referToHospital &&
              (e.referredHospitalName ?? '').isNotEmpty
          ? 'Referred to ${e.referredHospitalName}'
          : disp?.displayName;
      parts.add('${how ?? 'Ended'} ${DateFormat('MMM d, HH:mm').format(out)}');
    }
    if ((e.icrcId ?? '').isNotEmpty) parts.add('ICRC ID ${e.icrcId}');
    final by = auth?.getUserName(e.createdBy, fallback: '') ?? '';
    if (by.isNotEmpty) parts.add('by $by');
    return parts.join(' · ');
  }
}

/// What the page itself does to an encounter: correct the record, check a
/// booking in, or close one opened in error. Everything else is done on the
/// encounter.
class _RowMenu extends StatelessWidget {
  final Patient patient;
  final ClinicalService encounter;

  const _RowMenu({required this.patient, required this.encounter});

  @override
  Widget build(BuildContext context) {
    final canEdit = Get.isRegistered<AuthController>() &&
        Get.find<AuthController>().can(AppPermissions.editEncounter);
    final e = encounter;
    final items = <(String, String, IconData)>[
      if (canEdit && e.isAdmissionScheduled == true && e.isOpen)
        ('check_in', 'Check In', LucideIcons.userCheck),
      // A closed visit is read-only (ClinicalService.isClosed).
      if (canEdit && !e.isClosed) ('edit', 'Edit Details', LucideIcons.pencil),
      if (canEdit && canMarkOpenedInError(e)) ('error', 'Opened in Error', LucideIcons.fileX),
      if (canEdit && e.cancelledAt != null) ('restore', 'Restore', LucideIcons.undo2),
    ];
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(AppSpacing.sm),
        child: Icon(
          LucideIcons.chevronRight,
          size: AppDimensions.iconSm,
          color: context.colors.textMuted,
        ),
      );
    }
    return PopupMenuButton<String>(
      key: ValueKey('encounter-row-menu-${e.id}'),
      tooltip: 'More',
      icon: Icon(
        LucideIcons.moreVertical,
        size: AppDimensions.iconSm,
        color: context.colors.textMuted,
      ),
      onSelected: (v) {
        switch (v) {
          case 'check_in':
          case 'edit':
            context.push(
              AppLinks.newEncounter(patient.id),
              extra: {'patientId': patient.id, 'type': e.type, 'existingEncounter': e},
            );
          case 'error':
            markEncounterOpenedInError(context, e);
          case 'restore':
            restoreEncounterOpenedInError(e);
        }
      },
      itemBuilder: (_) => [
        for (final (value, label, icon) in items)
          PopupMenuItem<String>(
            value: value,
            child: Row(
              children: [
                Icon(icon, size: AppDimensions.iconSm),
                const SizedBox(width: AppSpacing.md),
                Flexible(child: Text(label)),
              ],
            ),
          ),
      ],
    );
  }
}
