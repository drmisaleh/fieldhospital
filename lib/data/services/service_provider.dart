import 'dart:typed_data';
import 'package:get/get.dart';
import 'auth_service.dart';
import 'database_service.dart';
import 'notification_service.dart';
import 'storage_service.dart';
import 'supabase_auth_service.dart';
import 'supabase_database_service.dart';
import 'supabase_notification_service.dart';
import 'supabase_storage_service.dart';
import '../models/app_notification.dart';
import '../models/surface_layout.dart';
import '../models/user_profile.dart';
import '../models/audit_event.dart';
import '../models/role_definition.dart';
import '../models/staff_credentials.dart';
import '../models/patient.dart';
import '../models/clinical_service.dart';
import '../models/ward.dart';
import '../models/operation_theater.dart';
import '../models/anthropometric_measurement.dart';
import '../models/ward_board.dart';
import '../models/outpatient_clinic.dart';
import '../models/service_line.dart';
import '../models/pregnancy.dart';
import '../models/labour_record.dart';
import '../models/delivery_record.dart';
import '../models/antenatal_visit.dart';
import '../models/er_room.dart';
import '../models/clinical_entry.dart';
import '../models/immunisation.dart';
import '../models/patient_history.dart';
import '../models/clinical_note_type.dart';
import '../models/checkpoint_form.dart';
import '../models/clinical_note_version.dart';
import '../models/diagnosis_model.dart' hide DiagnosisPriority;
import '../models/clinical_plan_model.dart';
import '../models/staged_medication_change.dart';
import '../models/clinical_plan_template.dart';
import '../models/clinical_action_models.dart';
import '../models/surgical_dossier_models.dart';
import '../models/fluid_record.dart';
import '../models/transfusion.dart';
import '../models/roster_models.dart';
import '../models/roster_board.dart';
import '../models/fluid_calculators.dart';
import '../models/drug.dart';
import '../models/drug_product.dart';
import '../models/allergen_catalog.dart';
import '../models/presenting_complaint.dart';
import '../models/patient_allergy.dart';
import '../models/pharmacy_stock.dart';
import '../models/stock_requisition.dart';
import '../models/clinical_module.dart';
import '../models/clinical_module_record.dart';
import '../models/lab_models.dart';
import '../models/imaging_models.dart';
import '../models/order_history.dart';
import '../models/standing_order_schedule.dart';
import '../models/stoma_pathway.dart';
import '../models/stoma_observation.dart';
import '../models/stump_pathway.dart';
import '../models/stump_observation.dart';
import '../models/fracture.dart';
import '../models/primary_survey.dart';
import '../models/module_episode.dart';
import '../models/physio_episode.dart';
import '../models/physio_session.dart';
import '../models/physio_goal.dart';
import '../models/mhpss_episode.dart';
import '../models/mhpss_session.dart';
import '../models/mhpss_safety_plan.dart';
import '../models/mhpss_session_note.dart';
import '../models/therapy_group_session.dart';
import '../models/blood_unit.dart';
import '../models/blood_compatibility.dart';
import '../models/blood_donor.dart';
import '../models/lab_worklist.dart';
import '../models/mci_event.dart';
import '../models/mci_incident.dart';
import '../models/mci_tag_stock.dart';
import '../models/mci_intake.dart';
import '../models/triage_event.dart';
import '../models/smart_tools/smart_phrase.dart';
import '../models/dictionary_word.dart';
import '../models/lab_draw_schedule.dart';
import '../models/consent.dart';

class ServiceProvider extends GetxController {
  final RxBool isMockMode = false.obs;

  late final AuthService _auth;
  late final DatabaseService _db;
  late final StorageService _storage;
  late final NotificationService _notifications;

  bool get isFirebaseAvailable => false;

  @override
  void onInit() {
    super.onInit();

    _auth = SupabaseAuthService();
    _db = SupabaseDatabaseService();
    _storage = SupabaseStorageService();
    _notifications = SupabaseNotificationService();
  }

  @override
  void onClose() {
    if (_auth case final SupabaseAuthService s) {
      s.dispose();
    }
    super.onClose();
  }

  void toggleMode(bool useMock) {
    // retired
  }

  void switchMockRole(String roleId) {
    // retired
  }

  static ServiceProvider get to => Get.find<ServiceProvider>();

  AuthService get auth => _auth;
  DatabaseService get db => _db;
  StorageService get storage => _storage;
  NotificationService get notifications => _notifications;

  Future<void> executeEncounterDischarge({
    required String encounterId,
    required String patientId,
    required String dispositionOrderId,
    required EncounterDisposition disposition,
    DateTime? dischargeDateTime,
    String? dischargeSummary,
    bool isDaycare = false,
    bool isImmediate = true,
    DateTime? scheduledAdmissionDate,
    String? targetDepartment,
    String? wardId,
    String? wardName,
    String? bedNumber,
    String? transferReason,
    String? clinicId,
    String? clinicName,
    DateTime? opdFollowUpDate,
    String? opdReason,
    String? receivingFacility,
    DispositionExecution? execution,
    required String executedById,
  }) => _db.executeEncounterDischarge(
    encounterId: encounterId,
    patientId: patientId,
    dispositionOrderId: dispositionOrderId,
    disposition: disposition,
    dischargeDateTime: dischargeDateTime,
    dischargeSummary: dischargeSummary,
    isDaycare: isDaycare,
    isImmediate: isImmediate,
    scheduledAdmissionDate: scheduledAdmissionDate,
    targetDepartment: targetDepartment,
    wardId: wardId,
    wardName: wardName,
    bedNumber: bedNumber,
    transferReason: transferReason,
    clinicId: clinicId,
    clinicName: clinicName,
    opdFollowUpDate: opdFollowUpDate,
    opdReason: opdReason,
    receivingFacility: receivingFacility,
    execution: execution,
    executedById: executedById,
  );
}

// -------------------------------------------------------------
// Delegating Proxy classes to expose to Get.find<Interface>()
// -------------------------------------------------------------

class DelegatingAuthService implements AuthService {
  ServiceProvider get _sp => Get.find<ServiceProvider>();

  @override
  Stream<UserProfile?> get onAuthStateChanged => _sp.auth.onAuthStateChanged;

  @override
  UserProfile? get currentUser => _sp.auth.currentUser;

  @override
  Future<UserProfile> login(String email, String password) =>
      _sp.auth.login(email, password);

  @override
  Future<UserProfile> updateProfile({String? name, String? photoUrl}) =>
      _sp.auth.updateProfile(name: name, photoUrl: photoUrl);

  @override
  Future<List<UserProfile>> getAllUsers() => _sp.auth.getAllUsers();

  @override
  Stream<List<UserProfile>> watchAllUsers() => _sp.auth.watchAllUsers();

  @override
  Future<UserProfile?> getUserById(String uid) => _sp.auth.getUserById(uid);

  @override
  Future<UserProfile> createUser(UserProfile user, String password) =>
      _sp.auth.createUser(user, password);

  @override
  Future<UserProfile> updateUser(UserProfile user) => _sp.auth.updateUser(user);

  @override
  Future<void> toggleUserActiveStatus(String uid, bool isActive) =>
      _sp.auth.toggleUserActiveStatus(uid, isActive);

  @override
  Future<void> deleteUser(String uid) => _sp.auth.deleteUser(uid);

  @override
  Future<void> logout() => _sp.auth.logout();

  @override
  Future<List<AuditEvent>> getAuditEvents({
    String? entityType,
    String? entityId,
    int limit = 200,
  }) => _sp.auth.getAuditEvents(
        entityType: entityType,
        entityId: entityId,
        limit: limit,
      );

  @override
  Future<List<RoleDefinition>> getRoles() => _sp.auth.getRoles();

  @override
  Future<RoleDefinition> createRole(RoleDefinition role) => _sp.auth.createRole(role);

  @override
  Future<RoleDefinition> updateRole(RoleDefinition role) => _sp.auth.updateRole(role);

  @override
  Future<void> deleteRole(String roleId) => _sp.auth.deleteRole(roleId);

  @override
  String? get currentAccessToken => _sp.auth.currentAccessToken;

  @override
  Future<UserProfile> adoptSession(BadgeSession session) =>
      _sp.auth.adoptSession(session);

  @override
  Future<StaffCredentialStatus> getMyCredentialStatus() =>
      _sp.auth.getMyCredentialStatus();

  @override
  Future<void> setMyPin({String? currentPin, required String newPin}) =>
      _sp.auth.setMyPin(currentPin: currentPin, newPin: newPin);

  @override
  Future<List<StaffCredentialSummary>> getStaffCredentialOverview() =>
      _sp.auth.getStaffCredentialOverview();

  @override
  Future<IssuedBadge> issueBadge(String userId, {String? label}) =>
      _sp.auth.issueBadge(userId, label: label);

  @override
  Future<void> revokeBadge(String badgeId, String reason) =>
      _sp.auth.revokeBadge(badgeId, reason);

  @override
  Future<String> resetStaffPin(String userId) => _sp.auth.resetStaffPin(userId);

  @override
  Future<void> unlockStaffPin(String userId) => _sp.auth.unlockStaffPin(userId);
}

class DelegatingDatabaseService implements DatabaseService {
  @override
  String? get labCatalogFallbackReason => _sp.db.labCatalogFallbackReason;

  @override
  String? get imagingCatalogFallbackReason => _sp.db.imagingCatalogFallbackReason;

  ServiceProvider get _sp => Get.find<ServiceProvider>();

  @override
  Stream<List<Patient>> getPatientsStream() => _sp.db.getPatientsStream();

  @override
  Future<List<Patient>> getPatientsOnce() => _sp.db.getPatientsOnce();

  @override
  Future<String> addPatient(Patient patient) => _sp.db.addPatient(patient);

  @override
  Future<void> updatePatient(Patient patient) => _sp.db.updatePatient(patient);

  @override
  Stream<List<ClinicalService>> getEncountersStream(String patientId) =>
      _sp.db.getEncountersStream(patientId);

  @override
  Future<String> addEncounter(ClinicalService encounter) =>
      _sp.db.addEncounter(encounter);

  @override
  Future<void> moveErRoom({
    required String encounterId,
    required String? roomId,
    String? reason,
    bool allowFull = false,
  }) =>
      _sp.db.moveErRoom(
        encounterId: encounterId,
        roomId: roomId,
        reason: reason,
        allowFull: allowFull,
      );

  @override
  Stream<List<ErRoomMove>> getErRoomMovesStream(String encounterId) =>
      _sp.db.getErRoomMovesStream(encounterId);

  @override
  Stream<List<DiagnosisModel>> getDiagnosesForEncountersStream(List<String> encounterIds) =>
      _sp.db.getDiagnosesForEncountersStream(encounterIds);

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncountersStream(List<String> encounterIds) =>
      _sp.db.getMedicationOrdersForEncountersStream(encounterIds);

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncountersStream(
          List<String> encounterIds) =>
      _sp.db.getMedicationAdministrationsForEncountersStream(encounterIds);

  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncountersStream(List<String> encounterIds) =>
      _sp.db.getDoseOccurrencesForEncountersStream(encounterIds);

  @override
  Future<void> markErSeen(String encounterId) => _sp.db.markErSeen(encounterId);

  @override
  Future<void> moveBed({
    required String encounterId,
    required String wardId,
    String? bed,
    String? reason,
  }) =>
      _sp.db.moveBed(encounterId: encounterId, wardId: wardId, bed: bed, reason: reason);

  @override
  Stream<List<BedMove>> getBedMovesStream(String encounterId) =>
      _sp.db.getBedMovesStream(encounterId);

  @override
  Future<List<String>> getMyCurrentWardIds() => _sp.db.getMyCurrentWardIds();

  @override
  Future<String> addWardHandover({required String wardId, required String note}) =>
      _sp.db.addWardHandover(wardId: wardId, note: note);

  @override
  Stream<List<WardHandover>> getWardHandoversStream(String wardId) =>
      _sp.db.getWardHandoversStream(wardId);

