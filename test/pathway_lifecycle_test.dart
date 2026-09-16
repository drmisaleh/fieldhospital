// Stoma closure and stump revision are longitudinal pathways
// (20260916300000): patient-scoped records that outlive every encounter they
// are seen at, the way a pregnancy already does.
//
// The lifecycles are the part worth defending. Neither is a one-way ladder -
// a contrast study that finds a stricture sends a stoma back to be restudied,
// and a prosthetic socket is where a bone spur finally declares itself, so
// fitting must be able to send a limb back to revision. The same tables are
// enforced in Postgres; these tests pin the Dart half that greys the button
// out before anyone presses it.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/stoma_observation.dart';
import 'package:icrc_fieldhospital/data/models/stoma_pathway.dart';
import 'package:icrc_fieldhospital/data/models/stump_observation.dart';
import 'package:icrc_fieldhospital/data/models/stump_pathway.dart';
import 'package:icrc_fieldhospital/data/models/surgical_procedure.dart'
    show Laterality;

final _created = DateTime(2026, 9, 16);

StomaPathway _stoma({
  String id = 'st1',
  StomaStatus status = StomaStatus.diverted,
  DistalClearance clearance = DistalClearance.notDone,
}) =>
    StomaPathway(
      id: id,
      patientId: 'p1',
      status: status,
      clearanceStatus: clearance,
      creationDate: DateTime(2026, 1, 10),
      createdAt: _created,
    );

StumpPathway _stump({
  String id = 'sp1',
  StumpStatus status = StumpStatus.acuteHealing,
  Laterality laterality = Laterality.left,
  AmputationLevel level = AmputationLevel.transtibial,
}) =>
    StumpPathway(
      id: id,
      patientId: 'p1',
      status: status,
      laterality: laterality,
      amputationLevel: level,
      amputationDate: DateTime(2026, 1, 5),
      createdAt: _created,
    );

