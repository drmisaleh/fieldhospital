// An encounter has one owning team and any number consulting. The owning
// team is the service line: the census, the wards it is routed to. The
// consulting teams are the consults ordered on the visit: who was asked,
// and how far they have got. These tests defend that a consult can name one
// of the hospital's own teams by a value that survives a rename, that the
// chart shows who is consulting until the consult is done, and that the
// team asked sees it on its census.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_action_models.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/service_line.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/design_system/design_system.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/widgets/encounter/consulting_teams.dart';

final _t0 = DateTime(2026, 10, 7, 9);

ConsultationActionOrder _consult(String id, String specialty,
        {String status = 'requested', String encounterId = 'e1'}) =>
    ConsultationActionOrder(
      id: id,
      patientId: 'p1',
      encounterId: encounterId,
      planId: 'plan1',
      requestedBy: 'Dr. Haddad',
      createdAt: _t0,
      updatedAt: _t0,
      status: status,
      specialty: specialty,
      reason: 'External fixator review',
    );

final _ortho = ServiceLine(
  id: 'sl-ortho',
  name: 'Orthopaedics',
  code: 'ORTHO',
  color: '#2563EB',
  createdAt: _t0,
);

class _ConsultsDb extends MockDatabaseService {
  List<ClinicalAction> onEncounter = const [];
  List<ConsultationActionOrder> referrals = const [];
  String? askedFor;

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(
          String encounterId) =>
      Stream.value(onEncounter);

  @override
  Stream<List<ConsultationActionOrder>> getDisciplineReferralsStream(
      String specialtyWire) {
    askedFor = specialtyWire;
    return Stream.value(referrals);
  }
}

void main() {
  group('A consult to a team', () {
    tearDown(() => ConsultSpecialty.lineNames = const {});

    test('is written by code, and named as the team is called today', () {
      final wire = ConsultSpecialty.forLine('ORTHO', 'Orthopaedics').wire;
      expect(wire, 'line:ortho');
      expect(ConsultSpecialty.lineCodeOf(wire), 'ortho');

      ConsultSpecialty.lineNames = {'ortho': 'Trauma & Orthopaedics'};
      expect(ConsultSpecialty.labelFor(wire), 'Trauma & Orthopaedics',
          reason: 'a renamed line keeps its consults');
    });

    test('reads as its code when the line is unknown', () {
      expect(ConsultSpecialty.labelFor('line:ent'), 'ENT');
    });

    test('leaves the discipline wires alone', () {
      expect(ConsultSpecialty.lineCodeOf('physiotherapy'), isNull);
      expect(ConsultSpecialty.labelFor('physiotherapy'), 'Physiotherapy');
    });
  });

  group('On screen', () {
    late _ConsultsDb db;

    Future<void> pump(WidgetTester tester, Widget child) async {
      db = Get.find<DatabaseService>() as _ConsultsDb;
      Get.put(PatientController(PatientRepository(db)));
      await tester.runAsync(() => db.addServiceLine(_ortho));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(body: child),
      ));
      await tester.pump(const Duration(milliseconds: 100));
    }

    setUp(() {
      Get.reset();
      Get.put<DatabaseService>(_ConsultsDb());
    });
    tearDown(() {
      ConsultSpecialty.lineNames = const {};
      Get.reset();
    });

    testWidgets('the chart shows who is consulting, until it is done',
        (tester) async {
      (Get.find<DatabaseService>() as _ConsultsDb).onEncounter = [
        _consult('c1', 'line:ortho'),
        _consult('c2', 'Cardiology', status: 'completed'),
        _consult('c3', 'mhpss', status: 'cancelled'),
      ];
      await pump(
        tester,
        ConsultingTeams(
          encounter: ClinicalService(
            id: 'e1',
            patientId: 'p1',
            type: ServiceType.admission,
            timestamp: _t0,
          ),
        ),
      );
      expect(find.text('Consult: Orthopaedics · Requested'), findsOneWidget);
      expect(find.textContaining('Cardiology'), findsNothing,
          reason: 'a consult that is done is no longer a team consulting');
      expect(find.textContaining('MHPSS'), findsNothing);
    });

    testWidgets('the team asked sees the consult with its census',
        (tester) async {
      (Get.find<DatabaseService>() as _ConsultsDb).referrals = [
        _consult('c1', 'line:ortho', encounterId: 'e9'),
        _consult('c2', 'line:ortho', status: 'completed'),
      ];
      await pump(tester, LineConsults(line: _ortho));

      expect(db.askedFor, 'line:ortho');
      expect(find.text('Consults asked of Orthopaedics'), findsOneWidget);
      expect(find.byKey(const ValueKey('line-consult-c1')), findsOneWidget);
      expect(find.byKey(const ValueKey('line-consult-c2')), findsNothing);
    });

    testWidgets('nothing is shown when nobody is consulting', (tester) async {
      await pump(
        tester,
        ConsultingTeams(
          encounter: ClinicalService(
            id: 'e1',
            patientId: 'p1',
            type: ServiceType.admission,
            timestamp: _t0,
          ),
        ),
      );
      expect(find.byType(AppBadge), findsNothing);
    });
  });
}
