import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/routes/app_router.dart';
import 'package:icrc_fieldhospital/app/routes/app_routes.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_incident.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/unidentified_registry.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/auth/controllers/auth_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/views/unidentified_patients_view.dart';
import 'package:icrc_fieldhospital/ui/features/workspace/views/workspace_shell.dart';

// The hospital-wide list of patients not yet identified (step 4 of the
// patient identity work).

final _now = DateTime(2026, 10, 9, 15);

Patient _p(
  String id, {
  bool unknown = true,
  String name = 'Unknown 0001',
  Gender sex = Gender.male,
  int age = 35,
  String? label,
  PatientIdentityStatus? status,
  DateTime? identifiedAt,
  bool merged = false,
  Duration ago = const Duration(hours: 2),
  String? incident,
}) =>
    Patient(
      id: id,
      mrn: '1000${id.hashCode.abs() % 10000}'.padRight(8, '0').substring(0, 8),
      name: name,
      dateOfBirth: DateTime(_now.year - age, 1, 1),
      dobIsEstimated: unknown,
      nationalId: '',
      gender: sex,
      phoneNumbers: const [],
      createdAt: _now.subtract(ago),
      updatedAt: _now,
      isUnidentified: unknown,
      unidentifiedLabel: label,
      identityStatus: status ?? (unknown ? PatientIdentityStatus.unidentified : null),
      identifiedAt: identifiedAt,
      isMerged: merged,
      mciIncidentId: incident,
    );

ClinicalService _visit(String id, String patient,
        {ServiceType type = ServiceType.er, bool open = true, EncounterDisposition? disposition, String? tag, String? incident}) =>
    ClinicalService(
      id: id,
      patientId: patient,
      type: type,
      timestamp: _now.subtract(const Duration(hours: 1)),
      dischargeDateTime: open ? null : _now,
      disposition: disposition,
      casualtyTag: tag,
      mciIncidentId: incident,
    );

final _blast = MciIncident(
  id: 'mci1',
  name: 'Market blast',
  incidentType: MciIncidentType.explosion,
  tagPrefix: 'MKT-',
  casualtySeq: 3,
  declaredAt: _now.subtract(const Duration(hours: 5)),
  declaredBy: 'Dr. Haddad',
);

