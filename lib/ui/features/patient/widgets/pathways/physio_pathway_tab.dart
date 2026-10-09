import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../../data/models/app_permissions.dart';
import '../../../../../data/models/clinical_module.dart';
import '../../../../../data/models/clinical_service.dart';
import '../../../../../data/models/patient.dart';
import '../../../../../data/models/physio_catalog.dart';
import '../../../../../data/models/physio_episode.dart';
import '../../../../../data/models/physio_goal.dart';
import '../../../../../data/models/physio_session.dart';
import '../../../../../data/models/stump_pathway.dart';
import '../../../../../data/services/database_service.dart';
import 'package:icrc_fieldhospital/data/services/live_feeds.dart';
import '../../../auth/controllers/auth_controller.dart';
import '../../../common/widgets/app_toast.dart';
import '../../controllers/patient_controller.dart';
import '../charts/pathway_chart_scaffold.dart';
import 'pathway_lens.dart';

/// The physiotherapy lens: today's visit seen against the whole course.
///
/// A patient may have two courses open at once — a transtibial amputation and
/// a contralateral burn contracture are not the same set of goals — so this
/// asks which rather than assuming one, the way the stump tab does.
class PhysioPathwayTab extends StatefulWidget {
  final Patient patient;
  final ClinicalService encounter;

  const PhysioPathwayTab({
    super.key,
    required this.patient,
    required this.encounter,
  });

  @override
  State<PhysioPathwayTab> createState() => _PhysioPathwayTabState();
}

class _PhysioPathwayTabState extends State<PhysioPathwayTab> {
  final DatabaseService _db = Get.find<DatabaseService>();
  final AuthController _auth = Get.find<AuthController>();

  String? _selectedEpisodeId;

  // Memoised behind an id guard and bound from a worker, never from build.
  String? _boundEpisodeId;
  StreamSubscription<List<PhysioSession>>? _sessionSub;
  StreamSubscription<List<PhysioGoal>>? _goalSub;
  List<PhysioSession> _sessions = const [];
  List<PhysioGoal> _goals = const [];
  Worker? _episodeWorker;

  bool get _canRecord =>
      !widget.encounter.isClosed && _auth.can(AppPermissions.recordPhysioSession);

  static final _date = DateFormat('d MMM yyyy');
  static final _dateTime = DateFormat('d MMM, HH:mm');

  @override
  void initState() {
    super.initState();
    final ctrl = Get.find<PatientController>();
    _rebind(ctrl);
    _episodeWorker = ever(ctrl.openPhysioEpisodes, (_) => _rebind(ctrl));
  }

  @override
  void dispose() {
    _episodeWorker?.dispose();
    _sessionSub?.cancel();
    _goalSub?.cancel();
    super.dispose();
  }

  PhysioEpisode? _current(PatientController ctrl) {
    final open = ctrl.openPhysioEpisodesFor(widget.patient.id);
    if (open.isEmpty) return null;
    for (final e in open) {
      if (e.id == _selectedEpisodeId) return e;
    }
    return open.first;
  }

  void _rebind(PatientController ctrl) => _watch(_current(ctrl)?.id);

  void _watch(String? episodeId) {
    if (_boundEpisodeId == episodeId) return;
    _boundEpisodeId = episodeId;
    _sessionSub?.cancel();
    _goalSub?.cancel();
    _sessionSub = null;
    _goalSub = null;
    if (episodeId == null) {
      _sessions = const [];
      _goals = const [];
      return;
    }
    _sessionSub = LiveSubscription('Physiotherapy sessions', () => _db.getPhysioSessionsStream(episodeId), (rows) {
      if (mounted) setState(() => _sessions = rows);
    });
    _goalSub = LiveSubscription('Physiotherapy goals', () => _db.getPhysioGoalsStream(episodeId), (rows) {
      if (mounted) setState(() => _goals = rows);
    });
  }

  /// The stump this course is for, when it is for one. Read from the
  /// controller's open list rather than fetched: the prosthetic list already
  /// streams it, so this costs nothing.
  StumpPathway? _linkedStump(PatientController ctrl, PhysioEpisode episode) {
    final id = episode.stumpPathwayId;
    if (id == null || id.isEmpty) return null;
    for (final p in ctrl.openStumpPathwaysFor(widget.patient.id)) {
      if (p.id == id) return p;
    }
    return null;
  }

  PhysioSession? get _latestSeen {
    for (final s in _sessions.reversed) {
      if (s.attendance.wasSeen) return s;
    }
    return null;
  }

  Future<void> _startEpisode(PatientController ctrl) async {
    final now = DateTime.now();
    // An open stump pathway is the commonest reason this patient is here, so
    // offer to link it rather than making the physiotherapist find it later.
    final stumps = ctrl.openStumpPathwaysFor(widget.patient.id);
    await ctrl.patientRepo.addPhysioEpisode(PhysioEpisode(
      id: '',
      patientId: widget.patient.id,
      primaryNeed: stumps.isNotEmpty
          ? PhysioPrimaryNeed.amputation
          : PhysioPrimaryNeed.other,
      stumpPathwayId: stumps.length == 1 ? stumps.single.id : null,
      openedEncounterId: widget.encounter.id,
      createdAt: now,
    ));
    if (!mounted) return;
    AppToast.snackbar(
      'Physiotherapy episode started',
      stumps.length == 1
          ? 'Linked to the ${stumps.single.label}. Set goals and record an assessment.'
          : 'Set the primary need and a baseline, then record an assessment.',
    );
  }

