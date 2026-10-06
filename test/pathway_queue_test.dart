// The Pathways portal opens on one queue across every register: what wants
// doing first, whichever pathway it is on. The six registers each rank
// their own list; none of them can say whether a pin site gone unattended
// comes before a takedown that could be booked. These tests defend that
// order, that a record with nothing to do stays off the queue, and that an
// MHPSS episode shows no more here than on its own register.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/fracture.dart';
import 'package:icrc_fieldhospital/data/models/labour_record.dart';
import 'package:icrc_fieldhospital/data/models/mhpss_episode.dart';
import 'package:icrc_fieldhospital/data/models/pathway_queue.dart';
import 'package:icrc_fieldhospital/data/models/physio_episode.dart';
import 'package:icrc_fieldhospital/data/models/pregnancy.dart';
import 'package:icrc_fieldhospital/data/models/stoma_pathway.dart';
import 'package:icrc_fieldhospital/data/models/stump_pathway.dart';
import 'package:icrc_fieldhospital/data/models/surgical_procedure.dart'
    show Laterality;

final _now = DateTime(2026, 10, 7, 9);
DateTime _ago(int days) => _now.subtract(Duration(days: days));

StomaPathway _stoma(String id,
        {required int daysAgo,
        StomaStatus status = StomaStatus.diverted,
        DistalClearance clearance = DistalClearance.notDone}) =>
    StomaPathway(
      id: id,
      patientId: 'p-$id',
      status: status,
      clearanceStatus: clearance,
      creationDate: _ago(daysAgo),
      createdAt: _ago(daysAgo),
    );

void main() {
  test('a record with nothing to do is not on the queue', () {
    final queue = pathwayQueue(
      now: _now,
      stomas: [_stoma('s1', daysAgo: 30)],
      pregnancies: [
        Pregnancy(
          id: 'pg1',
          patientId: 'p-pg1',
          status: PregnancyStatus.active,
          edd: _now.add(const Duration(days: 120)),
          createdAt: _ago(60),
        ),
      ],
    );
    expect(queue, isEmpty,
        reason: 'a stoma diverting as planned and a routine pregnancy are on '
            'their registers, not on a list of things to do');
  });

  test('acting now outranks overdue, which outranks ready and waiting', () {
    final queue = pathwayQueue(
      now: _now,
      stomas: [
        _stoma('waiting',
            daysAgo: 400, status: StomaStatus.awaitingContrastStudy),
        _stoma('ready',
            daysAgo: 300,
            status: StomaStatus.readyForTakedown,
            clearance: DistalClearance.clear),
      ],
      stumps: [
        StumpPathway(
          id: 'revision',
          patientId: 'p-revision',
          status: StumpStatus.revisionRequired,
          laterality: Laterality.left,
          amputationDate: _ago(200),
          createdAt: _ago(200),
        ),
      ],
      fractures: [
        Fracture(
          id: 'pins',
          patientId: 'p-pins',
          bone: FractureBone.tibia,
          side: FractureSide.left,
          status: FractureStatus.healing,
          injuredOn: _ago(10),
          createdAt: _ago(10),
        ),
      ],
      fixations: [
        FractureFixation(
          id: 'x1',
          fractureId: 'pins',
          patientId: 'p-pins',
          method: FixationMethod.externalFixator,
          appliedAt: _ago(5),
          pinCount: 6,
          pinCareEveryHours: 24,
        ),
      ],
    );

    expect(queue.map((i) => i.recordId),
        ['pins', 'revision', 'ready', 'waiting'],
        reason: 'the pin site is the one thing a nurse can fix today, though '
            'it has been carried the shortest');
    expect(queue.first.urgency, PathwayUrgency.actNow);
    expect(queue.first.module, ClinicalModule.orthopaedics);
  });

  test('within one band, whoever has been carried longest comes first', () {
    final queue = pathwayQueue(
      now: _now,
      stomas: [
        _stoma('newer',
            daysAgo: 90,
            status: StomaStatus.readyForTakedown,
            clearance: DistalClearance.clear),
        _stoma('older',
            daysAgo: 400,
            status: StomaStatus.readyForTakedown,
            clearance: DistalClearance.clear),
      ],
    );
    expect(queue.map((i) => i.recordId), ['older', 'newer']);
  });

  test('a labour comes before an overdue review', () {
    final queue = pathwayQueue(
      now: _now,
      physio: [
        PhysioEpisode(
          id: 'review',
          patientId: 'p-review',
          status: PhysioStatus.active,
          nextContactDue: _ago(5),
          createdAt: _ago(100),
        ),
      ],
      pregnancies: [
        Pregnancy(
          id: 'labour',
          patientId: 'p-labour',
          status: PregnancyStatus.active,
          createdAt: _ago(200),
        ),
      ],
      labours: [
        LabourRecord(
          id: 'l1',
          pregnancyId: 'labour',
          encounterId: 'e1',
          patientId: 'p-labour',
          createdAt: _now,
        ),
      ],
    );
    expect(queue.map((i) => i.recordId), ['labour', 'review']);
    expect(queue.first.reasons.first.label, 'In active labour');
  });

  test('an MHPSS episode shows its risk, never its concern', () {
    final queue = pathwayQueue(
      now: _now,
      mhpss: [
        MhpssEpisode(
          id: 'm1',
          patientId: 'p-m1',
          status: MhpssStatus.active,
          riskLevel: MhpssRiskLevel.imminent,
          createdAt: _ago(3),
        ),
      ],
    );
    expect(queue.single.urgency, PathwayUrgency.actNow);
    expect(queue.single.summary, isEmpty);
    expect(queue.single.reasons.map((r) => r.label), ['Risk: imminent']);
  });

  test('every reason a record has is kept, the most urgent first', () {
    final queue = pathwayQueue(
      now: _now,
      pregnancies: [
        Pregnancy(
          id: 'pg',
          patientId: 'p-pg',
          status: PregnancyStatus.active,
          edd: _now.add(const Duration(days: 5)),
          riskFactors: const ['Previous caesarean'],
          createdAt: _ago(200),
        ),
      ],
    );
    expect(queue.single.reasons.map((r) => r.label),
        ['High risk', 'Due in 5d']);
  });
}
