import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/profile/find_patient_by_code_dialog.dart';

// A patient is found by any code they carry (find_patients_by_code,
// 20261228100000; the database side is supabase/tests/13).

final _now = DateTime(2026, 10, 9, 12);

Patient _p(String id, String name, String mrn, {bool unknown = false, bool merged = false, String? into}) => Patient(
      id: id,
      mrn: mrn,
      name: name,
      dateOfBirth: DateTime(1990),
      nationalId: '',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: _now,
      updatedAt: _now,
      isUnidentified: unknown,
      isMerged: merged,
      mergedIntoId: into,
    );

void main() {
  late MockDatabaseService db;

  setUp(() async {
    db = MockDatabaseService();
    await db.addPatient(_p('u', 'Unknown 0154', '10000427', unknown: true));
    await db.addPatient(_p('k', 'Ahmed Hassan', '10000011'));
    await db.addPatient(_p('gone', 'Unknown 0099', '10000390', unknown: true, merged: true, into: 'k'));
    await db.addEncounter(ClinicalService(id: 'v', patientId: 'u', type: ServiceType.er, timestamp: _now, casualtyTag: 'MKT-007'));
  });
  tearDown(Get.reset);

  Future<List<String>> who(String code) async =>
      [for (final m in await db.findPatientsByCode(code)) '${m.patientId}:${m.matchedBy}'];

  test('by MRN, typed with spaces or a hyphen', () async {
    expect(await who('1000-0427'), ['u:mrn']);
  });

  test('by alias, however it is typed', () async {
    expect(await who('UNKNOWN 0154'), ['u:alias']);
    expect(await who('unknown-154'), ['u:alias']);
  });

  test('by casualty tag', () async {
    expect(await who('mkt-007'), ['u:casualty_tag']);
  });

  test("a merged record's MRN leads to the survivor", () async {
    expect(await who('10000390'), ['k:retired_mrn']);
  });

  test('nothing for an empty or unknown code', () async {
    expect(await who('  '), isEmpty);
    expect(await who('NOPE-1'), isEmpty);
  });

  group('the scan dialog', () {
    setUp(() {
      Get.put<AuthService>(MockAuthService());
      Get.put<DatabaseService>(db);
      Get.put(PatientController(PatientRepository(db)));
    });

    Future<void> pump(WidgetTester tester, {double scale = 1}) async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 800), textScaler: TextScaler.linear(scale)),
          child: const Scaffold(body: FindPatientByCodeDialog()),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> scan(WidgetTester tester, String code) async {
      final field = find.descendant(of: find.byKey(const Key('find-by-code-field')), matching: find.byType(TextField));
      await tester.enterText(field, code);
      await tester.runAsync(() async {
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
    }

    testWidgets('says whose the band is before anything opens', (tester) async {
      await pump(tester);
      await scan(tester, '10000427');
      expect(find.byKey(const Key('find-by-code-match-u')), findsOneWidget);
      expect(find.text('Unknown 0154'), findsOneWidget);
      expect(find.textContaining('Their MRN'), findsOneWidget);
      expect(find.byKey(const Key('find-by-code-open-u')), findsOneWidget);
    });

    testWidgets('a code nobody carries says so', (tester) async {
      await pump(tester);
      await scan(tester, 'NOPE-1');
      expect(find.textContaining('No patient you may see carries that code'), findsOneWidget);
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await pump(tester, scale: 2);
      await scan(tester, '10000427');
      expect(tester.takeException(), isNull);
    });
  });
}
