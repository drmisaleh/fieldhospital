import '../models/patient.dart';
import '../models/drug.dart';
import '../models/drug_product.dart';
import '../models/allergen_catalog.dart';
import '../models/presenting_complaint.dart';
import '../models/patient_allergy.dart';
import '../models/clinical_service.dart';
import '../models/ward.dart';
import '../models/anthropometric_measurement.dart';
import '../models/outpatient_clinic.dart';
import '../models/service_line.dart';
import '../models/pregnancy.dart';
import '../models/labour_record.dart';
import '../models/er_room.dart';
import '../models/clinical_entry.dart';
import '../models/clinical_note_type.dart';
import '../models/checkpoint_form.dart';
import '../models/clinical_action_models.dart';
import '../services/database_service.dart';
import '../models/fluid_record.dart';
import '../models/fluid_calculators.dart';
import '../models/clinical_module.dart';
import '../models/clinical_module_record.dart';
import '../models/stoma_pathway.dart';
import '../models/stoma_observation.dart';
import '../models/stump_pathway.dart';
import '../models/stump_observation.dart';
import '../models/fracture.dart';
import '../models/module_episode.dart';
import '../models/physio_episode.dart';
import '../models/physio_session.dart';
import '../models/physio_goal.dart';
import '../models/mhpss_episode.dart';
import '../models/mhpss_session.dart';
import '../models/mhpss_safety_plan.dart';
import '../models/mhpss_session_note.dart';
import '../models/therapy_group_session.dart';
import '../models/lab_models.dart';
import '../models/imaging_models.dart';
import '../models/consent.dart';

class PatientRepository {
  final DatabaseService _db;

  PatientRepository(this._db);

  DatabaseService get db => _db;

  Stream<List<Patient>> getPatientsStream() {
    return _db.getPatientsStream();
  }

  Future<List<Patient>> getPatientsOnce() {
    return _db.getPatientsOnce();
  }

  Future<String> addPatient(Patient patient) {
    return _db.addPatient(patient);
  }

  Future<Patient> registerUnidentifiedPatient({
    required Gender gender,
    required int ageYears,
    String? description,
    String? reservedMrn,
  }) {
    return _db.registerUnidentifiedPatient(
      gender: gender,
      ageYears: ageYears,
      description: description,
      reservedMrn: reservedMrn,
    );
  }

  Future<PatientIdentityProposal?> getPendingIdentityProposal(String patientId) =>
      _db.getPendingIdentityProposal(patientId);

  Future<List<PatientCodeMatch>> findPatientsByCode(String code) => _db.findPatientsByCode(code);

  Future<List<IdentityCandidate>> getIdentityCandidates(String patientId) => _db.getIdentityCandidates(patientId);

  Future<int> findIdentityCandidates(String patientId) => _db.findIdentityCandidates(patientId);

  Future<void> dismissIdentityCandidate(String candidateId, {required String note}) =>
      _db.dismissIdentityCandidate(candidateId, note: note);

  Future<PatientMerge?> getUndoableMerge(String sourcePatientId) => _db.getUndoableMerge(sourcePatientId);

  Future<Map<String, dynamic>> unmergePatients(String mergeId, {required String reason}) =>
      _db.unmergePatients(mergeId, reason: reason);

  Future<String> proposePatientIdentity({
    required String patientId,
    required String name,
    required DateTime dateOfBirth,
    required bool dobIsEstimated,
    required Gender gender,
    String? nationalId,
    List<String> phoneNumbers = const [],
    required IdentitySource source,
    required String evidence,
  }) =>
      _db.proposePatientIdentity(
        patientId: patientId,
        name: name,
        dateOfBirth: dateOfBirth,
        dobIsEstimated: dobIsEstimated,
        gender: gender,
        nationalId: nationalId,
        phoneNumbers: phoneNumbers,
        source: source,
        evidence: evidence,
      );

  Future<void> confirmPatientIdentity(String proposalId, {String? note}) =>
      _db.confirmPatientIdentity(proposalId, note: note);

  Future<void> rejectPatientIdentity(String proposalId, {required String reason, bool disputed = false}) =>
      _db.rejectPatientIdentity(proposalId, reason: reason, disputed: disputed);

