import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_template.dart';
import 'package:icrc_fieldhospital/data/services/clinical_plan_templates.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

void main() {
  group('ClinicalPlanTemplate Model & Serialization', () {
    test('serializes to and from Map accurately', () {
      final now = DateTime(2026, 10, 1, 10, 0, 0);
      final template = ClinicalPlanTemplate(
        id: 'tpl-101',
        title: 'Trauma Resuscitation Bundle',
        description: 'Rapid resuscitation protocol for polytrauma',
        planType: PlanType.initialManagement,
        category: 'Trauma / ER',
        matchingDiagnoses: ['trauma', 'polytrauma'],
        actions: [
          {
            'actionCategory': 'laboratory',
            'title': 'Trauma Bloods',
            'priority': 'stat',
            'tests': ['CBC', 'Crossmatch', 'PT/INR'],
          },
          {
            'actionCategory': 'medication',
            'title': 'TXA',
            'medication': 'Tranexamic Acid',
            'dose': '1g',
            'route': 'IV',
            'frequency': 'STAT',
          },
        ],
        isSystem: true,
        shared: false,
        createdBy: 'user-admin',
        authorName: 'Chief Medical Officer',
        createdAt: now,
        updatedAt: now,
      );

      final map = template.toMap();
      expect(map['id'], 'tpl-101');
      expect(map['title'], 'Trauma Resuscitation Bundle');
      expect(map['plan_type'], 'initialManagement');
      expect(map['is_system'], isTrue);
      expect(map['shared'], isFalse);

      final restored = ClinicalPlanTemplate.fromMap(map);
      expect(restored.id, template.id);
      expect(restored.title, template.title);
      expect(restored.description, template.description);
      expect(restored.planType, template.planType);
      expect(restored.category, template.category);
      expect(restored.matchingDiagnoses, ['trauma', 'polytrauma']);
      expect(restored.actions.length, 2);
      expect(restored.isSystem, isTrue);
      expect(restored.authorName, 'Chief Medical Officer');
    });

    test('instantiates concrete ClinicalActions with encounter context', () {
      final template = ClinicalPlanTemplate(
        id: 'tpl-102',
        title: 'Appendicitis Quick Order Set',
        planType: PlanType.initialManagement,
        actions: [
          {
            'actionCategory': 'laboratory',
            'title': 'Pre-op Labs',
            'priority': 'urgent',
            'tests': ['CBC', 'CRP'],
          },
          {
            'actionCategory': 'nursingInstruction',
            'title': 'NPO Status',
            'instruction': 'Strict NPO after midnight for surgery',
          },
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final actions = template.instantiateActions(
        patientId: 'pat-999',
        encounterId: 'enc-888',
        planId: 'plan-777',
        clinicianName: 'Dr. Jane Smith',
        clinicianId: 'doc-123',
      );

      expect(actions.length, 2);
      expect(actions[0], isA<LabActionOrder>());
      final lab = actions[0] as LabActionOrder;
      expect(lab.patientId, 'pat-999');
      expect(lab.encounterId, 'enc-888');
      expect(lab.planId, 'plan-777');
      expect(lab.requestedBy, 'Dr. Jane Smith');
      expect(lab.tests, ['CBC', 'CRP']);

      expect(actions[1], isA<NursingInstructionActionOrder>());
      final nurse = actions[1] as NursingInstructionActionOrder;
      expect(nurse.instruction, 'Strict NPO after midnight for surgery');
    });

    test('OrderSetTemplate.actionsToTemplateJson strips patient instance metadata', () {
      final now = DateTime.now();
      final labAction = LabActionOrder(
        id: 'act-1',
        patientId: 'pat-1',
        encounterId: 'enc-1',
        planId: 'plan-1',
        requestedBy: 'Dr. John',
        createdAt: now,
        updatedAt: now,
        priority: ActionPriority.stat,
        tests: ['VBG', 'Lactate'],
      );

      final jsonList = OrderSetTemplate.actionsToTemplateJson([labAction]);
      expect(jsonList.length, 1);
      final json = jsonList.first;
      expect(json.containsKey('id'), isFalse);
      expect(json.containsKey('patientId'), isFalse);
      expect(json.containsKey('encounterId'), isFalse);
      expect(json.containsKey('planId'), isFalse);
      expect(json['actionCategory'], 'laboratory');
      expect(json['tests'], ['VBG', 'Lactate']);
    });
  });

  group('DatabaseService ClinicalPlanTemplates Operations', () {
    late MockDatabaseService db;

    setUp(() {
      db = MockDatabaseService();
    });

    test('can add, update, stream, and delete templates in DatabaseService', () async {
      final initialList = await db.getClinicalPlanTemplatesOnce();
      expect(initialList, isEmpty);

      // Add a template
      final template = ClinicalPlanTemplate(
        id: '',
        title: 'Burns Protocol',
        planType: PlanType.icuPlan,
        category: 'Burns',
        matchingDiagnoses: ['burn', 'thermal burn'],
        actions: [
          {
            'actionCategory': 'monitoring',
            'parameter': 'Hourly Urine Output',
            'frequency': 'q1h',
          },
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final createdId = await db.addClinicalPlanTemplate(template);
      expect(createdId, isNotEmpty);

      // Fetch once
      final listAfterAdd = await db.getClinicalPlanTemplatesOnce();
      expect(listAfterAdd.length, 1);
      expect(listAfterAdd.first.title, 'Burns Protocol');

      // Update template (e.g. share it)
      final updated = listAfterAdd.first.copyWith(
        shared: true,
        title: 'Burns Intensive Protocol',
      );
      await db.updateClinicalPlanTemplate(updated);

      final listAfterUpdate = await db.getClinicalPlanTemplatesOnce();
      expect(listAfterUpdate.first.title, 'Burns Intensive Protocol');
      expect(listAfterUpdate.first.shared, isTrue);

      // Delete template
      await db.deleteClinicalPlanTemplate(createdId);
      final listAfterDelete = await db.getClinicalPlanTemplatesOnce();
      expect(listAfterDelete, isEmpty);
    });

    test('OrderSetTemplate.fromPlanTemplate bridges directly into OrderSet engine', () {
      final template = ClinicalPlanTemplate(
        id: 'tpl-bridge',
        title: 'Electrolyte Protocol',
        description: 'Potassium and Magnesium repletion',
        planType: PlanType.wardRoundPlan,
        matchingDiagnoses: ['hypokalemia'],
        actions: [
          {
            'actionCategory': 'laboratory',
            'title': 'Serum Potassium',
            'priority': 'urgent',
            'tests': ['K+', 'Mg2+'],
          },
        ],
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      final orderSet = OrderSetTemplate.fromPlanTemplate(template);
      expect(orderSet.title, 'Electrolyte Protocol');
      expect(orderSet.description, 'Potassium and Magnesium repletion');
      expect(orderSet.planType, PlanType.wardRoundPlan);
      expect(orderSet.matchingDiagnoses, ['hypokalemia']);

      final generatedActions = orderSet.actionBuilder(
        patientId: 'p-1',
        encounterId: 'e-1',
        planId: 'pl-1',
        clinicianName: 'Dr. House',
      );

      expect(generatedActions.length, 1);
      expect(generatedActions.first.title, 'Serum Potassium');
    });
  });
}
