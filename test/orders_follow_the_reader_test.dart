// Order lists, the register and encounters are reopened for each new reader.
//
// Since 20261026100000 a technician reads only their own department's
// orders. A Supabase stream selects its first rows under whoever was signed
// in when it opened, so on a shared tablet a list opened for the technician
// and kept for the doctor who badges in next would show the doctor only the
// laboratory's orders, and one opened for the doctor and kept for the
// technician would show the technician everybody's. Each app-wide order list
// therefore reopens when a different person becomes the reader, and only
// then.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/surgery_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/surgery/controllers/surgery_controller.dart';

/// Counts how often each reader-dependent list is opened.
class _CountingDatabase extends MockDatabaseService {
  int labOpens = 0;
  int surgeryOpens = 0;
  int patientOpens = 0;
  int encounterOpens = 0;
  int casualtyOpens = 0;

  @override
  Stream<List<Patient>> getPatientsStream() {
    patientOpens++;
    return super.getPatientsStream();
  }

  @override
  Stream<List<ClinicalService>> getWorkingEncountersStream(DateTime since) {
    encounterOpens++;
    return super.getWorkingEncountersStream(since);
  }

  @override
  Stream<List<ClinicalService>> getIncidentEncountersStream(String incidentId) {
    casualtyOpens++;
    return super.getIncidentEncountersStream(incidentId);
  }

  @override
  Stream<List<LabActionOrder>> getAllLabRequestsStream() {
    labOpens++;
    return super.getAllLabRequestsStream();
  }

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalQueueStream() {
    surgeryOpens++;
    return super.getSurgicalQueueStream();
  }
}

UserProfile _as(String uid, String role, {String? name}) =>
    UserProfile(uid: uid, name: name ?? uid, email: '$uid@x.org', role: role);

void main() {
  tearDown(Get.reset);

  group('everReader', () {
    test('fires for a different person, not for the same one re-read', () {
      final auth = Get.put(AuthController(AuthRepository(MockAuthService())));
      final readers = <String>[];
      auth.everReader((u) => readers.add(u.uid));

      auth.user.value = _as('nurse1', 'nurse');
      auth.user.value = _as('nurse1', 'nurse', name: 'Renamed');
      auth.user.value = _as('lab1', 'labTech');
      auth.user.value = null;
      auth.user.value = _as('lab1', 'labTech');

      expect(readers, ['nurse1', 'lab1', 'lab1'],
          reason: 'a profile edit is not a new reader; signing back in is');
    });
  });

  group('a badge switch reopens', () {
    late _CountingDatabase db;
    late AuthController auth;

    Future<void> signIn(WidgetTester tester) async {
      db = _CountingDatabase();
      final service = MockAuthService();
      Get.put<DatabaseService>(db);
      Get.put<AuthService>(service);
      Get.put<PatientRepository>(PatientRepository(db));
      await tester.runAsync(
        () => service.login('doctor@icrc-hospital.org', 'x'),
      );
      auth = Get.put(AuthController(AuthRepository(service)));
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('the dashboard\'s orders', (tester) async {
      await signIn(tester);
      Get.put(DashboardController());
      await tester.pump(const Duration(milliseconds: 100));
      expect(db.labOpens, 1);

      auth.user.value = auth.user.value!.copyWith(name: 'Dr. Renamed');
      await tester.pump();
      expect(db.labOpens, 1, reason: 'the same reader keeps the stream');

      auth.user.value = _as('lab1', 'labTech');
      await tester.pump();
      expect(db.labOpens, 2);
      expect(db.encounterOpens, 2,
          reason: 'encounters are read on need-to-know too');
    });

    testWidgets('the theatre queue', (tester) async {
      await signIn(tester);
      Get.put(SurgeryController(SurgeryRepository(db)));
      await tester.pump(const Duration(milliseconds: 100));
      expect(db.surgeryOpens, 1);

      auth.user.value = _as('nurse1', 'nurse');
      await tester.pump();
      expect(db.surgeryOpens, 2);
    });

    testWidgets('the patient corpus\'s orders', (tester) async {
      await signIn(tester);
      Get.put(PatientController(Get.find<PatientRepository>()));
      await tester.pump(const Duration(milliseconds: 100));
      final before = db.labOpens;
      expect(before, greaterThan(0));

      final patientsBefore = db.patientOpens;

      auth.user.value = _as('lab1', 'labTech');
      await tester.pump();
      expect(db.labOpens, before + 1);
      expect(db.patientOpens, patientsBefore + 1,
          reason: 'the register is read on need-to-know');
    });

    testWidgets('the casualty board of a live incident', (tester) async {
      await signIn(tester);
      final mci = Get.put(MciController(db: db, auth: auth, autoStartTimer: false));
      await tester.runAsync(() async {
        await db.declareMciIncident(name: 'Market');
        await Future.delayed(const Duration(milliseconds: 50));
      });
      await tester.pump();
      expect(mci.liveIncident.value, isNotNull);
      final before = db.casualtyOpens;
      expect(before, greaterThan(0));

      auth.user.value = _as('nurse1', 'nurse');
      await tester.pump();
      expect(db.casualtyOpens, before + 1);
    });
  });
}