  Future<void> updatePatient(Patient patient) {
    return _db.updatePatient(patient);
  }

  Stream<List<ClinicalService>> getEncounters(String patientId) {
    return _db.getEncountersStream(patientId);
  }

  /// The encounters the app works with: open, or closed since [since].
  Stream<List<ClinicalService>> getWorkingEncounters(DateTime since) {
    return _db.getWorkingEncountersStream(since);
  }

  Future<String> addEncounter(ClinicalService encounter) {
    return _db.addEncounter(encounter);
  }

  Future<void> markErSeen(String encounterId) => _db.markErSeen(encounterId);

  Future<void> checkInAdmission({
    required String encounterId,
    String? wardId,
    String? bed,
  }) =>
      _db.checkInAdmission(encounterId: encounterId, wardId: wardId, bed: bed);

  Future<void> moveBed({
    required String encounterId,
    required String wardId,
    String? bed,
    String? reason,
  }) =>
      _db.moveBed(encounterId: encounterId, wardId: wardId, bed: bed, reason: reason);

  Future<void> moveErRoom({
    required String encounterId,
    required String? roomId,
    String? reason,
    bool allowFull = false,
  }) =>
      _db.moveErRoom(
        encounterId: encounterId,
        roomId: roomId,
        reason: reason,
        allowFull: allowFull,
      );

  Future<String> startErVisit({
    required ClinicalService visit,
    VitalEntry? vitals,
    AnthropometricMeasurement? measurement,
    bool secondVisit = false,
    List<EncounterComplaint> complaints = const [],
    List<ClinicalModule> complaintModules = const [],
  }) =>
      _db.startErVisit(
        visit: visit,
        vitals: vitals,
        measurement: measurement,
        secondVisit: secondVisit,
        complaints: complaints,
        complaintModules: complaintModules,
      );

  Future<void> patchEncounter(String encounterId, Map<String, dynamic> changes) {
    return _db.patchEncounter(encounterId, changes);
  }

  /// See [DatabaseService.setOpdVisitState].
  Future<OpdVisitState> setOpdVisitState(
    String encounterId,
    OpdVisitState state, {
    String? reason,
    String? room,
    OpdVisitState? expected,
  }) =>
      _db.setOpdVisitState(
        encounterId,
        state,
        reason: reason,
        room: room,
        expected: expected,
      );

  /// See [DatabaseService.setOpdPriority].
  Future<void> setOpdPriority(String encounterId, OpdPriority? priority) =>
      _db.setOpdPriority(encounterId, priority);

  /// See [DatabaseService.restoreOpdVisit].
  Future<OpdVisitState> restoreOpdVisit(
    String encounterId, {
    OpdVisitState? expected,
  }) =>
      _db.restoreOpdVisit(encounterId, expected: expected);

  Future<void> retriageEncounter({
    required String encounterId,
    required ErTriageLevel newLevel,
    String? reason,
  }) {
    return _db.retriageEncounter(
      encounterId: encounterId,
      newLevel: newLevel,
      reason: reason,
    );
  }

  Future<Map<String, dynamic>> mergePatients({
    required String sourcePatientId,
    required String targetPatientId,
    required String reason,
  }) {
    return _db.mergePatients(
      sourcePatientId: sourcePatientId,
      targetPatientId: targetPatientId,
      reason: reason,
    );
  }

  Future<void> setEncounterModules(
      String encounterId,
      List<ClinicalModule> modules,
      Map<String, ModuleSource> sources,
      Map<String, String> reasons) {
    return _db.setEncounterModules(encounterId, modules, sources, reasons);
  }

  // --- Longitudinal pathways -------------------------------------------

  Stream<List<StomaPathway>> getStomaPathwaysForPatientStream(String patientId) =>
      _db.getStomaPathwaysForPatientStream(patientId);
  Stream<List<StomaPathway>> getOpenStomaPathwaysStream() =>
      _db.getOpenStomaPathwaysStream();
  Future<String> addStomaPathway(StomaPathway pathway) =>
      _db.addStomaPathway(pathway);
  Future<void> updateStomaPathway(StomaPathway pathway) =>
      _db.updateStomaPathway(pathway);
  Stream<List<StomaObservation>> getStomaObservationsStream(String pathwayId) =>
      _db.getStomaObservationsStream(pathwayId);
  Future<String> addStomaObservation(StomaObservation observation) =>
      _db.addStomaObservation(observation);

