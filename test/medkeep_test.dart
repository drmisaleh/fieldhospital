import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:icrc_fieldhospital/data/models/patient.dart';
import 'package:icrc_fieldhospital/data/models/clinical_service.dart';
import 'package:icrc_fieldhospital/data/models/clinical_entry.dart';
import 'package:icrc_fieldhospital/data/models/surgical_record.dart';
import 'package:icrc_fieldhospital/data/models/user_profile.dart';
import 'package:icrc_fieldhospital/data/models/role_definition.dart';
import 'package:icrc_fieldhospital/data/services/auth_service.dart';
import 'package:icrc_fieldhospital/data/models/app_permissions.dart';
import 'package:icrc_fieldhospital/data/models/ward.dart';
import 'package:icrc_fieldhospital/data/models/operation_theater.dart';
import 'package:icrc_fieldhospital/data/models/anthropometric_measurement.dart';
import 'package:icrc_fieldhospital/data/repositories/patient_repository.dart';
import 'package:icrc_fieldhospital/data/services/database_service.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_controller.dart';
import 'package:icrc_fieldhospital/ui/features/patient/controllers/patient_session_registry.dart';

void main() {
  group('Patient Profile Model Tests', () {
    test('Patient.create works correctly', () {
      final patient = Patient.create(
        name: 'Fatima Al-Farsi',
        dateOfBirth: DateTime(1995, 9, 21),
        nationalId: 'NID-28475930',
        gender: Gender.female,
        phoneNumbers: ['+968-9123-4567'],
      );

      expect(patient.name, equals('Fatima Al-Farsi'));
    });

    test('Patient toMap/fromMap serialization maintains data integrity', () {
      final now = DateTime.now();
      final original = Patient(
        id: 'pat_test_1',
        name: 'John Doe',
        dateOfBirth: DateTime(1980, 1, 1),
        nationalId: 'NID-12345678',
        gender: Gender.male,
        phoneNumbers: ['+1-555-1234'],
        createdAt: now,
        updatedAt: now,
      );

      final map = original.toMap();
      final deserialized = Patient.fromMap(map, docId: 'pat_test_1');

      expect(deserialized.id, equals(original.id));
      expect(deserialized.name, equals(original.name));
      expect(deserialized.gender, equals(original.gender));
      expect(deserialized.phoneNumbers, equals(original.phoneNumbers));

      final originalWithBloodGroup = Patient(
        id: 'pat_test_2',
        name: 'Jane Doe',
        dateOfBirth: DateTime(1990, 5, 15),
        nationalId: 'NID-999',
        gender: Gender.female,
        phoneNumbers: ['+1-555-9999'],
        createdAt: now,
        updatedAt: now,
        bloodGroup: 'O, Rh +ve',
      );
      final mapWithBg = originalWithBloodGroup.toMap();
      final deserializedWithBg = Patient.fromMap(
        mapWithBg,
        docId: 'pat_test_2',
      );
      expect(deserializedWithBg.bloodGroup, equals('O, Rh +ve'));
    });
  });

  group('Top-Level Anthropometrics Collection Database Tests', () {
    test('MockDatabaseService CRUD operations on top-level Anthropometrics', () async {
      final db = MockDatabaseService();
      final initialAnth = await db.getAnthropometricsStream('pat_1').first;
      expect(initialAnth.length, equals(2));

      final newAnth = AnthropometricMeasurement(
        id: '',
        patientId: 'pat_1',
        timestamp: DateTime.now(),
        height: 180,
        weight: 80,
      );

      final docId = await db.addAnthropometricMeasurement(newAnth);
      expect(docId, isNotEmpty);

      final updatedAnth = await db.getAnthropometricsStream('pat_1').first;
      expect(updatedAnth.length, equals(3));
      expect(updatedAnth.any((a) => a.id == docId), isTrue);

      await db.deleteAnthropometricMeasurement(docId);
      final afterDeleteAnth = await db.getAnthropometricsStream('pat_1').first;
      expect(afterDeleteAnth.length, equals(2));
    });
  });

  group('Surgical Record & Workflow Tests', () {
    test('SurgicalRecord initialization sets initial status to Scheduled', () {
      final scheduledDate = DateTime.now().add(const Duration(days: 2));
      final now = DateTime.now();
      final record = SurgicalRecord(
        id: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1',
        status: SurgeryStatus.scheduled,
        surgeonName: 'Dr. Emily Watson',
        operationName: 'Laparoscopic Appendectomy',
        scheduledDateTime: scheduledDate,
        operatingRoom: 'OR-A',
        timestamp: now,
        providerName: 'Scheduler Staff',
      );

      expect(record.status, equals(SurgeryStatus.scheduled));
      expect(record.surgeonName, equals('Dr. Emily Watson'));
      expect(record.operationName, equals('Laparoscopic Appendectomy'));
      expect(record.operatingRoom, equals('OR-A'));
      expect(record.scheduledDateTime, equals(scheduledDate));

      // Post-op details should be empty/null initially
      expect(record.anesthesiologist, isNull);
      expect(record.anesthesiaType, isNull);
      expect(record.postOpDiagnosis, isNull);
      expect(record.procedureDescription, isNull);
      expect(record.surgicalNotes, isNull);
    });

    test(
      'SurgicalRecord copyWith applies surgical completion details correctly',
      () {
        final scheduledDate = DateTime.now().add(const Duration(days: 1));
        final now = DateTime.now();
        final record = SurgicalRecord(
          id: 'surg_1',
          patientId: 'pat_1',
          encounterId: 'enc_1',
          status: SurgeryStatus.scheduled,
          surgeonName: 'Dr. Emily Watson',
          operationName: 'Laparoscopic Appendectomy',
          scheduledDateTime: scheduledDate,
          operatingRoom: 'OR-A',
          timestamp: now,
          providerName: 'Scheduler Staff',
        );

        // Perform / Mark Done workflow updates details
        final completed = record.copyWith(
          status: SurgeryStatus.completed,
          anesthesiologist: 'Dr. Sarah Carter',
          anesthesiaType: 'General',
          postOpDiagnosis: 'Acute Gangrenous Appendicitis',
          procedureDescription: 'Laparoscopic removal of inflamed appendix.',
          surgicalNotes: 'Uncomplicated. Patient stable.',
        );

        expect(completed.status, equals(SurgeryStatus.completed));
        expect(completed.anesthesiologist, equals('Dr. Sarah Carter'));
        expect(completed.anesthesiaType, equals('General'));
        expect(
          completed.postOpDiagnosis,
          equals('Acute Gangrenous Appendicitis'),
        );
        expect(
          completed.procedureDescription,
          equals('Laparoscopic removal of inflamed appendix.'),
        );
        expect(
          completed.surgicalNotes,
          equals('Uncomplicated. Patient stable.'),
        );
      },
    );
  });

  group('Database & Controller Encounter Tests', () {
    test(
      'MockDatabaseService add, update, and delete encounter behaves correctly',
      () async {
        final db = MockDatabaseService();
        final encounter = ClinicalService(
          id: '',
          patientId: 'pat_test_temp_id',
          type: ServiceType.opd,
          timestamp: DateTime.now(),
          createdBy: 'Dr. Watson',
          clinicName: 'General OPD',
        );

        final docId = await db.addEncounter(encounter);
        expect(docId, isNotEmpty);

        // Verify added
        var streamList = await db.getEncountersStream('pat_test_temp_id').first;
        expect(streamList.length, equals(1));
        expect(streamList.first.clinicName, equals('General OPD'));

        // Update
        final updated = streamList.first.copyWith(
          clinicName: 'Specialized Cardiology',
        );
        await db.patchEncounter(updated.id, updated.changesFrom(streamList.first));
        streamList = await db.getEncountersStream('pat_test_temp_id').first;
        expect(streamList.first.clinicName, equals('Specialized Cardiology'));

        // Delete
        await db.deleteEncounter(docId);
        streamList = await db.getEncountersStream('pat_test_temp_id').first;
        expect(streamList.isEmpty, isTrue);
      },
    );

    test(
      'MockDatabaseService CRUD operations on top-level ClinicalEntry collection',
      () async {
        final db = MockDatabaseService();
        final encounter = ClinicalService(
          id: '',
          patientId: 'pat_entry_test',
          type: ServiceType.opd,
          timestamp: DateTime.now(),
          createdBy: 'Dr. Watson',
        );

        final encId = await db.addEncounter(encounter);
        expect(encId, isNotEmpty);

        final entry = ClinicalEntry(
          id: '',
          encounterId: encId,
          patientId: 'pat_entry_test',
          type: ClinicalEntryType.initialAssessment,
          authorId: 'doc_1',
          authorName: 'Dr. Watson',
          authorRole: 'Physician',
          createdAt: DateTime.now(),
          initialAssessment: InitialAssessmentData(
            chiefComplaint: 'Fever and Cough',
            hpi: 'Started 2 days ago',
            pastMedicalHistory: 'None',
            allergies: 'NKDA',
            currentMedications: 'None',
            physicalExam: PhysicalExamData(generalAppearance: 'Well-developed, alert'),
          ),
        );

        final entryId = await db.addClinicalEntry(entry);
        expect(entryId, isNotEmpty);

        // Stream clinical entries directly from top-level collection
        var entries = await db.getClinicalEntriesStream(encId).first;
        expect(entries.length, equals(1));
        expect(entries.first.initialAssessment?.chiefComplaint, equals('Fever and Cough'));

        // Update clinical entry
        final updatedEntry = entries.first.copyWith(
          initialAssessment: InitialAssessmentData(
            chiefComplaint: 'High Fever and Dry Cough',
            hpi: 'Worsened today',
            pastMedicalHistory: 'None',
            allergies: 'NKDA',
            currentMedications: 'None',
            physicalExam: PhysicalExamData(generalAppearance: 'Well-developed, alert'),
          ),
        );
        await db.updateClinicalEntry(updatedEntry);

        entries = await db.getClinicalEntriesStream(encId).first;
        expect(entries.first.initialAssessment?.chiefComplaint, equals('High Fever and Dry Cough'));

        // Delete clinical entry
        await db.deleteClinicalEntry(entryId);
        entries = await db.getClinicalEntriesStream(encId).first;
        expect(entries.isEmpty, isTrue);
      },
    );
  });

  group('Dynamic Role & Permission Tests', () {
    test('RoleDefinition correctly checks permissions and serialization', () {
      final docRole = RoleDefinition(
        id: 'doctor',
        name: 'Medical Doctor',
        description: 'General practitioner / clinician',
        permissions: [
          AppPermissions.createEncounter,
          AppPermissions.editEncounter,
          AppPermissions.createClinicalPlan,
        ],
        isSystem: true,
      );

      expect(docRole.hasPermission(AppPermissions.createEncounter), isTrue);
      expect(docRole.hasPermission(AppPermissions.manageUsers), isFalse);

      final map = docRole.toMap();
      final fromMap = RoleDefinition.fromMap(map);
      expect(fromMap.id, equals('doctor'));
      expect(fromMap.permissions, contains(AppPermissions.createClinicalPlan));
    });

    test('UserProfile role helpers work with dynamic roles', () {
      final doctorProfile = UserProfile(
        uid: 'u1',
        email: 'doc@field.org',
        name: 'Dr. Jane',
        role: 'doctor',
      );
      expect(doctorProfile.isDoctor, isTrue);
      expect(doctorProfile.isAdmin, isFalse);
      expect(doctorProfile.isNurse, isFalse);

      final nurseProfile = UserProfile(
        uid: 'u2',
        email: 'nurse@field.org',
        name: 'Nurse Bob',
        role: 'nurse',
      );
      expect(nurseProfile.isNurse, isTrue);
      expect(nurseProfile.isDoctor, isFalse);
    });

    test('a deactivated account cannot sign in', () async {
      final auth = MockAuthService();

      // mockStaff ships one disabled account (the lab technician). Before
      // session revocation was wired up, is_active was a cosmetic flag and this
      // login succeeded.
      await expectLater(
        auth.login('lab@icrc-hospital.org', 'pw'),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('disabled'),
          ),
        ),
      );

      // An active account is unaffected.
      final active = await auth.login('nurse@icrc-hospital.org', 'pw');
      expect(active.isActive, isTrue);
      expect(auth.currentUser?.uid, equals(active.uid));
    });

    test('role display names resolve through the live roles table', () {
      addTearDown(() => RoleDisplay.resolver = null);

      // No resolver registered (no session yet): degrade to capitalising the
      // id rather than inventing a name from a hardcoded list.
      RoleDisplay.resolver = null;
      expect('doctor'.displayName, equals('Doctor'));
      expect('triageOfficer'.displayName, equals('TriageOfficer'));
      expect(''.displayName, equals(''));

      // Once AuthController publishes the roles cache, names come from it —
      // including custom roles an admin created, which no static list knows.
      RoleDisplay.resolver = (id) => const {
            'doctor': 'Medical Doctor',
            'nurse': 'Clinical Nurse',
            'triageOfficer': 'Triage Officer',
          }[id];
      expect('doctor'.displayName, equals('Medical Doctor'));
      expect('nurse'.displayName, equals('Clinical Nurse'));
      expect('triageOfficer'.displayName, equals('Triage Officer'));
      // Unknown to the table -> fallback, not a crash.
      expect('pharmacist'.displayName, equals('Pharmacist'));
    });
  });

  group('Database & Controller Ward Tests', () {
    test(
      'MockDatabaseService CRUD operations on Wards behave correctly',
      () async {
        final db = MockDatabaseService();
        final list = await db.getWardsStream().first;
        expect(
          list.length,
          equals(3),
        ); // male, female, pediatric ICU pre-populated

        final newWard = Ward(
          id: '',
          name: 'Isolation Ward',
          code: 'ISO',
          capacity: 10,
          createdAt: DateTime.now(),
        );

        final docId = await db.addWard(newWard);
        expect(docId, isNotEmpty);

        var updatedList = await db.getWardsStream().first;
        expect(updatedList.length, equals(4));
        expect(updatedList.any((w) => w.code == 'ISO'), isTrue);

        final addedWard = updatedList.firstWhere((w) => w.id == docId);
        final edited = addedWard.copyWith(
          name: 'Updated Isolation Ward',
          capacity: 12,
        );
        await db.updateWard(edited);

        var afterEditList = await db.getWardsStream().first;
        final editedWard = afterEditList.firstWhere((w) => w.id == docId);
        expect(editedWard.name, equals('Updated Isolation Ward'));
        expect(editedWard.capacity, equals(12));

        await db.deleteWard(docId);
        var afterDeleteList = await db.getWardsStream().first;
        final deletedWard = afterDeleteList.firstWhere((w) => w.id == docId);
        expect(deletedWard.isActive, isFalse);
        expect(deletedWard.history.any((h) => h.action == 'archive'), isTrue);
      },
    );
  });

  group('Database & Controller Operation Theater Tests', () {
    test(
      'MockDatabaseService CRUD operations on Operation Theaters behave correctly',
      () async {
        final db = MockDatabaseService();
        final list = await db.getOTsStream().first;
        expect(list.length, equals(2)); // prepopulated: OT 1 & OT 2

        final newOT = OperationTheater(
          id: '',
          name: 'Main Cardiac OT',
          code: 'COT',
          createdAt: DateTime.now(),
        );

        final docId = await db.addOT(newOT);
        expect(docId, isNotEmpty);

        var updatedList = await db.getOTsStream().first;
        expect(updatedList.length, equals(3));
        expect(updatedList.any((o) => o.code == 'COT'), isTrue);

        final addedOT = updatedList.firstWhere((o) => o.id == docId);
        final edited = addedOT.copyWith(name: 'Updated Cardiac OT');
        await db.updateOT(edited);

        var afterEditList = await db.getOTsStream().first;
        final editedOT = afterEditList.firstWhere((o) => o.id == docId);
        expect(editedOT.name, equals('Updated Cardiac OT'));

        await db.deleteOT(docId);
        var afterDeleteList = await db.getOTsStream().first;
        final deletedOT = afterDeleteList.firstWhere((o) => o.id == docId);
        expect(deletedOT.isActive, isFalse);
        expect(deletedOT.history.any((h) => h.action == 'archive'), isTrue);
      },
    );
  });

  group('ICRC ID Verification Tests', () {
    test(
      'ClinicalService correctly handles, copyWiths, and toMap/fromMap serializes icrcId',
      () {
        final encounter = ClinicalService(
          id: 'enc_1',
          patientId: 'pat_1',
          type: ServiceType.opd,
          timestamp: DateTime.now(),
          createdBy: 'Dr. Watson',
          icrcId: '14.07.26.0001',
        );

        expect(encounter.icrcId, equals('14.07.26.0001'));

        final copied = encounter.copyWith(icrcId: '14.07.26.1000');
        expect(copied.icrcId, equals('14.07.26.1000'));

        final map = copied.toMap();
        expect(map['icrcId'], equals('14.07.26.1000'));

        final deserialized = ClinicalService.fromMap(map);
        expect(deserialized.icrcId, equals('14.07.26.1000'));
      },
    );

    test('ICRC ID sequence formatting supports 3-digit default starting from 001 and exceeding 999', () {
      String formatIcrcSeq(DateTime date, String inputVal) {
        final day = date.day.toString().padLeft(2, '0');
        final month = date.month.toString().padLeft(2, '0');
        final year = (date.year % 100).toString().padLeft(2, '0');
        final numVal = int.tryParse(inputVal.trim());
        final formattedSeq = numVal != null ? numVal.toString().padLeft(3, '0') : inputVal.trim();
        return '$day.$month.$year.$formattedSeq';
      }

      final date = DateTime(2026, 7, 31);
      expect(formatIcrcSeq(date, '1'), equals('31.07.26.001'));
      expect(formatIcrcSeq(date, '99'), equals('31.07.26.099'));
      expect(formatIcrcSeq(date, '999'), equals('31.07.26.999'));
      expect(formatIcrcSeq(date, '1000'), equals('31.07.26.1000'));
      expect(formatIcrcSeq(date, '10524'), equals('31.07.26.10524'));
    });

    test('Auto-increment logic correctly computes max sequence + 1 for each date', () {
      final date = DateTime(2026, 7, 31);
      final encounters = [
        ClinicalService(
          id: '1',
          patientId: 'p1',
          type: ServiceType.er,
          timestamp: date,
          createdBy: 'u1',
          icrcId: '31.07.26.001',
        ),
        ClinicalService(
          id: '2',
          patientId: 'p2',
          type: ServiceType.er,
          timestamp: date,
          createdBy: 'u1',
          icrcId: '31.07.26.002',
        ),
        ClinicalService(
          id: '3',
          patientId: 'p3',
          type: ServiceType.er,
          timestamp: date,
          createdBy: 'u1',
          icrcId: '31.07.26.004',
        ),
      ];

      final day = date.day.toString().padLeft(2, '0');
      final month = date.month.toString().padLeft(2, '0');
      final year = (date.year % 100).toString().padLeft(2, '0');
      final datePrefix = '$day.$month.$year.';

      int maxSeq = 0;
      for (final enc in encounters) {
        final icrc = enc.icrcId;
        if (icrc != null && icrc.isNotEmpty && icrc.startsWith(datePrefix)) {
          final parts = icrc.split('.');
          final seqNum = int.tryParse(parts.last);
          if (seqNum != null && seqNum > maxSeq) {
            maxSeq = seqNum;
          }
        }
      }

      final nextSeq = (maxSeq + 1).toString().padLeft(3, '0');
      expect(nextSeq, equals('005'));
    });
  });

  group('PatientController State Synchronization Tests', () {
    test('registerPatient immediately updates patients list and filteredPatients', () async {
      final db = MockDatabaseService();
      final repo = PatientRepository(db);
      final controller = PatientController(repo);
      controller.onInit();

      final patient = await controller.registerPatient(
        name: 'Amina Al-Nuaimi',
        dateOfBirth: DateTime(1998, 4, 12),
        nationalId: 'NID-998877',
        gender: Gender.female,
        phoneNumbers: ['+968-9999-8888'],
        bloodGroup: 'A +ve',
      );

      expect(patient, isNotNull);
      expect(controller.patients.any((p) => p.name == 'Amina Al-Nuaimi'), isTrue);
      expect(controller.filteredPatients.any((p) => p.name == 'Amina Al-Nuaimi'), isTrue);
      // Registration deliberately no longer selects the patient: selection
      // follows the router location, and writing it here would land in
      // whichever chart is focused. See docs/patient-tabs-design.md.
    });

    test('addEncounter immediately updates allEncounters and the focused chart', () async {
      final db = MockDatabaseService();
      final repo = PatientRepository(db);
      // The `selected*` members are shims onto the focused chart's session, so
      // this test needs a registry to focus one.
      Get.put<PatientRepository>(repo);
      final registry = Get.put(PatientSessionRegistry());
      addTearDown(Get.reset);
      final controller = PatientController(repo);
      Get.put<PatientController>(controller);
      controller.onInit();

      final patient = await controller.registerPatient(
        name: 'Said Al-Habsi',
        dateOfBirth: DateTime(1990, 1, 1),
        nationalId: 'NID-112233',
        gender: Gender.male,
        phoneNumbers: ['+968-1111-2222'],
      );

      expect(patient, isNotNull);
      registry.focus(patient!.id);
      expect(controller.selectedPatient.value?.id, equals(patient.id));

      final enc = ClinicalService(
        id: '',
        patientId: patient.id,
        type: ServiceType.er,
        timestamp: DateTime.now(),
        createdBy: 'doc_1',
      );

      final encId = await controller.addEncounter(enc);
      expect(encId, isNotEmpty);
      expect(controller.allEncounters.any((e) => e.id == encId), isTrue);
      expect(controller.selectedPatientEncounters.any((e) => e.id == encId), isTrue);

      // An encounter opened in error is closed and kept, never deleted.
      await controller.patientRepo.markEncounterOpenedInError(encId, 'Wrong patient');
      final closed = (await db.getEncountersStream(patient.id).first)
          .firstWhere((e) => e.id == encId);
      expect(closed.cancelledAt, isNotNull);
      expect(closed.cancelReason, 'Wrong patient');
      expect(closed.isOpen, isFalse);
    });
  });
}