  @override
  Future<void> checkInAdmission({
    required String encounterId,
    String? wardId,
    String? bed,
  }) =>
      _sp.db.checkInAdmission(encounterId: encounterId, wardId: wardId, bed: bed);

  @override
  Future<String> startErVisit({
    required ClinicalService visit,
    VitalEntry? vitals,
    AnthropometricMeasurement? measurement,
    bool secondVisit = false,
    List<EncounterComplaint> complaints = const [],
    List<ClinicalModule> complaintModules = const [],
  }) =>
      _sp.db.startErVisit(
        visit: visit,
        vitals: vitals,
        measurement: measurement,
        secondVisit: secondVisit,
        complaints: complaints,
        complaintModules: complaintModules,
      );

  @override
  Future<void> patchEncounter(String encounterId, Map<String, dynamic> changes) =>
      _sp.db.patchEncounter(encounterId, changes);

  @override
  Future<void> setEncounterAttending(String encounterId, String attendingId) =>
      _sp.db.setEncounterAttending(encounterId, attendingId);

  @override
  Future<OpdVisitState> setOpdVisitState(
    String encounterId,
    OpdVisitState state, {
    String? reason,
    String? room,
    OpdVisitState? expected,
  }) =>
      _sp.db.setOpdVisitState(
        encounterId,
        state,
        reason: reason,
        room: room,
        expected: expected,
      );

  @override
  Future<void> setOpdPriority(String encounterId, OpdPriority? priority) =>
      _sp.db.setOpdPriority(encounterId, priority);

  @override
  Future<OpdVisitState> restoreOpdVisit(
    String encounterId, {
    OpdVisitState? expected,
  }) =>
      _sp.db.restoreOpdVisit(encounterId, expected: expected);

  @override
  Future<Map<String, String>> getOpdVisitReasons(List<String> encounterIds) =>
      _sp.db.getOpdVisitReasons(encounterIds);

  @override
  Future<void> setEncounterModules(
          String encounterId,
          List<ClinicalModule> modules,
          Map<String, ModuleSource> sources,
          Map<String, String> reasons) =>
      _sp.db.setEncounterModules(encounterId, modules, sources, reasons);

  @override
  Future<void> setEncounterAnatomicalInjuries(
          String encounterId, List<AnatomicalInjury> injuries,
          {String? removalReason}) =>
      _sp.db.setEncounterAnatomicalInjuries(encounterId, injuries,
          removalReason: removalReason);

  // --- Longitudinal pathways -------------------------------------------

  @override
  Stream<List<StomaPathway>> getStomaPathwaysForPatientStream(String patientId) =>
      _sp.db.getStomaPathwaysForPatientStream(patientId);
  @override
  Stream<List<StomaPathway>> getOpenStomaPathwaysStream() =>
      _sp.db.getOpenStomaPathwaysStream();
  @override
  Future<String> addStomaPathway(StomaPathway pathway) =>
      _sp.db.addStomaPathway(pathway);
  @override
  Future<void> updateStomaPathway(StomaPathway pathway) =>
      _sp.db.updateStomaPathway(pathway);
  @override
  Stream<List<StomaObservation>> getStomaObservationsStream(String pathwayId) =>
      _sp.db.getStomaObservationsStream(pathwayId);
  @override
  Future<String> addStomaObservation(StomaObservation observation) =>
      _sp.db.addStomaObservation(observation);

  @override
  Stream<List<StumpPathway>> getStumpPathwaysForPatientStream(String patientId) =>
      _sp.db.getStumpPathwaysForPatientStream(patientId);
  @override
  Stream<List<StumpPathway>> getOpenStumpPathwaysStream() =>
      _sp.db.getOpenStumpPathwaysStream();
  @override
  Future<String> addStumpPathway(StumpPathway pathway) =>
      _sp.db.addStumpPathway(pathway);
  @override
  Future<void> updateStumpPathway(StumpPathway pathway) =>
      _sp.db.updateStumpPathway(pathway);
  @override
  Stream<List<StumpObservation>> getStumpObservationsStream(String pathwayId) =>
      _sp.db.getStumpObservationsStream(pathwayId);
  @override
  Future<String> addStumpObservation(StumpObservation observation) =>
      _sp.db.addStumpObservation(observation);

  @override
  Stream<List<Fracture>> getFracturesForPatientStream(String patientId) =>
      _sp.db.getFracturesForPatientStream(patientId);

  @override
  Stream<List<ModuleEpisode>> getOpenModuleEpisodesStream() =>
      _sp.db.getOpenModuleEpisodesStream();

  @override
  Future<String> addModuleEpisode(ModuleEpisode episode) =>
      _sp.db.addModuleEpisode(episode);

  @override
  Future<void> updateModuleEpisode(ModuleEpisode episode) =>
      _sp.db.updateModuleEpisode(episode);

  @override
  Stream<List<Fracture>> getOpenFracturesStream() =>
      _sp.db.getOpenFracturesStream();

  @override
  Future<String> addFracture(Fracture fracture) => _sp.db.addFracture(fracture);

  @override
  Future<void> updateFracture(Fracture fracture) =>
      _sp.db.updateFracture(fracture);

  @override
  Stream<List<FractureFixation>> getFractureFixationsForPatientStream(
          String patientId) =>
      _sp.db.getFractureFixationsForPatientStream(patientId);

  @override
  Future<String> addFractureFixation(FractureFixation fixation) =>
      _sp.db.addFractureFixation(fixation);

  @override
  Future<void> updateFractureFixation(FractureFixation fixation) =>
      _sp.db.updateFractureFixation(fixation);

  @override
  Stream<List<FractureObservation>> getFractureObservationsForPatientStream(
          String patientId) =>
      _sp.db.getFractureObservationsForPatientStream(patientId);

  @override
  Future<String> addFractureObservation(FractureObservation observation) =>
      _sp.db.addFractureObservation(observation);

  @override
  Stream<List<PrimarySurvey>> getPrimarySurveysStream(String encounterId) =>
      _sp.db.getPrimarySurveysStream(encounterId);

  @override
  Future<String> recordPrimarySurvey(PrimarySurvey survey) =>
      _sp.db.recordPrimarySurvey(survey);

  @override
  Future<void> markPrimarySurveyEnteredInError(String surveyId, String reason) =>
      _sp.db.markPrimarySurveyEnteredInError(surveyId, reason);

  @override
  Stream<Map<String, PrimarySurvey>> watchLatestPrimarySurveys(
          List<String> encounterIds) =>
      _sp.db.watchLatestPrimarySurveys(encounterIds);

  @override
  Stream<List<FractureFixation>> getPinnedFixationsStream() =>
      _sp.db.getPinnedFixationsStream();

  @override
  Stream<List<PhysioEpisode>> getPhysioEpisodesForPatientStream(
          String patientId) =>
      _sp.db.getPhysioEpisodesForPatientStream(patientId);
  @override
  Stream<List<PhysioEpisode>> getOpenPhysioEpisodesStream() =>
      _sp.db.getOpenPhysioEpisodesStream();
  @override
  Future<String> addPhysioEpisode(PhysioEpisode episode) =>
      _sp.db.addPhysioEpisode(episode);
  @override
  Future<void> updatePhysioEpisode(PhysioEpisode episode) =>
      _sp.db.updatePhysioEpisode(episode);
  @override
  Stream<List<PhysioSession>> getPhysioSessionsStream(String episodeId) =>
      _sp.db.getPhysioSessionsStream(episodeId);
  @override
  Future<String> addPhysioSession(PhysioSession session) =>
      _sp.db.addPhysioSession(session);
  @override
  Stream<List<PhysioGoal>> getPhysioGoalsStream(String episodeId) =>
      _sp.db.getPhysioGoalsStream(episodeId);
  @override
  Future<String> addPhysioGoal(PhysioGoal goal) => _sp.db.addPhysioGoal(goal);
  @override
  Future<void> updatePhysioGoal(PhysioGoal goal) =>
      _sp.db.updatePhysioGoal(goal);

  @override
  Future<void> deleteEncounter(String encounterId) =>
      _sp.db.deleteEncounter(encounterId);

  @override
  Future<void> markEncounterOpenedInError(String encounterId, String reason) =>
      _sp.db.markEncounterOpenedInError(encounterId, reason);

  @override
  Future<void> restoreEncounterOpenedInError(String encounterId) =>
      _sp.db.restoreEncounterOpenedInError(encounterId);

  @override
  Future<void> signOffOpdVisit({
    required String encounterId,
    required String patientId,
    required DispositionActionOrder order,
    DateTime? dischargeDateTime,
    String? dischargeSummary,
    String? clinicId,
    String? clinicName,
    DateTime? opdFollowUpDate,
    String? opdReason,
    DispositionExecution? execution,
    required String executedById,
    List<ClinicalAction> nextVisitOrders = const [],
  }) => _sp.db.signOffOpdVisit(
        encounterId: encounterId,
        patientId: patientId,
        order: order,
        dischargeDateTime: dischargeDateTime,
        dischargeSummary: dischargeSummary,
        clinicId: clinicId,
        clinicName: clinicName,
        opdFollowUpDate: opdFollowUpDate,
        opdReason: opdReason,
        execution: execution,
        executedById: executedById,
        nextVisitOrders: nextVisitOrders,
      );

  @override
  Future<void> executeEncounterDischarge({
    required String encounterId,
    required String patientId,
    required String dispositionOrderId,
    required EncounterDisposition disposition,
    DateTime? dischargeDateTime,
    String? dischargeSummary,
    bool isDaycare = false,
    bool isImmediate = true,
    DateTime? scheduledAdmissionDate,
    String? targetDepartment,
    String? wardId,
    String? wardName,
    String? bedNumber,
    String? transferReason,
    String? clinicId,
    String? clinicName,
    DateTime? opdFollowUpDate,
    String? opdReason,
    String? receivingFacility,
    DispositionExecution? execution,
    required String executedById,
  }) =>
      _sp.db.executeEncounterDischarge(
        encounterId: encounterId,
        patientId: patientId,
        dispositionOrderId: dispositionOrderId,
        disposition: disposition,
        dischargeDateTime: dischargeDateTime,
        dischargeSummary: dischargeSummary,
        isDaycare: isDaycare,
        isImmediate: isImmediate,
        scheduledAdmissionDate: scheduledAdmissionDate,
        targetDepartment: targetDepartment,
        wardId: wardId,
        wardName: wardName,
        bedNumber: bedNumber,
        transferReason: transferReason,
        clinicId: clinicId,
        clinicName: clinicName,
        opdFollowUpDate: opdFollowUpDate,
        opdReason: opdReason,
        receivingFacility: receivingFacility,
        execution: execution,
        executedById: executedById,
      );

  @override
  Future<void> dispatchDispositionOrder(String dispositionOrderId) =>
      _sp.db.dispatchDispositionOrder(dispositionOrderId);

  @override
  Future<void> revertEncounterDischarge(String encounterId, {required String reason}) =>
      _sp.db.revertEncounterDischarge(encounterId, reason: reason);

  @override
  Stream<List<ClinicalEntry>> getClinicalEntriesStream(String encounterId) =>
      _sp.db.getClinicalEntriesStream(encounterId);

  @override
  Stream<List<ClinicalEntry>> getClinicalEntriesForPatientStream(String patientId) =>
      _sp.db.getClinicalEntriesForPatientStream(patientId);

  @override
  Future<String> addClinicalEntry(ClinicalEntry entry) =>
      _sp.db.addClinicalEntry(entry);

  @override
  Future<void> updateClinicalEntry(ClinicalEntry entry) =>
      _sp.db.updateClinicalEntry(entry);

  @override
  Future<void> deleteClinicalEntry(String entryId) =>
      _sp.db.deleteClinicalEntry(entryId);

  @override
  Future<List<ClinicalNoteVersion>> getClinicalNoteVersions(
          ClinicalEntry note) =>
      _sp.db.getClinicalNoteVersions(note);

