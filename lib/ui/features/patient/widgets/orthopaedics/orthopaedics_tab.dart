import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/fracture.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/repositories/patient_repository.dart';
import '../../../../design_system/design_system.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../controllers/patient_controller.dart';
import 'orthopaedics_dialogs.dart';

/// The Orthopaedics module's page: the patient's fractures, what holds each
/// one, and the checks they need - what was worrying and what is overdue
/// first, then each fracture in turn.
///
/// Patient-scoped, like the stump pathway: a fracture recorded in the ER is
/// the same fracture on the ward and in clinic.
class OrthopaedicsTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const OrthopaedicsTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<OrthopaedicsTab> createState() => _OrthopaedicsTabState();
}

class _OrthopaedicsTabState extends State<OrthopaedicsTab> {
  late final PatientRepository _repo =
      Get.find<PatientController>().patientRepo;

  // Subscribed once per patient, never from build (.agents/AGENTS.md).
  String? _boundPatientId;
  final _subs = <StreamSubscription<dynamic>>[];
  List<Fracture> _fractures = const [];
  List<FractureFixation> _fixations = const [];
  List<FractureObservation> _observations = const [];
  bool _loaded = false;

  /// Moves "due in 20 min" to "overdue" without anybody touching the page.
  Timer? _clock;
  DateTime _now = DateTime.now();

  AuthController? get _auth =>
      Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;

  bool get _canRecord =>
      !widget.encounter.isClosed &&
      ((_auth?.can(AppPermissions.recordVitals) ?? false) ||
          (_auth?.can(AppPermissions.enterProgressNote) ?? false));

  String? get _me => _auth?.user.value?.name;

  @override
  void initState() {
    super.initState();
    _bind(widget.patient.id);
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  @override
  void didUpdateWidget(OrthopaedicsTab old) {
    super.didUpdateWidget(old);
    _bind(widget.patient.id);
  }

  void _bind(String patientId) {
    if (_boundPatientId == patientId) return;
    _boundPatientId = patientId;
    for (final s in _subs) {
      s.cancel();
    }
    _subs
      ..clear()
      ..add(LiveSubscription('Fractures', () => _repo.getFracturesForPatientStream(patientId), (rows) {
        if (!mounted) return;
        setState(() {
          _fractures = rows;
          _loaded = true;
        });
      }))
      ..add(LiveSubscription('Fixations', () => _repo.getFractureFixationsForPatientStream(patientId), (rows) {
        if (mounted) setState(() => _fixations = rows);
      }))
      ..add(LiveSubscription('Fracture observations', () => _repo.getFractureObservationsForPatientStream(patientId), (rows) {
        if (mounted) setState(() => _observations = rows);
      }));
  }

  @override
  void dispose() {
    _clock?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }

  // --- writes ---------------------------------------------------------------

  Future<void> _guard(Future<void> Function() write, String failed) async {
    try {
      await write();
    } catch (e) {
      AppToast.error(failed, '$e'.replaceFirst('Bad state: ', ''));
    }
  }

  Future<void> _recordFracture() async {
    final f = await FractureDialog.show(
      context,
      patientId: widget.patient.id,
      encounterId: widget.encounter.id,
    );
    if (f == null) return;
    await _guard(() => _repo.addFracture(f), 'Fracture not recorded');
  }

  Future<void> _editFracture(Fracture fracture) async {
    final f = await FractureDialog.show(
      context,
      existing: fracture,
      patientId: widget.patient.id,
      encounterId: widget.encounter.id,
    );
    if (f == null) return;
    await _guard(() => _repo.updateFracture(f), 'Fracture not saved');
  }

  Future<void> _addFixation(Fracture fracture) async {
    final x = await FixationDialog.show(
      context,
      fracture: fracture,
      encounterId: widget.encounter.id,
      appliedByName: _me,
    );
    if (x == null) return;
    await _guard(() => _repo.addFractureFixation(x), 'Fixation not saved');
  }

  Future<void> _removeFixation(FractureFixation fixation) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Take off the ${fixation.method.label.toLowerCase()}?'),
        content: const Text(
          'It stays in the record as removed now, and its pin-site care '
          'stops falling due.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('fixation-remove-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Taken off'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _guard(
      () => _repo.updateFractureFixation(fixation.removed(DateTime.now())),
      'Fixation not updated',
    );
  }

