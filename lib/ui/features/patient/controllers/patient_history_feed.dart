import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';

import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../../../../data/models/immunisation.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/patient_allergy.dart';
import '../../../../data/models/patient_history.dart';
import '../../../../data/models/transfusion.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/live_feeds.dart';

/// Everything a patient's history is drawn from, kept live (20261229100000).
///
/// One feed per source, each on the patient's shared channel; a change to
/// any of them is told to listeners once per microtask, so a save that
/// touches several does not repaint for each. Make one in initState and
/// dispose it with the widget (.agents/AGENTS.md §2).
class PatientHistoryFeed extends ChangeNotifier {
  PatientHistoryFeed(this._db, this.patientId, {bool reviewsOnly = false}) : _pending = reviewsOnly ? 1 : 9 {
    _listen('History reviews', () => _db.getPatientHistoryReviewsStream(patientId), (v) => reviews = v);
    _loadPolicy();
    if (reviewsOnly) return;
    _listen('History entries', () => _db.getPatientHistoryEntriesStream(patientId), (v) => entries = v);
    _listen('Chronic problems', () => _db.getChronicProblemsForPatientStream(patientId), (v) => problems = v);
    _listen('Immunisations', () => _db.getImmunisationsForPatientStream(patientId), (v) => immunisations = v);
    _listen('Operations', () => _db.getSurgeriesForPatientStream(patientId), (v) => surgeries = v);
    _listen('Encounters', () => _db.getEncountersStream(patientId), (v) => encounters = v);
    _listen('Medication orders', () => _db.getMedicationOrdersForPatientStream(patientId), (v) => medicines = v);
    _listen('Transfusions', () => _db.getTransfusionObservationsForPatientStream(patientId), (v) => transfusions = v);
    _listen('Patient allergies', () => _db.getPatientAllergiesStream(patientId), (v) => allergies = v);
    _loadHistoryNote();
  }

  /// What the last signed history note said, in its own words: shown beside
  /// the structured record, which it came before.
  Map<HistorySection, String> noteHistory = const {};
  DateTime? noteHistoryAt;
  String? noteHistoryBy;

  Future<void> _loadHistoryNote() async {
    try {
      final note = await _db.getLatestHistoryNote(patientId);
      if (note == null) return;
      noteHistory = PatientHistoryNoteText.fromNote(note);
      noteHistoryAt = note.createdAt;
      noteHistoryBy = note.authorName;
      _changed();
    } catch (_) {
      // Without it the structured record still stands.
    }
  }

  /// Every section's contents, read once: to write them into a note.
  static Future<Map<HistorySection, HistorySectionContent>> contentsOnce(DatabaseService db, String patientId) async {
    final r = await Future.wait<Object>([
      db.getPatientHistoryEntriesStream(patientId).first,
      db.getChronicProblemsForPatientStream(patientId).first,
      db.getImmunisationsForPatientStream(patientId).first,
      db.getSurgeriesForPatientStream(patientId).first,
      db.getEncountersStream(patientId).first,
      db.getMedicationOrdersForPatientStream(patientId).first,
      db.getTransfusionObservationsForPatientStream(patientId).first,
      db.getPatientAllergiesStream(patientId).first,
    ]);
    return PatientHistoryContents.build(
      entries: r[0] as List<PatientHistoryEntry>,
      problems: r[1] as List<DiagnosisModel>,
      immunisations: r[2] as List<Immunisation>,
      surgeries: r[3] as List<SurgeryActionOrder>,
      encounters: r[4] as List<ClinicalService>,
      medicines: r[5] as List<MedicationOrder>,
      transfusions: r[6] as List<TransfusionObservation>,
      allergies: r[7] as List<PatientAllergy>,
    );
  }

  /// The sections due for review, read once: for a check at sign-off.
  static Future<Set<HistorySection>> dueOnce(DatabaseService db, Patient patient) async {
    final reviews = await db.getPatientHistoryReviewsStream(patient.id).first;
    HistoryReviewPolicy policy;
    try {
      policy = await db.getHistoryReviewPolicy();
    } catch (_) {
      policy = _policyCache ?? const HistoryReviewPolicy();
    }
    final all = HistorySectionReview.all(
      reviews: reviews,
      policy: policy,
      now: DateTime.now(),
      allergyReviewedAt: patient.allergyReviewedAt,
      allergyReviewedByName: patient.allergyReviewedByName,
    );
    return {for (final r in all.values) if (r.needsReview) r.section};
  }

