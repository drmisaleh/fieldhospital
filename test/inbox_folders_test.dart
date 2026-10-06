// The inbox's folders beside the results: the outpatient visits the viewer
// is attending that are not signed off (Epic's My Open Charts), and the
// signed notes waiting for a second signature (Cosign).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/app/theme/app_theme.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/clinical_note_type.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/widgets/inbox_folders.dart';

final _now = DateTime(2026, 10, 6, 15);

ClinicalService _visit(
  String id, {
  DateTime? at,
  String attending = 'me',
  ServiceType type = ServiceType.opd,
  bool booked = false,
  DateTime? called,
  DateTime? signedOff,
}) =>
    ClinicalService(
      id: id,
      patientId: 'p1',
      type: type,
      timestamp: at ?? _now,
      attendingId: attending,
      isAdmissionScheduled: booked,
      consultStartedAt: called,
      dischargeDateTime: signedOff,
      clinicName: 'Surgical OPD',
    );

final _patient = Patient(
  id: 'p1',
  name: 'Amina Yusuf',
  nationalId: 'N1',
  dateOfBirth: DateTime(1990),
  gender: Gender.female,
  phoneNumbers: const [],
  createdAt: _now,
  updatedAt: _now,
);

void main() {
  test('open visits: mine, arrived, not signed off, oldest first', () {
    final yesterday = _now.subtract(const Duration(days: 1));
    final open = myOpenVisits([
      _visit('today', called: _now),
      _visit('yesterday', at: yesterday),
      _visit('theirs', attending: 'other'),
      _visit('booked', booked: true),
      _visit('done', signedOff: _now),
      _visit('ward', type: ServiceType.admission),
    ], 'me');
    expect(open.map((v) => v.id), ['yesterday', 'today']);
    expect(myOpenVisits([_visit('today')], null), isEmpty);
  });

  testWidgets('a visit left open from an earlier day says so, at 200% text', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme,
      home: MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: Scaffold(
          body: SingleChildScrollView(
            child: OpenVisitsFolder(
              visits: [_visit('old', at: _now.subtract(const Duration(days: 2)))],
              patients: {'p1': _patient},
              now: _now,
            ),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('1 from an earlier day'), findsOneWidget);
    expect(find.textContaining('Open since'), findsOneWidget);
  });

  group('the cosign queue', () {
    late MockDatabaseService db;

    setUp(() async {
      db = MockDatabaseService();
      Get.put<DatabaseService>(db);
      await db.addClinicalNoteType(const ClinicalNoteTypeDefinition(
        code: 'residentNote',
        name: 'Resident note',
        requiresCosign: true,
      ));
    });
    tearDown(Get.reset);

    Future<String> note({required bool signed, String typeCode = 'residentNote'}) => db.addClinicalEntry(
          ClinicalEntry(
            id: '',
            encounterId: 'e1',
            patientId: 'p1',
            type: ClinicalEntryType.genericNote,
            typeCode: typeCode,
            authorId: 'res1',
            authorName: 'Dr Resident',
            authorRole: 'doctor',
            createdAt: _now,
            status: signed ? ClinicalNoteStatus.signed : ClinicalNoteStatus.draft,
            signedAt: signed ? _now : null,
            signedById: signed ? 'res1' : null,
            signedBy: signed ? 'Dr Resident' : null,
          ),
        );

    test('signed notes of a type that needs a cosign, not yet cosigned', () async {
      final waiting = await note(signed: true);
      await note(signed: false);
      await note(signed: true, typeCode: 'genericNote');
      final queue = await db.getNotesAwaitingCosign();
      expect(queue.map((n) => n.id), [waiting]);
      expect(queue.single.typeName, 'Resident note');

      await db.cosignClinicalNote(waiting);
      expect(await db.getNotesAwaitingCosign(), isEmpty);
    });

    testWidgets('the folder lists them, at 200% text', (tester) async {
      await tester.runAsync(() => note(signed: true));
      await tester.binding.setSurfaceSize(const Size(360, 1200));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: SingleChildScrollView(child: CosignFolder(patients: {'p1': _patient})),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Amina Yusuf'), findsOneWidget);
      expect(find.text('Resident note'), findsOneWidget);
      expect(find.text('Read Note'), findsOneWidget);
    });
  });
}
