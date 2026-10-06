import 'clinical_module.dart';
import 'fracture.dart';
import 'labour_record.dart';
import 'mhpss_episode.dart';
import 'module_episode.dart';
import 'physio_episode.dart';
import 'pregnancy.dart';
import 'stoma_pathway.dart';
import 'stump_pathway.dart';

/// How soon something on the queue wants doing. The order is the queue's.
enum PathwayUrgency {
  /// Today, before anything else: a risk to life, a labour, a pin site gone
  /// unattended.
  actNow('Act now'),

  /// Past its date, or not going the way it should.
  overdue('Overdue or not progressing'),

  /// The next step can be taken: a takedown to book, a baby due.
  ready('Ready for the next step'),

  /// Waiting on something the hospital owes: a study, a first assessment.
  waiting('Waiting');

  const PathwayUrgency(this.label);
  final String label;
}

/// How a reason is shown: the colour family, not a colour.
enum PathwayTone { danger, warning, success, neutral }

/// One reason a record is on the queue.
class PathwayReason {
  final String label;
  final PathwayUrgency urgency;
  final PathwayTone tone;

  const PathwayReason(this.label, this.urgency, this.tone);
}

/// A record on the queue: which pathway, whose, and why it is here - most
/// urgent reason first.
class PathwayQueueItem {
  final ClinicalModule module;
  final String patientId;
  final String recordId;

  /// What it is, without the patient: "Left tibia", "Loop ileostomy". Empty
  /// for MHPSS, whose concern is not this list's to show.
  final String summary;

  /// Since when the hospital has carried it.
  final DateTime since;

  final List<PathwayReason> reasons;

  const PathwayQueueItem({
    required this.module,
    required this.patientId,
    required this.recordId,
    required this.summary,
    required this.since,
    required this.reasons,
  });

  PathwayUrgency get urgency => reasons.first.urgency;
}