  Stream<List<StumpPathway>> getStumpPathwaysForPatientStream(String patientId) =>
      _db.getStumpPathwaysForPatientStream(patientId);
  Stream<List<StumpPathway>> getOpenStumpPathwaysStream() =>
      _db.getOpenStumpPathwaysStream();
  Future<String> addStumpPathway(StumpPathway pathway) =>
      _db.addStumpPathway(pathway);
  Future<void> updateStumpPathway(StumpPathway pathway) =>
      _db.updateStumpPathway(pathway);
  Stream<List<StumpObservation>> getStumpObservationsStream(String pathwayId) =>
      _db.getStumpObservationsStream(pathwayId);
  Future<String> addStumpObservation(StumpObservation observation) =>
      _db.addStumpObservation(observation);

  Stream<List<Fracture>> getFracturesForPatientStream(String patientId) =>
      _db.getFracturesForPatientStream(patientId);
  Stream<List<Fracture>> getOpenFracturesStream() =>
      _db.getOpenFracturesStream();
  Stream<List<ModuleEpisode>> getOpenModuleEpisodesStream() =>
      _db.getOpenModuleEpisodesStream();
  Future<String> addModuleEpisode(ModuleEpisode episode) =>
      _db.addModuleEpisode(episode);
  Future<void> updateModuleEpisode(ModuleEpisode episode) =>
      _db.updateModuleEpisode(episode);
  Future<String> addFracture(Fracture fracture) => _db.addFracture(fracture);
  Future<void> updateFracture(Fracture fracture) =>
      _db.updateFracture(fracture);
  Stream<List<FractureFixation>> getFractureFixationsForPatientStream(
          String patientId) =>
      _db.getFractureFixationsForPatientStream(patientId);
  Future<String> addFractureFixation(FractureFixation fixation) =>
      _db.addFractureFixation(fixation);
  Future<void> updateFractureFixation(FractureFixation fixation) =>
      _db.updateFractureFixation(fixation);
  Stream<List<FractureObservation>> getFractureObservationsForPatientStream(
          String patientId) =>
      _db.getFractureObservationsForPatientStream(patientId);
  Future<String> addFractureObservation(FractureObservation observation) =>
      _db.addFractureObservation(observation);
  Stream<List<FractureFixation>> getPinnedFixationsStream() =>
      _db.getPinnedFixationsStream();

  Stream<List<PhysioEpisode>> getPhysioEpisodesForPatientStream(String patientId) =>
      _db.getPhysioEpisodesForPatientStream(patientId);
  Stream<List<PhysioEpisode>> getOpenPhysioEpisodesStream() =>
      _db.getOpenPhysioEpisodesStream();
  Future<String> addPhysioEpisode(PhysioEpisode episode) =>
      _db.addPhysioEpisode(episode);
  Future<void> updatePhysioEpisode(PhysioEpisode episode) =>
      _db.updatePhysioEpisode(episode);
  Stream<List<PhysioSession>> getPhysioSessionsStream(String episodeId) =>
      _db.getPhysioSessionsStream(episodeId);
  Future<String> addPhysioSession(PhysioSession session) =>
      _db.addPhysioSession(session);
  Stream<List<PhysioGoal>> getPhysioGoalsStream(String episodeId) =>
      _db.getPhysioGoalsStream(episodeId);
  Future<String> addPhysioGoal(PhysioGoal goal) => _db.addPhysioGoal(goal);
  Future<void> updatePhysioGoal(PhysioGoal goal) => _db.updatePhysioGoal(goal);
  Stream<List<ConsultationActionOrder>> getDisciplineReferralsStream(
          String specialtyWire) =>
      _db.getDisciplineReferralsStream(specialtyWire);
  Stream<List<PhysioSession>> getRecentPhysioSessionsStream(DateTime since) =>
      _db.getRecentPhysioSessionsStream(since);