  Future<void> _record(
    Fracture fracture,
    FractureObservationKind kind, {
    FractureFixation? device,
  }) async {
    final on = _fixations.where((x) => x.fractureId == fracture.id && x.isOn);
    final devices = switch (kind) {
      FractureObservationKind.pinSite =>
        on.where((x) => x.method.hasPins).toList(),
      FractureObservationKind.castCheck =>
        on.where((x) => x.method.isCast).toList(),
      FractureObservationKind.neurovascular => const <FractureFixation>[],
    };
    final o = await FractureObservationDialog.show(
      context,
      kind: kind,
      fracture: fracture,
      devices: devices,
      device: device,
      encounterId: widget.encounter.id,
      recordedByName: _me,
    );
    if (o == null) return;
    await _guard(
        () => _repo.addFractureObservation(o), '${kind.label} not saved');
  }

  // --- reading --------------------------------------------------------------

  List<FractureFixation> _fixationsOf(Fracture f) => [
        for (final x in _fixations)
          if (x.fractureId == f.id) x,
      ];

  List<FractureObservation> _observationsOf(Fracture f) => [
        for (final o in _observations)
          if (o.fractureId == f.id) o,
      ]..sort((a, b) => b.observedAt.compareTo(a.observedAt));

  /// The latest record of each kind (and of each pinned device), when it
  /// found something: what is worrying now, not everything that ever was.
  List<(Fracture, FractureObservation)> _currentFindings(
      List<Fracture> active) {
    final out = <(Fracture, FractureObservation)>[];
    for (final f in active) {
      final seen = <String>{};
      for (final o in _observationsOf(f)) {
        if (!seen.add('${o.kind.name}:${o.fixationId ?? ''}')) continue;
        if (o.finding.level != FindingLevel.normal) out.add((f, o));
      }
    }
    out.sort((a, b) =>
        b.$2.finding.level.index.compareTo(a.$2.finding.level.index));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final active = [
      for (final f in _fractures)
        if (f.isActive) f,
    ];
    final closed = [
      for (final f in _fractures)
        if (!f.isActive) f,
    ];
    final findings = _currentFindings(active);
    final due = [
      for (final f in active)
        for (final d in fractureChecksDue(f, _fixations, _observations)) (f, d),
    ]..sort((a, b) => a.$2.dueAt.compareTo(b.$2.dueAt));

    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        key: const Key('orthopaedics-tab'),
        padding: AppInsets.pageFor(constraints.maxWidth),
        children: [
          const AppSectionHeader(
            title: 'Fractures',
            icon: LucideIcons.bone,
            subtitle:
                'What is broken, what holds it, and the checks it needs.',
          ),
          // Below the header, not in its trailing slot: at large text a
          // button there leaves the title no room.
          if (_canRecord) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                FilledButton.icon(
                  key: const Key('fracture-add'),
                  icon: const Icon(LucideIcons.plus, size: AppDimensions.iconSm),
                  label: const Text('Record a fracture'),
                  onPressed: _recordFracture,
                ),
              ],
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          for (final (f, o) in findings) ...[
            FindingBanner(
              finding: o.finding,
              title: '${f.label}: ${o.kind.label.toLowerCase()}, '
                  '${DateFormat('d MMM, HH:mm').format(o.observedAt)}',
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          if (due.isNotEmpty) ...[
            _DueCard(
              due: due,
              now: _now,
              canRecord: _canRecord,
              onRecord: (f, d) => _record(f, d.kind, device: d.fixation),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (_loaded && _fractures.isEmpty)
            const AppEmptyState.card(
              key: Key('orthopaedics-empty'),
              icon: LucideIcons.bone,
              title: 'No fractures recorded',
              message: 'Record one to track its fixation, pin-site care and '
                  'neurovascular checks across this and later visits.',
            ),
          for (final f in active) ...[
            _FractureCard(
              fracture: f,
              fixations: _fixationsOf(f),
              observations: _observationsOf(f),
              canRecord: _canRecord,
              onEdit: () => _editFracture(f),
              onAddFixation: () => _addFixation(f),
              onRemoveFixation: _removeFixation,
              onRecord: (kind) => _record(f, kind),
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          if (closed.isNotEmpty)
            AppCard(
              child: ExpansionTile(
                key: const Key('fractures-closed'),
                tilePadding: EdgeInsets.zero,
                title: Text('United or closed (${closed.length})',
                    style: context.text.cardTitle),
                children: [
                  for (final f in closed)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(f.label),
                      subtitle: Text([
                        f.status.label,
                        if (f.endedAt != null)
                          DateFormat('d MMM yyyy').format(f.endedAt!),
                      ].join(' · ')),
                      trailing: _canRecord
                          ? TextButton(
                              onPressed: () => _editFracture(f),
                              child: const Text('Edit'),
                            )
                          : null,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The checks falling due, soonest first, overdue in the warning colour.
class _DueCard extends StatelessWidget {
  final List<(Fracture, FractureCheckDue)> due;
  final DateTime now;
  final bool canRecord;
  final void Function(Fracture, FractureCheckDue) onRecord;

  const _DueCard({
    required this.due,
    required this.now,
    required this.canRecord,
    required this.onRecord,
  });

  static String _span(Duration d) {
    final m = d.inMinutes.abs();
    if (m < 60) return '$m min';
    final h = d.inHours.abs();
    return h < 48 ? '$h h' : '${d.inDays.abs()} days';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AppCard(
      key: const Key('fracture-checks-due'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppSectionHeader(title: 'Checks due', icon: LucideIcons.clock),
          const SizedBox(height: AppSpacing.sm),
          for (final (f, d) in due)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    [
                      d.kind.label,
                      f.label,
                      if (d.fixation != null) d.fixation!.method.label,
                    ].join(' · '),
                    style: context.text.cardTitle,
                  ),
                  d.isOverdueAt(now)
                      ? AppBadge(
                          label: 'Overdue ${_span(now.difference(d.dueAt))}',
                          color: colors.warningStrong,
                          icon: LucideIcons.alarmClock,
                        )
                      : AppBadge.neutral(
                          context,
                          'Due in ${_span(d.dueAt.difference(now))}',
                        ),
                  if (canRecord)
                    TextButton(
                      key: ValueKey(
                          'due-${d.kind.name}-${f.id}-${d.fixation?.id ?? ''}'),
                      onPressed: () => onRecord(f, d),
                      child: const Text('Record'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FractureCard extends StatelessWidget {
  final Fracture fracture;
  final List<FractureFixation> fixations;
  final List<FractureObservation> observations;
  final bool canRecord;
  final VoidCallback onEdit;
  final VoidCallback onAddFixation;
  final ValueChanged<FractureFixation> onRemoveFixation;
  final ValueChanged<FractureObservationKind> onRecord;

  const _FractureCard({
    required this.fracture,
    required this.fixations,
    required this.observations,
    required this.canRecord,
    required this.onEdit,
    required this.onAddFixation,
    required this.onRemoveFixation,
    required this.onRecord,
  });

  static final _date = DateFormat('d MMM yyyy');
  static final _dateTime = DateFormat('d MMM, HH:mm');

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final f = fracture;
    final on = [
      for (final x in fixations)
        if (x.isOn) x,
    ];
    final off = [
      for (final x in fixations)
        if (!x.isOn) x,
    ];
    final hasPins = on.any((x) => x.method.hasPins);
    final hasCast = on.any((x) => x.method.isCast);

    return AppCard(
      key: ValueKey('fracture-${f.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(f.label, style: context.text.sectionTitle),
              AppBadge(
                label: f.openSummary,
                color: f.isOpen ? colors.dangerStrong : colors.textMuted,
              ),
              AppBadge(label: f.status.label, color: colors.infoStrong),
              Tooltip(
                message: f.weightBearing.label,
                child: AppBadge(
                  label: f.weightBearing.short,
                  color: colors.accent,
                  icon: LucideIcons.footprints,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            [
              if (f.mechanism != null) f.mechanism!.label,
              if (f.injuredOn != null) 'injured ${_date.format(f.injuredOn!)}',
              f.neurovascularEveryHours == null
                  ? 'no neurovascular checks asked for'
                  : 'neurovascular checks every ${f.neurovascularEveryHours} h',
            ].join(' · '),
            style: context.text.caption,
          ),
          if (f.notes != null) ...[
            const SizedBox(height: AppSpacing.xxs),
            Text(f.notes!, style: context.text.bodySmall),
          ],
          const SizedBox(height: AppSpacing.md),
          Text('Fixation', style: context.text.label),
          const SizedBox(height: AppSpacing.xxs),
          if (on.isEmpty)
            Text('Nothing holding it yet.', style: context.text.caption),
          for (final x in on)
            Padding(
              key: ValueKey('fixation-${x.id}'),
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xxs),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(x.summary, style: context.text.body),
                        Text(
                          [
                            'on since ${_dateTime.format(x.appliedAt)}',
                            if (x.method.hasPins && x.pinCareEveryHours != null)
                              'pin care every ${x.pinCareEveryHours} h',
                          ].join(' · '),
                          style: context.text.caption,
                        ),
                      ],
                    ),
                  ),
                  if (canRecord)
                    TextButton(
                      key: ValueKey('fixation-remove-${x.id}'),
                      onPressed: () => onRemoveFixation(x),
                      child: const Text('Take off'),
                    ),
                ],
              ),
            ),
          if (off.isNotEmpty)
            Text(
              'Earlier: ${off.map((x) => '${x.method.label} '
                  '(${_date.format(x.appliedAt)} - ${_date.format(x.removedAt!)})').join(', ')}',
              style: context.text.caption,
            ),
          if (observations.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Text('Recent checks', style: context.text.label),
            for (final o in observations.take(5))
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.xxs),
                child: Wrap(
                  spacing: AppSpacing.sm,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${_dateTime.format(o.observedAt)} · ${o.kind.label}'
                      '${o.recordedByName == null ? '' : ' · ${o.recordedByName}'}',
                      style: context.text.caption,
                    ),
                    switch (o.finding.level) {
                      FindingLevel.urgent => AppBadge(
                          label: 'Review now', color: colors.dangerStrong),
                      FindingLevel.concern => AppBadge(
                          label: 'Look again', color: colors.warningStrong),
                      FindingLevel.normal => AppBadge(
                          label: 'No concern', color: colors.successStrong),
                    },
                  ],
                ),
              ),
          ],
          if (canRecord) ...[
            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                OutlinedButton.icon(
                  key: ValueKey('fracture-nv-${f.id}'),
                  icon: const Icon(LucideIcons.activity,
                      size: AppDimensions.iconSm),
                  label: const Text('Neurovascular check'),
                  onPressed: () =>
                      onRecord(FractureObservationKind.neurovascular),
                ),
                if (hasPins)
                  OutlinedButton.icon(
                    key: ValueKey('fracture-pin-${f.id}'),
                    icon: const Icon(LucideIcons.syringe,
                        size: AppDimensions.iconSm),
                    label: const Text('Pin-site care'),
                    onPressed: () => onRecord(FractureObservationKind.pinSite),
                  ),
                if (hasCast)
                  OutlinedButton.icon(
                    key: ValueKey('fracture-cast-${f.id}'),
                    icon: const Icon(LucideIcons.shield,
                        size: AppDimensions.iconSm),
                    label: const Text('Cast check'),
                    onPressed: () =>
                        onRecord(FractureObservationKind.castCheck),
                  ),
                OutlinedButton.icon(
                  key: ValueKey('fracture-fixation-${f.id}'),
                  icon: const Icon(LucideIcons.wrench,
                      size: AppDimensions.iconSm),
                  label: const Text('Add fixation'),
                  onPressed: onAddFixation,
                ),
                TextButton(
                  key: ValueKey('fracture-edit-${f.id}'),
                  onPressed: onEdit,
                  child: const Text('Edit'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