/// Every open record across the pathways that has a reason to be acted on,
/// most urgent first, then whoever has been carried longest.
///
/// The six registers each rank their own list; this answers the question
/// none of them can: across all of them, what wants doing first. A record
/// with no reason - a stoma diverting as planned, a pregnancy at 20 weeks
/// with nothing of note - is not on it; it is on its register.
///
/// An MHPSS episode shows only its risk band and whether contact is overdue,
/// as on its register: the concern belongs on the chart of whoever may see it.
List<PathwayQueueItem> pathwayQueue({
  required DateTime now,
  Iterable<StomaPathway> stomas = const [],
  Iterable<StumpPathway> stumps = const [],
  Iterable<Pregnancy> pregnancies = const [],
  Iterable<LabourRecord> labours = const [],
  Iterable<PhysioEpisode> physio = const [],
  Iterable<MhpssEpisode> mhpss = const [],
  Iterable<Fracture> fractures = const [],
  Iterable<FractureFixation> fixations = const [],
  Iterable<ModuleEpisode> moduleEpisodes = const [],
}) {
  final today = DateTime(now.year, now.month, now.day);
  final items = <PathwayQueueItem>[];

  void add(ClinicalModule module, String patientId, String recordId,
      String summary, DateTime since, List<PathwayReason> reasons) {
    if (reasons.isEmpty) return;
    reasons.sort((a, b) => a.urgency.index.compareTo(b.urgency.index));
    items.add(PathwayQueueItem(
      module: module,
      patientId: patientId,
      recordId: recordId,
      summary: summary,
      since: since,
      reasons: reasons,
    ));
  }

  for (final e in mhpss) {
    add(ClinicalModule.mhpss, e.patientId, e.id, '', e.createdAt, [
      if (e.riskLevel == MhpssRiskLevel.imminent)
        const PathwayReason(
            'Risk: imminent', PathwayUrgency.actNow, PathwayTone.danger),
      if (e.riskLevel == MhpssRiskLevel.concern)
        const PathwayReason(
            'Risk: concern', PathwayUrgency.overdue, PathwayTone.warning),
      if (e.isOverdue(now))
        const PathwayReason(
            'Contact overdue', PathwayUrgency.overdue, PathwayTone.warning),
    ]);
  }

  for (final p in pregnancies.where((p) => p.isActive)) {
    final inLabour = labours
        .any((l) => l.pregnancyId == p.id || l.patientId == p.patientId);
    final daysToEdd = p.effectiveEdd?.difference(today).inDays;
    add(ClinicalModule.maternity, p.patientId, p.id,
        p.gestationLabelOn(now) ?? 'Gestation unknown', p.createdAt, [
      if (inLabour)
        const PathwayReason(
            'In active labour', PathwayUrgency.actNow, PathwayTone.success),
      if (!inLabour && daysToEdd != null && daysToEdd < 0)
        PathwayReason('${-daysToEdd}d past EDD', PathwayUrgency.overdue,
            PathwayTone.danger),
      if (p.riskFactors.isNotEmpty)
        const PathwayReason(
            'High risk', PathwayUrgency.overdue, PathwayTone.danger),
      if (!inLabour && daysToEdd != null && daysToEdd >= 0 && daysToEdd <= 14)
        PathwayReason(daysToEdd == 0 ? 'Due today' : 'Due in ${daysToEdd}d',
            PathwayUrgency.ready, PathwayTone.warning),
    ]);
  }

  for (final f in fractures) {
    final pinsOverdue = fixations.any((x) =>
        x.fractureId == f.id && (x.pinCareDueAt?.isBefore(now) ?? false));
    add(ClinicalModule.orthopaedics, f.patientId, f.id, f.label,
        f.injuredOn ?? f.createdAt, [
      if (pinsOverdue)
        const PathwayReason(
            'Pin care overdue', PathwayUrgency.actNow, PathwayTone.danger),
      if (const {
        FractureStatus.delayedUnion,
        FractureStatus.nonUnion,
        FractureStatus.malunion,
      }.contains(f.status))
        PathwayReason(
            f.status.label, PathwayUrgency.overdue, PathwayTone.warning),
    ]);
  }

  for (final s in stumps) {
    add(ClinicalModule.stumpRevision, s.patientId, s.id, s.label,
        s.amputationDate, [
      if (s.status == StumpStatus.revisionRequired)
        const PathwayReason(
            'Revision required', PathwayUrgency.overdue, PathwayTone.danger),
      if ((s.phantomPainSeverity ?? 0) >= 7)
        PathwayReason('Phantom pain ${s.phantomPainSeverity}/10',
            PathwayUrgency.overdue, PathwayTone.warning),
    ]);
  }

  for (final s in stomas) {
    final failed = s.clearanceStatus == DistalClearance.strictured ||
        s.clearanceStatus == DistalClearance.leaking;
    add(ClinicalModule.stomaClosure, s.patientId, s.id, s.label,
        s.creationDate, [
      if (failed)
        PathwayReason('Study: ${s.clearanceStatus.displayName.toLowerCase()}',
            PathwayUrgency.overdue, PathwayTone.danger),
      if (s.isTakedownReady && s.status == StomaStatus.readyForTakedown)
        const PathwayReason(
            'Ready to book', PathwayUrgency.ready, PathwayTone.success),
      if (!failed && s.status == StomaStatus.awaitingContrastStudy)
        const PathwayReason('Awaiting contrast study', PathwayUrgency.waiting,
            PathwayTone.neutral),
    ]);
  }

  for (final e in physio) {
    add(ClinicalModule.physiotherapy, e.patientId, e.id,
        e.primaryNeed.displayName, e.createdAt, [
      if (e.isOverdue(now))
        const PathwayReason(
            'Review overdue', PathwayUrgency.overdue, PathwayTone.danger),
      if (e.status == PhysioStatus.referred)
        const PathwayReason('Not yet assessed', PathwayUrgency.waiting,
            PathwayTone.neutral),
    ]);
  }

  // A composed module's register (20261208200000): the date it set.
  for (final e in moduleEpisodes) {
    final due = e.nextDue;
    final daysOver = due == null
        ? 0
        : today.difference(DateTime(due.year, due.month, due.day)).inDays;
    add(e.module, e.patientId, e.id, e.phase ?? '', e.createdAt, [
      if (e.isOverdue(now))
        PathwayReason('Review ${daysOver}d overdue', PathwayUrgency.overdue,
            PathwayTone.danger),
      if (e.status == ModuleEpisodeStatus.active && due != null && daysOver == 0)
        const PathwayReason(
            'Review due today', PathwayUrgency.ready, PathwayTone.warning),
    ]);
  }

  items.sort((a, b) {
    final byUrgency = a.urgency.index.compareTo(b.urgency.index);
    return byUrgency != 0 ? byUrgency : a.since.compareTo(b.since);
  });
  return items;
}