  @override
  Future<ClinicalEntry> signClinicalNote(String noteId) =>
      _sp.db.signClinicalNote(noteId);

  @override
  Future<ClinicalEntry> cosignClinicalNote(String noteId) =>
      _sp.db.cosignClinicalNote(noteId);

  @override
  Future<List<NoteAwaitingCosign>> getNotesAwaitingCosign() =>
      _sp.db.getNotesAwaitingCosign();

  @override
  Future<ClinicalEntry> markNoteEnteredInError(String noteId, String reason) =>
      _sp.db.markNoteEnteredInError(noteId, reason);

  @override
  Future<ClinicalEntry> addNoteAddendum({
    required String parentNoteId,
    required String reason,
    ClinicalEntry? content,
  }) =>
      _sp.db.addNoteAddendum(
        parentNoteId: parentNoteId,
        reason: reason,
        content: content,
      );

  // Vitals
  @override
  Stream<List<VitalEntry>> getVitalsForEncounterStream(String encounterId) =>
      _sp.db.getVitalsForEncounterStream(encounterId);

  @override
  Stream<List<VitalEntry>> getVitalsForPatientStream(String patientId) =>
      _sp.db.getVitalsForPatientStream(patientId);

  @override
  Stream<List<VitalEntry>> getAllVitalsStream() => _sp.db.getAllVitalsStream();

  @override
  Future<String> addVitalEntry(VitalEntry entry) => _sp.db.addVitalEntry(entry);

  @override
  Future<void> updateVitalEntry(VitalEntry entry) =>
      _sp.db.updateVitalEntry(entry);

  @override
  Future<void> deleteVitalEntry(String vitalId) =>
      _sp.db.deleteVitalEntry(vitalId);

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalQueueStream() =>
      _sp.db.getSurgicalQueueStream();

  @override
  Stream<List<SurgeryActionOrder>> getSurgicalRecordsForEncounter(
    String encounterId,
  ) => _sp.db.getSurgicalRecordsForEncounter(encounterId);

  @override
  Stream<List<SurgicalProcedure>> getSurgeryProceduresStream(String surgeryId) =>
      _sp.db.getSurgeryProceduresStream(surgeryId);

  @override
  Stream<List<SurgicalProcedure>> getEncounterProceduresStream(String encounterId) =>
      _sp.db.getEncounterProceduresStream(encounterId);

  @override
  Future<String> addSurgicalRecord(SurgeryActionOrder record) =>
      _sp.db.addSurgicalRecord(record);

  @override
  Future<void> updateSurgicalRecord(SurgeryActionOrder record) =>
      _sp.db.updateSurgicalRecord(record);

  @override
  Future<String> addSurgeryProcedure(SurgicalProcedure procedure) =>
      _sp.db.addSurgeryProcedure(procedure);

  @override
  Future<void> updateSurgeryProcedure(SurgicalProcedure procedure) =>
      _sp.db.updateSurgeryProcedure(procedure);

  @override
  Future<void> deleteSurgeryProcedure(String procedureId) =>
      _sp.db.deleteSurgeryProcedure(procedureId);

  @override
  Future<void> updateSurgeryAnesthesia(
    String surgeryId,
    AnesthesiaRecord record,
  ) => _sp.db.updateSurgeryAnesthesia(surgeryId, record);

  @override
  Future<void> updateSurgeryNursing(
    String surgeryId,
    NursingRecord record,
  ) => _sp.db.updateSurgeryNursing(surgeryId, record);

  @override
  Future<void> updateSurgeryOpReport(
    String surgeryId,
    OperativeReport report,
  ) => _sp.db.updateSurgeryOpReport(surgeryId, report);

  @override
  Future<void> deleteSurgicalRecord(String recordId) =>
      _sp.db.deleteSurgicalRecord(recordId);

  // Perioperative Dossier Records
  @override
  Stream<WhoSurgicalChecklist?> getWhoChecklistStream(String surgeryId) =>
      _sp.db.getWhoChecklistStream(surgeryId);

  @override
  Future<void> saveWhoChecklist(WhoSurgicalChecklist checklist) =>
      _sp.db.saveWhoChecklist(checklist);

  @override
  Stream<SurgicalAnesthesiaRecord?> getSurgicalAnesthesiaRecordStream(
    String surgeryId,
  ) => _sp.db.getSurgicalAnesthesiaRecordStream(surgeryId);

  @override
  Future<void> saveSurgicalAnesthesiaRecord(SurgicalAnesthesiaRecord record) =>
      _sp.db.saveSurgicalAnesthesiaRecord(record);

  @override
  Stream<PerioperativeNurseRecord?> getPerioperativeNurseRecordStream(
    String surgeryId,
  ) => _sp.db.getPerioperativeNurseRecordStream(surgeryId);

  @override
  Future<void> savePerioperativeNurseRecord(PerioperativeNurseRecord record) =>
      _sp.db.savePerioperativeNurseRecord(record);

  @override
  Stream<PacuRecoveryRecord?> getPacuRecoveryRecordStream(String surgeryId) =>
      _sp.db.getPacuRecoveryRecordStream(surgeryId);

  @override
  Future<void> savePacuRecoveryRecord(PacuRecoveryRecord record) =>
      _sp.db.savePacuRecoveryRecord(record);

  @override
  Stream<List<ClinicalService>> getAllEncountersStream() =>
      _sp.db.getAllEncountersStream();

  @override
  Stream<List<ClinicalService>> getWorkingEncountersStream(DateTime since) =>
      _sp.db.getWorkingEncountersStream(since);

  @override
  Future<ClinicalService?> getEncounterById(String encounterId) =>
      _sp.db.getEncounterById(encounterId);

  @override
  Stream<List<Ward>> getWardsStream() => _sp.db.getWardsStream();

  @override
  Future<String> addWard(Ward ward) => _sp.db.addWard(ward);

  @override
  Future<void> updateWard(Ward ward) => _sp.db.updateWard(ward);

  @override
  Future<void> deleteWard(String wardId) => _sp.db.deleteWard(wardId);

  @override
  Stream<List<OperationTheater>> getOTsStream() => _sp.db.getOTsStream();

  @override
  Future<String> addOT(OperationTheater ot) => _sp.db.addOT(ot);

  @override
  Future<void> updateOT(OperationTheater ot) => _sp.db.updateOT(ot);

  @override
  Future<void> deleteOT(String otId) => _sp.db.deleteOT(otId);

  @override
  Stream<List<FluidProduct>> getFluidProductsStream() => _sp.db.getFluidProductsStream();

  @override
  Future<String> addFluidProduct(FluidProduct product) => _sp.db.addFluidProduct(product);

  @override
  Future<void> updateFluidProduct(FluidProduct product) => _sp.db.updateFluidProduct(product);

  @override
  Stream<List<ClinicalNoteTypeDefinition>> getClinicalNoteTypesStream() =>
      _sp.db.getClinicalNoteTypesStream();

  @override
  Future<String> addClinicalNoteType(ClinicalNoteTypeDefinition type) =>
      _sp.db.addClinicalNoteType(type);

  @override
  Future<void> updateClinicalNoteType(ClinicalNoteTypeDefinition type) =>
      _sp.db.updateClinicalNoteType(type);

  @override
  Stream<List<CheckpointForm>> getCheckpointFormsStream() =>
      _sp.db.getCheckpointFormsStream();

  @override
  Future<String> addCheckpointForm(CheckpointForm form) =>
      _sp.db.addCheckpointForm(form);

  @override
  Future<void> updateCheckpointForm(CheckpointForm form) =>
      _sp.db.updateCheckpointForm(form);

  @override
  Future<void> setCheckpointFormActive(String formId, bool active) =>
      _sp.db.setCheckpointFormActive(formId, active);

  @override
  Future<bool> checkpointFormHasResponses(String formId) =>
      _sp.db.checkpointFormHasResponses(formId);

  @override
  Stream<List<CheckpointFormResponse>> getCheckpointFormResponsesStream(
    String encounterId,
  ) => _sp.db.getCheckpointFormResponsesStream(encounterId);

  @override
  Future<List<CheckpointFormDue>> getCheckpointFormsDue(String encounterId) =>
      _sp.db.getCheckpointFormsDue(encounterId);

  @override
  Stream<Map<String, CheckpointDueSummary>> watchCheckpointDueSummaries(
    List<String> encounterIds,
  ) => _sp.db.watchCheckpointDueSummaries(encounterIds);

  @override
  Stream<void> watchCheckpointFormsDueChanges(
    String encounterId,
    String patientId,
  ) => _sp.db.watchCheckpointFormsDueChanges(encounterId, patientId);

  @override
  Future<String> saveCheckpointFormResponse({
    required String formId,
    required String encounterId,
    required Map<String, dynamic> values,
    bool sign = false,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
    String? reason,
  }) => _sp.db.saveCheckpointFormResponse(
    formId: formId,
    encounterId: encounterId,
    values: values,
    sign: sign,
    sourceType: sourceType,
    sourceId: sourceId,
    basedOn: basedOn,
    reason: reason,
  );

  @override
  Future<String> waiveCheckpointForm({
    required String formId,
    required String encounterId,
    required String reason,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
  }) => _sp.db.waiveCheckpointForm(
    formId: formId,
    encounterId: encounterId,
    reason: reason,
    sourceType: sourceType,
    sourceId: sourceId,
    basedOn: basedOn,
  );

  @override
  Future<void> markCheckpointResponseInError({
    required String responseId,
    required String reason,
    DateTime? basedOn,
  }) => _sp.db.markCheckpointResponseInError(
    responseId: responseId,
    reason: reason,
    basedOn: basedOn,
  );

  @override
  Stream<List<ConsentTemplate>> getConsentTemplatesStream() =>
      _sp.db.getConsentTemplatesStream();

  @override
  Stream<List<ConsentRecord>> getEncounterConsentsStream(String encounterId) =>
      _sp.db.getEncounterConsentsStream(encounterId);

  @override
  Stream<List<ConsentRecord>> getConsentsForEncountersStream(
    List<String> encounterIds,
  ) => _sp.db.getConsentsForEncountersStream(encounterIds);

  @override
  Future<int> getConsentOverrideConfirmHours() =>
      _sp.db.getConsentOverrideConfirmHours();

  @override
  Future<String> recordConsent(ConsentDraft draft) =>
      _sp.db.recordConsent(draft);

  @override
  Future<void> cosignEmergencyConsent(String consentId) =>
      _sp.db.cosignEmergencyConsent(consentId);

  @override
  Stream<List<DrugProduct>> getDrugProductsStream() => _sp.db.getDrugProductsStream();

  @override
  Future<String> addDrugProduct(DrugProduct product) => _sp.db.addDrugProduct(product);

  @override
  Future<void> updateDrugProduct(DrugProduct product) => _sp.db.updateDrugProduct(product);

  @override
  Stream<List<Drug>> getDrugsStream() => _sp.db.getDrugsStream();

  @override
  Future<String> addDrug(Drug drug) => _sp.db.addDrug(drug);

  @override
  Future<void> updateDrug(Drug drug) => _sp.db.updateDrug(drug);

  @override
  Stream<List<Allergen>> getAllergensStream() => _sp.db.getAllergensStream();

  @override
  Stream<List<AllergenCrossReactivity>> getAllergenCrossReactivityStream() =>
      _sp.db.getAllergenCrossReactivityStream();

  @override
  Stream<Map<String, List<String>>> getDrugProductAllergensStream() =>
      _sp.db.getDrugProductAllergensStream();

  @override
  Future<void> setDrugProductAllergens(String drugProductId, List<String> codes) =>
      _sp.db.setDrugProductAllergens(drugProductId, codes);

  @override
  Stream<Map<String, List<String>>> getDrugAllergensStream() => _sp.db.getDrugAllergensStream();

  @override
  Future<void> setDrugAllergens(String drugId, List<String> codes) => _sp.db.setDrugAllergens(drugId, codes);

  @override
  Future<void> addAllergen(Allergen allergen) => _sp.db.addAllergen(allergen);