  Stream<List<MhpssEpisode>> getMhpssEpisodesForPatientStream(String patientId) =>
      _db.getMhpssEpisodesForPatientStream(patientId);
  Stream<List<MhpssEpisode>> getOpenMhpssEpisodesStream() =>
      _db.getOpenMhpssEpisodesStream();
  Future<String> addMhpssEpisode(MhpssEpisode episode) =>
      _db.addMhpssEpisode(episode);
  Future<void> updateMhpssEpisode(MhpssEpisode episode) =>
      _db.updateMhpssEpisode(episode);
  Stream<List<MhpssSession>> getMhpssSessionsStream(String episodeId) =>
      _db.getMhpssSessionsStream(episodeId);
  Future<String> addMhpssSession(MhpssSession session) =>
      _db.addMhpssSession(session);
  Stream<List<MhpssSafetyPlan>> getMhpssSafetyPlansStream(String episodeId) =>
      _db.getMhpssSafetyPlansStream(episodeId);
  Future<String> addMhpssSafetyPlan(MhpssSafetyPlan plan) =>
      _db.addMhpssSafetyPlan(plan);
  Future<void> updateMhpssSafetyPlan(MhpssSafetyPlan plan) =>
      _db.updateMhpssSafetyPlan(plan);
  Future<String> recordMhpssContact({
    required MhpssSession contact,
    MhpssSessionNote? note,
  }) =>
      _db.recordMhpssContact(contact: contact, note: note);
  Future<MhpssSessionNote> readMhpssNote(String noteId,
          {String context = 'chart'}) =>
      _db.readMhpssNote(noteId, context: context);
  Future<MhpssSessionNote> readMhpssNoteForContact(String sessionId,
          {String context = 'chart'}) =>
      _db.readMhpssNoteForContact(sessionId, context: context);
  Stream<List<TherapyGroupSession>> getTherapyGroupSessionsStream(
          TherapyDiscipline discipline, {DateTime? since}) =>
      _db.getTherapyGroupSessionsStream(discipline, since: since);
  Future<String> addTherapyGroupSession(TherapyGroupSession session) =>
      _db.addTherapyGroupSession(session);
  Future<void> updateTherapyGroupSession(TherapyGroupSession session) =>
      _db.updateTherapyGroupSession(session);
  Stream<List<TherapyGroupAttendance>> getTherapyGroupAttendanceStream(
          String groupSessionId) =>
      _db.getTherapyGroupAttendanceStream(groupSessionId);
  Future<String?> addGroupAttendee({
    required String groupSessionId,
    required String patientId,
    String? episodeId,
    MhpssRiskLevel? riskLevel,
  }) =>
      _db.addGroupAttendee(
          groupSessionId: groupSessionId,
          patientId: patientId,
          episodeId: episodeId,
          riskLevel: riskLevel);

  Future<void> deleteEncounter(String encounterId) {
    return _db.deleteEncounter(encounterId);
  }

  /// See [DatabaseService.markEncounterOpenedInError].
  Future<void> markEncounterOpenedInError(String encounterId, String reason) =>
      _db.markEncounterOpenedInError(encounterId, reason);

  /// See [DatabaseService.restoreEncounterOpenedInError].
  Future<void> restoreEncounterOpenedInError(String encounterId) =>
      _db.restoreEncounterOpenedInError(encounterId);

  Stream<List<ClinicalEntry>> getClinicalEntriesStream(String encounterId) {
    return _db.getClinicalEntriesStream(encounterId);
  }

  Stream<List<ClinicalEntry>> getClinicalEntriesForPatient(String patientId) {
    return _db.getClinicalEntriesForPatientStream(patientId);
  }

  Future<String> addClinicalEntry(ClinicalEntry entry) {
    return _db.addClinicalEntry(entry);
  }

  Future<void> updateClinicalEntry(ClinicalEntry entry) {
    return _db.updateClinicalEntry(entry);
  }

  Future<void> deleteClinicalEntry(String entryId) {
    return _db.deleteClinicalEntry(entryId);
  }

  // Vitals
  Stream<List<VitalEntry>> getVitalsForEncounter(String encounterId) {
    return _db.getVitalsForEncounterStream(encounterId);
  }

