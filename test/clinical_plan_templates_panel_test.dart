import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_model.dart';
import 'package:icrc_fieldhospital/data/models/clinical_plan_template.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/clinical_plan_templates_panel.dart';

void main() {
  setUp(Get.reset);

  testWidgets('ClinicalPlanTemplatesPanel renders template list and filter tabs', (tester) async {
    final mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);

    await mockDb.addClinicalPlanTemplate(
      ClinicalPlanTemplate(
        id: 't-1',
        title: 'Trauma Resuscitation Bundle',
        description: 'Initial resuscitation protocol for trauma',
        planType: PlanType.initialManagement,
        category: 'Trauma / ER',
        matchingDiagnoses: ['trauma'],
        actions: [
          {'actionCategory': 'laboratory', 'title': 'CBC, PT/INR'},
          {'actionCategory': 'medication', 'title': 'TXA 1g IV'},
        ],
        isSystem: true,
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClinicalPlanTemplatesPanel(database: mockDb),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Verify Title & Header
    expect(find.text('Clinical Plan Templates & Order Sets'), findsOneWidget);
    expect(find.byKey(const Key('new-order-set-template-btn')), findsOneWidget);

    // Verify Template Card
    expect(find.text('Trauma Resuscitation Bundle'), findsOneWidget);
    expect(find.text('HOSPITAL STANDARD'), findsOneWidget);
    expect(find.text('Trauma / ER'), findsOneWidget);
    expect(find.text('2 orders'), findsOneWidget);

    // Tap to expand orders
    await tester.tap(find.byTooltip('View orders').first);
    await tester.pumpAndSettle();

    expect(find.text('Template Orders Preview'), findsOneWidget);
    expect(find.text('CBC, PT/INR'), findsOneWidget);
    expect(find.text('TXA 1g IV'), findsOneWidget);
  });
}