  @override
  Future<void> updateAllergen(Allergen allergen) => _sp.db.updateAllergen(allergen);

  @override
  Stream<List<PresentingComplaint>> getPresentingComplaintsStream() =>
      _sp.db.getPresentingComplaintsStream();

  @override
  Stream<List<ComplaintModuleLink>> getComplaintModuleLinksStream() =>
      _sp.db.getComplaintModuleLinksStream();

  @override
  Future<void> addPresentingComplaint(PresentingComplaint complaint) =>
      _sp.db.addPresentingComplaint(complaint);

  @override
  Future<void> updatePresentingComplaint(PresentingComplaint complaint) =>
      _sp.db.updatePresentingComplaint(complaint);

  @override
  Future<void> setComplaintModuleLinks(String complaintCode, List<ComplaintModuleLink> links) =>
      _sp.db.setComplaintModuleLinks(complaintCode, links);

  @override
  Stream<List<EncounterComplaint>> getEncounterComplaintsStream(String encounterId) =>
      _sp.db.getEncounterComplaintsStream(encounterId);

  @override
  Future<String?> setEncounterComplaints(
    String encounterId,
    List<EncounterComplaint> complaints, {
    List<ClinicalModule> addModules = const [],
  }) =>
      _sp.db.setEncounterComplaints(encounterId, complaints, addModules: addModules);

  @override
  Stream<List<PatientAllergy>> getPatientAllergiesStream(String patientId) =>
      _sp.db.getPatientAllergiesStream(patientId);

  @override
  Future<List<PatientAllergy>> getPatientAllergiesOnce(String patientId) =>
      _sp.db.getPatientAllergiesOnce(patientId);

  @override
  Future<String> addPatientAllergy(PatientAllergy allergy) => _sp.db.addPatientAllergy(allergy);

  @override
  Future<void> updatePatientAllergy(PatientAllergy allergy) => _sp.db.updatePatientAllergy(allergy);

  @override
  Future<void> setPatientAllergyStatus(String patientId, PatientAllergyStatus status) =>
      _sp.db.setPatientAllergyStatus(patientId, status);

  @override
  Future<void> reviewPatientAllergies(String patientId) => _sp.db.reviewPatientAllergies(patientId);

  @override
  Stream<List<PatientHistoryEntry>> getPatientHistoryEntriesStream(String patientId) =>
      _sp.db.getPatientHistoryEntriesStream(patientId);

  @override
  Stream<List<PatientHistoryReview>> getPatientHistoryReviewsStream(String patientId) =>
      _sp.db.getPatientHistoryReviewsStream(patientId);

  @override
  Stream<List<SurgeryActionOrder>> getSurgeriesForPatientStream(String patientId) =>
      _sp.db.getSurgeriesForPatientStream(patientId);

  @override
  Future<String> savePatientHistoryEntry(PatientHistoryEntry entry, {String? encounterId}) =>
      _sp.db.savePatientHistoryEntry(entry, encounterId: encounterId);

  @override
  Future<void> strikePatientHistoryEntry(String entryId, String reason) =>
      _sp.db.strikePatientHistoryEntry(entryId, reason);

  @override
  Future<String> addReportedCondition({
    required String patientId,
    required String name,
    String? icd10Code,
    String? icd10Title,
    DateTime? onsetDate,
    bool resolved = false,
    HistorySource source = HistorySource.patient,
    String? notes,
  }) =>
      _sp.db.addReportedCondition(
        patientId: patientId,
        name: name,
        icd10Code: icd10Code,
        icd10Title: icd10Title,
        onsetDate: onsetDate,
        resolved: resolved,
        source: source,
        notes: notes,
      );

  @override
  Future<void> reviewPatientHistory(
    String patientId,
    Set<HistorySection> sections, {
    String? encounterId,
    Set<HistorySection> nothingToReport = const {},
  }) =>
      _sp.db.reviewPatientHistory(patientId, sections, encounterId: encounterId, nothingToReport: nothingToReport);

  @override
  Future<HistoryReviewPolicy> getHistoryReviewPolicy() => _sp.db.getHistoryReviewPolicy();

  @override
  Future<ClinicalEntry?> getLatestHistoryNote(String patientId) => _sp.db.getLatestHistoryNote(patientId);

  @override
  Stream<List<MedicationReconciliation>> getMedicationReconciliationsStream(String encounterId) =>
      _sp.db.getMedicationReconciliationsStream(encounterId);

  @override
  Future<void> recordMedicationReconciliation(
    String encounterId,
    ReconciliationKind kind,
    List<ReconciledMedicine> decisions, {
    String? note,
  }) =>
      _sp.db.recordMedicationReconciliation(encounterId, kind, decisions, note: note);

  @override
  Future<void> setHistoryReviewDays(Map<HistorySection, int> days) => _sp.db.setHistoryReviewDays(days);

  @override
  Stream<List<MedicationOrder>> getActiveMedicationOrdersStream() =>
      _sp.db.getActiveMedicationOrdersStream();

  @override
  Future<void> verifyMedicationOrder({
    required String orderId,
    required VerificationStatus status,
    String? note,
    String? performedBy,
    String? performedById,
  }) =>
      _sp.db.verifyMedicationOrder(
        orderId: orderId,
        status: status,
        note: note,
        performedBy: performedBy,
        performedById: performedById,
      );

  @override
  Future<String> dispenseMedication({
    required String orderId,
    required DispenseKind kind,
    required double quantity,
    required String unit,
    int? daysSupply,
    String? batchNumber,
    DateTime? expiryDate,
    String? receivedBy,
    String? notes,
    bool settle = false,
    String? stockItemId,
    String? witnessAttestationId,
    bool reusable = true,
    String? unfitReason,
    bool? counselled,
    String? dispensedBy,
    String? dispensedById,
  }) =>
      _sp.db.dispenseMedication(
        stockItemId: stockItemId,
        witnessAttestationId: witnessAttestationId,
        reusable: reusable,
        unfitReason: unfitReason,
        counselled: counselled,
        orderId: orderId,
        kind: kind,
        quantity: quantity,
        unit: unit,
        daysSupply: daysSupply,
        batchNumber: batchNumber,
        expiryDate: expiryDate,
        receivedBy: receivedBy,
        notes: notes,
        settle: settle,
        dispensedBy: dispensedBy,
        dispensedById: dispensedById,
      );

  @override
  Stream<List<DispenseEvent>> getDispenseEventsSinceStream(DateTime since) =>
      _sp.db.getDispenseEventsSinceStream(since);

  @override
  Stream<List<StockItem>> getStockItemsStream() => _sp.db.getStockItemsStream();

  @override
  Stream<List<BloodUnit>> getBloodUnitsStream() => _sp.db.getBloodUnitsStream();

  @override
  Future<String> receiveBloodUnit({
    required String donationNumber,
    required BloodComponent component,
    required AboGroup abo,
    required RhD rh,
    required double volumeMl,
    DateTime? collectedAt,
    DateTime? expiresAt,
    bool isFresh = false,
    String locationCode = bloodBankLocation,
    String? donorId,
    String? supplierRef,
    Map<BloodScreeningAssay, BloodScreening> screening = const {},
    ScreeningSource screeningSource = ScreeningSource.supplier,
  }) =>
      _sp.db.receiveBloodUnit(
        donationNumber: donationNumber,
        component: component,
        abo: abo,
        rh: rh,
        volumeMl: volumeMl,
        collectedAt: collectedAt,
        expiresAt: expiresAt,
        isFresh: isFresh,
        locationCode: locationCode,
        donorId: donorId,
        supplierRef: supplierRef,
        screening: screening,
        screeningSource: screeningSource,
      );

  @override
  Future<BloodUnitStatus> recordBloodUnitScreening(
    String bloodUnitId,
    Map<BloodScreeningAssay, BloodScreening> screening,
  ) =>
      _sp.db.recordBloodUnitScreening(bloodUnitId, screening);

  @override
  Future<void> discardBloodUnit(String bloodUnitId, String reason) =>
      _sp.db.discardBloodUnit(bloodUnitId, reason);

  @override
  Future<int> expireBloodUnits() => _sp.db.expireBloodUnits();

  @override
  Stream<List<StandingOrderCheck>> getStandingOrderChecksForEncounterStream(
    String encounterId,
  ) =>
      _sp.db.getStandingOrderChecksForEncounterStream(encounterId);

  @override
  Stream<List<ClinicalAction>> getActionsForEncountersStream(List<String> encounterIds) =>
      _sp.db.getActionsForEncountersStream(encounterIds);

  @override
  Stream<List<StandingOrderCheck>> getStandingOrderChecksForEncountersStream(
    List<String> encounterIds,
  ) =>
      _sp.db.getStandingOrderChecksForEncountersStream(encounterIds);

  @override
  Stream<List<LabResult>> getLabResultsForActionsStream(List<String> actionIds) =>
      _sp.db.getLabResultsForActionsStream(actionIds);

  @override
  Future<List<ActionEvent>> getActionEvents(String actionId) =>
      _sp.db.getActionEvents(actionId);

  @override
  Future<void> discontinueOrder(String actionId, String reason) =>
      _sp.db.discontinueOrder(actionId, reason);

  @override
  Future<void> cancelOrder(String actionId, String reason) =>
      _sp.db.cancelOrder(actionId, reason);

  @override
  Future<void> completeFollowUp(String actionId, {String? note}) =>
      _sp.db.completeFollowUp(actionId, note: note);

  @override
  Future<void> cancelFollowUp(String actionId, String reason) =>
      _sp.db.cancelFollowUp(actionId, reason);

  @override
  Future<int> stopLabSeries(String seriesId, String reason) =>
      _sp.db.stopLabSeries(seriesId, reason);

  @override
  Future<LabRoundTimes> getLabRoundTimes() => _sp.db.getLabRoundTimes();

  @override
  Future<void> setLabRoundTimes(LabRoundTimes times) => _sp.db.setLabRoundTimes(times);

  @override
  Future<String> getFacilityTimeZone() => _sp.db.getFacilityTimeZone();

  @override
  Future<void> setFacilityTimeZone(String timeZone) => _sp.db.setFacilityTimeZone(timeZone);

  @override
  Future<String> getFacilityName() => _sp.db.getFacilityName();

  @override
  Future<void> setFacilityName(String name) => _sp.db.setFacilityName(name);

  @override
  Future<int> releaseOrders(List<String> actionIds) => _sp.db.releaseOrders(actionIds);

  @override
  Future<String> enterVerbalOrder({
    required String encounterId,
    required ClinicalAction order,
    required String mode,
    required String orderedById,
  }) =>
      _sp.db.enterVerbalOrder(
        encounterId: encounterId,
        order: order,
        mode: mode,
        orderedById: orderedById,
      );

  @override
  Future<void> cosignOrder(String actionId, {String? reason}) =>
      _sp.db.cosignOrder(actionId, reason: reason);

  @override
  Future<String> replaceOrder(String actionId, String reason, ClinicalAction replacement) =>
      _sp.db.replaceOrder(actionId, reason, replacement);

  @override
  Future<int> acknowledgeOrders(List<String> actionIds) =>
      _sp.db.acknowledgeOrders(actionIds);

  @override
  Future<void> recordStandingOrderCheck(String actionId, {String? note}) =>
      _sp.db.recordStandingOrderCheck(actionId, note: note);

  @override
  Future<void> reviewResult(String actionId, {String? criticalResponse}) =>
      _sp.db.reviewResult(actionId, criticalResponse: criticalResponse);

  @override
  Future<void> advanceLabSpecimen({
    required String labRequestId,
    required LabSpecimenStage to,
    String? notes,
  }) =>
      _sp.db.advanceLabSpecimen(
          labRequestId: labRequestId, to: to, notes: notes);

  @override
  Future<void> startLabRun({required String labRequestId}) =>
      _sp.db.startLabRun(labRequestId: labRequestId);

