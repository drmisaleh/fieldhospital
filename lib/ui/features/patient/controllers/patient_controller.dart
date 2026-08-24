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
import '../../../../data/models/master_data_audit_event.dart';
import '../../../../data/services/auth_service.dart';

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

  String? _boundPatientId;
  String? _boundClinicalEntriesEncounterId;
  String? _boundVitalsEncounterId;
  String? _boundAnthropometricsEncounterId;
  String? _boundFluidRecordsEncounterId;
  bool _streamsBound = false;

  PatientController(this._patientRepo);

  PatientRepository get patientRepo => _patientRepo;

  void _showNotification(String title, String message) {
    if (Get.context != null) {
      Get.snackbar(title, message, snackPosition: SnackPosition.BOTTOM);
    }
  }

  @override
  void onInit() {
    super.onInit();

    // Streams query Supabase tables gated by `auth.uid() is not null` RLS
    // policies. This controller is registered permanent at app boot (see
    // InitialBinding), which runs before Supabase's session restore/login
    // completes, so binding unconditionally here would seed every stream
    // from an unauthenticated (RLS-empty) select that never gets re-run —
    // wait for a real session before subscribing.
    final authService =
        Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;
    if (authService != null) {
      if (authService.currentUser != null) {
        _bindDataStreams();
      }
      authService.onAuthStateChanged.listen((user) {
        if (user != null && !_streamsBound) {
          _bindDataStreams();
        }
      });
    } else {
      _bindDataStreams();
    }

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
        if (_boundPatientId == patient.id) return;
        _boundPatientId = patient.id;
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
        _boundPatientId = null;
        selectedPatientEncounters.clear();
        selectedPatientAnthropometrics.clear();
        selectedPatientLabRequests.clear();
        selectedPatientRadiologyRequests.clear();
        selectedPatientVitals.clear();
      }
    });
  }

  void _bindDataStreams() {
    _streamsBound = true;
    patients.bindStream(_patientRepo.getPatientsStream());
    allEncounters.bindStream(_patientRepo.getAllEncounters());
    allAnthropometrics.bindStream(_patientRepo.getAllAnthropometrics());
    allLabRequests.bindStream(_patientRepo.getAllLabRequests());
    allRadiologyRequests.bindStream(_patientRepo.getAllRadiologyRequests());
    allVitals.bindStream(_patientRepo.getAllVitals());
    wards.bindStream(_patientRepo.getWardsStream());
    outpatientClinics.bindStream(_patientRepo.getOutpatientClinicsStream());
  }

  Future<void> selectPatientById(String patientId) async {
    final match = patients.firstWhereOrNull((p) => p.id == patientId);
    if (match != null) {
      if (selectedPatient.value?.id != patientId) {
        selectedPatient.value = match;
      }
    } else {
      if (Get.isRegistered<DatabaseService>()) {
        final db = Get.find<DatabaseService>();
        final all = await db.getPatientsOnce();
        final found = all.firstWhereOrNull((p) => p.id == patientId);
        if (found != null) {
          final idx = patients.indexWhere((p) => p.id == found.id);
          if (idx >= 0) {
            patients[idx] = found;
          } else {
            patients.insert(0, found);
          }
          patients.refresh();
          _filterPatients();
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
      final registered = newPatient.copyWith(id: patientId);

      // Immediately add to reactive local state and select
      final existingIndex = patients.indexWhere((p) => p.id == patientId);
      if (existingIndex >= 0) {
        patients[existingIndex] = registered;
      } else {
        patients.insert(0, registered);
      }
      patients.refresh();
      _filterPatients();
      selectedPatient.value = registered;

      _showNotification(
        'Patient Registered',
        'Name: $name',
      );
      return registered;
    } catch (e) {
      _showNotification(
        'Registration Failed',
        e.toString(),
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
      _filterPatients();
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update patient: $e',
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
      final savedEncounter = encounter.copyWith(id: id);

      // Immediately update local reactive lists
      final allIdx = allEncounters.indexWhere((e) => e.id == id);
      if (allIdx >= 0) {
        allEncounters[allIdx] = savedEncounter;
      } else {
        allEncounters.insert(0, savedEncounter);
      }
      allEncounters.refresh();

      if (selectedPatient.value?.id == savedEncounter.patientId) {
        final selIdx = selectedPatientEncounters.indexWhere((e) => e.id == id);
        if (selIdx >= 0) {
          selectedPatientEncounters[selIdx] = savedEncounter;
        } else {
          selectedPatientEncounters.insert(0, savedEncounter);
        }
        selectedPatientEncounters.refresh();
      }

      _showNotification(
        'Success',
        'Clinical encounter recorded successfully',
      );
      return id;
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to log encounter: $e',
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Like [addEncounter] but returns the newly created encounter's ID.
  /// Used when the caller needs to store the follow-up ID on the parent encounter.
  Future<String?> addEncounterAndGetId(ClinicalService encounter) async {
    try {
      isLoading.value = true;
      if (encounter.icrcId == null || encounter.icrcId!.trim().isEmpty) {
        encounter = encounter.copyWith(icrcId: generateNextIcrcId(encounter.timestamp));
      }
      final id = await _patientRepo.addEncounter(encounter);
      final savedEncounter = encounter.copyWith(id: id);

      // Immediately update local reactive lists
      final allIdx = allEncounters.indexWhere((e) => e.id == id);
      if (allIdx >= 0) {
        allEncounters[allIdx] = savedEncounter;
      } else {
        allEncounters.insert(0, savedEncounter);
      }
      allEncounters.refresh();

      if (selectedPatient.value?.id == savedEncounter.patientId) {
        final selIdx = selectedPatientEncounters.indexWhere((e) => e.id == id);
        if (selIdx >= 0) {
          selectedPatientEncounters[selIdx] = savedEncounter;
        } else {
          selectedPatientEncounters.insert(0, savedEncounter);
        }
        selectedPatientEncounters.refresh();
      }

      return id;
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to create follow-up encounter: $e',
      );
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateEncounter(ClinicalService encounter) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateEncounter(encounter);
      final encIdx = allEncounters.indexWhere((e) => e.id == encounter.id);
      if (encIdx != -1) {
        allEncounters[encIdx] = encounter;
        allEncounters.refresh();
      }
      final selIdx = selectedPatientEncounters.indexWhere((e) => e.id == encounter.id);
      if (selIdx != -1) {
        selectedPatientEncounters[selIdx] = encounter;
        selectedPatientEncounters.refresh();
      }
      _showNotification(
        'Success',
        'Clinical encounter updated successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update encounter: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteEncounter(String encounterId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteEncounter(encounterId);
      allEncounters.removeWhere((e) => e.id == encounterId);
      selectedPatientEncounters.removeWhere((e) => e.id == encounterId);
      allEncounters.refresh();
      selectedPatientEncounters.refresh();
      _showNotification(
        'Success',
        'Clinical encounter deleted successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to delete encounter: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> addWard(Ward ward) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final history = ward.history.isEmpty
          ? [
              MasterDataAuditEvent(
                eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
                timestamp: DateTime.now(),
                userId: user?.uid ?? 'system',
                userName: user?.name ?? 'System',
                action: 'create',
                reason: 'Ward created',
              )
            ]
          : ward.history;
      final wardToSave = ward.copyWith(history: history);
      final id = await _patientRepo.addWard(wardToSave);
      final saved = wardToSave.copyWith(id: id);
      final idx = wards.indexWhere((w) => w.id == id);
      if (idx >= 0) {
        wards[idx] = saved;
      } else {
        wards.add(saved);
      }
      wards.refresh();
      _showNotification(
        'Success',
        'Ward "${ward.name}" added successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to add ward: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateWard(Ward ward, {String? reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'update',
        reason: reason ?? 'Ward details updated',
      );
      final updatedWard = ward.copyWith(
        history: [...ward.history, audit],
      );
      await _patientRepo.updateWard(updatedWard);
      final idx = wards.indexWhere((w) => w.id == ward.id);
      if (idx != -1) {
        wards[idx] = updatedWard;
        wards.refresh();
      }
      _showNotification(
        'Success',
        'Ward updated successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update ward: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> archiveWard(Ward ward, {required String reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: reason,
      );
      final updatedWard = ward.copyWith(
        isActive: false,
        history: [...ward.history, audit],
      );
      await _patientRepo.updateWard(updatedWard);
      final idx = wards.indexWhere((w) => w.id == ward.id);
      if (idx != -1) {
        wards[idx] = updatedWard;
        wards.refresh();
      }
      _showNotification(
        'Ward Archived',
        'Ward "${ward.name}" has been archived',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to archive ward: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> reactivateWard(Ward ward, {String? reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'reactivate',
        reason: reason ?? 'Ward reactivated',
      );
      final updatedWard = ward.copyWith(
        isActive: true,
        history: [...ward.history, audit],
      );
      await _patientRepo.updateWard(updatedWard);
      final idx = wards.indexWhere((w) => w.id == ward.id);
      if (idx != -1) {
        wards[idx] = updatedWard;
        wards.refresh();
      }
      _showNotification(
        'Ward Reactivated',
        'Ward "${ward.name}" is now active',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to reactivate ward: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteWard(String wardId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteWard(wardId);
      wards.removeWhere((w) => w.id == wardId);
      wards.refresh();
      _showNotification(
        'Success',
        'Ward archived successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to delete ward: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> addAnthropometricMeasurement(AnthropometricMeasurement measurement) async {
    try {
      isLoading.value = true;
      final id = await _patientRepo.addAnthropometricMeasurement(measurement);
      final saved = measurement.copyWith(id: id);
      final allIdx = allAnthropometrics.indexWhere((a) => a.id == id);
      if (allIdx >= 0) {
        allAnthropometrics[allIdx] = saved;
      } else {
        allAnthropometrics.insert(0, saved);
      }
      allAnthropometrics.refresh();

      if (selectedPatient.value?.id == saved.patientId) {
        final pIdx = selectedPatientAnthropometrics.indexWhere((a) => a.id == id);
        if (pIdx >= 0) {
          selectedPatientAnthropometrics[pIdx] = saved;
        } else {
          selectedPatientAnthropometrics.insert(0, saved);
        }
        selectedPatientAnthropometrics.refresh();
      }

      if (_boundAnthropometricsEncounterId == saved.encounterId) {
        final eIdx = selectedEncounterAnthropometrics.indexWhere((a) => a.id == id);
        if (eIdx >= 0) {
          selectedEncounterAnthropometrics[eIdx] = saved;
        } else {
          selectedEncounterAnthropometrics.insert(0, saved);
        }
        selectedEncounterAnthropometrics.refresh();
      }

      _showNotification(
        'Success',
        'Anthropometric measurement recorded',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to log anthropometrics: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateAnthropometricMeasurement(AnthropometricMeasurement measurement) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateAnthropometricMeasurement(measurement);
      final allIdx = allAnthropometrics.indexWhere((a) => a.id == measurement.id);
      if (allIdx >= 0) {
        allAnthropometrics[allIdx] = measurement;
        allAnthropometrics.refresh();
      }
      final pIdx = selectedPatientAnthropometrics.indexWhere((a) => a.id == measurement.id);
      if (pIdx >= 0) {
        selectedPatientAnthropometrics[pIdx] = measurement;
        selectedPatientAnthropometrics.refresh();
      }
      final eIdx = selectedEncounterAnthropometrics.indexWhere((a) => a.id == measurement.id);
      if (eIdx >= 0) {
        selectedEncounterAnthropometrics[eIdx] = measurement;
        selectedEncounterAnthropometrics.refresh();
      }
      _showNotification(
        'Success',
        'Anthropometric record updated',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update anthropometrics: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteAnthropometricMeasurement(String id) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteAnthropometricMeasurement(id);
      allAnthropometrics.removeWhere((a) => a.id == id);
      selectedPatientAnthropometrics.removeWhere((a) => a.id == id);
      selectedEncounterAnthropometrics.removeWhere((a) => a.id == id);
      allAnthropometrics.refresh();
      selectedPatientAnthropometrics.refresh();
      selectedEncounterAnthropometrics.refresh();
      _showNotification(
        'Success',
        'Anthropometric record deleted',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to delete record: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> addOutpatientClinic(OutpatientClinic clinic) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final history = clinic.history.isEmpty
          ? [
              MasterDataAuditEvent(
                eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
                timestamp: DateTime.now(),
                userId: user?.uid ?? 'system',
                userName: user?.name ?? 'System',
                action: 'create',
                reason: 'Outpatient clinic created',
              )
            ]
          : clinic.history;
      final clinicToSave = clinic.copyWith(history: history);
      final id = await _patientRepo.addOutpatientClinic(clinicToSave);
      final saved = clinicToSave.copyWith(id: id);
      final idx = outpatientClinics.indexWhere((c) => c.id == id);
      if (idx >= 0) {
        outpatientClinics[idx] = saved;
      } else {
        outpatientClinics.add(saved);
      }
      outpatientClinics.refresh();
      _showNotification(
        'Clinic Created',
        'Outpatient Clinic "${clinic.name}" added successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to add outpatient clinic: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateOutpatientClinic(OutpatientClinic clinic, {String? reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'update',
        reason: reason ?? 'Clinic details updated',
      );
      final updatedClinic = clinic.copyWith(
        history: [...clinic.history, audit],
      );
      await _patientRepo.updateOutpatientClinic(updatedClinic);
      final idx = outpatientClinics.indexWhere((c) => c.id == clinic.id);
      if (idx != -1) {
        outpatientClinics[idx] = updatedClinic;
        outpatientClinics.refresh();
      }
      _showNotification(
        'Clinic Updated',
        'Outpatient Clinic "${clinic.name}" updated successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update outpatient clinic: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> archiveOutpatientClinic(OutpatientClinic clinic, {required String reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: reason,
      );
      final updatedClinic = clinic.copyWith(
        isActive: false,
        history: [...clinic.history, audit],
      );
      await _patientRepo.updateOutpatientClinic(updatedClinic);
      final idx = outpatientClinics.indexWhere((c) => c.id == clinic.id);
      if (idx != -1) {
        outpatientClinics[idx] = updatedClinic;
        outpatientClinics.refresh();
      }
      _showNotification(
        'Clinic Archived',
        'Clinic "${clinic.name}" has been archived',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to archive clinic: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> reactivateOutpatientClinic(OutpatientClinic clinic, {String? reason}) async {
    try {
      isLoading.value = true;
      final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'reactivate',
        reason: reason ?? 'Clinic reactivated',
      );
      final updatedClinic = clinic.copyWith(
        isActive: true,
        history: [...clinic.history, audit],
      );
      await _patientRepo.updateOutpatientClinic(updatedClinic);
      final idx = outpatientClinics.indexWhere((c) => c.id == clinic.id);
      if (idx != -1) {
        outpatientClinics[idx] = updatedClinic;
        outpatientClinics.refresh();
      }
      _showNotification(
        'Clinic Reactivated',
        'Clinic "${clinic.name}" is now active',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to reactivate clinic: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteOutpatientClinic(String clinicId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteOutpatientClinic(clinicId);
      outpatientClinics.removeWhere((c) => c.id == clinicId);
      outpatientClinics.refresh();
      _showNotification(
        'Clinic Removed',
        'Outpatient Clinic archived',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to remove outpatient clinic: $e',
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
      final saved = request.copyWith(id: requestId ?? request.id);
      final allIdx = allLabRequests.indexWhere((r) => r.id == saved.id);
      if (allIdx >= 0) {
        allLabRequests[allIdx] = saved;
      } else {
        allLabRequests.insert(0, saved);
      }
      allLabRequests.refresh();

      if (selectedPatient.value?.id == saved.patientId) {
        final pIdx = selectedPatientLabRequests.indexWhere((r) => r.id == saved.id);
        if (pIdx >= 0) {
          selectedPatientLabRequests[pIdx] = saved;
        } else {
          selectedPatientLabRequests.insert(0, saved);
        }
        selectedPatientLabRequests.refresh();
      }

      _showNotification(
        'Success',
        'Laboratory test request saved',
      );
      return requestId;
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to save lab request: $e',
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
      final allIdx = allLabRequests.indexWhere((r) => r.id == request.id);
      if (allIdx >= 0) {
        allLabRequests[allIdx] = request;
        allLabRequests.refresh();
      }
      final pIdx = selectedPatientLabRequests.indexWhere((r) => r.id == request.id);
      if (pIdx >= 0) {
        selectedPatientLabRequests[pIdx] = request;
        selectedPatientLabRequests.refresh();
      }
      _showNotification(
        'Success',
        'Lab request updated successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update lab request: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteLabRequest(String requestId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteLabRequest(requestId);
      allLabRequests.removeWhere((r) => r.id == requestId);
      selectedPatientLabRequests.removeWhere((r) => r.id == requestId);
      allLabRequests.refresh();
      selectedPatientLabRequests.refresh();
    } catch (e) {
      _showNotification('Error', 'Failed to delete lab request: $e');
    } finally {
      isLoading.value = false;
    }
  }

  // --- RADIOLOGY REQUEST METHODS ---
  Future<String?> addRadiologyRequest(RadiologyActionOrder request) async {
    try {
      isLoading.value = true;
      final requestId = await _patientRepo.addRadiologyRequest(request);
      final saved = request.copyWith(id: requestId ?? request.id);
      final allIdx = allRadiologyRequests.indexWhere((r) => r.id == saved.id);
      if (allIdx >= 0) {
        allRadiologyRequests[allIdx] = saved;
      } else {
        allRadiologyRequests.insert(0, saved);
      }
      allRadiologyRequests.refresh();

      if (selectedPatient.value?.id == saved.patientId) {
        final pIdx = selectedPatientRadiologyRequests.indexWhere((r) => r.id == saved.id);
        if (pIdx >= 0) {
          selectedPatientRadiologyRequests[pIdx] = saved;
        } else {
          selectedPatientRadiologyRequests.insert(0, saved);
        }
        selectedPatientRadiologyRequests.refresh();
      }

      _showNotification(
        'Success',
        'Radiology request saved',
      );
      return requestId;
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to save radiology request: $e',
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
      final allIdx = allRadiologyRequests.indexWhere((r) => r.id == request.id);
      if (allIdx >= 0) {
        allRadiologyRequests[allIdx] = request;
        allRadiologyRequests.refresh();
      }
      final pIdx = selectedPatientRadiologyRequests.indexWhere((r) => r.id == request.id);
      if (pIdx >= 0) {
        selectedPatientRadiologyRequests[pIdx] = request;
        selectedPatientRadiologyRequests.refresh();
      }
      _showNotification(
        'Success',
        'Radiology request updated successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update radiology request: $e',
      );
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteRadiologyRequest(String requestId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteRadiologyRequest(requestId);
      allRadiologyRequests.removeWhere((r) => r.id == requestId);
      selectedPatientRadiologyRequests.removeWhere((r) => r.id == requestId);
      allRadiologyRequests.refresh();
      selectedPatientRadiologyRequests.refresh();
    } catch (e) {
      _showNotification('Error', 'Failed to delete radiology request: $e');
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
      final saved = entry.copyWith(id: id);
      final allIdx = allVitals.indexWhere((v) => v.id == id);
      if (allIdx >= 0) {
        allVitals[allIdx] = saved;
      } else {
        allVitals.insert(0, saved);
      }
      allVitals.refresh();

      if (selectedPatient.value?.id == saved.patientId) {
        final pIdx = selectedPatientVitals.indexWhere((v) => v.id == id);
        if (pIdx >= 0) {
          selectedPatientVitals[pIdx] = saved;
        } else {
          selectedPatientVitals.insert(0, saved);
        }
        selectedPatientVitals.refresh();
      }

      if (_boundVitalsEncounterId == saved.encounterId) {
        final eIdx = selectedEncounterVitals.indexWhere((v) => v.id == id);
        if (eIdx >= 0) {
          selectedEncounterVitals[eIdx] = saved;
        } else {
          selectedEncounterVitals.insert(0, saved);
        }
        selectedEncounterVitals.refresh();
      }

      _showNotification(
        'Success',
        'Vitals recorded successfully',
      );
      return id;
    } catch (e) {
      _showNotification('Error', 'Failed to record vitals: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateVitalEntry(VitalEntry entry) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateVitalEntry(entry);
      final allIdx = allVitals.indexWhere((v) => v.id == entry.id);
      if (allIdx >= 0) {
        allVitals[allIdx] = entry;
        allVitals.refresh();
      }
      final pIdx = selectedPatientVitals.indexWhere((v) => v.id == entry.id);
      if (pIdx >= 0) {
        selectedPatientVitals[pIdx] = entry;
        selectedPatientVitals.refresh();
      }
      final eIdx = selectedEncounterVitals.indexWhere((v) => v.id == entry.id);
      if (eIdx >= 0) {
        selectedEncounterVitals[eIdx] = entry;
        selectedEncounterVitals.refresh();
      }
      _showNotification(
        'Success',
        'Vitals updated successfully',
      );
    } catch (e) {
      _showNotification('Error', 'Failed to update vitals: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteVitalEntry(String vitalId) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteVitalEntry(vitalId);
      allVitals.removeWhere((v) => v.id == vitalId);
      selectedPatientVitals.removeWhere((v) => v.id == vitalId);
      selectedEncounterVitals.removeWhere((v) => v.id == vitalId);
      allVitals.refresh();
      selectedPatientVitals.refresh();
      selectedEncounterVitals.refresh();
    } catch (e) {
      _showNotification('Error', 'Failed to delete vitals: $e');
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
      _showNotification(
        'Success',
        '${entry.type.displayName} entry added successfully',
      );
      return id;
    } catch (e) {
      _showNotification('Error', 'Failed to add clinical entry: $e');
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
      _showNotification(
        'Success',
        '${entry.type.displayName} entry updated (v${entry.version + 1})',
      );
    } catch (e) {
      _showNotification('Error', 'Failed to update clinical entry: $e');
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
      _showNotification('Error', 'Failed to delete clinical entry: $e');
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
      final saved = record.copyWith(id: id);
      final idx = selectedEncounterFluidRecords.indexWhere((f) => f.id == id);
      if (idx >= 0) {
        selectedEncounterFluidRecords[idx] = saved;
      } else {
        selectedEncounterFluidRecords.insert(0, saved);
      }
      selectedEncounterFluidRecords.refresh();
      _showNotification('Success', 'Fluid record saved');
      return id;
    } catch (e) {
      _showNotification('Error', 'Failed to save fluid record: $e');
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateFluidRecord(FluidRecord record) async {
    try {
      isLoading.value = true;
      await _patientRepo.updateFluidRecord(record);
      final idx = selectedEncounterFluidRecords.indexWhere((f) => f.id == record.id);
      if (idx >= 0) {
        selectedEncounterFluidRecords[idx] = record;
        selectedEncounterFluidRecords.refresh();
      }
    } catch (e) {
      _showNotification('Error', 'Failed to update fluid record: $e');
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteFluidRecord(String id) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteFluidRecord(id);
      selectedEncounterFluidRecords.removeWhere((f) => f.id == id);
      selectedEncounterFluidRecords.refresh();
    } catch (e) {
      _showNotification('Error', 'Failed to delete fluid record: $e');
    } finally {
      isLoading.value = false;
    }
  }
}
