import 'dart:async';
import '../../app/utils/isolate_helper.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:get/get.dart';
import 'auth_service.dart';
import '../models/patient.dart';
import '../models/clinical_service.dart';
import '../models/ward.dart';
import '../models/operation_theater.dart';
import '../models/anthropometric_measurement.dart';
import '../models/outpatient_clinic.dart';
import '../models/clinical_entry.dart';
import '../models/diagnosis_model.dart' hide DiagnosisPriority;
import '../models/clinical_plan_model.dart';
import '../models/clinical_action_models.dart';
import '../models/fluid_record.dart';
import 'medication_scheduler_service.dart';


abstract class DatabaseService {
  Stream<List<Patient>> getPatientsStream();
  Future<List<Patient>> getPatientsOnce();
  Future<String> addPatient(Patient patient);
  Future<void> updatePatient(Patient patient);

  Stream<List<ClinicalService>> getEncountersStream(String patientId);
  Future<String> addEncounter(ClinicalService encounter);
  Future<void> updateEncounter(ClinicalService encounter);
  Future<void> deleteEncounter(String encounterId);

  Stream<List<ClinicalEntry>> getClinicalEntriesStream(String encounterId);
  Future<String> addClinicalEntry(ClinicalEntry entry);
  Future<void> updateClinicalEntry(ClinicalEntry entry);
  Future<void> deleteClinicalEntry(String entryId);

  // Vitals
  Stream<List<VitalEntry>> getVitalsForEncounterStream(String encounterId);
  Stream<List<VitalEntry>> getVitalsForPatientStream(String patientId);
  Stream<List<VitalEntry>> getAllVitalsStream();
  Future<String> addVitalEntry(VitalEntry entry);
  Future<void> updateVitalEntry(VitalEntry entry);
  Future<void> deleteVitalEntry(String vitalId);

  Stream<List<SurgeryActionOrder>> getSurgicalQueueStream();
  Stream<List<SurgeryActionOrder>> getSurgicalRecordsForEncounter(
    String encounterId,
  );
  Future<String> addSurgicalRecord(SurgeryActionOrder record);
  Future<void> updateSurgicalRecord(SurgeryActionOrder record);
  Future<void> updateSurgeryAnesthesia(String surgeryId, AnesthesiaRecord record);
  Future<void> updateSurgeryNursing(String surgeryId, NursingRecord record);
  Future<void> updateSurgeryOpReport(String surgeryId, OperativeReport report);
  Future<void> deleteSurgicalRecord(String recordId);
  Stream<List<ClinicalService>> getAllEncountersStream();

  Stream<List<Ward>> getWardsStream();
  Future<String> addWard(Ward ward);
  Future<void> updateWard(Ward ward);
  Future<void> deleteWard(String wardId);

  Stream<List<OperationTheater>> getOTsStream();
  Future<String> addOT(OperationTheater ot);
  Future<void> updateOT(OperationTheater ot);
  Future<void> deleteOT(String otId);

  Stream<List<OutpatientClinic>> getOutpatientClinicsStream();
  Future<String> addOutpatientClinic(OutpatientClinic clinic);
  Future<void> updateOutpatientClinic(OutpatientClinic clinic);
  Future<void> deleteOutpatientClinic(String clinicId);

  Stream<List<AnthropometricMeasurement>> getAnthropometricsStream(
    String patientId,
  );
  Stream<List<AnthropometricMeasurement>> getEncounterAnthropometricsStream(
    String encounterId,
  );
  Stream<List<AnthropometricMeasurement>> getAllAnthropometricsStream();
  Future<String> addAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  );
  Future<void> updateAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  );
  Future<void> deleteAnthropometricMeasurement(String id);

  // Lab Requests
  Stream<List<LabActionOrder>> getAllLabRequestsStream();
  Stream<List<LabActionOrder>> getLabRequestsForEncounterStream(String encounterId);
  Stream<List<LabActionOrder>> getLabRequestsForPatientStream(String patientId);
  Future<String> addLabRequest(LabActionOrder request);
  Future<void> updateLabRequest(LabActionOrder request);
  Future<void> deleteLabRequest(String requestId);

  // Radiology Requests
  Stream<List<RadiologyActionOrder>> getAllRadiologyRequestsStream();
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForEncounterStream(
    String encounterId,
  );
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForPatientStream(
    String patientId,
  );
  Future<String> addRadiologyRequest(RadiologyActionOrder request);
  Future<void> updateRadiologyRequest(RadiologyActionOrder request);
  Future<void> deleteRadiologyRequest(String requestId);

  // Diagnosis Module
  Stream<List<DiagnosisModel>> getDiagnosesForEncounterStream(
    String encounterId,
  );
  Stream<List<DiagnosisModel>> getDiagnosesForPatientStream(String patientId);
  Stream<List<DiagnosisModel>> getChronicProblemsForPatientStream(
    String patientId,
  );
  Future<DiagnosisModel?> getDiagnosisById(String id);
  Future<String> addDiagnosis(DiagnosisModel diagnosis);
  Future<void> updateDiagnosis(DiagnosisModel diagnosis);
  Future<void> updateDiagnosisLifecycle(
    String diagnosisId, {
    DiagnosisStage? stage,
    DiagnosisClinicalStatus? status,
    required String userId,
    required String userName,
    String? userRole,
    String? note,
  });
  Future<void> attachChronicProblemToEncounter(
    String diagnosisId,
    String encounterId,
    String userId,
    String userName,
  );
  Future<void> convertEncounterToChronicProblem(
    String diagnosisId,
    String userId,
    String userName,
  );
  Future<void> linkActivityToDiagnosis(
    String diagnosisId,
    String activityType,
    String activityId,
  );
  Future<void> deleteDiagnosis(String id);

  // Clinical Plans & Actions
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId);
  Stream<List<ClinicalPlan>> getPlansForPatientStream(String patientId);
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  });
  Future<void> updateClinicalPlan(ClinicalPlan plan);
  Future<void> deleteClinicalPlan(String planId);
  Future<String> ensureActivePlanForEncounter({
    required String patientId,
    required String encounterId,
    String? clinicianName,
  });
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId);
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId);
  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId);
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
  });

  // Medication Orders & MAR Architecture
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(String encounterId);
  Future<List<MedicationOrder>> getMedicationOrdersForEncounterOnce(String encounterId);
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(String patientId);

  Future<String> createMedicationOrder(MedicationOrder order);
  Future<void> updateMedicationOrder(MedicationOrder order);
  /// Applies a narrow, field-level infusion-state transition, guarded by
  /// re-reading the order's current status immediately before writing —
  /// throws [StateError] if it isn't one of [requiredCurrentStatuses] (pass
  /// an empty list to skip the guard). Used instead of a whole-document
  /// [updateMedicationOrder] overwrite so a stale in-memory order can't
  /// silently clobber a concurrent status change, and so unrelated order
  /// fields (dose, instructions, etc.) are never touched by an infusion
  /// lifecycle action.
  Future<void> updateInfusionOrderState({
    required String orderId,
    required List<MedicationOrderStatus> requiredCurrentStatuses,
    required Map<String, dynamic> fields,
  });
  Future<void> updateMedicationOrderStatus(
    String orderId,
    MedicationOrderStatus status, {
    String? clinicianName,
    String? reason,
    // When provided, also reassigns the order's planId — used when a
    // hold/resume/stop action is staged under a different (newer) plan than
    // the one that originally started the order, so it becomes visible
    // under that plan's action list (getActionsForPlanStream queries
    // medication_orders by planId).
    String? planId,
  });
  Future<String> modifyMedicationOrder({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
  });
  /// Atomically discontinues [originalOrderId], cancels its future scheduled
  /// occurrences, creates the new regimen version, seeds its occurrences,
  /// and writes the ADJUST audit log entry — all in a single Firestore
  /// batch, so a mid-sequence failure can never leave the patient with no
  /// active order for the drug (the old order discontinued but the new one
  /// never created, or vice versa).
  Future<String> modifyMedicationOrderAtomic({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
    required String adjustmentReason,
    Map<String, Map<String, String>>? changes,
  });
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncounterStream(String encounterId);
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForPatientStream(String patientId);
  Future<String> recordMedicationAdministration(MedicationAdministrationRecord record);
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncounterStream(String encounterId);
  Future<void> saveDoseOccurrences(List<DoseOccurrence> occurrences);
  Future<void> amendMedicationAdministration(
    String adminId, {
    required String newStatus,
    required String reason,
    required String clinicianName,
  });
  Future<String> logMedicationOrderAction(MedicationOrderActionLog actionLog);
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsStream(String medicationOrderId);


  // Fluid Balance Records
  Stream<List<FluidRecord>> getFluidRecordsForEncounterStream(String encounterId);
  Future<String> addFluidRecord(FluidRecord record);
  Future<void> updateFluidRecord(FluidRecord record);
  Future<void> deleteFluidRecord(String id);
}