  @override
  Future<void> rejectLabSpecimen({
    required String labRequestId,
    required String reason,
    String? notes,
  }) =>
      _sp.db.rejectLabSpecimen(
        labRequestId: labRequestId,
        reason: reason,
        notes: notes,
      );

  @override
  Future<void> recordLabCriticalCallback({
    required String labRequestId,
    required String recipientName,
    required bool readBackConfirmed,
    String? notes,
  }) =>
      _sp.db.recordLabCriticalCallback(
        labRequestId: labRequestId,
        recipientName: recipientName,
        readBackConfirmed: readBackConfirmed,
        notes: notes,
      );

  @override
  Stream<List<BloodDonor>> getBloodDonorsStream() =>
      _sp.db.getBloodDonorsStream();

  @override
  Future<String> saveBloodDonor(BloodDonor donor) => _sp.db.saveBloodDonor(donor);

  @override
  Future<String> recordBloodDonation({
    required String donorId,
    double? volumeMl,
    DateTime? collectedAt,
    List<String> bloodUnitIds = const [],
    String? notes,
  }) =>
      _sp.db.recordBloodDonation(
          donorId: donorId,
          volumeMl: volumeMl,
          collectedAt: collectedAt,
          bloodUnitIds: bloodUnitIds,
          notes: notes);

  @override
  Future<List<({String patientId, String patientName, String donationNumber})>>
      bloodLookbackRecipients(String donorId) =>
          _sp.db.bloodLookbackRecipients(donorId);

  @override
  Future<List<String>> emergencyRelease({
    required String patientId,
    required BloodComponent component,
    required int count,
    required String reason,
  }) =>
      _sp.db.emergencyRelease(
          patientId: patientId,
          component: component,
          count: count,
          reason: reason);

  @override
  Future<Map<BloodComponent, ({int released, int wanted})>> activateMtp({
    required String patientId,
    required String reason,
  }) =>
      _sp.db.activateMtp(patientId: patientId, reason: reason);

  @override
  Future<String?> transfusionStartRefusal({
    required String bloodUnitId,
    required String patientId,
  }) =>
      _sp.db.transfusionStartRefusal(
          bloodUnitId: bloodUnitId, patientId: patientId);

  @override
  Stream<List<BloodGroupResult>> getBloodGroupsStream() =>
      _sp.db.getBloodGroupsStream();

  @override
  Future<PatientBloodGroupRecord> getPatientBloodGroupRecord(String patientId) =>
      _sp.db.getPatientBloodGroupRecord(patientId);

  @override
  Future<void> changePatientBloodGroup({
    required String patientId,
    required String? group,
    required String reason,
  }) =>
      _sp.db.changePatientBloodGroup(patientId: patientId, group: group, reason: reason);

  @override
  Future<String> recordBloodGroup({
    required String patientId,
    required AboGroup abo,
    required RhD rh,
    required String specimenId,
    bool antibodyScreenPositive = false,
    String? antibodySpecificity,
    String? notes,
  }) =>
      _sp.db.recordBloodGroup(
        patientId: patientId,
        abo: abo,
        rh: rh,
        specimenId: specimenId,
        antibodyScreenPositive: antibodyScreenPositive,
        antibodySpecificity: antibodySpecificity,
        notes: notes,
      );

  @override
  Stream<List<BloodCrossmatch>> getBloodCrossmatchesStream() =>
      _sp.db.getBloodCrossmatchesStream();

  @override
  Future<void> reserveBloodUnit(String bloodUnitId, String patientId) =>
      _sp.db.reserveBloodUnit(bloodUnitId, patientId);

  @override
  Future<void> releaseBloodUnit(String bloodUnitId, {String? reason}) =>
      _sp.db.releaseBloodUnit(bloodUnitId, reason: reason);

  @override
  Future<String> recordCrossmatch({
    required String bloodUnitId,
    required String patientId,
    required String specimenId,
    required DateTime specimenCollectedAt,
    required bool compatible,
    String? method,
    String? notes,
  }) =>
      _sp.db.recordCrossmatch(
        bloodUnitId: bloodUnitId,
        patientId: patientId,
        specimenId: specimenId,
        specimenCollectedAt: specimenCollectedAt,
        compatible: compatible,
        method: method,
        notes: notes,
      );

  @override
  Future<void> issueBloodUnit({
    required String bloodUnitId,
    required String patientId,
    String? destination,
  }) =>
      _sp.db.issueBloodUnit(
        bloodUnitId: bloodUnitId,
        patientId: patientId,
        destination: destination,
      );

  @override
  Future<BloodUnitStatus> returnBloodUnit(String bloodUnitId,
          {String? reason}) =>
      _sp.db.returnBloodUnit(bloodUnitId, reason: reason);

  @override
  Stream<List<StockMovement>> getStockMovementsStream(List<String> stockItemIds) =>
      _sp.db.getStockMovementsStream(stockItemIds);

  @override
  Future<String> receiveStock({
    required String drugProductId,
    required String batchNumber,
    required DateTime expiryDate,
    required double quantity,
    String? unit,
    String location = pharmacyLocation,
    String? reason,
    String? witnessAttestationId,
    String? performedBy,
    String? performedById,
  }) =>
      _sp.db.receiveStock(
        drugProductId: drugProductId,
        batchNumber: batchNumber,
        expiryDate: expiryDate,
        quantity: quantity,
        unit: unit,
        location: location,
        reason: reason,
        witnessAttestationId: witnessAttestationId,
        performedBy: performedBy,
        performedById: performedById,
      );

  @override
  Future<void> adjustStock({
    required String stockItemId,
    required StockMovementKind kind,
    required double quantity,
    required String reason,
    String? witnessAttestationId,
    CountReason? reasonCode,
    String? performedBy,
    String? performedById,
  }) =>
      _sp.db.adjustStock(
        stockItemId: stockItemId,
        kind: kind,
        quantity: quantity,
        reason: reason,
        witnessAttestationId: witnessAttestationId,
        reasonCode: reasonCode,
        performedBy: performedBy,
        performedById: performedById,
      );

  @override
  Stream<List<StockCountDiscrepancy>> getStockDiscrepanciesStream() => _sp.db.getStockDiscrepanciesStream();

  @override
  Future<void> resolveStockDiscrepancy(String id, {required bool approve, String? note}) =>
      _sp.db.resolveStockDiscrepancy(id, approve: approve, note: note);

  @override
  Future<void> releaseControlledProduct(String productId, {required String reason, required String witnessAttestationId}) =>
      _sp.db.releaseControlledProduct(productId, reason: reason, witnessAttestationId: witnessAttestationId);

  @override
  Future<String> transferStock({
    required String stockItemId,
    required String toLocation,
    required double quantity,
    String? reason,
    String? witnessAttestationId,
    String? performedBy,
    String? performedById,
  }) =>
      _sp.db.transferStock(
        stockItemId: stockItemId,
        toLocation: toLocation,
        quantity: quantity,
        reason: reason,
        witnessAttestationId: witnessAttestationId,
        performedBy: performedBy,
        performedById: performedById,
      );

  @override
  Future<void> setReorderLevel(String drugProductId, double? level) =>
      _sp.db.setReorderLevel(drugProductId, level);

  @override
  Stream<List<StockLocation>> getStockLocationsStream() => _sp.db.getStockLocationsStream();

  @override
  Stream<List<StockRequisition>> getStockRequisitionsStream() => _sp.db.getStockRequisitionsStream();

  @override
  Future<String> createStockRequisition({
    required String location,
    required List<StockRequisitionLineDraft> lines,
    RequisitionPriority priority = RequisitionPriority.routine,
    String? note,
  }) =>
      _sp.db.createStockRequisition(location: location, lines: lines, priority: priority, note: note);

  @override
  Future<void> decideStockRequisition({
    required String id,
    required bool approve,
    String? note,
  }) =>
      _sp.db.decideStockRequisition(id: id, approve: approve, note: note);

  @override
  Future<void> closeStockRequisition({required String id, required String note}) =>
      _sp.db.closeStockRequisition(id: id, note: note);

  @override
  Future<void> cancelStockRequisition({required String id, required String reason}) =>
      _sp.db.cancelStockRequisition(id: id, reason: reason);

  @override
  Future<void> confirmRequisitionReceipt({required String id, String? note}) =>
      _sp.db.confirmRequisitionReceipt(id: id, note: note);

  @override
  Future<void> deliverStockRequisition({
    required String id,
    required List<StockRequisitionDelivery> deliveries,
    String? witnessAttestationId,
  }) =>
      _sp.db.deliverStockRequisition(id: id, deliveries: deliveries, witnessAttestationId: witnessAttestationId);

  @override
  Stream<List<DispositionActionOrder>> getDispositionOrdersStream() => _sp.db.getDispositionOrdersStream();

  @override
  Stream<List<StockMovement>> getStockMovementsSinceStream(DateTime since) =>
      _sp.db.getStockMovementsSinceStream(since);

  @override
  Stream<List<OutpatientClinic>> getOutpatientClinicsStream() =>
      _sp.db.getOutpatientClinicsStream();

  @override
  Future<String> addOutpatientClinic(OutpatientClinic clinic) =>
      _sp.db.addOutpatientClinic(clinic);

  @override
  Future<void> updateOutpatientClinic(OutpatientClinic clinic) =>
      _sp.db.updateOutpatientClinic(clinic);

  @override
  Future<void> deleteOutpatientClinic(String clinicId) =>
      _sp.db.deleteOutpatientClinic(clinicId);

  @override
  Stream<List<ServiceLine>> getServiceLinesStream() => _sp.db.getServiceLinesStream();

  @override
  Future<String> addServiceLine(ServiceLine line) => _sp.db.addServiceLine(line);

  @override
  Future<void> updateServiceLine(ServiceLine line) => _sp.db.updateServiceLine(line);

  @override
  Stream<List<ClinicalModuleRecord>> getClinicalModulesStream() =>
      _sp.db.getClinicalModulesStream();

  @override
  Future<String> addClinicalModule(ClinicalModuleRecord module) =>
      _sp.db.addClinicalModule(module);

  @override
  Future<void> updateClinicalModule(ClinicalModuleRecord module) =>
      _sp.db.updateClinicalModule(module);

  @override
  Stream<List<ErRoom>> getErRoomsStream() => _sp.db.getErRoomsStream();

  @override
  Future<String> addErRoom(ErRoom room) => _sp.db.addErRoom(room);

  @override
  Future<void> updateErRoom(ErRoom room) => _sp.db.updateErRoom(room);

  @override
  Stream<List<Pregnancy>> getPregnanciesForPatientStream(String patientId) =>
      _sp.db.getPregnanciesForPatientStream(patientId);

  @override
  Stream<List<Pregnancy>> getCurrentPregnanciesStream() => _sp.db.getCurrentPregnanciesStream();

  @override
  Future<String> addPregnancy(Pregnancy pregnancy) => _sp.db.addPregnancy(pregnancy);

  @override
  Future<void> updatePregnancy(Pregnancy pregnancy) => _sp.db.updatePregnancy(pregnancy);

  @override
  Stream<List<LabourRecord>> getLabourRecordsForPatientStream(String patientId) =>
      _sp.db.getLabourRecordsForPatientStream(patientId);

  @override
  Future<String> addLabourRecord(LabourRecord record) => _sp.db.addLabourRecord(record);

  @override
  Future<void> updateLabourRecord(LabourRecord record) => _sp.db.updateLabourRecord(record);

  @override
  Stream<List<LabourRecord>> getOpenLabourRecordsStream() => _sp.db.getOpenLabourRecordsStream();

  @override
  Stream<List<PartographObservation>> getPartographObservationsStream(String labourId) =>
      _sp.db.getPartographObservationsStream(labourId);

  @override
  Future<String> addPartographObservation(PartographObservation observation) =>
      _sp.db.addPartographObservation(observation);

  @override
  Future<void> updatePartographObservation(PartographObservation observation) =>
      _sp.db.updatePartographObservation(observation);

