// The ER opens the right assessment (docs/trauma-assessment-design.md,
// phase 4): the trauma assessment for a patient with the Trauma module on
// the chart, the note already written deciding once there is one; and the
// trauma card says where TXA, tetanus and blood stand.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_step.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/trauma_orders.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_assessment_choice.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/er/er_trauma_section.dart';

final _t0 = DateTime(2026, 10, 10, 14);

class _Order extends ClinicalAction {
  _Order(String id, String title, String status)
      : super(
          id: id,
          patientId: 'p1',
          encounterId: 'e1',
          planId: 'pl1',
          createdAt: _t0,
          updatedAt: _t0,
          status: status,
          actionCategory: ActionCategory.medication,
          title: title,
        );

  @override
  Map<String, dynamic> toMap() => const {};
}

ClinicalEntry _note({
  required String id,
  required ClinicalEntryType type,
  String? typeCode,
  DateTime? at,
  ClinicalNoteStatus status = ClinicalNoteStatus.draft,
}) =>
    ClinicalEntry(
      id: id,
      encounterId: 'e1',
      patientId: 'p1',
      type: type,
      typeCode: typeCode,
      authorId: 'u1',
      authorName: 'Dr. Haddad',
      authorRole: 'doctor',
      status: status,
      createdAt: at ?? _t0,
      freePayload: typeCode == null ? null : const {'primarySurvey': ''},
    );

void main() {
  group('The ER assessment', () {
    test('is the trauma assessment with the Trauma module on the chart', () {
      expect(
        erAssessmentFor(
            entries: const [], encounterId: 'e1', traumaOnChart: true),
        ErAssessmentKind.trauma,
      );
      expect(
        erAssessmentFor(
            entries: const [], encounterId: 'e1', traumaOnChart: false),
        ErAssessmentKind.initial,
      );
    });

    test('the clinician may pick the other before writing', () {
      expect(
        erAssessmentFor(
          entries: const [],
          encounterId: 'e1',
          traumaOnChart: true,
          chosen: ErAssessmentKind.initial,
        ),
        ErAssessmentKind.initial,
      );
    });

    test('once one is written it decides, whatever is picked or attached',
        () {
      final initial =
          _note(id: 'n1', type: ClinicalEntryType.initialAssessment);
      expect(
        erAssessmentFor(
          entries: [initial],
          encounterId: 'e1',
          traumaOnChart: true,
          chosen: ErAssessmentKind.trauma,
        ),
        ErAssessmentKind.initial,
      );
      final trauma = _note(
        id: 'n2',
        type: ClinicalEntryType.genericNote,
        typeCode: traumaAssessmentCode,
        at: _t0.subtract(const Duration(minutes: 5)),
      );
      expect(erAssessmentWritten([initial, trauma], 'e1')?.id, 'n2',
          reason: "the first written is the visit's assessment");
    });

    test('an unsaved draft or one entered in error decides nothing', () {
      final unsaved = _note(id: '', type: ClinicalEntryType.initialAssessment);
      final wrong = _note(
        id: 'n3',
        type: ClinicalEntryType.initialAssessment,
        status: ClinicalNoteStatus.enteredInError,
      );
      expect(erAssessmentWritten([unsaved, wrong], 'e1'), isNull);
    });
  });

  group('The trauma orders', () {
    test('stand at the furthest of their orders, a cancelled one as none', () {
      final standings = traumaOrderStandings([
        _Order('a1', 'Tranexamic acid 1 g IV', 'pending'),
        _Order('a2', 'Tranexamic acid 1 g IV', 'completed'),
        _Order('a3', 'Tetanus toxoid 0.5 mL IM', 'cancelled'),
        _Order('a4', 'Emergency uncrossed blood (2U O-neg)', 'pending'),
      ]);
      expect(standings[TraumaOrder.txa], ActionStanding.done);
      expect(standings[TraumaOrder.tetanus], isNull);
      expect(standings[TraumaOrder.blood], isNotNull);
      expect(standings[TraumaOrder.blood], isNot(ActionStanding.done));
    });

    testWidgets('the trauma card shows them', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: SingleChildScrollView(
            child: ErTraumaSection(
              encounter: ClinicalService(
                id: 'e1',
                patientId: 'p1',
                type: ServiceType.er,
                timestamp: _t0,
              ),
              patient: Patient(
                id: 'p1',
                name: 'Test Patient',
                dateOfBirth: DateTime(1990),
                nationalId: 'N1',
                gender: Gender.male,
                phoneNumbers: const [],
                createdAt: _t0,
                updatedAt: _t0,
              ),
              actions: [_Order('a2', 'Tranexamic acid 1 g IV', 'completed')],
            ),
          ),
        ),
      ));
      expect(find.byKey(const ValueKey('trauma-order-txa-done')),
          findsOneWidget);
      expect(find.text('Tetanus: not ordered'), findsOneWidget);
      expect(find.text('Blood: not ordered'), findsOneWidget);
    });
  });
}