  Stream<List<VitalEntry>> getVitalsForPatient(String patientId) {
    return _db.getVitalsForPatientStream(patientId);
  }

  Stream<List<VitalEntry>> getAllVitals() {
    return _db.getAllVitalsStream();
  }

  Future<String> addVitalEntry(VitalEntry entry) {
    return _db.addVitalEntry(entry);
  }

  Future<void> updateVitalEntry(VitalEntry entry) {
    return _db.updateVitalEntry(entry);
  }

  Future<void> deleteVitalEntry(String vitalId) {
    return _db.deleteVitalEntry(vitalId);
  }

  Stream<List<Ward>> getWardsStream() {
    return _db.getWardsStream();
  }

  Future<String> addWard(Ward ward) {
    return _db.addWard(ward);
  }

  Future<void> updateWard(Ward ward) {
    return _db.updateWard(ward);
  }

  Future<void> deleteWard(String wardId) {
    return _db.deleteWard(wardId);
  }

  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() {
    return _db.getOutpatientClinicsStream();
  }

  Future<String> addOutpatientClinic(OutpatientClinic clinic) {
    return _db.addOutpatientClinic(clinic);
  }

  Future<void> updateOutpatientClinic(OutpatientClinic clinic) {
    return _db.updateOutpatientClinic(clinic);
  }

  Future<void> deleteOutpatientClinic(String clinicId) {
    return _db.deleteOutpatientClinic(clinicId);
  }

  Stream<List<ServiceLine>> getServiceLinesStream() => _db.getServiceLinesStream();
  Future<String> addServiceLine(ServiceLine line) => _db.addServiceLine(line);
  Future<void> updateServiceLine(ServiceLine line) => _db.updateServiceLine(line);

  Stream<List<ClinicalModuleRecord>> getClinicalModulesStream() =>
      _db.getClinicalModulesStream();
  Future<String> addClinicalModule(ClinicalModuleRecord module) =>
      _db.addClinicalModule(module);
  Future<void> updateClinicalModule(ClinicalModuleRecord module) =>
      _db.updateClinicalModule(module);

  Stream<List<ErRoom>> getErRoomsStream() => _db.getErRoomsStream();
  Future<String> addErRoom(ErRoom room) => _db.addErRoom(room);
  Future<void> updateErRoom(ErRoom room) => _db.updateErRoom(room);

  Stream<List<Pregnancy>> getCurrentPregnanciesStream() => _db.getCurrentPregnanciesStream();
  Future<String> addPregnancy(Pregnancy pregnancy) => _db.addPregnancy(pregnancy);
  Future<void> updatePregnancy(Pregnancy pregnancy) => _db.updatePregnancy(pregnancy);
  Stream<List<LabourRecord>> getOpenLabourRecordsStream() => _db.getOpenLabourRecordsStream();

  Stream<List<FluidProduct>> getFluidProductsStream() => _db.getFluidProductsStream();

  Future<String> addFluidProduct(FluidProduct product) => _db.addFluidProduct(product);

  Future<void> updateFluidProduct(FluidProduct product) => _db.updateFluidProduct(product);

  Stream<List<ClinicalNoteTypeDefinition>> getClinicalNoteTypesStream() =>
      _db.getClinicalNoteTypesStream();

  Future<String> addClinicalNoteType(ClinicalNoteTypeDefinition type) =>
      _db.addClinicalNoteType(type);

  Future<void> updateClinicalNoteType(ClinicalNoteTypeDefinition type) =>
      _db.updateClinicalNoteType(type);

  Stream<List<CheckpointForm>> getCheckpointFormsStream() =>
      _db.getCheckpointFormsStream();

  Future<String> addCheckpointForm(CheckpointForm form) =>
      _db.addCheckpointForm(form);

  Future<void> updateCheckpointForm(CheckpointForm form) =>
      _db.updateCheckpointForm(form);

  Future<void> setCheckpointFormActive(String formId, bool active) =>
      _db.setCheckpointFormActive(formId, active);

  Future<bool> checkpointFormHasResponses(String formId) =>
      _db.checkpointFormHasResponses(formId);

