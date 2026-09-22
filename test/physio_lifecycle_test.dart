// A course of physiotherapy is the first record in this app that routinely
// happens with no encounter open. Everything else — an order, a note, a vital
// — hangs off a visit, and actions.encounter_id is `not null` to say so. A
// physiotherapist's ward round covers inpatients who have encounters and then
// camp outpatients who were told to come back Tuesday and have none.
//
// These tests defend the four things that are easy to get wrong: that the
// Dart transition table matches the one Postgres enforces, that a finished
// course can be reopened, that a session without an encounter is a normal
// session rather than a broken one, and that an unmeasured joint is not
// silently reported as a normal one.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/physio_catalog.dart';
import 'package:icrc_fieldhospital/data/models/physio_episode.dart';
import 'package:icrc_fieldhospital/data/models/physio_goal.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/physio_session.dart';

final _now = DateTime(2026, 9, 22, 10, 30);

/// The physiotherapy module's availableFor is _anyPatient, so nothing in
/// these tests depends on who the patient is.
Patient _anyPatient() => Patient(
      id: 'p1',
      name: 'Test Patient',
      dateOfBirth: DateTime(1990, 1, 1),
      nationalId: 'N-p1',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
    );

PhysioEpisode _episode({
  PhysioStatus status = PhysioStatus.active,
  DateTime? endedAt,
  DateTime? nextContactDue,
  String? stumpPathwayId,
}) =>
    PhysioEpisode(
      id: 'ep1',
      patientId: 'p1',
      status: status,
      primaryNeed: PhysioPrimaryNeed.amputation,
      stumpPathwayId: stumpPathwayId,
      endedAt: endedAt,
      nextContactDue: nextContactDue,
      createdAt: _now,
    );

