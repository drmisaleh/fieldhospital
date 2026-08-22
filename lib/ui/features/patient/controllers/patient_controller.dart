import '../../../../app/utils/isolate_helper.dart';
import 'package:get/get.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/repositories/patient_repository.dart';
import '../../../../data/services/database_service.dart';

import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/fluid_record.dart';

class PatientController extends GetxController {
  final PatientRepository _patientRepo;

  final RxList<Patient> patients = <Patient>[].obs;
  final RxList<Patient> filteredPatients = <Patient>[].obs;
  final RxString searchQuery = ''.obs;
  final RxDouble scrollOffset = 0.0.obs;

  final RxList<ClinicalService> allEncounters = <ClinicalService>[].obs;
  final RxList<AnthropometricMeasurement> allAnthropometrics =
      <AnthropometricMeasurement>[].obs;
  final RxList<LabActionOrder> allLabRequests = <LabActionOrder>[].obs;
  final RxList<RadiologyActionOrder> allRadiologyRequests = <RadiologyActionOrder>[].obs;
  final Rxn<Patient> selectedPatient = Rxn<Patient>();
  final RxList<ClinicalService> selectedPatientEncounters =
      <ClinicalService>[].obs;
  final RxList<AnthropometricMeasurement> selectedPatientAnthropometrics =
      <AnthropometricMeasurement>[].obs;
  final RxList<AnthropometricMeasurement> selectedEncounterAnthropometrics =
      <AnthropometricMeasurement>[].obs;
  final RxList<LabActionOrder> selectedPatientLabRequests = <LabActionOrder>[].obs;
  final RxList<RadiologyActionOrder> selectedPatientRadiologyRequests =
      <RadiologyActionOrder>[].obs;
  final RxList<ClinicalEntry> selectedEncounterClinicalEntries =
      <ClinicalEntry>[].obs;
  final RxList<VitalEntry> allVitals = <VitalEntry>[].obs;
  final RxList<VitalEntry> selectedPatientVitals = <VitalEntry>[].obs;
  final RxList<VitalEntry> selectedEncounterVitals = <VitalEntry>[].obs;
  final RxList<FluidRecord> selectedEncounterFluidRecords = <FluidRecord>[].obs;

  final RxBool isLoading = false.obs;
  final RxList<Ward> wards = <Ward>[].obs;
  final RxList<OutpatientClinic> outpatientClinics = <OutpatientClinic>[].obs;

  String? _boundClinicalEntriesEncounterId;
  String? _boundVitalsEncounterId;
  String? _boundAnthropometricsEncounterId;
  String? _boundFluidRecordsEncounterId;

  PatientController(this._patientRepo);

  PatientRepository get patientRepo => _patientRepo;

  @override
  void onInit() {
    super.onInit();
    // Bind patients stream
    patients.bindStream(_patientRepo.getPatientsStream());

    // Bind all encounters stream
    allEncounters.bindStream(_patientRepo.getAllEncounters());

    // Bind all anthropometrics stream
    allAnthropometrics.bindStream(_patientRepo.getAllAnthropometrics());

    // Bind lab, radiology & vitals streams
    allLabRequests.bindStream(_patientRepo.getAllLabRequests());
    allRadiologyRequests.bindStream(_patientRepo.getAllRadiologyRequests());
    allVitals.bindStream(_patientRepo.getAllVitals());

    // Bind wards stream
    wards.bindStream(_patientRepo.getWardsStream());

    // Bind outpatient clinics stream
    outpatientClinics.bindStream(_patientRepo.getOutpatientClinicsStream());

    // Auto-update filtered list on search query or patient list change
    ever(patients, (List<Patient> list) {
      _filterPatients();
      if (selectedPatient.value != null) {
        final updated = list.firstWhereOrNull((p) => p.id == selectedPatient.value!.id);
        if (updated != null) {
          selectedPatient.value = updated;
        }
      }
    });
    ever(searchQuery, (_) => _filterPatients());

    // Auto-update encounters & anthropometrics when selected patient changes
    ever(selectedPatient, (Patient? patient) {
      if (patient != null) {
        selectedPatientEncounters.bindStream(
          _patientRepo.getEncounters(patient.id),
        );
        selectedPatientAnthropometrics.bindStream(
          _patientRepo.getAnthropometricsStream(patient.id),
        );
        selectedPatientLabRequests.bindStream(
          _patientRepo.getLabRequestsForPatient(patient.id),
        );
        selectedPatientRadiologyRequests.bindStream(
          _patientRepo.getRadiologyRequestsForPatient(patient.id),
        );
        selectedPatientVitals.bindStream(
          _patientRepo.getVitalsForPatient(patient.id),
        );
      } else {
        selectedPatientEncounters.clear();
        selectedPatientAnthropometrics.clear();
        selectedPatientLabRequests.clear();
        selectedPatientRadiologyRequests.clear();
        selectedPatientVitals.clear();
      }
    });
  }

