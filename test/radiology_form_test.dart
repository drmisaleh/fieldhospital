// The radiographer's report form saves what is typed, emptied fields too.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/imaging_models.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/radiology/views/radiology_form_view.dart';

void main() {
  setUp(Get.reset);
  tearDown(Get.reset);

  testWidgets('emptied technician notes are saved empty, not kept', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put(PatientController(PatientRepository(db)));
    late String id;
    late RadiologyActionOrder order;
    late dynamic patient;
    await tester.runAsync(() async {
      patient = (await db.getPatientsOnce()).first;
      final study = BuiltInImagingCatalog.standard.firstWhere((s) => s.code == 'xr_chest');
      order = RadiologyActionOrder.fromStudy(study, patientId: patient.id, encounterId: 'e1', createdAt: DateTime.now())
          .copyWith(status: 'completed', completedAt: DateTime.now(), reportSummary: 'Clear lungs.', technicianNotes: 'Rotated film.');
      id = await db.addRadiologyRequest(order);
    });
    await tester.pumpWidget(GetMaterialApp(
      home: RadiologyFormView(extra: {
        'patient': patient,
        'encounter': ClinicalService(id: 'e1', patientId: patient.id, type: ServiceType.er, timestamp: DateTime.now()),
        'existingRequest': order.copyWith(id: id),
        'isRequestingMode': false,
      }),
    ));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('radiology-form-notes')), '');
    await tester.tap(find.text('Save Findings'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    final saved = (await db.getAllRadiologyRequestsStream().first).firstWhere((r) => r.id == id);
    expect(saved.technicianNotes ?? '', isEmpty);
    expect(saved.reportSummary, 'Clear lungs.');
  });

  testWidgets('a report that was not saved stays on screen, as typed', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put(PatientController(PatientRepository(db)));
    late dynamic patient;
    await tester.runAsync(() async => patient = (await db.getPatientsOnce()).first);
    final study = BuiltInImagingCatalog.standard.firstWhere((s) => s.code == 'xr_chest');
    // An order the database does not hold: the write is refused.
    final ghost = RadiologyActionOrder.fromStudy(study, id: 'gone', patientId: patient.id, encounterId: 'e1', createdAt: DateTime.now());
    await tester.pumpWidget(GetMaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => RadiologyFormView(extra: {
                'patient': patient,
                'encounter': ClinicalService(id: 'e1', patientId: patient.id, type: ServiceType.er, timestamp: DateTime.now()),
                'existingRequest': ghost,
                'isRequestingMode': false,
              }),
            )),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('radiology-form-findings')), 'Left basal consolidation.');
    await tester.tap(find.text('Save Findings'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Save Findings'), findsOneWidget, reason: 'still open');
    expect(find.text('Left basal consolidation.'), findsOneWidget);
  });

  testWidgets('a link to an order the worklist does not hold reads it by its id', (tester) async {
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put(PatientController(PatientRepository(db)));
    late String id;
    await tester.runAsync(() async {
      final patient = (await db.getPatientsOnce()).first;
      final study = BuiltInImagingCatalog.standard.firstWhere((s) => s.code == 'xr_skull');
      id = await db.addRadiologyRequest(
        RadiologyActionOrder.fromStudy(study, patientId: patient.id, encounterId: 'e1', createdAt: DateTime(2026, 9, 1))
            .copyWith(status: 'completed', completedAt: DateTime(2026, 9, 1), reportSummary: 'No fracture.'),
      );
    });
    await tester.pumpWidget(GetMaterialApp(home: RadiologyFormView(requestId: id)));
    await tester.pump();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('radiology-form-not-found')), findsNothing);
    expect(find.text('No fracture.'), findsOneWidget);
  });
}