class FirebaseDatabaseService implements DatabaseService {
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  @override
  Stream<List<Patient>> getPatientsStream() {
    return _db
        .collection('patients')
        .orderBy('updatedAt', descending: true)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(
            () =>
                rawDocs.map((e) => Patient.fromMap(e.$1, docId: e.$2)).toList(),
          );
        });
  }

  @override
  Future<List<Patient>> getPatientsOnce() async {
    final snapshot = await _db.collection('patients').orderBy('name').get();
    final rawDocs = snapshot.docs.map((doc) => (doc.data(), doc.id)).toList();
    return runOffThread(
      () => rawDocs.map((e) => Patient.fromMap(e.$1, docId: e.$2)).toList(),
    );
  }

  @override
  Future<String> addPatient(Patient patient) async {
    final docRef = _db.collection('patients').doc();
    final patientWithId = patient.copyWith(id: docRef.id);
    await docRef.set(patientWithId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updatePatient(Patient patient) async {
    await _db.collection('patients').doc(patient.id).update(patient.toMap());
  }

  @override
  Stream<List<ClinicalService>> getEncountersStream(String patientId) {
    return _db
        .collection('encounters')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((doc) => ClinicalService.fromMap(doc.$1, docId: doc.$2))
                .toList();
            list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
            return list;
          });
        });
  }

  @override
  Future<String> addEncounter(ClinicalService encounter) async {
    final docRef = _db.collection('encounters').doc();
    final encounterWithId = encounter.copyWith(id: docRef.id);
    await docRef.set(encounterWithId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateEncounter(ClinicalService encounter) async {
    await _db
        .collection('encounters')
        .doc(encounter.id)
        .update(encounter.toMap());
  }

  @override
  Future<void> deleteEncounter(String encounterId) async {
    await _db.collection('encounters').doc(encounterId).delete();
  }

  @override
  Stream<List<ClinicalEntry>> getClinicalEntriesStream(String encounterId) {
    return _db
        .collection('clinical_entries')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((doc) => ClinicalEntry.fromMap(doc.$1, docId: doc.$2))
                .toList();
            list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
            return list;
          });
        });
  }

  @override
  Future<String> addClinicalEntry(ClinicalEntry entry) async {
    final docRef = _db.collection('clinical_entries').doc();
    final entryWithId = entry.copyWith(id: docRef.id);
    await docRef.set(entryWithId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    final docRef = _db.collection('clinical_entries').doc(entry.id);
    final docSnap = await docRef.get();
    if (docSnap.exists && docSnap.data() != null) {
      final existing = ClinicalEntry.fromMap(
        docSnap.data()!,
        docId: docSnap.id,
      );
      final historySnapshot = existing.copyWith(editHistory: []);
      final updatedHistory = [...existing.editHistory, historySnapshot];

      final newVersionEntry = entry.copyWith(
        version: existing.version + 1,
        previousVersionId: existing.id,
        updatedAt: DateTime.now(),
        editHistory: updatedHistory,
      );
      await docRef.update(newVersionEntry.toMap());
    } else {
      await docRef.set(entry.toMap());
    }
  }

  @override
  Future<void> deleteClinicalEntry(String entryId) async {
    await _db.collection('clinical_entries').doc(entryId).delete();
  }

  @override
  Stream<List<VitalEntry>> getVitalsForEncounterStream(String encounterId) {
    return _db
        .collection('vitals')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((doc) => VitalEntry.fromMap(doc.$1, docId: doc.$2))
                .toList();
            list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
            return list;
          });
        });
  }

  @override
  Stream<List<VitalEntry>> getVitalsForPatientStream(String patientId) {
    return _db
        .collection('vitals')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((doc) => VitalEntry.fromMap(doc.$1, docId: doc.$2))
                .toList();
            list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
            return list;
          });
        });
  }

  @override
  Stream<List<VitalEntry>> getAllVitalsStream() {
    return _db.collection('vitals').snapshots().asyncMap((snapshot) async {
      final rawDocs = snapshot.docs.map((doc) => (doc.data(), doc.id)).toList();
      return runOffThread(() {
        final list = rawDocs
            .map((doc) => VitalEntry.fromMap(doc.$1, docId: doc.$2))
            .toList();
        list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return list;
      });
    });
  }

  @override
  Future<String> addVitalEntry(VitalEntry entry) async {
    final docRef = _db.collection('vitals').doc();
    final itemWithId = entry.copyWith(id: docRef.id);
    await docRef.set(itemWithId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateVitalEntry(VitalEntry entry) async {
    final docRef = _db.collection('vitals').doc(entry.id);
    await docRef.update(entry.copyWith(updatedAt: DateTime.now()).toMap());
  }

  @override
  Future<void> deleteVitalEntry(String vitalId) async {
    await _db.collection('vitals').doc(vitalId).delete();
  }

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalQueueStream() {
    return _db.collection('surgery_requests').snapshots().asyncMap((
      snapshot,
    ) async {
      final rawDocs = snapshot.docs.map((doc) => (doc.data(), doc.id)).toList();
      return runOffThread(() {
        final list = rawDocs
            .map((doc) => SurgeryActionOrder.fromMap(doc.$1, docId: doc.$2))
            .toList();
        list.sort((a, b) => b.scheduledDateTime.compareTo(a.scheduledDateTime));
        return list;
      });
    });
  }

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalRecordsForEncounter(
    String encounterId,
  ) {
    return _db
        .collection('surgery_requests')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(
            () => rawDocs
                .map((doc) => SurgeryActionOrder.fromMap(doc.$1, docId: doc.$2))
                .toList(),
          );
        });
  }

  @override
  Future<String> addSurgicalRecord(SurgeryActionOrder record) async {
    final docRef = _db.collection('surgery_requests').doc();
    final recordMap = record.toMap();
    recordMap['id'] = docRef.id;
    await docRef.set(recordMap);
    return docRef.id;
  }

  @override
  Future<void> updateSurgicalRecord(SurgeryActionOrder record) async {
    await _db
        .collection('surgery_requests')
        .doc(record.id)
        .update(record.toMap());
  }

  @override
  Future<void> updateSurgeryAnesthesia(
    String surgeryId,
    AnesthesiaRecord record,
  ) async {
    await _db.collection('surgery_requests').doc(surgeryId).update({
      'anesthesiaRecord': record.toMap(),
      'anesthesiaDoctor': record.providerName,
      'anesthesiaTechnician': record.technicianName,
      'anesthesiaType': record.anesthesiaType,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> updateSurgeryNursing(
    String surgeryId,
    NursingRecord record,
  ) async {
    await _db.collection('surgery_requests').doc(surgeryId).update({
      'nursingRecord': record.toMap(),
      'scrubNurse': record.scrubNurse,
      'circulatingNurse': record.circulatingNurse,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> updateSurgeryOpReport(
    String surgeryId,
    OperativeReport report,
  ) async {
    await _db.collection('surgery_requests').doc(surgeryId).update({
      'operativeReport': report.toMap(),
      'operatingSurgeon': report.primarySurgeon,
      'assistantSurgeon': report.assistantSurgeon,
      'preOpDiagnosis': report.preOpDiagnosis,
      'postOpDiagnosis': report.postOpDiagnosis,
      'patientPosition': report.patientPosition,
      'procedureDescription': report.procedureDescription,
      'findings': report.findings,
      'postOpPlan': report.postOpPlan,
      'surgicalNotes': report.surgicalNotes,
      'updatedAt': DateTime.now().toIso8601String(),
    });
  }

  @override
  Future<void> deleteSurgicalRecord(String recordId) async {
    await _db.collection('surgery_requests').doc(recordId).delete();
  }

  @override
  Stream<List<ClinicalService>> getAllEncountersStream() {
    return _db.collection('encounters').snapshots().asyncMap((snapshot) async {
      final rawDocs = snapshot.docs.map((doc) => (doc.data(), doc.id)).toList();
      return runOffThread(
        () => rawDocs
            .map((doc) => ClinicalService.fromMap(doc.$1, docId: doc.$2))
            .toList(),
      );
    });
  }

  @override
  Stream<List<Ward>> getWardsStream() {
    return _db
        .collection('wards')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(
            () => rawDocs
                .map((doc) => Ward.fromMap(doc.$1, docId: doc.$2))
                .toList(),
          );
        });
  }

  @override
  Future<String> addWard(Ward ward) async {
    final docRef = _db.collection('wards').doc();
    final wardWithId = ward.copyWith(id: docRef.id);
    await docRef.set(wardWithId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateWard(Ward ward) async {
    await _db.collection('wards').doc(ward.id).update(ward.toMap());
  }

  @override
  Future<void> deleteWard(String wardId) async {
    await _db.collection('wards').doc(wardId).delete();
  }

  @override
  Stream<List<OperationTheater>> getOTsStream() {
    return _db
        .collection('operation_theaters')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(
            () => rawDocs
                .map((doc) => OperationTheater.fromMap(doc.$1, docId: doc.$2))
                .toList(),
          );
        });
  }

  @override
  Future<String> addOT(OperationTheater ot) async {
    final docRef = _db.collection('operation_theaters').doc();
    final otWithId = ot.copyWith(id: docRef.id);
    await docRef.set(otWithId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateOT(OperationTheater ot) async {
    await _db.collection('operation_theaters').doc(ot.id).update(ot.toMap());
  }

  @override
  Future<void> deleteOT(String otId) async {
    await _db.collection('operation_theaters').doc(otId).delete();
  }

  @override
  Stream<List<AnthropometricMeasurement>> getAnthropometricsStream(
    String patientId,
  ) {
    return _db
        .collection('anthropometrics')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map(
                  (doc) =>
                      AnthropometricMeasurement.fromMap(doc.$1, docId: doc.$2),
                )
                .toList();
            list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
            return list;
          });
        });
  }

  @override
  Stream<List<AnthropometricMeasurement>> getEncounterAnthropometricsStream(
    String encounterId,
  ) {
    return _db
        .collection('anthropometrics')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map(
                  (doc) =>
                      AnthropometricMeasurement.fromMap(doc.$1, docId: doc.$2),
                )
                .toList();
            list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
            return list;
          });
        });
  }

  @override
  Stream<List<AnthropometricMeasurement>> getAllAnthropometricsStream() {
    return _db.collection('anthropometrics').snapshots().asyncMap((
      snapshot,
    ) async {
      final rawDocs = snapshot.docs.map((doc) => (doc.data(), doc.id)).toList();
      return runOffThread(() {
        final list = rawDocs
            .map(
              (doc) => AnthropometricMeasurement.fromMap(doc.$1, docId: doc.$2),
            )
            .toList();
        list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
        return list;
      });
    });
  }

  @override
  Future<String> addAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  ) async {
    final docRef = _db.collection('anthropometrics').doc();
    final itemWithId = measurement.copyWith(id: docRef.id);
    await docRef.set(itemWithId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  ) async {
    await _db
        .collection('anthropometrics')
        .doc(measurement.id)
        .update(measurement.toMap());
  }

  @override
  Future<void> deleteAnthropometricMeasurement(String id) async {
    await _db.collection('anthropometrics').doc(id).delete();
  }

  @override
  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() {
    return _db
        .collection('outpatient_clinics')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(
            () => rawDocs
                .map((doc) => OutpatientClinic.fromMap(doc.$1, docId: doc.$2))
                .toList(),
          );
        });
  }

  @override
  Future<String> addOutpatientClinic(OutpatientClinic clinic) async {
    final docRef = _db.collection('outpatient_clinics').doc();
    final itemWithId = clinic.copyWith(id: docRef.id);
    await docRef.set(itemWithId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateOutpatientClinic(OutpatientClinic clinic) async {
    await _db
        .collection('outpatient_clinics')
        .doc(clinic.id)
        .update(clinic.toMap());
  }

  @override
  Future<void> deleteOutpatientClinic(String clinicId) async {
    await _db.collection('outpatient_clinics').doc(clinicId).delete();
  }

  // Lab Requests
  @override
  Stream<List<LabActionOrder>> getAllLabRequestsStream() {
    return _db.collection('laboratory_requests').snapshots().asyncMap((
      snapshot,
    ) async {
      final rawDocs = snapshot.docs.map((doc) => (doc.data(), doc.id)).toList();
      return runOffThread(() {
        final list = rawDocs
            .map((doc) => LabActionOrder.fromMap(doc.$1, docId: doc.$2))
            .toList();
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      });
    });
  }

  @override
  Stream<List<LabActionOrder>> getLabRequestsForEncounterStream(
    String encounterId,
  ) {
    return _db
        .collection('laboratory_requests')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((doc) => LabActionOrder.fromMap(doc.$1, docId: doc.$2))
                .toList();
            list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            return list;
          });
        });
  }

  @override
  Stream<List<LabActionOrder>> getLabRequestsForPatientStream(String patientId) {
    return _db
        .collection('laboratory_requests')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((doc) => LabActionOrder.fromMap(doc.$1, docId: doc.$2))
                .toList();
            list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            return list;
          });
        });
  }

  @override
  Future<String> addLabRequest(LabActionOrder request) async {
    final docRef = _db.collection('laboratory_requests').doc();
    final map = request.toMap();
    map['id'] = docRef.id;
    await docRef.set(map);
    return docRef.id;
  }

  @override
  Future<void> updateLabRequest(LabActionOrder request) async {
    await _db
        .collection('laboratory_requests')
        .doc(request.id)
        .update(request.toMap());
  }

  @override
  Future<void> deleteLabRequest(String requestId) async {
    await _db.collection('laboratory_requests').doc(requestId).delete();
  }

  // Radiology Requests
  @override
  Stream<List<RadiologyActionOrder>> getAllRadiologyRequestsStream() {
    return _db.collection('radiology_requests').snapshots().asyncMap((
      snapshot,
    ) async {
      final rawDocs = snapshot.docs.map((doc) => (doc.data(), doc.id)).toList();
      return runOffThread(() {
        final list = rawDocs
            .map((doc) => RadiologyActionOrder.fromMap(doc.$1, docId: doc.$2))
            .toList();
        list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
        return list;
      });
    });
  }

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForEncounterStream(
    String encounterId,
  ) {
    return _db
        .collection('radiology_requests')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((doc) => RadiologyActionOrder.fromMap(doc.$1, docId: doc.$2))
                .toList();
            list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            return list;
          });
        });
  }

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForPatientStream(
    String patientId,
  ) {
    return _db
        .collection('radiology_requests')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((doc) => RadiologyActionOrder.fromMap(doc.$1, docId: doc.$2))
                .toList();
            list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            return list;
          });
        });
  }

  @override
  Future<String> addRadiologyRequest(RadiologyActionOrder request) async {
    final docRef = _db.collection('radiology_requests').doc();
    final map = request.toMap();
    map['id'] = docRef.id;
    await docRef.set(map);
    return docRef.id;
  }

  @override
  Future<void> updateRadiologyRequest(RadiologyActionOrder request) async {
    await _db
        .collection('radiology_requests')
        .doc(request.id)
        .update(request.toMap());
  }

  @override
  Future<void> deleteRadiologyRequest(String requestId) async {
    await _db.collection('radiology_requests').doc(requestId).delete();
  }

  // Diagnosis Module
  @override
  Stream<List<DiagnosisModel>> getDiagnosesForEncounterStream(
    String encounterId,
  ) {
    return _db
        .collection('diagnoses')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((e) => DiagnosisModel.fromMap(e.$1, documentId: e.$2))
                .toList();
            list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            return list;
          });
        });
  }

  @override
  Stream<List<DiagnosisModel>> getDiagnosesForPatientStream(String patientId) {
    return _db
        .collection('diagnoses')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((e) => DiagnosisModel.fromMap(e.$1, documentId: e.$2))
                .toList();
            list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            return list;
          });
        });
  }

  @override
  Stream<List<DiagnosisModel>> getChronicProblemsForPatientStream(
    String patientId,
  ) {
    return _db
        .collection('diagnoses')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() {
            final list = rawDocs
                .map((e) => DiagnosisModel.fromMap(e.$1, documentId: e.$2))
                .where((d) => d.scope == DiagnosisScope.chronicProblem)
                .toList();
            list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
            return list;
          });
        });
  }

  @override
  Future<DiagnosisModel?> getDiagnosisById(String id) async {
    final snap = await _db.collection('diagnoses').doc(id).get();
    if (!snap.exists || snap.data() == null) return null;
    return DiagnosisModel.fromMap(snap.data()!, documentId: snap.id);
  }

  @override
  Future<String> addDiagnosis(DiagnosisModel diagnosis) async {
    final docRef = _db
        .collection('diagnoses')
        .doc(diagnosis.id.isNotEmpty ? diagnosis.id : null);
    final id = docRef.id;
    final now = DateTime.now();
    final initialEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: diagnosis.diagnosedById,
      userName: diagnosis.diagnosedByName,
      userRole: diagnosis.diagnosedByRole,
      action: 'created',
      toStage: diagnosis.stage.name,
      toStatus: diagnosis.status.name,
      note: 'Initial diagnosis logged',
    );
    final modelToSave = diagnosis.copyWith(
      id: id,
      createdAt: now,
      updatedAt: now,
      history: [...diagnosis.history, initialEvent],
    );
    await docRef.set(modelToSave.toMap());
    return id;
  }

  @override
  Future<void> updateDiagnosis(DiagnosisModel diagnosis) async {
    final now = DateTime.now();
    final modelToSave = diagnosis.copyWith(updatedAt: now);
    await _db
        .collection('diagnoses')
        .doc(diagnosis.id)
        .update(modelToSave.toMap());
  }

  @override
  Future<void> updateDiagnosisLifecycle(
    String diagnosisId, {
    DiagnosisStage? stage,
    DiagnosisClinicalStatus? status,
    required String userId,
    required String userName,
    String? userRole,
    String? note,
  }) async {
    final docRef = _db.collection('diagnoses').doc(diagnosisId);
    final snap = await docRef.get();
    if (!snap.exists || snap.data() == null) return;
    final current = DiagnosisModel.fromMap(snap.data()!, documentId: snap.id);
    final newStage = stage ?? current.stage;
    final newStatus = status ?? current.status;
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      userRole: userRole,
      action: 'lifecycle_changed',
      fromStage: current.stage.name,
      toStage: newStage.name,
      fromStatus: current.status.name,
      toStatus: newStatus.name,
      note: note ?? 'Stage/Status modified',
    );

    final isResolving =
        newStatus == DiagnosisClinicalStatus.resolved ||
        newStage == DiagnosisStage.ruledOut;

    final updatedModel = current.copyWith(
      stage: newStage,
      status: newStatus,
      updatedAt: now,
      resolutionDate: isResolving
          ? (current.resolutionDate ?? now)
          : current.resolutionDate,
      resolvedById: isResolving
          ? (current.resolvedById ?? userId)
          : current.resolvedById,
      resolvedByName: isResolving
          ? (current.resolvedByName ?? userName)
          : current.resolvedByName,
      resolvedAt: isResolving
          ? (current.resolvedAt ?? now)
          : current.resolvedAt,
      history: [...current.history, auditEvent],
    );

    await docRef.update(updatedModel.toMap());
  }

  @override
  Future<void> attachChronicProblemToEncounter(
    String diagnosisId,
    String encounterId,
    String userId,
    String userName,
  ) async {
    final docRef = _db.collection('diagnoses').doc(diagnosisId);
    final snap = await docRef.get();
    if (!snap.exists || snap.data() == null) return;
    final current = DiagnosisModel.fromMap(snap.data()!, documentId: snap.id);
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      action: 'attached_to_encounter',
      note: 'Attached to encounter: $encounterId',
    );

    final updated = current.copyWith(
      encounterId: encounterId,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );
    await docRef.update(updated.toMap());
  }

  @override
  Future<void> convertEncounterToChronicProblem(
    String diagnosisId,
    String userId,
    String userName,
  ) async {
    final docRef = _db.collection('diagnoses').doc(diagnosisId);
    final snap = await docRef.get();
    if (!snap.exists || snap.data() == null) return;
    final current = DiagnosisModel.fromMap(snap.data()!, documentId: snap.id);
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      action: 'converted_to_chronic',
      note:
          'Converted encounter diagnosis to patient problem list (chronic condition)',
    );

    final updated = current.copyWith(
      scope: DiagnosisScope.chronicProblem,
      stage: DiagnosisStage.chronicCondition,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );
    await docRef.update(updated.toMap());
  }

  @override
  Future<void> linkActivityToDiagnosis(
    String diagnosisId,
    String activityType,
    String activityId,
  ) async {
    final docRef = _db.collection('diagnoses').doc(diagnosisId);
    final snap = await docRef.get();
    if (!snap.exists || snap.data() == null) return;
    final current = DiagnosisModel.fromMap(snap.data()!, documentId: snap.id);
    final now = DateTime.now();

    List<String> labs = List.from(current.linkedLabRequestIds);
    List<String> rads = List.from(current.linkedRadiologyRequestIds);
    List<String> meds = List.from(current.linkedMedicationOrderIds);
    List<String> procs = List.from(current.linkedProcedureIds);
    List<String> consults = List.from(current.linkedConsultationIds);
    List<String> surgeries = List.from(current.linkedSurgicalRecordIds);
    List<String> notes = List.from(current.linkedClinicalEntryIds);

    switch (activityType.toLowerCase()) {
      case 'lab':
        if (!labs.contains(activityId)) labs.add(activityId);
        break;
      case 'radiology':
        if (!rads.contains(activityId)) rads.add(activityId);
        break;
      case 'medication':
        if (!meds.contains(activityId)) meds.add(activityId);
        break;
      case 'procedure':
        if (!procs.contains(activityId)) procs.add(activityId);
        break;
      case 'consultation':
        if (!consults.contains(activityId)) consults.add(activityId);
        break;
      case 'surgery':
        if (!surgeries.contains(activityId)) surgeries.add(activityId);
        break;
      case 'note':
        if (!notes.contains(activityId)) notes.add(activityId);
        break;
    }

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: 'system',
      userName: 'Clinician',
      action: 'linked_activity',
      note: 'Linked $activityType order/activity ($activityId)',
    );

    final updated = current.copyWith(
      linkedLabRequestIds: labs,
      linkedRadiologyRequestIds: rads,
      linkedMedicationOrderIds: meds,
      linkedProcedureIds: procs,
      linkedConsultationIds: consults,
      linkedSurgicalRecordIds: surgeries,
      linkedClinicalEntryIds: notes,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );

    await docRef.update(updated.toMap());
  }

  @override
  Future<void> deleteDiagnosis(String id) async {
    await _db.collection('diagnoses').doc(id).delete();
  }

  // -------------------------------------------------------------
  // Clinical Plans & Actions (Firestore implementation)
  // -------------------------------------------------------------
  @override
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) {
    return _db
        .collection('plans')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => ClinicalPlan.fromMap(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Stream<List<ClinicalPlan>> getPlansForPatientStream(String patientId) {
    return _db
        .collection('plans')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map((snapshot) {
      final list = snapshot.docs
          .map((doc) => ClinicalPlan.fromMap(doc.data(), docId: doc.id))
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    });
  }

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    final planRef = _db.collection('plans').doc();
    final now = DateTime.now();
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;

    final planWithId = plan.copyWith(
      id: planRef.id,
      createdBy: plan.createdBy.isNotEmpty && plan.createdBy != 'Clinician' ? plan.createdBy : (user?.name ?? 'Clinician'),
      createdById: plan.createdById ?? user?.uid,
      authorRole: plan.authorRole ?? user?.role.displayName,
      createdAt: now,
      updatedAt: now,
    );

    // The plan document is committed on its own, BEFORE any dependent
    // action is processed — medication actions below reference planRef.id
    // via write calls that commit independently and immediately (not part
    // of a shared batch), so the plan must already exist in Firestore by
    // the time they run. Otherwise a medication order could end up
    // referencing a planId whose plan document was never actually created.
    await planRef.set(planWithId.toMap());

    final batch = _db.batch();
    for (final action in actions) {
      if (action is MedicationActionOrder) {
        await _processFirebaseMedicationAction(action, planRef.id, user?.name ?? 'Clinician');
        continue;
      }

      final colName = action.actionCategory.collectionName;
      final actionRef = _db.collection(colName).doc();

      final Map<String, dynamic> actionMap = action.toMap();
      actionMap['id'] = actionRef.id;
      actionMap['planId'] = planRef.id;
      actionMap['requestedBy'] = action.requestedBy.isNotEmpty ? action.requestedBy : (user?.name ?? 'Clinician');
      actionMap['requestedById'] = action.requestedById ?? user?.uid;
      actionMap['createdAt'] = now.toIso8601String();
      actionMap['updatedAt'] = now.toIso8601String();

      batch.set(actionRef, actionMap);
    }

    await batch.commit();
    return planRef.id;
  }

  /// Cancels every future 'scheduled' [DoseOccurrence] for a medication order.
  /// Shared by the ADJUST and STOP branches of [_processFirebaseMedicationAction]
  /// so both entry points cancel occurrences from the same collection
  /// ('medication_occurrences' — must match [getDoseOccurrencesForEncounterStream]
  /// and [saveDoseOccurrences]).
  Future<void> _cancelFutureScheduledOccurrences(String medicationOrderId) async {
    final occSnap = await _db.collection('medication_occurrences')
        .where('medicationOrderId', isEqualTo: medicationOrderId)
        .where('status', isEqualTo: 'scheduled')
        .get();
    if (occSnap.docs.isEmpty) return;
    final batch = _db.batch();
    final now = DateTime.now();
    for (final doc in occSnap.docs) {
      final occ = DoseOccurrence.fromMap(doc.data(), docId: doc.id);
      if (occ.scheduledDateTime.isAfter(now)) {
        batch.update(doc.reference, {'status': 'cancelled'});
      }
    }
    await batch.commit();
  }

  Future<void> _processFirebaseMedicationAction(MedicationActionOrder action, String planId, String clinicianName) async {
    final orderType = action.orderType.toLowerCase();
    final targetOrderId = action.toMedicationOrder().id.isNotEmpty
        ? action.toMedicationOrder().id
        : action.id;

    if (orderType == 'start') {
      final order = action.toMedicationOrder().copyWith(planId: planId);
      final newId = await createMedicationOrder(order);
      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(order.copyWith(id: newId));
      if (occurrences.isNotEmpty) {
        await saveDoseOccurrences(occurrences);
      }
      await logMedicationOrderAction(
        MedicationOrderActionLog(
          id: '',
          medicationOrderId: newId,
          medicationName: order.medicationName,
          actionType: MedicationOrderActionType.start,
          performedBy: clinicianName,
          performedAt: DateTime.now(),
          reason: 'Prescription started via clinical plan',
        ),
      );
    } else if (orderType == 'adjust') {
      final newOrder = action.toMedicationOrder().copyWith(planId: planId);
      final parentId = newOrder.parentOrderId ?? targetOrderId;
      if (parentId.isNotEmpty) {
        await updateMedicationOrderStatus(
          parentId,
          MedicationOrderStatus.discontinued,
          clinicianName: clinicianName,
          reason: 'Adjusted in clinical plan',
        );
        await _cancelFutureScheduledOccurrences(parentId);
      }

      final newId = await createMedicationOrder(newOrder);
      final occurrences = MedicationSchedulerService.calculateDoseOccurrences(newOrder.copyWith(id: newId));
      if (occurrences.isNotEmpty) {
        await saveDoseOccurrences(occurrences);
      }
      await logMedicationOrderAction(
        MedicationOrderActionLog(
          id: '',
          medicationOrderId: newId,
          medicationName: newOrder.medicationName,
          actionType: MedicationOrderActionType.adjust,
          performedBy: clinicianName,
          performedAt: DateTime.now(),
          reason: action.indication ?? 'Regimen adjusted in clinical plan',
        ),
      );
    } else if (orderType == 'hold') {
      if (targetOrderId.isNotEmpty) {
        await updateMedicationOrderStatus(
          targetOrderId,
          MedicationOrderStatus.onHold,
          clinicianName: clinicianName,
          reason: action.indication ?? 'Placed on hold via clinical plan',
          // Reassigns the order to this plan so it's visible under
          // getActionsForPlanStream(planId) — otherwise it would remain
          // attached to whichever plan originally started it.
          planId: planId,
        );
        await logMedicationOrderAction(
          MedicationOrderActionLog(
            id: '',
            medicationOrderId: targetOrderId,
            medicationName: action.medication,
            actionType: MedicationOrderActionType.hold,
            performedBy: clinicianName,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Placed on hold via clinical plan',
          ),
        );
      }
    } else if (orderType == 'resume') {
      if (targetOrderId.isNotEmpty) {
        await updateMedicationOrderStatus(
          targetOrderId,
          MedicationOrderStatus.active,
          clinicianName: clinicianName,
          reason: action.indication ?? 'Resumed via clinical plan',
          planId: planId,
        );
        await logMedicationOrderAction(
          MedicationOrderActionLog(
            id: '',
            medicationOrderId: targetOrderId,
            medicationName: action.medication,
            actionType: MedicationOrderActionType.resume,
            performedBy: clinicianName,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Resumed via clinical plan',
          ),
        );
      }
    } else if (orderType == 'stop') {
      if (targetOrderId.isNotEmpty) {
        await updateMedicationOrderStatus(
          targetOrderId,
          MedicationOrderStatus.discontinued,
          clinicianName: clinicianName,
          reason: action.indication ?? 'Discontinued via clinical plan',
          planId: planId,
        );
        await _cancelFutureScheduledOccurrences(targetOrderId);

        await logMedicationOrderAction(
          MedicationOrderActionLog(
            id: '',
            medicationOrderId: targetOrderId,
            medicationName: action.medication,
            actionType: MedicationOrderActionType.stop,
            performedBy: clinicianName,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Discontinued via clinical plan',
          ),
        );
      }
    }
  }


  @override
  Future<void> updateClinicalPlan(ClinicalPlan plan) async {
    final now = DateTime.now();
    final updated = plan.copyWith(updatedAt: now);
    await _db.collection('plans').doc(plan.id).update(updated.toMap());
  }

  @override
  Future<void> deleteClinicalPlan(String planId) async {
    await _db.collection('plans').doc(planId).delete();
  }

  @override
  Future<String> ensureActivePlanForEncounter({
    required String patientId,
    required String encounterId,
    String? clinicianName,
  }) async {
    final query = await _db
        .collection('plans')
        .where('encounterId', isEqualTo: encounterId)
        .get();

    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final currentUserId = user?.uid;
    final currentUserName = user?.name ?? clinicianName ?? 'Dr. Clinician';

    final activePlans = query.docs
        .map((doc) => ClinicalPlan.fromMap(doc.data(), docId: doc.id))
        .where((p) => p.status == PlanStatus.active)
        .toList();

    // Prefer an active plan authored by the current user for this encounter
    final userPlan = activePlans.firstWhereOrNull((p) =>
        (currentUserId != null && p.createdById == currentUserId) ||
        p.createdBy == currentUserName);

    if (userPlan != null) {
      return userPlan.id;
    }

    if (activePlans.isNotEmpty) {
      return activePlans.first.id;
    }

    final docRef = _db.collection('plans').doc();
    final now = DateTime.now();

    final newPlan = ClinicalPlan(
      id: docRef.id,
      patientId: patientId,
      encounterId: encounterId,
      title: 'Medication & Clinical Management Plan',
      planType: PlanType.initialManagement,
      summary: 'Auto-generated clinical action plan for encounter management',
      createdBy: user?.name ?? clinicianName ?? 'Dr. Clinician',
      createdById: user?.uid,
      authorRole: user?.role.displayName ?? 'Medical Doctor',
      createdAt: now,
      updatedAt: now,
      status: PlanStatus.active,
    );

    await docRef.set(newPlan.toMap());
    return docRef.id;
  }

  Stream<List<ClinicalAction>> _combineActionCategoryStreams(
      List<Stream<List<ClinicalAction>>> categoryStreams) {
    late StreamController<List<ClinicalAction>> controller;
    final List<List<ClinicalAction>> latestByCategory =
        List.generate(categoryStreams.length, (_) => <ClinicalAction>[]);
    final List<StreamSubscription<List<ClinicalAction>>> subscriptions = [];
    bool isScheduled = false;

    controller = StreamController<List<ClinicalAction>>.broadcast(
      onListen: () {
        for (int i = 0; i < categoryStreams.length; i++) {
          final sub = categoryStreams[i].listen(
            (actions) {
              latestByCategory[i] = actions;
              if (!isScheduled) {
                isScheduled = true;
                scheduleMicrotask(() {
                  isScheduled = false;
                  if (!controller.isClosed) {
                    final allActions =
                        latestByCategory.expand((list) => list).toList();
                    allActions.sort((a, b) => b.createdAt.compareTo(a.createdAt));
                    controller.add(allActions);
                  }
                });
              }
            },
            onError: controller.addError,
          );
          subscriptions.add(sub);
        }
      },
      onCancel: () {
        for (final sub in subscriptions) {
          sub.cancel();
        }
        subscriptions.clear();
      },
    );

    return controller.stream;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) {
    final List<Stream<List<ClinicalAction>>> categoryStreams = [];

    for (final category in ActionCategory.values) {
      final stream = _db
          .collection(category.collectionName)
          .where('planId', isEqualTo: planId)
          .snapshots()
          .map((snapshot) {
        return snapshot.docs
            .map((doc) => parseClinicalActionFromMap(
                  doc.data(),
                  docId: doc.id,
                  categoryName: category.name,
                ))
            .toList();
      });
      categoryStreams.add(stream);
    }

    return _combineActionCategoryStreams(categoryStreams);
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) {
    final List<Stream<List<ClinicalAction>>> categoryStreams = [];

    for (final category in ActionCategory.values) {
      final stream = _db
          .collection(category.collectionName)
          .where('encounterId', isEqualTo: encounterId)
          .snapshots()
          .map((snapshot) {
        return snapshot.docs
            .map((doc) => parseClinicalActionFromMap(
                  doc.data(),
                  docId: doc.id,
                  categoryName: category.name,
                ))
            .toList();
      });
      categoryStreams.add(stream);
    }

    return _combineActionCategoryStreams(categoryStreams);
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId) {
    final List<Stream<List<ClinicalAction>>> categoryStreams = [];

    for (final category in ActionCategory.values) {
      final stream = _db
          .collection(category.collectionName)
          .where('patientId', isEqualTo: patientId)
          .snapshots()
          .map((snapshot) {
        return snapshot.docs
            .map((doc) => parseClinicalActionFromMap(
                  doc.data(),
                  docId: doc.id,
                  categoryName: category.name,
                ))
            .toList();
      });
      categoryStreams.add(stream);
    }

    return _combineActionCategoryStreams(categoryStreams);
  }

  @override
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
  }) async {
    final now = DateTime.now();
    final Map<String, dynamic> updateData = {
      'status': newStatus,
      'updatedAt': now.toIso8601String(),
    };
    if (newStatus == 'completed' || newStatus == 'reviewed' || newStatus == 'performed') {
      updateData['completedAt'] = now.toIso8601String();
    }
    if (notes != null && notes.isNotEmpty) {
      updateData['technicianNotes'] = notes;
      updateData['consultantNotes'] = notes;
    }
    await _db.collection(collectionName).doc(actionId).update(updateData);
  }

  // Medication Orders & MAR Architecture
  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(String encounterId) {
    return _db
        .collection('medication_orders')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => MedicationOrder.fromMap(doc.data(), docId: doc.id))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Future<List<MedicationOrder>> getMedicationOrdersForEncounterOnce(String encounterId) async {
    final snap = await _db
        .collection('medication_orders')
        .where('encounterId', isEqualTo: encounterId)
        .get();
    final list = snap.docs.map((doc) => MedicationOrder.fromMap(doc.data(), docId: doc.id)).toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }


  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(String patientId) {
    return _db
        .collection('medication_orders')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => MedicationOrder.fromMap(doc.data(), docId: doc.id))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Future<String> createMedicationOrder(MedicationOrder order) async {
    String planId = order.planId;
    if (planId.isEmpty) {
      planId = await ensureActivePlanForEncounter(
        patientId: order.patientId,
        encounterId: order.encounterId,
        clinicianName: order.prescribingClinician,
      );
    }

    final docRef = _db.collection('medication_orders').doc();
    final newOrder = order.copyWith(id: docRef.id, planId: planId);
    await docRef.set(newOrder.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateMedicationOrder(MedicationOrder order) async {
    await _db.collection('medication_orders').doc(order.id).update(order.toMap());
  }

  @override
  Future<void> updateInfusionOrderState({
    required String orderId,
    required List<MedicationOrderStatus> requiredCurrentStatuses,
    required Map<String, dynamic> fields,
  }) async {
    final ref = _db.collection('medication_orders').doc(orderId);
    final snap = await ref.get();
    if (!snap.exists) {
      throw StateError('Medication order $orderId no longer exists.');
    }
    if (requiredCurrentStatuses.isNotEmpty) {
      final currentStatus = MedicationOrderStatus.fromString(snap.data()?['status']);
      if (!requiredCurrentStatuses.contains(currentStatus)) {
        throw StateError(
          'Medication order status changed to ${currentStatus.displayName} before this '
          'action could be applied — action not applied. Refresh and try again.',
        );
      }
    }
    await ref.update(fields);
  }

  @override
  Future<void> updateMedicationOrderStatus(
    String orderId,
    MedicationOrderStatus status, {
    String? clinicianName,
    String? reason,
    String? planId,
  }) async {
    final now = DateTime.now();
    final Map<String, dynamic> data = {
      'status': status.name,
      'updatedAt': now.toIso8601String(),
    };
    if (status == MedicationOrderStatus.discontinued || status == MedicationOrderStatus.completed) {
      data['stopAt'] = now.toIso8601String();
      data['discontinuedAt'] = now.toIso8601String();
      data['currentInfusionStatus'] = 'stopped';
      if (clinicianName != null && clinicianName.isNotEmpty) {
        data['discontinuedBy'] = clinicianName;
      }
      if (reason != null && reason.isNotEmpty) {
        data['discontinueReason'] = reason;
      }
    }
    if (planId != null && planId.isNotEmpty) {
      data['planId'] = planId;
    }
    // Non-terminal reasons (hold/resume) are intentionally NOT written onto
    // discontinueReason or instructions here — they are captured via
    // logMedicationOrderAction's audit trail, so prescribed nursing
    // instructions are never overwritten by a status-change reason.
    await _db.collection('medication_orders').doc(orderId).update(data);
  }

  @override
  Future<String> modifyMedicationOrder({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
  }) async {
    final batch = _db.batch();

    final origRef = _db.collection('medication_orders').doc(originalOrderId);
    batch.update(origRef, {
      'status': MedicationOrderStatus.discontinued.name,
      'stopAt': effectiveDate.toIso8601String(),
      'updatedAt': effectiveDate.toIso8601String(),
    });

    final newRef = _db.collection('medication_orders').doc();
    final finalOrder = newOrder.copyWith(
      id: newRef.id,
      parentOrderId: originalOrderId,
      effectiveDate: effectiveDate,
      startAt: effectiveDate,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      status: MedicationOrderStatus.active,
    );
    batch.set(newRef, finalOrder.toMap());

    await batch.commit();
    return newRef.id;
  }

  @override
  Future<String> modifyMedicationOrderAtomic({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
    required String adjustmentReason,
    Map<String, Map<String, String>>? changes,
  }) async {
    final now = DateTime.now();

    final origSnap = await _db.collection('medication_orders').doc(originalOrderId).get();
    final origMedName = origSnap.data()?['medicationName']?.toString() ?? newOrder.medicationName;

    String planId = newOrder.planId;
    if (planId.isEmpty) {
      planId = await ensureActivePlanForEncounter(
        patientId: newOrder.patientId,
        encounterId: newOrder.encounterId,
        clinicianName: newOrder.prescribingClinician,
      );
    }

    final occSnap = await _db
        .collection('medication_occurrences')
        .where('medicationOrderId', isEqualTo: originalOrderId)
        .where('status', isEqualTo: 'scheduled')
        .get();

    final newRef = _db.collection('medication_orders').doc();
    final finalOrder = newOrder.copyWith(
      id: newRef.id,
      planId: planId,
      parentOrderId: originalOrderId,
      effectiveDate: effectiveDate,
      startAt: effectiveDate,
      status: MedicationOrderStatus.active,
      createdAt: now,
      updatedAt: now,
    );
    final newOccurrences = MedicationSchedulerService.calculateDoseOccurrences(finalOrder);

    final batch = _db.batch();

    final origRef = _db.collection('medication_orders').doc(originalOrderId);
    batch.update(origRef, {
      'status': MedicationOrderStatus.discontinued.name,
      'stopAt': effectiveDate.toIso8601String(),
      'discontinuedAt': now.toIso8601String(),
      'discontinuedBy': newOrder.prescribingClinician,
      'discontinueReason': adjustmentReason,
      'updatedAt': now.toIso8601String(),
    });

    for (final doc in occSnap.docs) {
      final occ = DoseOccurrence.fromMap(doc.data(), docId: doc.id);
      if (occ.scheduledDateTime.isAfter(now)) {
        batch.update(doc.reference, {'status': 'cancelled'});
      }
    }

    batch.set(newRef, finalOrder.toMap());

    for (final occ in newOccurrences) {
      final occRef = _db.collection('medication_occurrences').doc(occ.id);
      batch.set(occRef, occ.toMap(), SetOptions(merge: true));
    }

    final logRef = _db.collection('medication_order_actions').doc();
    batch.set(
      logRef,
      MedicationOrderActionLog(
        id: logRef.id,
        medicationOrderId: newRef.id,
        medicationName: origMedName,
        actionType: MedicationOrderActionType.adjust,
        performedBy: newOrder.prescribingClinician,
        performedAt: now,
        reason: adjustmentReason,
        changes: changes,
      ).toMap(),
    );

    await batch.commit();
    return newRef.id;
  }

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncounterStream(String encounterId) {
    return _db
        .collection('medication_administration')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => MedicationAdministrationRecord.fromMap(doc.data(), docId: doc.id))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForPatientStream(String patientId) {
    return _db
        .collection('medication_administration')
        .where('patientId', isEqualTo: patientId)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => MedicationAdministrationRecord.fromMap(doc.data(), docId: doc.id))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Future<String> recordMedicationAdministration(MedicationAdministrationRecord record) async {
    final docRef = _db.collection('medication_administration').doc();
    final newRecord = MedicationAdministrationRecord(
      id: docRef.id,
      medicationOrderId: record.medicationOrderId,
      doseOccurrenceId: record.doseOccurrenceId,
      medicationName: record.medicationName,
      patientId: record.patientId,
      encounterId: record.encounterId,
      scheduledTime: record.scheduledTime,
      administeredTime: record.administeredTime ?? DateTime.now(),
      administeredBy: record.administeredBy,
      witness: record.witness,
      doseGiven: record.doseGiven,
      administeredDoseUnit: record.administeredDoseUnit,
      routeUsed: record.routeUsed,
      status: record.status,
      reasonNotGiven: record.reasonNotGiven,
      notes: record.notes,
      createdAt: DateTime.now(),
    );
    await docRef.set(newRecord.toMap());
    return docRef.id;
  }

  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncounterStream(String encounterId) {
    return _db
        .collection('medication_occurrences')
        .where('encounterId', isEqualTo: encounterId)
        .snapshots()
        .map((snapshot) => snapshot.docs
            .map((doc) => DoseOccurrence.fromMap(doc.data(), docId: doc.id))
            .toList()
          ..sort((a, b) => a.scheduledDateTime.compareTo(b.scheduledDateTime)));
  }

  @override
  Future<void> saveDoseOccurrences(List<DoseOccurrence> occurrences) async {
    if (occurrences.isEmpty) return;
    final batch = _db.batch();
    for (final occ in occurrences) {
      final docRef = _db.collection('medication_occurrences').doc(occ.id);
      batch.set(docRef, occ.toMap(), SetOptions(merge: true));
    }
    await batch.commit();
  }

  @override
  Future<void> amendMedicationAdministration(
    String adminId, {
    required String newStatus,
    required String reason,
    required String clinicianName,
  }) async {
    final ref = _db.collection('medication_administration').doc(adminId);
    final snap = await ref.get();
    final previousStatus = snap.data()?['status'] as String?;
    await ref.update({
      'status': newStatus,
      'isAmended': true,
      'amendedBy': clinicianName,
      'amendmentReason': reason,
      'amendedAt': DateTime.now().toIso8601String(),
      if (previousStatus != null) 'previousStatus': previousStatus,
    });
  }

  @override
  Future<String> logMedicationOrderAction(MedicationOrderActionLog actionLog) async {
    final docRef = _db.collection('medication_order_actions').doc();
    final newLog = MedicationOrderActionLog(
      id: docRef.id,
      medicationOrderId: actionLog.medicationOrderId,
      medicationName: actionLog.medicationName,
      actionType: actionLog.actionType,
      performedBy: actionLog.performedBy,
      performedAt: actionLog.performedAt,
      reason: actionLog.reason,
      changes: actionLog.changes,
      notes: actionLog.notes,
    );
    await docRef.set(newLog.toMap());
    return docRef.id;
  }

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsStream(String medicationOrderId) {
    return _db
        .collection('medication_order_actions')
        .where('medicationOrderId', isEqualTo: medicationOrderId)
        .snapshots()
        .map((snapshot) {
          final list = snapshot.docs
              .map((doc) => MedicationOrderActionLog.fromMap(doc.data(), docId: doc.id))
              .toList();
          list.sort((a, b) => b.performedAt.compareTo(a.performedAt));
          return list;
        });
  }


  // ---------------------------------------------------------------------------
  // Fluid Balance Records (Firebase)
  // ---------------------------------------------------------------------------

  @override
  Stream<List<FluidRecord>> getFluidRecordsForEncounterStream(
    String encounterId,
  ) {
    return _db
        .collection('fluidRecords')
        .where('encounterId', isEqualTo: encounterId)
        .orderBy('timestamp', descending: true)
        .snapshots()
        .asyncMap((snapshot) async {
          final rawDocs = snapshot.docs
              .map((doc) => (doc.data(), doc.id))
              .toList();
          return runOffThread(() => rawDocs
              .map((e) => FluidRecord.fromMap(e.$1, docId: e.$2))
              .toList());
        });
  }

  @override
  Future<String> addFluidRecord(FluidRecord record) async {
    final docRef = _db.collection('fluidRecords').doc();
    final withId = record.copyWith(id: docRef.id);
    await docRef.set(withId.toMap());
    return docRef.id;
  }

  @override
  Future<void> updateFluidRecord(FluidRecord record) async {
    await _db.collection('fluidRecords').doc(record.id).update(record.toMap());
  }

  @override
  Future<void> deleteFluidRecord(String id) async {
    await _db.collection('fluidRecords').doc(id).delete();
  }
}

class MockDatabaseService implements DatabaseService {
  final RxList<Patient> _patients = <Patient>[].obs;
  final RxList<ClinicalService> _encounters = <ClinicalService>[].obs;
  final RxList<ClinicalEntry> _clinicalEntries = <ClinicalEntry>[].obs;
  final RxList<VitalEntry> _vitals = <VitalEntry>[].obs;
  final RxList<SurgeryActionOrder> _surgicalRecords = <SurgeryActionOrder>[].obs;
  final RxList<Ward> _wards = <Ward>[].obs;
  final RxList<OperationTheater> _operationTheaters = <OperationTheater>[].obs;
  final RxList<OutpatientClinic> _outpatientClinics = <OutpatientClinic>[].obs;
  final RxList<LabActionOrder> _labRequests = <LabActionOrder>[].obs;
  final RxList<RadiologyActionOrder> _radiologyRequests = <RadiologyActionOrder>[].obs;
  final RxList<AnthropometricMeasurement> _anthropometrics =
      <AnthropometricMeasurement>[].obs;
  final RxList<DiagnosisModel> _diagnoses = <DiagnosisModel>[].obs;
  final RxList<MedicationOrder> _medicationOrders = <MedicationOrder>[].obs;
  final RxList<MedicationAdministrationRecord> _medicationAdministrations =
      <MedicationAdministrationRecord>[].obs;
  final RxList<DoseOccurrence> _doseOccurrences = <DoseOccurrence>[].obs;
  final RxList<MedicationOrderActionLog> _medicationOrderActions =
      <MedicationOrderActionLog>[].obs;
  final RxList<FluidRecord> _fluidRecords = <FluidRecord>[].obs;


  MockDatabaseService() {
    _initializeMockData();
  }

  void _initializeMockData() {
    final now = DateTime.now();

    // Generate initial Wards
    _wards.addAll([
      Ward(
        id: 'ward_1',
        name: 'Male Medical Ward',
        code: 'MMW',
        capacity: 20,
        createdAt: now.subtract(const Duration(days: 10)),
      ),
      Ward(
        id: 'ward_2',
        name: 'Female Surgical Ward',
        code: 'FSW',
        capacity: 15,
        createdAt: now.subtract(const Duration(days: 9)),
      ),
      Ward(
        id: 'ward_3',
        name: 'Pediatric ICU',
        code: 'PICU',
        capacity: 5,
        createdAt: now.subtract(const Duration(days: 8)),
      ),
    ]);

    // Generate initial Operation Theaters
    _operationTheaters.addAll([
      OperationTheater(
        id: 'ot_1',
        name: 'Operation Theater 1',
        code: 'OT-1',
        createdAt: now.subtract(const Duration(days: 10)),
      ),
      OperationTheater(
        id: 'ot_2',
        name: 'Operation Theater 2',
        code: 'OT-2',
        createdAt: now.subtract(const Duration(days: 9)),
      ),
    ]);

    // Generate initial Outpatient Clinics
    _outpatientClinics.addAll([
      OutpatientClinic(
        id: 'clinic_1',
        name: 'General OPD Clinic',
        code: 'OPD-GEN',
        availableDays: [1, 2, 3, 4, 5], // Mon-Fri
        startTime: '08:00',
        endTime: '14:00',
        attendingDoctor: 'Dr. Sarah Jenkins',
        location: 'Room 101, Main Building',
        createdAt: now.subtract(const Duration(days: 10)),
      ),
      OutpatientClinic(
        id: 'clinic_2',
        name: 'Cardiology Specialty Clinic',
        code: 'OPD-CARD',
        availableDays: [1, 3], // Mon, Wed
        startTime: '09:00',
        endTime: '13:00',
        attendingDoctor: 'Dr. Robert Chen',
        location: 'Room 204, Specialty Wing',
        createdAt: now.subtract(const Duration(days: 9)),
      ),
      OutpatientClinic(
        id: 'clinic_3',
        name: 'Pediatric Clinic',
        code: 'OPD-PED',
        availableDays: [2, 4], // Tue, Thu
        startTime: '08:30',
        endTime: '13:30',
        attendingDoctor: 'Dr. Maria Santos',
        location: 'Room 105, Pediatrics Wing',
        createdAt: now.subtract(const Duration(days: 8)),
      ),
      OutpatientClinic(
        id: 'clinic_4',
        name: 'Orthopedic Clinic',
        code: 'OPD-ORTH',
        availableDays: [1, 5], // Mon, Fri
        startTime: '10:00',
        endTime: '15:00',
        attendingDoctor: 'Dr. Alex Rivera',
        location: 'Room 108, Surgical OPD',
        createdAt: now.subtract(const Duration(days: 7)),
      ),
    ]);
    final p1 = Patient(
      id: 'pat_1',
      name: 'Johnathan Doe',
      dateOfBirth: DateTime(1982, 5, 14),
      nationalId: 'NID-94857493',
      gender: Gender.male,
      phoneNumbers: ['+1-555-0192', '+1-555-0199'],
      createdAt: now.subtract(const Duration(days: 30)),
      updatedAt: now.subtract(const Duration(days: 2)),
    );

    final p2 = Patient(
      id: 'pat_2',
      name: 'Fatima Al-Farsi',
      dateOfBirth: DateTime(1995, 9, 21),
      nationalId: 'NID-28475930',
      gender: Gender.female,
      phoneNumbers: ['+968-9123-4567'],
      createdAt: now.subtract(const Duration(days: 15)),
      updatedAt: now.subtract(const Duration(days: 1)),
    );

    final p3 = Patient(
      id: 'pat_3',
      name: 'Kenji Tanaka',
      dateOfBirth: DateTime(1960, 12, 02),
      nationalId: 'NID-58392019',
      gender: Gender.male,
      phoneNumbers: ['+81-80-1234-5678'],
      createdAt: now.subtract(const Duration(days: 45)),
      updatedAt: now.subtract(const Duration(days: 10)),
    );

    _anthropometrics.addAll([
      AnthropometricMeasurement(
        id: 'anth_1',
        patientId: 'pat_1',
        timestamp: now.subtract(const Duration(days: 15)),
        height: 178,
        weight: 75.5,
        muac: 28.5,
        waistCircumference: 84,
        hipCircumference: 98,
        notes: 'Baseline admission physical assessment.',
        recordedBy: 'Nurse Clara Barton',
      ),
      AnthropometricMeasurement(
        id: 'anth_2',
        patientId: 'pat_1',
        timestamp: now.subtract(const Duration(days: 2)),
        height: 178,
        weight: 74.2,
        muac: 28.2,
        waistCircumference: 83,
        hipCircumference: 97,
        notes: 'Pre-operative check.',
        recordedBy: 'Dr. Emily Watson',
      ),
      AnthropometricMeasurement(
        id: 'anth_3',
        patientId: 'pat_3',
        timestamp: now.subtract(const Duration(days: 5)),
        height: 110,
        weight: 18.2,
        muac: 14.1,
        headCircumference: 51.5,
        notes: 'Pediatric triage assessment - well nourished.',
        recordedBy: 'Triage Nurse',
      ),
    ]);

    final p4 = Patient(
      id: 'pat_4',
      name: 'Maria Elena Gonzalez',
      dateOfBirth: DateTime(1974, 3, 30),
      nationalId: 'NID-74920183',
      gender: Gender.female,
      phoneNumbers: ['+52-55-9876-5432'],
      createdAt: now.subtract(const Duration(days: 5)),
      updatedAt: now,
    );

    final p5 = Patient(
      id: 'pat_5',
      name: 'Alex J. Mercer',
      dateOfBirth: DateTime(2001, 7, 18),
      nationalId: 'NID-10293847',
      gender: Gender.other,
      phoneNumbers: ['+1-555-8839'],
      createdAt: now.subtract(const Duration(days: 10)),
      updatedAt: now.subtract(const Duration(days: 3)),
    );

    final p6 = Patient(
      id: 'pat_6',
      name: 'Liam (Infant)',
      dateOfBirth: now.subtract(const Duration(days: 90)),
      nationalId: 'NID-99990001',
      gender: Gender.male,
      phoneNumbers: ['+1-555-9090'],
      createdAt: now.subtract(const Duration(days: 3)),
      updatedAt: now.subtract(const Duration(days: 3)),
    );

    final p7 = Patient(
      id: 'pat_7',
      name: 'Mia (Newborn)',
      dateOfBirth: now.subtract(const Duration(days: 5)),
      nationalId: 'NID-99990002',
      gender: Gender.female,
      phoneNumbers: ['+1-555-8080'],
      createdAt: now.subtract(const Duration(days: 1)),
      updatedAt: now.subtract(const Duration(days: 1)),
    );

    _patients.addAll([p1, p2, p3, p4, p5, p6, p7]);

    // Generate Encounters
    // Johnathan Doe (pat_1): OPD Visit & Scheduled Surgery
    _encounters.addAll([
      ClinicalService(
        id: 'enc_1_1',
        patientId: 'pat_1',
        type: ServiceType.opd,
        timestamp: now.subtract(const Duration(days: 10)),
      ),
      ClinicalService(
        id: 'enc_1_2',
        patientId: 'pat_1',
        type: ServiceType.admission,
        isDaycare: true,
        timestamp: now.subtract(const Duration(days: 2)),
        wardNumber: 'Male Surgical Ward',
        bedNumber: 'Bed 04',
      ),
    ]);

    // Fatima Al-Farsi (pat_2): ER Visit & Completed Surgery
    _encounters.addAll([
      ClinicalService(
        id: 'enc_2_1',
        patientId: 'pat_2',
        type: ServiceType.er,
        timestamp: now.subtract(const Duration(days: 3)),
      ),
    ]);

    // Seed mock clinical entries for enc_2_1
    final initialEntriesEnc21 = [
      ClinicalEntry(
        id: 'entry_2_1_1',
        encounterId: 'enc_2_1',
        patientId: 'pat_2',
        type: ClinicalEntryType.initialAssessment,
        authorId: 'user_doc_1',
        authorName: 'Dr. Mohammed Issa',
        authorRole: 'Emergency Medicine',
        authorDepartment: 'Emergency Department',
        createdAt: now.subtract(const Duration(days: 3, hours: 2)),
        initialAssessment: InitialAssessmentData(
          chiefComplaint:
              'Acute right lower quadrant abdominal pain, nausea, fever.',
          hpi:
              'Patient reports sharp pain starting around umbilical area 12 hours ago, radiating to RLQ. Accompanied by 2 episodes of non-bilious vomiting.',
          pastMedicalHistory: 'No prior surgeries. History of mild asthma.',
          allergies: 'NKDA (No Known Drug Allergies)',
          currentMedications: 'Albuterol inhaler PRN',
          physicalExam: PhysicalExamData(
            generalAppearance:
                'Alert, in moderate acute distress due to abdominal pain.',
            vitalsReference: 'BP: 105/65, HR: 110, Temp: 38.9°C',
            systemExam: {
              'Abdominal':
                  'Marked tenderness at McBurney point, localized guarding, positive Rovsing sign.',
              'Cardiovascular': 'Tachycardic, S1 S2 normal, no murmurs.',
              'Respiratory': 'Clear to auscultation bilaterally.',
            },
          ),
          initialImpression: 'High clinical suspicion for Acute Appendicitis.',
          differentialDiagnosis:
              'Acute appendicitis, Mesenteric adenitis, Ovarian torsion.',
        ),
      ),
      ClinicalEntry(
        id: 'entry_2_1_2',
        encounterId: 'enc_2_1',
        patientId: 'pat_2',
        type: ClinicalEntryType.diagnosis,
        authorId: 'user_doc_1',
        authorName: 'Dr. Mohammed Issa',
        authorRole: 'Emergency Medicine',
        authorDepartment: 'Emergency Department',
        createdAt: now.subtract(const Duration(days: 3, hours: 1, minutes: 45)),
        diagnosis: DiagnosisData(
          diagnosisName: 'Acute Appendicitis',
          icd10Code: 'K35.80',
          status: DiagnosisStatus.working,
          priority: DiagnosisPriority.primary,
          notes: 'Alvarado score 8/10. Urgent surgical consultation requested.',
        ),
      ),
      ClinicalEntry(
        id: 'entry_2_1_3',
        encounterId: 'enc_2_1',
        patientId: 'pat_2',
        type: ClinicalEntryType.consultation,
        authorId: 'user_doc_1',
        authorName: 'Dr. Mohammed Issa',
        authorRole: 'Emergency Medicine',
        authorDepartment: 'Emergency Department',
        createdAt: now.subtract(const Duration(days: 3, hours: 1, minutes: 30)),
        consultation: ConsultationData(
          specialty: 'General Surgery',
          consultantName: 'Dr. Ahmad',
          reasonForConsultation: 'Evaluation for emergency appendectomy.',
          assessment:
              'Agreed with emergency physician assessment. Clinical and ultrasound findings consistent with acute non-perforated appendicitis.',
          recommendations:
              'Proceed directly to Operating Room for urgent laparoscopic appendectomy. Keep NPO.',
          followUpRequired: true,
          followUpDetails: 'Post-operative ward rounds tomorrow morning.',
          status: ConsultationStatus.completed,
        ),
      ),
      ClinicalEntry(
        id: 'entry_2_1_4',
        encounterId: 'enc_2_1',
        patientId: 'pat_2',
        type: ClinicalEntryType.diagnosis,
        authorId: 'user_doc_2',
        authorName: 'Dr. Ahmad',
        authorRole: 'General Surgery',
        authorDepartment: 'General Surgery',
        createdAt: now.subtract(const Duration(days: 3, hours: 1, minutes: 10)),
        diagnosis: DiagnosisData(
          diagnosisName: 'Acute Appendicitis',
          icd10Code: 'K35.80',
          status: DiagnosisStatus.confirmed,
          priority: DiagnosisPriority.primary,
          notes: 'Confirmed by ultrasound and clinical examination.',
        ),
      ),
      ClinicalEntry(
        id: 'entry_2_1_5',
        encounterId: 'enc_2_1',
        patientId: 'pat_2',
        type: ClinicalEntryType.planOrders,
        authorId: 'user_doc_2',
        authorName: 'Dr. Ahmad',
        authorRole: 'General Surgery',
        authorDepartment: 'General Surgery',
        createdAt: now.subtract(const Duration(days: 3, hours: 1)),
        planOrders: PlanOrdersData(
          medications: [
            MedicationOrderItem(
              drug: 'Cefazolin',
              dose: '2g',
              route: 'IV',
              frequency: 'Pre-op single dose',
              duration: '1 dose',
            ),
            MedicationOrderItem(
              drug: 'Metronidazole',
              dose: '500mg',
              route: 'IV',
              frequency: 'Q8H',
              duration: '24 hours',
            ),
            MedicationOrderItem(
              drug: 'Normal Saline 0.9%',
              dose: '1000 mL',
              route: 'IV',
              frequency: '125 mL/hr',
              duration: 'Continuous',
            ),
          ],
          investigations: InvestigationOrdersData(
            labOrders: [
              'CBC with Differential',
              'C-Reactive Protein (CRP)',
              'Basic Metabolic Panel',
              'Urinalysis',
            ],
            imagingOrders: ['Abdominal Ultrasound'],
          ),
          procedures: ProcedureOrdersData(
            bedsideProcedures: ['Peripheral IV Cannulation (18G)'],
            surgicalProcedures: ['Laparoscopic Appendectomy'],
          ),
          nursingInstructions:
              'NPO strictly. Monitor vitals Q15M until transfer to OR. Administer pre-op antibiotics.',
          followUpPlan: 'Post-op recovery in Female Surgical Ward.',
          admissionDispositionPlan:
              'Admit to Female Surgical Ward post-operatively.',
        ),
      ),
    ];
    _clinicalEntries.addAll(initialEntriesEnc21);

    _encounters.addAll([
      ClinicalService(
        id: 'enc_2_2',
        patientId: 'pat_2',
        type: ServiceType.admission,
        isDaycare: true,
        timestamp: now.subtract(const Duration(days: 3)),
        wardNumber: 'Female Surgical Ward',
        bedNumber: 'Bed 12',
      ),
    ]);

    // Kenji Tanaka (pat_3): Admission & Discharge
    _encounters.addAll([
      ClinicalService(
        id: 'enc_3_1',
        patientId: 'pat_3',
        type: ServiceType.admission,
        timestamp: now.subtract(const Duration(days: 8)),
        admissionDateTime: now.subtract(const Duration(days: 8)),
        dischargeDateTime: now.subtract(const Duration(days: 3)),
        wardNumber: 'Medical Ward C',
        bedNumber: 'Bed 214',
      ),
    ]);

    // Maria Elena Gonzalez (pat_4): Scheduled Surgery & Vitals log
    _encounters.addAll([
      ClinicalService(
        id: 'enc_4_1',
        patientId: 'pat_4',
        type: ServiceType.opd,
        timestamp: now.subtract(const Duration(days: 1)),
      ),
      ClinicalService(
        id: 'enc_4_2',
        patientId: 'pat_4',
        type: ServiceType.admission,
        isDaycare: true,
        timestamp: now.subtract(const Duration(minutes: 30)),
        wardNumber: 'Pediatric ICU',
        bedNumber: 'Bed 02',
      ),
    ]);

    _vitals.addAll([
      VitalEntry(
        id: 'vital_1_1',
        patientId: 'pat_1',
        encounterId: 'enc_1_1',
        timestamp: now.subtract(const Duration(days: 10)),
        bloodPressure: '130/85',
        heartRate: 78,
        temperature: 37.1,
        weight: 82.5,
        takenBy: 'Nurse Clara Barton',
      ),
      VitalEntry(
        id: 'vital_2_1',
        patientId: 'pat_2',
        encounterId: 'enc_2_1',
        timestamp: now.subtract(const Duration(days: 3)),
        bloodPressure: '105/65',
        heartRate: 110,
        temperature: 38.9,
        weight: 61.2,
        takenBy: 'Nurse Alice',
      ),
      VitalEntry(
        id: 'vital_3_1',
        patientId: 'pat_3',
        encounterId: 'enc_3_1',
        timestamp: now.subtract(const Duration(days: 8)),
        bloodPressure: '145/95',
        heartRate: 85,
        temperature: 36.6,
        weight: 77.0,
        takenBy: 'Nurse Clara Barton',
      ),
      VitalEntry(
        id: 'vital_4_1',
        patientId: 'pat_4',
        encounterId: 'enc_4_1',
        timestamp: now.subtract(const Duration(days: 1)),
        bloodPressure: '122/80',
        heartRate: 72,
        temperature: 36.8,
        weight: 69.4,
        takenBy: 'Nurse Alice',
      ),
    ]);

    _surgicalRecords.addAll([
      SurgeryActionOrder(
        id: 'surg_1',
        patientId: 'pat_1',
        encounterId: 'enc_1_2',
        planId: '',
        requestedBy: 'Dr. Emily Watson',
        createdAt: now.subtract(const Duration(days: 2)),
        updatedAt: now.subtract(const Duration(days: 2)),
        status: SurgeryStatus.pending.name,
        priority: ActionPriority.routine,
        preferredDate: now.add(const Duration(hours: 3)),
        operatingRoom: 'ot_1',
        operatingSurgeon: 'Dr. Emily Watson',
        assistantSurgeon: 'Dr. Marcus Vance',
        scrubNurse: 'Nurse Sarah Connor',
        circulatingNurse: 'Nurse Alex Miller',
        anesthesiaDoctor: 'Dr. Sarah Carter',
        anesthesiaTechnician: 'Tech David Ray',
        procedureName: 'Inguinal Hernia Repair (Herniorrhaphy)',
        preOpDiagnosis: 'Right indirect inguinal hernia',
      ),
      SurgeryActionOrder(
        id: 'surg_2',
        patientId: 'pat_2',
        encounterId: 'enc_2_2',
        planId: '',
        requestedBy: 'Dr. Emily Watson',
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 3)),
        status: SurgeryStatus.completed.name,
        priority: ActionPriority.routine,
        preferredDate: now.subtract(const Duration(days: 3, hours: 2)),
        operatingRoom: 'ot_1',
        operatingSurgeon: 'Dr. Emily Watson',
        assistantSurgeon: 'Dr. John Miller',
        scrubNurse: 'Nurse Laura Croft',
        circulatingNurse: 'Nurse Ben Kenobi',
        anesthesiaDoctor: 'Dr. Sarah Carter',
        anesthesiaTechnician: 'Tech James Logan',
        anesthesiaType: 'General Anesthesia (Intubation)',
        patientPosition: 'Supine',
        procedureName: 'Laparoscopic Appendectomy',
        preOpDiagnosis: 'Acute appendicitis',
        postOpDiagnosis: 'Gangrenous appendicitis, localized peritonitis',
        findings:
            'Inflamed gangrenous appendiceal tip with localized seropurulent fluid in the right iliac fossa.',
        procedureDescription:
            'Standard 3-port laparoscopic entry. Division of mesoappendix using harmonic scalpel. Endoloop double-ligation at appendiceal base. Extraction via endobag and warm saline irrigation.',
        postOpPlan:
            'NPO for 6 hrs, IV Ceftriaxone + Metronidazole, vital signs q2h, early ambulation tomorrow morning.',
        surgicalNotes:
            'Surgically successful. Minimal blood loss (<20ml). Extubated smoothly in recovery room.',
      ),
      SurgeryActionOrder(
        id: 'surg_3',
        patientId: 'pat_4',
        encounterId: 'enc_4_2',
        planId: '',
        requestedBy: 'Dr. Emily Watson',
        createdAt: now.subtract(const Duration(minutes: 30)),
        updatedAt: now.subtract(const Duration(minutes: 30)),
        status: SurgeryStatus.called.name,
        priority: ActionPriority.urgent,
        preferredDate: now.add(const Duration(minutes: 45)),
        operatingRoom: 'ot_2',
        operatingSurgeon: 'Dr. Emily Watson',
        assistantSurgeon: 'Dr. Marcus Vance',
        scrubNurse: 'Nurse Mary Jane',
        circulatingNurse: 'Nurse Peter Parker',
        anesthesiaDoctor: 'Dr. Sarah Carter',
        anesthesiaTechnician: 'Tech Bruce Wayne',
        anesthesiaType: 'General Anesthesia',
        procedureName: 'Laparoscopic Cholecystectomy',
        preOpDiagnosis: 'Symptomatic cholelithiasis, chronic cholecystitis',
      ),
    ]);

    _labRequests.addAll([
      LabActionOrder(
        id: 'lab_1',
        patientId: 'pat_1',
        encounterId: 'enc_1_1',
        planId: '',
        requestedBy: 'Clinician',
        createdAt: now.subtract(const Duration(days: 10)),
        updatedAt: now.subtract(const Duration(days: 10)),
        tests: ['CBC', 'Electrolytes (Full Panel)'],
        status: 'completed',
        result: 'WBC slightly elevated, Electrolytes within normal limits.',
        testResults: {
          'CBC':
              'WBC: 11.2 x10³/µL | RBC: 4.8 x10⁶/µL | Hb: 14.2 g/dL | PLT: 250 x10³/µL',
          'Electrolytes (Full Panel)':
              'Na: 139, K: 4.1, Cl: 101, HCO3: 24 mmol/L',
        },
        completedAt: now.subtract(const Duration(days: 10, hours: 2)),
      ),
      LabActionOrder(
        id: 'lab_2',
        patientId: 'pat_2',
        encounterId: 'enc_2_1',
        planId: '',
        requestedBy: 'Clinician',
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 3)),
        tests: ['CBC', 'Blood group'],
        status: 'completed',
        result: 'Blood Group O Positive.',
        testResults: {
          'CBC': 'WBC: 14.5 x10³/µL | Neut: 82%',
          'Blood group': 'O Positive',
        },
        completedAt: now.subtract(const Duration(days: 3, hours: 1)),
      ),
    ]);

    _radiologyRequests.addAll([
      RadiologyActionOrder(
        id: 'rad_1',
        patientId: 'pat_1',
        encounterId: 'enc_1_1',
        planId: '',
        requestedBy: 'Clinician',
        createdAt: now.subtract(const Duration(days: 10)),
        updatedAt: now.subtract(const Duration(days: 10)),
        modality: 'X-Ray',
        bodySite: 'Chest X-Ray',
        tests: ['Chest X-Ray'],
        status: 'completed',
        reportSummary: 'Clear lung fields. No acute cardiopulmonary abnormality.',
        completedAt: now.subtract(const Duration(days: 10, hours: 3)),
      ),
      RadiologyActionOrder(
        id: 'rad_2',
        patientId: 'pat_2',
        encounterId: 'enc_2_1',
        planId: '',
        requestedBy: 'Clinician',
        createdAt: now.subtract(const Duration(days: 3)),
        updatedAt: now.subtract(const Duration(days: 3)),
        modality: 'Ultrasound',
        bodySite: 'Abdominal Ultrasound',
        tests: ['Abdominal Ultrasound'],
        status: 'completed',
        reportSummary:
            'Non-compressible, aperistaltic appendiceal structure measuring 8.5 mm with periappendiceal fat stranding, consistent with acute appendicitis.',
        completedAt: now.subtract(const Duration(days: 3, hours: 1)),
      ),
    ]);
  }

  @override
  Stream<List<Patient>> getPatientsStream() async* {
    yield _patients;
    yield* _patients.stream;
  }

  @override
  Future<List<Patient>> getPatientsOnce() async {
    return _patients.toList();
  }

  @override
  Future<String> addPatient(Patient patient) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final newId = 'pat_${DateTime.now().millisecondsSinceEpoch}';
    final patientWithId = patient.copyWith(id: newId);
    _patients.insert(0, patientWithId);
    _patients.refresh();
    return newId;
  }

  @override
  Future<void> updatePatient(Patient patient) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _patients.indexWhere((p) => p.id == patient.id);
    if (idx != -1) {
      _patients[idx] = patient.copyWith(updatedAt: DateTime.now());
      _patients.refresh();
    }
  }

  @override
  Stream<List<ClinicalService>> getEncountersStream(String patientId) async* {
    // Filter encounters
    List<ClinicalService> filter() =>
        _encounters.where((e) => e.patientId == patientId).toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));

    yield filter();

    // Listen to encounters updates
    await for (final _ in _encounters.stream) {
      yield filter();
    }
  }

  @override
  Future<String> addEncounter(ClinicalService encounter) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final newId = 'enc_${DateTime.now().millisecondsSinceEpoch}';
    final encounterWithId = encounter.copyWith(id: newId);
    _encounters.insert(0, encounterWithId);

    // Trigger update on patient updatedAt
    final patIdx = _patients.indexWhere((p) => p.id == encounter.patientId);
    if (patIdx != -1) {
      _patients[patIdx] = _patients[patIdx].copyWith(updatedAt: DateTime.now());
      _patients.refresh();
    }
    _encounters.refresh();

    return newId;
  }

  @override
  Future<void> updateEncounter(ClinicalService encounter) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _encounters.indexWhere((e) => e.id == encounter.id);
    if (idx != -1) {
      _encounters[idx] = encounter;

      // Update patient updatedAt
      final patIdx = _patients.indexWhere((p) => p.id == encounter.patientId);
      if (patIdx != -1) {
        _patients[patIdx] = _patients[patIdx].copyWith(
          updatedAt: DateTime.now(),
        );
        _patients.refresh();
      }
      _encounters.refresh();
    }
  }

  @override
  Future<void> deleteEncounter(String encounterId) async {
    await Future.delayed(const Duration(milliseconds: 200));
    _encounters.removeWhere((e) => e.id == encounterId);
    _clinicalEntries.removeWhere((e) => e.encounterId == encounterId);
    _encounters.refresh();
    _clinicalEntries.refresh();
  }

  @override
  Stream<List<ClinicalEntry>> getClinicalEntriesStream(
    String encounterId,
  ) async* {
    List<ClinicalEntry> filter() =>
        _clinicalEntries.where((e) => e.encounterId == encounterId).toList()
          ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

    yield filter();

    await for (final _ in _clinicalEntries.stream) {
      yield filter();
    }
  }

  @override
  Future<String> addClinicalEntry(ClinicalEntry entry) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final id = entry.id.isNotEmpty
        ? entry.id
        : 'entry_${DateTime.now().millisecondsSinceEpoch}';
    final newEntry = entry.copyWith(id: id);
    _clinicalEntries.add(newEntry);
    _clinicalEntries.refresh();
    return id;
  }

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final index = _clinicalEntries.indexWhere((e) => e.id == entry.id);
    if (index != -1) {
      final existing = _clinicalEntries[index];
      final historySnapshot = existing.copyWith(editHistory: []);
      final updatedHistory = [...existing.editHistory, historySnapshot];

      final newVersionEntry = entry.copyWith(
        version: existing.version + 1,
        previousVersionId: existing.id,
        updatedAt: DateTime.now(),
        editHistory: updatedHistory,
      );
      _clinicalEntries[index] = newVersionEntry;
      _clinicalEntries.refresh();
    }
  }

  @override
  Future<void> deleteClinicalEntry(String entryId) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final match = _clinicalEntries.firstWhereOrNull((e) => e.id == entryId);
    if (match != null) {
      _clinicalEntries.removeWhere((e) => e.id == entryId);
      _clinicalEntries.refresh();
    }
  }

  @override
  Stream<List<VitalEntry>> getVitalsForEncounterStream(
    String encounterId,
  ) async* {
    List<VitalEntry> filter() =>
        _vitals.where((v) => v.encounterId == encounterId).toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    yield filter();
    await for (final _ in _vitals.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<VitalEntry>> getVitalsForPatientStream(String patientId) async* {
    List<VitalEntry> filter() =>
        _vitals.where((v) => v.patientId == patientId).toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    yield filter();
    await for (final _ in _vitals.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<VitalEntry>> getAllVitalsStream() async* {
    List<VitalEntry> filter() =>
        _vitals.toList()..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    yield filter();
    await for (final _ in _vitals.stream) {
      yield filter();
    }
  }

  @override
  Future<String> addVitalEntry(VitalEntry entry) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final id = entry.id.isNotEmpty
        ? entry.id
        : 'vital_${DateTime.now().millisecondsSinceEpoch}';
    final newEntry = entry.copyWith(id: id);
    _vitals.add(newEntry);
    return id;
  }

  @override
  Future<void> updateVitalEntry(VitalEntry entry) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final index = _vitals.indexWhere((v) => v.id == entry.id);
    if (index != -1) {
      _vitals[index] = entry.copyWith(updatedAt: DateTime.now());
    }
  }

  @override
  Future<void> deleteVitalEntry(String vitalId) async {
    await Future.delayed(const Duration(milliseconds: 200));
    _vitals.removeWhere((v) => v.id == vitalId);
  }

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalQueueStream() async* {
    List<SurgeryActionOrder> filterSurgeries() {
      final list = _surgicalRecords.toList();
      list.sort((a, b) => b.scheduledDateTime.compareTo(a.scheduledDateTime));
      return list;
    }

    yield filterSurgeries();

    await for (final _ in _surgicalRecords.stream) {
      yield filterSurgeries();
    }
  }

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalRecordsForEncounter(
    String encounterId,
  ) async* {
    List<SurgeryActionOrder> filter() =>
        _surgicalRecords.where((s) => s.encounterId == encounterId).toList();
    yield filter();
    await for (final _ in _surgicalRecords.stream) {
      yield filter();
    }
  }

  @override
  Future<String> addSurgicalRecord(SurgeryActionOrder record) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final id = record.id.isEmpty
        ? 'surg_${DateTime.now().millisecondsSinceEpoch}'
        : record.id;
    _surgicalRecords.add(record);
    return id;
  }

  @override
  Future<void> updateSurgicalRecord(SurgeryActionOrder record) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _surgicalRecords.indexWhere((s) => s.id == record.id);
    if (idx != -1) {
      _surgicalRecords[idx] = record;
    }
  }

  @override
  Future<void> updateSurgeryAnesthesia(
    String surgeryId,
    AnesthesiaRecord record,
  ) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _surgicalRecords.indexWhere((s) => s.id == surgeryId);
    if (idx != -1) {
      _surgicalRecords[idx] = _surgicalRecords[idx].copyWith(
        anesthesiaRecord: record,
        updatedAt: DateTime.now(),
      );
    }
  }

  @override
  Future<void> updateSurgeryNursing(
    String surgeryId,
    NursingRecord record,
  ) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _surgicalRecords.indexWhere((s) => s.id == surgeryId);
    if (idx != -1) {
      _surgicalRecords[idx] = _surgicalRecords[idx].copyWith(
        nursingRecord: record,
        updatedAt: DateTime.now(),
      );
    }
  }

  @override
  Future<void> updateSurgeryOpReport(
    String surgeryId,
    OperativeReport report,
  ) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _surgicalRecords.indexWhere((s) => s.id == surgeryId);
    if (idx != -1) {
      _surgicalRecords[idx] = _surgicalRecords[idx].copyWith(
        operativeReport: report,
        updatedAt: DateTime.now(),
      );
    }
  }

  @override
  Future<void> deleteSurgicalRecord(String recordId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _surgicalRecords.removeWhere((s) => s.id == recordId);
  }

  @override
  Stream<List<ClinicalService>> getAllEncountersStream() async* {
    yield _encounters;
    await for (final _ in _encounters.stream) {
      yield _encounters;
    }
  }

  @override
  Stream<List<Ward>> getWardsStream() async* {
    yield _wards;
    await for (final _ in _wards.stream) {
      yield _wards;
    }
  }

  @override
  Future<String> addWard(Ward ward) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final id = 'ward_${DateTime.now().millisecondsSinceEpoch}';
    final newWard = ward.copyWith(id: id);
    _wards.add(newWard);
    return id;
  }

  @override
  Future<void> updateWard(Ward ward) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _wards.indexWhere((w) => w.id == ward.id);
    if (idx != -1) {
      _wards[idx] = ward;
    }
  }

  @override
  Future<void> deleteWard(String wardId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _wards.removeWhere((w) => w.id == wardId);
  }

  @override
  Stream<List<OperationTheater>> getOTsStream() async* {
    yield _operationTheaters;
    await for (final _ in _operationTheaters.stream) {
      yield _operationTheaters;
    }
  }

  @override
  Future<String> addOT(OperationTheater ot) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final id = 'ot_${DateTime.now().millisecondsSinceEpoch}';
    final newOT = ot.copyWith(id: id);
    _operationTheaters.add(newOT);
    return id;
  }

  @override
  Future<void> updateOT(OperationTheater ot) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _operationTheaters.indexWhere((o) => o.id == ot.id);
    if (idx != -1) {
      _operationTheaters[idx] = ot;
    }
  }

  @override
  Future<void> deleteOT(String otId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _operationTheaters.removeWhere((o) => o.id == otId);
  }

  @override
  Stream<List<AnthropometricMeasurement>> getAnthropometricsStream(
    String patientId,
  ) async* {
    List<AnthropometricMeasurement> filter() {
      final list = _anthropometrics
          .where((a) => a.patientId == patientId)
          .toList();
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return list;
    }

    yield filter();

    await for (final _ in _anthropometrics.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<AnthropometricMeasurement>> getEncounterAnthropometricsStream(
    String encounterId,
  ) async* {
    List<AnthropometricMeasurement> filter() {
      final list = _anthropometrics
          .where((a) => a.encounterId == encounterId)
          .toList();
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return list;
    }

    yield filter();

    await for (final _ in _anthropometrics.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<AnthropometricMeasurement>> getAllAnthropometricsStream() async* {
    List<AnthropometricMeasurement> getAll() {
      final list = List<AnthropometricMeasurement>.from(_anthropometrics);
      list.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return list;
    }

    yield getAll();

    await for (final _ in _anthropometrics.stream) {
      yield getAll();
    }
  }

  @override
  Future<String> addAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  ) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final id = measurement.id.isEmpty
        ? 'anth_${DateTime.now().millisecondsSinceEpoch}'
        : measurement.id;
    final newMeasurement = measurement.copyWith(id: id);
    _anthropometrics.add(newMeasurement);
    return id;
  }

  @override
  Future<void> updateAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  ) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _anthropometrics.indexWhere((a) => a.id == measurement.id);
    if (idx != -1) {
      _anthropometrics[idx] = measurement;
      _anthropometrics.refresh();
    }
  }

  @override
  Future<void> deleteAnthropometricMeasurement(String id) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _anthropometrics.removeWhere((a) => a.id == id);
  }

  @override
  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() async* {
    yield _outpatientClinics;
    await for (final _ in _outpatientClinics.stream) {
      yield _outpatientClinics;
    }
  }

  @override
  Future<String> addOutpatientClinic(OutpatientClinic clinic) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final id = 'clinic_${DateTime.now().millisecondsSinceEpoch}';
    final newClinic = clinic.copyWith(id: id);
    _outpatientClinics.add(newClinic);
    return id;
  }

  @override
  Future<void> updateOutpatientClinic(OutpatientClinic clinic) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _outpatientClinics.indexWhere((c) => c.id == clinic.id);
    if (idx != -1) {
      _outpatientClinics[idx] = clinic;
    }
  }

  @override
  Future<void> deleteOutpatientClinic(String clinicId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _outpatientClinics.removeWhere((c) => c.id == clinicId);
  }

  // Lab Requests
  @override
  Stream<List<LabActionOrder>> getAllLabRequestsStream() async* {
    yield _labRequests;
    await for (final _ in _labRequests.stream) {
      yield _labRequests;
    }
  }

  @override
  Stream<List<LabActionOrder>> getLabRequestsForEncounterStream(
    String encounterId,
  ) async* {
    List<LabActionOrder> filter() =>
        _labRequests.where((r) => r.encounterId == encounterId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    yield filter();
    await for (final _ in _labRequests.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<LabActionOrder>> getLabRequestsForPatientStream(
    String patientId,
  ) async* {
    List<LabActionOrder> filter() =>
        _labRequests.where((r) => r.patientId == patientId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    yield filter();
    await for (final _ in _labRequests.stream) {
      yield filter();
    }
  }

  @override
  Future<String> addLabRequest(LabActionOrder request) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final id = request.id.isEmpty
        ? 'lab_${DateTime.now().millisecondsSinceEpoch}'
        : request.id;
    _labRequests.add(request);
    return id;
  }

  @override
  Future<void> updateLabRequest(LabActionOrder request) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _labRequests.indexWhere((r) => r.id == request.id);
    if (idx != -1) {
      _labRequests[idx] = request;
    }
  }

  @override
  Future<void> deleteLabRequest(String requestId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _labRequests.removeWhere((r) => r.id == requestId);
  }

  // Radiology Requests
  @override
  Stream<List<RadiologyActionOrder>> getAllRadiologyRequestsStream() async* {
    yield _radiologyRequests;
    await for (final _ in _radiologyRequests.stream) {
      yield _radiologyRequests;
    }
  }

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForEncounterStream(
    String encounterId,
  ) async* {
    List<RadiologyActionOrder> filter() =>
        _radiologyRequests.where((r) => r.encounterId == encounterId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    yield filter();
    await for (final _ in _radiologyRequests.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForPatientStream(
    String patientId,
  ) async* {
    List<RadiologyActionOrder> filter() =>
        _radiologyRequests.where((r) => r.patientId == patientId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    yield filter();
    await for (final _ in _radiologyRequests.stream) {
      yield filter();
    }
  }

  @override
  Future<String> addRadiologyRequest(RadiologyActionOrder request) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final id = request.id.isEmpty
        ? 'rad_${DateTime.now().millisecondsSinceEpoch}'
        : request.id;
    _radiologyRequests.add(request);
    return id;
  }

  @override
  Future<void> updateRadiologyRequest(RadiologyActionOrder request) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _radiologyRequests.indexWhere((r) => r.id == request.id);
    if (idx != -1) {
      _radiologyRequests[idx] = request;
    }
  }

  @override
  Future<void> deleteRadiologyRequest(String requestId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _radiologyRequests.removeWhere((r) => r.id == requestId);
  }

  // Diagnosis Module
  @override
  Stream<List<DiagnosisModel>> getDiagnosesForEncounterStream(
    String encounterId,
  ) async* {
    List<DiagnosisModel> filter() =>
        _diagnoses.where((d) => d.encounterId == encounterId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    yield filter();
    await for (final _ in _diagnoses.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<DiagnosisModel>> getDiagnosesForPatientStream(
    String patientId,
  ) async* {
    List<DiagnosisModel> filter() =>
        _diagnoses.where((d) => d.patientId == patientId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    yield filter();
    await for (final _ in _diagnoses.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<DiagnosisModel>> getChronicProblemsForPatientStream(
    String patientId,
  ) async* {
    List<DiagnosisModel> filter() =>
        _diagnoses
            .where(
              (d) =>
                  d.patientId == patientId &&
                  d.scope == DiagnosisScope.chronicProblem,
            )
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    yield filter();
    await for (final _ in _diagnoses.stream) {
      yield filter();
    }
  }

  @override
  Future<DiagnosisModel?> getDiagnosisById(String id) async {
    final idx = _diagnoses.indexWhere((d) => d.id == id);
    if (idx == -1) return null;
    return _diagnoses[idx];
  }

  @override
  Future<String> addDiagnosis(DiagnosisModel diagnosis) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final id = diagnosis.id.isNotEmpty
        ? diagnosis.id
        : 'diag_${DateTime.now().millisecondsSinceEpoch}';
    final now = DateTime.now();
    final initialEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: diagnosis.diagnosedById,
      userName: diagnosis.diagnosedByName,
      userRole: diagnosis.diagnosedByRole,
      action: 'created',
      toStage: diagnosis.stage.name,
      toStatus: diagnosis.status.name,
      note: 'Initial diagnosis logged',
    );
    final modelToSave = diagnosis.copyWith(
      id: id,
      createdAt: now,
      updatedAt: now,
      history: [...diagnosis.history, initialEvent],
    );
    _diagnoses.add(modelToSave);
    _diagnoses.refresh();
    return id;
  }

  @override
  Future<void> updateDiagnosis(DiagnosisModel diagnosis) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final idx = _diagnoses.indexWhere((d) => d.id == diagnosis.id);
    if (idx != -1) {
      _diagnoses[idx] = diagnosis.copyWith(updatedAt: DateTime.now());
      _diagnoses.refresh();
    }
  }

  @override
  Future<void> updateDiagnosisLifecycle(
    String diagnosisId, {
    DiagnosisStage? stage,
    DiagnosisClinicalStatus? status,
    required String userId,
    required String userName,
    String? userRole,
    String? note,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _diagnoses.indexWhere((d) => d.id == diagnosisId);
    if (idx == -1) return;
    final current = _diagnoses[idx];
    final newStage = stage ?? current.stage;
    final newStatus = status ?? current.status;
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      userRole: userRole,
      action: 'lifecycle_changed',
      fromStage: current.stage.name,
      toStage: newStage.name,
      fromStatus: current.status.name,
      toStatus: newStatus.name,
      note: note ?? 'Stage/Status modified',
    );

    final isResolving =
        newStatus == DiagnosisClinicalStatus.resolved ||
        newStage == DiagnosisStage.ruledOut;

    _diagnoses[idx] = current.copyWith(
      stage: newStage,
      status: newStatus,
      updatedAt: now,
      resolutionDate: isResolving
          ? (current.resolutionDate ?? now)
          : current.resolutionDate,
      resolvedById: isResolving
          ? (current.resolvedById ?? userId)
          : current.resolvedById,
      resolvedByName: isResolving
          ? (current.resolvedByName ?? userName)
          : current.resolvedByName,
      resolvedAt: isResolving
          ? (current.resolvedAt ?? now)
          : current.resolvedAt,
      history: [...current.history, auditEvent],
    );
  }

  @override
  Future<void> attachChronicProblemToEncounter(
    String diagnosisId,
    String encounterId,
    String userId,
    String userName,
  ) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _diagnoses.indexWhere((d) => d.id == diagnosisId);
    if (idx == -1) return;
    final current = _diagnoses[idx];
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      action: 'attached_to_encounter',
      note: 'Attached to encounter: $encounterId',
    );

    _diagnoses[idx] = current.copyWith(
      encounterId: encounterId,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );
  }

  @override
  Future<void> convertEncounterToChronicProblem(
    String diagnosisId,
    String userId,
    String userName,
  ) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _diagnoses.indexWhere((d) => d.id == diagnosisId);
    if (idx == -1) return;
    final current = _diagnoses[idx];
    final now = DateTime.now();

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: userId,
      userName: userName,
      action: 'converted_to_chronic',
      note:
          'Converted encounter diagnosis to patient problem list (chronic condition)',
    );

    _diagnoses[idx] = current.copyWith(
      scope: DiagnosisScope.chronicProblem,
      stage: DiagnosisStage.chronicCondition,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );
  }

  @override
  Future<void> linkActivityToDiagnosis(
    String diagnosisId,
    String activityType,
    String activityId,
  ) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _diagnoses.indexWhere((d) => d.id == diagnosisId);
    if (idx == -1) return;
    final current = _diagnoses[idx];
    final now = DateTime.now();

    List<String> labs = List.from(current.linkedLabRequestIds);
    List<String> rads = List.from(current.linkedRadiologyRequestIds);
    List<String> meds = List.from(current.linkedMedicationOrderIds);
    List<String> procs = List.from(current.linkedProcedureIds);
    List<String> consults = List.from(current.linkedConsultationIds);
    List<String> surgeries = List.from(current.linkedSurgicalRecordIds);
    List<String> notes = List.from(current.linkedClinicalEntryIds);

    switch (activityType.toLowerCase()) {
      case 'lab':
        if (!labs.contains(activityId)) labs.add(activityId);
        break;
      case 'radiology':
        if (!rads.contains(activityId)) rads.add(activityId);
        break;
      case 'medication':
        if (!meds.contains(activityId)) meds.add(activityId);
        break;
      case 'procedure':
        if (!procs.contains(activityId)) procs.add(activityId);
        break;
      case 'consultation':
        if (!consults.contains(activityId)) consults.add(activityId);
        break;
      case 'surgery':
        if (!surgeries.contains(activityId)) surgeries.add(activityId);
        break;
      case 'note':
        if (!notes.contains(activityId)) notes.add(activityId);
        break;
    }

    final auditEvent = DiagnosisAuditEvent(
      eventId: 'evt_${now.millisecondsSinceEpoch}',
      timestamp: now,
      userId: 'system',
      userName: 'Clinician',
      action: 'linked_activity',
      note: 'Linked $activityType order/activity ($activityId)',
    );

    _diagnoses[idx] = current.copyWith(
      linkedLabRequestIds: labs,
      linkedRadiologyRequestIds: rads,
      linkedMedicationOrderIds: meds,
      linkedProcedureIds: procs,
      linkedConsultationIds: consults,
      linkedSurgicalRecordIds: surgeries,
      linkedClinicalEntryIds: notes,
      updatedAt: now,
      history: [...current.history, auditEvent],
    );
  }

  @override
  Future<void> deleteDiagnosis(String id) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _diagnoses.removeWhere((d) => d.id == id);
  }

  // -------------------------------------------------------------
  // Mock Clinical Plans & Actions
  // -------------------------------------------------------------
  final RxList<ClinicalPlan> _clinicalPlans = <ClinicalPlan>[].obs;
  final RxList<ClinicalAction> _clinicalActions = <ClinicalAction>[].obs;

  @override
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) {
    late StreamController<List<ClinicalPlan>> controller;
    StreamSubscription? sub;

    void emitLatest() {
      if (controller.isClosed) return;
      final list = _clinicalPlans.where((p) => p.encounterId == encounterId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(list);
    }

    controller = StreamController<List<ClinicalPlan>>.broadcast(
      onListen: () {
        sub = _clinicalPlans.stream.listen((_) => emitLatest());
        emitLatest();
      },
      onCancel: () {
        sub?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Stream<List<ClinicalPlan>> getPlansForPatientStream(String patientId) {
    late StreamController<List<ClinicalPlan>> controller;
    StreamSubscription? sub;

    void emitLatest() {
      if (controller.isClosed) return;
      final list = _clinicalPlans.where((p) => p.patientId == patientId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(list);
    }

    controller = StreamController<List<ClinicalPlan>>.broadcast(
      onListen: () {
        sub = _clinicalPlans.stream.listen((_) => emitLatest());
        emitLatest();
      },
      onCancel: () {
        sub?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final planId = plan.id.isEmpty ? 'plan_${DateTime.now().millisecondsSinceEpoch}' : plan.id;
    final now = DateTime.now();
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;

    final createdPlan = plan.copyWith(
      id: planId,
      createdBy: plan.createdBy.isNotEmpty && plan.createdBy != 'Clinician' ? plan.createdBy : (user?.name ?? 'Clinician'),
      createdById: plan.createdById ?? user?.uid,
      authorRole: plan.authorRole ?? user?.role.displayName,
      createdAt: now,
      updatedAt: now,
    );
    _clinicalPlans.add(createdPlan);

    for (int i = 0; i < actions.length; i++) {
      final act = actions[i];
      if (act is MedicationActionOrder) {
        await _processMockMedicationAction(act, planId, user?.name ?? 'Clinician');
        continue;
      }

      final actId = act.id.isEmpty ? 'act_${now.millisecondsSinceEpoch}_$i' : act.id;
      final map = act.toMap();
      map['id'] = actId;
      map['planId'] = planId;
      map['requestedBy'] = act.requestedBy.isNotEmpty ? act.requestedBy : (user?.name ?? 'Clinician');
      map['requestedById'] = act.requestedById ?? user?.uid;
      map['createdAt'] = now.toIso8601String();
      map['updatedAt'] = now.toIso8601String();
      final parsedAction = parseClinicalActionFromMap(map);
      _clinicalActions.add(parsedAction);
    }


    return planId;
  }

  Future<void> _processMockMedicationAction(MedicationActionOrder action, String planId, String clinicianName) async {
    final orderType = action.orderType.toLowerCase();
    final targetOrderId = action.toMedicationOrder().id.isNotEmpty
        ? action.toMedicationOrder().id
        : action.id;

    if (orderType == 'start') {
      final order = action.toMedicationOrder().copyWith(planId: planId);
      final newId = order.id.isEmpty ? 'med_${DateTime.now().millisecondsSinceEpoch}' : order.id;
      final savedOrder = order.copyWith(id: newId, status: MedicationOrderStatus.active);
      _medicationOrders.add(savedOrder);

      final occs = MedicationSchedulerService.calculateDoseOccurrences(savedOrder);
      if (occs.isNotEmpty) {
        _doseOccurrences.addAll(occs);
      }
      await logMedicationOrderAction(
        MedicationOrderActionLog(
          id: 'log_${DateTime.now().millisecondsSinceEpoch}',
          medicationOrderId: newId,
          medicationName: savedOrder.medicationName,
          actionType: MedicationOrderActionType.start,
          performedBy: clinicianName,
          performedAt: DateTime.now(),
          reason: 'Prescription started via clinical plan',
        ),
      );
    } else if (orderType == 'adjust') {
      final newOrder = action.toMedicationOrder().copyWith(planId: planId);
      final parentId = newOrder.parentOrderId ?? targetOrderId;
      if (parentId.isNotEmpty) {
        final origIdx = _medicationOrders.indexWhere((o) => o.id == parentId);
        if (origIdx != -1) {
          _medicationOrders[origIdx] = _medicationOrders[origIdx].copyWith(
            status: MedicationOrderStatus.discontinued,
            discontinuedAt: DateTime.now(),
            discontinueReason: 'Adjusted in clinical plan',
          );
        }
        final now = DateTime.now();
        for (int j = 0; j < _doseOccurrences.length; j++) {
          if (_doseOccurrences[j].medicationOrderId == parentId &&
              _doseOccurrences[j].scheduledDateTime.isAfter(now) &&
              _doseOccurrences[j].status == DoseOccurrenceStatus.scheduled) {
            _doseOccurrences[j] = _doseOccurrences[j].copyWith(status: DoseOccurrenceStatus.cancelled);
          }
        }
      }

      final newId = newOrder.id.isEmpty ? 'med_${DateTime.now().millisecondsSinceEpoch}' : newOrder.id;
      final savedOrder = newOrder.copyWith(id: newId, status: MedicationOrderStatus.active);
      _medicationOrders.add(savedOrder);

      final occs = MedicationSchedulerService.calculateDoseOccurrences(savedOrder);
      if (occs.isNotEmpty) {
        _doseOccurrences.addAll(occs);
      }
      await logMedicationOrderAction(
        MedicationOrderActionLog(
          id: 'log_${DateTime.now().millisecondsSinceEpoch}',
          medicationOrderId: newId,
          medicationName: savedOrder.medicationName,
          actionType: MedicationOrderActionType.adjust,
          performedBy: clinicianName,
          performedAt: DateTime.now(),
          reason: action.indication ?? 'Regimen adjusted in clinical plan',
        ),
      );
    } else if (orderType == 'hold') {
      if (targetOrderId.isNotEmpty) {
        final idx = _medicationOrders.indexWhere((o) => o.id == targetOrderId);
        if (idx != -1) {
          _medicationOrders[idx] = _medicationOrders[idx].copyWith(
            status: MedicationOrderStatus.onHold,
          );
        }
        await logMedicationOrderAction(
          MedicationOrderActionLog(
            id: 'log_${DateTime.now().millisecondsSinceEpoch}',
            medicationOrderId: targetOrderId,
            medicationName: action.medication,
            actionType: MedicationOrderActionType.hold,
            performedBy: clinicianName,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Placed on hold via clinical plan',
          ),
        );
      }
    } else if (orderType == 'resume') {
      if (targetOrderId.isNotEmpty) {
        final idx = _medicationOrders.indexWhere((o) => o.id == targetOrderId);
        if (idx != -1) {
          _medicationOrders[idx] = _medicationOrders[idx].copyWith(
            status: MedicationOrderStatus.active,
          );
        }
        await logMedicationOrderAction(
          MedicationOrderActionLog(
            id: 'log_${DateTime.now().millisecondsSinceEpoch}',
            medicationOrderId: targetOrderId,
            medicationName: action.medication,
            actionType: MedicationOrderActionType.resume,
            performedBy: clinicianName,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Resumed via clinical plan',
          ),
        );
      }
    } else if (orderType == 'stop') {
      if (targetOrderId.isNotEmpty) {
        final idx = _medicationOrders.indexWhere((o) => o.id == targetOrderId);
        if (idx != -1) {
          _medicationOrders[idx] = _medicationOrders[idx].copyWith(
            status: MedicationOrderStatus.discontinued,
            discontinuedAt: DateTime.now(),
            discontinueReason: action.indication ?? 'Discontinued via clinical plan',
          );
        }
        final now = DateTime.now();
        for (int j = 0; j < _doseOccurrences.length; j++) {
          if (_doseOccurrences[j].medicationOrderId == targetOrderId &&
              _doseOccurrences[j].scheduledDateTime.isAfter(now) &&
              _doseOccurrences[j].status == DoseOccurrenceStatus.scheduled) {
            _doseOccurrences[j] = _doseOccurrences[j].copyWith(status: DoseOccurrenceStatus.cancelled);
          }
        }
        await logMedicationOrderAction(
          MedicationOrderActionLog(
            id: 'log_${DateTime.now().millisecondsSinceEpoch}',
            medicationOrderId: targetOrderId,
            medicationName: action.medication,
            actionType: MedicationOrderActionType.stop,
            performedBy: clinicianName,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Discontinued via clinical plan',
          ),
        );
      }
    }
  }


  @override

  Future<void> updateClinicalPlan(ClinicalPlan plan) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _clinicalPlans.indexWhere((p) => p.id == plan.id);
    if (idx != -1) {
      _clinicalPlans[idx] = plan.copyWith(updatedAt: DateTime.now());
    }
  }

  @override
  Future<void> deleteClinicalPlan(String planId) async {
    await Future.delayed(const Duration(milliseconds: 200));
    _clinicalPlans.removeWhere((p) => p.id == planId);
    _clinicalActions.removeWhere((a) => a.planId == planId);
  }

  @override
  Future<String> ensureActivePlanForEncounter({
    required String patientId,
    required String encounterId,
    String? clinicianName,
  }) async {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final currentUserId = user?.uid;
    final currentUserName = user?.name ?? clinicianName ?? 'Dr. Clinician';

    final activePlans = _clinicalPlans.where(
      (p) => p.encounterId == encounterId && p.status == PlanStatus.active,
    ).toList();

    // Prefer an active plan authored by the current user for this encounter
    final userPlan = activePlans.firstWhereOrNull((p) =>
        (currentUserId != null && p.createdById == currentUserId) ||
        p.createdBy == currentUserName);

    if (userPlan != null) {
      return userPlan.id;
    }

    if (activePlans.isNotEmpty) {
      return activePlans.first.id;
    }

    final now = DateTime.now();
    final id = 'plan_${now.millisecondsSinceEpoch}';

    final newPlan = ClinicalPlan(
      id: id,
      patientId: patientId,
      encounterId: encounterId,
      title: 'Medication & Clinical Management Plan',
      planType: PlanType.initialManagement,
      summary: 'Auto-generated clinical action plan for encounter management',
      createdBy: user?.name ?? clinicianName ?? 'Dr. Clinician',
      createdById: user?.uid,
      authorRole: user?.role.displayName ?? 'Medical Doctor',
      createdAt: now,
      updatedAt: now,
      status: PlanStatus.active,
    );

    _clinicalPlans.add(newPlan);
    return id;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) {
    late StreamController<List<ClinicalAction>> controller;
    StreamSubscription? sub1;
    StreamSubscription? sub2;

    void emitLatest() {
      if (controller.isClosed) return;
      final planActions = _clinicalActions.where((a) => a.planId == planId).toList();
      final medOrders = _medicationOrders.where((m) => m.planId == planId);
      final combined = <ClinicalAction>[...planActions];
      for (final m in medOrders) {
        if (!combined.any((a) => a.id == m.id)) {
          combined.add(MedicationActionOrder.fromMedicationOrder(m));
        }
      }
      combined.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(combined);
    }

    controller = StreamController<List<ClinicalAction>>.broadcast(
      onListen: () {
        sub1 = _clinicalActions.stream.listen((_) => emitLatest());
        sub2 = _medicationOrders.stream.listen((_) => emitLatest());
        emitLatest();
      },
      onCancel: () {
        sub1?.cancel();
        sub2?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) {
    late StreamController<List<ClinicalAction>> controller;
    StreamSubscription? sub1;
    StreamSubscription? sub2;

    void emitLatest() {
      if (controller.isClosed) return;
      final encActions = _clinicalActions.where((a) => a.encounterId == encounterId).toList();
      final medOrders = _medicationOrders.where((m) => m.encounterId == encounterId);
      final combined = <ClinicalAction>[...encActions];
      for (final m in medOrders) {
        if (!combined.any((a) => a.id == m.id)) {
          combined.add(MedicationActionOrder.fromMedicationOrder(m));
        }
      }
      combined.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(combined);
    }

    controller = StreamController<List<ClinicalAction>>.broadcast(
      onListen: () {
        sub1 = _clinicalActions.stream.listen((_) => emitLatest());
        sub2 = _medicationOrders.stream.listen((_) => emitLatest());
        emitLatest();
      },
      onCancel: () {
        sub1?.cancel();
        sub2?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId) {
    late StreamController<List<ClinicalAction>> controller;
    StreamSubscription? sub1;
    StreamSubscription? sub2;

    void emitLatest() {
      if (controller.isClosed) return;
      final patActions = _clinicalActions.where((a) => a.patientId == patientId).toList();
      final medOrders = _medicationOrders.where((m) => m.patientId == patientId);
      final combined = <ClinicalAction>[...patActions];
      for (final m in medOrders) {
        if (!combined.any((a) => a.id == m.id)) {
          combined.add(MedicationActionOrder.fromMedicationOrder(m));
        }
      }
      combined.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(combined);
    }

    controller = StreamController<List<ClinicalAction>>.broadcast(
      onListen: () {
        sub1 = _clinicalActions.stream.listen((_) => emitLatest());
        sub2 = _medicationOrders.stream.listen((_) => emitLatest());
        emitLatest();
      },
      onCancel: () {
        sub1?.cancel();
        sub2?.cancel();
      },
    );

    return controller.stream;
  }


  @override
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _clinicalActions.indexWhere((a) => a.id == actionId);
    if (idx != -1) {
      final item = _clinicalActions[idx];
      final map = item.toMap();
      map['status'] = newStatus;
      map['updatedAt'] = DateTime.now().toIso8601String();
      if (newStatus == 'completed' || newStatus == 'reviewed' || newStatus == 'performed') {
        map['completedAt'] = DateTime.now().toIso8601String();
      }
      if (notes != null && notes.isNotEmpty) {
        map['technicianNotes'] = notes;
        map['consultantNotes'] = notes;
      }
      _clinicalActions[idx] = parseClinicalActionFromMap(map);
    }
  }

  // Medication Orders & MAR Mock Implementations
  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(String encounterId) {
    return _medicationOrders
        .stream
        .map((list) => list.where((m) => m.encounterId == encounterId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Future<List<MedicationOrder>> getMedicationOrdersForEncounterOnce(String encounterId) async {
    final list = _medicationOrders.where((m) => m.encounterId == encounterId).toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }


  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(String patientId) {
    return _medicationOrders
        .stream
        .map((list) => list.where((m) => m.patientId == patientId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Future<String> createMedicationOrder(MedicationOrder order) async {
    await Future.delayed(const Duration(milliseconds: 150));
    String planId = order.planId;
    if (planId.isEmpty) {
      planId = await ensureActivePlanForEncounter(
        patientId: order.patientId,
        encounterId: order.encounterId,
        clinicianName: order.prescribingClinician,
      );
    }

    final id = order.id.isEmpty ? 'med_${DateTime.now().millisecondsSinceEpoch}' : order.id;
    final created = order.copyWith(id: id, planId: planId);
    _medicationOrders.add(created);

    // Also bridge to _clinicalActions so Clinical Plan & Action Center displays it automatically
    final actIdx = _clinicalActions.indexWhere((a) => a.id == created.id);
    if (actIdx != -1) {
      _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(created);
    } else {
      _clinicalActions.add(MedicationActionOrder.fromMedicationOrder(created));
    }
    return id;
  }

  @override
  Future<void> updateMedicationOrder(MedicationOrder order) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final idx = _medicationOrders.indexWhere((m) => m.id == order.id);
    if (idx != -1) {
      _medicationOrders[idx] = order;
      final actIdx = _clinicalActions.indexWhere((a) => a.id == order.id);
      if (actIdx != -1) {
        _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(order);
      }
    }
  }

  @override
  Future<void> updateInfusionOrderState({
    required String orderId,
    required List<MedicationOrderStatus> requiredCurrentStatuses,
    required Map<String, dynamic> fields,
  }) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final idx = _medicationOrders.indexWhere((m) => m.id == orderId);
    if (idx == -1) {
      throw StateError('Medication order $orderId no longer exists.');
    }
    final existing = _medicationOrders[idx];
    if (requiredCurrentStatuses.isNotEmpty && !requiredCurrentStatuses.contains(existing.status)) {
      throw StateError(
        'Medication order status changed to ${existing.status.displayName} before this '
        'action could be applied — action not applied. Refresh and try again.',
      );
    }
    final merged = <String, dynamic>{...existing.toMap(), ...fields};
    final updated = MedicationOrder.fromMap(merged, docId: orderId);
    _medicationOrders[idx] = updated;
    final actIdx = _clinicalActions.indexWhere((a) => a.id == orderId);
    if (actIdx != -1) {
      _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(updated);
    }
  }

  @override
  Future<void> updateMedicationOrderStatus(
    String orderId,
    MedicationOrderStatus status, {
    String? clinicianName,
    String? reason,
    String? planId,
  }) async {
    await Future.delayed(const Duration(milliseconds: 150));
    final idx = _medicationOrders.indexWhere((m) => m.id == orderId);
    if (idx != -1) {
      final current = _medicationOrders[idx];
      final now = DateTime.now();
      final isEnded = status == MedicationOrderStatus.discontinued || status == MedicationOrderStatus.completed;
      final updated = current.copyWith(
        status: status,
        planId: (planId != null && planId.isNotEmpty) ? planId : current.planId,
        stopAt: isEnded ? now : current.stopAt,
        discontinuedAt: isEnded ? now : current.discontinuedAt,
        discontinuedBy: (isEnded && clinicianName != null && clinicianName.isNotEmpty) ? clinicianName : current.discontinuedBy,
        discontinueReason: (isEnded && reason != null && reason.isNotEmpty) ? reason : current.discontinueReason,
        currentInfusionStatus: isEnded ? 'stopped' : current.currentInfusionStatus,
        updatedAt: now,
      );
      _medicationOrders[idx] = updated;

      // Update clinical action status
      final actIdx = _clinicalActions.indexWhere((a) => a.id == orderId);
      if (actIdx != -1) {
        _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(updated);
      }
    }
  }

  @override
  Future<String> modifyMedicationOrder({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));

    // 1. Discontinue original
    await updateMedicationOrderStatus(
      originalOrderId,
      MedicationOrderStatus.discontinued,
      reason: 'Modified to new regimen: ${newOrder.formattedRegimen}',
    );

    // 2. Create new order
    final newId = await createMedicationOrder(
      newOrder.copyWith(
        parentOrderId: originalOrderId,
        effectiveDate: effectiveDate,
        startAt: effectiveDate,
      ),
    );

    return newId;
  }

  @override
  Future<String> modifyMedicationOrderAtomic({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
    required String adjustmentReason,
    Map<String, Map<String, String>>? changes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));

    final origOrder = _medicationOrders.firstWhereOrNull((o) => o.id == originalOrderId);
    final origMedName = origOrder?.medicationName ?? newOrder.medicationName;
    String planId = newOrder.planId;
    if (planId.isEmpty) {
      planId = await ensureActivePlanForEncounter(
        patientId: newOrder.patientId,
        encounterId: newOrder.encounterId,
        clinicianName: newOrder.prescribingClinician,
      );
    }

    await updateMedicationOrderStatus(
      originalOrderId,
      MedicationOrderStatus.discontinued,
      clinicianName: newOrder.prescribingClinician,
      reason: adjustmentReason,
    );

    final now = DateTime.now();
    final futureOccs = _doseOccurrences.where((o) =>
        o.medicationOrderId == originalOrderId &&
        o.scheduledDateTime.isAfter(now) &&
        o.status == DoseOccurrenceStatus.scheduled).toList();
    if (futureOccs.isNotEmpty) {
      await saveDoseOccurrences(futureOccs.map((o) => o.copyWith(status: DoseOccurrenceStatus.cancelled)).toList());
    }

    final newId = await createMedicationOrder(
      newOrder.copyWith(
        id: '',
        planId: planId,
        parentOrderId: originalOrderId,
        effectiveDate: effectiveDate,
        startAt: effectiveDate,
        status: MedicationOrderStatus.active,
      ),
    );

    final createdOrder = _medicationOrders.firstWhereOrNull((o) => o.id == newId);
    if (createdOrder != null) {
      final newOccurrences = MedicationSchedulerService.calculateDoseOccurrences(createdOrder);
      if (newOccurrences.isNotEmpty) {
        await saveDoseOccurrences(newOccurrences);
      }
    }

    await logMedicationOrderAction(
      MedicationOrderActionLog(
        id: '',
        medicationOrderId: newId,
        medicationName: origMedName,
        actionType: MedicationOrderActionType.adjust,
        performedBy: newOrder.prescribingClinician,
        performedAt: now,
        reason: adjustmentReason,
        changes: changes,
      ),
    );

    return newId;
  }

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncounterStream(String encounterId) {
    return _medicationAdministrations
        .stream
        .map((list) => list.where((m) => m.encounterId == encounterId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForPatientStream(String patientId) {
    return _medicationAdministrations
        .stream
        .map((list) => list.where((m) => m.patientId == patientId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)));
  }

  @override
  Future<String> recordMedicationAdministration(MedicationAdministrationRecord record) async {
    await Future.delayed(const Duration(milliseconds: 150));
    final id = record.id.isEmpty ? 'mar_${DateTime.now().millisecondsSinceEpoch}' : record.id;
    final created = MedicationAdministrationRecord(
      id: id,
      medicationOrderId: record.medicationOrderId,
      patientId: record.patientId,
      encounterId: record.encounterId,
      scheduledTime: record.scheduledTime,
      administeredTime: record.administeredTime ?? DateTime.now(),
      administeredBy: record.administeredBy,
      doseGiven: record.doseGiven,
      routeUsed: record.routeUsed,
      status: record.status,
      reasonNotGiven: record.reasonNotGiven,
      notes: record.notes,
      createdAt: DateTime.now(),
    );
    _medicationAdministrations.add(created);
    return id;
  }

  @override
  Future<void> amendMedicationAdministration(
    String adminId, {
    required String newStatus,
    required String reason,
    required String clinicianName,
  }) async {
    await Future.delayed(const Duration(milliseconds: 150));
    final idx = _medicationAdministrations.indexWhere((m) => m.id == adminId);
    if (idx != -1) {
      final old = _medicationAdministrations[idx];
      _medicationAdministrations[idx] = MedicationAdministrationRecord(
        id: old.id,
        medicationOrderId: old.medicationOrderId,
        patientId: old.patientId,
        encounterId: old.encounterId,
        scheduledTime: old.scheduledTime,
        administeredTime: old.administeredTime,
        administeredBy: old.administeredBy,
        doseGiven: old.doseGiven,
        routeUsed: old.routeUsed,
        status: AdministrationStatus.fromString(newStatus),
        reasonNotGiven: old.reasonNotGiven,
        notes: old.notes,
        createdAt: old.createdAt,
        isAmended: true,
        amendedBy: clinicianName,
        amendmentReason: reason,
      );
    }
  }

  @override
  Future<String> logMedicationOrderAction(MedicationOrderActionLog actionLog) async {
    final id = actionLog.id.isEmpty ? 'act_${DateTime.now().millisecondsSinceEpoch}' : actionLog.id;
    final log = MedicationOrderActionLog(
      id: id,
      medicationOrderId: actionLog.medicationOrderId,
      medicationName: actionLog.medicationName,
      actionType: actionLog.actionType,
      performedBy: actionLog.performedBy,
      performedAt: actionLog.performedAt,
      reason: actionLog.reason,
      changes: actionLog.changes,
      notes: actionLog.notes,
    );
    _medicationOrderActions.add(log);
    return id;
  }

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsStream(String medicationOrderId) {
    return _medicationOrderActions
        .stream
        .map((list) => list.where((a) => a.medicationOrderId == medicationOrderId).toList()
          ..sort((a, b) => b.performedAt.compareTo(a.performedAt)));
  }


  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncounterStream(String encounterId) {
    return _doseOccurrences
        .stream
        .map((list) => list.where((o) => o.encounterId == encounterId).toList());
  }

  @override
  Future<void> saveDoseOccurrences(List<DoseOccurrence> occurrences) async {
    for (final occ in occurrences) {
      final idx = _doseOccurrences.indexWhere((o) => o.id == occ.id);
      if (idx != -1) {
        _doseOccurrences[idx] = occ;
      } else {
        _doseOccurrences.add(occ);
      }
    }
  }

  // Fluid Balance Records (Mock)
  @override
  Stream<List<FluidRecord>> getFluidRecordsForEncounterStream(
    String encounterId,
  ) {
    return _fluidRecords
        .stream
        .map((list) => list.where((r) => r.encounterId == encounterId).toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp)));
  }

  @override
  Future<String> addFluidRecord(FluidRecord record) async {
    final id = 'fluid_${DateTime.now().millisecondsSinceEpoch}';
    _fluidRecords.add(record.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateFluidRecord(FluidRecord record) async {
    final idx = _fluidRecords.indexWhere((r) => r.id == record.id);
    if (idx != -1) _fluidRecords[idx] = record;
  }

  @override
  Future<void> deleteFluidRecord(String id) async {
    _fluidRecords.removeWhere((r) => r.id == id);
  }
}
