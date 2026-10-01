// A chart the user may not open is not fetched either.
//
// The workspace shell refuses to show a chart without view_patient_chart,
// but a refused screen is no comfort if the data behind it was downloaded
// anyway. Two places fetched chart data whoever was signed in: a chart's
// session, which streams the patient's vitals, notes and allergies the moment
// it exists, and the hospital-wide vitals and measurements PatientController
// opened at sign-in. Since 20261025100000 the database refuses those rows to
// such a user; these hold the client to not asking.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/stoma_pathway.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';

UserProfile _as(String role) =>
    UserProfile(uid: 'u-$role', name: role, email: '$role@x.org', role: role);

void main() {
  late MockDatabaseService db;

  setUp(() {
    db = MockDatabaseService();
    Get.put<DatabaseService>(db);
    Get.put<PatientRepository>(PatientRepository(db));
  });
  tearDown(Get.reset);

  group('a chart session', () {
    test('is not opened for a chart the user may not see', () {
      final registry = PatientSessionRegistry(mayOpenChart: () => false);

      registry.focus('p1');

      expect(registry.has('p1'), isFalse,
          reason: 'creating it would start the patient streams');
      expect(registry.session('p1').isDetached, isTrue);
      expect(registry.current.isDetached, isTrue);
    });

    test('opens once the permission arrives', () {
      var allowed = false;
      final registry = PatientSessionRegistry(mayOpenChart: () => allowed);
      // A restored tab is focused before the permission matrix loads.
      registry.focus('p1');
      expect(registry.has('p1'), isFalse);

      allowed = true;
      registry.reopen();

      expect(registry.has('p1'), isTrue);
      expect(registry.current.patientId, 'p1');
    });

    test('one already open survives a switch to someone who may not', () {
      // A badge switch on a shared tablet keeps the previous user's charts,
      // drafts and all, behind the shell's gate rather than destroying them.
      var allowed = true;
      final registry = PatientSessionRegistry(mayOpenChart: () => allowed);
      registry.focus('p1');
      allowed = false;

      expect(registry.session('p1').patientId, 'p1');
      expect(Get.isRegistered<PatientSessionController>(tag: 'p1'), isTrue);
    });

    test('opens freely when nothing gates it', () {
      final registry = PatientSessionRegistry();
      registry.focus('p1');
      expect(registry.has('p1'), isTrue);
    });
  });

  group('the hospital-wide vitals and measurements', () {
    Future<(AuthController, PatientController)> signIn(
      WidgetTester tester,
      String role,
    ) async {
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = _as(role);
      await tester.pump(const Duration(milliseconds: 500));
      expect(auth.permissionsReady, isTrue, reason: 'roles did not load');
      final patients = Get.put(PatientController(Get.find<PatientRepository>()));
      await tester.pump(const Duration(milliseconds: 500));
      return (auth, patients);
    }

    testWidgets('are streamed for someone who may read charts', (tester) async {
      final (_, patients) = await signIn(tester, 'nurse');
      expect(patients.allVitals, isNotEmpty,
          reason: 'the mock database seeds vitals');
    });

    testWidgets('are not streamed for someone who may not', (tester) async {
      final (_, patients) = await signIn(tester, 'labTech');
      expect(patients.allVitals, isEmpty);
      expect(patients.allAnthropometrics, isEmpty);
    });

    testWidgets('follow a badge switch both ways', (tester) async {
      final (auth, patients) = await signIn(tester, 'nurse');
      expect(patients.allVitals, isNotEmpty);

      // The technician must not inherit what the nurse had loaded...
      auth.user.value = _as('labTech');
      await tester.pump(const Duration(milliseconds: 500));
      expect(patients.allVitals, isEmpty);

      // ...and a doctor taking over must not inherit the technician's empty
      // lists.
      auth.user.value = _as('doctor');
      await tester.pump(const Duration(milliseconds: 500));
      expect(patients.allVitals, isNotEmpty);
    });
  });

  group('the caseloads streamed at sign-in', () {
    Future<PatientController> signIn(WidgetTester tester, String role) async {
      // One open stoma pathway, so an empty list means "not streamed" rather
      // than "nothing to stream".
      await tester.runAsync(() => db.addStomaPathway(StomaPathway(
            id: 'sp1',
            patientId: 'p1',
            creationDate: DateTime(2026, 9, 1),
            createdAt: DateTime(2026, 9, 1),
          )));
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      auth.user.value = _as(role);
      await tester.pump(const Duration(milliseconds: 500));
      expect(auth.permissionsReady, isTrue, reason: 'roles did not load');
      final patients = Get.put(PatientController(Get.find<PatientRepository>()));
      await tester.pump(const Duration(milliseconds: 500));
      return patients;
    }

    testWidgets('are not streamed to someone without the chart', (
      tester,
    ) async {
      final patients = await signIn(tester, 'labTech');
      expect(patients.currentPregnancies, isEmpty);
      expect(patients.openLabours, isEmpty);
      expect(patients.openStomaPathways, isEmpty);
      expect(patients.openStumpPathways, isEmpty);
      expect(patients.openPhysioEpisodes, isEmpty);
      expect(patients.openMhpssEpisodes, isEmpty);
    });

    testWidgets('are streamed to someone with it', (tester) async {
      final patients = await signIn(tester, 'nurse');
      expect(patients.openStomaPathways.map((p) => p.id), ['sp1']);
    });
  });
}