  final DatabaseService _db;
  final String patientId;
  final List<StreamSubscription<dynamic>> _subs = [];
  bool _scheduled = false;
  bool _disposed = false;
  int _pending;

  List<PatientHistoryEntry> entries = const [];
  List<PatientHistoryReview> reviews = const [];
  List<DiagnosisModel> problems = const [];
  List<Immunisation> immunisations = const [];
  List<SurgeryActionOrder> surgeries = const [];
  List<ClinicalService> encounters = const [];
  List<MedicationOrder> medicines = const [];
  List<TransfusionObservation> transfusions = const [];
  List<PatientAllergy> allergies = const [];
  HistoryReviewPolicy policy = _policyCache ?? const HistoryReviewPolicy();

  /// Until every source has delivered once.
  bool get loading => _pending > 0;

  // The intervals change rarely; read them once in a while, not per chart.
  static HistoryReviewPolicy? _policyCache;
  static DateTime? _policyReadAt;

  /// Forget the cached intervals, after they are changed.
  static void invalidatePolicy() => _policyReadAt = null;

  Future<void> _loadPolicy() async {
    final readAt = _policyReadAt;
    if (_policyCache != null && readAt != null && DateTime.now().difference(readAt) < const Duration(minutes: 10)) {
      return;
    }
    try {
      final p = await _db.getHistoryReviewPolicy();
      _policyCache = p;
      _policyReadAt = DateTime.now();
      policy = p;
      _changed();
    } catch (_) {
      // The defaults stand.
    }
  }

  void _listen<T>(String feed, Stream<T> Function() open, void Function(T) apply) {
    var first = true;
    _subs.add(LiveFeeds.stream(feed, open).listen((v) {
      apply(v);
      if (first) {
        first = false;
        _pending--;
      }
      _changed();
    }));
  }

