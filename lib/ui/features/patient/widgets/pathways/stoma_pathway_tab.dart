import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/stoma_observation.dart';
import '../../../../../data/models/stoma_pathway.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../common/widgets/app_toast.dart';
import '../../controllers/patient_controller.dart';
import 'pathway_lens.dart';

/// The stoma-closure lens: today's visit seen against the whole pathway.
///
/// The tab is encounter-scoped, the record it shows is not. That is the point
/// - a takedown admission needs to see the laparotomy that formed the stoma
/// months ago and the contrast study in between, none of which happened here.
class StomaPathwayTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const StomaPathwayTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<StomaPathwayTab> createState() => _StomaPathwayTabState();
}

class _StomaPathwayTabState extends State<StomaPathwayTab> {
  final DatabaseService _db = Get.find<DatabaseService>();
  final AuthController _auth = Get.find<AuthController>();

  String? _selectedPathwayId;

  // Memoised, never built in build(): a stream made inline is torn down and
  // reopened on every repaint. Guarded by the id it was opened for so calling
  // this again for the same pathway is a no-op.
  String? _boundPathwayId;
  StreamSubscription<List<StomaObservation>>? _observationSub;
  List<StomaObservation> _observations = const [];

  bool get _canRecord =>
      !widget.encounter.isClosed &&
      (_auth.can(AppPermissions.recordVitals) ||
          _auth.can(AppPermissions.enterProgressNote));

  static final _date = DateFormat('d MMM yyyy');
  static final _dateTime = DateFormat('d MMM, HH:mm');

  /// Rebinds when the hospital's open pathways change. A worker, not a read
  /// inside the Obx below: the project's rule is that an Obx builder is a
  /// pure render function, and binding a stream from one is exactly the thing
  /// that reopens a subscription on every repaint.
  Worker? _pathwayWorker;

  @override
  void initState() {
    super.initState();
    final ctrl = Get.find<PatientController>();
    _rebind(ctrl);
    _pathwayWorker = ever(ctrl.openStomaPathways, (_) => _rebind(ctrl));
  }

  @override
  void dispose() {
    _pathwayWorker?.dispose();
    _observationSub?.cancel();
    super.dispose();
  }

  /// The pathway the lens is pointed at: the one the clinician picked, else
  /// the most recently formed. Null when the patient has none open.
  StomaPathway? _current(PatientController ctrl) {
    final open = ctrl.openStomaPathwaysFor(widget.patient.id);
    if (open.isEmpty) return null;
    for (final p in open) {
      if (p.id == _selectedPathwayId) return p;
    }
    return open.first;
  }

  void _rebind(PatientController ctrl) => _watchObservations(_current(ctrl)?.id);

  void _watchObservations(String? pathwayId) {
    if (_boundPathwayId == pathwayId) return;
    _boundPathwayId = pathwayId;
    _observationSub?.cancel();
    _observationSub = null;
    if (pathwayId == null) {
      _observations = const [];
      return;
    }
    _observationSub = LiveSubscription('Stoma observations', () => _db.getStomaObservationsStream(pathwayId), (rows) {
      if (mounted) setState(() => _observations = rows);
    });
  }

  Future<void> _startPathway(PatientController ctrl) async {
    final now = DateTime.now();
    await ctrl.patientRepo.addStomaPathway(StomaPathway(
      id: '',
      patientId: widget.patient.id,
      creationDate: DateTime(now.year, now.month, now.day),
      creationEncounterId: widget.encounter.id,
      createdAt: now,
    ));
    if (!mounted) return;
    AppToast.snackbar('Stoma pathway started',
        'This visit is recorded as the one it was formed at.');
  }