  Future<void> _advance(
      PatientController ctrl, PhysioEpisode episode, PhysioStatus to) async {
    await ctrl.patientRepo.updatePhysioEpisode(
      episode.copyWith(status: to),
    );
  }

  @override
  Widget build(BuildContext context) {
    final def = ClinicalModule.physiotherapy.definition;

    return Obx(() {
      final ctrl = Get.find<PatientController>();
      final open = ctrl.openPhysioEpisodesFor(widget.patient.id);

      if (open.isEmpty) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1400),
              child: PathwayEmptyState(
                module: ClinicalModule.physiotherapy,
                explanation:
                    'This patient has no course of physiotherapy on record. '
                    'Starting one here follows them through the ward, into '
                    'clinic, and between visits when there is no encounter '
                    'open at all.',
                actionLabel: 'Start a physiotherapy episode',
                onStart: _canRecord ? () => _startEpisode(ctrl) : null,
              ),
            ),
          ),
        );
      }

      final episode = _current(ctrl)!;
      final stump = _linkedStump(ctrl, episode);
      final latest = _latestSeen;

      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (open.length > 1)
                  PathwaySelector<PhysioEpisode>(
                    pathways: open,
                    selected: episode,
                    accent: def.accent,
                    label: (e) => e.primaryNeed.displayName,
                    onSelected: (e) {
                      setState(() => _selectedEpisodeId = e.id);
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
                        title: episode.primaryNeed.displayName,
                        subtitle: 'Opened ${_date.format(episode.createdAt)}',
                        trailing: [
                          PathwayChip(episode.status.displayName,
                              color: def.accent),
                          if (episode.isOverdue(DateTime.now()))
                            const PathwayChip('Review overdue',
                                color: Color(0xFFF59E0B),
                                icon: LucideIcons.triangleAlert),
                        ],
                      ),
                      // Precautions come before anything else on the screen.
                      // A physiotherapist who reads the goals first and the
                      // weight-bearing status second has already stood the
                      // patient up.
                      if (episode.precautions.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        _PrecautionBanner(codes: episode.precautions),
                      ],
                      if (stump != null) ...[
                        const SizedBox(height: 12),
                        _StumpContextBanner(stump: stump, accent: def.accent),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        children: [
                          if (episode.baselineFunction != null)
                            PathwayFact('Before injury',
                                episode.baselineFunction!.displayName),
                          if (latest?.mobilityLevel != null)
                            PathwayFact('Now',
                                latest!.mobilityLevel!.displayName),
                          if (latest?.gaitAid != null)
                            PathwayFact(
                                'Aid',
                                PhysioCatalog.labelFor(
                                    PhysioCatalog.gaitAids, latest!.gaitAid!)),
                          if (latest?.painOnMovement != null)
                            PathwayFact('Pain on movement',
                                '${latest!.painOnMovement}/10'),
                          PathwayFact('Sessions',
                              '${_sessions.where((s) => s.attendance.wasSeen).length}'),
                          if (episode.nextContactDue != null)
                            PathwayFact('Next review',
                                _date.format(episode.nextContactDue!)),
                        ],
                      ),
                      if (_canRecord) ...[
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final to in episode.status.next)
                              OutlinedButton(
                                onPressed: () => _advance(ctrl, episode, to),
                                child: Text(to.displayName),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                _GoalsPanel(goals: _goals, accent: def.accent, date: _date),
                _ProgressCharts(sessions: _sessions, accent: def.accent),
                _SessionLog(sessions: _sessions, format: _dateTime),
              ],
            ),
          ),
        ),
      );
    });
  }
}

/// What must not be done to this patient.
class _PrecautionBanner extends StatelessWidget {
  final List<String> codes;
  const _PrecautionBanner({required this.codes});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(LucideIcons.triangleAlert,
                  size: 16, color: Color(0xFFB45309)),
              SizedBox(width: 6),
              Text('Precautions',
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: Color(0xFFB45309))),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in codes)
                PathwayChip(
                  PhysioCatalog.labelFor(PhysioCatalog.precautions, c),
                  color: const Color(0xFFB45309),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The residual limb this course is for — the surgeon's record, shown so the
/// physiotherapist does not retype it and does not miss a bone prominence.
class _StumpContextBanner extends StatelessWidget {
  final StumpPathway stump;
  final Color accent;

  const _StumpContextBanner({required this.stump, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.link, size: 15, color: accent),
              const SizedBox(width: 6),
              Text(stump.label,
                  style: TextStyle(
                      fontWeight: FontWeight.w600, fontSize: 13, color: accent)),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            children: [
              PathwayFact('Limb status', stump.status.displayName),
              if (stump.phantomPainSeverity != null)
                PathwayFact('Phantom pain', '${stump.phantomPainSeverity}/10'),
              if (stump.boneProminencePresent)
                const PathwayFact('Bone prominence', 'Present'),
            ],
          ),
        ],
      ),
    );
  }
}

