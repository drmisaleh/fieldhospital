import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:fieldhospital/app/theme/app_theme.dart';
import 'package:fieldhospital/data/models/clinical_action_models.dart';
import 'package:fieldhospital/data/models/clinical_service.dart';
import 'package:fieldhospital/data/models/user_profile.dart';
import 'package:fieldhospital/data/models/ward.dart';
import 'package:fieldhospital/data/repositories/patient_repository.dart';
import 'package:fieldhospital/data/services/database_service.dart';
import 'package:fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:fieldhospital/ui/features/patient/widgets/discharge_encounter_dialog.dart';

/// Carrying out a disposition carries out what the doctor ordered: the
/// ward on the order, not the first ward with a bed (found in the ER
/// walkthrough, 2026-10-10: an admission ordered to Surgical opened on
/// Medical), with a handover checklist rather than a going-home one.
final _now = DateTime(2026, 10, 10, 22);

final _medical = Ward(id: 'med', name: 'Medical Ward', code: 'MEDW', capacity: 20, createdAt: _now);
final _surgical = Ward(id: 'surg', name: 'Surgical Ward', code: 'SURW', capacity: 30, createdAt: _now);

class _WardsDb extends MockDatabaseService {
  @override
  Stream<List<Ward>> getWardsStream() => Stream.value([_medical, _surgical]);
}

class _FakeAuth extends GetxController implements AuthController {
  @override
  final Rxn<UserProfile> user = Rxn<UserProfile>(
    UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'd@x.org', role: 'doctor'),
  );

  @override
  final RxBool rolesLoaded = true.obs;

  @override
  bool get permissionsReady => true;

  @override
  bool can(dynamic permission) => true;

  @override
  String getUserName(String? idOrName, {String fallback = 'N/A'}) => 'Dr. Haddad';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  tearDown(Get.reset);

  testWidgets('an admission opens on the ordered ward, with a handover checklist', (tester) async {
    tester.view.physicalSize = const Size(1200, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = _WardsDb();
    Get.put<DatabaseService>(db);
    Get.put<AuthController>(_FakeAuth());
    Get.put(PatientController(PatientRepository(db)));

    final order = DispositionActionOrder(
      id: 'd1',
      patientId: 'p1',
      encounterId: 'er1',
      planId: 'plan1',
      createdAt: _now,
      updatedAt: _now,
      disposition: EncounterDisposition.inpatientAdmission,
      isImmediate: true,
      targetWardId: 'surg',
      targetWardName: 'Surgical Ward',
    );
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(
        body: DischargeEncounterDialog(
          encounter: ClinicalService(id: 'er1', patientId: 'p1', type: ServiceType.er, timestamp: _now),
          patientId: 'p1',
          pendingDispositionOrder: order,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Surgical Ward (SURW)'), findsOneWidget);
    expect(find.textContaining('Medical Ward (MEDW)'), findsNothing);
    expect(find.text('Carry Out: Hospital Admission'), findsOneWidget);
    expect(find.text('Admit Patient'), findsOneWidget);
    expect(find.text('Receiving ward informed and the bed confirmed'), findsOneWidget);
    expect(find.text('Red flag symptoms and return precautions reviewed'), findsNothing);
  });

  test('"To Theatre" is kept on the order, and said in its title', () {
    final order = DispositionActionOrder(
      id: 'd2',
      patientId: 'p1',
      encounterId: 'er1',
      planId: 'plan1',
      createdAt: _now,
      updatedAt: _now,
      disposition: EncounterDisposition.inpatientAdmission,
      isImmediate: true,
      viaTheatre: true,
      targetWardName: 'Surgical Ward',
    );
    final back = parseClinicalActionFromMap(order.toMap()) as DispositionActionOrder;
    expect(back.viaTheatre, isTrue);
    expect(back.summary, 'To Theatre, then Inpatient Admission to Surgical Ward');
  });
}
