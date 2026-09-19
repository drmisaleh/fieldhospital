import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_incident.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/dashboard/controllers/dashboard_controller.dart';
import 'package:icrc_fieldhospital/ui/features/mci/controllers/mci_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';

import 'mci_portal_view_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDatabaseService mockDb;
  late MciController mciCtrl;
  late DashboardController dashCtrl;
  late PatientController patientCtrl;

  setUp(() {
    Get.reset();
    final mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);
    mockDb = MockDatabaseService();
    Get.put<DatabaseService>(mockDb);
    Get.put<PatientRepository>(PatientRepository(mockDb));
    Get.put<PatientSessionRegistry>(PatientSessionRegistry());

    dashCtrl = Get.put<DashboardController>(DashboardController());
    patientCtrl = Get.put<PatientController>(PatientController(Get.find<PatientRepository>()));
    mciCtrl = Get.put<MciController>(
      MciController(db: mockDb, autoStartTimer: false),
    );
  });

  tearDown(() {
    mciCtrl.onClose();
    Get.reset();
  });

  test('Patients created via rapid intake are hidden from filteredPatients directory', () async {
    final normalPatient = Patient(
      id: 'p-normal-1',
      name: 'Amina Al-Mansoor',
      dateOfBirth: DateTime(1990, 5, 12),
      nationalId: 'NAT-9901',
      gender: Gender.female,
      phoneNumbers: const ['+9647501234567'],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      createdViaRapidIntake: false,
    );

    final rapidIntakePatient = Patient(
      id: 'p-mci-1',
      name: 'Unidentified MCI-18SEP-001',
      dateOfBirth: DateTime(1995, 1, 1),
      nationalId: '',
      gender: Gender.male,
      phoneNumbers: const [],
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      isUnidentified: true,
      createdViaRapidIntake: true,
      mciIncidentId: 'inc-123',
    );

    // Merge both into the controller's patient pool
    patientCtrl.patients.assignAll([normalPatient, rapidIntakePatient]);
    patientCtrl.searchQuery.value = '';

    // Trigger filter
    await patientCtrl.filterPatients();

    // Verify only the normal patient is in filteredPatients
    expect(patientCtrl.filteredPatients.length, equals(1));
    expect(patientCtrl.filteredPatients.first.id, equals('p-normal-1'));
    expect(patientCtrl.filteredPatients.first.name, equals('Amina Al-Mansoor'));

    // Verify rapid intake patient is NOT in filteredPatients
    expect(
      patientCtrl.filteredPatients.any((p) => p.id == 'p-mci-1'),
      isFalse,
    );
  });

  test('Encounters added while MCI is active are stamped with active mciIncidentId', () async {
    const activeMciId = 'mci-active-uuid-9999';
    mciCtrl.liveIncident.value = MciIncident(
      id: activeMciId,
      name: 'Highway Surge',
      incidentType: MciIncidentType.rta,
      tagPrefix: 'MCI-18SEP-',
      casualtySeq: 5,
      declaredAt: DateTime.now(),
      declaredById: 'staff-1',
      declaredBy: 'Staff',
    );

    final newEncounter = ClinicalService(
      id: 'enc-new-1',
      patientId: 'p-normal-1',
      type: ServiceType.er,
      timestamp: DateTime.now(),
      createdBy: 'Nurse 1',
    );

    expect(newEncounter.mciIncidentId, isNull);

    final addedId = await patientCtrl.addEncounter(newEncounter);
    expect(addedId, isNotEmpty);

    // Verify the added encounter in allEncounters has mciIncidentId set
    final recorded = patientCtrl.allEncounters.firstWhere((e) => e.id == addedId);
    expect(recorded.mciIncidentId, equals(activeMciId));
  });
}