  Future<void> selectPatientById(String patientId) async {
    final match = patients.firstWhereOrNull((p) => p.id == patientId);
    if (match != null) {
      if (selectedPatient.value?.id != patientId) {
        selectedPatient.value = match;
      }
    } else {
      // Ensure streams are bound for patientId if not matched yet
      selectedPatientEncounters.bindStream(
        _patientRepo.getEncounters(patientId),
      );
      selectedPatientAnthropometrics.bindStream(
        _patientRepo.getAnthropometricsStream(patientId),
      );

      if (Get.isRegistered<DatabaseService>()) {
        final db = Get.find<DatabaseService>();
        final all = await db.getPatientsOnce();
        final found = all.firstWhereOrNull((p) => p.id == patientId);
        if (found != null) {
          selectedPatient.value = found;
        }
      }
    }
  }

  Future<void> _filterPatients() async {
    final query = searchQuery.value.toLowerCase().trim();
    if (query.isEmpty) {
      filteredPatients.assignAll(patients);
    } else if (patients.length > 30) {
      final list = patients.toList();
      final filtered = await runOffThread(() {
        return list
            .where(
              (p) =>
                  p.name.toLowerCase().contains(query) ||
                  p.nationalId.toLowerCase().contains(query),
            )
            .toList();
      });
      filteredPatients.assignAll(filtered);
    } else {
      filteredPatients.assignAll(
        patients.where(
          (p) =>
              p.name.toLowerCase().contains(query) ||
              p.nationalId.toLowerCase().contains(query),
        ),
      );
    }
  }