  @override
  Stream<List<Delivery>> getDeliveriesForPatientStream(String patientId) =>
      _sp.db.getDeliveriesForPatientStream(patientId);

  @override
  Future<String> addDelivery(Delivery delivery) => _sp.db.addDelivery(delivery);

  @override
  Future<void> updateDelivery(Delivery delivery) => _sp.db.updateDelivery(delivery);

  @override
  Stream<List<Newborn>> getNewbornsForMotherStream(String motherPatientId) =>
      _sp.db.getNewbornsForMotherStream(motherPatientId);

  @override
  Future<String> addNewborn(Newborn newborn) => _sp.db.addNewborn(newborn);

  @override
  Future<void> updateNewborn(Newborn newborn) => _sp.db.updateNewborn(newborn);

  @override
  Future<String> registerNewborn(String newbornId,
          {required String name, String? nationalId, DateTime? dateOfBirth}) =>
      _sp.db.registerNewborn(newbornId, name: name, nationalId: nationalId, dateOfBirth: dateOfBirth);

  @override
  Stream<List<AntenatalVisit>> getAntenatalVisitsForPatientStream(String patientId) =>
      _sp.db.getAntenatalVisitsForPatientStream(patientId);

  @override
  Future<String> addAntenatalVisit(AntenatalVisit visit) => _sp.db.addAntenatalVisit(visit);

  @override
  Future<void> updateAntenatalVisit(AntenatalVisit visit) => _sp.db.updateAntenatalVisit(visit);

  @override
  Stream<List<Immunisation>> getImmunisationsForPatientStream(String patientId) =>
      _sp.db.getImmunisationsForPatientStream(patientId);

  @override
  Future<String> addImmunisation(Immunisation immunisation) => _sp.db.addImmunisation(immunisation);

  @override
  Stream<List<AnthropometricMeasurement>> getAnthropometricsStream(
    String patientId,
  ) => _sp.db.getAnthropometricsStream(patientId);

  @override
  Stream<List<AnthropometricMeasurement>> getEncounterAnthropometricsStream(
    String encounterId,
  ) => _sp.db.getEncounterAnthropometricsStream(encounterId);