  void _changed() {
    if (_scheduled || _disposed) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  /// Each section's review, judged now.
  Map<HistorySection, HistorySectionReview> reviewsFor(Patient patient, {DateTime? now}) => HistorySectionReview.all(
        reviews: reviews,
        policy: policy,
        now: now ?? DateTime.now(),
        allergyReviewedAt: patient.allergyReviewedAt,
        allergyReviewedByName: patient.allergyReviewedByName,
      );

  /// What the history shows, section by section.
  Map<HistorySection, HistorySectionContent> contents() => PatientHistoryContents.build(
        entries: entries,
        problems: problems,
        immunisations: immunisations,
        surgeries: surgeries,
        encounters: encounters,
        medicines: medicines,
        transfusions: transfusions,
        allergies: allergies,
      );

  @override
  void dispose() {
    _disposed = true;
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}

/// One line of a section: what this hospital recorded, or what was reported.
class HistoryLine {
  const HistoryLine({
    required this.title,
    this.detail,
    this.when,
    this.reported = false,
    this.source,
    this.inactive = false,
    this.warning = false,
    this.encounterId,
    this.entry,
    this.problem,
  });

  final String title;
  final String? detail;
  final String? when;

  /// Reported rather than recorded here.
  final bool reported;
  final String? source;

  /// Stopped, resolved, former.
  final bool inactive;

  /// A reaction, a high-risk allergy: drawn in the danger colour.
  final bool warning;

  /// The visit it was recorded in, to open.
  final String? encounterId;

  /// The reported entry behind it, to edit or strike out.
  final PatientHistoryEntry? entry;

  /// The problem-list row behind it.
  final DiagnosisModel? problem;
}

class HistorySectionContent {
  const HistorySectionContent(this.lines);

  final List<HistoryLine> lines;

  bool get isEmpty => lines.isEmpty;
}

/// Assembles the sections from their sources. Pure, so it is tested alone.
class PatientHistoryContents {
  PatientHistoryContents._();

  static final _date = DateFormat('d MMM yyyy');

  static Map<HistorySection, HistorySectionContent> build({
    required List<PatientHistoryEntry> entries,
    required List<DiagnosisModel> problems,
    required List<Immunisation> immunisations,
    required List<SurgeryActionOrder> surgeries,
    required List<ClinicalService> encounters,
    required List<MedicationOrder> medicines,
    required List<TransfusionObservation> transfusions,
    required List<PatientAllergy> allergies,
    DateTime? now,
  }) {
    final reported = <HistorySection, List<HistoryLine>>{};
    final live = entries.where((e) => !e.isStruckOut).toList()
      ..sort((a, b) => (b.occurredOn ?? b.recordedAt ?? DateTime(0)).compareTo(a.occurredOn ?? a.recordedAt ?? DateTime(0)));
    for (final e in live) {
      (reported[e.section] ??= []).add(_entryLine(e));
    }

    return {
      HistorySection.allergies: HistorySectionContent(_allergies(allergies)),
      HistorySection.medications: HistorySectionContent(
          [..._medicines(medicines, now ?? DateTime.now()), ...?reported[HistorySection.medications]]),
      HistorySection.pastMedical: HistorySectionContent(_problems(problems)),
      HistorySection.pastSurgical:
          HistorySectionContent([..._surgeries(surgeries), ...?reported[HistorySection.pastSurgical]]),
      HistorySection.transfusions:
          HistorySectionContent([..._transfusions(transfusions, medicines), ...?reported[HistorySection.transfusions]]),
      HistorySection.hospitalisations:
          HistorySectionContent([..._admissions(encounters), ...?reported[HistorySection.hospitalisations]]),
      HistorySection.immunisations: HistorySectionContent(_immunisations(immunisations)),
      HistorySection.family: HistorySectionContent(reported[HistorySection.family] ?? const []),
      HistorySection.social: HistorySectionContent(reported[HistorySection.social] ?? const []),
    };
  }

  static HistoryLine _entryLine(PatientHistoryEntry e) {
    final spec = HistorySectionSpec.of(e.section);
    final relation = e.section == HistorySection.family ? e.detail('relation') : null;
    final parts = <String>[];
    for (final f in spec.fields) {
      if (f.key == 'relation') continue;
      if (f.isFlag) {
        if (e.flag(f.key)) parts.add(f.label);
      } else {
        final v = e.detail(f.key);
        if (v != null) parts.add(f.key == 'ageAtOnset' ? 'from age $v' : v);
      }
    }
    if (e.notes != null) parts.add(e.notes!);
    final use = e.detail('use');
    return HistoryLine(
      title: relation == null ? e.summary : '$relation: ${e.summary}',
      detail: parts.isEmpty ? null : parts.join(' · '),
      when: e.whenLabel,
      reported: true,
      source: e.source.label,
      inactive: e.status == HistoryEntryStatus.inactive || use == 'Former' || use == 'Never',
      warning: e.flag('reaction'),
      encounterId: e.encounterId,
      entry: e,
    );
  }

  static List<HistoryLine> _allergies(List<PatientAllergy> rows) => [
        for (final a in rows.where((a) => a.countsForChecking))
          HistoryLine(
            title: a.substance,
            detail: _join(a.reactions.map((r) => r.summaryLabel)),
            warning: a.isSevereHistory,
            encounterId: a.encounterId,
          ),
      ];

  static List<HistoryLine> _medicines(List<MedicationOrder> orders, DateTime now) {
    final cutoff = now.subtract(const Duration(days: 365));
    final lines = <HistoryLine>[];
    final live = orders.where((o) => o.isLive && o.therapyCategory == TherapyCategory.medication).toList()
      ..sort((a, b) => a.medicationName.toLowerCase().compareTo(b.medicationName.toLowerCase()));
    for (final o in live) {
      lines.add(HistoryLine(
        title: o.medicationName,
        detail: _orderDetail(o, o.isPrescription ? 'Prescribed here' : 'On here now'),
        when: 'since ${_date.format(o.startAt)}',
        encounterId: o.encounterId,
      ));
    }
    // A prescription taken home in the last year, finished or not.
    final taken = orders
        .where((o) =>
            o.isPrescription && !o.isLive && o.startAt.isAfter(cutoff) && o.status != MedicationOrderStatus.cancelled)
        .toList()
      ..sort((a, b) => b.startAt.compareTo(a.startAt));
    for (final o in taken) {
      lines.add(HistoryLine(
        title: o.medicationName,
        detail: _orderDetail(o, 'Prescribed here'),
        when: _date.format(o.startAt),
        inactive: true,
        encounterId: o.encounterId,
      ));
    }
    return lines;
  }

  static String _orderDetail(MedicationOrder o, String lead) =>
      _join([lead, '${o.dose} ${o.unit}', o.route, o.frequency])!;

  static List<HistoryLine> _problems(List<DiagnosisModel> problems) {
    final rows = problems
        .where((d) => d.status != DiagnosisClinicalStatus.cancelled && d.status != DiagnosisClinicalStatus.ruledOut)
        .toList()
      ..sort((a, b) {
        final ar = a.status == DiagnosisClinicalStatus.resolved ? 1 : 0;
        final br = b.status == DiagnosisClinicalStatus.resolved ? 1 : 0;
        return ar != br ? ar - br : a.diagnosisName.toLowerCase().compareTo(b.diagnosisName.toLowerCase());
      });
    return [
      for (final d in rows)
        HistoryLine(
          title: d.diagnosisName,
          detail: _join([
            d.icd10Code ?? '',
            if (d.status == DiagnosisClinicalStatus.resolved) 'Resolved',
            if (d.status == DiagnosisClinicalStatus.improving) 'Improving',
            d.notes ?? '',
          ]),
          when: d.onsetDate == null ? null : 'since ${_date.format(d.onsetDate!)}',
          reported: d.isReported,
          source: d.isReported ? HistorySource.fromWire(d.reportedSource).label : null,
          inactive: d.status == DiagnosisClinicalStatus.resolved,
          encounterId: d.encounterId,
          problem: d,
        ),
    ];
  }

  static List<HistoryLine> _surgeries(List<SurgeryActionOrder> surgeries) {
    final done = surgeries
        .where((s) => s.status == 'completed' || (s.wheelsInAt != null && s.status != 'cancelled'))
        .toList()
      ..sort((a, b) => (b.wheelsInAt ?? b.createdAt).compareTo(a.wheelsInAt ?? a.createdAt));
    return [
      for (final s in done)
        HistoryLine(
          title: s.displayProcedureNames.trim().isEmpty ? s.procedureName : s.displayProcedureNames,
          detail: s.operatingSurgeon == null ? null : 'Surgeon ${s.operatingSurgeon}',
          when: _date.format(s.wheelsInAt ?? s.createdAt),
          encounterId: s.encounterId,
        ),
    ];
  }

  /// One line per unit given here, with a reaction if one was charted.
  static List<HistoryLine> _transfusions(List<TransfusionObservation> obs, List<MedicationOrder> orders) {
    final byOrder = {for (final o in orders) o.id: o};
    final units = <String, List<TransfusionObservation>>{};
    for (final o in obs) {
      units.putIfAbsent('${o.medicationOrderId}/${o.unitNumber ?? o.administrationId ?? o.id}', () => []).add(o);
    }
    final lines = <(DateTime, HistoryLine)>[];
    for (final group in units.values) {
      group.sort((a, b) => a.observedAt.compareTo(b.observedAt));
      final first = group.first;
      final reaction = group.map((o) => o.reaction).nonNulls.firstOrNull;
      lines.add((
        first.observedAt,
        HistoryLine(
          title: byOrder[first.medicationOrderId]?.medicationName ?? 'Blood product',
          detail: _join([
            if (first.unitNumber != null) 'Unit ${first.unitNumber}',
            if (reaction != null) 'Reaction: ${reaction.type.displayName}',
          ]),
          when: _date.format(first.observedAt),
          warning: reaction != null,
          encounterId: first.encounterId,
        ),
      ));
    }
    lines.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final l in lines) l.$2];
  }