  Future<Patient?> registerPatient({
    required String name,
    required DateTime dateOfBirth,
    required String nationalId,
    required Gender gender,
    required List<String> phoneNumbers,
    String? bloodGroup,
  }) async {
    try {
      isLoading.value = true;

      final newPatient = Patient.create(
        name: name,
        dateOfBirth: dateOfBirth,
        nationalId: nationalId,
        gender: gender,
        phoneNumbers: phoneNumbers,
        bloodGroup: bloodGroup,
      );

      final patientId = await _patientRepo.addPatient(newPatient);
      Get.snackbar(
        'Patient Registered',
        'Name: $name',
        snackPosition: SnackPosition.BOTTOM,
      );

      // Select the newly registered patient
      final registered = newPatient.copyWith(id: patientId);
      selectedPatient.value = registered;
      return registered;
    } catch (e) {
      Get.snackbar(
        'Registration Failed',
        e.toString(),
        snackPosition: SnackPosition.BOTTOM,
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updatePatient(Patient patient) async {
    try {
      isLoading.value = true;
      await _patientRepo.updatePatient(patient);
      final idx = patients.indexWhere((p) => p.id == patient.id);
      if (idx != -1) {
        patients[idx] = patient;
        patients.refresh();
      }
      if (selectedPatient.value?.id == patient.id) {
        selectedPatient.value = patient;
      }
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to update patient: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }



  /// Returns the next auto-increment sequence number for the given date (e.g. "001", "002", "1000").
  String getNextIcrcSequence(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = (date.year % 100).toString().padLeft(2, '0');
    final datePrefix = '$day.$month.$year.';

    int maxSeq = 0;
    for (final enc in allEncounters) {
      final icrc = enc.icrcId;
      if (icrc != null && icrc.isNotEmpty && icrc.startsWith(datePrefix)) {
        final parts = icrc.split('.');
        final seqNum = int.tryParse(parts.last);
        if (seqNum != null && seqNum > maxSeq) {
          maxSeq = seqNum;
        }
      }
    }

    final nextSeq = maxSeq + 1;
    return nextSeq.toString().padLeft(3, '0');
  }

  /// Generates full ICRC ID string (e.g. "31.07.26.001") for the given date.
  String generateNextIcrcId(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = (date.year % 100).toString().padLeft(2, '0');
    final seq = getNextIcrcSequence(date);
    return '$day.$month.$year.$seq';
  }

  Future<String> addEncounter(ClinicalService encounter) async {
    try {
      isLoading.value = true;
      if (encounter.icrcId == null || encounter.icrcId!.trim().isEmpty) {
        encounter = encounter.copyWith(icrcId: generateNextIcrcId(encounter.timestamp));
      }
      final id = await _patientRepo.addEncounter(encounter);
      Get.snackbar(
        'Success',
        'Clinical encounter recorded successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
      return id;
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to log encounter: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Like [addEncounter] but returns the newly created encounter's Firestore ID.
  /// Used when the caller needs to store the follow-up ID on the parent encounter.
  Future<String?> addEncounterAndGetId(ClinicalService encounter) async {
    try {
      isLoading.value = true;
      if (encounter.icrcId == null || encounter.icrcId!.trim().isEmpty) {
        encounter = encounter.copyWith(icrcId: generateNextIcrcId(encounter.timestamp));
      }
      final id = await _patientRepo.addEncounter(encounter);
      return id;
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to create follow-up encounter: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateEncounter(ClinicalService encounter) async {
    try {
      isLoading.value = true;
      print(encounter.referredHospitalName);
      await _patientRepo.updateEncounter(encounter);
      final encIdx = allEncounters.indexWhere((e) => e.id == encounter.id);
      if (encIdx != -1) {
        allEncounters[encIdx] = encounter;
        allEncounters.refresh();
      }
      Get.snackbar(
        'Success',
        'Clinical encounter updated successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to update encounter: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteEncounter(String encounterId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteEncounter(encounterId);
      Get.snackbar(
        'Success',
        'Clinical encounter deleted successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to delete encounter: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> addWard(Ward ward) async {
    try {
      isLoading.value = true;
      await _patientRepo.addWard(ward);
      Get.snackbar(
        'Success',
        'Ward "${ward.name}" added successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to add ward: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateWard(Ward ward) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateWard(ward);
      Get.snackbar(
        'Success',
        'Ward updated successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to update ward: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteWard(String wardId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteWard(wardId);
      Get.snackbar(
        'Success',
        'Ward deleted successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to delete ward: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> addAnthropometricMeasurement(AnthropometricMeasurement measurement) async {
    try {
      isLoading.value = true;
      await _patientRepo.addAnthropometricMeasurement(measurement);
      Get.snackbar(
        'Success',
        'Anthropometric measurement recorded',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to log anthropometrics: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateAnthropometricMeasurement(AnthropometricMeasurement measurement) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateAnthropometricMeasurement(measurement);
      Get.snackbar(
        'Success',
        'Anthropometric record updated',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to update anthropometrics: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteAnthropometricMeasurement(String id) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteAnthropometricMeasurement(id);
      Get.snackbar(
        'Success',
        'Anthropometric record deleted',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to delete record: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> addOutpatientClinic(OutpatientClinic clinic) async {
    try {
      isLoading.value = true;
      await _patientRepo.addOutpatientClinic(clinic);
      Get.snackbar(
        'Clinic Created',
        'Outpatient Clinic "${clinic.name}" added successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to add outpatient clinic: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateOutpatientClinic(OutpatientClinic clinic) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateOutpatientClinic(clinic);
      Get.snackbar(
        'Clinic Updated',
        'Outpatient Clinic "${clinic.name}" updated successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to update outpatient clinic: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteOutpatientClinic(String clinicId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteOutpatientClinic(clinicId);
      Get.snackbar(
        'Clinic Removed',
        'Outpatient Clinic removed',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to remove outpatient clinic: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  // --- LAB REQUEST METHODS ---
  Future<String?> addLabRequest(LabActionOrder request) async {
    try {
      isLoading.value = true;
      final requestId = await _patientRepo.addLabRequest(request);
      Get.snackbar(
        'Success',
        'Laboratory test request saved',
        snackPosition: SnackPosition.BOTTOM,
      );
      return requestId;
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to save lab request: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateLabRequest(LabActionOrder request) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateLabRequest(request);
      Get.snackbar(
        'Success',
        'Lab request updated successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to update lab request: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteLabRequest(String requestId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteLabRequest(requestId);
    } catch (e) {
      Get.snackbar('Error', 'Failed to delete lab request: $e');
    } finally {
      isLoading.value = false;
    }
  }

  // --- RADIOLOGY REQUEST METHODS ---
  Future<String?> addRadiologyRequest(RadiologyActionOrder request) async {
    try {
      isLoading.value = true;
      final requestId = await _patientRepo.addRadiologyRequest(request);
      Get.snackbar(
        'Success',
        'Radiology request saved',
        snackPosition: SnackPosition.BOTTOM,
      );
      return requestId;
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to save radiology request: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateRadiologyRequest(RadiologyActionOrder request) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateRadiologyRequest(request);
      Get.snackbar(
        'Success',
        'Radiology request updated successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar(
        'Error',
        'Failed to update radiology request: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteRadiologyRequest(String requestId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteRadiologyRequest(requestId);
    } catch (e) {
      Get.snackbar('Error', 'Failed to delete radiology request: $e');
    } finally {
      isLoading.value = false;
    }
  }

  void bindEncounterClinicalEntries(String encounterId) {
    if (_boundClinicalEntriesEncounterId == encounterId) return;
    _boundClinicalEntriesEncounterId = encounterId;
    selectedEncounterClinicalEntries.bindStream(
      _patientRepo.getClinicalEntriesStream(encounterId),
    );
  }

  void bindEncounterVitals(String encounterId) {
    if (_boundVitalsEncounterId == encounterId) return;
    _boundVitalsEncounterId = encounterId;
    selectedEncounterVitals.bindStream(
      _patientRepo.getVitalsForEncounter(encounterId),
    );
  }

  void bindEncounterAnthropometrics(String encounterId) {
    if (_boundAnthropometricsEncounterId == encounterId) return;
    _boundAnthropometricsEncounterId = encounterId;
    selectedEncounterAnthropometrics.bindStream(
      _patientRepo.getEncounterAnthropometricsStream(encounterId),
    );
  }

  Future<String?> addVitalEntry(VitalEntry entry) async {
    try {
      isLoading.value = true;
      final id = await _patientRepo.addVitalEntry(entry);
      Get.snackbar(
        'Success',
        'Vitals recorded successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
      return id;
    } catch (e) {
      Get.snackbar('Error', 'Failed to record vitals: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateVitalEntry(VitalEntry entry) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateVitalEntry(entry);
      Get.snackbar(
        'Success',
        'Vitals updated successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to update vitals: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteVitalEntry(String vitalId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteVitalEntry(vitalId);
    } catch (e) {
      Get.snackbar('Error', 'Failed to delete vitals: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<String?> addClinicalEntry(ClinicalEntry entry) async {
    try {
      isLoading.value = true;
      final id = await _patientRepo.addClinicalEntry(entry);
      final newEntry = entry.copyWith(id: id);
      final idx = selectedEncounterClinicalEntries.indexWhere((e) => e.id == id);
      if (idx >= 0) {
        selectedEncounterClinicalEntries[idx] = newEntry;
      } else {
        selectedEncounterClinicalEntries.add(newEntry);
      }
      selectedEncounterClinicalEntries.refresh();
      Get.snackbar(
        'Success',
        '${entry.type.displayName} entry added successfully',
        snackPosition: SnackPosition.BOTTOM,
      );
      return id;
    } catch (e) {
      Get.snackbar('Error', 'Failed to add clinical entry: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateClinicalEntry(entry);
      final idx = selectedEncounterClinicalEntries.indexWhere((e) => e.id == entry.id);
      if (idx >= 0) {
        selectedEncounterClinicalEntries[idx] = entry;
        selectedEncounterClinicalEntries.refresh();
      }
      Get.snackbar(
        'Success',
        '${entry.type.displayName} entry updated (v${entry.version + 1})',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      Get.snackbar('Error', 'Failed to update clinical entry: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteClinicalEntry(String entryId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteClinicalEntry(entryId);
      selectedEncounterClinicalEntries.removeWhere((e) => e.id == entryId);
      selectedEncounterClinicalEntries.refresh();
    } catch (e) {
      Get.snackbar('Error', 'Failed to delete clinical entry: $e');
    } finally {
      isLoading.value = false;
    }
  }

  // Clinical Plan & Action Streams
  Stream<List<ClinicalPlan>> getPlansForPatientStream(String patientId) {
    return _patientRepo.db.getPlansForPatientStream(patientId);
  }

  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) {
    return _patientRepo.db.getPlansForEncounterStream(encounterId);
  }

  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId) {
    return _patientRepo.db.getActionsForPatientStream(patientId);
  }

  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) {
    return _patientRepo.db.getActionsForEncounterStream(encounterId);
  }

  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) {
    return _patientRepo.db.getActionsForPlanStream(planId);
  }

  // Fluid Balance
  void bindEncounterFluidRecords(String encounterId) {
    if (_boundFluidRecordsEncounterId == encounterId) return;
    _boundFluidRecordsEncounterId = encounterId;
    selectedEncounterFluidRecords.bindStream(
      _patientRepo.getFluidRecordsForEncounter(encounterId),
    );
  }

  Future<String?> addFluidRecord(FluidRecord record) async {
    try {
      isLoading.value = true;
      final id = await _patientRepo.addFluidRecord(record);
      Get.snackbar('Success', 'Fluid record saved', snackPosition: SnackPosition.BOTTOM);
      return id;
    } catch (e) {
      Get.snackbar('Error', 'Failed to save fluid record: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateFluidRecord(FluidRecord record) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateFluidRecord(record);
    } catch (e) {
      Get.snackbar('Error', 'Failed to update fluid record: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteFluidRecord(String id) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteFluidRecord(id);
    } catch (e) {
      Get.snackbar('Error', 'Failed to delete fluid record: $e');
    } finally {
      isLoading.value = false;
    }
  }
}