  @override
  Future<String> addAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  ) => _sp.db.addAnthropometricMeasurement(measurement);

  @override
  Future<void> updateAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  ) => _sp.db.updateAnthropometricMeasurement(measurement);

  @override
  Future<void> deleteAnthropometricMeasurement(String id) =>
      _sp.db.deleteAnthropometricMeasurement(id);

  // Lab Requests
  @override
  Stream<List<LabActionOrder>> getAllLabRequestsStream() =>
      _sp.db.getAllLabRequestsStream();

  @override
  Stream<List<LabActionOrder>> getLabRequestsForEncounterStream(
    String encounterId,
  ) => _sp.db.getLabRequestsForEncounterStream(encounterId);

  @override
  Stream<List<LabActionOrder>> getLabRequestsForPatientStream(String patientId) =>
      _sp.db.getLabRequestsForPatientStream(patientId);

  @override
  Stream<List<FollowUpActionOrder>> getOpenFollowUpsForPatientStream(String patientId) =>
      _sp.db.getOpenFollowUpsForPatientStream(patientId);

  @override
  Future<String> addLabRequest(LabActionOrder request) =>
      _sp.db.addLabRequest(request);

  @override
  Future<void> updateLabRequest(LabActionOrder request) =>
      _sp.db.updateLabRequest(request);

  @override
  Future<void> deleteLabRequest(String requestId) =>
      _sp.db.deleteLabRequest(requestId);

  // Lab Catalog & Results
  @override
  Stream<List<LabTest>> getLabCatalogStream({bool activeOnly = true}) =>
      _sp.db.getLabCatalogStream(activeOnly: activeOnly);

  @override
  Future<List<LabTest>> getLabCatalog({bool activeOnly = true}) =>
      _sp.db.getLabCatalog(activeOnly: activeOnly);

  @override
  Future<String> saveLabTest(LabTest test) => _sp.db.saveLabTest(test);

  @override
  Stream<List<ImagingStudy>> getImagingCatalogStream({bool activeOnly = true}) =>
      _sp.db.getImagingCatalogStream(activeOnly: activeOnly);

  @override
  Future<List<ImagingStudy>> getImagingCatalog({bool activeOnly = true}) =>
      _sp.db.getImagingCatalog(activeOnly: activeOnly);

  @override
  Future<String> saveImagingStudy(ImagingStudy study) => _sp.db.saveImagingStudy(study);

  @override
  Future<String> recordBedsideImaging({
    required String patientId,
    required String encounterId,
    required RadiologyActionOrder order,
    String? criticalResponse,
  }) =>
      _sp.db.recordBedsideImaging(
        patientId: patientId,
        encounterId: encounterId,
        order: order,
        criticalResponse: criticalResponse,
      );

  @override
  Stream<List<LabResult>> getLabResultsForActionStream(String actionId) =>
      _sp.db.getLabResultsForActionStream(actionId);

  @override
  Stream<List<LabResult>> getLabResultsForEncounterStream(String encounterId) =>
      _sp.db.getLabResultsForEncounterStream(encounterId);

  @override
  Stream<List<LabResult>> getLabResultsForPatientStream(String patientId) =>
      _sp.db.getLabResultsForPatientStream(patientId);

  @override
  Future<bool> recordLabResults({
    required LabActionOrder order,
    required List<LabResult> results,
    Map<String, String>? basedOn,
    String? correctionReason,
  }) => _sp.db.recordLabResults(
        order: order,
        results: results,
        basedOn: basedOn,
        correctionReason: correctionReason,
      );

  @override
  Future<int> checkLabResults(String actionId) => _sp.db.checkLabResults(actionId);

  @override
  Future<String> recordOutsideLabResults({
    required String patientId,
    required String encounterId,
    required String externalFacility,
    required DateTime externalCollectedAt,
    required List<String> tests,
    required List<LabResult> results,
    List<String> attachments = const [],
    String? clinicalNotes,
  }) => _sp.db.recordOutsideLabResults(
        patientId: patientId,
        encounterId: encounterId,
        externalFacility: externalFacility,
        externalCollectedAt: externalCollectedAt,
        tests: tests,
        results: results,
        attachments: attachments,
        clinicalNotes: clinicalNotes,
      );

  // Radiology Requests
  @override
  Future<RadiologyActionOrder?> getRadiologyRequest(String id) => _sp.db.getRadiologyRequest(id);

  @override
  Future<List<RadiologyActionOrder>> getRadiologyDoneBetween(DateTime from, DateTime to) =>
      _sp.db.getRadiologyDoneBetween(from, to);

  @override
  Stream<List<RadiologyActionOrder>> getAllRadiologyRequestsStream() =>
      _sp.db.getAllRadiologyRequestsStream();

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForEncounterStream(
    String encounterId,
  ) => _sp.db.getRadiologyRequestsForEncounterStream(encounterId);

  @override
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForPatientStream(
    String patientId,
  ) => _sp.db.getRadiologyRequestsForPatientStream(patientId);

  @override
  Future<String> addRadiologyRequest(RadiologyActionOrder request) =>
      _sp.db.addRadiologyRequest(request);

  @override
  Future<void> updateRadiologyRequest(RadiologyActionOrder request) =>
      _sp.db.updateRadiologyRequest(request);

  @override
  Future<void> deleteRadiologyRequest(String requestId) =>
      _sp.db.deleteRadiologyRequest(requestId);

  // Diagnosis Module
  @override
  Stream<List<DiagnosisModel>> getDiagnosesForEncounterStream(
    String encounterId,
  ) => _sp.db.getDiagnosesForEncounterStream(encounterId);

  @override
  Stream<List<DiagnosisModel>> getDiagnosesForPatientStream(String patientId) =>
      _sp.db.getDiagnosesForPatientStream(patientId);

  @override
  Stream<List<DiagnosisModel>> getChronicProblemsForPatientStream(
    String patientId,
  ) => _sp.db.getChronicProblemsForPatientStream(patientId);

  @override
  Future<DiagnosisModel?> getDiagnosisById(String id) =>
      _sp.db.getDiagnosisById(id);

  @override
  Future<String> addDiagnosis(DiagnosisModel diagnosis) =>
      _sp.db.addDiagnosis(diagnosis);

  @override
  Future<void> updateDiagnosis(DiagnosisModel diagnosis) =>
      _sp.db.updateDiagnosis(diagnosis);

  @override
  Future<void> updateDiagnosisLifecycle(
    String diagnosisId, {
    DiagnosisStage? stage,
    DiagnosisClinicalStatus? status,
    required String userId,
    required String userName,
    String? userRole,
    String? note,
  }) => _sp.db.updateDiagnosisLifecycle(
    diagnosisId,
    stage: stage,
    status: status,
    userId: userId,
    userName: userName,
    userRole: userRole,
    note: note,
  );

  @override
  Future<void> attachChronicProblemToEncounter(
    String diagnosisId,
    String encounterId,
    String userId,
    String userName,
  ) => _sp.db.attachChronicProblemToEncounter(
    diagnosisId,
    encounterId,
    userId,
    userName,
  );

  @override
  Future<void> convertEncounterToChronicProblem(
    String diagnosisId,
    String userId,
    String userName,
  ) => _sp.db.convertEncounterToChronicProblem(diagnosisId, userId, userName);

  @override
  Future<void> linkActivityToDiagnosis(
    String diagnosisId,
    String activityType,
    String activityId,
  ) => _sp.db.linkActivityToDiagnosis(diagnosisId, activityType, activityId);

  @override
  Future<void> deleteDiagnosis(String id) => _sp.db.deleteDiagnosis(id);

  // Clinical Plans & Actions
  @override
  Stream<List<ClinicalPlan>> getPlansForEncounterStream(String encounterId) =>
      _sp.db.getPlansForEncounterStream(encounterId);

  @override
  Stream<List<ClinicalPlan>> getPlansForPatientStream(String patientId) =>
      _sp.db.getPlansForPatientStream(patientId);

  @override
  Future<String> addToClinicalPlan({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) => _sp.db.addToClinicalPlan(plan: plan, actions: actions);

  @override
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
    String? requestId,
  }) =>
      _sp.db.createClinicalPlanWithActions(plan: plan, actions: actions, requestId: requestId);

  @override
  Future<void> updateClinicalPlan(ClinicalPlan plan) =>
      _sp.db.updateClinicalPlan(plan);

  @override
  Future<String> commitMedicationChanges({
    required ClinicalPlan plan,
    required List<StagedMedicationChange> changes,
  }) =>
      _sp.db.commitMedicationChanges(plan: plan, changes: changes);

  @override
  Future<void> setClinicalPlanStatus(String planId, PlanStatus status) =>
      _sp.db.setClinicalPlanStatus(planId, status);

  @override
  Future<void> deleteClinicalPlan(String planId) =>
      _sp.db.deleteClinicalPlan(planId);

  @override
  Future<ClinicalPlan?> getClinicalPlan(String planId) =>
      _sp.db.getClinicalPlan(planId);

  @override
  Future<ClinicalPlan> orderListForEncounter({
    required String patientId,
    required String encounterId,
  }) =>
      _sp.db.orderListForEncounter(
        patientId: patientId,
        encounterId: encounterId,
      );

  @override
  Future<String> placeProtocolOrder({
    required String encounterId,
    required String quickOrderId,
  }) =>
      _sp.db.placeProtocolOrder(encounterId: encounterId, quickOrderId: quickOrderId);

  @override
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  }) =>
      _sp.db.placeOrders(
        patientId: patientId,
        encounterId: encounterId,
        actions: actions,
      );

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) =>
      _sp.db.getActionsForPlanStream(planId);

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId) =>
      _sp.db.getActionsForEncounterStream(encounterId);

  @override
  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId) =>
      _sp.db.getActionsForPatientStream(patientId);

  @override
  Stream<List<ConsultationActionOrder>> getDisciplineReferralsStream(
          String specialtyWire) =>
      _sp.db.getDisciplineReferralsStream(specialtyWire);

  @override
  Stream<List<PhysioSession>> getRecentPhysioSessionsStream(DateTime since) =>
      _sp.db.getRecentPhysioSessionsStream(since);

  @override
  Stream<List<MhpssEpisode>> getMhpssEpisodesForPatientStream(
          String patientId) =>
      _sp.db.getMhpssEpisodesForPatientStream(patientId);
  @override
  Stream<List<MhpssEpisode>> getOpenMhpssEpisodesStream() =>
      _sp.db.getOpenMhpssEpisodesStream();
  @override
  Future<String> addMhpssEpisode(MhpssEpisode episode) =>
      _sp.db.addMhpssEpisode(episode);
  @override
  Future<void> updateMhpssEpisode(MhpssEpisode episode) =>
      _sp.db.updateMhpssEpisode(episode);
  @override
  Stream<List<MhpssSession>> getMhpssSessionsStream(String episodeId) =>
      _sp.db.getMhpssSessionsStream(episodeId);
  @override
  Future<String> addMhpssSession(MhpssSession session) =>
      _sp.db.addMhpssSession(session);
  @override
  Stream<List<MhpssSafetyPlan>> getMhpssSafetyPlansStream(String episodeId) =>
      _sp.db.getMhpssSafetyPlansStream(episodeId);
  @override
  Future<String> addMhpssSafetyPlan(MhpssSafetyPlan plan) =>
      _sp.db.addMhpssSafetyPlan(plan);
  @override
  Future<void> updateMhpssSafetyPlan(MhpssSafetyPlan plan) =>
      _sp.db.updateMhpssSafetyPlan(plan);
  @override
  Future<String> recordMhpssContact({
    required MhpssSession contact,
    MhpssSessionNote? note,
  }) =>
      _sp.db.recordMhpssContact(contact: contact, note: note);
  @override
  Future<MhpssSessionNote> readMhpssNote(String noteId,
          {String context = 'chart'}) =>
      _sp.db.readMhpssNote(noteId, context: context);
  @override
  Future<MhpssSessionNote> readMhpssNoteForContact(String sessionId,
          {String context = 'chart'}) =>
      _sp.db.readMhpssNoteForContact(sessionId, context: context);
  @override
  Stream<List<TherapyGroupSession>> getTherapyGroupSessionsStream(
          TherapyDiscipline discipline, {DateTime? since}) =>
      _sp.db.getTherapyGroupSessionsStream(discipline, since: since);
  @override
  Future<String> addTherapyGroupSession(TherapyGroupSession session) =>
      _sp.db.addTherapyGroupSession(session);
  @override
  Future<void> updateTherapyGroupSession(TherapyGroupSession session) =>
      _sp.db.updateTherapyGroupSession(session);
  @override
  Stream<List<TherapyGroupAttendance>> getTherapyGroupAttendanceStream(
          String groupSessionId) =>
      _sp.db.getTherapyGroupAttendanceStream(groupSessionId);
  @override
  Future<String?> addGroupAttendee({
    required String groupSessionId,
    required String patientId,
    String? episodeId,
    MhpssRiskLevel? riskLevel,
  }) =>
      _sp.db.addGroupAttendee(
          groupSessionId: groupSessionId,
          patientId: patientId,
          episodeId: episodeId,
          riskLevel: riskLevel);

  @override
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
    DateTime? scheduledAt,
  }) =>
      _sp.db.updateActionStatus(
        collectionName: collectionName,
        actionId: actionId,
        newStatus: newStatus,
        notes: notes,
        scheduledAt: scheduledAt,
      );

  // Medication Orders & MAR Architecture
  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(String encounterId) =>
      _sp.db.getMedicationOrdersForEncounterStream(encounterId);

  @override
  Future<List<MedicationOrder>> getMedicationOrdersForEncounterOnce(String encounterId) =>
      _sp.db.getMedicationOrdersForEncounterOnce(encounterId);

  @override
  Future<List<MedicationOrder>> getMedicationOrdersByIds(List<String> ids) => _sp.db.getMedicationOrdersByIds(ids);

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(String patientId) =>
      _sp.db.getMedicationOrdersForPatientStream(patientId);

  @override
  Future<String> createMedicationOrder(MedicationOrder order) =>
      _sp.db.createMedicationOrder(order);

  @override
  Future<void> updateMedicationOrder(MedicationOrder order) =>
      _sp.db.updateMedicationOrder(order);

  @override
  Future<String> recordInfusionEvent({
    required MedicationAdministrationRecord administration,
    required MedicationOrderActionLog actionLog,
    required DateTime eventTime,
    required List<MedicationOrderStatus> requiredCurrentStatuses,
    required MedicationOrderStatus nextStatus,
    required MedicationInfusionState nextState,
    bool newBag = false,
    double? pumpReadingMl,
    bool stop = false,
    String? discontinuedBy,
    String? discontinuedById,
    String? discontinueReason,
  }) =>
      _sp.db.recordInfusionEvent(
        administration: administration,
        actionLog: actionLog,
        eventTime: eventTime,
        requiredCurrentStatuses: requiredCurrentStatuses,
        nextStatus: nextStatus,
        nextState: nextState,
        newBag: newBag,
        pumpReadingMl: pumpReadingMl,
        stop: stop,
        discontinuedBy: discontinuedBy,
        discontinuedById: discontinuedById,
        discontinueReason: discontinueReason,
      );

  @override
  Future<String> recordTransfusionEvent({
    required String medicationOrderId,
    required TransfusionObservation observation,
    MedicationAdministrationRecord? administration,
    VitalEntry? vitals,
    String? holdReason,
  }) =>
      _sp.db.recordTransfusionEvent(
        medicationOrderId: medicationOrderId,
        observation: observation,
        administration: administration,
        vitals: vitals,
        holdReason: holdReason,
      );

  @override
  Stream<List<TransfusionObservation>> getTransfusionObservationsForPatientStream(String patientId) =>
      _sp.db.getTransfusionObservationsForPatientStream(patientId);

  @override
  Future<void> setMedicationOrderStatus(
    String orderId,
    MedicationOrderStatus to, {
    String? reason,
    String? planId,
  }) =>
      _sp.db.setMedicationOrderStatus(orderId, to, reason: reason, planId: planId);

  @override
  Future<bool> completeMedicationCourse(String orderId) => _sp.db.completeMedicationCourse(orderId);

  @override
  Future<WitnessCheckResult> attestWitness({
    required String orderId,
    required String purpose,
    required BadgeCredential credential,
    required String pin,
    String deviceId = '',
  }) =>
      _sp.db.attestWitness(orderId: orderId, purpose: purpose, credential: credential, pin: pin, deviceId: deviceId);

  @override
  Future<String> prescribeMedicationOrder(
    MedicationOrder order, {
    required String planId,
    List<DoseOccurrence> occurrences = const [],
    String? reason,
  }) =>
      _sp.db.prescribeMedicationOrder(order, planId: planId, occurrences: occurrences, reason: reason);

  @override
  Future<String> modifyMedicationOrder({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
  }) =>
      _sp.db.modifyMedicationOrder(
        originalOrderId: originalOrderId,
        newOrder: newOrder,
        effectiveDate: effectiveDate,
      );

  @override
  Future<String> modifyMedicationOrderAtomic({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
    required String adjustmentReason,
    Map<String, Map<String, String>>? changes,
    String? planTitle,
  }) =>
      _sp.db.modifyMedicationOrderAtomic(
        originalOrderId: originalOrderId,
        newOrder: newOrder,
        effectiveDate: effectiveDate,
        adjustmentReason: adjustmentReason,
        changes: changes,
        planTitle: planTitle,
      );

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncounterStream(String encounterId) =>
      _sp.db.getMedicationAdministrationsForEncounterStream(encounterId);

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForPatientStream(String patientId) =>
      _sp.db.getMedicationAdministrationsForPatientStream(patientId);

  @override
  Future<String> recordMedicationAdministration(
    MedicationAdministrationRecord record, {
    MedicationDoseOverrides overrides = const MedicationDoseOverrides(),
    String? requestId,
  }) =>
      _sp.db.recordMedicationAdministration(record, overrides: overrides, requestId: requestId);

  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncounterStream(String encounterId) =>
      _sp.db.getDoseOccurrencesForEncounterStream(encounterId);

  @override
  Future<void> saveDoseOccurrences(List<DoseOccurrence> occurrences) =>
      _sp.db.saveDoseOccurrences(occurrences);

  @override
  Future<void> amendMedicationAdministration(
    String adminId, {
    required AdministrationStatus to,
    required String reason,
    String? doseGiven,
  }) =>
      _sp.db.amendMedicationAdministration(adminId, to: to, reason: reason, doseGiven: doseGiven);

  @override
  Future<List<DoseAmendment>> getDoseAmendments(String adminId) => _sp.db.getDoseAmendments(adminId);

  @override
  Future<void> recordPrnReassessment(String adminId, String reassessment) =>
      _sp.db.recordPrnReassessment(adminId, reassessment);

  @override
  Future<String> logMedicationOrderAction(MedicationOrderActionLog actionLog) =>
      _sp.db.logMedicationOrderAction(actionLog);

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsStream(String medicationOrderId) =>
      _sp.db.getMedicationOrderActionsStream(medicationOrderId);

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForOrdersStream(List<String> medicationOrderIds) =>
      _sp.db.getMedicationOrderActionsForOrdersStream(medicationOrderIds);

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForPlanStream(String planId) =>
      _sp.db.getMedicationOrderActionsForPlanStream(planId);

  // Fluid Balance Records
  @override
  Stream<List<FluidRecord>> getFluidRecordsForEncounterStream(
    String encounterId,
  ) => _sp.db.getFluidRecordsForEncounterStream(encounterId);

  @override
  Future<String> addFluidRecord(FluidRecord record) =>
      _sp.db.addFluidRecord(record);

  @override
  Future<void> updateFluidRecord(FluidRecord record) =>
      _sp.db.updateFluidRecord(record);

  @override
  Future<void> deleteFluidRecord(String id) => _sp.db.deleteFluidRecord(id);

  // --- Duty Roster ---
  @override
  Stream<List<Department>> getDepartmentsStream() => _sp.db.getDepartmentsStream();

  @override
  Future<String> addDepartment(Department department) =>
      _sp.db.addDepartment(department);

  @override
  Future<void> updateDepartment(Department department) =>
      _sp.db.updateDepartment(department);

  @override
  Future<void> archiveDepartment(String departmentId, {String? reason}) =>
      _sp.db.archiveDepartment(departmentId, reason: reason);

  @override
  Stream<List<ShiftType>> getShiftTypesStream() => _sp.db.getShiftTypesStream();

  @override
  Stream<List<DutyRole>> getDutyRolesStream() => _sp.db.getDutyRolesStream();

  @override
  Future<String> addDutyRole(DutyRole role) => _sp.db.addDutyRole(role);

  @override
  Future<void> updateDutyRole(DutyRole role) => _sp.db.updateDutyRole(role);

  @override
  Future<void> archiveDutyRole(String dutyRoleId, {String? reason}) =>
      _sp.db.archiveDutyRole(dutyRoleId, reason: reason);

  @override
  Stream<List<DepartmentRole>> getDepartmentRolesStream() =>
      _sp.db.getDepartmentRolesStream();

  @override
  Future<String> addDepartmentRole(DepartmentRole template) =>
      _sp.db.addDepartmentRole(template);

  @override
  Future<void> updateDepartmentRole(DepartmentRole template) =>
      _sp.db.updateDepartmentRole(template);

  @override
  Future<void> deleteDepartmentRole(String id) => _sp.db.deleteDepartmentRole(id);

  @override
  Stream<List<DutyShift>> getShiftsStream({DateTime? from, DateTime? to}) =>
      _sp.db.getShiftsStream(from: from, to: to);

  @override
  Future<DutyShift?> getShift(String shiftId) => _sp.db.getShift(shiftId);

  @override
  Future<String> addShift(DutyShift shift) => _sp.db.addShift(shift);

  @override
  Future<void> updateShift(DutyShift shift) => _sp.db.updateShift(shift);

  @override
  Future<void> deleteShift(String shiftId) => _sp.db.deleteShift(shiftId);

  @override
  Future<void> setShiftStatus(String shiftId, ShiftStatus status) =>
      _sp.db.setShiftStatus(shiftId, status);

  @override
  Stream<List<ShiftDepartment>> getShiftDepartmentsStream(String shiftId) =>
      _sp.db.getShiftDepartmentsStream(shiftId);

  @override
  Future<String> addShiftDepartment(ShiftDepartment shiftDepartment) =>
      _sp.db.addShiftDepartment(shiftDepartment);

  @override
  Future<void> updateShiftDepartment(ShiftDepartment shiftDepartment) =>
      _sp.db.updateShiftDepartment(shiftDepartment);

  @override
  Future<void> removeShiftDepartment(String shiftDepartmentId) =>
      _sp.db.removeShiftDepartment(shiftDepartmentId);

  @override
  Stream<List<ShiftAssignment>> getShiftAssignmentsStream(String shiftId) =>
      _sp.db.getShiftAssignmentsStream(shiftId);

  @override
  Future<String> addShiftAssignment(ShiftAssignment assignment) =>
      _sp.db.addShiftAssignment(assignment);

  @override
  Future<void> addShiftAssignments(List<ShiftAssignment> assignments) =>
      _sp.db.addShiftAssignments(assignments);

  @override
  Future<void> updateShiftAssignment(
    ShiftAssignment assignment, {
    String? changeReason,
  }) =>
      _sp.db.updateShiftAssignment(assignment, changeReason: changeReason);

  @override
  Future<void> deleteShiftAssignment(String assignmentId, {String? reason}) =>
      _sp.db.deleteShiftAssignment(assignmentId, reason: reason);

  @override
  Stream<List<ShiftAssignment>> getAssignmentsForStaffStream(
    String staffId, {
    DateTime? from,
    DateTime? to,
  }) =>
      _sp.db.getAssignmentsForStaffStream(staffId, from: from, to: to);

  @override
  Future<List<StaffConflict>> findStaffConflicts({
    required String staffId,
    required DateTime startsAt,
    required DateTime endsAt,
    String? excludeShiftId,
  }) =>
      _sp.db.findStaffConflicts(
        staffId: staffId,
        startsAt: startsAt,
        endsAt: endsAt,
        excludeShiftId: excludeShiftId,
      );

  @override
  Future<List<UserProfile>> getEligibleStaff(String dutyRoleId) =>
      _sp.db.getEligibleStaff(dutyRoleId);

  @override
  Future<List<ShiftAssignmentHistoryEntry>> getAssignmentHistory({
    String? shiftId,
    String? assignmentId,
    int limit = 200,
  }) =>
      _sp.db.getAssignmentHistory(
        shiftId: shiftId,
        assignmentId: assignmentId,
        limit: limit,
      );

  // --- Mass Casualty Incident (MCI Mode) -----------------------------------
  @override
  Stream<MciIncident?> getLiveMciIncidentStream() =>
      _sp.db.getLiveMciIncidentStream();

  @override
  Stream<List<MciIncident>> getAllMciIncidentsStream() =>
      _sp.db.getAllMciIncidentsStream();

  @override
  Stream<List<ClinicalService>> getIncidentEncountersStream(
          String incidentId) =>
      _sp.db.getIncidentEncountersStream(incidentId);

  @override
  Stream<List<MciEvent>> getMciEventsStream(String mciIncidentId) =>
      _sp.db.getMciEventsStream(mciIncidentId);

  @override
  Future<String> addMciEvent({
    required String name,
    String incidentType = 'other',
    String? notes,
  }) =>
      _sp.db.addMciEvent(
        name: name,
        incidentType: incidentType,
        notes: notes,
      );

  @override
  Future<String> declareMciIncident({
    required String name,
    String incidentType = 'other',
    String? notes,
    String? tagPrefix,
    List<Map<String, dynamic>>? events,
  }) =>
      _sp.db.declareMciIncident(
        name: name,
        incidentType: incidentType,
        notes: notes,
        tagPrefix: tagPrefix,
        events: events,
      );

  @override
  Future<void> standDownMciIncident(String incidentId) =>
      _sp.db.standDownMciIncident(incidentId);

  @override
  Future<MciIntakeResult> rapidIntake(MciIntakeDraft draft) =>
      _sp.db.rapidIntake(draft);

  @override
  Future<Patient> registerUnidentifiedPatient({
    required Gender gender,
    required int ageYears,
    String? description,
    String? reservedMrn,
  }) =>
      _sp.db.registerUnidentifiedPatient(
        gender: gender,
        ageYears: ageYears,
        description: description,
        reservedMrn: reservedMrn,
      );

  @override
  Future<PatientMerge?> getUndoableMerge(String sourcePatientId) => _sp.db.getUndoableMerge(sourcePatientId);

  @override
  Future<Map<String, dynamic>> unmergePatients(String mergeId, {required String reason}) =>
      _sp.db.unmergePatients(mergeId, reason: reason);

  @override
  Future<List<MciTagBatch>> getMciTagBatches() => _sp.db.getMciTagBatches();

  @override
  Future<List<String>> getAvailableMciTags(String batchId) => _sp.db.getAvailableMciTags(batchId);

  @override
  Future<String> generateMciTagBatch({required int count, required String label}) =>
      _sp.db.generateMciTagBatch(count: count, label: label);

  @override
  Future<int> cancelMciTags(List<String> mrns, {required String reason}) =>
      _sp.db.cancelMciTags(mrns, reason: reason);

  @override
  Future<PatientIdentityProposal?> getPendingIdentityProposal(String patientId) =>
      _sp.db.getPendingIdentityProposal(patientId);

  @override
  Future<List<PatientCodeMatch>> findPatientsByCode(String code) => _sp.db.findPatientsByCode(code);

  @override
  Future<List<IdentityCandidate>> getIdentityCandidates(String patientId) =>
      _sp.db.getIdentityCandidates(patientId);

  @override
  Future<int> findIdentityCandidates(String patientId) => _sp.db.findIdentityCandidates(patientId);

  @override
  Future<void> dismissIdentityCandidate(String candidateId, {required String note}) =>
      _sp.db.dismissIdentityCandidate(candidateId, note: note);

  @override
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
      _sp.db.proposePatientIdentity(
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

  @override
  Future<void> confirmPatientIdentity(String proposalId, {String? note}) =>
      _sp.db.confirmPatientIdentity(proposalId, note: note);

  @override
  Future<void> rejectPatientIdentity(String proposalId, {required String reason, bool disputed = false}) =>
      _sp.db.rejectPatientIdentity(proposalId, reason: reason, disputed: disputed);

  @override
  Stream<List<TriageEvent>> getTriageEventsStream(String encounterId) =>
      _sp.db.getTriageEventsStream(encounterId);

  @override
  Future<void> retriageEncounter({
    required String encounterId,
    required ErTriageLevel newLevel,
    String? reason,
  }) =>
      _sp.db.retriageEncounter(
        encounterId: encounterId,
        newLevel: newLevel,
        reason: reason,
      );

  @override
  Future<Map<String, dynamic>> mergePatients({
    required String sourcePatientId,
    required String targetPatientId,
    required String reason,
  }) =>
      _sp.db.mergePatients(
        sourcePatientId: sourcePatientId,
        targetPatientId: targetPatientId,
        reason: reason,
      );

  @override
  Future<Map<String, dynamic>> enrollEncounterInMci({
    required String encounterId,
    String? incidentId,
    String? tag,
  }) =>
      _sp.db.enrollEncounterInMci(
        encounterId: encounterId,
        incidentId: incidentId,
        tag: tag,
      );

  @override
  Future<SurfaceLayout?> getSurfaceLayout(String surfaceKey) =>
      _sp.db.getSurfaceLayout(surfaceKey);

  @override
  Future<void> upsertSurfaceLayout(SurfaceLayout layout) =>
      _sp.db.upsertSurfaceLayout(layout);

  @override
  Future<void> deleteSurfaceLayout(String surfaceKey) =>
      _sp.db.deleteSurfaceLayout(surfaceKey);

  @override
  Stream<List<SmartPhrase>> getSmartPhrasesStream() =>
      _sp.db.getSmartPhrasesStream();

  @override
  Future<List<SmartPhrase>> getSmartPhrasesOnce() =>
      _sp.db.getSmartPhrasesOnce();

  @override
  Future<String> addSmartPhrase(SmartPhrase phrase) =>
      _sp.db.addSmartPhrase(phrase);

  @override
  Future<void> updateSmartPhrase(SmartPhrase phrase) =>
      _sp.db.updateSmartPhrase(phrase);

  @override
  Future<void> deleteSmartPhrase(String id) =>
      _sp.db.deleteSmartPhrase(id);

  @override
  Stream<List<DictionaryWord>> getDictionaryWordsStream() =>
      _sp.db.getDictionaryWordsStream();

  @override
  Future<void> addDictionaryWord(
    String word, {
    DictionaryScope scope = DictionaryScope.personal,
  }) => _sp.db.addDictionaryWord(word, scope: scope);

  @override
  Future<void> removeDictionaryWord(String id) =>
      _sp.db.removeDictionaryWord(id);

  @override
  Future<List<PopularWord>> getPopularPersonalWords() =>
      _sp.db.getPopularPersonalWords();

  @override
  Stream<List<ClinicalPlanTemplate>> getClinicalPlanTemplatesStream() =>
      _sp.db.getClinicalPlanTemplatesStream();

  @override
  Future<List<ClinicalPlanTemplate>> getClinicalPlanTemplatesOnce() =>
      _sp.db.getClinicalPlanTemplatesOnce();

  @override
  Future<String> addClinicalPlanTemplate(ClinicalPlanTemplate template) =>
      _sp.db.addClinicalPlanTemplate(template);

  @override
  Future<void> updateClinicalPlanTemplate(ClinicalPlanTemplate template) =>
      _sp.db.updateClinicalPlanTemplate(template);

  @override
  Future<void> deleteClinicalPlanTemplate(String id) =>
      _sp.db.deleteClinicalPlanTemplate(id);
}