void main() {
  group('A stoma on its way to being closed', () {
    test('a fresh stoma goes to the contrast study, not straight to takedown',
        () {
      expect(StomaStatus.diverted.canMoveTo(StomaStatus.awaitingContrastStudy),
          isTrue);
      expect(StomaStatus.diverted.canMoveTo(StomaStatus.reversed), isFalse,
          reason: 'nobody takes down a stoma without studying the distal loop');
      expect(StomaStatus.diverted.canMoveTo(StomaStatus.readyForTakedown),
          isFalse);
    });

    test('a study that finds a stricture sends it back to be studied again',
        () {
      expect(
        StomaStatus.readyForTakedown
            .canMoveTo(StomaStatus.awaitingContrastStudy),
        isTrue,
        reason: 'the honest path has to be recordable',
      );
    });

    test('a stoma may be closed from any phase', () {
      for (final from in StomaStatus.values.where((s) => !s.isTerminal)) {
        expect(from.canMoveTo(StomaStatus.closed), isTrue,
            reason: 'a permanent stoma, a transfer out or a death can happen '
                'at $from');
      }
    });

    test('a closed pathway accepts nothing further', () {
      expect(StomaStatus.closed.next, isEmpty);
      expect(StomaStatus.closed.isTerminal, isTrue);
      expect(_stoma(status: StomaStatus.closed).isOpen, isFalse);
    });

    test('takedown waits on a study that came back clear', () {
      expect(_stoma(clearance: DistalClearance.pending).isTakedownReady,
          isFalse);
      expect(_stoma(clearance: DistalClearance.strictured).isTakedownReady,
          isFalse,
          reason: 'a study having been done is not the same as it being clear');
      expect(
          _stoma(clearance: DistalClearance.clear).isTakedownReady, isTrue);
    });

    test('the label names the operation, not just the tissue', () {
      final pathway = StomaPathway(
        id: 'st1',
        patientId: 'p1',
        stomaType: StomaType.ileostomy,
        configuration: StomaConfiguration.end,
        creationDate: DateTime(2026, 1, 10),
        createdAt: _created,
      );
      expect(pathway.label, 'End Ileostomy');
    });

    test('a pathway survives a round trip through the row', () {
      final pathway = _stoma(
        status: StomaStatus.readyForTakedown,
        clearance: DistalClearance.clear,
      ).copyWith(distalLoopogramDate: DateTime(2026, 3, 2));
      final restored = StomaPathway.fromMap(pathway.toMap());
      expect(restored.status, StomaStatus.readyForTakedown);
      expect(restored.clearanceStatus, DistalClearance.clear);
      expect(restored.creationDate, DateTime(2026, 1, 10));
      expect(restored.distalLoopogramDate, DateTime(2026, 3, 2));
    });

    test('reads a snake_case row', () {
      final restored = StomaPathway.fromMap({
        'id': 'st9',
        'patient_id': 'p1',
        'status': 'awaitingContrastStudy',
        'stoma_type': 'ileostomy',
        'creation_date': '2026-01-10',
        'distal_loopogram_date': '2026-03-02',
        'clearance_status': 'pending',
        'created_at': _created.toIso8601String(),
      });
      expect(restored.patientId, 'p1');
      expect(restored.stomaType, StomaType.ileostomy);
      expect(restored.clearanceStatus, DistalClearance.pending);
    });
  });

  group('A residual limb on its way to a prosthesis', () {
    test('a socket that exposes a bone spur sends the limb back to revision',
        () {
      expect(
        StumpStatus.prostheticFitting.canMoveTo(StumpStatus.revisionRequired),
        isTrue,
        reason: 'the socket is where a spur or neuroma declares itself',
      );
    });

    test('post-revision healing re-enters scar maturation', () {
      expect(
        StumpStatus.postRevisionHealing.canMoveTo(StumpStatus.scarMaturation),
        isTrue,
      );
    });

    test('a rehabilitated limb can still need revising years later', () {
      expect(
        StumpStatus.rehabilitated.canMoveTo(StumpStatus.revisionRequired),
        isTrue,
        reason: 'rehabilitated is where a patient rests, not a door that locks',
      );
    });

    test('a limb cannot skip revision and call itself rehabilitated', () {
      expect(
        StumpStatus.revisionRequired.canMoveTo(StumpStatus.rehabilitated),
        isFalse,
      );
      expect(
        StumpStatus.acuteHealing.canMoveTo(StumpStatus.prostheticFitting),
        isFalse,
        reason: 'a socket is not cast on a limb that has not matured',
      );
    });

    test('a bilateral amputee carries two open pathways at once', () {
      final left = _stump(
          id: 'sp-l',
          laterality: Laterality.left,
          level: AmputationLevel.transtibial,
          status: StumpStatus.prostheticFitting);
      final right = _stump(
          id: 'sp-r',
          laterality: Laterality.right,
          level: AmputationLevel.transfemoral,
          status: StumpStatus.acuteHealing);

      expect(left.isOpen && right.isOpen, isTrue);
      expect(left.status, isNot(right.status),
          reason: 'each limb keeps its own place in the pathway');
      expect(left.label, 'Left Transtibial (below knee)');
      expect(right.label, 'Right Transfemoral (above knee)');
      expect(left.label, isNot(right.label),
          reason: 'the tab has to be able to tell them apart');
    });

    test('a pathway is open until somebody ends it, not when it is fitted', () {
      expect(_stump(status: StumpStatus.rehabilitated).isOpen, isTrue);
      expect(
        _stump(status: StumpStatus.rehabilitated)
            .copyWith(endedAt: DateTime(2026, 9, 1))
            .isOpen,
        isFalse,
      );
    });

    test('a pathway survives a round trip through the row', () {
      final pathway = _stump(status: StumpStatus.revisionRequired).copyWith(
        boneProminencePresent: true,
        phantomPainSeverity: 7,
      );
      final restored = StumpPathway.fromMap(pathway.toMap());
      expect(restored.status, StumpStatus.revisionRequired);
      expect(restored.laterality, Laterality.left);
      expect(restored.amputationLevel, AmputationLevel.transtibial);
      expect(restored.boneProminencePresent, isTrue);
      expect(restored.phantomPainSeverity, 7);
      expect(restored.amputationDate, DateTime(2026, 1, 5));
    });

    test('reads a snake_case row', () {
      final restored = StumpPathway.fromMap({
        'id': 'sp9',
        'patient_id': 'p1',
        'status': 'prostheticFitting',
        'amputation_level': 'transfemoral',
        'laterality': 'right',
        'amputation_date': '2026-01-05',
        'bone_prominence_present': true,
        'phantom_pain_severity': 3,
        'created_at': _created.toIso8601String(),
      });
      expect(restored.amputationLevel, AmputationLevel.transfemoral);
      expect(restored.laterality, Laterality.right);
      expect(restored.boneProminencePresent, isTrue);
      expect(restored.phantomPainSeverity, 3);
    });

    test('clear flags null out the optional fields', () {
      final pathway = _stump().copyWith(phantomPainSeverity: 5);
      expect(pathway.copyWith(clearPhantomPainSeverity: true).phantomPainSeverity,
          isNull);
    });
  });

  group('What the pathway flowsheets plot', () {
    test('a stoma observation records the return of bowel function', () {
      final obs = StomaObservation(
        id: 'o1',
        pathwayId: 'st1',
        patientId: 'p1',
        encounterId: 'e1',
        observedAt: DateTime(2026, 1, 13, 8),
        flatusPassed: true,
        stoolPassed: false,
        outputMl: 250,
        effluentConsistency: EffluentConsistency.liquid,
        createdAt: _created,
      );
      final restored = StomaObservation.fromMap(obs.toMap());
      expect(restored.flatusPassed, isTrue);
      expect(restored.stoolPassed, isFalse,
          reason: 'flatus before stool is the sequence the ward watches for');
      expect(restored.outputMl, 250);
      expect(restored.effluentConsistency, EffluentConsistency.liquid);
      expect(restored.encounterId, 'e1',
          reason: 'an observation belongs to the visit it was taken on');
    });

    test('a stump measurement is useless without where the tape went', () {
      final obs = StumpObservation(
        id: 'o2',
        pathwayId: 'sp1',
        patientId: 'p1',
        observedAt: DateTime(2026, 2, 1, 10),
        circumferenceCm: 31.5,
        measuredAtCmFromScar: 10,
        phantomPainScore: 4,
        createdAt: _created,
      );
      final restored = StumpObservation.fromMap(obs.toMap());
      expect(restored.circumferenceCm, 31.5);
      expect(restored.measuredAtCmFromScar, 10,
          reason: 'a shrinkage trend only means anything at a fixed distance');
      expect(restored.phantomPainScore, 4);
    });
  });
}
