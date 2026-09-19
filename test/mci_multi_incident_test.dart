import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/mci_incident.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/add_mci_event_dialog.dart';
import 'package:icrc_fieldhospital/ui/features/mci/widgets/mci_intake_panel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late MciController mciCtrl;

  setUp(() {
    Get.reset();
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb, permanent: true);
    mciCtrl = MciController(db: mockDb, autoStartTimer: false);
    Get.put<MciController>(mciCtrl, permanent: true);
  });

  tearDown(() {
    mciCtrl.onClose();
    Get.reset();
  });

  group('MCI Multi-Incident & Tag Prefix Sequencing Tests', () {
    test('Daily sequenced tag prefix prevents confusion across multiple MCIs on same day', () async {
      // First MCI today
      final id1 = await mciCtrl.declareMci(
        name: 'First MCI Today',
        incidentType: 'explosion',
      );
      final inc1 = (await mockDb.getAllMciIncidentsStream().first).firstWhere((i) => i.id == id1);
      expect(inc1.tagPrefix, contains('-01-'));

      // Stand down first MCI
      await mciCtrl.standDownMci();

      // Second MCI today
      final id2 = await mciCtrl.declareMci(
        name: 'Second MCI Today',
        incidentType: 'rta',
      );
      final inc2 = (await mockDb.getAllMciIncidentsStream().first).firstWhere((i) => i.id == id2);
      expect(inc2.tagPrefix, contains('-02-'));
      expect(inc1.tagPrefix, isNot(equals(inc2.tagPrefix)));
    });

    test('Declaring MCI with multiple incidents populates mciEvents for each incident', () async {
      final incidentId = await mciCtrl.declareMci(
        name: 'City Center Dual Attack',
        incidentType: 'explosion',
        tagPrefix: 'MCI-TEST-01-',
        events: [
          {
            'name': 'South Market Blast',
            'incident_type': 'explosion',
            'notes': 'Primary detonation',
          },
          {
            'name': 'North Gate Collapse',
            'incident_type': 'trauma',
            'notes': 'Secondary structural collapse',
          },
        ],
      );

      final events = await mockDb.getMciEventsStream(incidentId).first;
      expect(events.length, equals(2));
      expect(events[0].name, equals('South Market Blast'));
      expect(events[0].incidentType, equals(MciIncidentType.explosion));
      expect(events[1].name, equals('North Gate Collapse'));
      expect(events[1].incidentType, equals(MciIncidentType.trauma));
    });

    test('Adding an incident while MCI is active works and emits to stream', () async {
      final incidentId = await mciCtrl.declareMci(
        name: 'Highway Surge',
        incidentType: 'rta',
      );

      final eventsBefore = await mockDb.getMciEventsStream(incidentId).first;
      expect(eventsBefore.length, equals(1));

      // Add another incident to the active MCI
      await mciCtrl.addMciEvent(
        name: 'Fuel Tank Fire at Mile 4',
        incidentType: 'trauma',
        notes: 'Secondary burn casualties',
      );

      final eventsAfter = await mockDb.getMciEventsStream(incidentId).first;
      expect(eventsAfter.length, equals(2));
      expect(eventsAfter[1].name, equals('Fuel Tank Fire at Mile 4'));
    });

    testWidgets('Rapid Intake displays all declared incidents as selectable Mechanism of Injury',
        (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // Declare MCI with 2 incidents inside runAsync to allow stream propagation
      await tester.runAsync(() async {
        await mciCtrl.declareMci(
          name: 'District Crisis',
          incidentType: 'explosion',
          events: [
            {'name': 'Mortar Strike A', 'incident_type': 'explosion'},
            {'name': 'Building Fire B', 'incident_type': 'trauma'},
          ],
        );
        await Future.delayed(const Duration(milliseconds: 100));
      });

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MciIntakePanel(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify mechanism of injury section is visible
      expect(find.text('MECHANISM OF INJURY / INCIDENT (2)'), findsOneWidget);
      expect(find.text('Mortar Strike A'), findsOneWidget);
      expect(find.text('Building Fire B'), findsOneWidget);
      expect(find.text('Add Incident'), findsOneWidget);

      // Tap second incident to select as mechanism of injury
      await tester.tap(find.text('Building Fire B'));
      await tester.pumpAndSettle();

      // Register casualty
      final submitBtn = find.text('REGISTER CASUALTY (<10s)');
      await tester.ensureVisible(submitBtn);
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      final encounters = await mockDb.getAllEncountersStream().first;
      expect(encounters.isNotEmpty, isTrue);
    });

    testWidgets('Add Incident dialog can be opened and adds event', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await mciCtrl.declareMci(
        name: 'Initial Event',
        incidentType: 'trauma',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => showAddMciEventDialog(ctx, ctrl: mciCtrl),
                child: const Text('Open Dialog'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open Dialog'));
      await tester.pumpAndSettle();

      expect(find.text('Add Incident to Active MCI'), findsOneWidget);

      // Enter name
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Incident Name / Location *'),
        'Shelling at North Outpost',
      );

      await tester.tap(find.text('Add Incident'));
      await tester.pumpAndSettle();

      final liveId = mciCtrl.liveIncident.value!.id;
      final events = await mockDb.getMciEventsStream(liveId).first;
      expect(events.any((e) => e.name == 'Shelling at North Outpost'), isTrue);
    });
  });
}
