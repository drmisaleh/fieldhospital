import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/app/theme/app_theme.dart';
import 'package:fieldhospital/data/models/diagnosis_model.dart';
import 'package:fieldhospital/data/models/user_profile.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/data/services/service_provider.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/patient/widgets/diagnosis_form_dialog.dart';

/// "Add Dx" saves what is written. The dialog only returns the diagnosis,
/// and the ER board's and the clinic SOAP note's buttons closed it and kept
/// nothing (found in the ER walkthrough, 2026-10-10); they now go through
/// [DiagnosisFormDialog.addNew].
class _FakeAuth extends GetxController implements AuthController {
  @override
  final Rxn<UserProfile> user = Rxn<UserProfile>(
    UserProfile(uid: 'u1', name: 'Dr. ER', email: 'er@x.org', role: 'doctor'),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeServiceProvider extends GetxController implements ServiceProvider {
  final DatabaseService _db;
  _FakeServiceProvider(this._db);

  @override
  DatabaseService get db => _db;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(Get.reset);

  testWidgets('a diagnosis added from a board button is saved, as probable', (tester) async {
    tester.view.physicalSize = const Size(1200, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = MockDatabaseService();
    Get.put<ServiceProvider>(_FakeServiceProvider(db));
    Get.put<AuthController>(_FakeAuth());

    DiagnosisModel? added;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () async => added = await DiagnosisFormDialog.addNew(
              context,
              patientId: 'p1',
              encounterId: 'er1',
            ),
            child: const Text('Add Dx'),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Add Dx'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Diagnosis Name *'),
      'Fragment wound, right thigh',
    );
    await tester.tap(find.text('Save Diagnosis'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 200));

    expect(added, isNotNull);
    final saved = await db.getDiagnosesForEncounterStream('er1').first;
    expect(saved.single.diagnosisName, 'Fragment wound, right thigh');
    expect(saved.single.certainty, DiagnosisCertainty.probable,
        reason: 'a working diagnosis is not confirmed by default');
  });
}