class DelegatingStorageService implements StorageService {
  ServiceProvider get _sp => Get.find<ServiceProvider>();

  @override
  Future<String> uploadData(
    String destination,
    Uint8List bytes,
    String contentType,
  ) => _sp.storage.uploadData(destination, bytes, contentType);

  @override
  Future<void> deleteFile(String url) => _sp.storage.deleteFile(url);

  @override
  StoredObject? storedObject(String url) => _sp.storage.storedObject(url);

  @override
  String publicUrl(StoredObject object) => _sp.storage.publicUrl(object);

  @override
  Future<Uint8List> downloadData(StoredObject object) =>
      _sp.storage.downloadData(object);

  @override
  Future<String> uploadPrivate(
    String bucket,
    String path,
    Uint8List bytes,
    String contentType,
  ) => _sp.storage.uploadPrivate(bucket, path, bytes, contentType);
}

class DelegatingNotificationService implements NotificationService {
  ServiceProvider get _sp => Get.find<ServiceProvider>();

  @override
  Stream<List<AppNotification>> watchInbox(String userId, {int limit = 50}) =>
      _sp.notifications.watchInbox(userId, limit: limit);

  @override
  Future<List<AppNotification>> fetchSince(
    String userId,
    DateTime? since, {
    int limit = 50,
  }) => _sp.notifications.fetchSince(userId, since, limit: limit);

  @override
  Future<void> markRead(String notificationId) =>
      _sp.notifications.markRead(notificationId);

  @override
  Future<void> acknowledge(String notificationId, {String? action}) =>
      _sp.notifications.acknowledge(notificationId, action: action);

  @override
  Future<void> markAllRead(String userId) =>
      _sp.notifications.markAllRead(userId);
}
