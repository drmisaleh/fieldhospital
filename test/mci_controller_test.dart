import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_incident.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late MciController ctrl;

  setUp(() {
    Get.reset();
    mockDb = MockDatabaseService();
    ctrl = MciController(db: mockDb);
    ctrl.onInit();
  });

  tearDown(() {
    ctrl.onClose();
    Get.reset();
  });

  test('MciController starts with no live incident', () {
    expect(ctrl.isMciActive, isFalse);
    expect(ctrl.liveIncident.value, isNull);
    expect(ctrl.incidentEncounters, isEmpty);
    expect(ctrl.totalCasualties, 0);
  });

  test('declareMciIncident activates incident and binds encounters', () async {
    final incidentId = await ctrl.declareMci(
      name: 'Explosion at Market',
      incidentType: 'explosion',
      notes: 'Initial surge',
    );

    expect(incidentId, isNotEmpty);
    // Allow stream event to propagate
    await Future.delayed(const Duration(milliseconds: 50));

    expect(ctrl.isMciActive, isTrue);
    expect(ctrl.liveIncident.value?.name, 'Explosion at Market');
    expect(ctrl.liveIncident.value?.incidentType, MciIncidentType.explosion);
  });

  test('Acuity counts accurately reflect incident encounters', () async {
    final incidentId = await ctrl.declareMci(name: 'Surge Test');
    await Future.delayed(const Duration(milliseconds: 50));

    final now = DateTime.now();
    final enc1 = ClinicalService(
      id: 'enc1',
      patientId: 'p1',
      type: ServiceType.er,
      timestamp: now,
      mciIncidentId: incidentId,
      triageLevel: ErTriageLevel.immediate,
    );
    final enc2 = ClinicalService(
      id: 'enc2',
      patientId: 'p2',
      type: ServiceType.er,
      timestamp: now,
      mciIncidentId: incidentId,
      triageLevel: ErTriageLevel.urgent,
    );
    final enc3 = ClinicalService(
      id: 'enc3',
      patientId: 'p3',
      type: ServiceType.er,
      timestamp: now,
      mciIncidentId: incidentId,
      triageLevel: ErTriageLevel.nonUrgent,
    );
    final enc4 = ClinicalService(
      id: 'enc4',
      patientId: 'p4',
      type: ServiceType.er,
      timestamp: now,
      mciIncidentId: incidentId,
      triageLevel: ErTriageLevel.deceased,
    );

    await mockDb.addEncounter(enc1);
    await mockDb.addEncounter(enc2);
    await mockDb.addEncounter(enc3);
    await mockDb.addEncounter(enc4);

    await Future.delayed(const Duration(milliseconds: 50));

    expect(ctrl.totalCasualties, 4);
    expect(ctrl.redCount, 1);
    expect(ctrl.yellowCount, 1);
    expect(ctrl.greenCount, 1);
    expect(ctrl.blackCount, 1);
  });

  test('standDownMci deactivates incident', () async {
    await ctrl.declareMci(name: 'Temporary Surge');
    await Future.delayed(const Duration(milliseconds: 50));
    expect(ctrl.isMciActive, isTrue);

    await ctrl.standDownMci();
    await Future.delayed(const Duration(milliseconds: 50));

    expect(ctrl.isMciActive, isFalse);
    expect(ctrl.liveIncident.value, isNull);
  });
}