  static List<HistoryLine> _admissions(List<ClinicalService> encounters) {
    final stays = encounters
        .where((e) => e.type == ServiceType.admission && e.isAdmissionScheduled != true && e.cancelledAt == null)
        .toList()
      ..sort((a, b) => (b.admissionDateTime ?? b.timestamp).compareTo(a.admissionDateTime ?? a.timestamp));
    return [
      for (final e in stays)
        HistoryLine(
          title: (e.chiefComplaint ?? '').trim().isEmpty
              ? (e.isDaycare == true ? 'Daycare admission' : 'Admission')
              : e.chiefComplaint!.trim(),
          detail: _join([
            if (e.wardNumber != null) 'Ward ${e.wardNumber}',
            e.dischargeDateTime == null ? 'In hospital now' : 'Discharged ${_date.format(e.dischargeDateTime!)}',
          ]),
          when: _date.format(e.admissionDateTime ?? e.timestamp),
          encounterId: e.id,
        ),
    ];
  }

  static List<HistoryLine> _immunisations(List<Immunisation> doses) {
    final rows = doses.toList()..sort((a, b) => b.givenOn.compareTo(a.givenOn));
    return [
      for (final i in rows)
        HistoryLine(
          title: '${i.vaccine} ${i.dose == 0 ? '(birth)' : i.dose}',
          detail: i.batch == null ? null : 'Batch ${i.batch}',
          when: _date.format(i.givenOn),
          reported: i.source == ImmunisationSource.reported,
          source: i.source == ImmunisationSource.reported ? i.source.label : null,
          encounterId: i.encounterId,
        ),
    ];
  }