  Future<void> _advance(
      PatientController ctrl, StomaPathway pathway, StomaStatus to) async {
    await ctrl.patientRepo.updateStomaPathway(
      pathway.copyWith(
        status: to,
        takedownEncounterId: to == StomaStatus.reversed
            ? widget.encounter.id
            : pathway.takedownEncounterId,
        endedAt: to.isTerminal ? DateTime.now() : null,
        updatedAt: DateTime.now(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final def = ClinicalModule.stomaClosure.definition;

    return Obx(() {
      final ctrl = Get.find<PatientController>();
      final open = ctrl.openStomaPathwaysFor(widget.patient.id);

      if (open.isEmpty) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: PathwayEmptyState(
                module: ClinicalModule.stomaClosure,
                explanation:
                    'This patient has no stoma on record. Starting one here '
                    'marks this visit as the operation that formed it, and the '
                    'pathway then follows them to the outpatient contrast '
                    'study and the takedown.',
                actionLabel: 'Start a stoma pathway',
                onStart: _canRecord ? () => _startPathway(ctrl) : null,
              ),
            ),
          ),
        );
      }

      final pathway = _current(ctrl)!;

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                PathwaySelector<StomaPathway>(
                  pathways: open,
                  selected: pathway,
                  accent: def.accent,
                  label: (p) => '${p.label} · ${_date.format(p.creationDate)}',
                  onSelected: (p) {
                    setState(() => _selectedPathwayId = p.id);
                    _rebind(ctrl);
                  },
                ),
                PathwayPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PathwayHeading(
                        icon: def.icon,
                        accent: def.accent,
                        title: pathway.label,
                        subtitle:
                            'Formed ${_date.format(pathway.creationDate)}',
                        trailing: [
                          PathwayChip(pathway.status.displayName,
                              color: def.accent),
                          if (pathway.isTakedownReady)
                            const PathwayChip('Distal loop clear',
                                color: Color(0xFF10B981),
                                icon: LucideIcons.check),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        children: [
                          PathwayFact('Type', pathway.stomaType.displayName),
                          PathwayFact(
                              'Configuration', pathway.configuration.displayName),
                          PathwayFact('Contrast study',
                              pathway.clearanceStatus.displayName),
                          if (pathway.distalLoopogramDate != null)
                            PathwayFact('Studied on',
                                _date.format(pathway.distalLoopogramDate!)),
                        ],
                      ),
                      if (_canRecord) ...[
                        const Divider(height: 24),
                        _advanceRow(ctrl, pathway, def.accent),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                PathwayPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PathwayHeading(
                        icon: LucideIcons.milestone,
                        accent: def.accent,
                        title: 'Pathway so far',
                        subtitle: 'Across every visit, not just this one',
                      ),
                      const SizedBox(height: 16),
                      PathwayTimeline(
                        accent: def.accent,
                        format: _date.format,
                        milestones: _milestones(pathway),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                PathwayPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      PathwayHeading(
                        icon: LucideIcons.clipboardList,
                        accent: def.accent,
                        title: 'Stoma observations',
                        subtitle: _observations.isEmpty
                            ? 'None recorded yet'
                            : '${_observations.length} recorded',
                      ),
                      if (_observations.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _observationTable(),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    });
  }

  List<PathwayMilestone> _milestones(StomaPathway pathway) {
    final firstFlatus = _observations
        .where((o) => o.flatusPassed == true)
        .fold<DateTime?>(
            null,
            (earliest, o) => earliest == null || o.observedAt.isBefore(earliest)
                ? o.observedAt
                : earliest);
    return [
      PathwayMilestone(
        label: 'Stoma formed',
        on: pathway.creationDate,
        detail: pathway.label,
        done: true,
      ),
      PathwayMilestone(
        label: 'Distal contrast study',
        on: pathway.distalLoopogramDate,
        detail: pathway.clearanceStatus == DistalClearance.notDone
            ? 'Not done'
            : pathway.clearanceStatus.displayName,
        done: pathway.distalLoopogramDate != null,
      ),
      PathwayMilestone(
        label: 'Ready for takedown',
        done: pathway.status == StomaStatus.readyForTakedown ||
            pathway.status == StomaStatus.reversed ||
            pathway.status == StomaStatus.closed,
      ),
      PathwayMilestone(
        label: 'Reversed',
        detail: firstFlatus == null
            ? null
            : 'first flatus ${_dateTime.format(firstFlatus)}',
        done: pathway.status == StomaStatus.reversed ||
            pathway.status == StomaStatus.closed,
      ),
      PathwayMilestone(
        label: 'Closed',
        on: pathway.endedAt,
        done: pathway.status == StomaStatus.closed,
      ),
    ];
  }

  Widget _advanceRow(
      PatientController ctrl, StomaPathway pathway, Color accent) {
    final next = pathway.status.next.toList();
    if (next.isEmpty) {
      return const Text('This pathway is closed.',
          style: TextStyle(fontSize: 12, color: Colors.grey));
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        const Text('Move to:',
            style: TextStyle(fontSize: 12, color: Colors.grey)),
        for (final to in next)
          OutlinedButton(
            onPressed: () => _advance(ctrl, pathway, to),
            style: OutlinedButton.styleFrom(
              foregroundColor: accent,
              side: BorderSide(color: accent.withValues(alpha: 0.5)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            ),
            child: Text(to.displayName,
                style: const TextStyle(fontSize: 12)),
          ),
      ],
    );
  }

  Widget _observationTable() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        columnSpacing: 22,
        headingRowHeight: 34,
        dataRowMinHeight: 34,
        dataRowMaxHeight: 44,
        columns: const [
          DataColumn(label: Text('Time')),
          DataColumn(label: Text('Flatus')),
          DataColumn(label: Text('Stool')),
          DataColumn(label: Text('Output'), numeric: true),
          DataColumn(label: Text('Consistency')),
          DataColumn(label: Text('Leak')),
          DataColumn(label: Text('Skin')),
          DataColumn(label: Text('By')),
        ],
        rows: [
          for (final o in _observations.reversed)
            DataRow(cells: [
              DataCell(Text(_dateTime.format(o.observedAt))),
              DataCell(Text(_yesNo(o.flatusPassed))),
              DataCell(Text(_yesNo(o.stoolPassed))),
              DataCell(Text(o.outputMl == null ? '' : '${o.outputMl} ml')),
              DataCell(Text(o.effluentConsistency?.displayName ?? '')),
              DataCell(Text(_yesNo(o.applianceLeak))),
              DataCell(Text(o.peristomalSkin?.displayName ?? '')),
              DataCell(Text(o.recordedByName ?? '',
                  style: const TextStyle(fontSize: 11))),
            ]),
        ],
      ),
    );
  }

  static String _yesNo(bool? value) =>
      value == null ? '' : (value ? 'Yes' : 'No');
}
