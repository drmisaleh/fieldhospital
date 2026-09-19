import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/mci_intake.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';

void main() {
  late MockDatabaseService mockDb;

  setUp(() {
    mockDb = MockDatabaseService();
  });

  test('MciIntakeDraft computes effective age from age band', () {
    const infant = MciIntakeDraft(ageBand: MciAgeBand.infant);
    expect(infant.effectiveAge, 0);

    const child = MciIntakeDraft(ageBand: MciAgeBand.child);
    expect(child.effectiveAge, 6);

    const adult = MciIntakeDraft(ageBand: MciAgeBand.adult);
    expect(adult.effectiveAge, 30);

    const explicit = MciIntakeDraft(
      ageBand: MciAgeBand.adult,
      explicitAge: 42,
    );
    expect(explicit.effectiveAge, 42);
  });

  test('AnatomicalInjury formats summary cleanly', () {
    const draft = MciIntakeDraft(
      injuries: [
        AnatomicalInjury(
          bodyRegion: 'Right Thigh',
          finding: 'Tourniquet Applied',
        ),
        AnatomicalInjury(
          bodyRegion: 'Chest',
          isPosterior: true,
          finding: 'Penetrating Fragment',
        ),
      ],
    );

    expect(
      draft.injuriesSummary,
      'Right Thigh: Tourniquet Applied; Chest (Back): Penetrating Fragment',
    );
  });

  test('rapidIntake creates patient, encounter and vitals atomically', () async {
    final incidentId = await mockDb.declareMciIncident(name: 'Mass Trauma Surge');

    const draft = MciIntakeDraft(
      gender: Gender.male,
      ageBand: MciAgeBand.adult,
      explicitAge: 35,
      unidentifiedLabel: 'Blue coveralls, unresponsive',
      triageLevel: ErTriageLevel.immediate,
      chiefComplaint: 'Blast injury',
      systolic: 90,
      diastolic: 60,
      heartRate: 125,
      respiratoryRate: 28,
      spo2: 92,
      consciousLevel: 'Voice',
      injuries: [
        AnatomicalInjury(bodyRegion: 'Right Leg', finding: 'Tourniquet Applied'),
      ],
    );

    final result = await mockDb.rapidIntake(draft);

    expect(result.patientId, isNotEmpty);
    expect(result.encounterId, isNotEmpty);
    expect(result.casualtyTag, isNotEmpty);
    expect(result.casualtyTag, startsWith('MCI-'));

    // Check Patient created
    final patients = await mockDb.getPatientsOnce();
    final patient = patients.firstWhere((p) => p.id == result.patientId);
    expect(patient.isUnidentified, isTrue);
    expect(patient.dobIsEstimated, isTrue);
    expect(patient.unidentifiedLabel, 'Blue coveralls, unresponsive');
    expect(patient.gender, Gender.male);
    expect(patient.age, 35);

    // Check Encounter created
    final encounters = await mockDb.getAllEncountersStream().first;
    final encounter = encounters.firstWhere((e) => e.id == result.encounterId);
    expect(encounter.triageLevel, ErTriageLevel.immediate);
    expect(encounter.casualtyTag, result.casualtyTag);
    expect(encounter.mciIncidentId, incidentId);
    // Injuries live in their own column; referralSource carries only the
    // chief complaint, and is no longer clobbered by the injury text.
    expect(encounter.referralSource, 'Blast injury');
    expect(encounter.anatomicalInjuries, const [
      AnatomicalInjury(bodyRegion: 'Right Leg', finding: 'Tourniquet Applied'),
    ]);
    expect(encounter.createdBy, 'Triage Staff');
  });

  test('rapidIntake sets createdBy to authenticated user UUID when user is logged in', () async {
    final mockAuth = MockAuthService();
    Get.put<AuthService>(mockAuth);

    final result = await mockDb.rapidIntake(const MciIntakeDraft(
      gender: Gender.female,
      triageLevel: ErTriageLevel.urgent,
    ));

    final encounters = await mockDb.getAllEncountersStream().first;
    final encounter = encounters.firstWhere((e) => e.id == result.encounterId);
    expect(encounter.createdBy, mockAuth.currentUser?.uid);
    expect(encounter.createdBy, isNotEmpty);

    Get.delete<AuthService>();
  });
}