  /// The non-blank parts joined with dots; null when there are none.
  static String? _join(Iterable<String> parts) {
    final kept = parts.map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    return kept.isEmpty ? null : kept.join(' · ');
  }
}

/// The structured history as a note's text, and a note's free-text history
/// back as sections.
class PatientHistoryNoteText {
  PatientHistoryNoteText._();

  /// The note sections the history can fill, by their payload key.
  static const noteKeys = ['pastMedicalHistory', 'currentMedications', 'familySocialHistory'];

  /// Markdown for each of [noteKeys], from [contents]. A section with nothing
  /// recorded says so rather than staying blank.
  static Map<String, String> build(Map<HistorySection, HistorySectionContent> contents) {
    String part(String? title, HistorySection s, {bool currentOnly = false}) {
      final lines = contents[s]?.lines.where((l) => !currentOnly || !l.inactive).toList() ?? const <HistoryLine>[];
      if (lines.isEmpty) return '';
      final body = [for (final l in lines) '- ${_line(l)}'].join('\n');
      return title == null ? body : '**$title**\n$body';
    }

    String join(List<String> parts, String none) {
      final kept = parts.where((p) => p.isNotEmpty).toList();
      return kept.isEmpty ? none : kept.join('\n\n');
    }

    return {
      'pastMedicalHistory': join([
        part(null, HistorySection.pastMedical),
        part('Operations', HistorySection.pastSurgical),
        part('Transfusions', HistorySection.transfusions),
        part('Hospitalisations', HistorySection.hospitalisations),
      ], 'None recorded.'),
      'currentMedications': join([
        part(null, HistorySection.medications, currentOnly: true),
      ], 'None recorded.'),
      'familySocialHistory': join([
        part('Family', HistorySection.family),
        part('Social', HistorySection.social),
      ], 'None recorded.'),
    };
  }

  static String _line(HistoryLine l) {
    final extra = [
      if (l.detail != null) l.detail!,
      if (l.when != null) l.when!,
      if (l.reported) 'reported${l.source == null ? '' : ' by ${l.source!.toLowerCase()}'}',
    ];
    return extra.isEmpty ? l.title : '${l.title} (${extra.join('; ')})';
  }

  /// The free-text history a signed note holds, by section; blank parts left out.
  static Map<HistorySection, String> fromNote(ClinicalEntry note) {
    final ia = note.initialAssessment;
    final fx = note.fullHxEx;
    final pmh = (fx?.pastMedicalHistory ?? ia?.pastMedicalHistory ?? '').trim();
    final meds = (fx?.currentMedications ?? ia?.currentMedications ?? '').trim();
    final famSoc = (fx?.familySocialHistory ?? '').trim();
    return {
      if (pmh.isNotEmpty) HistorySection.pastMedical: pmh,
      if (meds.isNotEmpty) HistorySection.medications: meds,
      if (famSoc.isNotEmpty) HistorySection.social: famSoc,
    };
  }
}
