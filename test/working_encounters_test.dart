// The app streams the encounters it works with - every one still open, and
// those closed in the last ninety days - not every encounter there has ever
// been. An older one is fetched as it is opened, with its patient's others,
// and an open chart hands its patient's whole history over.

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/repositories/auth_repository.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';

final _now = DateTime.now();

/// The encounters these tests make; the mock seeds its own beside them.
const _ours = {
  'open-old', 'closed-old', 'closed-recent', 'booked-next-month', 'missed-old', 'other-patient-old',
};

ClinicalService _enc(
  String id, {
  String patientId = 'p1',
  required DateTime at,
  DateTime? discharged,
  bool booked = false,
  bool noShow = false,
}) =>
    ClinicalService(
      id: id,
      patientId: patientId,
      type: ServiceType.opd,
      timestamp: at,
      dischargeDateTime: discharged,
      isAdmissionScheduled: booked,
      isNoShow: noShow,
    );

void main() {
  final old = _now.subtract(const Duration(days: 400));
  final recent = _now.subtract(const Duration(days: 10));

  test('active until: for ever while open, else the latest of its times', () {
    expect(_enc('a', at: old).activeUntil, DateTime.utc(9999, 12, 31));
    expect(_enc('b', at: old, discharged: recent).activeUntil, recent);
    expect(_enc('c', at: old, booked: true, noShow: true).activeUntil, old);
  });

  group('the working set', () {
    late MockDatabaseService db;

    setUp(() async {
      db = MockDatabaseService();
      for (final e in [
        _enc('open-old', at: old),
        _enc('closed-old', at: old, discharged: old.add(const Duration(hours: 1))),
        _enc('closed-recent', at: old, discharged: recent),
        _enc('booked-next-month', at: _now.add(const Duration(days: 30)), booked: true),
        _enc('missed-old', at: old, booked: true, noShow: true),
        _enc('other-patient-old', patientId: 'p2', at: old, discharged: old),
      ]) {
        await db.addEncounter(e);
      }
    });

    test('is what is open, and what closed since the window began', () async {
      final ids = (await db.getWorkingEncountersStream(_now.subtract(DashboardController.workingWindow)).first)
          .map((e) => e.id)
          .where(_ours.contains)
          .toSet();
      expect(ids, {'open-old', 'closed-recent', 'booked-next-month'});
    });

    group('in the app', () {
      late DashboardController dash;

      setUp(() async {
        final auth = MockAuthService();
        Get.put<DatabaseService>(db);
        Get.put<AuthService>(auth);
        Get.put<PatientRepository>(PatientRepository(db));
        await auth.login('doctor@icrc-hospital.org', 'x');
        Get.put(AuthController(AuthRepository(auth)));
        dash = Get.put(DashboardController());
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      tearDown(Get.reset);

      Set<String> ids() => dash.allEncounters.map((e) => e.id).where(_ours.contains).toSet();

      test('holds the working set, not everything', () {
        expect(ids(), {'open-old', 'closed-recent', 'booked-next-month'});
      });

      test('an older encounter opened by id comes with its patient\'s others', () async {
        await dash.requireEncounter('closed-old');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(ids(), containsAll(['closed-old', 'missed-old', 'open-old']));
        expect(ids(), isNot(contains('other-patient-old')));
      });

      test('an open chart hands its history over, and takes it back when it closes', () async {
        final history = await db.getEncountersStream('p2').first;
        dash.offerPatientEncounters('p2', history);
        expect(ids(), contains('other-patient-old'));
        dash.releasePatientEncounters('p2');
        expect(ids(), isNot(contains('other-patient-old')));
      });
    });
  });
}
