import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/stump_observation.dart';
import '../../../../../data/models/stump_pathway.dart';
import '../../../../../data/models/physio_episode.dart';
import '../../../../../data/models/physio_session.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../common/widgets/app_toast.dart';
import '../../controllers/patient_controller.dart';
import 'pathway_lens.dart';

/// The stump-revision lens: today's visit seen against the whole pathway.
///
/// A bilateral amputee has two of these open at once, so the tab asks which
/// limb rather than assuming there is only one.
class StumpPathwayTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const StumpPathwayTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<StumpPathwayTab> createState() => _StumpPathwayTabState();
}

class _StumpPathwayTabState extends State<StumpPathwayTab> {
  final DatabaseService _db = Get.find<DatabaseService>();
  final AuthController _auth = Get.find<AuthController>();

  String? _selectedPathwayId;

  // Memoised behind an id guard and bound from a worker, never from build.
  String? _boundPathwayId;
  StreamSubscription<List<StumpObservation>>? _observationSub;
  List<StumpObservation> _observations = const [];
  Worker? _pathwayWorker;

  // The other half of the stump <-> physiotherapy link. The limb's record
  // says what it looks like; the course says what the patient can do with it,
  // and that is what actually decides prosthetic readiness.
  String? _boundPhysioEpisodeId;
  StreamSubscription<List<PhysioSession>>? _physioSub;
  List<PhysioSession> _physioSessions = const [];

  bool get _canRecord =>
      !widget.encounter.isClosed &&
      (_auth.can(AppPermissions.recordVitals) ||
          _auth.can(AppPermissions.enterProgressNote));

  static final _date = DateFormat('d MMM yyyy');
  static final _dateTime = DateFormat('d MMM, HH:mm');

  @override
  void initState() {
    super.initState();
    final ctrl = Get.find<PatientController>();
    _rebind(ctrl);
    _pathwayWorker = ever(ctrl.openStumpPathways, (_) => _rebind(ctrl));
  }

  @override
  void dispose() {
    _pathwayWorker?.dispose();
    _observationSub?.cancel();
    _physioSub?.cancel();
    super.dispose();
  }

  StumpPathway? _current(PatientController ctrl) {
    final open = ctrl.openStumpPathwaysFor(widget.patient.id);
    if (open.isEmpty) return null;
    for (final p in open) {
      if (p.id == _selectedPathwayId) return p;
    }
    return open.first;
  }

  void _rebind(PatientController ctrl) {
    final pathwayId = _current(ctrl)?.id;
    _watchObservations(pathwayId);
    _watchPhysio(pathwayId == null ? null : ctrl.physioEpisodeForStump(pathwayId));
  }

  void _watchPhysio(PhysioEpisode? episode) {
    if (_boundPhysioEpisodeId == episode?.id) return;
    _boundPhysioEpisodeId = episode?.id;
    _physioSub?.cancel();
    _physioSub = null;
    if (episode == null) {
      _physioSessions = const [];
      return;
    }
    _physioSub = LiveSubscription('Physiotherapy sessions', () => _db.getPhysioSessionsStream(episode.id), (rows) {
      if (mounted) setState(() => _physioSessions = rows);
    });
  }

  /// The most recent mobility level recorded on the linked course.
  MobilityLevel? get _latestMobility {
    for (final s in _physioSessions.reversed) {
      if (s.attendance.wasSeen && s.mobilityLevel != null) {
        return s.mobilityLevel;
      }
    }
    return null;
  }

  void _watchObservations(String? pathwayId) {
    if (_boundPathwayId == pathwayId) return;
    _boundPathwayId = pathwayId;
    _observationSub?.cancel();
    _observationSub = null;
    if (pathwayId == null) {
      _observations = const [];
      return;
    }
    _observationSub = LiveSubscription('Stump observations', () => _db.getStumpObservationsStream(pathwayId), (rows) {
      if (mounted) setState(() => _observations = rows);
    });
  }

  Future<void> _startPathway(PatientController ctrl) async {
    final now = DateTime.now();
    await ctrl.patientRepo.addStumpPathway(StumpPathway(
      id: '',
      patientId: widget.patient.id,
      amputationDate: DateTime(now.year, now.month, now.day),
      amputationEncounterId: widget.encounter.id,
      createdAt: now,
    ));
    if (!mounted) return;
    AppToast.snackbar('Stump pathway started',
        'Set the level and side on the pathway, then record measurements.');
  }