class _GoalsPanel extends StatelessWidget {
  final List<PhysioGoal> goals;
  final Color accent;
  final DateFormat date;

  const _GoalsPanel(
      {required this.goals, required this.accent, required this.date});

  @override
  Widget build(BuildContext context) {
    return PathwayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathwayHeading(
            icon: LucideIcons.target,
            accent: accent,
            title: 'Goals',
            subtitle: goals.isEmpty
                ? 'None set'
                : '${goals.where((g) => g.status.isLive).length} live of ${goals.length}',
          ),
          const SizedBox(height: 12),
          if (goals.isEmpty)
            const PathwayChartEmpty(
                'No goals set yet. A course without one cannot be shown to '
                'have got anywhere.')
          else
            for (final g in goals)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(g.goal,
                              style: const TextStyle(
                                  fontSize: 13, fontWeight: FontWeight.w500)),
                          const SizedBox(height: 2),
                          Text(
                            [
                              g.category.displayName,
                              if (g.baseline != null) 'from ${g.baseline}',
                              if (g.target != null) 'to ${g.target}',
                              if (g.targetDate != null)
                                'by ${date.format(g.targetDate!)}',
                            ].join(' · '),
                            style: const TextStyle(
                                fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PathwayChip(
                      g.status.displayName,
                      color: g.isOverdue(DateTime.now())
                          ? const Color(0xFFF59E0B)
                          : accent,
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// Two questions, two plots: is the pain coming down, and is the patient
/// moving up the ladder.
class _ProgressCharts extends StatelessWidget {
  final List<PhysioSession> sessions;
  final Color accent;

  const _ProgressCharts({required this.sessions, required this.accent});

  @override
  Widget build(BuildContext context) {
    final seen = sessions.where((s) => s.attendance.wasSeen).toList();

    final pain = [
      for (final s in seen)
        if (s.painOnMovement != null)
          PathwayPoint(s.sessionAt, s.painOnMovement!.toDouble(),
              s.painOnMovement! >= 7 ? const Color(0xFFEF4444) : accent),
    ];
    final mobility = [
      for (final s in seen)
        if (s.mobilityLevel != null)
          PathwayPoint(
              s.sessionAt, s.mobilityLevel!.ordinal.toDouble(), accent),
    ];

    return Column(
      children: [
        PathwayChartFrame(
          title: 'Pain on movement',
          subtitle: '0–10, at each session',
          child: pain.length < 2
              ? const PathwayChartEmpty(
                  'Two sessions with a pain score are needed before a trend '
                  'means anything.')
              : PathwaySeriesChart(
                  points: pain, minY: 0, maxY: 10, yLabel: 'Pain'),
        ),
        PathwayChartFrame(
          title: 'Mobility',
          subtitle: 'Bed-bound through to walking on uneven ground',
          child: mobility.length < 2
              ? const PathwayChartEmpty(
                  'Two sessions with a mobility level are needed before a '
                  'trend means anything.')
              : PathwaySeriesChart(
                  points: mobility,
                  minY: 0,
                  maxY: (MobilityLevel.values.length - 1).toDouble(),
                  yLabel: 'Level'),
        ),
      ],
    );
  }
}

class _SessionLog extends StatelessWidget {
  final List<PhysioSession> sessions;
  final DateFormat format;

  const _SessionLog({required this.sessions, required this.format});

  @override
  Widget build(BuildContext context) {
    return PathwayPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PathwayHeading(
            icon: LucideIcons.listChecks,
            accent: const Color(0xFF64748B),
            title: 'Sessions',
            subtitle: '${sessions.length} recorded',
          ),
          const SizedBox(height: 12),
          if (sessions.isEmpty)
            const PathwayChartEmpty('No sessions recorded on this course yet.')
          else
            for (final s in sessions.reversed)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${format.format(s.sessionAt)} · ${s.sessionType.displayName}',
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w500),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              if (!s.attendance.wasSeen)
                                s.attendance.displayName,
                              // Worth distinguishing: a class and a one-to-one
                              // session are different amounts of attention.
                              if (s.isGroupContact) 'group class',
                              if (s.mobilityLevel != null)
                                s.mobilityLevel!.displayName,
                              if (s.distanceWalkedM != null)
                                '${s.distanceWalkedM} m',
                              if (s.tolerance != null)
                                'Tolerance ${s.tolerance!.displayName.toLowerCase()}',
                              // Worth saying out loud: this session happened
                              // with no visit open, which is the normal case
                              // in clinic and the reason encounterId is
                              // nullable.
                              if (s.isFreestanding) 'No encounter',
                            ].join(' · '),
                            style: const TextStyle(
                                fontSize: 12, color: Colors.grey),
                          ),
                        ],
                      ),
                    ),
                    if (s.recordedByName != null)
                      Text(s.recordedByName!,
                          style: const TextStyle(
                              fontSize: 11, color: Colors.grey)),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}