void main() {
  group('the transition table matches the database guard', () {
    // physio_episodes_guard() holds the same table. If these drift, Dart greys
    // out a button the server would have allowed, or offers one it refuses.
    test('a referral cannot jump straight to goals met', () {
      expect(PhysioStatus.referred.canMoveTo(PhysioStatus.goalsMet), isFalse);
      expect(PhysioStatus.referred.canMoveTo(PhysioStatus.assessed), isTrue);
    });

    test('the ordinary path walks referred -> assessed -> active', () {
      expect(PhysioStatus.referred.canMoveTo(PhysioStatus.assessed), isTrue);
      expect(PhysioStatus.assessed.canMoveTo(PhysioStatus.active), isTrue);
      expect(PhysioStatus.active.canMoveTo(PhysioStatus.goalsMet), isTrue);
    });

    test('goals met is a resting place, not a locked door', () {
      // A new contracture, or a socket that starts rubbing, reopens a course
      // everybody thought was finished.
      expect(PhysioStatus.goalsMet.canMoveTo(PhysioStatus.active), isTrue);
    });

    test('lost to follow-up can come back', () {
      // In a displacement setting that status usually means the camp moved,
      // not that the patient is done.
      expect(
          PhysioStatus.lostToFollowUp.canMoveTo(PhysioStatus.active), isTrue);
      expect(PhysioStatus.discontinued.canMoveTo(PhysioStatus.active), isTrue);
    });

    test('every status can still be left', () {
      // A status with no exits is a patient the caseload can never release.
      for (final s in PhysioStatus.values) {
        expect(s.next, isNotEmpty, reason: '${s.name} is a dead end');
      }
    });

    test('no status lists itself as a transition', () {
      for (final s in PhysioStatus.values) {
        expect(s.next, isNot(contains(s)), reason: '${s.name} loops to itself');
      }
    });

    test('the resting states are exactly the three that close a course', () {
      expect(
        PhysioStatus.values.where((s) => s.isResting).toSet(),
        {
          PhysioStatus.goalsMet,
          PhysioStatus.discontinued,
          PhysioStatus.lostToFollowUp,
        },
      );
    });
  });

  group('an episode', () {
    test('is open until it is ended', () {
      expect(_episode().isOpen, isTrue);
      expect(_episode(endedAt: _now).isOpen, isFalse);
    });

    test('knows whether it is a limb course', () {
      expect(_episode().isLimbCourse, isFalse);
      expect(_episode(stumpPathwayId: 'stump1').isLimbCourse, isTrue);
    });

    test('is overdue only while it is open', () {
      final due = _episode(nextContactDue: DateTime(2026, 9, 1));
      expect(due.isOverdue(_now), isTrue);
      // A closed course is not overdue, it is finished. Otherwise every
      // discharged patient sits in the portal's red band forever.
      expect(due.copyWith(endedAt: _now).isOverdue(_now), isFalse);
    });

    test('is not overdue on the day the review falls due', () {
      expect(
        _episode(nextContactDue: DateTime(2026, 9, 22)).isOverdue(_now),
        isFalse,
      );
    });

    test('survives a round trip', () {
      final e = _episode(stumpPathwayId: 'stump1').copyWith(
        precautions: const ['nonWeightBearing', 'flapOrGraft'],
        baselineFunction: BaselineFunction.independent,
        accessContext: const {'steps_to_home': 4, 'shelter_type': 'tent'},
      );
      final back = PhysioEpisode.fromMap(e.toMap());
      expect(back.status, e.status);
      expect(back.primaryNeed, PhysioPrimaryNeed.amputation);
      expect(back.stumpPathwayId, 'stump1');
      expect(back.precautions, ['nonWeightBearing', 'flapOrGraft']);
      expect(back.baselineFunction, BaselineFunction.independent);
      expect(back.accessContext['steps_to_home'], 4);
    });

    test('reads a snake_case row from Postgres', () {
      final back = PhysioEpisode.fromMap({
        'id': 'ep9',
        'patient_id': 'p1',
        'status': 'active',
        'primary_need': 'burnContracture',
        'stump_pathway_id': 'stump2',
        'baseline_function': 'assistedIndoors',
        'access_context': {'carer_available': true},
        'next_contact_due': '2026-10-01',
        'created_at': '2026-09-22T10:30:00Z',
      });
      expect(back.patientId, 'p1');
      expect(back.primaryNeed, PhysioPrimaryNeed.burnContracture);
      expect(back.stumpPathwayId, 'stump2');
      expect(back.baselineFunction, BaselineFunction.assistedIndoors);
      expect(back.accessContext['carer_available'], isTrue);
      expect(back.nextContactDue, isNotNull);
    });

    test('an unknown status or need falls back rather than throwing', () {
      // A newer build in the field may write a value this one has not been
      // told about, and the older build must still open the chart.
      final back = PhysioEpisode.fromMap({
        'id': 'ep9',
        'patient_id': 'p1',
        'status': 'hydrotherapy',
        'primary_need': 'vestibular',
        'created_at': '2026-09-22T10:30:00Z',
      });
      expect(back.status, PhysioStatus.referred);
      expect(back.primaryNeed, PhysioPrimaryNeed.other);
    });

    test('clearing the stump link really clears it', () {
      final linked = _episode(stumpPathwayId: 'stump1');
      expect(linked.copyWith(clearStumpPathwayId: true).stumpPathwayId, isNull);
      // Without the flag, copyWith must not lose it.
      expect(linked.copyWith(status: PhysioStatus.onHold).stumpPathwayId,
          'stump1');
    });
  });

  group('a session', () {
    PhysioSession session({String? encounterId}) => PhysioSession(
          id: 's1',
          episodeId: 'ep1',
          patientId: 'p1',
          encounterId: encounterId,
          sessionAt: _now,
          mobilityLevel: MobilityLevel.walksOneAid,
          painOnMovement: 4,
          createdAt: _now,
        );

    test('without an encounter is a normal session, not a broken one', () {
      // The camp outpatient with no booked visit. This is why
      // physio_sessions.encounter_id is nullable while actions.encounter_id
      // is not.
      expect(session().isFreestanding, isTrue);
      expect(session(encounterId: 'e1').isFreestanding, isFalse);
      expect(session(encounterId: '').isFreestanding, isTrue);
    });

    test('survives a round trip with its measurements', () {
      final s = session(encounterId: 'e1').copyWith(
        rangeOfMotion: const {
          'knee': JointRange(side: BodySide.left, active: 85, passive: 95),
        },
        musclePower: const {
          'quadriceps': MusclePower(side: BodySide.left, mrc: 3),
        },
        exercisesGiven: const ['quads over roll'],
        tolerance: PhysioTolerance.fair,
      );
      final back = PhysioSession.fromMap(s.toMap());
      expect(back.mobilityLevel, MobilityLevel.walksOneAid);
      expect(back.rangeOfMotion['knee']!.active, 85);
      expect(back.rangeOfMotion['knee']!.side, BodySide.left);
      expect(back.musclePower['quadriceps']!.mrc, 3);
      expect(back.exercisesGiven, ['quads over roll']);
      expect(back.tolerance, PhysioTolerance.fair);
    });

    test('an unmeasured joint is absent, never zero', () {
      // "Unmeasured" and "cannot move it at all" are different findings, and
      // a default of zero reports the second when the first is true.
      final back = PhysioSession.fromMap(session().toMap());
      expect(back.rangeOfMotion, isEmpty);
      expect(back.musclePower, isEmpty);
      expect(back.rangeOfMotion['knee'], isNull);
    });

    test('attendance distinguishes declining from being too unwell', () {
      expect(PhysioAttendance.refused.wasSeen, isFalse);
      expect(PhysioAttendance.unableUnwell.wasSeen, isFalse);
      expect(PhysioAttendance.attended.wasSeen, isTrue);
      expect(PhysioAttendance.refused, isNot(PhysioAttendance.unableUnwell));
    });

    test('an MRC grade outside 0-5 is not a finding', () {
      expect(const MusclePower(mrc: 3).isValid, isTrue);
      expect(const MusclePower(mrc: 0).isValid, isTrue);
      expect(const MusclePower(mrc: 5).isValid, isTrue);
      expect(const MusclePower(mrc: 6).isValid, isFalse);
      expect(const MusclePower(mrc: -1).isValid, isFalse);
      expect(const MusclePower().isValid, isTrue);
    });
  });

  group('the mobility ladder', () {
    test('runs weakest to strongest', () {
      expect(MobilityLevel.bedBound.ordinal, 0);
      expect(MobilityLevel.bedBound.ordinal,
          lessThan(MobilityLevel.sitsUnsupported.ordinal));
      expect(MobilityLevel.walksOneAid.ordinal,
          lessThan(MobilityLevel.walksUnevenGround.ordinal));
      expect(MobilityLevel.walksUnevenGround.ordinal,
          MobilityLevel.values.length - 1);
    });

    test('ends on uneven ground, not on a hospital corridor', () {
      // The rung that matters when home is a tent on gravel. No imported
      // index has it, which is why the vocabulary is local.
      expect(MobilityLevel.values.last, MobilityLevel.walksUnevenGround);
    });

    test('stores its name, so inserting a rung cannot renumber history', () {
      final s = PhysioSession(
        id: 's1',
        episodeId: 'ep1',
        patientId: 'p1',
        sessionAt: _now,
        mobilityLevel: MobilityLevel.standsWithSupport,
        createdAt: _now,
      );
      expect(s.toMap()['mobilityLevel'], 'standsWithSupport');
    });
  });

  group('goals', () {
    PhysioGoal goal({
      PhysioGoalStatus status = PhysioGoalStatus.set,
      DateTime? targetDate,
    }) =>
        PhysioGoal(
          id: 'g1',
          episodeId: 'ep1',
          patientId: 'p1',
          goal: 'Walk to the latrine unaided',
          targetDate: targetDate,
          status: status,
          setAt: _now,
        );

    test('only live goals can be overdue', () {
      final past = DateTime(2026, 9, 1);
      expect(goal(targetDate: past).isOverdue(_now), isTrue);
      expect(
        goal(status: PhysioGoalStatus.met, targetDate: past).isOverdue(_now),
        isFalse,
      );
    });

    test('not met is a real outcome and stays distinct from deferred', () {
      // Collapsing the two would make every caseload look successful.
      expect(PhysioGoalStatus.notMet.isLive, isFalse);
      expect(PhysioGoalStatus.deferred.isLive, isFalse);
      expect(PhysioGoalStatus.notMet, isNot(PhysioGoalStatus.deferred));
    });

    test('survives a round trip', () {
      final g = goal(targetDate: DateTime(2026, 10, 1))
          .copyWith(category: PhysioGoalCategory.prostheticReadiness);
      final back = PhysioGoal.fromMap(g.toMap());
      expect(back.goal, 'Walk to the latrine unaided');
      expect(back.category, PhysioGoalCategory.prostheticReadiness);
      expect(back.targetDate, isNotNull);
    });
  });

  group('the module answers to the care service', () {
    test('physiotherapy is not offered in the ER', () {
      // A course of rehabilitation cannot start in a resus bay. This matches
      // stomaClosure and stumpRevision, and is the asymmetry that justifies
      // physiotherapy and MHPSS being two modules rather than one.
      final def = ClinicalModule.physiotherapy.definition;
      expect(def.supportsService(ServiceType.er), isFalse);
      expect(def.supportsService(ServiceType.opd), isTrue);
      expect(def.supportsService(ServiceType.admission), isTrue);
    });

    test('it is absent from the list of modules an ER chart may carry', () {
      expect(
        ClinicalModuleDefinition.forService(ServiceType.er)
            .map((d) => d.module),
        isNot(contains(ClinicalModule.physiotherapy)),
      );
      expect(
        ClinicalModuleDefinition.forService(ServiceType.opd)
            .map((d) => d.module),
        contains(ClinicalModule.physiotherapy),
      );
    });

    test('it carries a tab and a pathway', () {
      final def = ClinicalModule.physiotherapy.definition;
      expect(def.tab, isNotNull);
      expect(def.pathway, ClinicalPathwayKind.physiotherapy);
    });

    test('its wire value and tab slug are the ones already stored', () {
      // Renaming either orphans rows and breaks stored links.
      expect(ClinicalModule.physiotherapy.wire, 'physiotherapy');
      expect(ClinicalModule.physiotherapy.definition.tab!.slug, 'physio');
      expect(ClinicalModule.fromWire('physiotherapy'),
          ClinicalModule.physiotherapy);
    });

    test('an open stump pathway offers physiotherapy but never forces it', () {
      final def = ClinicalModule.physiotherapy.definition;
      final patient = _anyPatient();

      expect(
        def.suggestsFor(patient,
            const ModuleSuggestionContext(hasOpenStumpPathway: true)),
        isTrue,
      );
      expect(
        def.suggestsFor(patient,
            const ModuleSuggestionContext(hasOpenPhysioEpisode: true)),
        isTrue,
      );
      expect(
        def.suggestsFor(patient, const ModuleSuggestionContext()),
        isFalse,
      );
      // An offer, not a gate: the module is attachable to anyone.
      expect(def.availableFor(patient), isTrue);
    });
  });

  group('the catalogue', () {
    test('labels a known wire value and passes an unknown one through', () {
      expect(
        PhysioCatalog.labelFor(
            PhysioCatalog.precautions, 'nonWeightBearing'),
        'Non-weight-bearing',
      );
      expect(
        PhysioCatalog.labelFor(PhysioCatalog.precautions, 'zeroGravity'),
        'zeroGravity',
      );
    });

    test('no two joints or muscle groups share a wire value', () {
      expect(
        PhysioCatalog.allJoints.map((j) => j.wire).toSet(),
        hasLength(PhysioCatalog.allJoints.length),
      );
      expect(
        PhysioCatalog.allMuscleGroups.map((m) => m.wire).toSet(),
        hasLength(PhysioCatalog.allMuscleGroups.length),
      );
    });

    test('carer training is on the education list', () {
      // In a field hospital the carer does most of the rehabilitation, so
      // whether they were taught is the fact that decides what happens after
      // discharge.
      expect(PhysioCatalog.educationTopics, contains('carerTraining'));
    });
  });
}