  Future<void> _advance(
      PatientController ctrl, StumpPathway pathway, StumpStatus to) async {
    await ctrl.patientRepo.updateStumpPathway(
      pathway.copyWith(status: to, updatedAt: DateTime.now()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final def = ClinicalModule.stumpRevision.definition;

    return Obx(() {
      final ctrl = Get.find<PatientController>();
      final open = ctrl.openStumpPathwaysFor(widget.patient.id);

      if (open.isEmpty) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: PathwayEmptyState(
                module: ClinicalModule.stumpRevision,
                explanation:
                    'This patient has no residual limb on record. Starting a '
                    'pathway here marks this visit as the amputation, and it '
                    'then follows them through dressing clinics, any revision '
                    'and prosthetic fitting.',
                actionLabel: 'Start a stump pathway',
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
                PathwaySelector<StumpPathway>(
                  pathways: open,
                  selected: pathway,
                  accent: def.accent,
                  label: (p) => p.label,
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
                            'Amputated ${_date.format(pathway.amputationDate)}',
                        trailing: [
                          PathwayChip(pathway.status.displayName,
                              color: def.accent),
                          if (pathway.boneProminencePresent)
                            const PathwayChip('Bone prominence',
                                color: Color(0xFFF59E0B),
                                icon: LucideIcons.triangleAlert),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        children: [
                          PathwayFact(
                              'Level', pathway.amputationLevel.displayName),
                          PathwayFact('Side', pathway.laterality.label),
                          if (pathway.phantomPainSeverity != null)
                            PathwayFact('Phantom pain',
                                '${pathway.phantomPainSeverity}/10'),
                          if (_latestCircumference() != null)
                            PathwayFact('Latest circumference',
                                '${_latestCircumference()!.toStringAsFixed(1)} cm'),
                          // What the patient can actually do, from the
                          // physiotherapy course. Absent when no course is
                          // linked, which is itself worth seeing on a limb
                          // heading for a socket.
                          if (_latestMobility != null)
                            PathwayFact(
                                'Mobility', _latestMobility!.displayName),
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
                        icon: LucideIcons.ruler,
                        accent: def.accent,
                        title: 'Stump measurements',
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

  double? _latestCircumference() {
    for (final o in _observations.reversed) {
      if (o.circumferenceCm != null) return o.circumferenceCm;
    }
    return null;
  }

  List<PathwayMilestone> _milestones(StumpPathway pathway) {
    final reached = <StumpStatus>{
      StumpStatus.acuteHealing,
      if (pathway.status != StumpStatus.acuteHealing) StumpStatus.scarMaturation,
    };
    bool done(StumpStatus s) =>
        pathway.status == s || reached.contains(s);

    return [
      PathwayMilestone(
        label: 'Amputation',
        on: pathway.amputationDate,
        detail: pathway.label,
        done: true,
      ),
      PathwayMilestone(
        label: 'Acute healing',
        done: true,
      ),
      PathwayMilestone(
        label: 'Scar maturation',
        done: done(StumpStatus.scarMaturation),
      ),
      if (pathway.status == StumpStatus.revisionRequired ||
          pathway.status == StumpStatus.postRevisionHealing)
        PathwayMilestone(
          label: 'Revision',
          detail: pathway.boneProminencePresent
              ? 'bone prominence under the scar'
              : null,
          done: pathway.status == StumpStatus.postRevisionHealing,
        ),
      PathwayMilestone(
        label: 'Prosthetic fitting',
        detail: pathway.prostheticCenterReferralId == null
            ? null
            : 'referred to a prosthetic centre',
        done: pathway.status == StumpStatus.prostheticFitting ||
            pathway.status == StumpStatus.rehabilitated,
      ),
      PathwayMilestone(
        label: 'Rehabilitated',
        on: pathway.endedAt,
        done: pathway.status == StumpStatus.rehabilitated,
      ),
    ];
  }

  Widget _advanceRow(
      PatientController ctrl, StumpPathway pathway, Color accent) {
    final next = pathway.status.next.toList();
    if (next.isEmpty) {
      return const Text('Nothing further to record on this pathway.',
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
            child: Text(to.displayName, style: const TextStyle(fontSize: 12)),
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
          DataColumn(label: Text('Circumference'), numeric: true),
          DataColumn(label: Text('From scar'), numeric: true),
          DataColumn(label: Text('Phantom pain'), numeric: true),
          DataColumn(label: Text('Wound')),
          DataColumn(label: Text('Wrapped')),
          DataColumn(label: Text('By')),
        ],
        rows: [
          for (final o in _observations.reversed)
            DataRow(cells: [
              DataCell(Text(_dateTime.format(o.observedAt))),
              DataCell(Text(o.circumferenceCm == null
                  ? ''
                  : '${o.circumferenceCm!.toStringAsFixed(1)} cm')),
              DataCell(Text(o.measuredAtCmFromScar == null
                  ? ''
                  : '${o.measuredAtCmFromScar!.toStringAsFixed(0)} cm')),
              DataCell(Text(
                  o.phantomPainScore == null ? '' : '${o.phantomPainScore}/10')),
              DataCell(Text(o.woundCondition?.displayName ?? '')),
              DataCell(Text(o.wrappingApplied == null
                  ? ''
                  : (o.wrappingApplied! ? 'Yes' : 'No'))),
              DataCell(Text(o.recordedByName ?? '',
                  style: const TextStyle(fontSize: 11))),
            ]),
        ],
      ),
    );
  }
}