  Stream<List<CheckpointFormResponse>> getCheckpointFormResponsesStream(
    String encounterId,
  ) => _db.getCheckpointFormResponsesStream(encounterId);

  Future<List<CheckpointFormDue>> getCheckpointFormsDue(String encounterId) =>
      _db.getCheckpointFormsDue(encounterId);

  Future<String> saveCheckpointFormResponse({
    required String formId,
    required String encounterId,
    required Map<String, dynamic> values,
    bool sign = false,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
    String? reason,
  }) => _db.saveCheckpointFormResponse(
    formId: formId,
    encounterId: encounterId,
    values: values,
    sign: sign,
    sourceType: sourceType,
    sourceId: sourceId,
    basedOn: basedOn,
    reason: reason,
  );

  Future<String> waiveCheckpointForm({
    required String formId,
    required String encounterId,
    required String reason,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
  }) => _db.waiveCheckpointForm(
    formId: formId,
    encounterId: encounterId,
    reason: reason,
    sourceType: sourceType,
    sourceId: sourceId,
    basedOn: basedOn,
  );

  Future<void> markCheckpointResponseInError({
    required String responseId,
    required String reason,
    DateTime? basedOn,
  }) => _db.markCheckpointResponseInError(
    responseId: responseId,
    reason: reason,
    basedOn: basedOn,
  );

  Stream<List<ConsentTemplate>> getConsentTemplatesStream() =>
      _db.getConsentTemplatesStream();

  Stream<List<ConsentRecord>> getEncounterConsentsStream(String encounterId) =>
      _db.getEncounterConsentsStream(encounterId);

  Stream<List<ConsentRecord>> getConsentsForEncountersStream(
    List<String> encounterIds,
  ) => _db.getConsentsForEncountersStream(encounterIds);

  Future<int> getConsentOverrideConfirmHours() =>
      _db.getConsentOverrideConfirmHours();

  Future<String> recordConsent(ConsentDraft draft) => _db.recordConsent(draft);

  Future<void> cosignEmergencyConsent(String consentId) =>
      _db.cosignEmergencyConsent(consentId);

  Stream<List<DrugProduct>> getDrugProductsStream() => _db.getDrugProductsStream();

  Future<String> addDrugProduct(DrugProduct product) => _db.addDrugProduct(product);

  Future<void> updateDrugProduct(DrugProduct product) => _db.updateDrugProduct(product);

  Stream<List<Drug>> getDrugsStream() => _db.getDrugsStream();

  Future<String> addDrug(Drug drug) => _db.addDrug(drug);

  Future<void> updateDrug(Drug drug) => _db.updateDrug(drug);

  Stream<List<Allergen>> getAllergensStream() => _db.getAllergensStream();

  Stream<List<AllergenCrossReactivity>> getAllergenCrossReactivityStream() =>
      _db.getAllergenCrossReactivityStream();

  Stream<Map<String, List<String>>> getDrugProductAllergensStream() =>
      _db.getDrugProductAllergensStream();

  Future<void> setDrugProductAllergens(String drugProductId, List<String> codes) =>
      _db.setDrugProductAllergens(drugProductId, codes);

  Stream<Map<String, List<String>>> getDrugAllergensStream() => _db.getDrugAllergensStream();

  Future<void> setDrugAllergens(String drugId, List<String> codes) => _db.setDrugAllergens(drugId, codes);

  Stream<List<PresentingComplaint>> getPresentingComplaintsStream() =>
      _db.getPresentingComplaintsStream();
  Stream<List<ComplaintModuleLink>> getComplaintModuleLinksStream() =>
      _db.getComplaintModuleLinksStream();
  Future<void> addPresentingComplaint(PresentingComplaint complaint) =>
      _db.addPresentingComplaint(complaint);
  Future<void> updatePresentingComplaint(PresentingComplaint complaint) =>
      _db.updatePresentingComplaint(complaint);
  Future<void> setComplaintModuleLinks(String complaintCode, List<ComplaintModuleLink> links) =>
      _db.setComplaintModuleLinks(complaintCode, links);
  Stream<List<EncounterComplaint>> getEncounterComplaintsStream(String encounterId) =>
      _db.getEncounterComplaintsStream(encounterId);
  Future<String?> setEncounterComplaints(
    String encounterId,
    List<EncounterComplaint> complaints, {
    List<ClinicalModule> addModules = const [],
  }) =>
      _db.setEncounterComplaints(encounterId, complaints, addModules: addModules);

