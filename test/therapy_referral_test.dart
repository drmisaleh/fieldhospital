// A physiotherapy referral has existed in this codebase since the stump order
// set shipped, and went nowhere: the template emitted a ConsultationActionOrder
// with specialty 'Physiotherapy', and the consult dropdown that a clinician
// actually uses had no such entry. Nobody could raise one by hand, and nothing
// could answer one.
//
// Phase 1 makes it real, and the thing that is easy to get wrong is the wire
// value. The discipline queues filter on details->>'specialty', so
// 'Physiotherapy' / 'physiotherapy' / 'Physio' arriving as three spellings
// would split one queue into three and nobody would notice until a referral
// sat unanswered. These tests pin the wire value, the display label, and the
// fallback that keeps every specialty written before the split readable.

import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_module.dart';
import 'package:icrc_fieldhospital/data/services/clinical_plan_templates.dart';

List<ClinicalAction> _build(OrderSetTemplate t) => t.actionBuilder(
      patientId: 'p1',
      encounterId: 'e1',
      planId: 'pl1',
      clinicianName: 'Dr Test',
    );

Iterable<ConsultationActionOrder> _consults(List<ClinicalAction> actions) =>
    actions.whereType<ConsultationActionOrder>();

void main() {
  group('ConsultSpecialty', () {
    test('the two disciplines have stable lowercase wire values', () {
      expect(ConsultSpecialty.physiotherapy.wire, 'physiotherapy');
      expect(ConsultSpecialty.mhpss.wire, 'mhpss');
    });

    test('a discipline wire is distinguishable from its label', () {
      // The whole point of the split. If these ever become equal, the queue
      // is back to filtering on whatever a clinician's keyboard produced.
      expect(ConsultSpecialty.physiotherapy.wire,
          isNot(ConsultSpecialty.physiotherapy.displayName));
      expect(ConsultSpecialty.mhpss.wire,
          isNot(ConsultSpecialty.mhpss.displayName));
    });

    test('the seven pre-existing specialties keep wire == displayName', () {
      // This is what keeps every consult written before the split rendering
      // exactly as it did. Changing one is a data migration, not an edit.
      for (final s in [
        ConsultSpecialty.generalSurgery,
        ConsultSpecialty.cardiology,
        ConsultSpecialty.icu,
        ConsultSpecialty.orthopedics,
        ConsultSpecialty.neurology,
        ConsultSpecialty.nephrology,
        ConsultSpecialty.infectiousDisease,
      ]) {
        expect(s.wire, s.displayName, reason: '${s.wire} must round-trip');
      }
    });

    test('labelFor resolves a wire, case-insensitively', () {
      expect(ConsultSpecialty.labelFor('physiotherapy'), 'Physiotherapy');
      expect(ConsultSpecialty.labelFor('MHPSS'), 'MHPSS / Psychosocial');
      expect(ConsultSpecialty.labelFor('General Surgery'), 'General Surgery');
    });

    test('labelFor returns an unknown specialty unchanged', () {
      // A newer build, or free text typed before the dropdown was the only
      // writer. Rendering it blank would lose somebody's order.
      expect(ConsultSpecialty.labelFor('Ophthalmology'), 'Ophthalmology');
      expect(ConsultSpecialty.labelFor('ICU / Critical Care'),
          'ICU / Critical Care');
    });

    test('isDiscipline is true only for the two with a caseload', () {
      expect(ConsultSpecialty.isDiscipline('physiotherapy'), isTrue);
      expect(ConsultSpecialty.isDiscipline('mhpss'), isTrue);
      expect(ConsultSpecialty.isDiscipline('Cardiology'), isFalse);
      expect(ConsultSpecialty.isDiscipline(null), isFalse);
    });

    test('no two specialties share a wire value', () {
      final wires = ConsultSpecialty.all.map((s) => s.wire.toLowerCase());
      expect(wires.toSet(), hasLength(ConsultSpecialty.all.length));
    });
  });

  group('ConsultationActionOrder', () {
    ConsultationActionOrder order(String specialty) => ConsultationActionOrder(
          id: 'a1',
          patientId: 'p1',
          encounterId: 'e1',
          planId: 'pl1',
          createdAt: DateTime(2026, 9, 22),
          updatedAt: DateTime(2026, 9, 22),
          specialty: specialty,
          reason: 'Contracture prevention',
        );

    test('the title reads the label even though the wire is stored', () {
      final o = order(ConsultSpecialty.physiotherapy.wire);
      expect(o.specialty, 'physiotherapy');
      expect(o.title, 'Consultation: Physiotherapy');
    });

    test('an unknown specialty still titles itself', () {
      expect(order('Ophthalmology').title, 'Consultation: Ophthalmology');
    });

    test('the wire value survives a toMap round-trip', () {
      // The queue reads details->>'specialty'. If toMap wrote the label, the
      // index predicate would never match and the referral would vanish.
      final map = order(ConsultSpecialty.mhpss.wire).toMap();
      expect(map['specialty'], 'mhpss');
      expect(ConsultationActionOrder.fromMap(map).specialty, 'mhpss');
    });
  });

  group('order sets emit referrals the queue can find', () {
    test('the stump protocol refers to physiotherapy by wire value', () {
      final sets =
          ClinicalPlanTemplates.getModuleOrderSets([ClinicalModule.stumpRevision]);
      expect(sets, isNotEmpty);

      final consults = sets.expand((t) => _consults(_build(t))).toList();
      expect(consults, hasLength(1));
      // The regression this test exists for: it used to be 'Physiotherapy'.
      expect(consults.single.specialty, 'physiotherapy');
      expect(ConsultSpecialty.isDiscipline(consults.single.specialty), isTrue);
    });

    test('the burns module brings a contracture bundle that refers on', () {
      final sets =
          ClinicalPlanTemplates.getModuleOrderSets([ClinicalModule.burns]);
      expect(sets, hasLength(1));
      expect(sets.single.title, 'Burn Contracture Prevention');

      final actions = _build(sets.single);
      expect(actions.whereType<NursingInstructionActionOrder>(), isNotEmpty);

      final consults = _consults(actions).toList();
      expect(consults, hasLength(1));
      expect(consults.single.specialty, ConsultSpecialty.physiotherapy.wire);
    });

    test('the physiotherapy module brings the post-operative chest bundle',
        () {
      // Held back in phase 1 because it had no module to hang off: a burn
      // belongs to the burns module, but "upper abdominal incision, not
      // breathing deeply" belongs to no anatomy in this app.
      final sets = ClinicalPlanTemplates.getModuleOrderSets(
          [ClinicalModule.physiotherapy]);
      expect(sets, hasLength(1));
      expect(sets.single.title, 'Post-operative Chest Physiotherapy');

      final actions = _build(sets.single);
      final instructions = actions
          .whereType<NursingInstructionActionOrder>()
          .map((a) => a.instruction)
          .join(' ');
      // The order that makes the other four possible.
      expect(instructions, contains('30 minutes before'));
      expect(actions.whereType<MonitoringActionOrder>(), isNotEmpty);
      // It refers to nobody: physiotherapy is already involved, which is why
      // the bundle is on that module in the first place.
      expect(_consults(actions), isEmpty);
    });

    test('a module that is not attached brings nothing', () {
      // getModuleOrderSets gates on attachment precisely so that a burns
      // bundle never appears on a chart that has no burn.
      expect(ClinicalPlanTemplates.getModuleOrderSets([]), isEmpty);
      expect(
        ClinicalPlanTemplates.getModuleOrderSets([ClinicalModule.pediatrics]),
        isEmpty,
      );
    });
  });
}