void main() {
  final patients = [
    _p('a', label: 'Red jacket, tattoo on arm', sex: Gender.female, age: 30),
    _p('b', name: 'Unknown 0002', age: 8, ago: const Duration(days: 3)),
    _p('c', name: 'Unknown 0003', status: PatientIdentityStatus.verificationPending),
    _p('d', name: 'Unknown 0004', status: PatientIdentityStatus.disputed),
    _p('e', name: 'Unknown 0005'),
    _p('f', unknown: false, name: 'Ahmed Hassan', status: PatientIdentityStatus.confirmed,
        identifiedAt: _now.subtract(const Duration(days: 10))),
    _p('g', unknown: false, name: 'Old Case', status: PatientIdentityStatus.confirmed,
        identifiedAt: _now.subtract(const Duration(days: 40))),
    _p('h', name: 'Unknown 0008', merged: true),
    _p('k', unknown: false, name: 'Sara Ali'),
  ];
  final visits = [
    _visit('v1', 'a', tag: 'MKT-001', incident: 'mci1'),
    _visit('v2', 'b', type: ServiceType.admission),
    _visit('v5', 'e', open: false, disposition: EncounterDisposition.deceased),
  ];
  List<UnidentifiedRow> rows() =>
      UnidentifiedRegistry.rows(patients: patients, encounters: visits, incidents: [_blast], now: _now);

  group('who is on the list', () {
    test('the unknown, and those identified in the last 30 days; never a closed or ordinary record', () {
      expect(rows().map((r) => r.patient.id).toSet(), {'a', 'b', 'c', 'd', 'e', 'f'});
    });

    test('each view answers its own question', () {
      final counts = UnidentifiedRegistry.counts(rows());
      expect(counts[UnidentifiedView.notIdentified], 4, reason: 'a b c d; e has died');
      expect(counts[UnidentifiedView.awaitingCheck], 1);
      expect(counts[UnidentifiedView.disputed], 1);
      expect(counts[UnidentifiedView.deceased], 1);
      expect(counts[UnidentifiedView.identified], 1);
    });

    test('where they are, and the MCI they came with, come from their visits', () {
      final byId = {for (final r in rows()) r.patient.id: r};
      expect(byId['a']!.place, UnidentifiedPlace.er);
      expect(byId['a']!.incident?.name, 'Market blast');
      expect(byId['b']!.place, UnidentifiedPlace.ward);
      expect(byId['c']!.place, UnidentifiedPlace.noVisit);
      expect(byId['e']!.deceased, isTrue);
    });
  });

  group('filters', () {
    List<String> ids(UnidentifiedQuery q, [String search = '']) =>
        rows().where((r) => q.admits(r, _now) && r.matches(search)).map((r) => r.patient.id).toList();

    test('by MCI, place, sex, age and arrival', () {
      const q = UnidentifiedQuery();
      expect(ids(q.copyWith(incident: 'mci1')), ['a']);
      expect(ids(q.copyWith(incident: UnidentifiedQuery.noIncident)), isNot(contains('a')));
      expect(ids(q.copyWith(place: UnidentifiedPlace.ward)), ['b']);
      expect(ids(q.copyWith(sex: Gender.female)), ['a']);
      expect(ids(q.copyWith(age: UnidentifiedAgeBand.child)), ['b']);
      expect(ids(q.copyWith(arrival: UnidentifiedArrival.today)), isNot(contains('b')));
      expect(q.copyWith(sex: Gender.female, place: UnidentifiedPlace.er).narrowing, 2);
      expect(q.copyWith(sex: Gender.female).cleared.isNarrowed, isFalse);
    });

    test('search reads the description and the tags, not just the name', () {
      const q = UnidentifiedQuery();
      expect(ids(q, 'tattoo'), ['a']);
      expect(ids(q, 'mkt-001'), ['a']);
    });
  });

  test('the list is a view of the register: the directory permission opens it', () {
    expect(AppRouter.sectionPermissionFor(Routes.UNIDENTIFIED), AppPermissions.accessPatientDirectory);
    expect(WorkspaceShell.sectionIndexForLocation(Routes.UNIDENTIFIED), 19);
  });

  group('on screen', () {
    setUp(() async {
      Get.put<AuthService>(MockAuthService());
      final db = MockDatabaseService();
      for (final p in patients) {
        await db.addPatient(p);
      }
      for (final v in visits) {
        await db.addEncounter(v);
      }
      Get.put(PatientController(PatientRepository(db)));
      Get.put<AuthController>(_FakeAuth());
    });
    tearDown(Get.reset);

    Future<void> pump(WidgetTester tester, {double scale = 1}) async {
      // Tall enough that the lazy list builds every row.
      tester.view.physicalSize = const Size(360, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: MediaQueryData(size: const Size(360, 4000), textScaler: TextScaler.linear(scale)),
          child: const Scaffold(body: UnidentifiedPatientsView()),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('the not-identified view, then the deceased one', (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('unidentified-row-a')), findsOneWidget);
      expect(find.textContaining('Red jacket'), findsOneWidget);
      expect(find.byKey(const Key('unidentified-row-e')), findsNothing, reason: 'died; in the Deceased view');
      expect(find.byKey(const Key('unidentified-identify-c')), findsNothing,
          reason: 'awaiting a second check: not identified again');

      await tester.tap(find.byKey(const Key('unidentified-view-deceased')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('unidentified-row-e')), findsOneWidget);
      expect(find.byKey(const Key('unidentified-row-a')), findsNothing);
    });

    testWidgets('a filter shows as a chip, and Clear all lets it go', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('unidentified-filters')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('unidentified-filter-sex')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('unidentified-sex-female')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('unidentified-active-sex')), findsOneWidget);
      expect(find.byKey(const Key('unidentified-row-b')), findsNothing);

      await tester.tap(find.byKey(const Key('unidentified-clear')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('unidentified-active-sex')), findsNothing);
      expect(find.byKey(const Key('unidentified-row-b')), findsOneWidget);
    });

    testWidgets('fits a phone at 200% text', (tester) async {
      await pump(tester, scale: 2);
      expect(tester.takeException(), isNull);
    });
  });
}

class _FakeAuth extends GetxController implements AuthController {
  @override
  final Rxn<UserProfile> user =
      Rxn<UserProfile>(UserProfile(uid: 'u1', name: 'Nurse Rana', email: 'n@x.org', role: 'nurse'));

  @override
  bool can(dynamic permission) => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
