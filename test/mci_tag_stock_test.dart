import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_tag_print.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_tag_stock_dialog.dart';

// Pre-made MCI tags carry reserved MRNs (20261228300000; the database side
// is supabase/tests/15).

class _FakeAuth extends GetxController implements AuthController {
  @override
  final Rxn<UserProfile> user =
      Rxn<UserProfile>(UserProfile(uid: 'u1', name: 'Dr. Haddad', email: 'a@x.org', role: 'admin'));

  @override
  bool can(dynamic permission) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late MockDatabaseService db;

  setUp(() => db = MockDatabaseService());
  tearDown(Get.reset);

  Future<List<String>> batchOf(int n) async {
    final id = await db.generateMciTagBatch(count: n, label: 'ER store cupboard');
    return db.getAvailableMciTags(id);
  }

  test('a batch reserves valid record numbers', () async {
    final tags = await batchOf(3);
    expect(tags, hasLength(3));
    expect(tags.every(MedicalRecordNumber.isValid), isTrue);
    expect(() => db.generateMciTagBatch(count: 0, label: 'x'), throwsA(isA<StateError>()));
    expect(() => db.generateMciTagBatch(count: 5, label: ' '), throwsA(isA<StateError>()));
  });

  test("a scanned tag is the patient's MRN, once", () async {
    final tags = await batchOf(2);
    final p = await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 30, reservedMrn: tags.first);
    expect(p.mrn, tags.first);
    expect(() => db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 30, reservedMrn: tags.first),
        throwsA(isA<StateError>()), reason: 'never twice');
    expect(() => db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 30, reservedMrn: '10000011'),
        throwsA(isA<StateError>()), reason: 'not a tag');
    expect((await db.getMciTagBatches()).single.assigned, 1);
  });

  test('MCI intake takes a scanned tag as MRN and casualty tag', () async {
    final tags = await batchOf(1);
    final scanned = '${tags.single.substring(0, 4)} ${tags.single.substring(4)}';
    final r = await db.rapidIntake(MciIntakeDraft(tag: scanned, gender: Gender.female, explicitAge: 25));
    expect(r.casualtyTag, tags.single);
    final p = (await db.getPatientsOnce()).firstWhere((p) => p.id == r.patientId);
    expect(p.mrn, tags.single);
  });

  test('only an unused tag is cancelled, with a reason', () async {
    final tags = await batchOf(2);
    await db.registerUnidentifiedPatient(gender: Gender.male, ageYears: 30, reservedMrn: tags.first);
    expect(() => db.cancelMciTags([tags.first], reason: 'Lost'), throwsA(isA<StateError>()));
    expect(() => db.cancelMciTags([tags.last], reason: ' '), throwsA(isA<StateError>()));
    expect(await db.cancelMciTags([tags.last], reason: 'Torn'), 1);
    final b = (await db.getMciTagBatches()).single;
    expect([b.available, b.assigned, b.cancelled], [0, 1, 1]);
  });

  test('the tag sheet lays out, the number grouped for reading aloud', () async {
    expect(groupedMrn('10004213'), '1000 4213');
    expect((await mciTagsPdf((await batchOf(2)), batchLabel: 'ER store')).isNotEmpty, isTrue);
  });

  testWidgets('a batch is added from the stock dialog, at 200% on a phone', (tester) async {
    Get.put<DatabaseService>(db);
    Get.put<AuthController>(_FakeAuth());
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: const MediaQuery(
        data: MediaQueryData(size: Size(360, 800), textScaler: TextScaler.linear(2)),
        child: Scaffold(body: MciTagStockDialog()),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mci-tags-none')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('mci-tag-count')), '5');
    await tester.enterText(find.byKey(const Key('mci-tag-label')), 'Resus cupboard');
    await tester.ensureVisible(find.byKey(const Key('mci-tag-generate')));
    await tester.tap(find.byKey(const Key('mci-tag-generate')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('mci-tag-done')), findsOneWidget);
    expect(find.textContaining('5 available · 0 on patients'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