  Stream<List<PatientAllergy>> getPatientAllergiesStream(String patientId) =>
      _db.getPatientAllergiesStream(patientId);

  Stream<List<LabTest>> getLabCatalogStream({bool activeOnly = false}) =>
      _db.getLabCatalogStream(activeOnly: activeOnly);

  Future<List<LabTest>> getLabCatalog({bool activeOnly = false}) =>
      _db.getLabCatalog(activeOnly: activeOnly);

  Future<String> saveLabTest(LabTest test) => _db.saveLabTest(test);

  Stream<List<ImagingStudy>> getImagingCatalogStream({bool activeOnly = false}) =>
      _db.getImagingCatalogStream(activeOnly: activeOnly);

  Future<String> saveImagingStudy(ImagingStudy study) => _db.saveImagingStudy(study);

  Stream<List<AnthropometricMeasurement>> getAnthropometricsStream(String patientId) {
    return _db.getAnthropometricsStream(patientId);
  }

  Stream<List<AnthropometricMeasurement>> getEncounterAnthropometricsStream(String encounterId) {
    return _db.getEncounterAnthropometricsStream(encounterId);
  }

  Future<String> addAnthropometricMeasurement(AnthropometricMeasurement measurement) {
    return _db.addAnthropometricMeasurement(measurement);
  }

  Future<void> updateAnthropometricMeasurement(AnthropometricMeasurement measurement) {
    return _db.updateAnthropometricMeasurement(measurement);
  }

  Future<void> deleteAnthropometricMeasurement(String id) {
    return _db.deleteAnthropometricMeasurement(id);
  }

  // Lab Requests
  Stream<List<LabActionOrder>> getAllLabRequests() {
    return _db.getAllLabRequestsStream();
  }

  Stream<List<LabActionOrder>> getLabRequestsForEncounter(String encounterId) {
    return _db.getLabRequestsForEncounterStream(encounterId);
  }

  /// The patient's follow-ups still open, from every encounter.
  Stream<List<FollowUpActionOrder>> getOpenFollowUpsForPatient(String patientId) =>
      _db.getOpenFollowUpsForPatientStream(patientId);

  Stream<List<LabActionOrder>> getLabRequestsForPatient(String patientId) {
    return _db.getLabRequestsForPatientStream(patientId);
  }

  Future<String> addLabRequest(LabActionOrder request) {
    return _db.addLabRequest(request);
  }

  Future<void> updateLabRequest(LabActionOrder request) {
    return _db.updateLabRequest(request);
  }

  Future<void> deleteLabRequest(String requestId) {
    return _db.deleteLabRequest(requestId);
  }

  // Radiology Requests
  Stream<List<RadiologyActionOrder>> getAllRadiologyRequests() {
    return _db.getAllRadiologyRequestsStream();
  }

  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForEncounter(String encounterId) {
    return _db.getRadiologyRequestsForEncounterStream(encounterId);
  }

  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForPatient(String patientId) {
    return _db.getRadiologyRequestsForPatientStream(patientId);
  }

  Future<String> addRadiologyRequest(RadiologyActionOrder request) {
    return _db.addRadiologyRequest(request);
  }

  Future<void> updateRadiologyRequest(RadiologyActionOrder request) {
    return _db.updateRadiologyRequest(request);
  }

  Future<void> deleteRadiologyRequest(String requestId) {
    return _db.deleteRadiologyRequest(requestId);
  }

  // Fluid Balance Records
  Stream<List<FluidRecord>> getFluidRecordsForEncounter(String encounterId) {
    return _db.getFluidRecordsForEncounterStream(encounterId);
  }

  Future<String> addFluidRecord(FluidRecord record) {
    return _db.addFluidRecord(record);
  }

  Future<void> updateFluidRecord(FluidRecord record) {
    return _db.updateFluidRecord(record);
  }

  Future<void> deleteFluidRecord(String id) {
    return _db.deleteFluidRecord(id);
  }
}
