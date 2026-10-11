import 'dart:async';
import 'dart:convert';
import 'package:get/get.dart';
import 'auth_service.dart';
import '../models/patient.dart';
import '../models/surface_layout.dart';
import '../models/clinical_service.dart';
import '../models/ward.dart';
import '../models/operation_theater.dart';
import '../models/anthropometric_measurement.dart';
import '../models/ward_board.dart';
import '../models/outpatient_clinic.dart';
import '../models/opd_quick_order.dart';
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
import '../models/clinical_plan_template.dart';
import '../models/clinical_action_models.dart';
import '../models/staff_credentials.dart';
import '../models/clinical_action_step.dart';
import '../models/staged_medication_change.dart';
import '../models/surgical_dossier_models.dart';
import '../models/fluid_record.dart';
import '../models/fluid_posting.dart';
import '../models/fluid_integration.dart';
import '../models/fluid_mar.dart';
import '../models/transfusion.dart';
import '../models/blood_unit.dart';
import '../models/blood_compatibility.dart';
import '../models/blood_donor.dart';
import '../models/lab_worklist.dart';
import '../models/lab_models.dart';
import '../models/imaging_models.dart';
import '../models/order_history.dart';
import '../models/standing_order_schedule.dart';
import '../models/roster_models.dart';
import '../models/user_profile.dart';
import '../models/roster_board.dart';
import '../models/master_data_audit_event.dart';
import 'follow_up_reconciliation.dart';
import 'medication_scheduler_service.dart';
import '../models/drug.dart';
import '../models/drug_product.dart';
import '../models/allergen_catalog.dart';
import '../models/presenting_complaint.dart';
import '../models/patient_allergy.dart';
import 'legacy_allergy_parser.dart';
import 'allergy_conflict_engine.dart';
import '../models/pharmacy_stock.dart';
import '../models/prescription.dart';
import '../models/stock_requisition.dart';
import '../../app/utils/app_datetime_utils.dart';
import '../models/fluid_calculators.dart';
import '../models/clinical_module.dart';
import '../models/clinical_module_record.dart';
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
import '../models/mci_event.dart';
import '../models/mci_incident.dart';
import '../models/mci_tag_stock.dart';
import '../models/mci_intake.dart';
import '../models/triage_event.dart';
import '../models/smart_tools/smart_phrase.dart';
import '../models/dictionary_word.dart';
import '../models/follow_up_due.dart';
import '../models/lab_draw_schedule.dart';
import '../models/consent.dart';

/// What [DatabaseService.updateActionStatus] says when it changed nothing.
const kActionNotUpdatedMessage =
    'This order was not updated. Your role may not change it, or it no longer '
    'exists.';

/// What [DatabaseService.updateClinicalPlan] says when it changed nothing.
const kPlanNotUpdatedMessage =
    'This plan was not updated. Your role may not change it, or it no longer '
    'exists.';

abstract class DatabaseService {
  Stream<List<Patient>> getPatientsStream();
  Future<List<Patient>> getPatientsOnce();
  Future<String> addPatient(Patient patient);
  Future<void> updatePatient(Patient patient);

  Stream<List<ClinicalService>> getEncountersStream(String patientId);
  Future<String> addEncounter(ClinicalService encounter);

  /// Registers an ER visit with the first vitals and measurements taken at
  /// the desk, in one save (start_er_visit, 20261222200002): all of it or
  /// none, once however often it is retried. A visit without an Visit ID is
  /// given the day's next one. Throws [OpenErVisitExists] when the patient
  /// already has an open ER visit, unless [secondVisit] asks for another.
  ///
  /// [complaints], in the order picked, become the visit's complaints and
  /// its one-line summary (20261231200000); [complaintModules] are the
  /// modules the desk kept ticked, of those the complaints add. The server
  /// keeps only the ones a complaint adds and the patient can have.
  Future<String> startErVisit({
    required ClinicalService visit,
    VitalEntry? vitals,
    AnthropometricMeasurement? measurement,
    bool secondVisit = false,
    List<EncounterComplaint> complaints = const [],
    List<ClinicalModule> complaintModules = const [],
  });
  /// Writes [changes] - [ClinicalService.changesFrom] keys and values, a
  /// cleared field as null - to the encounter, and nothing else: never a
  /// whole row read earlier, which would undo what somebody else changed
  /// since. Triage is refused here: it changes through [retriageEncounter],
  /// which keeps the reason. Keys the server owns are dropped.
  Future<void> patchEncounter(String encounterId, Map<String, dynamic> changes);

  /// Sets the chart's clinical modules, why each is there ([sources], keyed
  /// by module wire value, removals included) and any clinician's reasons.
  ///
  /// The only way a chart's modules change: a whole-encounter update leaves
  /// them alone, so a stale copy of the row cannot undo a module somebody
  /// else just added, and does not re-fire `encounters_sync_unit`, which
  /// watches the ward and service-line columns and re-derives `is_outlier`.
  Future<void> setEncounterModules(
      String encounterId,
      List<ClinicalModule> modules,
      Map<String, ModuleSource> sources,
      Map<String, String> reasons);

  /// Saves the visit's injuries as [injuries] (set_encounter_injuries,
  /// 20261231600000): each is a row named by its id; ids not seen before are
  /// recorded, known ones updated, and those left out marked removed. An
  /// empty list is a decision ("looked, found none").
  ///
  /// Every injury must have its id. Throws [InjuryRemovalNeedsReason] when
  /// the list takes off an injury somebody else recorded, or any once the
  /// assessment is signed, without [removalReason].
  ///
  /// encounters.anatomical_injuries is kept from the rows; nothing else
  /// writes it (patchEncounter drops it).
  Future<void> setEncounterAnatomicalInjuries(
      String encounterId, List<AnatomicalInjury> injuries,
      {String? removalReason});

  /// Hands encounter [encounterId] over to [attendingId]
  /// (set_encounter_attending), for whoever writes plans. The attending is
  /// never written through [patchEncounter]. Throws when [attendingId] is
  /// not an active clinician who writes plans.
  Future<void> setEncounterAttending(String encounterId, String attendingId);

  /// Moves an outpatient visit (set_opd_visit_state): [OpdVisitState.waiting]
  /// checks a booked or missed patient in, or sends one back to the queue;
  /// [OpdVisitState.ready] rooms them for the clinician, in [room] if named
  /// (or moves a ready one to [room]); [OpdVisitState.inConsultation] calls
  /// them in (a booked one is checked in by whichever step comes first);
  /// [OpdVisitState.noShow] marks a booking missed;
  /// [OpdVisitState.cancelled] cancels it, and needs a [reason]. Returns the
  /// state it is now in. Throws with the server's words when the move is
  /// not allowed from where the visit stands.
  ///
  /// [expected] is the state the screen showed: when the visit has moved
  /// since (another device called the patient in), the move is refused
  /// rather than applied to a visit nobody is looking at.
  Future<OpdVisitState> setOpdVisitState(
    String encounterId,
    OpdVisitState state, {
    String? reason,
    String? room,
    OpdVisitState? expected,
  });

  /// Sets [priority] on an outpatient visit still to be seen
  /// (set_opd_priority): null for routine. Throws with the server's words
  /// when it is refused.
  Future<void> setOpdPriority(String encounterId, OpdPriority? priority);

  /// Undoes a no-show or a cancellation, putting the visit back where it
  /// was, with the orders held for it that the cancellation cancelled.
  /// [expected] as [setOpdVisitState].
  Future<OpdVisitState> restoreOpdVisit(
    String encounterId, {
    OpdVisitState? expected,
  });

  /// Why each of [encounterIds] came (opd_visit_reasons): the latest
  /// non-empty chief complaint of its initialAssessment notes, by visit id.
  /// A visit with none is left out.
  Future<Map<String, String>> getOpdVisitReasons(List<String> encounterIds);

  Future<void> deleteEncounter(String encounterId);

  /// Closes encounter [encounterId] as opened in error, with [reason]
  /// (mark_encounter_opened_in_error, 20261211200000): an outpatient visit
  /// as [setOpdVisitState] cancels it; an ER visit or an admission only
  /// while nothing clinical is on it and before its discharge. The
  /// encounter is kept, closed, in the patient's history. Throws with the
  /// server's words when it is refused.
  Future<void> markEncounterOpenedInError(String encounterId, String reason);

  /// Undoes [markEncounterOpenedInError].
  Future<void> restoreEncounterOpenedInError(String encounterId);

  /// Signs outpatient visit [encounterId] off (sign_off_opd_visit): places
  /// the disposition [order] - home, or back to the clinic - and carries it
  /// out as [executeEncounterDischarge] does, in one transaction. A refusal
  /// leaves neither the order nor the discharge behind.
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
  });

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
  });

  /// Marks an external referral (a disposition order to referToHospital)
  /// dispatched. The handover that follows goes through
  /// [executeEncounterDischarge], which records the discharge.
  Future<void> dispatchDispositionOrder(String dispositionOrderId);

  /// Reverts an ended visit to in progress: clears the discharge, removes the
  /// follow-up encounter it created, and reopens the disposition order it
  /// carried out - all or none of it. Refuses when the follow-up already has
  /// clinical records of its own.
  /// Reopens a discharged encounter (revert_encounter_discharge), saying
  /// [reason] (20261212200000), which is required.
  Future<void> revertEncounterDischarge(String encounterId, {required String reason});

  Stream<List<ClinicalEntry>> getClinicalEntriesStream(String encounterId);
  Stream<List<ClinicalEntry>> getClinicalEntriesForPatientStream(String patientId);
  Future<String> addClinicalEntry(ClinicalEntry entry);
  Future<void> updateClinicalEntry(ClinicalEntry entry);
  Future<void> deleteClinicalEntry(String entryId);

  /// The signed-in user's saved arrangement of [surfaceKey], or null if they
  /// have never saved one.
  ///
  /// Null means "use the default for this user's role", not "an empty screen" —
  /// the two are very different and the caller must not conflate them.
  Future<SurfaceLayout?> getSurfaceLayout(String surfaceKey);

  /// Saves an arrangement, replacing any existing one for this user and surface.
  /// The server stamps the owner; nothing the client sends decides it.
  Future<void> upsertSurfaceLayout(SurfaceLayout layout);

  /// Forgets an arrangement, so the user follows their role default again.
  ///
  /// Deleting rather than writing a copy of the default is deliberate: a written
  /// copy would freeze today's default forever, and the user would never see an
  /// improvement to it.
  Future<void> deleteSurfaceLayout(String surfaceKey);

  Stream<List<SmartPhrase>> getSmartPhrasesStream();
  Future<List<SmartPhrase>> getSmartPhrasesOnce();
  Future<String> addSmartPhrase(SmartPhrase phrase);
  Future<void> updateSmartPhrase(SmartPhrase phrase);
  Future<void> deleteSmartPhrase(String id);

  Stream<List<ClinicalPlanTemplate>> getClinicalPlanTemplatesStream();
  Future<List<ClinicalPlanTemplate>> getClinicalPlanTemplatesOnce();
  Future<String> addClinicalPlanTemplate(ClinicalPlanTemplate template);
  Future<void> updateClinicalPlanTemplate(ClinicalPlanTemplate template);
  Future<void> deleteClinicalPlanTemplate(String id);

  /// The spellcheck words this user may see: their own personal ones and
  /// the hospital's shared ones.
  Stream<List<DictionaryWord>> getDictionaryWordsStream();

  /// Adds [word] to the signed-in user's list, or with [scope] shared to
  /// the hospital's (configure_facility). Adding a word already there is
  /// not an error. Throws [ArgumentError] for anything that is not one word.
  Future<void> addDictionaryWord(
    String word, {
    DictionaryScope scope = DictionaryScope.personal,
  });

  Future<void> removeDictionaryWord(String id);

  /// Words at least two clinicians have each added to their own list and
  /// the hospital does not know yet; empty for anyone who cannot configure
  /// the facility.
  Future<List<PopularWord>> getPopularPersonalWords();

  /// Closes a note and attests to it. The server stamps the signer and the
  /// time; nothing the client sends decides either.
  ///
  /// Throws if the note is already signed, was retracted, or belongs to
  /// another author — a reviewer cosigns rather than signs.
  Future<ClinicalEntry> signClinicalNote(String noteId);

  /// Endorses somebody else's signed note as a reviewer. Throws if the note is
  /// unsigned, already cosigned, or was signed by this same user.
  Future<ClinicalEntry> cosignClinicalNote(String noteId);

  /// The cosign queue (clinical_notes_awaiting_cosign): signed notes whose
  /// type needs a second signature that none has given, oldest first, as
  /// far as the reader may see them.
  Future<List<NoteAwaitingCosign>> getNotesAwaitingCosign();

  /// Retracts a note, keeping it. The row stays, struck through, with its
  /// reason; nothing deletes clinical documentation.
  Future<ClinicalEntry> markNoteEnteredInError(String noteId, String reason);

  /// Appends to a signed note without touching it.
  ///
  /// Returns the addendum as a fresh draft, to be signed like any other note.
  /// Throws if the parent is a draft, was retracted, or is itself an addendum.
  Future<ClinicalEntry> addNoteAddendum({
    required String parentNoteId,
    required String reason,
    ClinicalEntry? content,
  });

  /// The committed versions of one note, oldest first.
  ///
  /// Read from `clinical_note_versions`, which only the database writes. This
  /// replaced `ClinicalEntry.editHistory`, an array the client assembled and
  /// sent back — so a caller can no longer be handed a history that was
  /// composed rather than recorded.
  Future<List<ClinicalNoteVersion>> getClinicalNoteVersions(ClinicalEntry note);

  // Vitals
  Stream<List<VitalEntry>> getVitalsForEncounterStream(String encounterId);
  Stream<List<VitalEntry>> getVitalsForPatientStream(String patientId);
  /// The vitals in play: every open visit's, and any from the last 48 hours.
  Stream<List<VitalEntry>> getAllVitalsStream();
  Future<String> addVitalEntry(VitalEntry entry);
  Future<void> updateVitalEntry(VitalEntry entry);
  Future<void> deleteVitalEntry(String vitalId);

  Stream<List<SurgeryActionOrder>> getSurgicalQueueStream();
  Stream<List<SurgeryActionOrder>> getSurgicalRecordsForEncounter(
    String encounterId,
  );
  Stream<List<SurgicalProcedure>> getSurgeryProceduresStream(String surgeryId);
  Stream<List<SurgicalProcedure>> getEncounterProceduresStream(String encounterId);
  Future<String> addSurgicalRecord(SurgeryActionOrder record);
  Future<void> updateSurgicalRecord(SurgeryActionOrder record);
  Future<String> addSurgeryProcedure(SurgicalProcedure procedure);
  Future<void> updateSurgeryProcedure(SurgicalProcedure procedure);
  Future<void> deleteSurgeryProcedure(String procedureId);
  Future<void> updateSurgeryAnesthesia(
    String surgeryId,
    AnesthesiaRecord record,
  );
  Future<void> updateSurgeryNursing(String surgeryId, NursingRecord record);
  Future<void> updateSurgeryOpReport(String surgeryId, OperativeReport report);
  Future<void> deleteSurgicalRecord(String recordId);

  // Perioperative Dossier Records
  Stream<WhoSurgicalChecklist?> getWhoChecklistStream(String surgeryId);
  Future<void> saveWhoChecklist(WhoSurgicalChecklist checklist);
  Stream<SurgicalAnesthesiaRecord?> getSurgicalAnesthesiaRecordStream(String surgeryId);
  Future<void> saveSurgicalAnesthesiaRecord(SurgicalAnesthesiaRecord record);
  Stream<PerioperativeNurseRecord?> getPerioperativeNurseRecordStream(String surgeryId);
  Future<void> savePerioperativeNurseRecord(PerioperativeNurseRecord record);
  Stream<PacuRecoveryRecord?> getPacuRecoveryRecordStream(String surgeryId);
  Future<void> savePacuRecoveryRecord(PacuRecoveryRecord record);
  /// Every encounter there is. For tools and tests: the app streams the
  /// working set ([getWorkingEncountersStream]) and fetches older ones as
  /// they are opened.
  Stream<List<ClinicalService>> getAllEncountersStream();

  /// The encounters the app works with (encounters.active_until >= [since],
  /// 20261201100000): every one still open, and those closed since [since].
  Stream<List<ClinicalService>> getWorkingEncountersStream(DateTime since);

  /// One encounter, wherever it is: one older than the working set, opened
  /// from a chart or a link. Null when there is none, or it may not be read.
  Future<ClinicalService?> getEncounterById(String encounterId);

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

  // --- Service lines and ER rooms (20260915300000) -------------------------
  // Retired by archiving (isActive = false), never deleted: encounters keep
  // pointing at them.

  Stream<List<ServiceLine>> getServiceLinesStream();
  Future<String> addServiceLine(ServiceLine line);
  Future<void> updateServiceLine(ServiceLine line);

  // --- Clinical modules (20261125200000) -----------------------------------
  // A catalogue keyed by the module's key. Switched off, never deleted; the
  // app adds composed modules only (built-in rows come from migrations).

  Stream<List<ClinicalModuleRecord>> getClinicalModulesStream();

  /// Adds a composed module; returns its key.
  Future<String> addClinicalModule(ClinicalModuleRecord module);
  Future<void> updateClinicalModule(ClinicalModuleRecord module);

  Stream<List<ErRoom>> getErRoomsStream();
  Future<String> addErRoom(ErRoom room);
  Future<void> updateErRoom(ErRoom room);

  /// Moves an open ER visit to [roomId] (null: not assigned), keeping the
  /// move (move_er_room, 20261222200004). Throws [ErRoomFull] when the room
  /// is full, unless [allowFull] says the desk knows.
  Future<void> moveErRoom({
    required String encounterId,
    required String? roomId,
    String? reason,
    bool allowFull = false,
  });

  /// The visit's room moves, oldest first.
  Stream<List<ErRoomMove>> getErRoomMovesStream(String encounterId);

  /// Moves an admission whose patient is in a bed to [bed] (a number, or
  /// Overflow, or null for none yet) on [wardId], keeping the move
  /// (move_bed, 20261224200001). A bed already held, past the ward's beds
  /// or not a bed is refused, as on admission.
  Future<void> moveBed({
    required String encounterId,
    required String wardId,
    String? bed,
    String? reason,
  });

  /// The admission's bed moves, oldest first.
  Stream<List<BedMove>> getBedMovesStream(String encounterId);

  /// Keeps a note handed over on a ward (add_ward_handover,
  /// 20261224200003), with who wrote it and when.
  Future<String> addWardHandover({required String wardId, required String note});

  /// A ward's handover notes, newest first.
  Stream<List<WardHandover>> getWardHandoversStream(String wardId);

  /// The wards of the signed-in user's shifts covering now, half an hour
  /// either side (my_current_ward_ids, 20261224200004).
  Future<List<String>> getMyCurrentWardIds();

  /// Marks a booked admission arrived, now by the database's clock, into
  /// [wardId] and [bed] or those it was booked with (check_in_admission,
  /// 20261224200002). A patient already in a bed is refused.
  Future<void> checkInAdmission({
    required String encounterId,
    String? wardId,
    String? bed,
  });

  /// Records that the signed-in clinician has seen the patient of an open
  /// ER visit (mark_er_seen, 20261222200005); a second time leaves the
  /// first.
  Future<void> markErSeen(String encounterId);

  // --- Maternity: pregnancies and labour (20260915700000) -----------------

  Stream<List<Pregnancy>> getPregnanciesForPatientStream(String patientId);

  /// Active pregnancies, and delivered ones (for the postnatal period): what
  /// decides where maternity records show.
  Stream<List<Pregnancy>> getCurrentPregnanciesStream();
  Future<String> addPregnancy(Pregnancy pregnancy);
  Future<void> updatePregnancy(Pregnancy pregnancy);

  // --- Longitudinal pathways -------------------------------------------
  //
  // Patient-scoped like a pregnancy: a stoma or a residual limb outlives
  // every encounter it is seen at. The "open" streams are hospital-wide and
  // double as the takedown and prosthetic waiting lists.

  Stream<List<StomaPathway>> getStomaPathwaysForPatientStream(String patientId);
  Stream<List<StomaPathway>> getOpenStomaPathwaysStream();
  Future<String> addStomaPathway(StomaPathway pathway);
  Future<void> updateStomaPathway(StomaPathway pathway);
  Stream<List<StomaObservation>> getStomaObservationsStream(String pathwayId);
  Future<String> addStomaObservation(StomaObservation observation);

  Stream<List<StumpPathway>> getStumpPathwaysForPatientStream(String patientId);
  Stream<List<StumpPathway>> getOpenStumpPathwaysStream();
  Future<String> addStumpPathway(StumpPathway pathway);
  Future<void> updateStumpPathway(StumpPathway pathway);
  Stream<List<StumpObservation>> getStumpObservationsStream(String pathwayId);
  Future<String> addStumpObservation(StumpObservation observation);

  // --- Module registers (20261208200000) ------------------------------------
  // A composed module's register: every open entry hospital-wide, read by
  // the module's page, its register list and the Pathways queue.

  Stream<List<ModuleEpisode>> getOpenModuleEpisodesStream();

  /// Refused by the database when the patient already has an open entry on
  /// the module's register, or the module keeps none.
  Future<String> addModuleEpisode(ModuleEpisode episode);
  Future<void> updateModuleEpisode(ModuleEpisode episode);

  // --- Fractures (20261128200000) -------------------------------------------
  // Patient-scoped, like the stump pathway: one patient's whole set, read by
  // the Orthopaedics page, and every open fracture, for suggestions.

  Stream<List<Fracture>> getFracturesForPatientStream(String patientId);
  Stream<List<Fracture>> getOpenFracturesStream();
  Future<String> addFracture(Fracture fracture);
  Future<void> updateFracture(Fracture fracture);
  Stream<List<FractureFixation>> getFractureFixationsForPatientStream(
      String patientId);
  Future<String> addFractureFixation(FractureFixation fixation);
  Future<void> updateFractureFixation(FractureFixation fixation);
  Stream<List<FractureObservation>> getFractureObservationsForPatientStream(
      String patientId);
  Future<String> addFractureObservation(FractureObservation observation);

  // --- Primary surveys (20261231500000) ---------------------------------------
  // A trauma patient's <C>ABCDE surveys on one visit, oldest first, those
  // entered in error included (shown struck through). Written once by
  // record_primary_survey; the survey's id is the app's, so a resend is one
  // survey.

  Stream<List<PrimarySurvey>> getPrimarySurveysStream(String encounterId);
  Future<String> recordPrimarySurvey(PrimarySurvey survey);
  Future<void> markPrimarySurveyEnteredInError(String surveyId, String reason);

  /// Each of [encounterIds]' latest survey not entered in error, by
  /// encounter id, kept current while a board is open (the ER board's
  /// survey chip).
  Stream<Map<String, PrimarySurvey>> watchLatestPrimarySurveys(
      List<String> encounterIds);

  /// Every device still on with pins and a care interval, hospital-wide:
  /// the ward's pin-site care list (20261129200000).
  Stream<List<FractureFixation>> getPinnedFixationsStream();

  // Physiotherapy. Sessions carry a nullable encounterId on purpose: a
  // physiotherapist sees camp outpatients who have no booked visit, and
  // demanding an encounter would mean opening sham ones.
  Stream<List<PhysioEpisode>> getPhysioEpisodesForPatientStream(String patientId);
  Stream<List<PhysioEpisode>> getOpenPhysioEpisodesStream();
  Future<String> addPhysioEpisode(PhysioEpisode episode);
  Future<void> updatePhysioEpisode(PhysioEpisode episode);
  Stream<List<PhysioSession>> getPhysioSessionsStream(String episodeId);
  Future<String> addPhysioSession(PhysioSession session);
  Stream<List<PhysioGoal>> getPhysioGoalsStream(String episodeId);
  Future<String> addPhysioGoal(PhysioGoal goal);
  Future<void> updatePhysioGoal(PhysioGoal goal);

  Stream<List<LabourRecord>> getLabourRecordsForPatientStream(String patientId);
  Future<String> addLabourRecord(LabourRecord record);
  Future<void> updateLabourRecord(LabourRecord record);

  /// Every labour still open, hospital-wide: the labour board.
  Stream<List<LabourRecord>> getOpenLabourRecordsStream();

  Stream<List<PartographObservation>> getPartographObservationsStream(String labourId);
  Future<String> addPartographObservation(PartographObservation observation);
  Future<void> updatePartographObservation(PartographObservation observation);

  // --- Maternity: deliveries and newborns (20260915800000) ----------------

  /// A mother's deliveries.
  Stream<List<Delivery>> getDeliveriesForPatientStream(String patientId);
  Future<String> addDelivery(Delivery delivery);
  Future<void> updateDelivery(Delivery delivery);

  Stream<List<Newborn>> getNewbornsForMotherStream(String motherPatientId);
  Future<String> addNewborn(Newborn newborn);
  Future<void> updateNewborn(Newborn newborn);

  /// Registers a live-born baby as a patient of its own, linked to the
  /// mother; returns the new patient's id (the same one if already done).
  Future<String> registerNewborn(String newbornId, {required String name, String? nationalId, DateTime? dateOfBirth});

  // --- Maternity: antenatal visits (20260915900000) -----------------------

  Stream<List<AntenatalVisit>> getAntenatalVisitsForPatientStream(String patientId);
  Future<String> addAntenatalVisit(AntenatalVisit visit);
  Future<void> updateAntenatalVisit(AntenatalVisit visit);

  /// A patient's vaccine doses (immunisations, 20261129100000).
  Stream<List<Immunisation>> getImmunisationsForPatientStream(String patientId);

  /// Records a dose; refused when the patient already has that vaccine's
  /// dose recorded.
  Future<String> addImmunisation(Immunisation immunisation);

  /// The fluid formulary (docs/fluid-therapy-design.md §3.6): every fluid,
  /// archived ones included, in formulary order. A name may appear once
  /// (ignoring case); a second one throws [StateError].
  Stream<List<FluidProduct>> getFluidProductsStream();
  Future<String> addFluidProduct(FluidProduct product);
  Future<void> updateFluidProduct(FluidProduct product);

  /// The note-type catalogue, every row, inactive ones included.
  Stream<List<ClinicalNoteTypeDefinition>> getClinicalNoteTypesStream();
  Future<String> addClinicalNoteType(ClinicalNoteTypeDefinition type);
  Future<void> updateClinicalNoteType(ClinicalNoteTypeDefinition type);

  /// The checkpoint-form catalogue (`checkpoint_forms`), every row,
  /// inactive ones included. A code may appear once; a second throws
  /// [StateError], as does a field or option removed, or a field's type
  /// changed, once the form has answers (checkpoint_forms_guard).
  Stream<List<CheckpointForm>> getCheckpointFormsStream();
  Future<String> addCheckpointForm(CheckpointForm form);

  /// Saves [form] over the version its [CheckpointForm.updatedAt] names;
  /// throws [StateError] when someone else saved it since.
  Future<void> updateCheckpointForm(CheckpointForm form);

  /// Turns form [formId] on or off, and nothing else.
  Future<void> setCheckpointFormActive(String formId, bool active);

  /// Whether any response has been saved against form [formId], whoever
  /// may read it (checkpoint_form_has_responses); once one has, the editor
  /// retires fields instead of removing them.
  Future<bool> checkpointFormHasResponses(String formId);

  /// The checkpoint forms filled in on one encounter, drafts included.
  Stream<List<CheckpointFormResponse>> getCheckpointFormResponsesStream(
    String encounterId,
  );

  /// The checkpoint forms one encounter owes, one per form and source, with
  /// how far each has got (checkpoint_forms_due). A due form that holds
  /// discharge and is unsigned stops [executeEncounterDischarge].
  Future<List<CheckpointFormDue>> getCheckpointFormsDue(String encounterId);

  /// What each of [encounterIds] still owes, by encounter id
  /// (checkpoint_forms_due_summary); a visit owing nothing is absent. Kept
  /// current over the board's shared channels.
  Stream<Map<String, CheckpointDueSummary>> watchCheckpointDueSummaries(
    List<String> encounterIds,
  );

  /// Fires when what [encounterId] owes may have changed: the visit itself
  /// (triage, admission, service line, discharge), its orders, its answers,
  /// the patient's pathways, or the prompts. Ask [getCheckpointFormsDue]
  /// again. Rides channels already open.
  Stream<void> watchCheckpointFormsDueChanges(
    String encounterId,
    String patientId,
  );

  /// Saves or signs one response (save_checkpoint_form_response): every
  /// value is checked against its field, and a required field must be
  /// filled to sign. Signing a signed or waived response again is an
  /// amendment, and needs a [reason]. A response is one per form, encounter
  /// and source; [sourceId] names the order or pathway for a per-source
  /// form. [basedOn] is the [CheckpointFormResponse.updatedAt] the caller
  /// read, or null for none: a save made from an older version throws
  /// [StateError]. A closed visit takes only what it still owed. Returns
  /// the response's id.
  Future<String> saveCheckpointFormResponse({
    required String formId,
    required String encounterId,
    required Map<String, dynamic> values,
    bool sign = false,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
    String? reason,
  });

  /// Marks a due prompt not applicable, with a [reason]
  /// (waive_checkpoint_form): it then counts as done for the discharge hold.
  Future<String> waiveCheckpointForm({
    required String formId,
    required String encounterId,
    required String reason,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
  });

  /// Marks a response entered in error, with a [reason]
  /// (mark_checkpoint_form_response_in_error): its answers move to history
  /// and, where it is due, it is owed again.
  Future<void> markCheckpointResponseInError({
    required String responseId,
    required String reason,
    DateTime? basedOn,
  });

  /// The consent forms (`consent_templates`), every version, inactive ones
  /// included: a consent recorded on an old version still names it.
  Stream<List<ConsentTemplate>> getConsentTemplatesStream();

  /// The consents recorded on one encounter, oldest first: given, refused,
  /// withdrawn, and emergency overrides.
  Stream<List<ConsentRecord>> getEncounterConsentsStream(String encounterId);

  /// The consents of several encounters at once, for a board of operations
  /// (the theatre list), oldest first.
  Stream<List<ConsentRecord>> getConsentsForEncountersStream(
    List<String> encounterIds,
  );

  /// Hours after which an emergency override not yet confirmed by a second
  /// doctor shows overdue (hospital_settings; 24 until it is set).
  Future<int> getConsentOverrideConfirmHours();

  /// Records [draft] (record_consent): checked against its template and its
  /// evidence, which must already be in the private `consents` bucket.
  /// Returns the consent's id; a refusal throws [StateError] with the
  /// server's reason.
  Future<String> recordConsent(ConsentDraft draft);

  /// A second doctor confirms an emergency override
  /// (cosign_emergency_consent); not the doctor who recorded it.
  Future<void> cosignEmergencyConsent(String consentId);

  /// The drug formulary (docs/pharmacy-portal-design.md §3.1): every
  /// product, archived ones included, in formulary order. A generic name,
  /// form and strength may appear once (ignoring case); a second one throws
  /// [StateError].
  Stream<List<DrugProduct>> getDrugProductsStream();
  Future<String> addDrugProduct(DrugProduct product);
  Future<void> updateDrugProduct(DrugProduct product);

  /// The drugs the formulary's products are forms of (20261112100000), by
  /// name. A name may appear once (ignoring case); a second one throws
  /// [StateError]. Renaming or reclassing a drug renames and reclasses its
  /// products.
  Stream<List<Drug>> getDrugsStream();
  Future<String> addDrug(Drug drug);
  Future<void> updateDrug(Drug drug);

  /// The allergen catalog (docs/allergy-design.md): every allergen,
  /// inactive ones included, in catalog order.
  Stream<List<Allergen>> getAllergensStream();

  /// The known cross-reactions between allergens.
  Stream<List<AllergenCrossReactivity>> getAllergenCrossReactivityStream();

  /// Formulary product id -> the allergen codes it contains.
  Stream<Map<String, List<String>>> getDrugProductAllergensStream();

  /// Replaces [drugProductId]'s allergen tags with [codes], on the product's
  /// audit trail: its own additions, so a code its drug has is dropped.
  /// Throws [ArgumentError] for a code not in the catalog.
  Future<void> setDrugProductAllergens(String drugProductId, List<String> codes);

  /// Drug id -> the allergen codes every form of it contains
  /// (20261113100000).
  Stream<Map<String, List<String>>> getDrugAllergensStream();

  /// Replaces [drugId]'s allergen tags with [codes], on the drug's audit
  /// trail, and takes them off its forms' own tags. Throws [ArgumentError]
  /// for a code not in the catalog.
  Future<void> setDrugAllergens(String drugId, List<String> codes);

  /// Adds an allergen to the catalog. Throws [StateError] if the code is
  /// taken or the parent would make a loop.
  Future<void> addAllergen(Allergen allergen);
  Future<void> updateAllergen(Allergen allergen);

  /// The complaint list (docs/presenting-complaints-design.md): every
  /// complaint and visit purpose, retired ones included.
  Stream<List<PresentingComplaint>> getPresentingComplaintsStream();

  /// What each complaint brings to a visit: the modules it adds or suggests.
  Stream<List<ComplaintModuleLink>> getComplaintModuleLinksStream();

  /// Adds a complaint to the list. Throws [StateError] if the code is taken.
  Future<void> addPresentingComplaint(PresentingComplaint complaint);

  /// Edits a complaint; its code never changes.
  Future<void> updatePresentingComplaint(PresentingComplaint complaint);

  /// Replaces what [complaintCode] brings with [links]. Each change is in
  /// the complaint's audit trail.
  Future<void> setComplaintModuleLinks(String complaintCode, List<ComplaintModuleLink> links);

  /// A visit's complaints in order, the first the main one. Read with the
  /// chart permission.
  Stream<List<EncounterComplaint>> getEncounterComplaintsStream(String encounterId);

  /// Corrects a visit's complaints (set_encounter_complaints,
  /// 20261231300000): replaces them, recomposes its line and adds the
  /// [addModules] the new complaints add, never one a clinician took off.
  /// Returns the new line. A closed visit is refused with [StateError].
  Future<String?> setEncounterComplaints(
    String encounterId,
    List<EncounterComplaint> complaints, {
    List<ClinicalModule> addModules = const [],
  });

  /// A patient's allergy record (docs/allergy-design.md, phase 2): every
  /// row, whatever its state. The patient's allergy status and the
  /// patients.allergies summary follow the rows, server side.
  Stream<List<PatientAllergy>> getPatientAllergiesStream(String patientId);
  Future<List<PatientAllergy>> getPatientAllergiesOnce(String patientId);

  /// Records an allergy; returns its id. Throws [StateError] when the same
  /// allergy is already active on the record, or the database refuses it
  /// (a confirmation without verify_allergy, a missing reason).
  Future<String> addPatientAllergy(PatientAllergy allergy);

  /// Saves a change to an allergy: its details, its verification, or
  /// taking it off the record (with [PatientAllergy.statusReason]). An
  /// allergy entered in error cannot be changed; throws [StateError].
  Future<void> updatePatientAllergy(PatientAllergy allergy);

  /// Says there are no known drug allergies, or that it is not known.
  /// NKDA is refused ([StateError]) while a drug allergy is on the record.
  Future<void> setPatientAllergyStatus(String patientId, PatientAllergyStatus status);

  /// Records that the list was checked with the patient, now, by the user.
  Future<void> reviewPatientAllergies(String patientId);

  // --- Patient history (20261229100000) ---

  /// What the patient reported, struck-out entries included.
  Stream<List<PatientHistoryEntry>> getPatientHistoryEntriesStream(String patientId);

  /// Every review of every section, newest first.
  Stream<List<PatientHistoryReview>> getPatientHistoryReviewsStream(String patientId);

  /// Every operation booked for the patient here, on any visit.
  Stream<List<SurgeryActionOrder>> getSurgeriesForPatientStream(String patientId);

  /// Records [entry] (new when its id is empty) and returns its id. Taken in
  /// [encounterId] when given. Throws [StateError] with the reason.
  Future<String> savePatientHistoryEntry(PatientHistoryEntry entry, {String? encounterId});

  /// Strikes an entry out as entered in error, saying why.
  Future<void> strikePatientHistoryEntry(String entryId, String reason);

  /// Puts a reported condition on the problem list, marked as reported.
  Future<String> addReportedCondition({
    required String patientId,
    required String name,
    String? icd10Code,
    String? icd10Title,
    DateTime? onsetDate,
    bool resolved = false,
    HistorySource source = HistorySource.patient,
    String? notes,
  });

  /// Records that [sections] were reviewed with the patient now, in
  /// [encounterId] when given; [nothingToReport] are those with nothing
  /// (refused where something is on the record).
  Future<void> reviewPatientHistory(
    String patientId,
    Set<HistorySection> sections, {
    String? encounterId,
    Set<HistorySection> nothingToReport = const {},
  });

  /// How long a review of each section lasts.
  Future<HistoryReviewPolicy> getHistoryReviewPolicy();

  /// The patient's latest signed admission or history note, whose free-text
  /// history the profile shows beside the structured one; null if none.
  Future<ClinicalEntry?> getLatestHistoryNote(String patientId);

  /// The visit's home-medicine reconciliations, at admission and for
  /// discharge (20261229200000).
  Stream<List<MedicationReconciliation>> getMedicationReconciliationsStream(String encounterId);

  /// Records each home medicine's decision; every one still taken is
  /// decided, or [StateError] says which is not.
  Future<void> recordMedicationReconciliation(
    String encounterId,
    ReconciliationKind kind,
    List<ReconciledMedicine> decisions, {
    String? note,
  });

  /// Sets it, for whoever configures the facility.
  Future<void> setHistoryReviewDays(Map<HistorySection, int> days);

  /// The pharmacy portal's queue (docs/pharmacy-portal-design.md §4), newest
  /// first: every active or on-hold medication order in the hospital, and
  /// stopped orders that still have stock on the ward to return.
  Stream<List<MedicationOrder>> getActiveMedicationOrdersStream();

  /// The pharmacist's check of a live order (docs/pharmacy-portal-design.md
  /// §3.2): [status] is [VerificationStatus.verified] or
  /// [VerificationStatus.queried], and a query needs a [note], which goes to
  /// the prescriber. Logs a VERIFY or QUERY action on the order. Throws
  /// [StateError] when the order is not active or on hold, or the user may
  /// not verify. [performedBy] and [performedById] are for the mock; the
  /// database takes them from the session.
  Future<void> verifyMedicationOrder({
    required String orderId,
    required VerificationStatus status,
    String? note,
    String? performedBy,
    String? performedById,
  });

  /// Records a [kind] of [quantity] [unit] against an order and updates its
  /// ward supply (docs/pharmacy-portal-design.md §3.3). Issue, refill and
  /// take-home need a live order and an unexpired batch; a return cannot
  /// exceed what is on the ward, and [settle] records that nothing more
  /// will come back. [daysSupply] sets when the supply runs out. Returns the
  /// event's id; throws [StateError] with the reason it was refused.
  /// [dispensedBy] and [dispensedById] are for the mock; the database takes
  /// them from the session.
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
  });

  /// Dispense events at or after [since], newest first.
  Stream<List<DispenseEvent>> getDispenseEventsSinceStream(DateTime since);

  // --- Pharmacy stock (docs/pharmacy-portal-design.md §3.4) --------------
  //
  // A controlled drug's every movement needs [witnessAttestationId]: someone
  // else's badge-and-PIN check (attestWitness, purpose 'pharmacy', about the
  // order, product, batch or requisition). Each call throws [StateError]
  // with the reason it was refused.
  // performedBy/performedById are for the mock; the database takes them
  // from the session.

  /// Every batch, in every location, earliest expiry first.
  Stream<List<StockItem>> getStockItemsStream();

  /// The ledger for [stockItemIds], oldest first.
  Stream<List<StockMovement>> getStockMovementsStream(List<String> stockItemIds);

  // --- Blood bank (docs/blood-bank-design.md phase 1) ---

  /// Every unit in the registry, soonest use-by first: what the bench picks
  /// up next is what runs out first.
  Stream<List<BloodUnit>> getBloodUnitsStream();

  /// Books a unit in. It lands in quarantine whatever screening it arrives
  /// with - releasing it is [recordBloodUnitScreening]'s job, deliberately a
  /// separate act. Returns its id.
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
  });

  /// Records the screening panel and returns the status the unit ends in:
  /// available when every mandatory assay is non-reactive, discarded the
  /// moment any is reactive, and quarantine while the panel is incomplete.
  Future<BloodUnitStatus> recordBloodUnitScreening(
    String bloodUnitId,
    Map<BloodScreeningAssay, BloodScreening> screening,
  );

  /// Discards a unit, with a reason. Terminal.
  Future<void> discardBloodUnit(String bloodUnitId, String reason);

  /// Discards every unit past its use-by and returns how many. The server
  /// runs this hourly where pg_cron is available; the portal calls it on open
  /// where it is not.
  Future<int> expireBloodUnits();

  // --- Crossmatch and issue (docs/blood-bank-design.md phase 3) ---

  /// Every standing ABO/RhD determination on file, newest first. The
  /// two-sample rule (BloodCompatibility.confirm) is applied over these, not
  /// stored. Voided ones (BloodGroupResult.isVoided) are left out.
  Stream<List<BloodGroupResult>> getBloodGroupsStream();

  /// [patientId]'s groupings, voided ones included, and the changes made to
  /// the group with a reason. Read once, for the patient's blood group.
  Future<PatientBloodGroupRecord> getPatientBloodGroupRecord(String patientId);

  /// Changes the patient's blood group, with [reason]. [group] ("A+") must
  /// be one a standing grouping found; null clears the group. Groupings that
  /// disagree with it are voided with the same reason.
  Future<void> changePatientBloodGroup({
    required String patientId,
    required String? group,
    required String reason,
  });

  /// Records one determination, from one specimen. A second determination
  /// from a specimen already grouped is refused: the rule needs an
  /// independent draw, not a re-read of the same tube.
  Future<String> recordBloodGroup({
    required String patientId,
    required AboGroup abo,
    required RhD rh,
    required String specimenId,
    bool antibodyScreenPositive = false,
    String? antibodySpecificity,
    String? notes,
  });

  /// Every crossmatch, newest first.
  Stream<List<BloodCrossmatch>> getBloodCrossmatchesStream();

  /// Holds an available unit for a patient, before it is crossmatched.
  Future<void> reserveBloodUnit(String bloodUnitId, String patientId);

  /// Puts a held unit back on the shelf.
  Future<void> releaseBloodUnit(String bloodUnitId, {String? reason});

  /// Records a crossmatch. A compatible result holds the unit for the
  /// patient; an incompatible one returns it to the shelf, because it is not
  /// this patient's unit. Returns the crossmatch id.
  Future<String> recordCrossmatch({
    required String bloodUnitId,
    required String patientId,
    required String specimenId,
    required DateTime specimenCollectedAt,
    required bool compatible,
    String? method,
    String? notes,
  });

  /// Issues a crossmatched unit to the patient it is held for. Throws, with a
  /// reason the blood bank can act on, unless all five checks pass: held for
  /// this patient and crossmatched, in date, screened, on a specimen that is
  /// still valid, and compatible with the patient's confirmed group.
  Future<void> issueBloodUnit({
    required String bloodUnitId,
    required String patientId,
    String? destination,
  });

  /// Returns an issued unit. Back on the shelf inside the 30-minute window,
  /// discarded outside it. Returns the status it ended in.
  Future<BloodUnitStatus> returnBloodUnit(String bloodUnitId, {String? reason});

  // --- The bedside interlock (docs/blood-bank-design.md phase 4) ---

  // --- Donors and traceability (docs/blood-bank-design.md phase 6) ---

  /// The walking panel, with each donor's last donation folded in so
  /// eligibility can be worked out. Personal data: the server serves this
  /// only to manage_blood_bank.
  Stream<List<BloodDonor>> getBloodDonorsStream();

  /// Adds or updates a panel member. Returns the donor's id.
  Future<String> saveBloodDonor(BloodDonor donor);

  /// Records a collection, and returns its id. [bloodUnitIds] are the units
  /// it yielded, linked so a lookback reaches all of them.
  Future<String> recordBloodDonation({
    required String donorId,
    double? volumeMl,
    DateTime? collectedAt,
    List<String> bloodUnitIds = const [],
    String? notes,
  });

  /// Every patient who received blood from this donor: the query a positive
  /// donor result turns into.
  Future<List<({String patientId, String patientName, String donationNumber})>>
      bloodLookbackRecipients(String donorId);

  // --- Emergency release (docs/blood-bank-design.md phase 5) ---

  /// Issues universal units without a crossmatch, and never blocks: a patient
  /// bleeding out cannot wait 45 minutes, and uncrossmatched O negative is
  /// correct practice rather than a workaround.
  ///
  /// Returns the units it could find, which may be fewer than [count] or
  /// none. Red cells are O negative, falling back to O positive only for
  /// someone who cannot be sensitised by it - never for a woman of
  /// childbearing potential, whatever the hurry. Platelets have no universal
  /// group, so nothing goes out blind.
  Future<List<String>> emergencyRelease({
    required String patientId,
    required BloodComponent component,
    required int count,
    required String reason,
  });

  /// Releases one massive-transfusion pack in the configured ratio. Reports
  /// what each component actually yielded, so a shortfall is visible rather
  /// than silent.
  Future<Map<BloodComponent, ({int released, int wanted})>> activateMtp({
    required String patientId,
    required String reason,
  });

  /// Why this unit may not be hung for this patient, or null when it may.
  ///
  /// The same five checks the server runs inside record_transfusion_event, so
  /// the bedside can say what is wrong at the moment the unit is scanned
  /// rather than after the nurse has filled in a form. This is a preview: the
  /// server refuses regardless of what this returned.
  Future<String?> transfusionStartRefusal({
    required String bloodUnitId,
    required String patientId,
  });

  /// Receives [quantity] of a batch into [location], adding to the batch if
  /// it is already there. Returns the batch's id.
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
  });

  /// A count ([StockMovementKind.adjustment], [quantity] the quantity
  /// counted) or a write-off ([StockMovementKind.expired] or
  /// [StockMovementKind.damaged], [quantity] the quantity removed).
  Future<void> adjustStock({
    required String stockItemId,
    required StockMovementKind kind,
    required double quantity,
    required String reason,
    String? witnessAttestationId,
    CountReason? reasonCode,
    String? performedBy,
    String? performedById,
  });

  /// Controlled drugs' counts that differ from the record, newest first:
  /// each waits for a second person (20261220200006).
  Stream<List<StockCountDiscrepancy>> getStockDiscrepanciesStream();

  /// A second person's decision on a count: [approve]d, it becomes the
  /// balance; rejected, with [note], it is counted again.
  Future<void> resolveStockDiscrepancy(String id, {required bool approve, String? note});

  /// Lifts a product's controlled status, with a reason and a witness's
  /// badge-and-PIN check about the product.
  Future<void> releaseControlledProduct(String productId, {required String reason, required String witnessAttestationId});

  /// Moves [quantity] of a batch to [toLocation]. Returns the id of the
  /// batch there.
  Future<String> transferStock({
    required String stockItemId,
    required String toLocation,
    required double quantity,
    String? reason,
    String? witnessAttestationId,
    String? performedBy,
    String? performedById,
  });

  /// Sets or clears a product's reorder level.
  Future<void> setReorderLevel(String drugProductId, double? level);

  // --- Ward stock and requisitions (20260915100000) -----------------------
  //
  // A ward holds its own stock; doses given on it come off that shelf, and
  // a ward short of a product raises a requisition the pharmacy decides on.

  /// Every stockable location: the pharmacy and each ward.
  Stream<List<StockLocation>> getStockLocationsStream();

  /// Requisitions with their lines attached, newest first.
  Stream<List<StockRequisition>> getStockRequisitionsStream();

  /// Raises a requisition from [location]. Returns its id.
  Future<String> createStockRequisition({
    required String location,
    required List<StockRequisitionLineDraft> lines,
    RequisitionPriority priority = RequisitionPriority.routine,
    String? note,
  });

  /// The pharmacy's decision on a requisition: [approve]d or rejected.
  Future<void> decideStockRequisition({
    required String id,
    required bool approve,
    String? note,
  });

  /// Delivers lines of an approved requisition to its ward, taking each
  /// from the pharmacy (a named batch, or first to expire first), or skips
  /// a line with a reason.
  Future<void> deliverStockRequisition({
    required String id,
    required List<StockRequisitionDelivery> deliveries,
    String? witnessAttestationId,
  });

  /// Closes an approved requisition short: what is left is not coming.
  Future<void> closeStockRequisition({required String id, required String note});

  /// Withdraws a requisition nothing has arrived for, by the ward that
  /// asked or the pharmacy.
  Future<void> cancelStockRequisition({required String id, required String reason});

  /// The ward's word that the delivery arrived.
  Future<void> confirmRequisitionReceipt({required String id, String? note});

  // --- Discharges and reports (docs/pharmacy-portal-design.md §5, phase 5)

  /// Every disposition order, in every encounter: the pharmacy's list of
  /// patients going home.
  Stream<List<DispositionActionOrder>> getDispositionOrdersStream();

  /// Stock movements at or after [since], oldest first: the consumption
  /// report's receipts, write-offs and counts.
  Stream<List<StockMovement>> getStockMovementsSinceStream(DateTime since);

  Stream<List<AnthropometricMeasurement>> getAnthropometricsStream(
    String patientId,
  );
  Stream<List<AnthropometricMeasurement>> getEncounterAnthropometricsStream(
    String encounterId,
  );
  Future<String> addAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  );
  Future<void> updateAnthropometricMeasurement(
    AnthropometricMeasurement measurement,
  );
  Future<void> deleteAnthropometricMeasurement(String id);

  // Lab Requests
  Stream<List<LabActionOrder>> getAllLabRequestsStream();
  Stream<List<LabActionOrder>> getLabRequestsForEncounterStream(
    String encounterId,
  );
  Stream<List<LabActionOrder>> getLabRequestsForPatientStream(String patientId);
  Future<String> addLabRequest(LabActionOrder request);
  Future<void> updateLabRequest(LabActionOrder request);
  Future<void> deleteLabRequest(String requestId);

  // Lab Catalog & Results
  Stream<List<LabTest>> getLabCatalogStream({bool activeOnly = true});
  Future<List<LabTest>> getLabCatalog({bool activeOnly = true});

  /// Writes [test] and its components to the catalog and returns the test's
  /// id. A test without an id is created; one with an id is replaced, its
  /// component set becoming exactly [LabTest.components]. A component that
  /// has results recorded against it cannot be removed.
  Future<String> saveLabTest(LabTest test);

  /// Why the last catalog read served the built-in list instead of the
  /// site's own, or null when it was the site's. A screen that orders from
  /// the catalog shows this, so a generic list is never mistaken for the
  /// formulary the lab actually runs.
  String? get labCatalogFallbackReason => null;

  // Imaging study catalog (20261224300000)
  Stream<List<ImagingStudy>> getImagingCatalogStream({bool activeOnly = true});
  Future<List<ImagingStudy>> getImagingCatalog({bool activeOnly = true});

  /// Writes [study] to the imaging catalog and returns its id: created when
  /// it has no id, replaced when it has. Throws a [StateError] when its code
  /// is already another study's.
  Future<String> saveImagingStudy(ImagingStudy study);

  /// The examining doctor records a point-of-care study - eFAST - done, and
  /// signed off by them, in one step (record_bedside_imaging,
  /// 20261224300001). [criticalResponse], what was done, goes with a
  /// critical finding. Returns the order's id.
  Future<String> recordBedsideImaging({
    required String patientId,
    required String encounterId,
    required RadiologyActionOrder order,
    String? criticalResponse,
  });

  /// Why the last imaging catalog read served the built-in list instead of
  /// the site's own, or null when it was the site's.
  String? get imagingCatalogFallbackReason => null;
  Stream<List<LabResult>> getLabResultsForActionStream(String actionId);
  Stream<List<LabResult>> getLabResultsForPatientStream(String patientId);

  /// Every structured result on [encounterId]'s lab orders, for the chart to
  /// show beside the orders they answer, flags and all.
  Stream<List<LabResult>> getLabResultsForEncounterStream(String encounterId);
  /// Files [results] - each value on its own, flagged - and [order]'s record
  /// of them together, or neither (record_lab_results, 20261221200000). Only
  /// the order's result keys are taken from [order]: its values, summary,
  /// notes, attachments, and which tests are preliminary or unfinished; its
  /// specimen, call-back and review stamps stay as the database has them.
  /// The order closes once every ordered test has a final value, as the
  /// server works it out. Refuses a rejected, cancelled, withdrawn or held
  /// order and, given [basedOn] - the values as the screen loaded them - an
  /// order whose values somebody else has changed since. Returns whether the
  /// order is complete.
  ///
  /// Changing a value on a completed order is a correction
  /// (20261221200001): it is refused without [correctionReason], files the
  /// new value beside the one it replaces, tells the orderer and whoever
  /// reviewed it, and waits for a second check, as a critical value does.
  Future<bool> recordLabResults({
    required LabActionOrder order,
    required List<LabResult> results,
    Map<String, String>? basedOn,
    String? correctionReason,
  });

  /// The second check of [actionId]'s critical or corrected results, by
  /// somebody in the laboratory other than whoever entered them
  /// (check_lab_results). Returns how many results it confirmed.
  Future<int> checkLabResults(String actionId);

  /// Records an outside laboratory's results: one completed, external lab
  /// order and its values, saved together (record_outside_lab_results).
  /// Each value's reportedAt is [externalCollectedAt], so it is charted when
  /// it was drawn; its createdAt says when it was entered. Refuses an empty
  /// facility, a collection time in the future, and no values.
  Future<String> recordOutsideLabResults({
    required String patientId,
    required String encounterId,
    required String externalFacility,
    required DateTime externalCollectedAt,
    required List<String> tests,
    required List<LabResult> results,
    List<String> attachments = const [],
    String? clinicalNotes,
  });

  // Radiology Requests
  Stream<List<RadiologyActionOrder>> getAllRadiologyRequestsStream();
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForEncounterStream(
    String encounterId,
  );
  Stream<List<RadiologyActionOrder>> getRadiologyRequestsForPatientStream(
    String patientId,
  );
  Future<String> addRadiologyRequest(RadiologyActionOrder request);

  /// Imaging order [id], read on its own: a report page opened by its link
  /// for an order the live worklist no longer holds. Null when there is
  /// none, or the reader may not see it.
  Future<RadiologyActionOrder?> getRadiologyRequest(String id);

  /// The imaging studies completed or cancelled in [from, to): the radiology
  /// portal's record of a day, whenever it was (radiology_done_between).
  Future<List<RadiologyActionOrder>> getRadiologyDoneBetween(DateTime from, DateTime to);

  /// Writes [request] over its order. Throws a [StateError] carrying
  /// [kActionNotUpdatedMessage] when no order was changed - the caller may
  /// not write it, or it no longer exists.
  Future<void> updateRadiologyRequest(RadiologyActionOrder request);
  Future<void> deleteRadiologyRequest(String requestId);

  // Diagnosis Module
  Stream<List<DiagnosisModel>> getDiagnosesForEncounterStream(
    String encounterId,
  );
  Stream<List<DiagnosisModel>> getDiagnosesForPatientStream(String patientId);

  /// The diagnoses of every encounter in [encounterIds], for a ward list.
  Stream<List<DiagnosisModel>> getDiagnosesForEncountersStream(List<String> encounterIds);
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
  ///
  /// [requestId] is the id the app made for this save (a uuid). Sent again
  /// after a lost answer, the same request returns the plan already made
  /// instead of making a second (create_clinical_plan, 20261213200000).
  Future<String> createClinicalPlanWithActions({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
    String? requestId,
  });

  /// Adds [actions] to [plan], which already exists, all of them or none
  /// (add_to_clinical_plan). A completed or cancelled plan is refused: it is
  /// reopened first. Returns the plan's id.
  Future<String> addToClinicalPlan({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  });
  /// Throws a [StateError] carrying [kPlanNotUpdatedMessage] when no plan was
  /// changed, rather than returning as if it had.
  Future<void> updateClinicalPlan(ClinicalPlan plan);

  /// Moves a plan to [status], and nothing else about it: closing a plan from
  /// its card used to write the card's whole, possibly stale, row back. The
  /// database refuses completing or cancelling a plan with an order still
  /// open (plans_guard_close), with the orders it names; that is thrown as a
  /// [StateError].
  Future<void> setClinicalPlanStatus(String planId, PlanStatus status);
  Future<void> deleteClinicalPlan(String planId);
  Future<ClinicalPlan?> getClinicalPlan(String planId);

  /// Places quick order [quickOrderId] of the visit's clinic, one its
  /// protocol lets nursing place (place_protocol_order): the server builds
  /// the order from the clinic's entry, in the attending's name. Returns the
  /// order's id - the open one, when that test is already ordered.
  Future<String> placeProtocolOrder({
    required String encounterId,
    required String quickOrderId,
  });

  /// The encounter's list of orders placed outside any plan
  /// (order_list_for_encounter), made when first needed. A drug prescribed
  /// with no plan goes here: it used to go into the prescriber's own active
  /// plan, or any, or one made up for it.
  Future<ClinicalPlan> orderListForEncounter({
    required String patientId,
    required String encounterId,
  });

  /// Places [actions] on the encounter outside any plan, all of them or none
  /// (place_orders): into the encounter's list of such orders. Returns the
  /// list's id.
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  });
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId);
  Stream<List<ClinicalAction>> getActionsForEncounterStream(String encounterId);
  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId);

  /// The patient's follow-ups still open, from every encounter, in the order
  /// a clinician reads them (compareFollowUps): a follow-up belongs to the
  /// patient until it is done or cancelled, not to the visit that ordered it.
  Stream<List<FollowUpActionOrder>> getOpenFollowUpsForPatientStream(String patientId);

  /// Open referrals to one discipline, oldest first — the caseload portal's
  /// queue.
  ///
  /// Hospital-wide, unlike the three streams above, because a queue is not
  /// about one patient. Filtered on the consultation's specialty *wire*
  /// value, which is why ConsultSpecialty gives the two disciplines stable
  /// lowercase ones and the dropdown is the only thing that writes them.
  Stream<List<ConsultationActionOrder>> getDisciplineReferralsStream(
      String specialtyWire);

  /// Physiotherapy sessions recorded across the hospital since [since].
  ///
  /// Hospital-wide and time-bounded rather than per-episode: this answers
  /// "what was done today", which is the handover question, and is what
  /// physio_sessions_today_idx exists to serve.
  Stream<List<PhysioSession>> getRecentPhysioSessionsStream(DateTime since);

  // MHPSS, open layer only. There is no narrative method here, and no model
  // that could carry one: the sealed note has its own table and its own
  // policy, and nothing in this interface reaches it.
  Stream<List<MhpssEpisode>> getMhpssEpisodesForPatientStream(String patientId);
  Stream<List<MhpssEpisode>> getOpenMhpssEpisodesStream();
  Future<String> addMhpssEpisode(MhpssEpisode episode);
  Future<void> updateMhpssEpisode(MhpssEpisode episode);
  Stream<List<MhpssSession>> getMhpssSessionsStream(String episodeId);
  Future<String> addMhpssSession(MhpssSession session);
  Stream<List<MhpssSafetyPlan>> getMhpssSafetyPlansStream(String episodeId);
  Future<String> addMhpssSafetyPlan(MhpssSafetyPlan plan);
  Future<void> updateMhpssSafetyPlan(MhpssSafetyPlan plan);

  /// Records a contact, and the narrative of it when there is one, in a
  /// single transaction. Returns the new contact's id.
  ///
  /// One call rather than two inserts: a narrative with no contact behind it,
  /// or a contact claiming a risk assessment whose note never landed, are
  /// both states the chart cannot render honestly.
  Future<String> recordMhpssContact({
    required MhpssSession contact,
    MhpssSessionNote? note,
  });

  /// Reads one sealed narrative, and records that it was read.
  ///
  /// Singular and awaited, never a stream. This is the only way the app
  /// reaches a note: going through the function is what makes the read
  /// loggable, and fetching many at once is deliberately not easy.
  ///
  /// Throws when the caller does not hold read_mhpss_note.
  Future<MhpssSessionNote> readMhpssNote(String noteId, {String context});

  /// The narrative of one contact, and records that it was read.
  ///
  /// What the chart actually calls: it holds the contact it just rendered a
  /// lock on, and never a note id — there is no listing path to those, which
  /// is the point.
  Future<MhpssSessionNote> readMhpssNoteForContact(String sessionId,
      {String context});

  // Group work, shared by both disciplines. Attendance is separate from the
  // session because the headcount is mandatory and the roster optional.
  Stream<List<TherapyGroupSession>> getTherapyGroupSessionsStream(
      TherapyDiscipline discipline, {DateTime? since});
  Future<String> addTherapyGroupSession(TherapyGroupSession session);
  Future<void> updateTherapyGroupSession(TherapyGroupSession session);
  Stream<List<TherapyGroupAttendance>> getTherapyGroupAttendanceStream(
      String groupSessionId);

  /// Names a patient on a group's roster and writes their own contact.
  ///
  /// One call, because a roster entry with no contact on the patient's chart
  /// and a contact citing a group nobody was in are both states the chart
  /// cannot render honestly. Idempotent: naming somebody twice while working
  /// down a list must not double their contact log.
  ///
  /// Returns the contact id, or null when there was no episode to hang one
  /// off — somebody can come to a class without a case file being open.
  Future<String?> addGroupAttendee({
    required String groupSessionId,
    required String patientId,
    String? episodeId,
    MhpssRiskLevel? riskLevel,
  });

  /// Sets an order's status. Throws a [StateError] carrying
  /// [kActionNotUpdatedMessage] when no order was changed - the caller may not
  /// update it, or it no longer exists - rather than returning as if it had.
  /// An imaging study is scheduled with [scheduledAt], when it is booked for,
  /// kept in its details.
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
    DateTime? scheduledAt,
  });

  // Medication Orders & MAR Architecture
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(
    String encounterId,
  );
  Future<List<MedicationOrder>> getMedicationOrdersForEncounterOnce(
    String encounterId,
  );
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(
    String patientId,
  );

  /// The orders with [ids], whatever their status: a stopped order that
  /// went home with the patient, which the live queue no longer holds.
  Future<List<MedicationOrder>> getMedicationOrdersByIds(List<String> ids);

  Future<String> createMedicationOrder(MedicationOrder order);
  Future<void> updateMedicationOrder(MedicationOrder order);

  /// Records one continuous-infusion event - start, titrate, bag change,
  /// pause, resume or stop - all or none of it:
  /// - checks the order (its id is [administration]'s) is a continuous
  ///   infusion that hasn't ended and is still in one of
  ///   [requiredCurrentStatuses] (empty = any), else throws [StateError];
  /// - counts the volume infused since the run began into
  ///   [MedicationInfusionState.totalVolumeInfusedMl]
  ///   ([MedicationInfusionState.totalVolumeAt]);
  /// - moves the order to [nextStatus] and [nextState], whose total and
  ///   runningSince it sets itself; [stop] also discontinues it at
  ///   [eventTime];
  /// - writes [administration] to the MAR and [actionLog] to the trail.
  /// [newBag] starts a new bag of [MedicationInfusionState.bagVolumeMl]
  /// (the first start and each bag change); any other event carries the
  /// bag forward.
  /// [pumpReadingMl] is a pump volume check: the volume the pump says has
  /// run in from the current bag. It overrides the estimate - the bag's
  /// latest postings take up the difference, and the MAR record notes the
  /// reading against the estimate (docs/fluid-therapy-design.md §6.2).
  /// Only the order's status, infusion state and stop fields change, so a
  /// stale in-memory order can't clobber anything else. Returns the MAR
  /// record id.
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
  });

  /// Records one step of a blood unit in one transaction
  /// (record_transfusion_event): [vitals], the MAR [administration] - a
  /// unit's start (which needs a second nurse as witness and the unit's
  /// number), completion or reaction - and the [observation], linked to the
  /// unit's start. [holdReason], with a reaction, puts the order on hold for
  /// a doctor to review. Throws [StateError] when the order is not an
  /// active blood order or the check is missing. Returns the MAR record's
  /// id, or the observation's when there is none.
  Future<String> recordTransfusionEvent({
    required String medicationOrderId,
    required TransfusionObservation observation,
    MedicationAdministrationRecord? administration,
    VitalEntry? vitals,
    String? holdReason,
  });

  /// Moves a lab request forward through collected, sent and received.
  ///
  /// Forward only: a specimen marked collected by mistake is not
  /// un-collected, because the tube is real and somebody drew it. Receiving
  /// is the laboratory's to record and needs enter_lab_results; drawing and
  /// sending need collect_specimen.
  Future<void> advanceLabSpecimen({
    required String labRequestId,
    required LabSpecimenStage to,
    String? notes,
  });

  /// Records that the bench has started running a received specimen
  /// (start_lab_run). It changes no status: the order is still on the bench,
  /// now with when its run began. Refused unless the specimen is received,
  /// not resulted, and not already running.
  Future<void> startLabRun({required String labRequestId});

  /// Rejects a laboratory specimen with a documented reason (e.g. hemolyzed,
  /// clotted, QNS, broken tube, mislabeled), notifying the ward that a redraw
  /// is needed.
  Future<void> rejectLabSpecimen({
    required String labRequestId,
    required String reason,
    String? notes,
  });

  /// Records laboratory critical value telephone call-back, recipient identity,
  /// read-back confirmation, and notes.
  Future<void> recordLabCriticalCallback({
    required String labRequestId,
    required String recipientName,
    required bool readBackConfirmed,
    String? notes,
  });

  /// Signs off a laboratory or imaging result as the signed-in clinician
  /// (review_result). A result already signed off stays as it was; one entered
  /// again since is signed off afresh. Throws when there is no result yet, or
  /// the caller may not place orders.
  ///
  /// A lab result whose latest entry holds a critical value is signed off
  /// only with [criticalResponse], what was done about it; it is refused
  /// without one. Signing it off also acknowledges the caller's own critical
  /// alerts for it.
  Future<void> reviewResult(String actionId, {String? criticalResponse});

  /// Each time a standing order on [encounterId] was carried out, for the
  /// Orders tab to work out when each is next due.
  Stream<List<StandingOrderCheck>> getStandingOrderChecksForEncounterStream(
    String encounterId,
  );

  /// Records that the standing order [actionId] was carried out now, by the
  /// signed-in user (record_standing_order_check). Throws when it is not a
  /// standing order in force, or the caller may neither carry out nursing
  /// care nor place orders.
  Future<void> recordStandingOrderCheck(String actionId, {String? note});

  /// Acknowledges [actionIds] as seen by the signed-in nurse
  /// (acknowledge_orders), putting a nursing instruction in force. Returns
  /// how many were acknowledged now; one already acknowledged stays as it
  /// was. Throws when the caller does not carry out nursing care.
  Future<int> acknowledgeOrders(List<String> actionIds);

  /// Everything recorded on [actionId] (action_events), oldest first.
  Future<List<ActionEvent>> getActionEvents(String actionId);

  /// Stops [actionId] with [reason] (discontinue_order), for whoever may
  /// place orders. Throws without a reason, or on an order already closed.
  Future<void> discontinueOrder(String actionId, String reason);

  /// Withdraws [actionId] - a lab, imaging study, procedure or consult with
  /// no result yet - with [reason] (cancel_order), for whoever may place
  /// orders. It is stored as cancelled, not discontinued. Throws without a
  /// reason, on another kind of order, or on one already closed or resulted.
  Future<void> cancelOrder(String actionId, String reason);

  /// Closes follow-up [actionId] as done (complete_follow_up), with an
  /// optional [note] of how, for clinicians and nurses. Throws on one already
  /// closed, or on an order that is not a follow-up.
  Future<void> completeFollowUp(String actionId, {String? note});

  /// Withdraws follow-up [actionId] with [reason] (cancel_follow_up), for
  /// whoever may place orders. Cancelled reads as withdrawn, not done.
  Future<void> cancelFollowUp(String actionId, String reason);

  /// Stops repeating lab series [seriesId] with [reason] (stop_lab_series),
  /// for whoever may place orders: its draws not yet taken are cancelled,
  /// those drawn go on. Returns how many were cancelled.
  Future<int> stopLabSeries(String seriesId, String reason);

  /// The hospital's ward round times (hospital_settings), for timing lab
  /// draws. The defaults - 06:00 and 18:00 - until an admin sets them.
  Future<LabRoundTimes> getLabRoundTimes();

  /// Sets the round times, for whoever configures the facility.
  Future<void> setLabRoundTimes(LabRoundTimes times);

  /// The hospital's time zone (hospital_settings.time_zone): the clock its
  /// days, and so expiry, are judged by (20261220200007).
  Future<String> getFacilityTimeZone();
  Future<void> setFacilityTimeZone(String timeZone);

  /// The facility's name (hospital_settings.facility_name, 20270101200000):
  /// what the title bar and every printout call the place. "Field
  /// Hospital" until whoever configures the facility names it.
  Future<String> getFacilityName();
  Future<void> setFacilityName(String name);

  /// Discontinues standing order [actionId] with [reason] and writes
  /// [replacement] into its plan, in one step (replace_order). Returns the
  /// replacement's id.
  Future<String> replaceOrder(String actionId, String reason, ClinicalAction replacement);

  /// Starts held orders [actionIds] (release_orders): each goes to the
  /// status it was written to start in. Returns how many were released.
  Future<int> releaseOrders(List<String> actionIds);

  /// Enters [order], given by voice or telephone ([mode]) by the doctor
  /// [orderedById] and read back, into the encounter's verbal-orders plan
  /// (enter_verbal_order), and asks that doctor to cosign it. For whoever
  /// carries out nursing care. Returns the order's id.
  Future<String> enterVerbalOrder({
    required String encounterId,
    required ClinicalAction order,
    required String mode,
    required String orderedById,
  });

  /// Cosigns verbal order [actionId] (cosign_order).
  /// Cosigns a verbal order: by the doctor who gave it, or by another
  /// cosigner with [reason] (cosign_order, 20261213200000).
  Future<void> cosignOrder(String actionId, {String? reason});

  /// The orders (not medications) of [encounterIds], for the ward list to
  /// count what waits on each patient. Empty ids, an empty list.
  Stream<List<ClinicalAction>> getActionsForEncountersStream(List<String> encounterIds);

  /// Each time a standing order on [encounterIds] was carried out.
  Stream<List<StandingOrderCheck>> getStandingOrderChecksForEncountersStream(
    List<String> encounterIds,
  );

  /// The structured values of [actionIds]' lab results, for results read
  /// away from their chart.
  Stream<List<LabResult>> getLabResultsForActionsStream(List<String> actionIds);

  /// Every transfusion observation of [patientId], across encounters - so a
  /// past reaction shows on later blood orders.
  Stream<List<TransfusionObservation>> getTransfusionObservationsForPatientStream(String patientId);
  /// Holds an active order, resumes a held one or stops either
  /// (set_medication_order_status, 20261216200000), for whoever may change
  /// medication orders; hold and stop need [reason]. The trail entry and the
  /// order's doses change with it: a stop cancels the doses to come, a
  /// resume marks those that fell due while it was held. [planId], when
  /// given, files the change under that plan. Throws when the order is no
  /// longer in the state the change was made from.
  Future<void> setMedicationOrderStatus(
    String orderId,
    MedicationOrderStatus to, {
    String? reason,
    String? planId,
  });

  /// A second person's badge and PIN, checked on this device without
  /// signing them in (attest_witness): an attestation for [orderId] and
  /// [purpose] ('medication' or 'transfusion'), good once for ten minutes,
  /// or why there is none. A wrong PIN counts toward their lockout, as at
  /// a badge sign-in.
  Future<WitnessCheckResult> attestWitness({
    required String orderId,
    required String purpose,
    required BadgeCredential credential,
    required String pin,
    String deviceId = '',
  });

  /// A new medication order, its doses and its trail entry in one step
  /// (prescribe_medication_order), on [planId]'s patient and encounter.
  /// Returns the order's id.
  Future<String> prescribeMedicationOrder(
    MedicationOrder order, {
    required String planId,
    List<DoseOccurrence> occurrences = const [],
    String? reason,
  });

  /// Ends [orderId]'s course when the database can see it has ended
  /// (complete_medication_course); true when it did, false when it is not
  /// over or no longer active.
  Future<bool> completeMedicationCourse(String orderId);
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
    String? planTitle,
  });

  /// Makes [plan] and applies every staged medication change to it, in the
  /// order staged, all of them or none (commit_medication_changes). The
  /// workspace used to make the plan empty and send each change on its own,
  /// so a refusal part-way left an empty or half-applied plan. Returns the
  /// plan's id.
  Future<String> commitMedicationChanges({
    required ClinicalPlan plan,
    required List<StagedMedicationChange> changes,
  });
  Stream<List<MedicationAdministrationRecord>>
  getMedicationAdministrationsForEncounterStream(String encounterId);
  Stream<List<MedicationAdministrationRecord>>
  getMedicationAdministrationsForPatientStream(String patientId);

  /// A ward's medication orders, doses given and scheduled doses, for every
  /// encounter in [encounterIds]: the ward's due-dose list.
  Stream<List<MedicationOrder>> getMedicationOrdersForEncountersStream(List<String> encounterIds);
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncountersStream(
      List<String> encounterIds);
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncountersStream(List<String> encounterIds);
  /// Charts one dose (record_medication_administration): the database takes
  /// patient, encounter and drug from the order and the giver from the
  /// session, refuses a closed order, a second dose for a slot, a future
  /// time, and a held order, PRN past its limits or allergy without what
  /// [overrides] says, and writes the slot's status and the override
  /// records. A retry with the same [requestId] returns the dose already
  /// charted. Throws [DoseChartingRefused], or AllergyConflictException.
  Future<String> recordMedicationAdministration(
    MedicationAdministrationRecord record, {
    MedicationDoseOverrides overrides = const MedicationDoseOverrides(),
    String? requestId,
  });
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncounterStream(
    String encounterId,
  );
  Future<void> saveDoseOccurrences(List<DoseOccurrence> occurrences);
  /// Corrects a charted dose (amend_medication_administration): to [to],
  /// with [reason], and [doseGiven] when the dose itself was wrong. For
  /// whoever charted it, or whoever may change medication orders; every
  /// correction is kept. Throws StateError when refused.
  Future<void> amendMedicationAdministration(
    String adminId, {
    required AdministrationStatus to,
    required String reason,
    String? doseGiven,
  });

  /// The corrections of [adminId], oldest first.
  Future<List<DoseAmendment>> getDoseAmendments(String adminId);

  /// How the patient is after PRN dose [adminId] (record_prn_reassessment):
  /// once, by whoever may give medication.
  Future<void> recordPrnReassessment(String adminId, String reassessment);
  Future<String> logMedicationOrderAction(MedicationOrderActionLog actionLog);
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsStream(
    String medicationOrderId,
  );

  /// What was done to any of [medicationOrderIds], newest first: one query
  /// for a chart's rows, where each row opened its own.
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForOrdersStream(
    List<String> medicationOrderIds,
  );

  /// What was done to medications under [planId] - started, held, stopped,
  /// changed - newest first. The one part of a plan's card the encounter's
  /// own lists do not hold: the log has a plan but no encounter.
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForPlanStream(
    String planId,
  );

  // Fluid Balance Records
  Stream<List<FluidRecord>> getFluidRecordsForEncounterStream(
    String encounterId,
  );
  Future<String> addFluidRecord(FluidRecord record);
  Future<void> updateFluidRecord(FluidRecord record);
  Future<void> deleteFluidRecord(String id);

  // ===========================================================================
  // Duty Roster: Shift -> Department -> Duty Role -> Staff
  //
  // The configuration tables (departments, duty roles, templates, shift types)
  // are streamed because they are small, shared and edited rarely; the roster
  // itself is streamed per date range so a reassignment reaches every screen
  // showing that day without a refresh.
  // ===========================================================================

  // --- Configuration ---
  Stream<List<Department>> getDepartmentsStream();
  Future<String> addDepartment(Department department);
  Future<void> updateDepartment(Department department);
  Future<void> archiveDepartment(String departmentId, {String? reason});

  Stream<List<ShiftType>> getShiftTypesStream();

  Stream<List<DutyRole>> getDutyRolesStream();
  Future<String> addDutyRole(DutyRole role);
  Future<void> updateDutyRole(DutyRole role);
  Future<void> archiveDutyRole(String dutyRoleId, {String? reason});

  /// Department staffing templates. Streamed whole: there are a few dozen rows
  /// at most, and every roster screen needs all of them to expand a template.
  Stream<List<DepartmentRole>> getDepartmentRolesStream();
  Future<String> addDepartmentRole(DepartmentRole template);
  Future<void> updateDepartmentRole(DepartmentRole template);
  Future<void> deleteDepartmentRole(String id);

  // --- Shifts ---
  Stream<List<DutyShift>> getShiftsStream({DateTime? from, DateTime? to});
  Future<DutyShift?> getShift(String shiftId);
  Future<String> addShift(DutyShift shift);
  Future<void> updateShift(DutyShift shift);
  Future<void> deleteShift(String shiftId);

  /// Moves a shift to a new [status]. Publishing is guarded in the database by
  /// publish_roster, so an unauthorized caller is refused there rather than
  /// merely hidden in the UI.
  Future<void> setShiftStatus(String shiftId, ShiftStatus status);

  // --- Shift composition ---
  Stream<List<ShiftDepartment>> getShiftDepartmentsStream(String shiftId);
  Future<String> addShiftDepartment(ShiftDepartment shiftDepartment);
  Future<void> updateShiftDepartment(ShiftDepartment shiftDepartment);
  Future<void> removeShiftDepartment(String shiftDepartmentId);

  Stream<List<ShiftAssignment>> getShiftAssignmentsStream(String shiftId);
  Future<String> addShiftAssignment(ShiftAssignment assignment);

  /// Updates one slot. [changeReason] rides along with the write so the
  /// database trigger can record *why* a published roster changed; it is never
  /// stored on the row itself.
  Future<void> updateShiftAssignment(
    ShiftAssignment assignment, {
    String? changeReason,
  });
  Future<void> deleteShiftAssignment(String assignmentId, {String? reason});

  /// Creates several slots at once — what expanding a department template does.
  Future<void> addShiftAssignments(List<ShiftAssignment> assignments);

  // --- Queries ---

  /// Assignments for one staff member, for the "My Duty" view.
  Stream<List<ShiftAssignment>> getAssignmentsForStaffStream(
    String staffId, {
    DateTime? from,
    DateTime? to,
  });

  /// Other duty this staff member already holds in an overlapping window.
  /// [excludeShiftId] omits the roster being edited.
  Future<List<StaffConflict>> findStaffConflicts({
    required String staffId,
    required DateTime startsAt,
    required DateTime endsAt,
    String? excludeShiftId,
  });

  /// Staff eligible for a duty role, filtered by the role's RBAC eligibility.
  Future<List<UserProfile>> getEligibleStaff(String dutyRoleId);

  /// Recorded staff changes, newest first. Pass [shiftId] or [assignmentId].
  Future<List<ShiftAssignmentHistoryEntry>> getAssignmentHistory({
    String? shiftId,
    String? assignmentId,
    int limit = 200,
  });

  // --- Mass Casualty Incident (MCI Mode) -----------------------------------
  Stream<MciIncident?> getLiveMciIncidentStream();
  Stream<List<MciIncident>> getAllMciIncidentsStream();
  Stream<List<ClinicalService>> getIncidentEncountersStream(String incidentId);
  Stream<List<MciEvent>> getMciEventsStream(String mciIncidentId);
  Future<String> addMciEvent({
    required String name,
    String incidentType = 'other',
    String? notes,
  });
  Future<String> declareMciIncident({
    required String name,
    String incidentType = 'other',
    String? notes,
    String? tagPrefix,
    List<Map<String, dynamic>>? events,
  });
  Future<void> standDownMciIncident(String incidentId);
  Future<MciIntakeResult> rapidIntake(MciIntakeDraft draft);

  /// Registers an unknown patient the one way both the ER form and MCI
  /// intake use: an MRN, an estimated date of birth, and an alias that is
  /// never issued twice ("Unknown 0154") as the name.
  Future<Patient> registerUnidentifiedPatient({
    required Gender gender,
    required int ageYears,
    String? description,
    String? reservedMrn,
  });

  /// Printed batches of pre-made MCI tags, newest first, with what is left.
  Future<List<MciTagBatch>> getMciTagBatches();

  /// The MRNs of [batchId]'s tags still available, for printing.
  Future<List<String>> getAvailableMciTags(String batchId);

  /// Reserves [count] MRNs as a new batch of tags (declare_mci).
  Future<String> generateMciTagBatch({required int count, required String label});

  /// Cancels unused tags, with why; a tag on a patient is refused.
  Future<int> cancelMciTags(List<String> mrns, {required String reason});

  /// The identity awaiting a second check for [patientId], if any.
  Future<PatientIdentityProposal?> getPendingIdentityProposal(String patientId);

  /// Whose [code] is: an MRN (a merged record's leads to its survivor), an
  /// alias or a casualty tag. Several when the code is ambiguous.
  Future<List<PatientCodeMatch>> findPatientsByCode(String code);

  /// The open pairs [patientId] is in: records that may be the same person.
  Future<List<IdentityCandidate>> getIdentityCandidates(String patientId);

  /// Looks again for [patientId]'s possible matches; returns how many are new.
  Future<int> findIdentityCandidates(String patientId);

  /// "Not the same person", with why; the pair is not raised again.
  Future<void> dismissIdentityCandidate(String candidateId, {required String note});

  /// The merge that closed [sourcePatientId], while it can still be undone.
  Future<PatientMerge?> getUndoableMerge(String sourcePatientId);

  /// Undoes a merge from its ledger (administrators only, with a reason).
  /// Returns how many rows went back and how many could not.
  Future<Map<String, dynamic>> unmergePatients(String mergeId, {required String reason});

  /// Says who an unknown patient is and how that is known; the patient then
  /// awaits a second person's check. Returns the proposal id.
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
  });

  /// A second person (merge_patient, not the proposer) confirms: the same
  /// record takes the name and keeps its MRN.
  Future<void> confirmPatientIdentity(String proposalId, {String? note});

  /// Rejects a proposal (or the proposer withdraws it); [disputed] leaves the
  /// patient's identity marked disputed.
  Future<void> rejectPatientIdentity(String proposalId, {required String reason, bool disputed = false});
  Stream<List<TriageEvent>> getTriageEventsStream(String encounterId);
  Future<void> retriageEncounter({
    required String encounterId,
    required ErTriageLevel newLevel,
    String? reason,
  });
  /// Moves everything recorded on [sourcePatientId] to [targetPatientId] and
  /// closes the source (merge_patients: merge_patient only, [reason]
  /// required; the source MRN stays findable on the survivor).
  Future<Map<String, dynamic>> mergePatients({
    required String sourcePatientId,
    required String targetPatientId,
    required String reason,
  });
  Future<Map<String, dynamic>> enrollEncounterInMci({
    required String encounterId,
    String? incidentId,
    String? tag,
  });
}

class MockDatabaseService implements DatabaseService {
  @override
  String? get labCatalogFallbackReason => null;

  @override
  String? get imagingCatalogFallbackReason => null;

  final RxList<ImagingStudy> _imagingCatalog =
      <ImagingStudy>[...BuiltInImagingCatalog.standard].obs;

  final RxList<Patient> _patients = <Patient>[].obs;
  final RxList<ClinicalService> _encounters = <ClinicalService>[].obs;
  final RxList<ClinicalEntry> _clinicalEntries = <ClinicalEntry>[].obs;
  final RxList<SmartPhrase> _smartPhrases =
      <SmartPhrase>[...SmartPhraseCatalog.defaults].obs;
  final RxList<ClinicalPlanTemplate> _clinicalPlanTemplates =
      <ClinicalPlanTemplate>[].obs;
  final RxList<VitalEntry> _vitals = <VitalEntry>[].obs;
  final RxList<SurgeryActionOrder> _surgicalRecords =
      <SurgeryActionOrder>[].obs;
  final RxList<SurgicalProcedure> _surgicalProcedures =
      <SurgicalProcedure>[].obs;
  final RxList<Ward> _wards = <Ward>[].obs;
  final RxList<OperationTheater> _operationTheaters = <OperationTheater>[].obs;
  final RxList<OutpatientClinic> _outpatientClinics = <OutpatientClinic>[].obs;
  final RxList<ClinicalModuleRecord> _clinicalModules =
      <ClinicalModuleRecord>[].obs;
  final RxList<ServiceLine> _serviceLines = <ServiceLine>[].obs;
  final RxList<ErRoom> _erRooms = <ErRoom>[].obs;
  final RxList<ErRoomMove> _erRoomMoves = <ErRoomMove>[].obs;
  final RxList<BedMove> _bedMoves = <BedMove>[].obs;
  final RxList<WardHandover> _wardHandovers = <WardHandover>[].obs;
  final RxList<Pregnancy> _pregnancies = <Pregnancy>[].obs;
  final RxList<LabourRecord> _labourRecords = <LabourRecord>[].obs;
  final RxList<PartographObservation> _partographObservations = <PartographObservation>[].obs;
  final RxList<Delivery> _deliveries = <Delivery>[].obs;
  final RxList<Newborn> _newborns = <Newborn>[].obs;
  final RxList<AntenatalVisit> _antenatalVisits = <AntenatalVisit>[].obs;
  final RxList<Immunisation> _immunisations = <Immunisation>[].obs;
  final RxList<FluidProduct> _fluidProducts = <FluidProduct>[].obs;
  final RxList<ClinicalNoteTypeDefinition> _noteTypes =
      ClinicalNoteTypeDefinition.seeded().obs;
  final RxList<CheckpointForm> _checkpointForms = <CheckpointForm>[].obs;
  final RxList<CheckpointFormResponse> _checkpointResponses =
      <CheckpointFormResponse>[].obs;
  final RxList<DrugProduct> _drugProducts = <DrugProduct>[].obs;
  final RxList<Drug> _drugs = <Drug>[].obs;
  final RxList<Allergen> _allergens = <Allergen>[...kAllergenSeed].obs;
  final RxList<PresentingComplaint> _presentingComplaints =
      <PresentingComplaint>[...kPresentingComplaintSeed].obs;
  final RxList<ComplaintModuleLink> _complaintModuleLinks =
      <ComplaintModuleLink>[...kComplaintModuleLinkSeed].obs;
  final RxList<AllergenCrossReactivity> _allergenCrossRules =
      <AllergenCrossReactivity>[...kCrossReactivitySeed].obs;
  // (drug product id, allergen code), one per tag.
  final RxList<(String, String)> _drugProductAllergens = <(String, String)>[].obs;
  final RxList<(String, String)> _drugAllergens = <(String, String)>[].obs;
  final RxList<PatientAllergy> _patientAllergies = <PatientAllergy>[].obs;
  final RxList<DispenseEvent> _dispenseEvents = <DispenseEvent>[].obs;
  final RxList<StockItem> _stockItems = <StockItem>[].obs;
  final RxList<StockMovement> _stockMovements = <StockMovement>[].obs;
  final RxList<StockRequisition> _stockRequisitions = <StockRequisition>[].obs;
  final RxList<StockRequisitionLine> _stockRequisitionLines = <StockRequisitionLine>[].obs;
  final RxList<LabActionOrder> _labRequests = <LabActionOrder>[].obs;
  final RxList<LabTest> _labCatalog = <LabTest>[].obs;
  final RxList<LabResult> _labResults = <LabResult>[].obs;
  final RxList<RadiologyActionOrder> _radiologyRequests =
      <RadiologyActionOrder>[].obs;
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
  final RxList<TransfusionObservation> _transfusionObservations = <TransfusionObservation>[].obs;
  final RxList<WhoSurgicalChecklist> _whoChecklists =
      <WhoSurgicalChecklist>[].obs;
  final RxList<SurgicalAnesthesiaRecord> _anesthesiaRecords =
      <SurgicalAnesthesiaRecord>[].obs;
  final RxList<PerioperativeNurseRecord> _nurseRecords =
      <PerioperativeNurseRecord>[].obs;
  final RxList<TriageEvent> _triageEvents = <TriageEvent>[].obs;
  final RxList<PacuRecoveryRecord> _pacuRecords = <PacuRecoveryRecord>[].obs;

  MockDatabaseService() {
    _initializeMockData();
  }

  void _initializeMockData() {
    // The fluid formulary, seeded as 20260911180000 seeds fluid_products.
    _fluidProducts.assignAll([
      for (var i = 0; i < FluidFormulary.builtIn.length; i++)
        FluidFormulary.builtIn[i].copyWith(id: 'fp_${i + 1}', createdAt: DateTime(2026, 1, 1)),
    ]);

    // A few rows of the drug formulary seeded by 20260911234000.
    _drugProducts.assignAll([
      DrugProduct(id: 'dp_1', genericName: 'Ceftriaxone', form: DrugForm.injection, strength: '1 g',
          doseUnit: 'g', routes: const ['IV', 'IM'], dispensingUnit: 'vial', storage: DrugStorage.room,
          sortOrder: 10, createdAt: DateTime(2026, 1, 1)),
      DrugProduct(id: 'dp_2', genericName: 'Paracetamol', form: DrugForm.tablet, strength: '500 mg',
          doseUnit: 'mg', routes: const ['PO'], dispensingUnit: 'tablet', storage: DrugStorage.room,
          maxDailyDose: 4000, sortOrder: 200, createdAt: DateTime(2026, 1, 1)),
      DrugProduct(id: 'dp_3', genericName: 'Paracetamol', form: DrugForm.infusion, strength: '1 g/100 mL',
          doseUnit: 'g', routes: const ['IV'], dispensingUnit: 'bottle', storage: DrugStorage.room,
          maxDailyDose: 4, sortOrder: 210, createdAt: DateTime(2026, 1, 1)),
      DrugProduct(id: 'dp_4', genericName: 'Morphine', form: DrugForm.injection, strength: '10 mg/mL (1 mL)',
          doseUnit: 'mg', routes: const ['IV', 'IM', 'SC'], dispensingUnit: 'ampoule',
          isControlled: true, isHighAlert: true, storage: DrugStorage.locked,
          sortOrder: 250, createdAt: DateTime(2026, 1, 1)),
      DrugProduct(id: 'dp_5', genericName: 'Tranexamic acid', form: DrugForm.injection,
          strength: '100 mg/mL (10 mL)', doseUnit: 'g', routes: const ['IV'], dispensingUnit: 'ampoule',
          storage: DrugStorage.room, sortOrder: 500, createdAt: DateTime(2026, 1, 1)),
    ]);
    // A drug for each generic name, as 20261112100000 backfills them, its
    // ceiling from its first product that has one.
    for (final p in [..._drugProducts]..sort((a, b) => (a.maxDailyDose == null ? 1 : 0) - (b.maxDailyDose == null ? 1 : 0))) {
      if (_drugs.any((d) => d.key == p.drugKey)) continue;
      _drugs.add(Drug(
        id: 'drug_${p.drugKey.replaceAll(' ', '_')}',
        name: p.genericName.trim(),
        therapeuticClass: p.therapeuticClass,
        maxDailyDose: p.maxDailyDose,
        maxDailyDoseUnit: p.maxDailyDose == null ? null : p.doseUnit,
        createdAt: DateTime(2026, 1, 1),
      ));
    }
    _drugProducts.assignAll([
      for (final p in _drugProducts) p.copyWith(drugId: _drugs.firstWhere((d) => d.key == p.drugKey).id),
    ]);
    // Tagged as 20260927200000 tagged them by generic name, and as
    // 20261113100000 moved those tags onto the drug: every form has them.
    _drugAllergens.assignAll([
      for (final d in _drugs)
        for (final code in kFormularyAllergenSeed[d.key] ?? const <String>[]) (d.id, code),
    ]);

    _labCatalog.assignAll([
      const LabTest(
        id: 'lt_cbc',
        code: 'CBC',
        name: 'Complete Blood Count (CBC)',
        category: 'Hematology',
        subcategory: 'CBC',
        specimenType: 'EDTA Whole Blood',
        isActive: true,
        processingLocation: LabProcessingType.inHouse,
        isPanel: true,
        sortOrder: 10,
        components: [
          LabTestComponent(
            id: 'cmp_hb',
            labTestId: 'lt_cbc',
            code: 'hb',
            name: 'Hemoglobin (Hb)',
            unit: 'g/dL',
            refRangeLow: 12.0,
            refRangeHigh: 17.5,
            refMaleLow: 13.5,
            refMaleHigh: 17.5,
            refFemaleLow: 12.0,
            refFemaleHigh: 15.5,
            criticalLow: 7.0,
            criticalHigh: 20.0,
            sortOrder: 1,
          ),
          LabTestComponent(
            id: 'cmp_wbc',
            labTestId: 'lt_cbc',
            code: 'wbc',
            name: 'White Blood Cells (WBC)',
            unit: '10³/µL',
            refRangeLow: 4.5,
            refRangeHigh: 11.0,
            criticalLow: 2.0,
            criticalHigh: 30.0,
            sortOrder: 2,
          ),
          LabTestComponent(
            id: 'cmp_rbc',
            labTestId: 'lt_cbc',
            code: 'rbc',
            name: 'Red Blood Cells (RBC)',
            unit: '10⁶/µL',
            refRangeLow: 4.2,
            refRangeHigh: 5.9,
            sortOrder: 3,
          ),
          LabTestComponent(
            id: 'cmp_hct',
            labTestId: 'lt_cbc',
            code: 'hct',
            name: 'Hematocrit (Hct)',
            unit: '%',
            refRangeLow: 37.0,
            refRangeHigh: 52.0,
            criticalLow: 20.0,
            criticalHigh: 60.0,
            sortOrder: 4,
          ),
          LabTestComponent(
            id: 'cmp_plt',
            labTestId: 'lt_cbc',
            code: 'plt',
            name: 'Platelets (PLT)',
            unit: '10³/µL',
            refRangeLow: 150.0,
            refRangeHigh: 450.0,
            criticalLow: 50.0,
            criticalHigh: 1000.0,
            sortOrder: 5,
          ),
        ],
      ),
      const LabTest(
        id: 'lt_lytes',
        code: 'LYTES',
        name: 'Electrolytes Panel',
        category: 'Electrolytes',
        subcategory: 'Electrolytes',
        specimenType: 'Serum / Plasma',
        isActive: true,
        processingLocation: LabProcessingType.inHouse,
        isPanel: true,
        sortOrder: 20,
        components: [
          LabTestComponent(
            id: 'cmp_na',
            labTestId: 'lt_lytes',
            code: 'na',
            name: 'Sodium (Na+)',
            unit: 'mmol/L',
            refRangeLow: 135.0,
            refRangeHigh: 145.0,
            criticalLow: 120.0,
            criticalHigh: 160.0,
            sortOrder: 1,
          ),
          LabTestComponent(
            id: 'cmp_k',
            labTestId: 'lt_lytes',
            code: 'k',
            name: 'Potassium (K+)',
            unit: 'mmol/L',
            refRangeLow: 3.5,
            refRangeHigh: 5.0,
            criticalLow: 2.8,
            criticalHigh: 6.2,
            decimalPlaces: 2,
            sortOrder: 2,
          ),
        ],
      ),
      const LabTest(
        id: 'lt_bcx',
        code: 'BCX_EXT',
        name: 'Blood Culture & Sensitivity (Send-Out)',
        category: 'Microbiology',
        subcategory: 'Bacteriology',
        specimenType: 'Blood Culture Bottles',
        isActive: true,
        processingLocation: LabProcessingType.sendOut,
        sendOutFacility: 'Regional reference laboratory',
        turnaroundHours: 72,
        sortOrder: 30,
      ),
    ]);

    final now = DateTime.now();

    // Generate initial Wards
    _wards.addAll([
      Ward(
        id: 'ward_1',
        name: 'Male Medical Ward',
        code: 'MMW',
        capacity: 20,
        isActive: true,
        createdAt: now.subtract(const Duration(days: 10)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_ward_1',
            timestamp: now.subtract(const Duration(days: 10)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
      ),
      Ward(
        id: 'ward_2',
        name: 'Female Surgical Ward',
        code: 'FSW',
        capacity: 15,
        isActive: true,
        createdAt: now.subtract(const Duration(days: 9)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_ward_2',
            timestamp: now.subtract(const Duration(days: 9)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
      ),
      Ward(
        id: 'ward_3',
        name: 'Pediatric ICU',
        code: 'PICU',
        capacity: 5,
        isActive: true,
        createdAt: now.subtract(const Duration(days: 8)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_ward_3',
            timestamp: now.subtract(const Duration(days: 8)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
      ),
    ]);

    // Generate initial Operation Theaters
    _operationTheaters.addAll([
      OperationTheater(
        id: 'ot_1',
        name: 'Operation Theater 1',
        code: 'OT-1',
        isActive: true,
        createdAt: now.subtract(const Duration(days: 10)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_ot_1',
            timestamp: now.subtract(const Duration(days: 10)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
      ),
      OperationTheater(
        id: 'ot_2',
        name: 'Operation Theater 2',
        code: 'OT-2',
        isActive: true,
        createdAt: now.subtract(const Duration(days: 9)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_ot_2',
            timestamp: now.subtract(const Duration(days: 9)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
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
        isActive: true,
        createdAt: now.subtract(const Duration(days: 10)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_clinic_1',
            timestamp: now.subtract(const Duration(days: 10)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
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
        isActive: true,
        createdAt: now.subtract(const Duration(days: 9)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_clinic_2',
            timestamp: now.subtract(const Duration(days: 9)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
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
        isActive: true,
        createdAt: now.subtract(const Duration(days: 8)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_clinic_3',
            timestamp: now.subtract(const Duration(days: 8)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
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
        isActive: true,
        createdAt: now.subtract(const Duration(days: 7)),
        history: [
          MasterDataAuditEvent(
            eventId: 'audit_clinic_4',
            timestamp: now.subtract(const Duration(days: 7)),
            userId: 'usr_admin',
            userName: 'System Administrator',
            action: 'create',
            reason: 'Initial setup',
          ),
        ],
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
        recordedById: 'Nurse Clara Barton',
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
        recordedById: 'Dr. Emily Watson',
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
        recordedById: 'Triage Nurse',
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
        createdBy: 'Nurse Clara Barton',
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
        createdBy: 'Nurse Alice',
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
        createdBy: 'Nurse Clara Barton',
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
        createdBy: 'Nurse Alice',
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
        reportSummary:
            'Clear lung fields. No acute cardiopulmonary abnormality.',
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
    final newId = patient.id.isNotEmpty
        ? patient.id
        : 'pat_${DateTime.now().millisecondsSinceEpoch}';
    final authService =
        Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;
    final effectiveCreatedBy =
        patient.createdBy ?? authService?.currentUser?.uid ?? 'mock_user_id';
    // A new patient's allergy status is the database's, whatever was sent;
    // allergy text becomes unverified rows (patients_allergy_text_compat).
    final patientWithId = Patient.fromMap({
      ...patient.copyWith(id: newId, createdBy: effectiveCreatedBy).toMap(),
      'allergyStatus': PatientAllergyStatus.unknown.name,
      'allergyHighRisk': false,
      'allergyReviewedAt': null,
      'allergyReviewedById': null,
      'allergyReviewedByName': null,
    }, docId: newId);
    _patients.insert(0, patientWithId);
    _importAllergyText(newId, patient.allergies);
    _refreshAllergySummary(newId);
    _patients.refresh();
    return newId;
  }

  @override
  Future<void> updatePatient(Patient patient) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _patients.indexWhere((p) => p.id == patient.id);
    if (idx != -1) {
      final before = _patients[idx];
      // The allergy status fields are the database's to keep
      // (patients_allergy_fields_guard).
      _patients[idx] = Patient.fromMap({
        ...patient.copyWith(updatedAt: DateTime.now()).toMap(),
        'allergyStatus': before.allergyStatus.name,
        'allergyHighRisk': before.allergyHighRisk,
        'allergyReviewedAt': before.allergyReviewedAt?.toUtc().toIso8601String(),
        'allergyReviewedById': before.allergyReviewedById,
        'allergyReviewedByName': before.allergyReviewedByName,
      }, docId: patient.id);
      if (patient.allergies != before.allergies) {
        _importAllergyText(patient.id, patient.allergies);
        _refreshAllergySummary(patient.id);
      }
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
    final newId = encounter.id.isNotEmpty
        ? encounter.id
        : 'enc_${DateTime.now().millisecondsSinceEpoch}';
    // As encounters_guard_attending: whoever opened it is its attending.
    final opener = encounter.createdBy ??
        (Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.uid : null);
    // As encounters_take_visit_id and guard_visit_id_owner (20261222200002).
    var visitId = encounter.visitId?.trim();
    if ((visitId == null || visitId.isEmpty) && _mockUserId != null) {
      visitId = _nextVisitId(encounter.timestamp);
    }
    if (visitId != null && visitId.isNotEmpty) {
      _requireVisitIdIsTheirs(visitId, encounter.patientId);
    }
    encounter = _takeBed(encounter);
    final encounterWithId = ClinicalService.fromMap({
      ...encounter.toMap(),
      // The database's own (encounters_keep_er_milestones).
      'seenAt': null,
      'seenBy': null,
      'seenByName': null,
      'triagedAt': encounter.triageLevel == null ? null : DateTime.now().toUtc().toIso8601String(),
    }, docId: newId).copyWith(
      attendingId: encounter.attendingId ?? opener,
      visitId: visitId,
      moduleReasons: encounter.moduleReasons,
    );
    _encounters.insert(0, encounterWithId);
    // As release_orders_on_walk_in (20261223200002): a visit created already
    // arrived starts what was ordered for the patient's next visit.
    if (_mockUserId != null &&
        encounterWithId.type == ServiceType.opd &&
        {OpdVisitState.waiting, OpdVisitState.ready, OpdVisitState.inConsultation}
            .contains(encounterWithId.opdState)) {
      _releaseHeldOnArrival(encounterWithId, DateTime.now());
    }

    // Trigger update on patient updatedAt
    final patIdx = _patients.indexWhere((p) => p.id == encounter.patientId);
    if (patIdx != -1) {
      _patients[patIdx] = _patients[patIdx].copyWith(updatedAt: DateTime.now());
      _patients.refresh();
    }
    _encounters.refresh();

    return newId;
  }

  /// next_visit_id: the day's next number, past any already used.
  String _nextVisitId(DateTime at) {
    final prefix = '${at.day.toString().padLeft(2, '0')}.'
        '${at.month.toString().padLeft(2, '0')}.'
        '${(at.year % 100).toString().padLeft(2, '0')}.';
    var used = 0;
    for (final e in _encounters) {
      final id = e.visitId;
      if (id == null || !id.startsWith(prefix)) continue;
      final n = int.tryParse(id.substring(prefix.length).replaceAll(RegExp(r'\D'), ''));
      if (n != null && n > used) used = n;
    }
    return '$prefix${(used + 1).toString().padLeft(3, '0')}';
  }

  void _requireVisitIdIsTheirs(String visitId, String patientId) {
    if (_encounters.any((e) => e.visitId == visitId && e.patientId != patientId)) {
      throw StateError("Visit ID $visitId is already another patient's.");
    }
  }

  @override
  Future<String> startErVisit({
    required ClinicalService visit,
    VitalEntry? vitals,
    AnthropometricMeasurement? measurement,
    bool secondVisit = false,
    List<EncounterComplaint> complaints = const [],
    List<ClinicalModule> complaintModules = const [],
  }) async {
    // As start_er_visit (20261222200002, 20261231200000).
    _requireCan('create_encounter', 'register an ER visit');
    if (visit.timestamp.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      throw StateError('The arrival time is in the future.');
    }
    if (!secondVisit) {
      final open = _encounters.firstWhereOrNull(
          (e) => e.patientId == visit.patientId && e.type == ServiceType.er && e.isOpen);
      if (open != null) throw OpenErVisitExists(open.id);
    }
    if (vitals != null) _requireCan('record_vitals', 'record vitals');
    if (measurement != null) _requireCan('record_anthropometrics', 'record measurements');
    final id = await addEncounter(visit.copyWith(type: ServiceType.er, createdBy: visit.createdBy ?? _mockUserId));
    if (vitals != null) {
      await addVitalEntry(vitals.copyWith(encounterId: id, patientId: visit.patientId, timestamp: visit.timestamp));
    }
    if (measurement != null) {
      await addAnthropometricMeasurement(measurement.copyWith(
          encounterId: id, patientId: visit.patientId, timestamp: visit.timestamp));
    }
    if (complaints.isNotEmpty) _writeEncounterComplaints(id, complaints, complaintModules);
    return id;
  }

  /// A visit's complaints, by encounter id, as encounter_complaints keeps them.
  final RxMap<String, List<EncounterComplaint>> _encounterComplaints =
      <String, List<EncounterComplaint>>{}.obs;

  @override
  Stream<List<EncounterComplaint>> getEncounterComplaintsStream(String encounterId) async* {
    yield _encounterComplaints[encounterId] ?? const [];
    await for (final _ in _encounterComplaints.stream) {
      yield _encounterComplaints[encounterId] ?? const [];
    }
  }

  @override
  Future<String?> setEncounterComplaints(
    String encounterId,
    List<EncounterComplaint> complaints, {
    List<ClinicalModule> addModules = const [],
  }) async {
    // As set_encounter_complaints (20261231300000).
    _requireCan('edit_encounter', "correct a visit's complaints");
    final enc = _encounters.firstWhereOrNull((e) => e.id == encounterId);
    if (enc == null) throw StateError('That visit was not found.');
    if (!enc.isOpen) {
      throw StateError('This visit is closed, so its complaints are no longer changed.');
    }
    _writeEncounterComplaints(
      encounterId,
      complaints,
      [
        for (final m in addModules)
          if (enc.moduleSources[m.wire] != ModuleSource.removed) m,
      ],
    );
    return _encounters.firstWhere((e) => e.id == encounterId).chiefComplaint;
  }

  /// As _write_encounter_complaints and _add_complaint_modules
  /// (20261231200000): unknown codes kept as their detail, repeats once, the
  /// line composed, and only the asked modules a complaint adds and the
  /// patient can have put on the chart.
  void _writeEncounterComplaints(
    String encounterId,
    List<EncounterComplaint> complaints,
    List<ClinicalModule> asked,
  ) {
    final catalog = PresentingComplaintCatalog(
      complaints: _presentingComplaints,
      links: _complaintModuleLinks,
    );
    final kept = <EncounterComplaint>[];
    for (final c in complaints) {
      final known = c.code != null && catalog.byCode(c.code!) != null;
      if (known) {
        if (kept.any((k) => k.code == c.code)) continue;
        kept.add(c);
      } else if (c.detail != null) {
        kept.add(EncounterComplaint(detail: c.detail));
      }
    }
    _encounterComplaints[encounterId] = kept;
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) return;
    final enc = _encounters[idx];
    final patient = _patients.firstWhereOrNull((p) => p.id == enc.patientId);
    final adds = catalog
        .modulesFor(kept.map((c) => c.code).whereType<String>(), service: enc.type, patient: patient)
        .attach
        .where(asked.contains)
        .where((m) => !(enc.modules ?? const []).contains(m))
        .toList();
    _encounters[idx] = enc.copyWith(
      chiefComplaint: EncounterComplaint.summaryLine(kept, catalog),
      modules: [...?enc.modules, ...adds],
      moduleSources: {
        ...enc.moduleSources,
        for (final m in adds) m.wire: ModuleSource.complaint,
      },
    );
    _encounters.refresh();
  }

  @override
  Future<void> setEncounterAttending(String encounterId, String attendingId) async {
    await Future.delayed(const Duration(milliseconds: 120));
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Encounter $encounterId was not found.');
    if (attendingId.trim().isEmpty) {
      throw StateError('An encounter always has an attending; choose who takes it over.');
    }
    _encounters[idx] = _encounters[idx].copyWith(attendingId: attendingId);
    _encounters.refresh();
  }

  @override
  Future<OpdVisitState> setOpdVisitState(
    String encounterId,
    OpdVisitState state, {
    String? reason,
    String? room,
    OpdVisitState? expected,
  }) async {
    // Mirrors set_opd_visit_state (20261223200000).
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Visit $encounterId was not found.');
    final enc = _encounters[idx];
    if (enc.type != ServiceType.opd) {
      throw StateError('Only an outpatient visit is checked in, called or marked a no-show.');
    }
    final from = enc.opdState;
    _refuseStaleOpdState(from, expected);
    if (from == OpdVisitState.done) {
      throw StateError('This visit has been signed off; reopen it before changing it.');
    }
    final now = DateTime.now();
    final roomName = room?.trim().isEmpty ?? true ? null : room!.trim();
    final arriving = from == OpdVisitState.booked || from == OpdVisitState.noShow;
    // A booked patient at the desk is checked in by whichever step comes first.
    final base = arriving &&
            {OpdVisitState.waiting, OpdVisitState.ready, OpdVisitState.inConsultation}
                .contains(state)
        ? enc.copyWith(
            isAdmissionScheduled: false,
            isNoShow: false,
            admissionDateTime: enc.admissionDateTime ?? enc.timestamp,
            timestamp: now,
          )
        : enc;
    final ClinicalService next;
    switch (state) {
      case OpdVisitState.waiting:
        if (arriving) {
          next = base;
        } else if (from == OpdVisitState.ready) {
          next = enc.copyWith(clearReady: true);
        } else if (from == OpdVisitState.inConsultation) {
          next = enc.copyWith(clearConsultStartedAt: true);
        } else {
          throw StateError('A visit that is ${from.wire} cannot be put in the queue.');
        }
      case OpdVisitState.ready:
        if (arriving || from == OpdVisitState.waiting) {
          next = ClinicalService.fromMap(
            {...base.toMap(), 'readyAt': now.toUtc().toIso8601String(), 'opdRoom': roomName},
            docId: base.id,
          );
        } else if (from == OpdVisitState.ready) {
          next = ClinicalService.fromMap(
            {...enc.toMap(), 'opdRoom': roomName},
            docId: enc.id,
          );
        } else {
          throw StateError('A visit that is ${from.wire} cannot be marked ready.');
        }
      case OpdVisitState.inConsultation:
        if (arriving || from == OpdVisitState.waiting || from == OpdVisitState.ready) {
          // As set_opd_visit_state (20261223200003): the clinician who calls
          // the patient in takes the visit when no clinician has it. The
          // mock knows nobody's role but the caller's, so it takes a visit
          // with no attending or still with whoever opened it.
          final caller = _mockUserId;
          final takes = caller != null &&
              _mockCan('create_clinical_plan') &&
              enc.attendingId != caller &&
              (enc.attendingId == null || enc.attendingId == enc.createdBy);
          next = base.copyWith(
            consultStartedAt: now,
            attendingId: takes ? caller : null,
          );
        } else {
          throw StateError('A visit that is ${from.wire} cannot be called in.');
        }
      case OpdVisitState.noShow:
        if (from != OpdVisitState.booked) {
          throw StateError('Only a booked visit is a no-show; this one is ${from.wire}.');
        }
        next = enc.copyWith(isNoShow: true, noShowAt: now);
      case OpdVisitState.cancelled:
        if (reason == null || reason.trim().isEmpty) {
          throw StateError('Say why the visit is cancelled.');
        }
        if (!{
          OpdVisitState.booked,
          OpdVisitState.noShow,
          OpdVisitState.waiting,
          OpdVisitState.ready,
          OpdVisitState.inConsultation,
        }.contains(from)) {
          throw StateError('A visit that is ${from.wire} cannot be cancelled.');
        }
        // Opened in error: only while nothing clinical is on it.
        if (from == OpdVisitState.inConsultation &&
            (_clinicalActions.any((a) =>
                    a.encounterId == encounterId &&
                    !{'cancelled', 'discontinued'}.contains(a.status.toLowerCase())) ||
                _clinicalEntries.any((e) =>
                    e.encounterId == encounterId && e.status == ClinicalNoteStatus.signed) ||
                _diagnoses.any((d) => d.encounterId == encounterId))) {
          throw StateError(
              'This visit has orders, a signed note or a diagnosis on it; sign it off instead.');
        }
        next = enc.copyWith(
          cancelledAt: now,
          cancelReason: reason.trim(),
          isNoShow: false,
        );
      case OpdVisitState.booked:
      case OpdVisitState.done:
        throw StateError('Unknown visit state ${state.wire}.');
    }
    _encounters[idx] = next;
    _encounters.refresh();
    // As release_orders_on_arrival and cancel_orders_held_for_arrival
    // (20261127100000): what was held for this visit starts as it arrives,
    // and goes when it is cancelled.
    final arrived = arriving &&
        {OpdVisitState.waiting, OpdVisitState.ready, OpdVisitState.inConsultation}.contains(state);
    if (arrived) {
      _releaseHeldOnArrival(next, now);
    } else if (state == OpdVisitState.cancelled) {
      for (var i = 0; i < _clinicalActions.length; i++) {
        final a = _clinicalActions[i];
        if (a.encounterId != encounterId || !a.isHeld || a.releaseOn != 'arrival') continue;
        _clinicalActions[i] = parseClinicalActionFromMap({
          ...a.toMap(),
          ...a.carriedDetails,
          'status': 'cancelled',
          'discontinueReason': 'Visit cancelled: ${reason?.trim() ?? ''}',
        });
      }
      _clinicalActions.refresh();
    }
    return next.opdState;
  }

  /// As release_orders_on_arrival (20261223200001): the orders held for
  /// [visit]'s arrival start, with those held for the patient's other
  /// booked or missed visit at the same clinic due by today, which move to
  /// it.
  void _releaseHeldOnArrival(ClinicalService visit, DateTime now) {
    final endOfToday = DateTime(now.year, now.month, now.day + 1);
    final from = {
      for (final o in _encounters)
        if (o.id != visit.id &&
            o.patientId == visit.patientId &&
            o.type == ServiceType.opd &&
            o.clinicId == visit.clinicId &&
            (o.opdState == OpdVisitState.booked || o.opdState == OpdVisitState.noShow) &&
            o.timestamp.isBefore(endOfToday))
          o.id,
    };
    var changed = false;
    for (var i = 0; i < _clinicalActions.length; i++) {
      final a = _clinicalActions[i];
      if (!a.isHeld || a.releaseOn != 'arrival') continue;
      if (a.encounterId != visit.id && !from.contains(a.encounterId)) continue;
      _clinicalActions[i] = parseClinicalActionFromMap({
        ...a.toMap(),
        ...a.carriedDetails,
        'encounterId': visit.id,
        'status': a.releaseStatus ?? 'requested',
        'releasedAt': now.toUtc().toIso8601String(),
      });
      changed = true;
    }
    if (changed) _clinicalActions.refresh();
  }

  @override
  Future<Map<String, String>> getOpdVisitReasons(List<String> encounterIds) async {
    // As opd_visit_reasons.
    final wanted = encounterIds.toSet();
    final List<ClinicalEntry> entries = _clinicalEntries
        .where((e) =>
            wanted.contains(e.encounterId) &&
            e.type == ClinicalEntryType.initialAssessment &&
            // 20261223200004: a withdrawn complaint is not the reason.
            e.status != ClinicalNoteStatus.enteredInError)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final reasons = <String, String>{};
    for (final e in entries) {
      final reason = e.initialAssessment?.chiefComplaint.trim() ?? '';
      if (reason.isNotEmpty) reasons.putIfAbsent(e.encounterId, () => reason);
    }
    return reasons;
  }

  @override
  Future<void> setOpdPriority(String encounterId, OpdPriority? priority) async {
    // As set_opd_priority (20261223200005).
    _requireCan('edit_encounter', 'change a visit');
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Visit $encounterId was not found.');
    final enc = _encounters[idx];
    if (enc.type != ServiceType.opd) {
      throw StateError('Only an outpatient visit has a place in a clinic queue.');
    }
    if (!{OpdVisitState.booked, OpdVisitState.waiting, OpdVisitState.ready}.contains(enc.opdState)) {
      throw StateError('Only a visit still waiting to be seen is moved up or down the queue.');
    }
    _encounters[idx] = enc.copyWith(
      opdPriority: priority,
      clearOpdPriority: priority == null,
    );
    _encounters.refresh();
  }

  /// As set_opd_visit_state (20261223200000): a visit that has moved since
  /// the screen showed it is not moved again.
  static void _refuseStaleOpdState(OpdVisitState from, OpdVisitState? expected) {
    if (expected == null || expected == from) return;
    String words(OpdVisitState s) => switch (s) {
      OpdVisitState.ready => 'ready in a room',
      OpdVisitState.inConsultation => 'in consultation',
      OpdVisitState.done => 'signed off',
      OpdVisitState.noShow => 'a no-show',
      _ => s.wire,
    };
    throw OpdVisitMoved(
      'This visit is now ${words(from)}, not ${words(expected)}: someone '
      'changed it. Look again before changing it.',
    );
  }

  @override
  Future<OpdVisitState> restoreOpdVisit(
    String encounterId, {
    OpdVisitState? expected,
  }) async {
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Visit $encounterId was not found.');
    final enc = _encounters[idx];
    _refuseStaleOpdState(enc.opdState, expected);
    if (enc.opdState != OpdVisitState.noShow &&
        enc.opdState != OpdVisitState.cancelled) {
      throw StateError(
          'Only a no-show or a cancelled visit is restored; this one is ${enc.opdState.wire}.');
    }
    final wasCancelled = enc.opdState == OpdVisitState.cancelled;
    _encounters[idx] = enc.copyWith(isNoShow: false, clearCancellation: true);
    _encounters.refresh();
    // As restore_orders_cancelled_with_visit (20261223200000): what was
    // held for it, and cancelled with it, is held again.
    if (wasCancelled) {
      for (var i = 0; i < _clinicalActions.length; i++) {
        final a = _clinicalActions[i];
        if (a.encounterId != encounterId ||
            a.status.toLowerCase() != 'cancelled' ||
            a.releaseOn != 'arrival' ||
            !(a.discontinueReason ?? '').startsWith('Visit cancelled: ')) {
          continue;
        }
        _clinicalActions[i] = parseClinicalActionFromMap({
          ...a.toMap(),
          ...a.carriedDetails,
          'status': 'held',
          'discontinueReason': null,
        });
      }
      _clinicalActions.refresh();
    }
    return _encounters[idx].opdState;
  }

  @override
  Future<void> setEncounterModules(
      String encounterId,
      List<ClinicalModule> modules,
      Map<String, ModuleSource> sources,
      Map<String, String> reasons) async {
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) return;
    // As encounters_take_modules: a reason goes with its module.
    _encounters[idx] = _encounters[idx].copyWith(
      modules: modules,
      moduleSources: sources,
      moduleReasons: {
        for (final e in reasons.entries)
          if (modules.any((m) => m.wire == e.key)) e.key: e.value,
      },
    );
  }

  /// Who recorded each injury row and whether it is removed, keyed by id
  /// (injuries, 20261231600000). An injury on a list with no row here was
  /// written before rows existed, by nobody known.
  final Map<String, ({String encounterId, String? recordedBy, String? removedReason, bool removed})>
      _injuryRows = {};

  @override
  Future<void> setEncounterAnatomicalInjuries(
      String encounterId, List<AnatomicalInjury> injuries,
      {String? removalReason}) async {
    // As set_encounter_injuries (20261231600000).
    if (!_mockCan('record_vitals') && !_mockCan('enter_progress_note')) {
      throw StateError('You do not have permission to record injuries.');
    }
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('That visit does not exist.');
    final enc = _encounters[idx];
    if (enc.isClosed) {
      throw StateError('This visit is closed, so its injuries are no longer changed.');
    }
    if (injuries.any((i) => i.id == null)) {
      throw StateError('Every injury needs its id.');
    }
    if (injuries.any((i) => i.finding.trim().isEmpty || i.bodyRegion.trim().isEmpty)) {
      throw StateError('Every injury needs where it is and what was found.');
    }
    final ids = {for (final i in injuries) i.id!};
    if (ids.any((id) => _injuryRows[id] != null && _injuryRows[id]!.encounterId != encounterId)) {
      throw StateError('An injury in the list belongs to another visit.');
    }
    final removed = [
      for (final i in enc.anatomicalInjuries ?? const <AnatomicalInjury>[])
        if (i.id == null || !ids.contains(i.id)) i,
    ];
    final reason = removalReason?.trim();
    // As encounter_assessment_signed (20261231700000).
    final signed = _clinicalEntries.any((c) =>
        c.encounterId == encounterId &&
        c.isVisitAssessment &&
        c.status == ClinicalNoteStatus.signed);
    final needsReason = removed.isNotEmpty &&
        (signed ||
            removed.any((i) {
              final row = _injuryRows[i.id];
              return row == null || row.recordedBy != _mockUserId;
            }));
    if (needsReason && (reason == null || reason.isEmpty)) {
      throw const InjuryRemovalNeedsReason(
          'Say why these injuries are taken off the list: one was recorded by someone else, or the assessment is signed.');
    }
    for (final i in removed) {
      if (i.id == null) continue;
      final row = _injuryRows[i.id];
      _injuryRows[i.id!] = (
        encounterId: encounterId,
        recordedBy: row?.recordedBy,
        removedReason: (reason == null || reason.isEmpty) ? null : reason,
        removed: true,
      );
    }
    final kept = <AnatomicalInjury>[];
    for (final i in injuries) {
      final row = _injuryRows[i.id];
      // A removed injury stays removed.
      if (row != null && row.removed) continue;
      _injuryRows[i.id!] ??= (
        encounterId: encounterId,
        recordedBy: _mockUserId,
        removedReason: null,
        removed: false,
      );
      kept.add(i);
    }
    _encounters[idx] = _encounters[idx].copyWith(anatomicalInjuries: kept);
  }

  /// What [patchEncounter] never writes, as the Supabase service drops it.
  static const Set<String> _encounterServerKeys = {
    'id',
    'isOutlier',
    'attendingId',
    'consultStartedAt',
    'cancelledAt',
    'cancelReason',
    'readyAt',
    'opdRoom',
    'opdPriority',
    'noShowAt',
    'modules',
    'moduleSources',
    // Kept from the injuries rows (20261231600000): setEncounterAnatomicalInjuries.
    'anatomicalInjuries',
    'triagedAt',
    'seenAt',
    'seenBy',
    'seenByName',
  };

  @override
  Future<void> patchEncounter(String encounterId, Map<String, dynamic> changes) async {
    if (changes.containsKey('triageLevel')) {
      throw ArgumentError('Triage changes through retriageEncounter, which keeps the reason.');
    }
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) return;
    final stored = _encounters[idx];
    // guard_closed_encounter_row (20261222200001): a closed visit is kept as
    // it closed, for anybody signed in.
    if (stored.isClosed && _mockUserId != null) {
      throw StateError('This visit is closed and is kept as it closed.');
    }
    final merged = stored.toMap();
    changes.forEach((key, value) {
      if (!_encounterServerKeys.contains(key)) merged[key] = value;
    });
    final patched = ClinicalService.fromMap({
      ...merged,
      'moduleReasons': stored.moduleReasons,
    }, docId: encounterId);
    _encounters[idx] = _takeBed(patched);

    final patIdx = _patients.indexWhere((p) => p.id == stored.patientId);
    if (patIdx != -1) {
      _patients[patIdx] = _patients[patIdx].copyWith(updatedAt: DateTime.now());
      _patients.refresh();
    }
    _encounters.refresh();
  }

  /// encounters_take_bed (20261224200000): an admission's bed is a number
  /// within its ward, or Overflow; one an arrived, open admission already
  /// holds is refused.
  ClinicalService _takeBed(ClinicalService e) {
    if (e.type != ServiceType.admission) return e;
    final bed = WardBoard.normaliseBed(e.bedNumber);
    final placed = ClinicalService.fromMap({...e.toMap(), 'bedNumber': bed}, docId: e.id)
        .copyWith(moduleReasons: e.moduleReasons);
    if (bed == null || bed == WardBoard.overflow) return placed;
    final n = int.tryParse(bed);
    if (n == null) {
      throw StateError('Bed "$bed" is not a bed: give the bed\'s number, or Overflow.');
    }
    final ward = _wards.firstWhereOrNull(e.isOnWard);
    if (ward == null) return placed;
    if (ward.capacity > 0 && n > ward.capacity) {
      throw StateError('The ward has ${ward.capacity} beds; there is no bed $n.');
    }
    if (WardBoard.inBed(placed) &&
        _encounters.any((o) => o.id != e.id && WardBoard.inBed(o) && o.isOnWard(ward) && o.bedNumber == bed)) {
      throw StateError('Bed $n is taken.');
    }
    return placed;
  }

  @override
  Future<void> markEncounterOpenedInError(String encounterId, String reason) async {
    // Mirrors mark_encounter_opened_in_error (20261211200000).
    if (reason.trim().isEmpty) {
      throw StateError('Say why the encounter was opened in error.');
    }
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Encounter $encounterId was not found.');
    final enc = _encounters[idx];
    if (enc.type == ServiceType.opd) {
      await setOpdVisitState(encounterId, OpdVisitState.cancelled, reason: reason.trim());
      return;
    }
    if (enc.cancelledAt != null) {
      throw StateError('This encounter is already marked opened in error.');
    }
    if (enc.dischargeDateTime != null) {
      throw StateError(
          'This encounter has been discharged; revert the discharge before closing it as opened in error.');
    }
    if (_encounterHoldsClinicalRecord(encounterId)) {
      throw StateError(
          'This encounter has care recorded on it (orders, a signed note, a diagnosis or a result); discharge it instead.');
    }
    _encounters[idx] = enc.copyWith(cancelledAt: DateTime.now(), cancelReason: reason.trim());
    _encounters.refresh();
  }

  /// As encounter_holds_clinical_record.
  bool _encounterHoldsClinicalRecord(String encounterId) =>
      _clinicalActions.any((a) =>
          a.encounterId == encounterId &&
          !{'cancelled', 'discontinued'}.contains(a.status.toLowerCase())) ||
      _medicationOrders.any((m) =>
          m.encounterId == encounterId &&
          !{
            MedicationOrderStatus.draft,
            MedicationOrderStatus.cancelled,
            MedicationOrderStatus.discontinued,
          }.contains(m.status)) ||
      _medicationAdministrations.any((x) => x.encounterId == encounterId) ||
      _clinicalEntries.any((e) =>
          e.encounterId == encounterId && e.status == ClinicalNoteStatus.signed) ||
      _diagnoses.any((d) => d.encounterId == encounterId) ||
      _surgicalProcedures.any((s) => s.encounterId == encounterId) ||
      _labResults.any((r) => r.encounterId == encounterId) ||
      _deliveries.any((b) => b.encounterId == encounterId);

  @override
  Future<void> restoreEncounterOpenedInError(String encounterId) async {
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Encounter $encounterId was not found.');
    final enc = _encounters[idx];
    if (enc.type == ServiceType.opd) {
      await restoreOpdVisit(encounterId);
      return;
    }
    if (enc.cancelledAt == null) {
      throw StateError('This encounter is not marked opened in error.');
    }
    _encounters[idx] = enc.copyWith(clearCancellation: true);
    _encounters.refresh();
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
  Stream<List<ClinicalEntry>> getClinicalEntriesForPatientStream(
    String patientId,
  ) async* {
    List<ClinicalEntry> filter() =>
        _clinicalEntries.where((e) => e.patientId == patientId).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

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
      final newVersionEntry = entry.copyWith(
        version: existing.version + 1,
        previousVersionId: existing.id,
        updatedAt: DateTime.now(),
      );
      _clinicalEntries[index] = newVersionEntry;
      _clinicalEntries.refresh();
      // Stands in for snapshot_clinical_entry_version(), which is what writes
      // a version against Supabase. Recording the state being replaced keeps
      // the mock's history the same shape the trigger produces.
      _recordNoteVersion(existing, ClinicalNoteChangeType.edited);
    }
  }

  /// Mirror of the server trigger, for the in-memory service.
  final Map<String, List<ClinicalNoteVersion>> _noteVersions = {};

  void _recordNoteVersion(ClinicalEntry state, ClinicalNoteChangeType change) {
    final trail = _noteVersions.putIfAbsent(state.id, () => []);
    trail.add(ClinicalNoteVersion(
      id: 'ver_${state.id}_${trail.length + 1}',
      noteId: state.id,
      versionNumber: trail.length + 1,
      changeType: change,
      createdBy: state.authorName,
      createdById: state.authorId,
      createdAt: state.updatedAt ?? state.createdAt,
      snapshot: state,
    ));
  }

  /// Stands in for sign_clinical_note(). The refusals mirror the server's,
  /// because a mock that accepts what the database rejects teaches the UI the
  /// wrong lesson.
  @override
  Future<ClinicalEntry> signClinicalNote(String noteId) async {
    await Future.delayed(const Duration(milliseconds: 80));
    final index = _clinicalEntries.indexWhere((e) => e.id == noteId);
    if (index == -1) throw StateError('Clinical note $noteId not found');
    final note = _clinicalEntries[index];

    if (note.status == ClinicalNoteStatus.signed) {
      throw StateError('Clinical note $noteId was already signed');
    }
    if (note.status == ClinicalNoteStatus.enteredInError) {
      throw StateError('Clinical note $noteId was retracted and cannot be signed');
    }

    final signed = note.copyWith(
      status: ClinicalNoteStatus.signed,
      signedAt: DateTime.now(),
      signedBy: note.authorName,
      signedById: note.authorId,
    );
    _clinicalEntries[index] = signed;
    _clinicalEntries.refresh();
    _recordNoteVersion(signed, ClinicalNoteChangeType.signed);
    return signed;
  }

  @override
  Future<List<NoteAwaitingCosign>> getNotesAwaitingCosign() async {
    // As clinical_notes_awaiting_cosign.
    final needs = {
      for (final t in _noteTypes)
        if (t.requiresCosign) t.code: t.name,
    };
    final List<ClinicalEntry> entries = _clinicalEntries.toList();
    return [
      for (final e in entries)
        if (e.status == ClinicalNoteStatus.signed &&
            e.cosignedAt == null &&
            needs.containsKey(e.typeCode))
          NoteAwaitingCosign(
            id: e.id,
            encounterId: e.encounterId,
            patientId: e.patientId,
            typeName: needs[e.typeCode]!,
            authorName: e.authorName,
            signedBy: e.signedBy,
            signedById: e.signedById,
            signedAt: e.signedAt ?? e.createdAt,
          ),
    ]..sort((a, b) => a.signedAt.compareTo(b.signedAt));
  }

  @override
  Future<ClinicalEntry> cosignClinicalNote(String noteId) async {
    await Future.delayed(const Duration(milliseconds: 80));
    final index = _clinicalEntries.indexWhere((e) => e.id == noteId);
    if (index == -1) throw StateError('Clinical note $noteId not found');
    final note = _clinicalEntries[index];

    if (note.status != ClinicalNoteStatus.signed) {
      throw StateError('Clinical note $noteId is not signed yet');
    }
    if (note.cosignedAt != null) {
      throw StateError('Clinical note $noteId was already cosigned');
    }

    final cosigner = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    if (cosigner != null && cosigner.uid == note.signedById) {
      throw StateError('A cosignature must come from somebody else');
    }

    final cosigned = note.copyWith(
      cosignedAt: DateTime.now(),
      cosignedBy: cosigner?.name ?? 'Reviewer',
      cosignedById: cosigner?.uid ?? 'reviewer',
    );
    _clinicalEntries[index] = cosigned;
    _clinicalEntries.refresh();
    _recordNoteVersion(cosigned, ClinicalNoteChangeType.cosigned);
    return cosigned;
  }

  @override
  Future<ClinicalEntry> markNoteEnteredInError(
      String noteId, String reason) async {
    await Future.delayed(const Duration(milliseconds: 80));
    if (reason.trim().isEmpty) {
      throw StateError('A reason is required to retract a clinical note');
    }
    final index = _clinicalEntries.indexWhere((e) => e.id == noteId);
    if (index == -1) throw StateError('Clinical note $noteId not found');
    final note = _clinicalEntries[index];
    if (note.status == ClinicalNoteStatus.enteredInError) {
      throw StateError('Clinical note $noteId is already retracted');
    }

    final retracted = note.copyWith(
      status: ClinicalNoteStatus.enteredInError,
      errorReason: reason.trim(),
    );
    _clinicalEntries[index] = retracted;
    _clinicalEntries.refresh();
    _recordNoteVersion(retracted, ClinicalNoteChangeType.enteredInError);
    return retracted;
  }

  @override
  Future<ClinicalEntry> addNoteAddendum({
    required String parentNoteId,
    required String reason,
    ClinicalEntry? content,
  }) async {
    await Future.delayed(const Duration(milliseconds: 80));
    if (reason.trim().isEmpty) {
      throw StateError('An addendum must say why it was written');
    }
    final parent =
        _clinicalEntries.firstWhereOrNull((e) => e.id == parentNoteId);
    if (parent == null) throw StateError('Clinical note $parentNoteId not found');

    if (parent.status == ClinicalNoteStatus.draft) {
      throw StateError(
          'Clinical note $parentNoteId is a draft; edit it rather than appending');
    }
    if (parent.status == ClinicalNoteStatus.enteredInError) {
      throw StateError('Clinical note $parentNoteId was retracted');
    }
    if (parent.isAddendum) {
      throw StateError(
          'Clinical note $parentNoteId is itself an addendum; append to '
          '${parent.parentNoteId}');
    }

    final author = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final child = (content ?? parent).copyWith(
      id: 'addendum_${DateTime.now().millisecondsSinceEpoch}',
      encounterId: parent.encounterId,
      patientId: parent.patientId,
      type: parent.type,
      authorId: author?.uid ?? parent.authorId,
      authorName: author?.name ?? parent.authorName,
      status: ClinicalNoteStatus.draft,
      parentNoteId: parent.id,
      addendumReason: reason.trim(),
      createdAt: DateTime.now(),
      version: 1,
    );
    _clinicalEntries.add(child);
    _clinicalEntries.refresh();
    _recordNoteVersion(child, ClinicalNoteChangeType.created);
    return child;
  }

  @override
  Future<List<ClinicalNoteVersion>> getClinicalNoteVersions(
      ClinicalEntry note) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final trail = [...?_noteVersions[note.id]];
    // The live row is the newest version; the server holds one for it too.
    trail.add(ClinicalNoteVersion(
      id: 'ver_${note.id}_current',
      noteId: note.id,
      versionNumber: trail.length + 1,
      changeType: trail.isEmpty
          ? ClinicalNoteChangeType.created
          : ClinicalNoteChangeType.edited,
      createdBy: note.authorName,
      createdById: note.authorId,
      createdAt: note.updatedAt ?? note.createdAt,
      snapshot: note,
    ));
    return trail;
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

  /// Keyed by surface, not by user: the mock has one user by construction.
  final Map<String, SurfaceLayout> _surfaceLayouts = {};

  @override
  Future<SurfaceLayout?> getSurfaceLayout(String surfaceKey) async =>
      _surfaceLayouts[surfaceKey];

  @override
  Future<void> upsertSurfaceLayout(SurfaceLayout layout) async {
    _surfaceLayouts[layout.surfaceKey] =
        layout.copyWith(updatedAt: DateTime.now());
  }

  @override
  Future<void> deleteSurfaceLayout(String surfaceKey) async {
    _surfaceLayouts.remove(surfaceKey);
  }

  @override
  Stream<List<SmartPhrase>> getSmartPhrasesStream() async* {
    yield List.unmodifiable(_smartPhrases);
    await for (final _ in _smartPhrases.stream) {
      yield List.unmodifiable(_smartPhrases);
    }
  }

  @override
  Future<List<SmartPhrase>> getSmartPhrasesOnce() async =>
      List.unmodifiable(_smartPhrases);

  int _smartPhraseSeq = 0;

  /// The unique indexes on smart_phrases: one hospital phrase per code, and
  /// one per code for each author.
  void _checkSmartPhraseCode(SmartPhrase phrase) {
    final code = phrase.code.toLowerCase();
    final clash = _smartPhrases.any(
      (p) =>
          p.id != phrase.id &&
          p.code.toLowerCase() == code &&
          p.isSystem == phrase.isSystem &&
          (phrase.isSystem || p.createdBy == phrase.createdBy),
    );
    if (clash) {
      throw StateError(
        phrase.isSystem
            ? 'The hospital already has a ${phrase.trigger} phrase.'
            : 'You already have a ${phrase.trigger} phrase.',
      );
    }
  }

  @override
  Future<String> addSmartPhrase(SmartPhrase phrase) async {
    final id = phrase.id.isNotEmpty
        ? phrase.id
        : 'phrase_${DateTime.now().millisecondsSinceEpoch}_${_smartPhraseSeq++}';
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    final created = phrase.copyWith(
      id: id,
      createdBy: phrase.createdBy ?? user?.uid,
      authorName: user?.name,
      shared: phrase.isSystem ? false : phrase.shared,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    _checkSmartPhraseCode(created);
    _smartPhrases.add(created);
    _smartPhrases.refresh();
    return id;
  }

  @override
  Future<void> updateSmartPhrase(SmartPhrase phrase) async {
    final index = _smartPhrases.indexWhere((p) => p.id == phrase.id);
    if (index != -1) {
      final old = _smartPhrases[index];
      // As smart_phrases_stamp(): who wrote it, when, and whether it is the
      // hospital's do not change.
      final updated = phrase.copyWith(
        createdBy: old.createdBy,
        authorName: old.authorName,
        isSystem: old.isSystem,
        shared: old.isSystem ? false : phrase.shared,
        createdAt: old.createdAt,
        updatedAt: DateTime.now(),
      );
      _checkSmartPhraseCode(updated);
      _smartPhrases[index] = updated;
      _smartPhrases.refresh();
    }
  }

  @override
  Future<void> deleteSmartPhrase(String id) async {
    _smartPhrases.removeWhere((p) => p.id == id);
    _smartPhrases.refresh();
  }

  int _templateSeq = 0;

  List<ClinicalPlanTemplate> _visiblePlanTemplates() {
    final me = _mockUserId;
    return List.unmodifiable(
      _clinicalPlanTemplates.where(
        (t) => t.isSystem || t.shared || me == null || t.createdBy == me,
      ),
    );
  }

  @override
  Stream<List<ClinicalPlanTemplate>> getClinicalPlanTemplatesStream() async* {
    yield _visiblePlanTemplates();
    await for (final _ in _clinicalPlanTemplates.stream) {
      yield _visiblePlanTemplates();
    }
  }

  @override
  Future<List<ClinicalPlanTemplate>> getClinicalPlanTemplatesOnce() async =>
      _visiblePlanTemplates();

  @override
  Future<String> addClinicalPlanTemplate(ClinicalPlanTemplate template) async {
    final id = template.id.isNotEmpty
        ? template.id
        : 'tpl-${++_templateSeq}-${DateTime.now().millisecondsSinceEpoch}';
    final now = DateTime.now();
    final created = template.copyWith(
      id: id,
      createdBy: template.createdBy ?? _mockUserId,
      authorName: template.authorName ?? 'Mock Clinician',
      createdAt: now,
      updatedAt: now,
    );
    _clinicalPlanTemplates.add(created);
    _clinicalPlanTemplates.refresh();
    return id;
  }

  @override
  Future<void> updateClinicalPlanTemplate(ClinicalPlanTemplate template) async {
    final index = _clinicalPlanTemplates.indexWhere((t) => t.id == template.id);
    if (index != -1) {
      final updated = template.copyWith(updatedAt: DateTime.now());
      _clinicalPlanTemplates[index] = updated;
      _clinicalPlanTemplates.refresh();
    }
  }

  @override
  Future<void> deleteClinicalPlanTemplate(String id) async {
    _clinicalPlanTemplates.removeWhere((t) => t.id == id);
    _clinicalPlanTemplates.refresh();
  }

  final RxList<DictionaryWord> _dictionaryWords = <DictionaryWord>[].obs;
  int _dictionarySeq = 0;

  /// What row-level security would let the signed-in user read: their own
  /// personal words and every shared one.
  List<DictionaryWord> _visibleDictionaryWords() {
    final me = _mockUserId;
    return List.unmodifiable(
      _dictionaryWords.where(
        (w) => w.scope == DictionaryScope.shared || w.createdBy == me,
      ),
    );
  }

  @override
  Stream<List<DictionaryWord>> getDictionaryWordsStream() async* {
    yield _visibleDictionaryWords();
    await for (final _ in _dictionaryWords.stream) {
      yield _visibleDictionaryWords();
    }
  }

  @override
  Future<void> addDictionaryWord(
    String word, {
    DictionaryScope scope = DictionaryScope.personal,
  }) async {
    final normalized = DictionaryWord.normalize(word);
    if (normalized == null) {
      throw ArgumentError.value(word, 'word', 'not one word');
    }
    final me = _mockUserId;
    final lower = normalized.toLowerCase();
    final already = _dictionaryWords.any(
      (w) =>
          w.scope == scope &&
          w.word.toLowerCase() == lower &&
          (scope == DictionaryScope.shared || w.createdBy == me),
    );
    if (already) return;
    _dictionaryWords.add(
      DictionaryWord(
        id: 'word_${++_dictionarySeq}',
        word: normalized,
        scope: scope,
        createdBy: me,
        createdAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> removeDictionaryWord(String id) async {
    _dictionaryWords.removeWhere((w) => w.id == id);
  }

  @override
  Future<List<PopularWord>> getPopularPersonalWords() async {
    final shared = {
      for (final w in _dictionaryWords)
        if (w.scope == DictionaryScope.shared) w.word.toLowerCase(),
    };
    final byWord = <String, ({String word, Set<String?> users})>{};
    for (final w in _dictionaryWords) {
      final lower = w.word.toLowerCase();
      if (w.scope != DictionaryScope.personal || shared.contains(lower)) {
        continue;
      }
      (byWord[lower] ??= (word: w.word, users: <String?>{})).users.add(
        w.createdBy,
      );
    }
    return [
      for (final e in byWord.values)
        if (e.users.length >= 2) PopularWord(e.word, e.users.length),
    ]..sort((a, b) {
      final byUsers = b.users.compareTo(a.users);
      return byUsers != 0 ? byUsers : a.word.compareTo(b.word);
    });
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
      _holdForConsent(_surgicalRecords[idx], record.status);
      final before = _surgicalRecords[idx].status;
      _surgicalRecords[idx] = record;
      _syncTheatreFluids(before, record);
    }
  }

  /// What actions_sync_theatre_fluid_balance does: closing a case posts its
  /// anaesthesia totals to the fluid balance; reopening it takes them back.
  void _syncTheatreFluids(String before, SurgeryActionOrder surgery) {
    const closed = 'completed';
    final isClosed = surgery.status == closed;
    if ((before == closed) == isClosed) return;
    for (var i = 0; i < _fluidRecords.length; i++) {
      final r = _fluidRecords[i];
      if (r.surgeryId == surgery.id &&
          r.source == FluidRecordSource.theatre &&
          r.status == FluidRecordStatus.active) {
        _fluidRecords[i] = r.copyWith(status: FluidRecordStatus.cancelled);
      }
    }
    if (!isClosed) return;
    final anaesthesia = _anesthesiaRecords.where((a) => a.surgeryId == surgery.id).lastOrNull;
    if (anaesthesia == null) return;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    for (final (i, e) in TheatreFluids.entries(anaesthesia).indexed) {
      _fluidRecords.add(e.copyWith(id: 'fluid_theatre_${surgery.id}_${stamp}_$i'));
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
  Stream<List<SurgicalProcedure>> getSurgeryProceduresStream(String surgeryId) async* {
    List<SurgicalProcedure> filter() =>
        _surgicalProcedures.where((p) => p.surgeryId == surgeryId).toList();
    yield filter();
    await for (final _ in _surgicalProcedures.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<SurgicalProcedure>> getEncounterProceduresStream(String encounterId) async* {
    List<SurgicalProcedure> filter() =>
        _surgicalProcedures.where((p) => p.encounterId == encounterId).toList();
    yield filter();
    await for (final _ in _surgicalProcedures.stream) {
      yield filter();
    }
  }

  @override
  Future<String> addSurgeryProcedure(SurgicalProcedure procedure) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final id = procedure.id.isEmpty
        ? 'proc_${DateTime.now().millisecondsSinceEpoch}'
        : procedure.id;
    final created = procedure.copyWith(id: id);
    _surgicalProcedures.add(created);
    return id;
  }

  @override
  Future<void> updateSurgeryProcedure(SurgicalProcedure procedure) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _surgicalProcedures.indexWhere((p) => p.id == procedure.id);
    if (idx != -1) {
      _surgicalProcedures[idx] = procedure;
    }
  }

  @override
  Future<void> deleteSurgeryProcedure(String procedureId) async {
    await Future.delayed(const Duration(milliseconds: 200));
    _surgicalProcedures.removeWhere((p) => p.id == procedureId);
  }

  @override
  Future<void> deleteSurgicalRecord(String recordId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _surgicalRecords.removeWhere((s) => s.id == recordId);
    _surgicalProcedures.removeWhere((p) => p.surgeryId == recordId);
    _whoChecklists.removeWhere((w) => w.surgeryId == recordId);
    _anesthesiaRecords.removeWhere((a) => a.surgeryId == recordId);
    _nurseRecords.removeWhere((n) => n.surgeryId == recordId);
    _pacuRecords.removeWhere((p) => p.surgeryId == recordId);
  }

  // --- Mock Surgical Dossier Records ---

  @override
  Stream<WhoSurgicalChecklist?> getWhoChecklistStream(String surgeryId) async* {
    WhoSurgicalChecklist? find() {
      final matches = _whoChecklists.where((w) => w.surgeryId == surgeryId);
      return matches.isEmpty ? null : matches.first;
    }
    yield find();
    await for (final _ in _whoChecklists.stream) {
      yield find();
    }
  }

  @override
  Future<void> saveWhoChecklist(WhoSurgicalChecklist checklist) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _whoChecklists.indexWhere(
      (w) => w.id == checklist.id || w.surgeryId == checklist.surgeryId,
    );
    if (idx != -1) {
      // Optimistic concurrency: reject a write made against a version that has
      // since moved on, rather than silently discarding the other clinician's
      // entry. A real backend does this as a conditional update on version.
      final stored = _whoChecklists[idx];
      if (stored.version != checklist.version) {
        throw StaleDossierRecordException(
          module: 'WHO checklist',
          expectedVersion: checklist.version,
          storedVersion: stored.version,
        );
      }
      _whoChecklists[idx] = checklist.copyWith(id: stored.id, version: stored.version + 1);
    } else {
      final id = checklist.id.isEmpty
          ? 'who_${DateTime.now().millisecondsSinceEpoch}'
          : checklist.id;
      _whoChecklists.add(checklist.copyWith(id: id, version: 1));
    }
  }

  @override
  Stream<SurgicalAnesthesiaRecord?> getSurgicalAnesthesiaRecordStream(
    String surgeryId,
  ) async* {
    SurgicalAnesthesiaRecord? find() {
      final matches = _anesthesiaRecords.where((a) => a.surgeryId == surgeryId);
      return matches.isEmpty ? null : matches.first;
    }
    yield find();
    await for (final _ in _anesthesiaRecords.stream) {
      yield find();
    }
  }

  @override
  Future<void> saveSurgicalAnesthesiaRecord(
    SurgicalAnesthesiaRecord record,
  ) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _anesthesiaRecords.indexWhere(
      (a) => a.id == record.id || a.surgeryId == record.surgeryId,
    );
    if (idx != -1) {
      // Optimistic concurrency: reject a write made against a version that has
      // since moved on, rather than silently discarding the other clinician's
      // entry. A real backend does this as a conditional update on version.
      final stored = _anesthesiaRecords[idx];
      if (stored.version != record.version) {
        throw StaleDossierRecordException(
          module: 'anesthesia record',
          expectedVersion: record.version,
          storedVersion: stored.version,
        );
      }
      _anesthesiaRecords[idx] = record.copyWith(id: stored.id, version: stored.version + 1);
    } else {
      final id = record.id.isEmpty
          ? 'anes_${DateTime.now().millisecondsSinceEpoch}'
          : record.id;
      _anesthesiaRecords.add(record.copyWith(id: id, version: 1));
    }
  }

  @override
  Stream<PerioperativeNurseRecord?> getPerioperativeNurseRecordStream(
    String surgeryId,
  ) async* {
    PerioperativeNurseRecord? find() {
      final matches = _nurseRecords.where((n) => n.surgeryId == surgeryId);
      return matches.isEmpty ? null : matches.first;
    }
    yield find();
    await for (final _ in _nurseRecords.stream) {
      yield find();
    }
  }

  @override
  Future<void> savePerioperativeNurseRecord(
    PerioperativeNurseRecord record,
  ) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _nurseRecords.indexWhere(
      (n) => n.id == record.id || n.surgeryId == record.surgeryId,
    );
    if (idx != -1) {
      // Optimistic concurrency: reject a write made against a version that has
      // since moved on, rather than silently discarding the other clinician's
      // entry. A real backend does this as a conditional update on version.
      final stored = _nurseRecords[idx];
      if (stored.version != record.version) {
        throw StaleDossierRecordException(
          module: 'nursing record',
          expectedVersion: record.version,
          storedVersion: stored.version,
        );
      }
      _nurseRecords[idx] = record.copyWith(id: stored.id, version: stored.version + 1);
    } else {
      final id = record.id.isEmpty
          ? 'nurse_${DateTime.now().millisecondsSinceEpoch}'
          : record.id;
      _nurseRecords.add(record.copyWith(id: id, version: 1));
    }
  }

  @override
  Stream<PacuRecoveryRecord?> getPacuRecoveryRecordStream(
    String surgeryId,
  ) async* {
    PacuRecoveryRecord? find() {
      final matches = _pacuRecords.where((p) => p.surgeryId == surgeryId);
      return matches.isEmpty ? null : matches.first;
    }
    yield find();
    await for (final _ in _pacuRecords.stream) {
      yield find();
    }
  }

  @override
  Future<void> savePacuRecoveryRecord(PacuRecoveryRecord record) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _pacuRecords.indexWhere(
      (p) => p.id == record.id || p.surgeryId == record.surgeryId,
    );
    if (idx != -1) {
      // Optimistic concurrency: reject a write made against a version that has
      // since moved on, rather than silently discarding the other clinician's
      // entry. A real backend does this as a conditional update on version.
      final stored = _pacuRecords[idx];
      if (stored.version != record.version) {
        throw StaleDossierRecordException(
          module: 'PACU record',
          expectedVersion: record.version,
          storedVersion: stored.version,
        );
      }
      _pacuRecords[idx] = record.copyWith(id: stored.id, version: stored.version + 1);
    } else {
      final id = record.id.isEmpty
          ? 'pacu_${DateTime.now().millisecondsSinceEpoch}'
          : record.id;
      _pacuRecords.add(record.copyWith(id: id, version: 1));
    }
  }

  @override
  Stream<List<ClinicalService>> getAllEncountersStream() async* {
    yield _encounters;
    await for (final _ in _encounters.stream) {
      yield _encounters;
    }
  }

  @override
  Stream<List<ClinicalService>> getWorkingEncountersStream(DateTime since) async* {
    // As active_until >= since.
    List<ClinicalService> working() =>
        _encounters.where((e) => !e.activeUntil.isBefore(since)).toList();
    yield working();
    await for (final _ in _encounters.stream) {
      yield working();
    }
  }

  @override
  Future<ClinicalService?> getEncounterById(String encounterId) async =>
      _encounters.firstWhereOrNull((e) => e.id == encounterId);

  @override
  Stream<List<Ward>> getWardsStream() async* {
    yield _wards;
    await for (final _ in _wards.stream) {
      yield _wards;
    }
  }

  @override
  @override
  Future<String> addWard(Ward ward) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final id = ward.id.isEmpty
        ? 'ward_${DateTime.now().millisecondsSinceEpoch}'
        : ward.id;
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
      _wards.refresh();
    }
  }

  @override
  Future<void> deleteWard(String wardId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _wards.indexWhere((w) => w.id == wardId);
    if (idx != -1) {
      final user = Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser
          : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: 'Archived via administrative action',
      );
      _wards[idx] = _wards[idx].copyWith(
        isActive: false,
        history: [..._wards[idx].history, audit],
      );
      _wards.refresh();
    }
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
    final id = ot.id.isEmpty
        ? 'ot_${DateTime.now().millisecondsSinceEpoch}'
        : ot.id;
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
      _operationTheaters.refresh();
    }
  }

  @override
  Future<void> deleteOT(String otId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _operationTheaters.indexWhere((o) => o.id == otId);
    if (idx != -1) {
      final user = Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser
          : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: 'Archived via administrative action',
      );
      _operationTheaters[idx] = _operationTheaters[idx].copyWith(
        isActive: false,
        history: [..._operationTheaters[idx].history, audit],
      );
      _operationTheaters.refresh();
    }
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
  Stream<List<FluidProduct>> getFluidProductsStream() => _createMockStream(
        _fluidProducts,
        (list) => [...list]..sort(FluidProduct.compare),
      );

  void _checkFluidNameFree(FluidProduct product) {
    final name = product.name.trim().toLowerCase();
    if (_fluidProducts.any((p) => p.id != product.id && p.name.trim().toLowerCase() == name)) {
      throw StateError('A fluid called "${product.name}" is already in the formulary.');
    }
  }

  @override
  Future<String> addFluidProduct(FluidProduct product) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _checkFluidNameFree(product);
    final id = product.id.isEmpty ? 'fp_${DateTime.now().microsecondsSinceEpoch}' : product.id;
    _fluidProducts.add(product.copyWith(id: id, createdAt: product.createdAt ?? DateTime.now()));
    return id;
  }

  @override
  Future<void> updateFluidProduct(FluidProduct product) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _checkFluidNameFree(product);
    final idx = _fluidProducts.indexWhere((p) => p.id == product.id);
    if (idx == -1) throw StateError('Fluid ${product.id} is not in the formulary.');
    _fluidProducts[idx] = product;
  }

  @override
  Stream<List<ClinicalNoteTypeDefinition>> getClinicalNoteTypesStream() =>
      _createMockStream(
        _noteTypes,
        (list) => [...list]..sort(ClinicalNoteTypeDefinition.compare),
      );

  void _checkNoteTypeCodeFree(ClinicalNoteTypeDefinition type) {
    if (_noteTypes.any((t) => t.id != type.id && t.code == type.code)) {
      throw StateError('A note type with the code "${type.code}" already exists.');
    }
  }

  @override
  Future<String> addClinicalNoteType(ClinicalNoteTypeDefinition type) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _checkNoteTypeCodeFree(type);
    final id = type.id.isEmpty ? 'nt_${type.code}' : type.id;
    _noteTypes.add(type.copyWith(id: id, createdAt: type.createdAt ?? DateTime.now()));
    return id;
  }

  @override
  Future<void> updateClinicalNoteType(ClinicalNoteTypeDefinition type) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _checkNoteTypeCodeFree(type);
    final idx = _noteTypes.indexWhere((t) => t.id == type.id);
    if (idx == -1) throw StateError('Note type ${type.id} is not in the catalogue.');
    _noteTypes[idx] = type;
  }

  @override
  Stream<List<CheckpointForm>> getCheckpointFormsStream() => _createMockStream(
        _checkpointForms,
        (list) => [...list]..sort(CheckpointForm.compare),
      );

  @override
  Future<String> addCheckpointForm(CheckpointForm form) async {
    await Future.delayed(const Duration(milliseconds: 100));
    // As checkpoint_forms_guard and the unique code refuse them.
    final error = form.schemaError();
    if (error != null) throw StateError(error);
    if (_checkpointForms.any((f) => f.code == form.code)) {
      throw StateError('A form with the code "${form.code}" already exists.');
    }
    final id = form.id.isEmpty ? 'cpf_${form.code}' : form.id;
    final now = DateTime.now();
    _checkpointForms.add(
      form.copyWith(id: id, version: 1, createdAt: now, updatedAt: now),
    );
    return id;
  }

  @override
  Future<void> updateCheckpointForm(CheckpointForm form) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final idx = _checkpointForms.indexWhere((f) => f.id == form.id);
    if (idx == -1) throw StateError('Form ${form.id} is not in the catalogue.');
    final previous = _checkpointForms[idx];
    // As the service's updated_at check: saved by someone else since.
    if (form.updatedAt != null &&
        previous.updatedAt != null &&
        form.updatedAt != previous.updatedAt) {
      throw StateError(_checkpointFormSavedSince);
    }
    final error = form.schemaError();
    if (error != null) throw StateError(error);
    if (form.code != previous.code) {
      throw StateError(
        "A form's code does not change; its responses are filed under it.",
      );
    }
    if (_checkpointResponses.any((r) => r.formId == form.id)) {
      final guard = CheckpointForm.answeredChangeError(previous, form);
      if (guard != null) throw StateError(guard);
    }
    final fieldsChanged =
        previous.fields.length != form.fields.length ||
        [
          for (var i = 0; i < form.fields.length; i++)
            previous.fields[i] != form.fields[i],
        ].any((changed) => changed);
    _checkpointForms[idx] = form.copyWith(
      version: fieldsChanged ? previous.version + 1 : previous.version,
      createdAt: previous.createdAt,
      updatedAt: DateTime.now(),
    );
  }

  static const _checkpointFormSavedSince =
      'Someone else saved this care prompt since you opened it. Close it '
      'and open it again to see their changes.';

  @override
  Future<void> setCheckpointFormActive(String formId, bool active) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final idx = _checkpointForms.indexWhere((f) => f.id == formId);
    if (idx == -1) throw StateError('Form $formId is not in the catalogue.');
    _checkpointForms[idx] = _checkpointForms[idx].copyWith(
      active: active,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<bool> checkpointFormHasResponses(String formId) async =>
      _checkpointResponses.any((r) => r.formId == formId);

  /// What each discharged visit owed when it closed
  /// (checkpoint_forms_owed_at_close).
  final Map<String, List<CheckpointFormDue>> _checkpointOwedAtClose = {};

  /// What [encounter] owes, as checkpoint_forms_due_for: by the rules while
  /// it is open, as frozen once discharged, nothing once cancelled; each
  /// with its response as it is now.
  List<CheckpointFormDue> _checkpointDue(ClinicalService encounter) {
    if (encounter.cancelledAt != null) return const [];
    final frozen = encounter.dischargeDateTime == null
        ? null
        : _checkpointOwedAtClose[encounter.id];
    if (frozen == null) return _checkpointDueNow(encounter);
    return [
      for (final d in frozen)
        () {
          final r = _checkpointResponses.firstWhereOrNull(
            (r) =>
                r.formId == d.formId &&
                r.encounterId == encounter.id &&
                r.sourceType == d.sourceType &&
                r.sourceId == d.sourceId,
          );
          return CheckpointFormDue(
            formId: d.formId,
            formCode: d.formCode,
            formName: d.formName,
            requiredForDischarge: d.requiredForDischarge,
            suggested: d.suggested,
            sourceType: d.sourceType,
            sourceId: d.sourceId,
            sourceLabel: d.sourceLabel,
            holdsDispositions: d.holdsDispositions,
            dueSince: d.dueSince,
            responseId: r?.id,
            responseStatus: r?.status,
          );
        }(),
    ];
  }

  /// The mock's facts for [CheckpointFormDue.evaluate]: the encounter's
  /// orders, and an operation's procedures. It holds no pathways.
  List<CheckpointFormDue> _checkpointDueNow(ClinicalService encounter) =>
      CheckpointFormDue.evaluate(
        encounter: encounter,
        forms: _checkpointForms,
        responses: _checkpointResponses,
        actions: [
          for (final a in _clinicalActions)
            if (a.encounterId == encounter.id)
              CheckpointActionFact(
                id: a.id,
                category: a.actionCategory,
                status: a.status,
                title: a.title,
                procedures: [
                  if (a is SurgeryActionOrder)
                    for (final p in a.procedures)
                      (
                        name: p.procedureName,
                        region: p.anatomicalRegion.value,
                        specialty: p.specialty,
                      ),
                ],
              ),
        ],
      );

  @override
  Future<List<CheckpointFormDue>> getCheckpointFormsDue(
    String encounterId,
  ) async {
    final encounter = _encounters.firstWhereOrNull((e) => e.id == encounterId);
    return encounter == null ? const [] : _checkpointDue(encounter);
  }

  @override
  Stream<Map<String, CheckpointDueSummary>> watchCheckpointDueSummaries(
    List<String> encounterIds,
  ) {
    Map<String, CheckpointDueSummary> read() => {
      for (final id in encounterIds.toSet())
        if (_encounters.firstWhereOrNull((e) => e.id == id) case final enc?)
          if (CheckpointDueSummary.of(id, _checkpointDue(enc)) case final s?)
            id: s,
    };
    final sources = <Stream<Object?>>[
      _createMockStream(_encounters, (l) => l),
      _createMockStream(_clinicalActions, (l) => l),
      _createMockStream(_checkpointResponses, (l) => l),
      _createMockStream(_checkpointForms, (l) => l),
    ];
    final subs = <StreamSubscription<Object?>>[];
    late final StreamController<Map<String, CheckpointDueSummary>> out;
    out = StreamController<Map<String, CheckpointDueSummary>>(
      onListen: () {
        for (final s in sources) {
          subs.add(s.listen((_) => out.add(read())));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  @override
  Stream<void> watchCheckpointFormsDueChanges(
    String encounterId,
    String patientId,
  ) {
    // The mock holds no pathways; the rest is what the server listens to.
    final sources = <Stream<Object?>>[
      _createMockStream(_encounters, (l) => l),
      _createMockStream(_clinicalActions, (l) => l),
      _createMockStream(_checkpointResponses, (l) => l),
      _createMockStream(_checkpointForms, (l) => l),
    ];
    final subs = <StreamSubscription<Object?>>[];
    late final StreamController<void> out;
    out = StreamController<void>(
      onListen: () {
        for (final s in sources) {
          subs.add(s.listen((_) => out.add(null)));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return out.stream;
  }

  @override
  Stream<List<CheckpointFormResponse>> getCheckpointFormResponsesStream(
    String encounterId,
  ) => _createMockStream(
        _checkpointResponses,
        (list) => list.where((r) => r.encounterId == encounterId).toList()
          ..sort((a, b) => (a.enteredAt ?? DateTime(0))
              .compareTo(b.enteredAt ?? DateTime(0))),
      );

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
  }) async {
    await Future.delayed(const Duration(milliseconds: 100));
    // As save_checkpoint_form_response refuses them.
    final form = _checkpointForms.firstWhereOrNull((f) => f.id == formId);
    if (form == null) throw StateError('The form was not found.');
    final (encounter, source, idx, existing) = _checkpointWriteCheck(
      formId: formId,
      encounterId: encounterId,
      sourceType: sourceType,
      sourceId: sourceId,
      basedOn: basedOn,
      finishing: true,
    );
    final why = reason?.trim() ?? '';
    final finished = existing?.isDone ?? false;
    if ((existing == null || existing.isEnteredInError) && !form.active) {
      throw StateError('The form "${form.name}" is no longer in use.');
    }
    if (finished && !sign) {
      throw StateError(
        'A finished care prompt is amended and signed again, not saved as a '
        'draft.',
      );
    }
    if (finished && why.isEmpty) {
      throw StateError('Say why the care prompt is amended.');
    }
    for (final key in values.keys) {
      if (form.fieldFor(key) == null) {
        throw StateError('The form "${form.name}" has no field "$key".');
      }
    }
    final priorValues = existing == null || existing.isEnteredInError
        ? const <String, dynamic>{}
        : existing.values;
    final clean = <String, dynamic>{};
    for (final field in form.fields) {
      final prior = priorValues[field.key];
      // A retired field keeps the answer it had, whatever is sent.
      if (field.retired) {
        if (prior != null) clean[field.key] = prior;
        continue;
      }
      var value = values[field.key];
      if (CheckpointFormField.isBlank(value)) value = null;
      final error = field.validate(value, signing: sign, prior: prior);
      if (error != null) throw StateError(error);
      if (value == null) continue;
      clean[field.key] = value is String ? value.trim() : value;
    }
    // Signed again with nothing changed: nothing to record.
    if (existing != null &&
        existing.isSigned &&
        sign &&
        existing.formVersion == form.version &&
        jsonEncode(existing.values) == jsonEncode(clean)) {
      return existing.id;
    }
    final now = DateTime.now();
    final response = CheckpointFormResponse(
      id: existing?.id ?? 'cpr_${now.microsecondsSinceEpoch}',
      formId: formId,
      formVersion: form.version,
      encounterId: encounterId,
      patientId: encounter.patientId,
      sourceType: sourceType,
      sourceId: source,
      values: clean,
      snapshotName: form.name,
      snapshotFields: form.fields,
      status: sign
          ? CheckpointResponseStatus.signed
          : CheckpointResponseStatus.draft,
      enteredByName: _mockUserName,
      enteredAt: now,
      signedByName: sign ? _mockUserName : null,
      signedAt: sign ? now : null,
      amendedAt: finished ? now : existing?.amendedAt,
      reason: finished ? why : null,
      afterClose: encounter.isClosed,
      updatedAt: now,
      history: [
        ...?existing?.history,
        if (finished) _checkpointVersion(existing!, why, now),
      ],
    );
    if (existing == null) {
      _checkpointResponses.add(response);
    } else {
      _checkpointResponses[idx] = response;
    }
    return response.id;
  }

  /// The checks every write to a response makes, as
  /// checkpoint_response_write_check: the visit, what a closed one still
  /// owes, and the version the caller read. Returns the encounter, the
  /// source id, and the existing response with its index (-1 when none).
  (ClinicalService, String?, int, CheckpointFormResponse?)
  _checkpointWriteCheck({
    required String formId,
    required String encounterId,
    required CheckpointSourceType sourceType,
    required String? sourceId,
    required DateTime? basedOn,
    required bool finishing,
  }) {
    final encounter = _encounters.firstWhereOrNull((e) => e.id == encounterId);
    if (encounter == null) throw StateError('The encounter was not found.');
    final source = sourceType == CheckpointSourceType.encounter
        ? null
        : (sourceId?.trim().isEmpty ?? true)
        ? throw StateError('Say which ${sourceType.name} the form is for.')
        : sourceId!.trim();
    final idx = _checkpointResponses.indexWhere(
      (r) =>
          r.formId == formId &&
          r.encounterId == encounterId &&
          r.sourceType == sourceType &&
          r.sourceId == source,
    );
    final existing = idx == -1 ? null : _checkpointResponses[idx];
    if (encounter.cancelledAt != null) {
      throw StateError('This visit was cancelled, so it takes no care prompts.');
    }
    if (finishing && encounter.dischargeDateTime != null) {
      if (existing?.isDone ?? false) {
        throw StateError(
          'This visit is closed, so a finished care prompt is not changed. '
          'Revert the discharge to reopen it, or mark it entered in error.',
        );
      }
      final owed = _checkpointDue(encounter).any(
        (d) =>
            d.formId == formId &&
            d.sourceType == sourceType &&
            d.sourceId == source,
      );
      if (!owed) {
        throw StateError(
          'This visit is closed, so it takes no new care prompts. Revert the '
          'discharge to reopen it.',
        );
      }
    }
    final seen = existing?.updatedAt;
    if (existing != null &&
        (basedOn == null ||
            seen == null ||
            (basedOn.difference(seen).inMicroseconds).abs() >= 1000)) {
      throw StateError(_checkpointResponseSavedSince);
    }
    return (encounter, source, idx, existing);
  }

  static const _checkpointResponseSavedSince =
      'Someone else saved this care prompt since you opened it. Close it and '
      'open it again to see their answers.';

  /// [row] as history keeps it once replaced (checkpoint_response_version).
  CheckpointResponseVersion _checkpointVersion(
    CheckpointFormResponse row,
    String reason,
    DateTime now,
  ) => CheckpointResponseVersion(
    values: row.values,
    formVersion: row.formVersion,
    snapshotName: row.snapshotName,
    snapshotFields: row.snapshotFields,
    status: row.status,
    reason: row.reason,
    enteredByName: row.enteredByName,
    enteredAt: row.enteredAt,
    signedByName: row.signedByName,
    signedAt: row.signedAt,
    replacedByName: _mockUserName,
    replacedAt: now,
    replacedReason: reason,
  );

  @override
  Future<String> waiveCheckpointForm({
    required String formId,
    required String encounterId,
    required String reason,
    CheckpointSourceType sourceType = CheckpointSourceType.encounter,
    String? sourceId,
    DateTime? basedOn,
  }) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final form = _checkpointForms.firstWhereOrNull((f) => f.id == formId);
    if (form == null) throw StateError('The form was not found.');
    final (encounter, source, idx, existing) = _checkpointWriteCheck(
      formId: formId,
      encounterId: encounterId,
      sourceType: sourceType,
      sourceId: sourceId,
      basedOn: basedOn,
      finishing: true,
    );
    final why = reason.trim();
    if (why.isEmpty) throw StateError('Say why the care prompt does not apply.');
    if (existing?.isSigned ?? false) {
      throw StateError(
        'A signed care prompt is amended or marked entered in error, not '
        'marked not applicable.',
      );
    }
    if (existing?.isWaived ?? false) {
      throw StateError('This care prompt is already marked not applicable.');
    }
    final due = _checkpointDue(encounter).any(
      (d) =>
          d.formId == formId &&
          d.sourceType == sourceType &&
          d.sourceId == source,
    );
    if (!due) {
      throw StateError('Only a care prompt that is due is marked not applicable.');
    }
    final now = DateTime.now();
    final response = CheckpointFormResponse(
      id: existing?.id ?? 'cpr_${now.microsecondsSinceEpoch}',
      formId: formId,
      formVersion: form.version,
      encounterId: encounterId,
      patientId: encounter.patientId,
      sourceType: sourceType,
      sourceId: source,
      snapshotName: form.name,
      snapshotFields: form.fields,
      status: CheckpointResponseStatus.waived,
      reason: why,
      enteredByName: _mockUserName,
      enteredAt: now,
      signedByName: _mockUserName,
      signedAt: now,
      amendedAt: existing?.amendedAt,
      afterClose: encounter.isClosed,
      updatedAt: now,
      history: [...?existing?.history],
    );
    if (existing == null) {
      _checkpointResponses.add(response);
    } else {
      _checkpointResponses[idx] = response;
    }
    return response.id;
  }

  @override
  Future<void> markCheckpointResponseInError({
    required String responseId,
    required String reason,
    DateTime? basedOn,
  }) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final found = _checkpointResponses.firstWhereOrNull(
      (r) => r.id == responseId,
    );
    if (found == null) throw StateError('The care prompt was not found.');
    final (_, _, idx, existing) = _checkpointWriteCheck(
      formId: found.formId,
      encounterId: found.encounterId,
      sourceType: found.sourceType,
      sourceId: found.sourceId,
      basedOn: basedOn,
      finishing: false,
    );
    final why = reason.trim();
    if (why.isEmpty) {
      throw StateError('Say why the care prompt was entered in error.');
    }
    if (existing!.isEnteredInError) {
      throw StateError('This care prompt is already marked entered in error.');
    }
    final now = DateTime.now();
    _checkpointResponses[idx] = CheckpointFormResponse(
      id: existing.id,
      formId: existing.formId,
      formVersion: existing.formVersion,
      encounterId: existing.encounterId,
      patientId: existing.patientId,
      sourceType: existing.sourceType,
      sourceId: existing.sourceId,
      snapshotName: existing.snapshotName,
      snapshotFields: existing.snapshotFields,
      status: CheckpointResponseStatus.enteredInError,
      reason: why,
      enteredByName: _mockUserName,
      enteredAt: now,
      amendedAt: existing.amendedAt,
      afterClose: existing.afterClose,
      updatedAt: now,
      history: [...existing.history, _checkpointVersion(existing, why, now)],
    );
  }

  /// Three of the forms 20261116100000 seeds, in English and Arabic.
  final RxList<ConsentTemplate> _consentTemplates = <ConsentTemplate>[
    const ConsentTemplate(
      id: 'ct_surgery_general',
      code: 'surgery_general',
      kind: ConsentKind.surgery,
      sortOrder: 10,
      title: {
        'en': 'Consent for surgery',
        'ar': 'الموافقة على العملية الجراحية',
      },
      body: {
        'en':
            'I have been told, in a language I understand, what operation is '
            'proposed, why it is needed, and what is likely to happen if I do '
            'not have it.\n\nI have been able to ask questions, and they have '
            'been answered. I understand that I can change my mind at any time '
            'before the operation.',
        'ar':
            'شُرح لي، بلغة أفهمها، ما هي العملية المقترحة، ولماذا هي ضرورية، '
            'وما الذي قد يحدث إذا لم أُجرِها.\n\nأُتيحت لي فرصة طرح الأسئلة، '
            'وتمت الإجابة عليها. وأفهم أنه يمكنني تغيير رأيي في أي وقت قبل '
            'العملية.',
      },
      risks: {
        'en': ['Bleeding', 'Infection of the wound', 'Needing another operation'],
        'ar': ['نزيف', 'التهاب الجرح', 'الحاجة إلى عملية أخرى'],
      },
    ),
    const ConsentTemplate(
      id: 'ct_amputation',
      code: 'amputation',
      kind: ConsentKind.amputation,
      sortOrder: 30,
      title: {'en': 'Consent for amputation', 'ar': 'الموافقة على بتر طرف'},
      body: {
        'en':
            'I have been told why the team recommends removing part of my '
            'limb, which part and at what level, what other options there '
            'are, and why they are not advised.',
        'ar':
            'شُرح لي لماذا يوصي الفريق بإزالة جزء من طرفي، وأي جزء وعلى أي '
            'مستوى، وما هي الخيارات الأخرى، ولماذا لا يُنصح بها.',
      },
      risks: {
        'en': ['Bleeding', 'Infection', 'Pain, including pain felt in the missing part of the limb'],
        'ar': ['نزيف', 'التهاب', 'ألم، بما في ذلك ألم يُحسّ به في الجزء المفقود من الطرف'],
      },
    ),
    const ConsentTemplate(
      id: 'ct_procedure_general',
      code: 'procedure_general',
      kind: ConsentKind.procedure,
      sortOrder: 50,
      title: {'en': 'Consent for a procedure', 'ar': 'الموافقة على إجراء طبي'},
      body: {
        'en':
            'I have been told what procedure is proposed, why it is needed, '
            'what it involves, and what other options there are.',
        'ar':
            'شُرح لي ما هو الإجراء المقترح، ولماذا هو ضروري، وما الذي يتضمنه، '
            'وما هي الخيارات الأخرى.',
      },
      risks: {
        'en': ['Pain', 'Bleeding', 'Infection'],
        'ar': ['ألم', 'نزيف', 'التهاب'],
      },
    ),
  ].obs;
  final RxList<ConsentRecord> _consents = <ConsentRecord>[].obs;
  int _consentSeq = 0;

  @override
  Stream<List<ConsentRecord>> getConsentsForEncountersStream(
    List<String> encounterIds,
  ) {
    final ids = encounterIds.toSet();
    return _createMockStream(
      _consents,
      (list) =>
          list.where((c) => ids.contains(c.encounterId)).toList()
            ..sort(ConsentRecord.compare),
    );
  }

  @override
  Future<int> getConsentOverrideConfirmHours() async => 24;

  /// As actions_guard_consent: a signed-in user's operation waits at pre-op
  /// check-in and wheels-in, and a procedure at being marked done, until a
  /// consent covers it. Nobody signed in (a seed, a bare test) is not held.
  void _holdForConsent(ClinicalAction order, String toStatus) {
    if (_mockUserId == null) return;
    final category = order.actionCategory.name;
    if (!ConsentStanding.holds(category, order.status, toStatus)) return;
    final standing = ConsentStanding.of(
      actionId: order.id,
      encounterId: order.encounterId,
      category: category,
      consents: _consents,
    );
    final refusal = standing.refusalFor(category);
    if (refusal != null) throw StateError(refusal);
  }

  @override
  Stream<List<ConsentTemplate>> getConsentTemplatesStream() =>
      _createMockStream(
        _consentTemplates,
        (list) => [...list]..sort(ConsentTemplate.compare),
      );

  @override
  Stream<List<ConsentRecord>> getEncounterConsentsStream(String encounterId) =>
      _createMockStream(
        _consents,
        (list) =>
            list.where((c) => c.encounterId == encounterId).toList()
              ..sort(ConsentRecord.compare),
      );

  @override
  Future<String> recordConsent(ConsentDraft draft) async {
    await Future.delayed(const Duration(milliseconds: 100));
    // As record_consent refuses them.
    final error = draft.error();
    if (error != null) throw StateError(error);
    if (_consents.any((c) => c.reference == draft.reference)) {
      throw StateError(
        'The reference ${draft.reference} is already used. Print a new form.',
      );
    }
    final encounter = _encounters.firstWhereOrNull(
      (e) => e.id == draft.encounterId,
    );
    if (encounter == null) throw StateError('The encounter was not found.');
    final prior = draft.withdrawsId == null
        ? null
        : _consents.firstWhereOrNull((c) => c.id == draft.withdrawsId);
    if (draft.outcome == ConsentOutcome.withdrawn) {
      if (prior == null || prior.patientId != encounter.patientId) {
        throw StateError(
          'The consent being withdrawn was not found for this patient.',
        );
      }
      if (_consents.any((c) => c.withdrawsId == prior.id)) {
        throw StateError('That consent has already been withdrawn.');
      }
    }
    final template = draft.templateId == null
        ? null
        : _consentTemplates.firstWhereOrNull((t) => t.id == draft.templateId);
    final lang = draft.language;
    if (prior == null && draft.templateId != null) {
      if (template == null) throw StateError('The consent form was not found.');
      if (lang == null || !template.title.containsKey(lang)) {
        throw StateError('The form "${template.name}" has no text in that language.');
      }
      final listed = template.risksIn(lang);
      if (draft.risksDiscussed.any((r) => !listed.contains(r))) {
        throw StateError('A risk ticked as discussed is not one the form lists.');
      }
    }
    final now = DateTime.now();
    final record = ConsentRecord(
      id: 'cn_${now.microsecondsSinceEpoch}',
      reference: draft.reference,
      patientId: encounter.patientId,
      encounterId: encounter.id,
      kind: prior?.kind ?? template?.kind ?? draft.kind ?? ConsentKind.other,
      templateId: prior?.templateId ?? template?.id,
      templateVersion: prior?.templateVersion ?? template?.version,
      language: prior?.language ?? (template == null ? null : lang),
      shownTitle: prior?.shownTitle ?? (lang == null ? null : template?.titleIn(lang)),
      shownBody: prior?.shownBody ?? (lang == null ? null : template?.bodyIn(lang)),
      shownRisks: prior?.shownRisks ??
          (lang == null ? const [] : template?.risksIn(lang) ?? const []),
      risksDiscussed: prior == null ? draft.risksDiscussed : const [],
      otherRisks: prior == null ? draft.otherRisks : null,
      procedureDescription:
          prior?.procedureDescription ?? draft.procedureDescription.trim(),
      actionIds: prior?.actionIds ?? draft.actionIds,
      coversSeries: prior?.coversSeries ?? template?.coversSeries ?? false,
      outcome: draft.outcome,
      withdrawsId: prior?.id,
      decisionMaker: draft.decisionMaker,
      decisionMakerName: draft.decisionMakerName,
      relationship: draft.relationship,
      capacityNote: draft.capacityNote,
      interpreterName: draft.interpreterName,
      method: draft.method,
      mark: draft.mark,
      witnessName: draft.witnessName,
      evidence: draft.evidence,
      emergencyReason: draft.emergencyReason,
      obtainedById: _mockUserId ?? 'mock',
      obtainedByName: _mockUserName,
      obtainedAt: now,
      seq: ++_consentSeq,
    );
    _consents.add(record);
    return record.id;
  }

  @override
  Future<void> cosignEmergencyConsent(String consentId) async {
    final idx = _consents.indexWhere((c) => c.id == consentId);
    if (idx == -1) throw StateError('The override was not found.');
    final c = _consents[idx];
    if (!c.isEmergency) {
      throw StateError('Only an emergency override is confirmed by a second doctor.');
    }
    if (c.cosignedAt != null) {
      throw StateError('This override has already been confirmed.');
    }
    if (c.obtainedById == (_mockUserId ?? 'mock')) {
      throw StateError(
        'A second doctor confirms the override, not the one who recorded it.',
      );
    }
    _consents[idx] = ConsentRecord.fromMap({
      ..._consentToMap(c),
      'cosignedByName': _mockUserName,
      'cosignedAt': DateTime.now().toIso8601String(),
    }, docId: c.id);
  }

  Map<String, dynamic> _consentToMap(ConsentRecord c) => {
    'reference': c.reference,
    'patientId': c.patientId,
    'encounterId': c.encounterId,
    'kind': c.kind.wire,
    'templateId': c.templateId,
    'templateVersion': c.templateVersion,
    'language': c.language,
    'textShown': {
      'title': c.shownTitle,
      'body': c.shownBody,
      'risks': c.shownRisks,
    },
    'risksDiscussed': c.risksDiscussed,
    'otherRisks': c.otherRisks,
    'procedureDescription': c.procedureDescription,
    'actionIds': c.actionIds,
    'coversSeries': c.coversSeries,
    'outcome': c.outcome.wire,
    'withdrawsId': c.withdrawsId,
    'decisionMaker': c.decisionMaker.wire,
    'decisionMakerName': c.decisionMakerName,
    'relationship': c.relationship,
    'capacityNote': c.capacityNote,
    'interpreterName': c.interpreterName,
    'method': c.method?.wire,
    'mark': c.mark?.wire,
    'witnessName': c.witnessName,
    'evidence': [for (final e in c.evidence) e.toWire()],
    'emergencyReason': c.emergencyReason,
    'obtainedBy': c.obtainedById,
    'obtainedByName': c.obtainedByName,
    'obtainedAt': c.obtainedAt?.toIso8601String(),
    'cosignedByName': c.cosignedByName,
    'cosignedAt': c.cosignedAt?.toIso8601String(),
    'seq': c.seq,
  };

  @override
  Stream<List<DrugProduct>> getDrugProductsStream() => _createMockStream(
        _drugProducts,
        (list) => [...list]..sort(DrugProduct.compare),
      );

  void _checkDrugIdentityFree(DrugProduct product) {
    if (_drugProducts.any((p) => p.id != product.id && p.identityKey == product.identityKey)) {
      throw StateError('${product.label} is already in the formulary.');
    }
  }

  /// [product] with its drug's id, name and class, as
  /// drug_products_link_drug saves it: one saved by name is linked to the
  /// drug of that name, made if there is none.
  DrugProduct _linkedToDrug(DrugProduct product) {
    var drug = product.drugId == null
        ? _drugs.firstWhereOrNull((d) => d.key == product.drugKey)
        : _drugs.firstWhereOrNull((d) => d.id == product.drugId);
    if (drug == null) {
      if (product.drugId != null) throw StateError('Drug ${product.drugId} is not in the formulary.');
      drug = Drug(
        id: 'drug_${DateTime.now().microsecondsSinceEpoch}',
        name: product.genericName.trim(),
        therapeuticClass: product.therapeuticClass,
        createdAt: DateTime.now(),
      );
      _drugs.add(drug);
    }
    return product.copyWith(drugId: drug.id, genericName: drug.name, therapeuticClass: drug.therapeuticClass);
  }

  @override
  Future<String> addDrugProduct(DrugProduct product) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _checkDrugIdentityFree(product);
    final id = product.id.isEmpty ? 'dp_${DateTime.now().microsecondsSinceEpoch}' : product.id;
    _drugProducts.add(_linkedToDrug(product).copyWith(id: id, createdAt: product.createdAt ?? DateTime.now()));
    return id;
  }

  @override
  Future<void> updateDrugProduct(DrugProduct product) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _checkDrugIdentityFree(product);
    final idx = _drugProducts.indexWhere((p) => p.id == product.id);
    if (idx == -1) throw StateError('Product ${product.id} is not in the formulary.');
    // drug_products_guard_controlled (20261220200006).
    if (_drugProducts[idx].isControlled && !product.isControlled) {
      throw StateError('A controlled drug stops being controlled through its own step, with a reason and a witness.');
    }
    _drugProducts[idx] = _linkedToDrug(product);
  }

  @override
  Stream<List<Drug>> getDrugsStream() => _createMockStream(
        _drugs,
        (list) => [...list]..sort((a, b) => a.key.compareTo(b.key)),
      );

  void _checkDrugNameFree(Drug drug) {
    if (_drugs.any((d) => d.id != drug.id && d.key == drug.key)) {
      throw StateError('${drug.name.trim()} is already in the formulary.');
    }
  }

  @override
  Future<String> addDrug(Drug drug) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _checkDrugNameFree(drug);
    final id = drug.id.isEmpty ? 'drug_${DateTime.now().microsecondsSinceEpoch}' : drug.id;
    _drugs.add(drug.copyWith(id: id, name: drug.name.trim(), createdAt: drug.createdAt ?? DateTime.now()));
    return id;
  }

  @override
  Future<void> updateDrug(Drug drug) async {
    await Future.delayed(const Duration(milliseconds: 100));
    _checkDrugNameFree(drug);
    final idx = _drugs.indexWhere((d) => d.id == drug.id);
    if (idx == -1) throw StateError('Drug ${drug.id} is not in the formulary.');
    _drugs[idx] = drug.copyWith(name: drug.name.trim());
    // drugs_cascade_to_products: its products follow its name and class.
    for (var i = 0; i < _drugProducts.length; i++) {
      final p = _drugProducts[i];
      if (p.drugId == drug.id) {
        _drugProducts[i] = p.copyWith(genericName: drug.name.trim(), therapeuticClass: drug.therapeuticClass);
      }
    }
  }

  @override
  Stream<List<Allergen>> getAllergensStream() => _createMockStream(
        _allergens,
        (list) => [...list]..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
      );

  @override
  Stream<List<AllergenCrossReactivity>> getAllergenCrossReactivityStream() =>
      _createMockStream(_allergenCrossRules, (list) => [...list]);

  @override
  Stream<Map<String, List<String>>> getDrugProductAllergensStream() =>
      _createMockStream(_drugProductAllergens, (list) => [...list]).map((rows) {
        final byProduct = <String, List<String>>{};
        for (final (productId, code) in rows) {
          (byProduct[productId] ??= []).add(code);
        }
        return byProduct;
      });

  @override
  Future<void> setDrugProductAllergens(String drugProductId, List<String> codes) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final known = {for (final a in _allergens) a.code};
    final unknown = codes.where((c) => !known.contains(c)).toList();
    if (unknown.isNotEmpty) throw ArgumentError('Unknown allergen ${unknown.first}.');
    final product = _drugProducts.firstWhereOrNull((p) => p.id == drugProductId);
    if (product == null) throw StateError('No formulary product $drugProductId.');
    // What the drug has stays on the drug.
    final drugHas = {for (final r in _drugAllergens) if (r.$1 == product.drugId) r.$2};
    _drugProductAllergens
      ..removeWhere((r) => r.$1 == drugProductId)
      ..addAll({for (final c in codes) if (!drugHas.contains(c)) (drugProductId, c)});
  }

  @override
  Stream<Map<String, List<String>>> getDrugAllergensStream() =>
      _createMockStream(_drugAllergens, (list) => [...list]).map((rows) {
        final byDrug = <String, List<String>>{};
        for (final (drugId, code) in rows) {
          (byDrug[drugId] ??= []).add(code);
        }
        return byDrug;
      });

  @override
  Future<void> setDrugAllergens(String drugId, List<String> codes) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final known = {for (final a in _allergens) a.code};
    final unknown = codes.where((c) => !known.contains(c)).toList();
    if (unknown.isNotEmpty) throw ArgumentError('Unknown allergen ${unknown.first}.');
    if (!_drugs.any((d) => d.id == drugId)) throw StateError('No drug $drugId.');
    _drugAllergens
      ..removeWhere((r) => r.$1 == drugId)
      ..addAll({for (final c in codes) (drugId, c)});
    // Its forms need not repeat them.
    final forms = {for (final p in _drugProducts) if (p.drugId == drugId) p.id};
    _drugProductAllergens.removeWhere((r) => forms.contains(r.$1) && codes.contains(r.$2));
  }

  void _checkAllergenParent(Allergen allergen) {
    final parent = allergen.parentCode;
    if (parent == null) return;
    final byCode = {for (final a in _allergens) a.code: a};
    if (!byCode.containsKey(parent)) throw StateError('No allergen $parent to sit under.');
    for (String? c = parent; c != null; c = byCode[c]?.parentCode) {
      if (c == allergen.code) {
        throw StateError('${allergen.name} cannot sit under $parent: that would make a loop.');
      }
    }
  }

  @override
  Future<void> addAllergen(Allergen allergen) async {
    await Future.delayed(const Duration(milliseconds: 50));
    if (_allergens.any((a) => a.code == allergen.code)) {
      throw StateError('${allergen.code} is already in the catalog.');
    }
    _checkAllergenParent(allergen);
    _allergens.add(allergen.copyWith(history: const []));
  }

  @override
  Future<void> updateAllergen(Allergen allergen) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final idx = _allergens.indexWhere((a) => a.code == allergen.code);
    if (idx == -1) throw StateError('${allergen.code} is not in the catalog.');
    _checkAllergenParent(allergen);
    _allergens[idx] = allergen.copyWith(history: const []);
  }

  // --- The complaint list, as 20261231100000 keeps it ----------------------

  @override
  Stream<List<PresentingComplaint>> getPresentingComplaintsStream() =>
      _createMockStream(_presentingComplaints, (list) => [...list]);

  @override
  Stream<List<ComplaintModuleLink>> getComplaintModuleLinksStream() =>
      _createMockStream(_complaintModuleLinks, (list) => [...list]);

  @override
  Future<void> addPresentingComplaint(PresentingComplaint complaint) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final problem = PresentingComplaint.codeProblem(complaint.code);
    if (problem != null) throw ArgumentError(problem);
    if (_presentingComplaints.any((c) => c.code == complaint.code)) {
      throw StateError('${complaint.code} is already on the list.');
    }
    _presentingComplaints.add(complaint);
  }

  @override
  Future<void> updatePresentingComplaint(PresentingComplaint complaint) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final idx = _presentingComplaints.indexWhere((c) => c.code == complaint.code);
    if (idx == -1) throw StateError('${complaint.code} is not on the list.');
    _presentingComplaints[idx] = complaint;
  }

  @override
  Future<void> setComplaintModuleLinks(String complaintCode, List<ComplaintModuleLink> links) async {
    await Future.delayed(const Duration(milliseconds: 50));
    if (links.any((l) => l.moduleKey == ClinicalModule.mhpss.wire && l.mode == ComplaintModuleMode.attach)) {
      throw ArgumentError('A complaint never adds MHPSS; it may suggest it.');
    }
    _complaintModuleLinks.assignAll([
      ..._complaintModuleLinks.where((l) => l.complaintCode != complaintCode),
      for (final l in links)
        ComplaintModuleLink(complaintCode: complaintCode, moduleKey: l.moduleKey, mode: l.mode),
    ]);
  }

  // --- Patient allergies, as 20260928100000's triggers keep them ---------

  AllergyCatalog get _mockAllergyCatalog => AllergyCatalog(
        allergens: _allergens,
        crossRules: _allergenCrossRules,
        productAllergens: DrugFormulary.allergensByProduct(
          _drugProducts,
          drugAllergens: _drugAllergens.fold<Map<String, List<String>>>({}, (byDrug, row) {
            (byDrug[row.$1] ??= []).add(row.$2);
            return byDrug;
          }),
          productAllergens: _drugProductAllergens.fold<Map<String, List<String>>>({}, (byProduct, row) {
            (byProduct[row.$1] ??= []).add(row.$2);
            return byProduct;
          }),
        ),
      );

  String? get _mockUserName =>
      Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.name : null;

  String? get _mockUserId =>
      Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.uid : null;

  /// has_permission: what the signed-in user's role allows. With nobody
  /// signed in (a unit test of the data alone) everything is allowed.
  bool _mockCan(String permission) {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    if (user == null) return true;
    final role = MockAuthService.mockRoles.firstWhereOrNull((r) => r.id == user.role);
    return role?.permissions.contains(permission) ?? false;
  }

  /// Refuses as the database does when [permission] is missing.
  void _requireCan(String permission, String what) {
    if (!_mockCan(permission)) throw StateError('You do not have permission to $what.');
  }

  /// refresh_patient_allergy_summary: the status, the high-risk flag and the
  /// summary text follow the rows.
  void _refreshAllergySummary(String patientId) {
    final idx = _patients.indexWhere((p) => p.id == patientId);
    if (idx == -1) return;
    final p = _patients[idx];
    final profile = PatientAllergyProfile(
      status: p.allergyStatus,
      entries: _patientAllergies.where((a) => a.patientId == patientId).toList(),
    );
    final text = profile.summaryText;
    final status = profile.effectiveStatus;
    final high = profile.active.any((a) => a.isSevereHistory);
    if (p.allergies == text && p.allergyStatus == status && p.allergyHighRisk == high) return;
    _patients[idx] = Patient.fromMap({
      ...p.toMap(),
      'allergies': text,
      'allergyStatus': status.name,
      'allergyHighRisk': high,
    }, docId: p.id);
  }

  /// import_legacy_allergies: free text a client wrote becomes unverified
  /// rows, skipping whatever is already on the record in any state.
  void _importAllergyText(String patientId, String? text) {
    if (text == null || text.trim().isEmpty) return;
    final parsed = LegacyAllergyParser.parse(text, patientId: patientId, catalog: _mockAllergyCatalog);
    for (final row in parsed.rows) {
      final existing = _patientAllergies.where((a) => a.patientId == patientId);
      if (LegacyAllergyParser.alreadyRecorded(row, existing)) continue;
      _patientAllergies.add(row.copyWith(
        id: 'pa_${DateTime.now().microsecondsSinceEpoch}_${_patientAllergies.length}',
        history: [
          {'at': DateTime.now().toIso8601String(), 'byName': row.recordedByName, 'action': 'recorded'},
        ],
      ));
    }
    final idx = _patients.indexWhere((p) => p.id == patientId);
    final hasDrug = _patientAllergies.any((a) => a.patientId == patientId && a.countsForChecking && a.isDrugOrUnknownKind);
    if (parsed.negative && !hasDrug && idx != -1 && _patients[idx].allergyStatus == PatientAllergyStatus.unknown) {
      _patients[idx] = _patients[idx].copyWith(allergyStatus: PatientAllergyStatus.nkda);
    }
  }

  /// patient_allergies_guard: what a save may and may not do.
  PatientAllergy _guardAllergy(PatientAllergy a, {PatientAllergy? old}) {
    if (old != null && old.verificationStatus == AllergyVerificationStatus.enteredInError) {
      throw StateError('An allergy entered in error cannot be changed.');
    }
    if (old != null && old.patientId != a.patientId) {
      throw StateError('An allergy cannot be moved to another patient.');
    }
    if (old == null && a.verificationStatus == AllergyVerificationStatus.enteredInError) {
      throw StateError('A new allergy cannot be entered in error.');
    }
    final turningOff = a.verificationStatus == AllergyVerificationStatus.refuted ||
        a.verificationStatus == AllergyVerificationStatus.enteredInError ||
        a.clinicalStatus != AllergyClinicalStatus.active;
    final changedState = old == null ||
        old.verificationStatus != a.verificationStatus ||
        old.clinicalStatus != a.clinicalStatus;
    if (turningOff && changedState && (a.statusReason ?? '').trim().isEmpty) {
      throw StateError('Say why this allergy is ${a.verificationStatus == AllergyVerificationStatus.refuted ? 'refuted' : a.verificationStatus == AllergyVerificationStatus.enteredInError ? 'entered in error' : a.clinicalStatus.name}.');
    }
    var row = a;
    final code = a.allergenCode;
    if (code != null && (old == null || old.allergenCode != code)) {
      final allergen = _mockAllergyCatalog.byCode(code);
      if (allergen == null) throw ArgumentError('Unknown allergen $code.');
      row = row.copyWith(substance: allergen.name, category: LegacyAllergyParser.categoryOf(allergen.kind));
    }
    if (row.countsForChecking &&
        _patientAllergies.any((e) =>
            e.id != row.id &&
            e.patientId == row.patientId &&
            e.countsForChecking &&
            (row.allergenCode != null
                ? e.allergenCode == row.allergenCode
                : e.allergenCode == null && e.substance.trim().toLowerCase() == row.substance.trim().toLowerCase()))) {
      throw StateError('${row.substance} is already on the record.');
    }
    final verifying = (old == null || old.verificationStatus != row.verificationStatus) &&
        (row.verificationStatus == AllergyVerificationStatus.confirmed ||
            row.verificationStatus == AllergyVerificationStatus.refuted);
    if (verifying) {
      row = row.copyWith(verifiedAt: DateTime.now(), verifiedByName: _mockUserName);
    }
    return row;
  }

  @override
  Stream<List<PatientAllergy>> getPatientAllergiesStream(String patientId) => _createMockStream(
        _patientAllergies,
        (list) => list.where((a) => a.patientId == patientId).toList()
          ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt)),
      );

  @override
  Future<List<PatientAllergy>> getPatientAllergiesOnce(String patientId) async =>
      _patientAllergies.where((a) => a.patientId == patientId).toList();

  @override
  Future<String> addPatientAllergy(PatientAllergy allergy) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final id = 'pa_${DateTime.now().microsecondsSinceEpoch}';
    final row = _guardAllergy(allergy.copyWith(id: id)).copyWith(
      history: [
        {'at': DateTime.now().toIso8601String(), 'byId': _mockUserId, 'byName': _mockUserName, 'action': 'recorded'},
      ],
    );
    _patientAllergies.add(PatientAllergy.fromMap({
      ...row.toMap(),
      'recordedById': allergy.recordedById ?? _mockUserId,
      'recordedByName': allergy.recordedByName ?? _mockUserName,
    }, docId: id));
    _refreshAllergySummary(allergy.patientId);
    return id;
  }

  @override
  Future<void> updatePatientAllergy(PatientAllergy allergy) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final idx = _patientAllergies.indexWhere((a) => a.id == allergy.id);
    if (idx == -1) throw StateError('No allergy ${allergy.id}.');
    final old = _patientAllergies[idx];
    final row = _guardAllergy(allergy, old: old);
    final changes = <String, dynamic>{};
    final before = old.toMap(), after = row.toMap();
    for (final k in after.keys) {
      if (const {'history', 'updatedAt', 'verifiedAt', 'verifiedByName'}.contains(k)) continue;
      if ('${before[k]}' != '${after[k]}') changes[k] = {'from': before[k], 'to': after[k]};
    }
    _patientAllergies[idx] = PatientAllergy.fromMap({
      ...after,
      // What was recorded, and by whom, is not the editor's to rewrite.
      'recordedAt': before['recordedAt'],
      'recordedById': before['recordedById'],
      'recordedByName': before['recordedByName'],
      'legacyText': before['legacyText'],
      'updatedAt': DateTime.now().toIso8601String(),
      'history': [
        ...old.history,
        if (changes.isNotEmpty)
          {
            'at': DateTime.now().toIso8601String(),
            'byId': _mockUserId,
            'byName': _mockUserName,
            'action': 'updated',
            'reason': row.statusReason,
            'changes': changes,
          },
      ],
    }, docId: old.id);
    _refreshAllergySummary(allergy.patientId);
  }

  @override
  Future<void> setPatientAllergyStatus(String patientId, PatientAllergyStatus status) async {
    await Future.delayed(const Duration(milliseconds: 50));
    if (status == PatientAllergyStatus.hasAllergies) {
      throw ArgumentError('The status is unknown or nkda; record an allergy to say there is one.');
    }
    if (status == PatientAllergyStatus.nkda &&
        _patientAllergies.any((a) => a.patientId == patientId && a.countsForChecking && a.isDrugOrUnknownKind)) {
      throw StateError(
          'This patient has a drug allergy on the record. Refute or inactivate it before recording NKDA.');
    }
    final idx = _patients.indexWhere((p) => p.id == patientId);
    if (idx == -1) throw StateError('No patient $patientId.');
    _patients[idx] = _patients[idx].copyWith(
      allergyStatus: status,
      allergyReviewedAt: DateTime.now(),
      allergyReviewedById: _mockUserId,
      allergyReviewedByName: _mockUserName,
    );
    _refreshAllergySummary(patientId);
  }

  @override
  Future<void> reviewPatientAllergies(String patientId) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final idx = _patients.indexWhere((p) => p.id == patientId);
    if (idx == -1) throw StateError('No patient $patientId.');
    _patients[idx] = _patients[idx].copyWith(
      allergyReviewedAt: DateTime.now(),
      allergyReviewedById: _mockUserId,
      allergyReviewedByName: _mockUserName,
    );
  }

  final RxList<PatientHistoryEntry> _historyEntries = <PatientHistoryEntry>[].obs;
  final RxList<PatientHistoryReview> _historyReviews = <PatientHistoryReview>[].obs;
  HistoryReviewPolicy _historyPolicy = const HistoryReviewPolicy();

  @override
  Stream<List<PatientHistoryEntry>> getPatientHistoryEntriesStream(String patientId) =>
      _watchWhere(_historyEntries, (e) => e.patientId == patientId);

  @override
  Stream<List<PatientHistoryReview>> getPatientHistoryReviewsStream(String patientId) =>
      _watchWhere(_historyReviews, (r) => r.patientId == patientId);

  @override
  Stream<List<SurgeryActionOrder>> getSurgeriesForPatientStream(String patientId) =>
      _watchWhere(_surgicalRecords, (s) => s.patientId == patientId);

  @override
  Future<String> savePatientHistoryEntry(PatientHistoryEntry entry, {String? encounterId}) async {
    if (entry.summary.trim().isEmpty) throw StateError('Say what it is.');
    final idx = entry.id.isEmpty ? -1 : _historyEntries.indexWhere((e) => e.id == entry.id);
    final id = idx == -1 ? _mockId('hist') : entry.id;
    final saved = PatientHistoryEntry(
      id: id,
      patientId: entry.patientId,
      encounterId: idx == -1 ? encounterId : _historyEntries[idx].encounterId ?? encounterId,
      section: entry.section,
      summary: entry.summary.trim(),
      occurredOn: entry.occurredOn,
      occurredPrecision: entry.occurredPrecision,
      occurredNote: entry.occurredNote,
      source: entry.source,
      status: entry.status,
      statusReason: entry.statusReason,
      details: entry.details,
      notes: entry.notes,
      recordedByName: idx == -1 ? _mockUserName : _historyEntries[idx].recordedByName,
      recordedAt: idx == -1 ? DateTime.now() : _historyEntries[idx].recordedAt,
      updatedByName: _mockUserName,
      updatedAt: DateTime.now(),
    );
    if (idx == -1) {
      _historyEntries.add(saved);
    } else {
      _historyEntries[idx] = saved;
    }
    return id;
  }

  @override
  Future<void> strikePatientHistoryEntry(String entryId, String reason) async {
    if (reason.trim().isEmpty) throw StateError('Say why the entry is struck out.');
    final idx = _historyEntries.indexWhere((e) => e.id == entryId);
    if (idx == -1) throw StateError('No history entry $entryId.');
    final e = _historyEntries[idx];
    _historyEntries[idx] = PatientHistoryEntry(
      id: e.id,
      patientId: e.patientId,
      encounterId: e.encounterId,
      section: e.section,
      summary: e.summary,
      occurredOn: e.occurredOn,
      occurredPrecision: e.occurredPrecision,
      occurredNote: e.occurredNote,
      source: e.source,
      status: HistoryEntryStatus.enteredInError,
      statusReason: reason.trim(),
      details: e.details,
      notes: e.notes,
      recordedByName: e.recordedByName,
      recordedAt: e.recordedAt,
      updatedByName: _mockUserName,
      updatedAt: DateTime.now(),
    );
  }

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
  }) {
    final now = DateTime.now();
    return addDiagnosis(DiagnosisModel(
      id: '',
      patientId: patientId,
      scope: DiagnosisScope.chronicProblem,
      diagnosisName: name.trim(),
      icd10Code: icd10Code,
      icd10Title: icd10Title,
      stage: DiagnosisStage.chronicCondition,
      status: resolved ? DiagnosisClinicalStatus.resolved : DiagnosisClinicalStatus.active,
      priority: DiagnosisPriority.secondary,
      isPrimary: false,
      onsetDate: onsetDate,
      notes: notes,
      reportedSource: source.wire,
      diagnosedById: _mockUserId ?? '',
      diagnosedByName: _mockUserName ?? 'Staff',
      createdAt: now,
      updatedAt: now,
    ));
  }

  @override
  Future<void> reviewPatientHistory(
    String patientId,
    Set<HistorySection> sections, {
    String? encounterId,
    Set<HistorySection> nothingToReport = const {},
  }) async {
    if (sections.isEmpty) throw StateError('Name the sections reviewed.');
    for (final s in sections) {
      if (s == HistorySection.allergies) {
        await reviewPatientAllergies(patientId);
        continue;
      }
      _historyReviews.add(PatientHistoryReview(
        id: _mockId('hrev'),
        patientId: patientId,
        encounterId: encounterId,
        section: s,
        nothingToReport: nothingToReport.contains(s),
        reviewedByName: _mockUserName,
        reviewedAt: DateTime.now(),
      ));
    }
  }

  @override
  Future<HistoryReviewPolicy> getHistoryReviewPolicy() async => _historyPolicy;

  final RxList<MedicationReconciliation> _reconciliations = <MedicationReconciliation>[].obs;

  @override
  Stream<List<MedicationReconciliation>> getMedicationReconciliationsStream(String encounterId) =>
      _watchWhere(_reconciliations, (r) => r.encounterId == encounterId);

  @override
  Future<void> recordMedicationReconciliation(
    String encounterId,
    ReconciliationKind kind,
    List<ReconciledMedicine> decisions, {
    String? note,
  }) async {
    final enc = _encounters.firstWhereOrNull((e) => e.id == encounterId);
    if (enc == null) throw StateError('No visit $encounterId.');
    final taking = _historyEntries.where((e) =>
        e.patientId == enc.patientId &&
        e.section == HistorySection.medications &&
        e.status == HistoryEntryStatus.active);
    final decided = {for (final d in decisions) d.entryId};
    final missing = taking.where((e) => !decided.contains(e.id)).map((e) => e.summary).toList();
    if (missing.isNotEmpty) throw StateError('Decide each home medicine: ${missing.join(', ')} is not decided.');
    final named = <ReconciledMedicine>[];
    for (final d in decisions) {
      final i = _historyEntries.indexWhere((e) => e.id == d.entryId);
      if (i == -1) throw StateError('That home medicine is not one this patient is taking.');
      named.add(ReconciledMedicine(entryId: d.entryId, medicine: _historyEntries[i].summary, decision: d.decision, note: d.note));
      if (d.decision == ReconciliationDecision.stop) {
        await savePatientHistoryEntry(PatientHistoryEntry(
          id: d.entryId,
          patientId: enc.patientId,
          section: HistorySection.medications,
          summary: _historyEntries[i].summary,
          details: _historyEntries[i].details,
          source: _historyEntries[i].source,
          status: HistoryEntryStatus.inactive,
          statusReason: 'Stopped at ${kind.wire}${d.note == null ? '' : ': ${d.note}'}',
        ));
      }
    }
    _reconciliations.add(MedicationReconciliation(
      id: _mockId('mrec'),
      patientId: enc.patientId,
      encounterId: encounterId,
      kind: kind,
      decisions: named,
      note: note,
      completedByName: _mockUserName,
      completedAt: DateTime.now(),
    ));
    await reviewPatientHistory(enc.patientId, {HistorySection.medications}, encounterId: encounterId);
  }

  @override
  Future<ClinicalEntry?> getLatestHistoryNote(String patientId) async {
    final notes = _clinicalEntries
        .where((e) =>
            e.patientId == patientId &&
            e.status == ClinicalNoteStatus.signed &&
            (e.type == ClinicalEntryType.initialAssessment || e.type == ClinicalEntryType.fullHxEx))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return notes.firstOrNull;
  }

  @override
  Future<void> setHistoryReviewDays(Map<HistorySection, int> days) async {
    _historyPolicy = HistoryReviewPolicy({
      for (final s in HistorySection.values) s: days[s] ?? _historyPolicy.daysFor(s),
    });
  }

  /// The merge's step 8c for allergies, with the guard's fold: an allergy
  /// the target already has goes inactive, its reactions and the worse
  /// criticality carried onto the target's row.
  void _moveAllergiesOnMerge(String sourceId, String targetId) {
    int critRank(AllergyCriticality c) => switch (c) {
          AllergyCriticality.high => 3,
          AllergyCriticality.unableToAssess => 2,
          AllergyCriticality.low => 1,
        };
    for (var i = 0; i < _patientAllergies.length; i++) {
      final r = _patientAllergies[i];
      if (r.patientId != sourceId) continue;
      var moved = r.copyWith(patientId: targetId);
      if (r.countsForChecking) {
        final t = _patientAllergies.indexWhere((e) =>
            e.patientId == targetId &&
            e.countsForChecking &&
            (r.allergenCode != null
                ? e.allergenCode == r.allergenCode
                : e.allergenCode == null && e.substance.trim().toLowerCase() == r.substance.trim().toLowerCase()));
        if (t != -1) {
          final target = _patientAllergies[t];
          final severities = [target.severity, r.severity];
          _patientAllergies[t] = target.copyWith(
            criticality: critRank(r.criticality) > critRank(target.criticality) ? r.criticality : null,
            severity: severities.contains(AllergySeverity.severe)
                ? AllergySeverity.severe
                : severities.contains(AllergySeverity.moderate)
                    ? AllergySeverity.moderate
                    : (target.severity ?? r.severity),
            reactions: {...target.reactions, ...r.reactions}.toList()..sort((a, b) => a.name.compareTo(b.name)),
            verificationStatus: r.verificationStatus == AllergyVerificationStatus.confirmed
                ? AllergyVerificationStatus.confirmed
                : null,
          );
          moved = moved.copyWith(
            clinicalStatus: AllergyClinicalStatus.inactive,
            statusReason: 'Folded into the same allergy on the record it was merged into',
          );
        }
      }
      _patientAllergies[i] = moved;
    }
    _refreshAllergySummary(sourceId);
    _refreshAllergySummary(targetId);
  }

  @override
  Stream<List<MedicationOrder>> getActiveMedicationOrdersStream() => _createMockStream(
        _medicationOrders,
        (list) => list
            .where((o) => o.isLive || (o.supply?.hasStock ?? false))
            .toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );

  /// A new order as medication_orders_before_insert stores it: the
  /// pharmacy's starting check, and, for a regimen change, the supply on
  /// the ward, moved from the order it replaces.
  /// medication_orders_allergy_gate (20260930100000): every new order is
  /// checked against the allergy record; what its parent already accepted
  /// is not asked again. Refuses with fromServer, as the database does, or
  /// returns the order with the snapshot the database would keep.
  MedicationOrder _allergyGate(MedicationOrder order) {
    if (order.therapyCategory == TherapyCategory.bloodProduct) return order;
    final conflicts = AllergyConflictEngine.check(
      catalog: _mockAllergyCatalog,
      allergies: _patientAllergies.where((a) => a.patientId == order.patientId),
      drug: DrugUnderCheck(
        drugProductId: order.drugProductId,
        medicationName: order.medicationName,
        genericName: order.genericName,
      ),
    );
    final parent = order.parentOrderId == null
        ? null
        : _medicationOrders.firstWhereOrNull((o) => o.id == order.parentOrderId);
    final unaccepted = AllergyConflictEngine.unacknowledged(
      conflicts,
      AllergyConflictEngine.snapshotOf(parent?.allergyConflicts ?? const []),
    );
    if (AllergyConflictEngine.overrideProblem(unaccepted, order.allergyOverrideReason) != null) {
      throw AllergyConflictException(order.medicationName, unaccepted, fromServer: true);
    }
    final checked = order.copyWith(
      allergyConflicts: [for (final c in conflicts) c.toJson()],
      allergyCheckedAt: DateTime.now(),
    );
    return unaccepted.isEmpty
        ? checked.copyWith(clearAllergyOverride: true)
        : checked.copyWith(
            allergyOverrideReason: order.allergyOverrideReason!.trim(),
            allergyOverrideById: _mockUserId,
          );
  }

  MedicationOrder _asNewOrder(MedicationOrder order) {
    order = _allergyGate(order);
    // medication_orders_log_allergy_override: the override on the trail,
    // written by the database, once.
    final overrideReason = order.allergyOverrideReason;
    if (overrideReason != null) {
      _medicationOrderActions.add(MedicationOrderActionLog(
        id: 'log_allergy_${DateTime.now().microsecondsSinceEpoch}',
        medicationOrderId: order.id,
        medicationName: order.medicationName,
        actionType: MedicationOrderActionType.allergyOverride,
        performedById: order.allergyOverrideById,
        performedAt: DateTime.now(),
        reason: overrideReason,
        notes: 'Prescribed despite the allergy record: ${[
          for (final c in AllergyConflictEngine.snapshotOf(order.allergyConflicts))
            if (c.tier != AllergyConflictTier.info) '${c.substance} (${c.tier.name})',
        ].join(', ')}',
        planId: order.planId.isEmpty ? null : order.planId,
      ));
    }
    MedicationSupply? supply;
    final parentIdx = order.parentOrderId == null
        ? -1
        : _medicationOrders.indexWhere((o) => o.id == order.parentOrderId);
    if (parentIdx != -1) {
      final parentSupply = _medicationOrders[parentIdx].supply;
      if (parentSupply != null && parentSupply.hasStock) {
        supply = parentSupply;
        _medicationOrders[parentIdx] = _medicationOrders[parentIdx].copyWith(supply: parentSupply.emptied());
      }
    }
    return order.copyWith(
      verificationStatus: VerificationStatus.initialFor(order),
      verifiedBy: null,
      verifiedById: null,
      verifiedAt: null,
      verificationNote: null,
      supply: supply,
    );
  }

  @override
  Future<void> verifyMedicationOrder({
    required String orderId,
    required VerificationStatus status,
    String? note,
    String? performedBy,
    String? performedById,
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('verify_medication_order', 'verify medication orders');
    if (status != VerificationStatus.verified && status != VerificationStatus.queried) {
      throw ArgumentError.value(status, 'status', 'A check is either verified or queried');
    }
    final trimmed = note?.trim();
    final cleanNote = trimmed == null || trimmed.isEmpty ? null : trimmed;
    if (status == VerificationStatus.queried && cleanNote == null) {
      throw StateError('A query needs a question for the prescriber.');
    }
    final idx = _medicationOrders.indexWhere((o) => o.id == orderId);
    if (idx == -1) throw StateError('Medication order $orderId was not found.');
    final order = _medicationOrders[idx];
    if (order.status != MedicationOrderStatus.active && order.status != MedicationOrderStatus.onHold) {
      throw StateError(
          'Only an active or held order can be checked; this one is ${order.status.displayName.toLowerCase()}.');
    }
    final me = performedById ?? _mockUserId;
    if (me != null && _prescriberOf[orderId] == me) {
      throw StateError('You prescribed this order; another pharmacist checks it.');
    }
    final now = DateTime.now();
    _medicationOrders[idx] = order.copyWith(
      verificationStatus: status,
      verifiedBy: performedBy,
      verifiedById: performedById,
      verifiedAt: now,
      verificationNote: cleanNote,
    );
    _medicationOrderActions.add(MedicationOrderActionLog(
      id: 'moa_${now.microsecondsSinceEpoch}',
      medicationOrderId: orderId,
      medicationName: order.medicationName,
      actionType: status == VerificationStatus.verified
          ? MedicationOrderActionType.verify
          : MedicationOrderActionType.query,
      performedById: performedById,
      performedAt: now,
      notes: cleanNote,
      planId: order.planId,
    ));
  }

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
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('dispense_medication', 'dispense medication');
    final isReturn = kind == DispenseKind.returned;
    if (quantity < 0 || (quantity == 0 && !(isReturn && settle))) {
      throw StateError('Enter a quantity above zero.');
    }
    if (daysSupply != null && daysSupply <= 0) throw StateError('Days covered must be above zero.');
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final idx = _medicationOrders.indexWhere((o) => o.id == orderId);
    if (idx == -1) throw StateError('Medication order $orderId was not found.');
    final order = _medicationOrders[idx];

    // The batches this order, or the one it replaced, was supplied from
    // (20261220200004).
    final lineage = _orderLineage(order);
    final eventIds = {
      for (final e in _dispenseEvents)
        if (lineage.contains(e.medicationOrderId) && e.kind != DispenseKind.returned) e.id,
    };
    final issuedBatches = {
      for (final m in _stockMovements)
        if (m.kind == StockMovementKind.dispense && eventIds.contains(m.referenceId)) m.stockItemId,
    };
    final unfit = isReturn && !reusable;
    final unfitWhy = unfitReason?.trim() ?? '';
    if (unfit) {
      if (unfitWhy.isEmpty) throw StateError('Say why it cannot be used again.');
      if (stockItemId != null) throw StateError('A return that cannot be used again goes into no batch.');
    }

    StockItem? item;
    if (stockItemId != null) {
      final itemIdx = _stockItems.indexWhere((i) => i.id == stockItemId);
      if (itemIdx == -1) throw StateError('Stock batch $stockItemId was not found.');
      item = _stockItems[itemIdx];
      if (order.drugProductId == null) {
        throw StateError('This order names no formulary product; it is supplied without a pharmacy batch.');
      }
      if (item.drugProductId != order.drugProductId) {
        throw StateError('That batch is a different product from the one prescribed.');
      }
      if (!item.isPharmacy) {
        throw StateError('Batch ${item.batchNumber} is on ${item.location}, not in the pharmacy.');
      }
      if (isReturn) {
        if (!issuedBatches.contains(item.id)) {
          throw StateError('A return goes back into a batch this order was supplied from.');
        }
        if (item.isExpiredOn(today)) {
          throw StateError('Batch ${item.batchNumber} expired on ${stockDate(item.expiryDate)}; '
              'return it as not fit to use again.');
        }
      }
      if (!isReturn && quantity > item.quantityOnHand) {
        throw StateError('Only ${item.quantityLabel} of batch ${item.batchNumber} is in stock.');
      }
    }
    final cleanUnit = item?.unit ?? unit.trim();
    if (cleanUnit.isEmpty) throw StateError('Enter the unit dispensed.');
    if (!isReturn && item == null && order.drugProductId != null) {
      final product = _drugProducts.firstWhereOrNull((p) => p.id == order.drugProductId);
      if (product?.isControlled ?? false) throw StateError('A controlled drug is supplied from a pharmacy batch.');
      if (ProductStock.dispensable(_stockItems, order.drugProductId, today).isNotEmpty) {
        throw StateError('The pharmacy holds this product: choose the batch it comes from.');
      }
    }
    if (isReturn && !unfit && item == null && issuedBatches.isNotEmpty && quantity > 0) {
      throw StateError('Say which batch it goes back into, or that it cannot be used again.');
    }
    final expiry = item?.expiryDate ?? expiryDate;
    if (!isReturn && expiry != null && expiry.isBefore(today)) {
      throw StateError('That batch expired on ${stockDate(expiry)}.');
    }

    final onWard = order.supply?.quantityOnWard ?? 0;
    if (!isReturn && !order.isLive) {
      throw StateError(
          'Only an active or held order can be dispensed; this one is ${order.status.displayName.toLowerCase()}.');
    }
    // The soft gate (20261220200003): a supply waits for the check.
    if (!isReturn && order.verificationStatus == VerificationStatus.queried) {
      throw StateError('This order is queried; it is supplied once the query is answered and it is verified.');
    }
    if (!isReturn && order.verificationStatus == VerificationStatus.pending) {
      throw StateError('Verify this order before supplying it.');
    }
    if ((kind == DispenseKind.initial || kind == DispenseKind.refill) &&
        onWard > 0 &&
        (order.supply?.unit ?? cleanUnit).trim().toLowerCase() != cleanUnit.toLowerCase()) {
      throw StateError('The ward holds ${order.supply!.quantityLabel} of this order; refill it in ${order.supply!.unit}.');
    }
    if (isReturn && quantity > onWard) {
      throw StateError('Only ${order.supply?.quantityLabel ?? '0 $cleanUnit'} is on the ward to return.');
    }
    final witnessId = _consumeWitness(witnessAttestationId, orderId, 'pharmacy');
    final witnessName = _checkWitness(item?.drugProductId ?? order.drugProductId, witnessId, dispensedById);

    String? clean(String? s) => s == null || s.trim().isEmpty ? null : s.trim();
    final event = DispenseEvent(
      id: 'disp_${now.microsecondsSinceEpoch}',
      medicationOrderId: orderId,
      patientId: order.patientId,
      encounterId: order.encounterId,
      drugProductId: item?.drugProductId ?? order.drugProductId,
      medicationName: order.medicationName,
      kind: kind,
      quantity: quantity,
      unit: cleanUnit,
      daysSupply: daysSupply,
      batchNumber: item?.batchNumber ?? clean(batchNumber),
      expiryDate: expiry,
      dispensedBy: dispensedBy ?? 'Pharmacy',
      dispensedById: dispensedById,
      dispensedAt: now,
      receivedBy: clean(receivedBy),
      notes: clean([if (unfit) 'Not fit to use again: $unfitWhy', ?clean(notes)].join('. ')),
      witnessName: witnessName,
      counselled: kind == DispenseKind.takeHome ? (counselled ?? false) : null,
    );
    _dispenseEvents.add(event);
    if (item != null && quantity > 0) {
      _moveStock(
        item.id,
        isReturn ? StockMovementKind.returned : StockMovementKind.dispense,
        isReturn ? quantity : -quantity,
        referenceId: event.id,
        reason: order.medicationName,
        performedBy: dispensedBy,
        performedById: dispensedById,
        witnessId: witnessName == null ? null : witnessId,
        witnessName: witnessName,
      );
    }

    if (kind != DispenseKind.takeHome) {
      _medicationOrders[idx] = order.copyWith(
        supply: MedicationSupply.after(
          order.supply,
          kind: kind,
          quantity: quantity,
          unit: cleanUnit,
          daysSupply: daysSupply,
          at: now,
          settle: settle,
        ),
      );
    }
    _medicationOrderActions.add(MedicationOrderActionLog(
      id: 'moa_${now.microsecondsSinceEpoch}',
      medicationOrderId: orderId,
      medicationName: order.medicationName,
      actionType: isReturn ? MedicationOrderActionType.dispenseReturn : MedicationOrderActionType.dispense,
      performedById: dispensedById,
      performedAt: now,
      notes: [
        event.description,
        if (isReturn && settle && quantity > 0) 'nothing more to come back',
      ].join('; '),
      planId: order.planId,
    ));
    return event.id;
  }

  @override
  Stream<List<DispenseEvent>> getDispenseEventsSinceStream(DateTime since) => _createMockStream(
        _dispenseEvents,
        (list) => list.where((e) => !e.dispensedAt.isBefore(since)).toList()
          ..sort((a, b) => b.dispensedAt.compareTo(a.dispensedAt)),
      );

  // --- Pharmacy stock, mirroring 20260912300000 ---------------------------

  String? _staffName(String? id) {
    if (id == null) return null;
    for (final u in MockAuthService.mockStaff) {
      if (u.uid == id) return u.name;
    }
    return null;
  }

  /// medication_order_lineage: [order] and the orders it replaced, and
  /// those that replaced it.
  Set<String> _orderLineage(MedicationOrder order) {
    final ids = <String>{order.id};
    var parent = order.parentOrderId;
    while (parent != null && ids.add(parent)) {
      parent = _medicationOrders.firstWhereOrNull((o) => o.id == parent)?.parentOrderId;
    }
    var grew = true;
    while (grew) {
      grew = false;
      for (final o in _medicationOrders) {
        if (o.parentOrderId != null && ids.contains(o.parentOrderId) && ids.add(o.id)) grew = true;
      }
    }
    return ids;
  }

  /// pharmacy_check_witness: a controlled drug needs someone else to witness.
  String? _checkWitness(String? productId, String? witnessId, String? performedById) {
    DrugProduct? product;
    for (final p in _drugProducts) {
      if (p.id == productId) product = p;
    }
    final name = witnessId == null || witnessId.isEmpty ? null : (_staffName(witnessId) ?? witnessId);
    if (!(product?.isControlled ?? false)) return name;
    if (name == null) throw StateError('A controlled drug needs a witness: ask them to scan their badge.');
    if (witnessId == performedById) throw StateError('The witness must be someone else.');
    return name;
  }

  /// stock_movements_apply: the movement changes its batch, or is refused.
  StockMovement _moveStock(
    String stockItemId,
    StockMovementKind kind,
    double quantity, {
    String? referenceId,
    String? reason,
    String? performedBy,
    String? performedById,
    String? witnessId,
    String? witnessName,
  }) {
    final idx = _stockItems.indexWhere((i) => i.id == stockItemId);
    if (idx == -1) throw StateError('Stock batch $stockItemId was not found.');
    final item = _stockItems[idx];
    final balance = item.quantityOnHand + quantity;
    if (balance < 0) throw StateError('Only ${item.quantityLabel} of batch ${item.batchNumber} is in stock.');
    _stockItems[idx] = item.copyWith(quantityOnHand: balance);
    final now = DateTime.now();
    final movement = StockMovement(
      id: 'sm_${now.microsecondsSinceEpoch}_${_stockMovements.length}',
      stockItemId: stockItemId,
      kind: kind,
      quantity: quantity,
      balanceAfter: balance,
      referenceId: referenceId,
      performedBy: performedBy ?? 'Pharmacy',
      performedById: performedById,
      performedAt: now,
      reason: reason,
      witnessId: witnessId,
      witnessName: witnessName,
    );
    _stockMovements.add(movement);
    return movement;
  }

  StockItem _batchAt(String productId, String location, String batch, DateTime expiry, String unit) {
    for (final i in _stockItems) {
      if (i.drugProductId == productId &&
          i.location.trim().toLowerCase() == location.trim().toLowerCase() &&
          i.batchNumber == batch) {
        return i;
      }
    }
    final created = StockItem(
      id: 'si_${DateTime.now().microsecondsSinceEpoch}_${_stockItems.length}',
      drugProductId: productId,
      location: location,
      batchNumber: batch,
      expiryDate: expiry,
      unit: unit,
      createdAt: DateTime.now(),
    );
    _stockItems.add(created);
    return created;
  }

  @override
  Stream<List<StockItem>> getStockItemsStream() =>
      _createMockStream(_stockItems, (list) => [...list]..sort(StockItem.compare));

  @override
  Stream<List<StockMovement>> getStockMovementsStream(List<String> stockItemIds) => _createMockStream(
        _stockMovements,
        (list) => list.where((m) => stockItemIds.contains(m.stockItemId)).toList()
          ..sort((a, b) => a.performedAt.compareTo(b.performedAt)),
      );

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
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('manage_stock', 'manage stock');
    final batch = batchNumber.trim();
    final now = DateTime.now();
    if (batch.isEmpty) throw StateError('Enter the batch number.');
    if (expiryDate.isBefore(DateTime(now.year, now.month, now.day))) {
      throw StateError('That batch has already expired.');
    }
    if (quantity <= 0) throw StateError('Enter a quantity above zero.');
    DrugProduct? product;
    for (final p in _drugProducts) {
      if (p.id == drugProductId) product = p;
    }
    if (product == null) throw StateError('Product $drugProductId was not found.');
    if (!product.isActive) throw StateError('${product.label} is archived; reactivate it before receiving stock.');
    final loc = _stockLocationCode(location.trim().isEmpty ? pharmacyLocation : location);
    final cleanUnit = unit == null || unit.trim().isEmpty ? product.dispensingUnit : unit.trim();
    // receive_stock (20261220200008): one product, one unit.
    if (cleanUnit.toLowerCase() != product.dispensingUnit.trim().toLowerCase()) {
      throw StateError('${product.label} is counted in ${product.dispensingUnit}; '
          'receive it in ${product.dispensingUnit}, or as packs of its pack size.');
    }
    final witnessId = _consumeWitness(witnessAttestationId, drugProductId, 'pharmacy');
    final witnessName = _checkWitness(product.id, witnessId, performedById);

    final item = _batchAt(product.id, loc, batch, expiryDate, cleanUnit);
    if (stockDate(item.expiryDate) != stockDate(expiryDate)) {
      throw StateError('Batch $batch is already recorded with expiry ${stockDate(item.expiryDate)}.');
    }
    if (item.unit != cleanUnit) throw StateError('Batch $batch is counted in ${item.unit}.');
    _moveStock(item.id, StockMovementKind.receipt, quantity,
        reason: reason == null || reason.trim().isEmpty ? null : reason.trim(),
        performedBy: performedBy,
        performedById: performedById,
        witnessId: witnessName == null ? null : witnessId,
        witnessName: witnessName);
    return item.id;
  }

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
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('manage_stock', 'manage stock');
    if (kind != StockMovementKind.adjustment && kind != StockMovementKind.expired && kind != StockMovementKind.damaged) {
      throw ArgumentError.value(kind, 'kind', 'A stock adjustment is a count or a write-off');
    }
    if (reason.trim().isEmpty) throw StateError('Give a reason.');
    final idx = _stockItems.indexWhere((i) => i.id == stockItemId);
    if (idx == -1) throw StateError('Stock batch $stockItemId was not found.');
    final item = _stockItems[idx];
    double delta;
    if (kind == StockMovementKind.adjustment) {
      if (quantity < 0) throw StateError('A count cannot be negative.');
      if (reasonCode == null) {
        throw StateError('Say what the difference is: a counting or paperwork error, breakage, expiry, '
            'a suspected loss, stock found, or something else.');
      }
      delta = quantity - item.quantityOnHand;
      if (delta == 0) throw StateError('The count matches the stock; there is nothing to adjust.');
    } else {
      if (quantity <= 0) throw StateError('Enter a quantity above zero.');
      delta = -quantity;
    }
    final witnessId = _consumeWitness(witnessAttestationId, stockItemId, 'pharmacy');
    final witnessName = _checkWitness(item.drugProductId, witnessId, performedById);
    // A controlled drug's count that differs waits for a second person
    // (20261220200006).
    final controlled = _drugProducts.firstWhereOrNull((p) => p.id == item.drugProductId)?.isControlled ?? false;
    if (kind == StockMovementKind.adjustment && controlled) {
      _stockDiscrepancies.add(StockCountDiscrepancy(
        id: 'scd_${DateTime.now().microsecondsSinceEpoch}',
        stockItemId: item.id,
        onRecord: item.quantityOnHand,
        counted: quantity,
        reasonCode: reasonCode,
        reason: reason.trim(),
        countedBy: performedBy ?? _mockUserName ?? 'Pharmacy',
        countedById: performedById ?? _mockUserId,
        countedAt: DateTime.now(),
        witnessName: witnessName,
      ));
      return;
    }
    _moveStock(item.id, kind, delta,
        reason: kind == StockMovementKind.adjustment ? '${reasonCode!.dbValue}: ${reason.trim()}' : reason.trim(),
        performedBy: performedBy,
        performedById: performedById,
        witnessId: witnessName == null ? null : witnessId,
        witnessName: witnessName);
  }

  final RxList<StockCountDiscrepancy> _stockDiscrepancies = <StockCountDiscrepancy>[].obs;

  @override
  Stream<List<StockCountDiscrepancy>> getStockDiscrepanciesStream() => _createMockStream(
        _stockDiscrepancies,
        (list) => [...list]..sort((a, b) => b.countedAt.compareTo(a.countedAt)),
      );

  @override
  Future<void> resolveStockDiscrepancy(String id, {required bool approve, String? note}) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('manage_stock', 'manage stock');
    final idx = _stockDiscrepancies.indexWhere((d) => d.id == id);
    if (idx == -1) throw StateError('That count is no longer there.');
    final d = _stockDiscrepancies[idx];
    if (!d.isPending) throw StateError('That count has been decided already.');
    if (d.countedById != null && d.countedById == _mockUserId) {
      throw StateError('You made this count; someone else approves it.');
    }
    final why = note?.trim();
    if (!approve && (why == null || why.isEmpty)) throw StateError('Say why it is not approved.');
    if (approve) {
      _moveStock(d.stockItemId, StockMovementKind.adjustment, d.difference,
          referenceId: d.id,
          reason: '${d.reasonCode?.dbValue ?? 'other'}: ${d.reason}; approved by ${_mockUserName ?? 'the pharmacy'}',
          performedBy: d.countedBy,
          performedById: d.countedById,
          witnessName: d.witnessName);
    }
    final updated = _stockDiscrepancies.toList();
    updated[idx] = d.decided(approve: approve, by: _mockUserName ?? 'Pharmacy', note: why == null || why.isEmpty ? null : why);
    _stockDiscrepancies.assignAll(updated);
  }

  @override
  Future<void> releaseControlledProduct(String productId, {required String reason, required String witnessAttestationId}) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('configure_facility', 'change the formulary');
    if (reason.trim().isEmpty) throw StateError('Say why it is no longer controlled.');
    final idx = _drugProducts.indexWhere((p) => p.id == productId);
    if (idx == -1) throw StateError('Product $productId was not found.');
    if (!_drugProducts[idx].isControlled) throw StateError('That product is not controlled.');
    _consumeWitness(witnessAttestationId, productId, 'pharmacy');
    _drugProducts[idx] = _drugProducts[idx].copyWith(isControlled: false);
  }

  @override
  Future<String> transferStock({
    required String stockItemId,
    required String toLocation,
    required double quantity,
    String? reason,
    String? witnessAttestationId,
    String? performedBy,
    String? performedById,
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('manage_stock', 'manage stock');
    final to = _stockLocationCode(toLocation);
    if (quantity <= 0) throw StateError('Enter a quantity above zero.');
    final idx = _stockItems.indexWhere((i) => i.id == stockItemId);
    if (idx == -1) throw StateError('Stock batch $stockItemId was not found.');
    final item = _stockItems[idx];
    if (item.location.trim().toLowerCase() == to.toLowerCase()) {
      throw StateError('The stock is already in ${item.location}.');
    }
    if (item.isExpiredOn(DateTime.now())) {
      throw StateError('Batch ${item.batchNumber} expired on ${stockDate(item.expiryDate)}; write it off rather than move it.');
    }
    if (quantity > item.quantityOnHand) {
      throw StateError('Only ${item.quantityLabel} of batch ${item.batchNumber} is in stock.');
    }
    final witnessId = _consumeWitness(witnessAttestationId, stockItemId, 'pharmacy');
    final witnessName = _checkWitness(item.drugProductId, witnessId, performedById);
    final target = _batchAt(item.drugProductId, to, item.batchNumber, item.expiryDate, item.unit);
    final ref = 'tr_${DateTime.now().microsecondsSinceEpoch}';
    final cleanReason = reason == null || reason.trim().isEmpty ? null : reason.trim();
    _moveStock(item.id, StockMovementKind.transferOut, -quantity,
        referenceId: ref,
        reason: cleanReason ?? 'To $to',
        performedBy: performedBy,
        performedById: performedById,
        witnessId: witnessName == null ? null : witnessId,
        witnessName: witnessName);
    _moveStock(target.id, StockMovementKind.transferIn, quantity,
        referenceId: ref,
        reason: cleanReason ?? 'From ${item.location}',
        performedBy: performedBy,
        performedById: performedById,
        witnessId: witnessName == null ? null : witnessId,
        witnessName: witnessName);
    return target.id;
  }

  @override
  Future<void> setReorderLevel(String drugProductId, double? level) async {
    await Future.delayed(const Duration(milliseconds: 50));
    if (level != null && level <= 0) throw StateError('A reorder level must be above zero.');
    final idx = _drugProducts.indexWhere((p) => p.id == drugProductId);
    if (idx == -1) throw StateError('Product $drugProductId was not found.');
    _drugProducts[idx] = _drugProducts[idx].copyWith(reorderLevel: level);
  }

  // --- Ward stock and requisitions (20260915100000) -----------------------

  /// The places stock can be, as getStockLocationsStream lists them.
  List<StockLocation> get _stockLocations => [
        const StockLocation(code: pharmacyLocation, name: 'Pharmacy', kind: 'pharmacy'),
        for (final w in _wards) StockLocation(code: wardLocation(w.id), name: 'Ward ${w.name}'),
      ];

  /// The registered code for [location], matched case-insensitively
  /// (20260916100000). Stock may only be put where the registry knows.
  String _stockLocationCode(String? location) {
    final given = (location ?? '').trim();
    if (given.isEmpty) throw StateError('Choose where the stock is.');
    for (final l in _stockLocations) {
      if (l.code.trim().toLowerCase() == given.toLowerCase()) {
        if (!l.isActive) throw StateError('${l.name} is no longer in use; choose another location.');
        return l.code;
      }
    }
    throw StateError('There is no stock location called $given. Choose one from the list.');
  }

  @override
  Stream<List<StockLocation>> getStockLocationsStream() {
    void emit(List<Ward> wards, StreamController<List<StockLocation>> controller) {
      if (controller.isClosed) return;
      controller.add([
        const StockLocation(code: pharmacyLocation, name: 'Pharmacy', kind: 'pharmacy'),
        for (final w in wards) StockLocation(code: wardLocation(w.id), name: 'Ward ${w.name}'),
      ]);
    }

    late StreamController<List<StockLocation>> controller;
    StreamSubscription<List<Ward>>? sub;
    controller = StreamController<List<StockLocation>>.broadcast(
      onListen: () {
        emit(_wards.toList(), controller);
        sub = _wards.stream.listen((wards) => emit(wards, controller));
      },
      onCancel: () => sub?.cancel(),
    );
    return controller.stream;
  }

  @override
  Stream<List<StockRequisition>> getStockRequisitionsStream() => _createMockStream(
        _stockRequisitions,
        (list) => StockRequisition.withLines(list, _stockRequisitionLines),
      );

  @override
  Future<String> createStockRequisition({
    required String location,
    required List<StockRequisitionLineDraft> lines,
    RequisitionPriority priority = RequisitionPriority.routine,
    String? note,
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('request_ward_stock', 'request stock');
    if (location.trim().isEmpty) throw StateError('Enter the ward the stock is for.');
    // From the registry, and not the pharmacy itself (20261220200005).
    final code = _stockLocationCode(location);
    if (code == pharmacyLocation) throw StateError('The pharmacy does not ask itself for stock; choose a ward.');
    if (lines.isEmpty) throw StateError('A requisition needs at least one product.');
    final id = 'sr_${DateTime.now().microsecondsSinceEpoch}';
    // Every line is checked and built before anything is kept, so a bad one
    // leaves no requisition behind, and the lines land before the
    // requisition they belong to: _stockRequisitions is what the stream
    // watches, so whatever is there when it changes is what the portal sees.
    final built = <StockRequisitionLine>[];
    for (final l in lines) {
      DrugProduct? product;
      for (final p in _drugProducts) {
        if (p.id == l.drugProductId) product = p;
      }
      if (product == null) throw StateError('Product ${l.drugProductId} was not found.');
      if (!product.isActive) {
        throw StateError('${product.label} is archived; reactivate it before requesting it.');
      }
      if (l.quantity <= 0) throw StateError('Enter a quantity above zero for ${product.label}.');
      built.add(StockRequisitionLine(
        id: 'srl_${DateTime.now().microsecondsSinceEpoch}_${_stockRequisitionLines.length + built.length}',
        requisitionId: id,
        drugProductId: l.drugProductId,
        quantity: l.quantity,
        unit: l.unit.trim().isEmpty ? product.dispensingUnit : l.unit.trim(),
        note: l.note,
      ));
    }
    _stockRequisitionLines.addAll(built);
    _stockRequisitions.add(StockRequisition(
      id: id,
      location: code,
      priority: priority,
      note: note == null || note.trim().isEmpty ? null : note.trim(),
      requestedBy: _mockUserName ?? 'Ward',
      requestedById: _mockUserId,
      requestedAt: DateTime.now(),
      lines: const [],
    ));
    return id;
  }

  /// The requisition [id] and where it is, or a refusal.
  (int, StockRequisition) _requisition(String id) {
    final idx = _stockRequisitions.indexWhere((r) => r.id == id);
    if (idx == -1) throw StateError('Requisition $id was not found.');
    return (idx, _stockRequisitions[idx]);
  }

  // Copy-on-write so RxList.stream always emits for _createMockStream.
  void _putRequisition(int idx, StockRequisition r) {
    final updated = _stockRequisitions.toList();
    updated[idx] = r;
    _stockRequisitions.assignAll(updated);
  }

  void _updateLines(String requisitionId, StockRequisitionLine Function(StockRequisitionLine l) change) {
    _stockRequisitionLines.assignAll([
      for (final l in _stockRequisitionLines) l.requisitionId == requisitionId ? change(l) : l,
    ]);
  }

  @override
  Future<void> decideStockRequisition({
    required String id,
    required bool approve,
    String? note,
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('manage_stock', 'manage stock');
    final (idx, req) = _requisition(id);
    if (req.status != RequisitionStatus.requested) {
      throw StateError('That requisition is already ${req.status.label.toLowerCase()}.');
    }
    _putRequisition(
      idx,
      req.copyWith(
        status: approve ? RequisitionStatus.approved : RequisitionStatus.rejected,
        decidedBy: _mockUserName ?? 'Pharmacy',
        decidedAt: DateTime.now(),
        decisionNote: note == null || note.trim().isEmpty ? null : note.trim(),
      ),
    );
    if (!approve) _updateLines(id, (l) => l.status == 'pending' ? l.copyWith(status: 'rejected') : l);
  }

  @override
  Future<void> deliverStockRequisition({
    required String id,
    required List<StockRequisitionDelivery> deliveries,
    String? witnessAttestationId,
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('manage_stock', 'manage stock');
    final (rIdx, req) = _requisition(id);
    if (req.status == RequisitionStatus.requested) {
      throw StateError('Approve the requisition before delivering it.');
    }
    if (req.status != RequisitionStatus.approved) {
      throw StateError('That requisition is ${req.status.label.toLowerCase()}; it cannot be delivered.');
    }
    if (deliveries.isEmpty) throw StateError('Nothing to deliver.');
    final to = req.location;
    final now = DateTime.now();

    // The database function is atomic: everything is checked before any
    // stock moves, so a refusal leaves nothing half done.
    final plan = <(StockRequisitionLine, StockRequisitionDelivery, double)>[];
    final available = <String, double>{};
    for (final d in deliveries) {
      final line = _stockRequisitionLines.firstWhereOrNull((l) => l.id == d.lineId && l.requisitionId == id);
      if (line == null) throw StateError('Line ${d.lineId} is not part of requisition $id.');
      if (line.status != 'pending') throw StateError('That line is already ${line.status}.');
      if (d.skip) {
        if ((d.reason ?? '').trim().isEmpty) throw StateError('Say why that line is not delivered.');
        plan.add((line, d, 0));
        continue;
      }
      final qty = d.quantity ?? line.remaining;
      if (qty <= 0) throw StateError('Enter a quantity above zero to deliver.');
      if (line.deliveredQuantity + qty > line.quantity) {
        throw StateError('That line asked for ${line.quantity}; delivering more would take it past that.');
      }
      if (d.stockItemId != null && d.stockItemId!.isNotEmpty) {
        final source = _stockItems.firstWhereOrNull((i) => i.id == d.stockItemId);
        if (source == null) throw StateError('Stock batch ${d.stockItemId} was not found.');
        if (source.drugProductId != line.drugProductId) {
          throw StateError('That batch is a different product from the one asked for.');
        }
        if (!source.isPharmacy) throw StateError('Batch ${source.batchNumber} is on ${source.location}, not in the pharmacy.');
        if (source.isExpiredOn(now)) {
          throw StateError('Batch ${source.batchNumber} expired on ${stockDate(source.expiryDate)}.');
        }
        final left = available[source.id] ?? source.quantityOnHand;
        if (left < qty) {
          throw StateError('Only ${stockQty(left)} of batch ${source.batchNumber} was in stock; ${stockQty(qty - left)} short.');
        }
        available[source.id] = left - qty;
      } else {
        final inDate = ProductStock.dispensable(_stockItems, line.drugProductId, now)
            .fold<double>(0, (sum, i) => sum + (available[i.id] ?? i.quantityOnHand));
        if (inDate < qty) {
          throw StateError('The pharmacy has no in-date batch of that product left; ${stockQty(qty - inDate)} short.');
        }
      }
      plan.add((line, d, qty));
    }
    final witnessId = _consumeWitness(witnessAttestationId, id, 'pharmacy');
    for (final (line, _, qty) in plan) {
      if (qty > 0) _checkWitness(line.drugProductId, witnessId, _mockUserId);
    }

    var any = false;
    for (final (line, d, qty) in plan) {
      if (d.skip) {
        _updateLines(id, (l) => l.id == line.id ? l.copyWith(status: 'skipped', skipReason: d.reason!.trim()) : l);
        continue;
      }
      final witnessName = _checkWitness(line.drugProductId, witnessId, _mockUserId);
      var left = qty;
      while (left > 0) {
        final source = d.stockItemId != null && d.stockItemId!.isNotEmpty
            ? _stockItems.firstWhere((i) => i.id == d.stockItemId)
            : ProductStock.dispensable(_stockItems, line.drugProductId, now).first;
        final take = left < source.quantityOnHand ? left : source.quantityOnHand;
        final target = _batchAt(source.drugProductId, to, source.batchNumber, source.expiryDate, source.unit);
        _moveStock(source.id, StockMovementKind.transferOut, -take,
            referenceId: id,
            reason: 'Requisition: to $to',
            performedBy: _mockUserName,
            performedById: _mockUserId,
            witnessId: witnessName == null ? null : witnessId,
            witnessName: witnessName);
        _moveStock(target.id, StockMovementKind.transferIn, take,
            referenceId: id,
            reason: 'Requisition: from the pharmacy',
            performedBy: _mockUserName,
            performedById: _mockUserId,
            witnessId: witnessName == null ? null : witnessId,
            witnessName: witnessName);
        left -= take;
      }
      any = true;
      _updateLines(
        id,
        (l) => l.id == line.id
            ? l.copyWith(
                status: l.deliveredQuantity + qty >= l.quantity ? 'delivered' : l.status,
                deliveredQuantity: l.deliveredQuantity + qty,
              )
            : l,
      );
    }

    var updated = _stockRequisitions[rIdx];
    if (any) updated = updated.copyWith(deliveredAt: DateTime.now(), deliveredBy: _mockUserName ?? 'Pharmacy');
    final lines = _stockRequisitionLines.where((l) => l.requisitionId == id).toList();
    if (!lines.any((l) => l.isPending)) {
      updated = updated.copyWith(
        status: lines.any((l) => l.deliveredQuantity > 0) ? RequisitionStatus.delivered : RequisitionStatus.closed,
      );
    }
    _putRequisition(rIdx, updated);
  }

  @override
  Future<void> closeStockRequisition({required String id, required String note}) async {
    await Future.delayed(const Duration(milliseconds: 50));
    _requireCan('manage_stock', 'manage stock');
    final why = note.trim();
    if (why.isEmpty) throw StateError('Say why the rest is not coming.');
    final (idx, req) = _requisition(id);
    if (req.status != RequisitionStatus.approved) {
      throw StateError('Only an approved requisition is closed short; this one is ${req.status.label.toLowerCase()}.');
    }
    _updateLines(id, (l) => l.status == 'pending' ? l.copyWith(status: 'skipped', skipReason: why) : l);
    _putRequisition(idx, req.copyWith(status: RequisitionStatus.closed, closedNote: why));
  }

  @override
  Future<void> cancelStockRequisition({required String id, required String reason}) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final why = reason.trim();
    final (idx, req) = _requisition(id);
    if (why.isEmpty) throw StateError('Say why it is withdrawn.');
    final lines = _stockRequisitionLines.where((l) => l.requisitionId == id);
    if (!req.status.isOpen || lines.any((l) => l.deliveredQuantity > 0)) {
      throw StateError('Something has been delivered; close it short instead.');
    }
    _putRequisition(
      idx,
      req.copyWith(
        status: RequisitionStatus.cancelled,
        closedNote: why,
        cancelledBy: _mockUserName ?? 'Ward',
        cancelledAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> confirmRequisitionReceipt({required String id, String? note}) async {
    await Future.delayed(const Duration(milliseconds: 50));
    final (idx, req) = _requisition(id);
    if (req.deliveredAt == null) throw StateError('Nothing has been delivered yet.');
    if (!req.awaitsReceipt) throw StateError('That delivery has been received already.');
    _putRequisition(
      idx,
      req.copyWith(
        receivedBy: _mockUserName ?? 'Ward',
        receivedAt: DateTime.now(),
        receiptNote: note == null || note.trim().isEmpty ? null : note.trim(),
      ),
    );
  }

  @override
  Stream<List<DispositionActionOrder>> getDispositionOrdersStream() =>
      _createMockStream(_clinicalActions, (list) => <ClinicalAction>[...list.whereType<DispositionActionOrder>()])
          .map((list) => list.whereType<DispositionActionOrder>().toList());

  @override
  Stream<List<StockMovement>> getStockMovementsSinceStream(DateTime since) => _createMockStream(
        _stockMovements,
        (list) => list.where((m) => !m.performedAt.isBefore(since)).toList()
          ..sort((a, b) => a.performedAt.compareTo(b.performedAt)),
      );

  /// Puts [action] straight into the mock's store, as if a plan had placed
  /// it. For tests; the app places actions through clinical plans.
  void addClinicalActionForTest(ClinicalAction action) => _clinicalActions.add(action);

  Stream<List<T>> _watchWhere<T>(RxList<T> list, bool Function(T) keep) async* {
    yield list.where(keep).toList();
    await for (final _ in list.stream) {
      yield list.where(keep).toList();
    }
  }

  String _mockId(String prefix) => '${prefix}_${DateTime.now().microsecondsSinceEpoch}';

  @override
  Stream<List<Pregnancy>> getPregnanciesForPatientStream(String patientId) =>
      _watchWhere(_pregnancies, (p) => p.patientId == patientId);

  @override
  Stream<List<Pregnancy>> getCurrentPregnanciesStream() =>
      _watchWhere(_pregnancies, (p) => p.status != PregnancyStatus.ended);

  // --- Longitudinal pathways -------------------------------------------

  final RxList<StomaPathway> _stomaPathways = <StomaPathway>[].obs;
  final RxList<StomaObservation> _stomaObservations = <StomaObservation>[].obs;
  final RxList<StumpPathway> _stumpPathways = <StumpPathway>[].obs;
  final RxList<StumpObservation> _stumpObservations = <StumpObservation>[].obs;
  final RxList<Fracture> _fractures = <Fracture>[].obs;
  final RxList<ModuleEpisode> _moduleEpisodes = <ModuleEpisode>[].obs;

  @override
  Stream<List<ModuleEpisode>> getOpenModuleEpisodesStream() async* {
    List<ModuleEpisode> open() =>
        _moduleEpisodes.where((e) => e.isOpen).toList();
    yield open();
    await for (final _ in _moduleEpisodes.stream) {
      yield open();
    }
  }

  /// As module_episodes_guard: the module keeps a register, one open entry
  /// per patient per module, and an end has a reason.
  ModuleEpisode _storedEpisode(ModuleEpisode e, String id,
      {ModuleEpisode? before}) {
    if (e.status.isEnd && (e.closureReason?.trim().isEmpty ?? true)) {
      throw StateError('A register entry ends with a reason.');
    }
    final map = e.toMap()
      ..['id'] = id
      ..['createdAt'] =
          (before?.createdAt ?? DateTime.now()).toIso8601String()
      ..['updatedAt'] =
          before == null ? null : DateTime.now().toIso8601String()
      ..['endedAt'] = e.status.isEnd
          ? (before?.endedAt ?? DateTime.now()).toIso8601String()
          : null;
    if (!e.status.isEnd) {
      map['closureReason'] = null;
      map['outcome'] = null;
    }
    return ModuleEpisode.fromMap(map);
  }

  @override
  Future<String> addModuleEpisode(ModuleEpisode episode) async {
    if (!episode.module.definition.keepsRegister) {
      throw StateError('The ${episode.module.wire} module keeps no register.');
    }
    if (_moduleEpisodes.any((e) =>
        e.isOpen &&
        e.patientId == episode.patientId &&
        e.module == episode.module)) {
      throw StateError('This patient is already on the register.');
    }
    final id = episode.id.isEmpty ? _mockId('episode') : episode.id;
    // As module_episodes_guard: enrolled without one, the register's own.
    final withCoordinator = episode.coordinatorId == null
        ? episode.copyWith(
            coordinatorId: episode.module.definition.registerCoordinatorId)
        : episode;
    _moduleEpisodes.add(_storedEpisode(withCoordinator, id));
    return id;
  }

  @override
  Future<void> updateModuleEpisode(ModuleEpisode episode) async {
    final idx = _moduleEpisodes.indexWhere((e) => e.id == episode.id);
    if (idx == -1) return;
    _moduleEpisodes[idx] = _storedEpisode(episode, episode.id,
        before: _moduleEpisodes[idx]);
  }
  final RxList<FractureFixation> _fractureFixations = <FractureFixation>[].obs;
  final RxList<FractureObservation> _fractureObservations =
      <FractureObservation>[].obs;
  final RxList<PhysioEpisode> _physioEpisodes = <PhysioEpisode>[].obs;
  final RxList<PhysioSession> _physioSessions = <PhysioSession>[].obs;
  final RxList<PhysioGoal> _physioGoals = <PhysioGoal>[].obs;
  final RxList<MhpssEpisode> _mhpssEpisodes = <MhpssEpisode>[].obs;
  final RxList<MhpssSession> _mhpssSessions = <MhpssSession>[].obs;
  final RxList<MhpssSafetyPlan> _mhpssSafetyPlans = <MhpssSafetyPlan>[].obs;
  final List<MhpssSessionNote> _mhpssNotes = <MhpssSessionNote>[];
  final List<String> mhpssNoteReads = <String>[];
  final RxList<TherapyGroupSession> _groupSessions = <TherapyGroupSession>[].obs;
  final RxList<TherapyGroupAttendance> _groupAttendance = <TherapyGroupAttendance>[].obs;

  @override
  Stream<List<StomaPathway>> getStomaPathwaysForPatientStream(String patientId) async* {
    List<StomaPathway> forPatient() =>
        _stomaPathways.where((p) => p.patientId == patientId).toList();
    yield forPatient();
    await for (final _ in _stomaPathways.stream) {
      yield forPatient();
    }
  }

  @override
  Stream<List<StomaPathway>> getOpenStomaPathwaysStream() async* {
    List<StomaPathway> open() => _stomaPathways.where((p) => p.isOpen).toList();
    yield open();
    await for (final _ in _stomaPathways.stream) {
      yield open();
    }
  }

  @override
  Future<String> addStomaPathway(StomaPathway pathway) async {
    final id = pathway.id.isEmpty ? _mockId('stoma') : pathway.id;
    _stomaPathways.add(pathway.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateStomaPathway(StomaPathway pathway) async {
    final idx = _stomaPathways.indexWhere((p) => p.id == pathway.id);
    if (idx != -1) _stomaPathways[idx] = pathway;
  }

  @override
  Stream<List<StomaObservation>> getStomaObservationsStream(String pathwayId) async* {
    List<StomaObservation> forPathway() => _stomaObservations
        .where((o) => o.pathwayId == pathwayId)
        .toList()
      ..sort((a, b) => a.observedAt.compareTo(b.observedAt));
    yield forPathway();
    await for (final _ in _stomaObservations.stream) {
      yield forPathway();
    }
  }

  @override
  Future<String> addStomaObservation(StomaObservation observation) async {
    final id = observation.id.isEmpty ? _mockId('stoma_obs') : observation.id;
    _stomaObservations.add(observation.copyWith(id: id));
    return id;
  }

  @override
  Stream<List<StumpPathway>> getStumpPathwaysForPatientStream(String patientId) async* {
    List<StumpPathway> forPatient() =>
        _stumpPathways.where((p) => p.patientId == patientId).toList();
    yield forPatient();
    await for (final _ in _stumpPathways.stream) {
      yield forPatient();
    }
  }

  @override
  Stream<List<StumpPathway>> getOpenStumpPathwaysStream() async* {
    List<StumpPathway> open() => _stumpPathways.where((p) => p.isOpen).toList();
    yield open();
    await for (final _ in _stumpPathways.stream) {
      yield open();
    }
  }

  @override
  Future<String> addStumpPathway(StumpPathway pathway) async {
    final id = pathway.id.isEmpty ? _mockId('stump') : pathway.id;
    _stumpPathways.add(pathway.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateStumpPathway(StumpPathway pathway) async {
    final idx = _stumpPathways.indexWhere((p) => p.id == pathway.id);
    if (idx != -1) _stumpPathways[idx] = pathway;
  }

  @override
  Stream<List<StumpObservation>> getStumpObservationsStream(String pathwayId) async* {
    List<StumpObservation> forPathway() => _stumpObservations
        .where((o) => o.pathwayId == pathwayId)
        .toList()
      ..sort((a, b) => a.observedAt.compareTo(b.observedAt));
    yield forPathway();
    await for (final _ in _stumpObservations.stream) {
      yield forPathway();
    }
  }

  @override
  Future<String> addStumpObservation(StumpObservation observation) async {
    final id = observation.id.isEmpty ? _mockId('stump_obs') : observation.id;
    _stumpObservations.add(observation.copyWith(id: id));
    return id;
  }

  /// A row as the database would hold it: an id, and the guard's say on
  /// when the fracture's course ended.
  Fracture _storedFracture(Fracture f, String id, {Fracture? before}) {
    final map = f.toMap()
      ..['id'] = id
      ..['createdAt'] = (before?.createdAt ?? DateTime.now()).toIso8601String()
      ..['updatedAt'] = before == null ? null : DateTime.now().toIso8601String()
      ..['endedAt'] = f.status.isEnd
          ? (before?.endedAt ?? DateTime.now()).toIso8601String()
          : null;
    return Fracture.fromMap(map);
  }

  @override
  Stream<List<Fracture>> getFracturesForPatientStream(String patientId) async* {
    List<Fracture> mine() =>
        _fractures.where((f) => f.patientId == patientId).toList();
    yield mine();
    await for (final _ in _fractures.stream) {
      yield mine();
    }
  }

  @override
  Stream<List<Fracture>> getOpenFracturesStream() async* {
    List<Fracture> open() => _fractures.where((f) => f.isActive).toList();
    yield open();
    await for (final _ in _fractures.stream) {
      yield open();
    }
  }

  @override
  Future<String> addFracture(Fracture fracture) async {
    final id = fracture.id.isEmpty ? _mockId('fracture') : fracture.id;
    _fractures.add(_storedFracture(fracture, id));
    return id;
  }

  @override
  Future<void> updateFracture(Fracture fracture) async {
    final idx = _fractures.indexWhere((f) => f.id == fracture.id);
    if (idx == -1) return;
    _fractures[idx] =
        _storedFracture(fracture, fracture.id, before: _fractures[idx]);
  }

  @override
  Stream<List<FractureFixation>> getFractureFixationsForPatientStream(
      String patientId) async* {
    List<FractureFixation> mine() =>
        _fractureFixations.where((x) => x.patientId == patientId).toList();
    yield mine();
    await for (final _ in _fractureFixations.stream) {
      yield mine();
    }
  }

  @override
  Future<String> addFractureFixation(FractureFixation fixation) async {
    final id = fixation.id.isEmpty ? _mockId('fixation') : fixation.id;
    _fractureFixations
        .add(FractureFixation.fromMap({...fixation.toMap(), 'id': id}));
    return id;
  }

  @override
  Future<void> updateFractureFixation(FractureFixation fixation) async {
    final idx = _fractureFixations.indexWhere((x) => x.id == fixation.id);
    if (idx == -1) return;
    if (fixation.removedAt != null &&
        fixation.removedAt!.isBefore(fixation.appliedAt)) {
      throw StateError('A fixation cannot come off before it went on.');
    }
    _fractureFixations[idx] = fixation;
  }

  @override
  Stream<List<FractureObservation>> getFractureObservationsForPatientStream(
      String patientId) async* {
    List<FractureObservation> mine() => _fractureObservations
        .where((o) => o.patientId == patientId)
        .toList()
      ..sort((a, b) => a.observedAt.compareTo(b.observedAt));
    yield mine();
    await for (final _ in _fractureObservations.stream) {
      yield mine();
    }
  }

  @override
  Future<String> addFractureObservation(FractureObservation observation) async {
    // As fracture_observations_pin_site_device would.
    if (observation.kind == FractureObservationKind.pinSite &&
        observation.fixationId == null) {
      throw StateError('Pin-site care names the device it was for.');
    }
    final id = observation.id.isEmpty ? _mockId('fracture_obs') : observation.id;
    _fractureObservations
        .add(FractureObservation.fromMap({...observation.toMap(), 'id': id}));
    // As fracture_observations_note_pin_care: forward only.
    if (observation.kind == FractureObservationKind.pinSite) {
      final idx =
          _fractureFixations.indexWhere((x) => x.id == observation.fixationId);
      if (idx != -1) {
        final x = _fractureFixations[idx];
        final last = x.lastPinCareAt;
        if (last == null || !observation.observedAt.isBefore(last)) {
          _fractureFixations[idx] = FractureFixation.fromMap({
            ...x.toMap(),
            'lastPinCareAt': observation.observedAt.toIso8601String(),
            'lastPinSiteGrade': observation.pinSiteGrade,
          });
        }
      }
    }
    return id;
  }

  final RxList<PrimarySurvey> _primarySurveys = <PrimarySurvey>[].obs;

  @override
  Stream<List<PrimarySurvey>> getPrimarySurveysStream(String encounterId) async* {
    List<PrimarySurvey> mine() => _primarySurveys
        .where((s) => s.encounterId == encounterId)
        .toList()
      ..sort((a, b) => a.surveyedAt.compareTo(b.surveyedAt));
    yield mine();
    await for (final _ in _primarySurveys.stream) {
      yield mine();
    }
  }

  @override
  Future<String> recordPrimarySurvey(PrimarySurvey survey) async {
    // As record_primary_survey (20261231500000).
    if (!_mockCan('record_vitals') && !_mockCan('enter_progress_note')) {
      throw StateError('You do not have permission to record a primary survey.');
    }
    final existing = _primarySurveys.firstWhereOrNull((s) => s.id == survey.id);
    if (existing != null) {
      if (existing.encounterId != survey.encounterId) {
        throw StateError('That survey id belongs to another survey.');
      }
      return existing.id;
    }
    final enc = _encounters.firstWhereOrNull((e) => e.id == survey.encounterId);
    if (enc == null) throw StateError('Choose the visit the survey belongs to.');
    if (enc.isClosed) {
      throw StateError('This visit is closed, so it takes no new surveys.');
    }
    final error = survey.error;
    if (error != null) throw StateError(error);
    final id = survey.id.isEmpty ? _mockId('primary_survey') : survey.id;
    _primarySurveys.add(PrimarySurvey.fromMap({
      ...survey.toMap(),
      'id': id,
      'patient_id': enc.patientId,
      'surveyed_by': _mockUserId,
      'is_critical': survey.isCriticalNow,
      'entered_in_error_at': null,
      'entered_in_error_by': null,
      'entered_in_error_reason': null,
    }));
    return id;
  }

  @override
  Stream<Map<String, PrimarySurvey>> watchLatestPrimarySurveys(
      List<String> encounterIds) async* {
    final wanted = encounterIds.toSet();
    Map<String, PrimarySurvey> read() => latestSurveyByEncounter(
        _primarySurveys.where((s) => wanted.contains(s.encounterId)));
    yield read();
    await for (final _ in _primarySurveys.stream) {
      yield read();
    }
  }

  @override
  Future<void> markPrimarySurveyEnteredInError(String surveyId, String reason) async {
    // As primary_survey_entered_in_error (20261231500000).
    if (!_mockCan('record_vitals') && !_mockCan('enter_progress_note')) {
      throw StateError('You do not have permission to correct a primary survey.');
    }
    if (reason.trim().isEmpty) {
      throw StateError('Say why the survey was entered in error.');
    }
    final idx = _primarySurveys.indexWhere((s) => s.id == surveyId);
    if (idx == -1) throw StateError('That survey does not exist.');
    final survey = _primarySurveys[idx];
    if (survey.isEnteredInError) {
      throw StateError('This survey is already marked entered in error.');
    }
    final enc = _encounters.firstWhereOrNull((e) => e.id == survey.encounterId);
    if (enc?.isClosed ?? false) {
      throw StateError('This visit is closed, so its surveys are no longer changed.');
    }
    _primarySurveys[idx] = survey.copyWith(
      enteredInErrorAt: DateTime.now(),
      enteredInErrorBy: _mockUserId,
      enteredInErrorReason: reason.trim(),
    );
  }

  @override
  Stream<List<FractureFixation>> getPinnedFixationsStream() async* {
    List<FractureFixation> pinned() =>
        _fractureFixations.where((x) => x.owesPinCare).toList();
    yield pinned();
    await for (final _ in _fractureFixations.stream) {
      yield pinned();
    }
  }

  @override
  Stream<List<PhysioEpisode>> getPhysioEpisodesForPatientStream(
      String patientId) async* {
    List<PhysioEpisode> forPatient() =>
        _physioEpisodes.where((e) => e.patientId == patientId).toList();
    yield forPatient();
    await for (final _ in _physioEpisodes.stream) {
      yield forPatient();
    }
  }

  @override
  Stream<List<PhysioEpisode>> getOpenPhysioEpisodesStream() async* {
    List<PhysioEpisode> open() =>
        _physioEpisodes.where((e) => e.isOpen).toList();
    yield open();
    await for (final _ in _physioEpisodes.stream) {
      yield open();
    }
  }

  @override
  Future<String> addPhysioEpisode(PhysioEpisode episode) async {
    final id = episode.id.isEmpty ? _mockId('physio') : episode.id;
    _physioEpisodes.add(episode.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updatePhysioEpisode(PhysioEpisode episode) async {
    final idx = _physioEpisodes.indexWhere((e) => e.id == episode.id);
    if (idx != -1) _physioEpisodes[idx] = episode;
  }

  @override
  Stream<List<PhysioSession>> getPhysioSessionsStream(String episodeId) async* {
    List<PhysioSession> forEpisode() => _physioSessions
        .where((s) => s.episodeId == episodeId)
        .toList()
      ..sort((a, b) => a.sessionAt.compareTo(b.sessionAt));
    yield forEpisode();
    await for (final _ in _physioSessions.stream) {
      yield forEpisode();
    }
  }

  @override
  Future<String> addPhysioSession(PhysioSession session) async {
    final id = session.id.isEmpty ? _mockId('physio_session') : session.id;
    _physioSessions.add(session.copyWith(id: id));
    return id;
  }

  @override
  Stream<List<PhysioGoal>> getPhysioGoalsStream(String episodeId) async* {
    List<PhysioGoal> forEpisode() => _physioGoals
        .where((g) => g.episodeId == episodeId)
        .toList()
      ..sort((a, b) => a.setAt.compareTo(b.setAt));
    yield forEpisode();
    await for (final _ in _physioGoals.stream) {
      yield forEpisode();
    }
  }

  @override
  Future<String> addPhysioGoal(PhysioGoal goal) async {
    final id = goal.id.isEmpty ? _mockId('physio_goal') : goal.id;
    _physioGoals.add(goal.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updatePhysioGoal(PhysioGoal goal) async {
    final idx = _physioGoals.indexWhere((g) => g.id == goal.id);
    if (idx != -1) _physioGoals[idx] = goal;
  }

  @override
  Future<String> addPregnancy(Pregnancy pregnancy) async {
    final id = pregnancy.id.isEmpty ? _mockId('preg') : pregnancy.id;
    _pregnancies.add(pregnancy.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updatePregnancy(Pregnancy pregnancy) async {
    final idx = _pregnancies.indexWhere((p) => p.id == pregnancy.id);
    if (idx != -1) _pregnancies[idx] = pregnancy;
  }

  @override
  Stream<List<LabourRecord>> getLabourRecordsForPatientStream(String patientId) =>
      _watchWhere(_labourRecords, (r) => r.patientId == patientId);

  @override
  Future<String> addLabourRecord(LabourRecord record) async {
    final id = record.id.isEmpty ? _mockId('labour') : record.id;
    _labourRecords.add(LabourRecord(
      id: id,
      pregnancyId: record.pregnancyId,
      encounterId: record.encounterId,
      patientId: record.patientId,
      status: record.status,
      membranesRupturedAt: record.membranesRupturedAt,
      notes: record.notes,
      createdAt: record.createdAt,
    ));
    return id;
  }

  @override
  Future<void> updateLabourRecord(LabourRecord record) async {
    final idx = _labourRecords.indexWhere((r) => r.id == record.id);
    if (idx != -1) _labourRecords[idx] = record;
  }

  @override
  Stream<List<LabourRecord>> getOpenLabourRecordsStream() => _watchWhere(_labourRecords, (r) => r.isOpen);

  @override
  Stream<List<PartographObservation>> getPartographObservationsStream(String labourId) =>
      _watchWhere(_partographObservations, (o) => o.labourId == labourId);

  @override
  Future<String> addPartographObservation(PartographObservation observation) async {
    final id = observation.id.isEmpty ? _mockId('obs') : observation.id;
    _partographObservations.add(PartographObservation.fromMap(observation.toMap(), docId: id));
    return id;
  }

  @override
  Future<void> updatePartographObservation(PartographObservation observation) async {
    final idx = _partographObservations.indexWhere((o) => o.id == observation.id);
    if (idx != -1) _partographObservations[idx] = observation;
  }

  @override
  Stream<List<Delivery>> getDeliveriesForPatientStream(String patientId) =>
      _watchWhere(_deliveries, (d) => d.patientId == patientId);

  @override
  Future<String> addDelivery(Delivery delivery) async {
    final id = _mockId('delivery');
    _deliveries.add(Delivery.fromMap(delivery.toMap(), docId: id));
    // As the database does: the delivery ends the pregnancy and its labour.
    final p = _pregnancies.indexWhere((x) => x.id == delivery.pregnancyId);
    if (p != -1) _pregnancies[p] = _pregnancies[p].copyWith(status: PregnancyStatus.delivered);
    for (var i = 0; i < _labourRecords.length; i++) {
      final l = _labourRecords[i];
      if (l.pregnancyId == delivery.pregnancyId && l.isOpen) {
        _labourRecords[i] = l.copyWith(status: LabourStatus.delivered);
      }
    }
    return id;
  }

  @override
  Future<void> updateDelivery(Delivery delivery) async {
    final idx = _deliveries.indexWhere((d) => d.id == delivery.id);
    if (idx != -1) _deliveries[idx] = delivery;
  }

  @override
  Stream<List<Newborn>> getNewbornsForMotherStream(String motherPatientId) =>
      _watchWhere(_newborns, (n) => n.motherPatientId == motherPatientId);

  @override
  Future<String> addNewborn(Newborn newborn) async {
    final id = _mockId('newborn');
    _newborns.add(newborn.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateNewborn(Newborn newborn) async {
    final idx = _newborns.indexWhere((n) => n.id == newborn.id);
    if (idx != -1) _newborns[idx] = newborn.copyWith(patientId: _newborns[idx].patientId);
  }

  @override
  Future<String> registerNewborn(String newbornId,
      {required String name, String? nationalId, DateTime? dateOfBirth}) async {
    final idx = _newborns.indexWhere((n) => n.id == newbornId);
    if (idx == -1) throw StateError('Newborn $newbornId was not found.');
    final baby = _newborns[idx];
    if (baby.isRegistered) return baby.patientId!;
    if (!baby.outcome.isLiveBorn) throw StateError('A stillborn baby is not registered as a patient.');
    final patientId = await addPatient(Patient.create(
      name: name,
      dateOfBirth: dateOfBirth ?? baby.bornAt,
      nationalId: nationalId ?? '',
      gender: baby.sex.gender,
      phoneNumbers: const [],
    ).copyWith(motherPatientId: baby.motherPatientId));
    _newborns[idx] = baby.copyWith(patientId: patientId);
    return patientId;
  }

  @override
  Stream<List<AntenatalVisit>> getAntenatalVisitsForPatientStream(String patientId) =>
      _watchWhere(_antenatalVisits, (v) => v.patientId == patientId);

  @override
  Future<String> addAntenatalVisit(AntenatalVisit visit) async {
    final id = _mockId('anc');
    _antenatalVisits.add(AntenatalVisit.fromMap(visit.toMap(), docId: id));
    return id;
  }

  @override
  Future<void> updateAntenatalVisit(AntenatalVisit visit) async {
    final idx = _antenatalVisits.indexWhere((v) => v.id == visit.id);
    if (idx != -1) _antenatalVisits[idx] = visit;
  }

  @override
  Stream<List<Immunisation>> getImmunisationsForPatientStream(String patientId) =>
      _watchWhere(_immunisations, (i) => i.patientId == patientId);

  @override
  Future<String> addImmunisation(Immunisation immunisation) async {
    // As immunisations_patient_vaccine_dose_key.
    if (_immunisations.any((i) =>
        i.patientId == immunisation.patientId &&
        i.vaccine == immunisation.vaccine &&
        i.dose == immunisation.dose)) {
      throw StateError('That dose is already recorded for this patient.');
    }
    final id = _mockId('imm');
    _immunisations.add(Immunisation.fromMap(immunisation.toMap(), docId: id));
    return id;
  }

  @override
  Stream<List<ServiceLine>> getServiceLinesStream() async* {
    yield _serviceLines;
    await for (final _ in _serviceLines.stream) {
      yield _serviceLines;
    }
  }

  @override
  Future<String> addServiceLine(ServiceLine line) async {
    final id = line.id.isEmpty ? 'sl_${DateTime.now().millisecondsSinceEpoch}' : line.id;
    _serviceLines.add(line.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateServiceLine(ServiceLine line) async {
    final idx = _serviceLines.indexWhere((l) => l.id == line.id);
    if (idx != -1) _serviceLines[idx] = line;
  }

  @override
  Stream<List<ClinicalModuleRecord>> getClinicalModulesStream() async* {
    yield _clinicalModules;
    await for (final _ in _clinicalModules.stream) {
      yield _clinicalModules;
    }
  }

  @override
  Future<String> addClinicalModule(ClinicalModuleRecord module) async {
    // As the primary key and the insert policy would.
    if (_clinicalModules.any((m) => m.key == module.key)) {
      throw StateError('A clinical module "${module.key}" already exists.');
    }
    if (module.isBuiltIn) {
      throw StateError('Built-in modules come from migrations.');
    }
    _clinicalModules.add(module);
    return module.key;
  }

  @override
  Future<void> updateClinicalModule(ClinicalModuleRecord module) async {
    final idx = _clinicalModules.indexWhere((m) => m.key == module.key);
    if (idx != -1) _clinicalModules[idx] = module;
  }

  @override
  Stream<List<ErRoom>> getErRoomsStream() async* {
    yield _erRooms;
    await for (final _ in _erRooms.stream) {
      yield _erRooms;
    }
  }

  @override
  Future<void> moveErRoom({
    required String encounterId,
    required String? roomId,
    String? reason,
    bool allowFull = false,
  }) async {
    // As move_er_room (20261222200004).
    _requireCan('edit_encounter', 'move a patient between rooms');
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Encounter $encounterId not found');
    final enc = _encounters[idx];
    if (enc.type != ServiceType.er) throw StateError('Only an ER visit is in an ER room.');
    if (enc.isClosed) throw StateError('This visit is closed and is kept as it closed.');
    if (enc.erRoomId == roomId) return;
    if (roomId != null) {
      final room = _erRooms.firstWhereOrNull((r) => r.id == roomId);
      if (room == null || !room.isActive) throw StateError('That room is not in use.');
      if (room.serviceLineId != null && room.serviceLineId != enc.serviceLineId) {
        throw StateError('${room.name} is kept for another service line.');
      }
      final taken = _encounters
          .where((e) => e.id != encounterId && e.type == ServiceType.er && e.isOpen && e.erRoomId == roomId)
          .length;
      if (room.capacity > 0 && taken >= room.capacity && !allowFull) {
        throw ErRoomFull('${room.name} is full.');
      }
    }
    _encounters[idx] = ClinicalService.fromMap(
      {...enc.toMap(), 'erRoomId': roomId},
      docId: encounterId,
    ).copyWith(moduleReasons: enc.moduleReasons);
    _encounters.refresh();
    _erRoomMoves.add(ErRoomMove(
      id: 'move_${_erRoomMoves.length + 1}',
      encounterId: encounterId,
      fromRoomId: enc.erRoomId,
      toRoomId: roomId,
      reason: (reason ?? '').trim().isEmpty ? null : reason!.trim(),
      movedAt: DateTime.now(),
      movedByName: _mockUserName ?? 'Staff',
    ));
  }

  @override
  Future<void> markErSeen(String encounterId) async {
    // As mark_er_seen (20261222200005).
    _requireCan('create_clinical_plan', 'record that a patient was seen');
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Encounter $encounterId not found');
    final enc = _encounters[idx];
    if (enc.type != ServiceType.er) throw StateError('Only an ER visit is marked seen.');
    if (enc.isClosed) throw StateError('This visit is closed and is kept as it closed.');
    if (enc.seenAt != null) return;
    _encounters[idx] = enc.copyWith(
      seenAt: DateTime.now(),
      seenBy: _mockUserId,
      seenByName: _mockUserName ?? 'Clinician',
    );
    _encounters.refresh();
  }

  @override
  Future<void> moveBed({
    required String encounterId,
    required String wardId,
    String? bed,
    String? reason,
  }) async {
    // As move_bed (20261224200001).
    _requireCan('edit_encounter', 'move a patient between beds');
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Encounter $encounterId not found');
    final enc = _encounters[idx];
    if (!WardBoard.inBed(enc)) {
      throw StateError('Only a patient in a bed is moved: this admission is closed or not yet arrived.');
    }
    final ward = _wards.firstWhereOrNull((w) => w.id == wardId);
    if (ward == null || !ward.isActive) throw StateError('That ward is not in use.');
    final to = WardBoard.normaliseBed(bed);
    if (enc.isOnWard(ward) && WardBoard.normaliseBed(enc.bedNumber) == to) return;
    final moved = _takeBed(ClinicalService.fromMap(
      {...enc.toMap(), 'wardId': ward.id, 'wardNumber': ward.id, 'bedNumber': to},
      docId: encounterId,
    ).copyWith(moduleReasons: enc.moduleReasons));
    _encounters[idx] = moved;
    _encounters.refresh();
    _bedMoves.add(BedMove(
      id: 'bedmove_${_bedMoves.length + 1}',
      encounterId: encounterId,
      fromWardId: enc.wardId,
      fromBed: enc.bedNumber,
      toWardId: ward.id,
      toBed: moved.bedNumber,
      reason: (reason ?? '').trim().isEmpty ? null : reason!.trim(),
      movedAt: DateTime.now(),
      movedByName: _mockUserName ?? 'Staff',
    ));
  }

  @override
  Future<void> checkInAdmission({
    required String encounterId,
    String? wardId,
    String? bed,
  }) async {
    // As check_in_admission (20261224200002).
    _requireCan('edit_encounter', 'check a patient in');
    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    if (idx == -1) throw StateError('Encounter $encounterId not found');
    final enc = _encounters[idx];
    if (!WardBoard.expected(enc)) throw StateError('Only a booked admission is checked in.');
    if (wardId != null && !_wards.any((w) => w.id == wardId && w.isActive)) {
      throw StateError('That ward is not in use.');
    }
    // guard_one_admission (20261224200002): one bed per patient. The
    // database refuses a second admitted insert too; the mock checks it
    // where the app meets it, at check-in, and leaves its fixtures free to
    // admit one patient twice.
    if (_encounters.any((o) => o.id != enc.id && o.patientId == enc.patientId && WardBoard.inBed(o))) {
      throw StateError('This patient is already admitted, in another bed.');
    }
    _encounters[idx] = _takeBed(ClinicalService.fromMap({
      ...enc.toMap(),
      'isAdmissionScheduled': false,
      'isNoShow': false,
      'admissionDateTime': DateTime.now().toUtc().toIso8601String(),
      'wardId': wardId ?? enc.wardId,
      'wardNumber': wardId ?? enc.wardNumber,
      'bedNumber': WardBoard.normaliseBed(bed) ?? enc.bedNumber,
    }, docId: encounterId).copyWith(moduleReasons: enc.moduleReasons));
    _encounters.refresh();
  }

  @override
  Future<String> addWardHandover({required String wardId, required String note}) async {
    // As add_ward_handover (20261224200003).
    if (!_mockCan('nursing_care_plans') && !_mockCan('create_clinical_plan')) {
      throw StateError('Handing over a ward is for its nurses and clinicians.');
    }
    if (!_wards.any((w) => w.id == wardId && w.isActive)) throw StateError('That ward is not in use.');
    if (note.trim().isEmpty) throw StateError('Write the handover first.');
    final id = 'handover_${_wardHandovers.length + 1}';
    _wardHandovers.add(WardHandover(
      id: id,
      wardId: wardId,
      note: note.trim(),
      writtenAt: DateTime.now(),
      writtenByName: _mockUserName ?? 'Staff',
    ));
    return id;
  }

  /// Wards of the signed-in user's current shifts, as the roster gives them;
  /// tests set it.
  List<String> myCurrentWardIds = const [];

  @override
  Future<List<String>> getMyCurrentWardIds() async => myCurrentWardIds;

  @override
  Stream<List<WardHandover>> getWardHandoversStream(String wardId) async* {
    List<WardHandover> of() => _wardHandovers.where((h) => h.wardId == wardId).toList()
      ..sort((a, b) => b.writtenAt.compareTo(a.writtenAt));
    yield of();
    yield* _wardHandovers.stream.map((_) => of());
  }

  @override
  Stream<List<BedMove>> getBedMovesStream(String encounterId) async* {
    List<BedMove> of() => _bedMoves.where((m) => m.encounterId == encounterId).toList();
    yield of();
    yield* _bedMoves.stream.map((_) => of());
  }

  @override
  Stream<List<ErRoomMove>> getErRoomMovesStream(String encounterId) async* {
    List<ErRoomMove> of() => _erRoomMoves.where((m) => m.encounterId == encounterId).toList();
    yield of();
    yield* _erRoomMoves.stream.map((_) => of());
  }

  @override
  Future<String> addErRoom(ErRoom room) async {
    final id = room.id.isEmpty ? 'er_${DateTime.now().millisecondsSinceEpoch}' : room.id;
    _erRooms.add(room.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateErRoom(ErRoom room) async {
    final idx = _erRooms.indexWhere((r) => r.id == room.id);
    if (idx != -1) _erRooms[idx] = room;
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
    final id = clinic.id.isEmpty
        ? 'clinic_${DateTime.now().millisecondsSinceEpoch}'
        : clinic.id;
    // As seed_clinic_quick_orders does: a clinic created without quick
    // orders starts with the default list.
    final newClinic = clinic.copyWith(
      id: id,
      quickOrders: clinic.quickOrders.isEmpty ? OpdQuickOrder.defaults : null,
    );
    _outpatientClinics.add(newClinic);
    return id;
  }

  @override
  Future<void> updateOutpatientClinic(OutpatientClinic clinic) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _outpatientClinics.indexWhere((c) => c.id == clinic.id);
    if (idx != -1) {
      _outpatientClinics[idx] = clinic;
      _outpatientClinics.refresh();
    }
  }

  @override
  Future<void> deleteOutpatientClinic(String clinicId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _outpatientClinics.indexWhere((c) => c.id == clinicId);
    if (idx != -1) {
      final user = Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser
          : null;
      final audit = MasterDataAuditEvent(
        eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
        timestamp: DateTime.now(),
        userId: user?.uid ?? 'system',
        userName: user?.name ?? 'System',
        action: 'archive',
        reason: 'Archived via administrative action',
      );
      _outpatientClinics[idx] = _outpatientClinics[idx].copyWith(
        isActive: false,
        history: [..._outpatientClinics[idx].history, audit],
      );
      _outpatientClinics.refresh();
    }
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
    // Store the request under the id we hand back, as addEncounter does:
    // returning an id that matches nothing stored left the caller unable to
    // find what it had just written.
    _labRequests.add(request.copyWith(id: id));
    return id;
  }

  /// What a laboratory order's functions write, kept as they wrote it on a
  /// save from the app (lab_order_server_keys, 20261221200002).
  static const _labServerKeys = [
    'collectedAt', 'sentAt', 'receivedAt',
    'rejectedAt', 'rejectedBy', 'rejectionReason', 'rejectionNotes', 'rejectionHistory',
    'processingStartedAt', 'processingStartedBy',
    'criticalCallbackTo', 'criticalCallbackAt', 'criticalCallbackBy',
    'criticalCallbackReadBack', 'criticalCallbackNotes',
    'testResults', 'result', 'technicianNotes', 'preliminaryTests', 'incompleteTests',
    'completedAt', 'isExternal', 'externalFacility', 'externalCollectedAt',
    'correctedAt', 'correctedBy', 'correctionReason', 'corrections', 'secondCheckDue',
    'criticalResult', 'accessionNumber',
  ];

  /// The day's specimen count, as next_lab_accession keeps it.
  final Map<String, int> _accessions = {};
  String _nextAccession() {
    final now = DateTime.now();
    final day = '${(now.year % 100).toString().padLeft(2, '0')}'
        '${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final n = (_accessions[day] ?? 0) + 1;
    _accessions[day] = n;
    return 'L$day-${n.toString().padLeft(4, '0')}';
  }

  @override
  Future<void> updateLabRequest(LabActionOrder request) async {
    await Future.delayed(const Duration(milliseconds: 300));
    final idx = _labRequests.indexWhere((r) => r.id == request.id);
    if (idx == -1) return;
    final current = _labRequests[idx];
    // As guard_lab_order keeps them: the specimen, the results, the
    // call-back and the check are the functions' to write, the status moves
    // with them, and completing it without a result is refused.
    if (request.status != current.status &&
        const ['completed', 'reported'].contains(request.status.toLowerCase())) {
      throw StateError('A laboratory order is completed by its results, entered in the laboratory.');
    }
    final held = current.toMap();
    _labRequests[idx] = LabActionOrder.fromMap({
      for (final e in request.toMap().entries)
        if (!_labServerKeys.contains(e.key)) e.key: e.value,
      for (final k in _labServerKeys)
        if (held.containsKey(k)) k: held[k],
      'status': current.status,
      'requestedById': current.requestedById,
      ...?current.resultReview?.toMap(),
    });
  }

  @override
  Future<void> deleteLabRequest(String requestId) async {
    await Future.delayed(const Duration(milliseconds: 300));
    _labRequests.removeWhere((r) => r.id == requestId);
  }

  // Lab Catalog & Results
  @override
  Stream<List<LabTest>> getLabCatalogStream({bool activeOnly = true}) async* {
    List<LabTest> filter() =>
        activeOnly ? _labCatalog.where((t) => t.isActive).toList() : _labCatalog.toList();
    yield filter();
    await for (final _ in _labCatalog.stream) {
      yield filter();
    }
  }

  @override
  Future<List<LabTest>> getLabCatalog({bool activeOnly = true}) async {
    return activeOnly ? _labCatalog.where((t) => t.isActive).toList() : _labCatalog.toList();
  }

  @override
  Future<String> saveLabTest(LabTest test) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final id = test.id.isEmpty ? 'lt_${DateTime.now().microsecondsSinceEpoch}' : test.id;
    final clash = _labCatalog.firstWhereOrNull(
      (t) => t.id != id && t.code.toLowerCase() == test.code.toLowerCase(),
    );
    if (clash != null) {
      throw StateError('Code ${test.code} is already used by ${clash.name}.');
    }
    final before = _labCatalog.firstWhereOrNull((t) => t.id == id);
    for (final old in before?.components ?? const <LabTestComponent>[]) {
      final kept = test.components.any((c) => c.code == old.code);
      if (!kept && _labResults.any((r) => r.componentId == old.id)) {
        throw StateError('${old.name} has results recorded against it and cannot be removed.');
      }
    }
    var order = 0;
    final saved = test.copyWith(
      id: id,
      components: [
        for (final c in test.components)
          c.copyWith(
            id: c.id.isEmpty ? 'cmp_${id}_${c.code}' : c.id,
            labTestId: id,
            sortOrder: order++,
            ranges: [
              for (var i = 0; i < c.ranges.length; i++)
                c.ranges[i].copyWith(
                  id: c.ranges[i].id.isEmpty ? 'rng_${id}_${c.code}_$i' : c.ranges[i].id,
                  componentId: c.id.isEmpty ? 'cmp_${id}_${c.code}' : c.id,
                ),
            ],
          ),
      ],
    );
    final idx = _labCatalog.indexWhere((t) => t.id == id);
    if (idx == -1) {
      _labCatalog.add(saved);
    } else {
      _labCatalog[idx] = saved;
    }
    return id;
  }

  @override
  Future<String> recordBedsideImaging({
    required String patientId,
    required String encounterId,
    required RadiologyActionOrder order,
    String? criticalResponse,
  }) async {
    final critical = order.criticalFinding != null;
    if (critical && (criticalResponse ?? '').trim().isEmpty) {
      throw StateError('A critical finding is recorded with what was done about it.');
    }
    final listId = await placeOrders(patientId: patientId, encounterId: encounterId, actions: [order]);
    final placed = _clinicalActions.lastWhere(
      (a) => a.planId == listId && a is RadiologyActionOrder && a.studyCode == order.studyCode,
    );
    await reviewResult(placed.id, criticalResponse: criticalResponse);
    return placed.id;
  }

  @override
  Stream<List<ImagingStudy>> getImagingCatalogStream({bool activeOnly = true}) async* {
    yield await getImagingCatalog(activeOnly: activeOnly);
    await for (final _ in _imagingCatalog.stream) {
      yield await getImagingCatalog(activeOnly: activeOnly);
    }
  }

  @override
  Future<List<ImagingStudy>> getImagingCatalog({bool activeOnly = true}) async {
    final studies = activeOnly
        ? _imagingCatalog.where((s) => s.isActive).toList()
        : _imagingCatalog.toList();
    return studies..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
  }

  @override
  Future<String> saveImagingStudy(ImagingStudy study) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final id = study.id.isEmpty ? 'is_${DateTime.now().microsecondsSinceEpoch}' : study.id;
    final clash = _imagingCatalog.firstWhereOrNull(
      (s) => s.id != id && s.code == study.code,
    );
    if (clash != null) {
      throw StateError('Code ${study.code} is already used by ${clash.name}.');
    }
    final idx = _imagingCatalog.indexWhere((s) => s.id == id);
    if (idx == -1) {
      _imagingCatalog.add(study.withId(id));
    } else {
      _imagingCatalog[idx] = study.withId(id);
    }
    return id;
  }

  @override
  Stream<List<LabResult>> getLabResultsForActionStream(String actionId) async* {
    List<LabResult> filter() =>
        _labResults.where((r) => r.actionId == actionId).toList();
    yield filter();
    await for (final _ in _labResults.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<LabResult>> getLabResultsForEncounterStream(String encounterId) async* {
    List<LabResult> filter() =>
        _labResults.where((r) => r.encounterId == encounterId).toList();
    yield filter();
    await for (final _ in _labResults.stream) {
      yield filter();
    }
  }

  @override
  Stream<List<LabResult>> getLabResultsForPatientStream(String patientId) async* {
    List<LabResult> filter() =>
        _labResults.where((r) => r.patientId == patientId).toList()
          ..sort((a, b) => b.reportedAt.compareTo(a.reportedAt));
    yield filter();
    await for (final _ in _labResults.stream) {
      yield filter();
    }
  }

  @override
  Future<bool> recordLabResults({
    required LabActionOrder order,
    required List<LabResult> results,
    Map<String, String>? basedOn,
    String? correctionReason,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    // As record_lab_results refuses.
    _requireCan('enter_lab_results', 'enter laboratory results');
    final idx = _labRequests.indexWhere((r) => r.id == order.id);
    if (idx == -1) throw StateError('That request no longer exists.');
    final current = _labRequests[idx];
    switch (current.status.toLowerCase()) {
      case 'rejected':
        throw StateError('The specimen was rejected; it must be redrawn before results are entered.');
      case 'cancelled':
        throw StateError('This request was cancelled, so it takes no results.');
      case 'discontinued' when current.completedAt == null:
        throw StateError('This request was stopped, so it takes no results.');
      case 'held':
        throw StateError('This request is on hold; it takes results once it is released.');
      case 'requested':
        throw StateError('This specimen has not been recorded as drawn or received. Mark it received first.');
    }
    if (current.tests.isNotEmpty &&
        current.tests.every((t) => LabNumber.isNotRun(order.testResults[t] ?? '')) &&
        current.tests.every((t) => (order.testResults[t] ?? '').trim().isNotEmpty)) {
      throw StateError('Nothing on this request was run. Cancel it instead, with the reason.');
    }
    if (basedOn != null &&
        (basedOn.length != current.testResults.length ||
            basedOn.entries.any((e) => current.testResults[e.key] != e.value))) {
      throw StateError('Somebody else has entered results on this request since you opened it. '
          'Open it again to see theirs.');
    }
    final released = current.isCompleted;
    final correcting = released &&
        (order.testResults.length != current.testResults.length ||
            order.testResults.entries.any((e) => current.testResults[e.key] != e.value));
    final reason = correctionReason?.trim() ?? '';
    if (correcting && reason.isEmpty) {
      throw StateError('A released result is corrected with a reason.');
    }
    final now = DateTime.now();
    final me = _mockUserId;
    // Each value beside the one it replaces; one sent again unchanged is not
    // filed twice. A critical value or a correction waits for a second check.
    final filed = <LabResult>[];
    for (final r in results) {
      LabResult? earlier;
      for (final l in _labResults) {
        if (l.actionId != current.id || l.componentCode != r.componentCode) continue;
        if (earlier == null || !l.reportedAt.isBefore(earlier.reportedAt)) earlier = l;
      }
      if (earlier != null &&
          earlier.textValue == r.textValue &&
          earlier.status == r.status &&
          (earlier.unit ?? '') == (r.unit ?? '')) {
        continue;
      }
      final correction = released && earlier != null ? reason : null;
      final judged = _judgedByServer(r);
      filed.add(LabResult(
        id: 'lr_${now.microsecondsSinceEpoch}_${filed.length}',
        actionId: current.id,
        patientId: current.patientId,
        encounterId: current.encounterId,
        componentId: r.componentId,
        componentCode: r.componentCode,
        componentName: r.componentName,
        unit: r.unit,
        numericValue: judged.number,
        textValue: r.textValue,
        refRangeLow: r.refRangeLow,
        refRangeHigh: r.refRangeHigh,
        refRangeText: r.refRangeText,
        flag: judged.flag,
        technicianNotes: r.technicianNotes,
        status: r.status,
        reportedBy: me,
        reportedAt: now,
        createdAt: now,
        supersedesId: earlier?.id,
        correctionReason: correction,
        checkDue: judged.flag.isCritical || correction != null,
      ));
    }
    _labResults.addAll(filed);
    final checkDue = _labResults.any((l) => l.actionId == current.id && l.awaitsSecondCheck);
    final critical = LabResult.latestFor(current.id, _labResults).any((l) => l.isCritical);
    final entered = LabActionOrder.fromMap({
      ...current.toMap(),
      ...?current.resultReview?.toMap(),
      'secondCheckDue': checkDue,
      'criticalResult': critical,
      if (correcting) ...{
        'correctionReason': reason,
        'correctedAt': now.toUtc().toIso8601String(),
        'corrections': [
          ...current.corrections,
          {'at': now.toUtc().toIso8601String(), 'reason': reason, 'before': current.testResults, 'after': order.testResults},
        ],
      },
      'testResults': order.testResults,
      'result': order.result,
      'technicianNotes': order.technicianNotes,
      'attachments': order.attachments,
      'preliminaryTests': order.preliminaryTests,
      'incompleteTests': order.incompleteTests,
      'resultDraft': null,
      'updatedAt': now.toUtc().toIso8601String(),
    });
    final ready = entered.readyToComplete;
    _labRequests[idx] = ready ? entered.copyWith(status: 'completed', completedAt: now) : entered;
    _labResults.refresh();
    return ready || released;
  }

  /// The number and flag evaluate_lab_flag files [r] with (20261221200003):
  /// the screen's flag is not taken. A catalog component judges it, a
  /// number or an answer; with none, a number is judged against the row's
  /// own range and an answer is abnormal only for positive, reactive or
  /// detected.
  ({double? number, LabResultFlag flag}) _judgedByServer(LabResult r) {
    LabTestComponent? component;
    for (final t in _labCatalog) {
      for (final c in t.components) {
        if (r.componentId != null && c.id == r.componentId) component = c;
      }
    }
    final number = component == null || component.resultType == LabResultTypes.numeric
        ? (r.numericValue ?? LabNumber.parse(r.textValue))
        : null;
    if (component != null) return (number: number, flag: component.flagFor(r.textValue));
    if (number == null) {
      final answer = r.textValue.trim().toLowerCase();
      return (
        number: null,
        flag: const ['positive', 'reactive', 'detected'].contains(answer)
            ? LabResultFlag.abnormal
            : LabResultFlag.normal,
      );
    }
    final flag = r.refRangeLow != null && number < r.refRangeLow!
        ? LabResultFlag.low
        : r.refRangeHigh != null && number > r.refRangeHigh!
            ? LabResultFlag.high
            : LabResultFlag.normal;
    return (number: number, flag: flag);
  }

  @override
  Future<int> checkLabResults(String actionId) async {
    await Future.delayed(const Duration(milliseconds: 100));
    // As check_lab_results refuses.
    _requireCan('enter_lab_results', 'make a second check');
    final due = [
      for (final r in _labResults)
        if (r.actionId == actionId && r.awaitsSecondCheck) r,
    ];
    if (due.isEmpty) throw StateError('Nothing on this request is waiting for a second check.');
    final me = _mockUserId;
    if (due.any((r) => r.reportedBy != null && r.reportedBy == me)) {
      throw StateError('A second check is made by somebody other than whoever entered the result.');
    }
    final now = DateTime.now();
    for (var i = 0; i < _labResults.length; i++) {
      if (due.contains(_labResults[i])) {
        _labResults[i] = _labResults[i].copyWith(checkedAt: now, checkedByName: 'Staff');
      }
    }
    _labResults.refresh();
    final idx = _labRequests.indexWhere((r) => r.id == actionId);
    if (idx != -1) _labRequests[idx] = _labRequests[idx].copyWith(secondCheckDue: false);
    return due.length;
  }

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
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final now = DateTime.now();
    // As record_outside_lab_results refuses them.
    if (externalFacility.trim().isEmpty) {
      throw StateError('Name the facility that ran the tests.');
    }
    if (externalCollectedAt.isAfter(now.add(const Duration(minutes: 5)))) {
      throw StateError('A specimen cannot have been collected in the future.');
    }
    if (results.isEmpty) throw StateError('Enter at least one value.');
    final actionId = 'lab_ext_${now.millisecondsSinceEpoch}';
    final order = LabActionOrder(
      id: actionId,
      patientId: patientId,
      encounterId: encounterId,
      planId: '',
      requestedBy: 'Clinician (Outside Record)',
      createdAt: now,
      updatedAt: now,
      priority: ActionPriority.routine,
      status: 'completed',
      tests: tests,
      completedAt: externalCollectedAt,
      collectedAt: externalCollectedAt,
      receivedAt: externalCollectedAt,
      attachments: attachments,
      clinicalNotes: clinicalNotes,
      isExternal: true,
      externalFacility: externalFacility,
      externalCollectedAt: externalCollectedAt,
      title: 'Outside Lab: ${tests.join(", ")}',
    );
    _labRequests.add(order);
    final taggedResults = results.map((r) => r.copyWith(
      actionId: actionId,
      patientId: patientId,
      encounterId: encounterId,
      isExternal: true,
      externalFacility: externalFacility,
      externalCollectedAt: externalCollectedAt,
      reportedAt: externalCollectedAt,
      createdAt: now,
    )).toList();
    _labResults.addAll(taggedResults);
    _labResults.refresh();
    return actionId;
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
    _radiologyRequests.add(request.copyWith(id: id));
    return id;
  }

  @override
  Future<void> reviewResult(String actionId, {String? criticalResponse}) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // The same refusals, and the same stamp, as review_result().
    ClinicalAction? current = _labRequests.firstWhereOrNull((r) => r.id == actionId) ??
        _radiologyRequests.firstWhereOrNull((r) => r.id == actionId) ??
        _clinicalActions.firstWhereOrNull((a) => a.id == actionId);
    if (current == null) throw StateError('That request no longer exists.');
    if (current is! LabActionOrder && current is! RadiologyActionOrder) {
      throw StateError('Only a laboratory or imaging result is reviewed.');
    }
    if (!hasResult(current)) throw StateError('There is no result to review yet.');
    if (!awaitsResultReview(current)) return;
    final critical = hasCriticalResult(current, _labResults);
    final response = criticalResponse?.trim();
    if (critical && (response == null || response.isEmpty)) {
      throw StateError('A critical result is signed off with what was done about it.');
    }

    final uid = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser?.uid
        : null;
    final completedAt = switch (current) {
      LabActionOrder a => a.completedAt,
      RadiologyActionOrder a => a.completedAt,
      _ => null,
    };
    final reviewed = parseClinicalActionFromMap({
      ...current.toMap(),
      'resultReviewedAt': AppDateTimeUtils.toUtcIsoRequired(DateTime.now()),
      'resultReviewedById': uid,
      'resultReviewedBy': uid,
      'resultReviewedFor': AppDateTimeUtils.toUtcIso(completedAt),
      if (critical) 'resultReviewCriticalResponse': response,
    });
    void replaceIn<T extends ClinicalAction>(RxList<T> list) {
      final i = list.indexWhere((a) => a.id == actionId);
      if (i != -1) list[i] = reviewed as T;
    }
    replaceIn(_labRequests);
    replaceIn(_radiologyRequests);
    replaceIn(_clinicalActions);
  }

  final RxList<StandingOrderCheck> _standingOrderChecks = <StandingOrderCheck>[].obs;

  @override
  Stream<List<StandingOrderCheck>> getStandingOrderChecksForEncounterStream(
    String encounterId,
  ) async* {
    List<StandingOrderCheck> filter() =>
        _standingOrderChecks.where((c) => c.encounterId == encounterId).toList();
    yield filter();
    await for (final _ in _standingOrderChecks.stream) {
      yield filter();
    }
  }

  /// Emits [select] now and again whenever any of [sources] changes.
  Stream<List<T>> _watch<T>(List<RxList<Object?>> sources, List<T> Function() select) {
    late StreamController<List<T>> controller;
    final subs = <StreamSubscription<Object?>>[];
    controller = StreamController<List<T>>(
      onListen: () {
        controller.add(select());
        for (final s in sources) {
          subs.add(s.stream.listen((_) {
            if (!controller.isClosed) controller.add(select());
          }));
        }
      },
      onCancel: () async {
        for (final sub in subs) {
          await sub.cancel();
        }
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncountersStream(List<String> encounterIds) {
    final ids = encounterIds.toSet();
    return _watch([_clinicalActions, _labRequests, _radiologyRequests], () {
      final byId = <String, ClinicalAction>{};
      for (final a in [..._clinicalActions, ..._labRequests, ..._radiologyRequests]) {
        if (ids.contains(a.encounterId) && a is! MedicationActionOrder) byId[a.id] = a;
      }
      return byId.values.toList();
    });
  }

  @override
  Stream<List<StandingOrderCheck>> getStandingOrderChecksForEncountersStream(
    List<String> encounterIds,
  ) {
    final ids = encounterIds.toSet();
    return _watch([_standingOrderChecks],
        () => _standingOrderChecks.where((c) => ids.contains(c.encounterId)).toList());
  }

  @override
  Stream<List<LabResult>> getLabResultsForActionsStream(List<String> actionIds) {
    final ids = actionIds.toSet();
    return _watch([_labResults], () => _labResults.where((r) => ids.contains(r.actionId)).toList());
  }

  final List<ActionEvent> _actionEvents = [];

  @override
  Future<List<ActionEvent>> getActionEvents(String actionId) async =>
      [for (final e in _actionEvents) if (e.actionId == actionId) e];

  @override
  Future<int> stopLabSeries(String seriesId, String reason) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // The same refusals and writes as stop_lab_series().
    final why = reason.trim();
    if (why.isEmpty) throw StateError('A lab series is stopped with a reason.');
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    var cancelled = 0;
    for (var i = 0; i < _clinicalActions.length; i++) {
      final a = _clinicalActions[i];
      if (a is! LabActionOrder || a.seriesId != seriesId) continue;
      if (!const {'requested', 'held'}.contains(a.status.toLowerCase())) continue;
      _clinicalActions[i] = parseClinicalActionFromMap({
        ...a.toMap(),
        'status': 'cancelled',
        'cancelReason': why,
        'cancelledBy': user?.name ?? 'Staff',
      });
      cancelled++;
    }
    if (cancelled == 0) throw StateError('No draw of that series is left to stop.');
    _clinicalActions.refresh();
    return cancelled;
  }

  LabRoundTimes _labRoundTimes = LabRoundTimes.defaults;

  @override
  Future<LabRoundTimes> getLabRoundTimes() async => _labRoundTimes;

  @override
  Future<void> setLabRoundTimes(LabRoundTimes times) async => _labRoundTimes = times;

  String _facilityTimeZone = 'UTC';

  @override
  Future<String> getFacilityTimeZone() async => _facilityTimeZone;

  @override
  Future<void> setFacilityTimeZone(String timeZone) async {
    if (timeZone.trim().isEmpty) throw StateError('There is no time zone called "".');
    _facilityTimeZone = timeZone.trim();
  }

  String _facilityName = 'Field Hospital';

  @override
  Future<String> getFacilityName() async => _facilityName;

  @override
  Future<void> setFacilityName(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw StateError('The facility needs a name.');
    if (clean.length > 80) throw StateError('A facility name is 80 characters at most.');
    _facilityName = clean;
  }

  @override
  Future<void> completeFollowUp(String actionId, {String? note}) =>
      _closeFollowUp(actionId, 'completed', note?.trim() ?? '');

  @override
  Future<void> cancelFollowUp(String actionId, String reason) async {
    if (reason.trim().isEmpty) {
      throw StateError('A follow-up is cancelled with a reason.');
    }
    await _closeFollowUp(actionId, 'cancelled', reason.trim());
  }

  /// The same refusals and writes as close_follow_up().
  Future<void> _closeFollowUp(String actionId, String status, String note) async {
    await Future.delayed(const Duration(milliseconds: 120));
    final i = _clinicalActions.indexWhere((a) => a.id == actionId);
    if (i == -1) throw StateError('That follow-up no longer exists.');
    final action = _clinicalActions[i];
    if (action is! FollowUpActionOrder) throw StateError('Order $actionId is not a follow-up.');
    if (actionStanding(action).isClosed) throw StateError('This follow-up is already closed.');
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final at = DateTime.now();
    _clinicalActions[i] = parseClinicalActionFromMap({
      ...action.toMap(),
      'status': status,
      if (status == 'completed') ...{
        'completedAt': at.toUtc().toIso8601String(),
        'completedBy': user?.name ?? 'Staff',
        if (note.isNotEmpty) 'completionNote': note,
      } else ...{
        'cancelReason': note,
        'cancelledAt': at.toUtc().toIso8601String(),
        'cancelledBy': user?.name ?? 'Staff',
      },
    });
    _actionEvents.add(ActionEvent(
      id: 'event_${at.microsecondsSinceEpoch}',
      actionId: actionId,
      at: at,
      kind: 'status',
      fromStatus: action.status,
      toStatus: status,
      byName: user?.name ?? 'Staff',
      note: note.isEmpty ? null : note,
    ));
  }

  @override
  Future<void> discontinueOrder(String actionId, String reason) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // The same refusals as discontinue_order().
    final why = reason.trim();
    if (why.isEmpty) throw StateError('An order is discontinued with a reason.');
    final i = _clinicalActions.indexWhere((a) => a.id == actionId);
    if (i == -1) throw StateError('That order no longer exists.');
    final action = _clinicalActions[i];
    if (actionStanding(action).isClosed) throw StateError('This order is already closed.');
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    _clinicalActions[i] = parseClinicalActionFromMap({
      ...action.toMap(),
      'status': 'discontinued',
      'discontinueReason': why,
    });
    _actionEvents.add(ActionEvent(
      id: 'event_${DateTime.now().microsecondsSinceEpoch}',
      actionId: actionId,
      at: DateTime.now(),
      kind: 'status',
      fromStatus: action.status,
      toStatus: 'discontinued',
      byName: user?.name ?? 'Staff',
      note: why,
    ));
  }

  @override
  Future<void> cancelOrder(String actionId, String reason) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // The same refusals as cancel_order().
    final why = reason.trim();
    if (why.isEmpty) throw StateError('An order is cancelled with a reason.');
    final i = _clinicalActions.indexWhere((a) => a.id == actionId);
    if (i == -1) throw StateError('That order no longer exists.');
    final action = _clinicalActions[i];
    if (!cancellableCategories.contains(action.actionCategory)) {
      throw StateError(
          'Only a lab, an imaging study, a procedure or a consult is cancelled; other orders are discontinued.');
    }
    if (actionStanding(action).isClosed) throw StateError('This order is already closed.');
    if (hasResult(action)) throw StateError('This order has a result; it can no longer be cancelled.');
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    _clinicalActions[i] = parseClinicalActionFromMap({
      ...action.toMap(),
      'status': 'cancelled',
      'cancelReason': why,
    });
    _actionEvents.add(ActionEvent(
      id: 'event_${DateTime.now().microsecondsSinceEpoch}',
      actionId: actionId,
      at: DateTime.now(),
      kind: 'status',
      fromStatus: action.status,
      toStatus: 'cancelled',
      byName: user?.name ?? 'Staff',
      note: why,
    ));
  }

  @override
  Future<String> enterVerbalOrder({
    required String encounterId,
    required ClinicalAction order,
    required String mode,
    required String orderedById,
  }) async {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final id = 'action_${DateTime.now().microsecondsSinceEpoch}';
    _clinicalActions.add(parseClinicalActionFromMap({
      ...order.toMap(),
      'id': id,
      'encounterId': encounterId,
      'requestedById': orderedById,
      'orderMode': mode,
      'readBack': true,
      'enteredBy': user?.name ?? 'Staff',
      'enteredById': user?.uid,
    }));
    return id;
  }

  @override
  Future<void> cosignOrder(String actionId, {String? reason}) async {
    final i = _clinicalActions.indexWhere((a) => a.id == actionId);
    if (i == -1) throw StateError('That order no longer exists.');
    final a = _clinicalActions[i];
    final verbal = a.verbal;
    if (verbal == null) throw StateError('Only a verbal or telephone order is cosigned.');
    if (verbal.isCosigned) return;
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    // As cosign_order (20261213200000): the doctor who gave it, or a reason.
    if (user != null &&
        a.requestedById != user.uid &&
        (reason == null || reason.trim().isEmpty)) {
      throw StateError(
          'This order was given by another doctor. Say why you are cosigning it for them.');
    }
    _clinicalActions[i] = parseClinicalActionFromMap({
      ...a.toMap(),
      'orderMode': verbal.mode,
      'enteredBy': verbal.enteredBy,
      'enteredById': verbal.enteredById,
      'cosignedAt': AppDateTimeUtils.toUtcIsoRequired(DateTime.now()),
      'cosignedBy': user?.name ?? 'Staff',
    });
  }

  @override
  Future<int> releaseOrders(List<String> actionIds) async {
    var count = 0;
    for (var i = 0; i < _clinicalActions.length; i++) {
      final a = _clinicalActions[i];
      if (!actionIds.contains(a.id) || !a.isHeld) continue;
      _clinicalActions[i] = parseClinicalActionFromMap({
        ...a.toMap(),
        'status': a.releaseStatus ?? 'requested',
        'releasedAt': AppDateTimeUtils.toUtcIsoRequired(DateTime.now()),
      });
      count++;
    }
    return count;
  }

  @override
  Future<String> replaceOrder(
    String actionId,
    String reason,
    ClinicalAction replacement,
  ) async {
    final old = _clinicalActions.firstWhereOrNull((a) => a.id == actionId);
    if (old != null && !isStandingOrder(old)) {
      throw StateError('Only a standing order is modified; repeat any other.');
    }
    await discontinueOrder(actionId, reason);
    final id = 'action_${DateTime.now().microsecondsSinceEpoch}';
    _clinicalActions.add(parseClinicalActionFromMap({
      ...replacement.toMap(),
      'id': id,
      'planId': old?.planId ?? replacement.planId,
      'replacesId': actionId,
    }));
    return id;
  }

  @override
  Future<int> acknowledgeOrders(List<String> actionIds) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // The same stamp as acknowledge_orders().
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    var count = 0;
    void stampIn<T extends ClinicalAction>(RxList<T> list) {
      for (var i = 0; i < list.length; i++) {
        final a = list[i];
        if (!actionIds.contains(a.id)) continue;
        final ack = a.acknowledgement;
        final ordered = a.actionCategory == ActionCategory.nursingInstruction &&
            a.status.toLowerCase() == 'ordered';
        if (ack != null && !ack.backfilled && !ordered) continue;
        final real = ack != null && !ack.backfilled;
        list[i] = parseClinicalActionFromMap({
          ...a.toMap(),
          if (ordered) 'status': 'acknowledged',
          'acknowledgedAt': AppDateTimeUtils.toUtcIsoRequired(
              real ? ack.acknowledgedAt : DateTime.now()),
          // Never null: a stamp with nobody's id reads as one written before
          // acknowledgement began, and would be stamped again.
          'acknowledgedById': real ? ack.acknowledgedById : (user?.uid ?? 'staff'),
          'acknowledgedBy': real ? ack.acknowledgedBy : (user?.name ?? 'Staff'),
        }) as T;
        count++;
      }
    }
    stampIn(_clinicalActions);
    stampIn(_labRequests);
    stampIn(_radiologyRequests);
    return count;
  }

  @override
  Future<void> recordStandingOrderCheck(String actionId, {String? note}) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // The same refusals as record_standing_order_check().
    final action = _clinicalActions.firstWhereOrNull((a) => a.id == actionId);
    if (action == null) throw StateError('That order no longer exists.');
    if (!isStandingOrder(action)) {
      throw StateError('Only a nursing instruction or a monitoring order is recorded as done.');
    }
    if (actionStanding(action).isClosed) throw StateError('This order is no longer in force.');
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final trimmed = note?.trim();
    _standingOrderChecks.add(StandingOrderCheck(
      id: 'check_${DateTime.now().microsecondsSinceEpoch}',
      actionId: actionId,
      encounterId: action.encounterId,
      doneAt: DateTime.now(),
      doneById: user?.uid,
      doneByName: user?.name ?? 'Staff',
      note: trimmed == null || trimmed.isEmpty ? null : trimmed,
    ));
  }

  @override
  Future<void> advanceLabSpecimen({
    required String labRequestId,
    required LabSpecimenStage to,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // As advance_lab_specimen refuses: the laboratory receives; the ward
    // draws and sends.
    if (to == LabSpecimenStage.received) {
      _requireCan('enter_lab_results', 'receive a specimen');
    } else if (!_mockCan('collect_specimen') && !_mockCan('enter_lab_results')) {
      throw StateError('You do not have permission to record a specimen.');
    }
    final idx = _labRequests.indexWhere((r) => r.id == labRequestId);
    if (idx == -1) throw StateError('That request no longer exists.');
    final request = _labRequests[idx];

    // The same order and the same refusals as advance_lab_specimen().
    if (request.isCompleted) {
      throw StateError(
        'That request is already ${request.status}, so its specimen cannot be moved.',
      );
    }
    final now = DateTime.now();
    if (request.isRejected) {
      // A refused specimen is drawn again, and only that.
      if (to != LabSpecimenStage.collected) {
        throw StateError('A rejected specimen must be redrawn before it is ${to.label.toLowerCase()}.');
      }
      _labRequests[idx] = request.copyWith(
        status: to.name,
        updatedAt: now,
        collectedAt: now,
        clearRejection: true,
        // A redraw is a new specimen, with a number of its own.
        accessionNumber: _nextAccession(),
        rejectionHistory: [
          ...request.rejectionHistory,
          {
            'accessionNumber': request.accessionNumber,
            'rejectedAt': request.rejectedAt?.toUtc().toIso8601String(),
            'rejectedBy': request.rejectedBy,
            'rejectionReason': request.rejectionReason,
            'rejectionNotes': request.rejectionNotes,
            'redrawnAt': now.toUtc().toIso8601String(),
          },
        ],
      );
      return;
    }
    final from = LabSpecimenStage.of(request);
    if (to.index <= from.index) {
      throw StateError('That specimen is already ${from.label.toLowerCase()}.');
    }
    _labRequests[idx] = request.copyWith(
      status: to.name,
      updatedAt: now,
      collectedAt: to == LabSpecimenStage.collected ? now : null,
      sentAt: to == LabSpecimenStage.sent ? now : null,
      receivedAt: to == LabSpecimenStage.received ? now : null,
      // As advance_lab_specimen numbers it: when drawn, or when received if
      // the laboratory drew it.
      accessionNumber: to == LabSpecimenStage.collected ||
              (to == LabSpecimenStage.received && request.accessionNumber == null)
          ? _nextAccession()
          : null,
    );
  }

  @override
  Future<void> startLabRun({required String labRequestId}) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // As start_lab_run refuses.
    _requireCan('enter_lab_results', 'start a run');
    final idx = _labRequests.indexWhere((r) => r.id == labRequestId);
    if (idx == -1) throw StateError('That request no longer exists.');
    final request = _labRequests[idx];
    // The same refusals as start_lab_run().
    if (request.isCompleted) {
      throw StateError('That request is already resulted.');
    }
    if (request.status != LabSpecimenStage.received.name) {
      throw StateError('A specimen is run once it is received on the bench.');
    }
    if (request.isRunning) {
      throw StateError('That specimen is already running.');
    }
    final now = DateTime.now();
    _labRequests[idx] = request.copyWith(
      updatedAt: now,
      processingStartedAt: now,
      processingStartedBy: 'Staff',
    );
  }

  @override
  Future<void> rejectLabSpecimen({
    required String labRequestId,
    required String reason,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // As reject_lab_specimen refuses.
    if (!_mockCan('collect_specimen') && !_mockCan('enter_lab_results')) {
      throw StateError('You do not have permission to reject a specimen.');
    }
    final idx = _labRequests.indexWhere((r) => r.id == labRequestId);
    if (idx == -1) throw StateError('That request no longer exists.');
    final request = _labRequests[idx];
    if (LabRejectionReason.fromCode(reason) == null) {
      throw StateError('$reason is not a rejection reason.');
    }
    if (request.isCompleted || request.isRejected) {
      throw StateError(
        'That request is already ${request.status}, so its specimen cannot be rejected.',
      );
    }
    final now = DateTime.now();
    _labRequests[idx] = request.copyWith(
      status: 'rejected',
      updatedAt: now,
      rejectionReason: reason,
      rejectionNotes: notes,
      rejectedAt: now,
      rejectedBy: 'Staff',
    );
  }

  @override
  Future<void> recordLabCriticalCallback({
    required String labRequestId,
    required String recipientName,
    required bool readBackConfirmed,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // As record_lab_critical_callback refuses (20261221200004).
    if (recipientName.trim().isEmpty) {
      throw StateError('Recipient clinician or nurse name is required.');
    }
    if (!readBackConfirmed) {
      throw StateError('A critical value is phoned through with the value read back.');
    }
    _requireCan('enter_lab_results', 'record a critical value callback');
    final idx = _labRequests.indexWhere((r) => r.id == labRequestId);
    if (idx == -1) throw StateError('That request no longer exists.');
    if (!LabResult.latestFor(labRequestId, _labResults).any((r) => r.isCritical)) {
      throw StateError('This request has no critical value to phone through.');
    }
    final request = _labRequests[idx];
    final now = DateTime.now();
    _labRequests[idx] = request.copyWith(
      updatedAt: now,
      criticalCallbackTo: recipientName.trim(),
      criticalCallbackReadBack: true,
      criticalCallbackNotes: notes,
      criticalCallbackAt: now,
      criticalCallbackBy: 'Staff',
    );
  }

  // --- Blood bank ---
  // The server is the authority (20260916400000_blood_unit_registry.sql);
  // this keeps the same rules so the offline mock refuses what the database
  // would refuse, rather than letting a test pass on something production
  // rejects.
  final RxList<BloodUnit> _bloodUnits = <BloodUnit>[].obs;

  @override
  Stream<List<BloodUnit>> getBloodUnitsStream() async* {
    List<BloodUnit> sorted() =>
        [..._bloodUnits]..sort((a, b) => a.useBy.compareTo(b.useBy));
    yield sorted();
    await for (final _ in _bloodUnits.stream) {
      yield sorted();
    }
  }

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
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final number = donationNumber.trim();
    if (number.isEmpty) {
      throw StateError('Enter the donation number.');
    }
    if (volumeMl <= 0) {
      throw StateError('Enter the volume in mL.');
    }
    if (_bloodUnits.any(
      (u) => u.donationNumber.trim().toLowerCase() == number.toLowerCase(),
    )) {
      throw StateError('Unit $number is already in the registry.');
    }
    // A bag known to be positive is turned away at the door rather than
    // received and then discarded.
    if (screening.values.any((s) => s.result == ScreeningResult.reactive)) {
      throw StateError(
        'Unit $number arrived with a reactive screening result and cannot be '
        'received.',
      );
    }
    final collected = collectedAt ?? DateTime.now();
    final expiry =
        expiresAt ?? BloodUnit.defaultExpiry(component, isFresh, collected);
    if (!expiry.isAfter(DateTime.now())) {
      throw StateError('Unit $number has already expired.');
    }
    // Complete and clean means the shelf; three of five is the same as none.
    final complete = BloodScreeningAssay.values.every(
        (a) => screening[a]?.result == ScreeningResult.nonReactive);
    final id = 'bu_${DateTime.now().microsecondsSinceEpoch}';
    _bloodUnits.add(BloodUnit(
      id: id,
      donationNumber: number,
      component: component,
      abo: abo,
      rh: rh,
      isFresh: isFresh,
      volumeMl: volumeMl,
      collectedAt: collected,
      expiresAt: expiry,
      status: complete ? BloodUnitStatus.available : BloodUnitStatus.quarantine,
      locationCode: locationCode,
      donorId: donorId,
      supplierRef: supplierRef,
      screening: screening,
      screeningSource: complete ? screeningSource : null,
    ));
    return id;
  }

  @override
  Future<BloodUnitStatus> recordBloodUnitScreening(
    String bloodUnitId,
    Map<BloodScreeningAssay, BloodScreening> screening,
  ) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _bloodUnits.indexWhere((u) => u.id == bloodUnitId);
    if (idx == -1) throw StateError('Unit $bloodUnitId was not found.');
    final unit = _bloodUnits[idx];
    if (unit.status != BloodUnitStatus.quarantine &&
        unit.status != BloodUnitStatus.available) {
      throw StateError(
        'Unit ${unit.donationNumber} is ${unit.status.displayName.toLowerCase()}, '
        'so its screening can no longer be set.',
      );
    }
    final screened = _copyWithScreening(unit, screening);
    final status = screened.screeningReactive
        ? BloodUnitStatus.discarded
        : screened.screeningComplete
            ? BloodUnitStatus.available
            : BloodUnitStatus.quarantine;
    // Whatever it arrived with, a panel finished here is this laboratory's.
    _bloodUnits[idx] = BloodUnit.fromMap({
      ..._copyWithStatus(
        screened,
        status,
        discardReason:
            status == BloodUnitStatus.discarded ? 'reactiveScreening' : null,
      ).toMap(),
      'screeningSource': status == BloodUnitStatus.quarantine
          ? null
          : ScreeningSource.onSite.name,
    });
    return status;
  }

  @override
  Future<void> discardBloodUnit(String bloodUnitId, String reason) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final trimmed = reason.trim();
    if (trimmed.isEmpty) {
      throw StateError('Say why the unit is being discarded.');
    }
    final idx = _bloodUnits.indexWhere((u) => u.id == bloodUnitId);
    if (idx == -1) throw StateError('Unit $bloodUnitId was not found.');
    final unit = _bloodUnits[idx];
    if (unit.status.isTerminal) {
      throw StateError(
        'Unit ${unit.donationNumber} is already ${unit.status.displayName.toLowerCase()}.',
      );
    }
    _bloodUnits[idx] =
        _copyWithStatus(unit, BloodUnitStatus.discarded, discardReason: trimmed);
  }

  @override
  Future<int> expireBloodUnits() async {
    await Future.delayed(const Duration(milliseconds: 100));
    final now = DateTime.now();
    var swept = 0;
    for (var i = 0; i < _bloodUnits.length; i++) {
      final unit = _bloodUnits[i];
      if (unit.status.isTerminal || !unit.expiredAt(now)) continue;
      _bloodUnits[i] =
          _copyWithStatus(unit, BloodUnitStatus.discarded, discardReason: 'expired');
      swept++;
    }
    if (swept > 0) _bloodUnits.refresh();
    return swept;
  }

  // --- Crossmatch and issue ---
  final RxList<BloodGroupResult> _bloodGroups = <BloodGroupResult>[].obs;
  final RxList<BloodCrossmatch> _crossmatches = <BloodCrossmatch>[].obs;

  final List<BloodGroupChange> _bloodGroupChanges = [];

  List<BloodGroupResult> get _standingGroups =>
      [for (final g in _bloodGroups) if (!g.isVoided) g];

  @override
  Stream<List<BloodGroupResult>> getBloodGroupsStream() async* {
    yield _standingGroups;
    await for (final _ in _bloodGroups.stream) {
      yield _standingGroups;
    }
  }

  @override
  Future<PatientBloodGroupRecord> getPatientBloodGroupRecord(String patientId) async =>
      PatientBloodGroupRecord(
        determinations: [
          for (final g in _bloodGroups.reversed)
            if (g.patientId == patientId) g,
        ],
        changes: [
          for (final c in _bloodGroupChanges.reversed)
            if (c.id.startsWith('$patientId:')) c,
        ],
      );

  @override
  Future<void> changePatientBloodGroup({
    required String patientId,
    required String? group,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw StateError('Say why the blood group is being changed.');
    }
    final idx = _patients.indexWhere((p) => p.id == patientId);
    if (idx == -1) throw StateError('Patient $patientId was not found.');
    final standing = [
      for (final g in _bloodGroups)
        if (g.patientId == patientId && !g.isVoided) g,
    ];
    if (group != null && !standing.any((g) => g.recordLabel == group)) {
      throw StateError('No grouping on record found $group. Group a sample first.');
    }
    var voided = 0;
    if (group != null) {
      for (final (i, g) in _bloodGroups.indexed) {
        if (g.patientId != patientId || g.isVoided || g.recordLabel == group) continue;
        _bloodGroups[i] = BloodGroupResult.fromMap({
          ...g.toMap(),
          'voidedAt': AppDateTimeUtils.toUtcIso(DateTime.now()),
          'voidedByName': 'You',
          'voidReason': reason.trim(),
        });
        voided++;
      }
    }
    final from = _patients[idx].bloodGroup;
    _patients[idx] = Patient.fromMap({
      ..._patients[idx].toMap(),
      'bloodGroup': group,
      'bloodGroupDisputedAt': null,
    }, docId: patientId);
    _bloodGroupChanges.add(BloodGroupChange(
      id: '$patientId:${DateTime.now().microsecondsSinceEpoch}',
      fromGroup: from,
      toGroup: group,
      reason: reason.trim(),
      voidedDeterminations: voided,
      changedByName: 'You',
      changedAt: DateTime.now(),
    ));
  }

  @override
  Future<String> recordBloodGroup({
    required String patientId,
    required AboGroup abo,
    required RhD rh,
    required String specimenId,
    bool antibodyScreenPositive = false,
    String? antibodySpecificity,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 150));
    final specimen = specimenId.trim();
    if (specimen.isEmpty) {
      throw StateError('Name the specimen this group came from.');
    }
    if (_bloodGroups.any((g) =>
        g.patientId == patientId &&
        g.specimenId.trim().toLowerCase() == specimen.toLowerCase())) {
      throw StateError(
        'Specimen $specimen has already been grouped. '
        'The second sample must be an independent draw.',
      );
    }
    final id = 'bg_${DateTime.now().microsecondsSinceEpoch}';
    final idx = _patients.indexWhere((p) => p.id == patientId);
    final current = idx == -1 ? null : _patients[idx].bloodGroup;
    final label = ReportedBloodGroup.label(abo, rh);
    final mismatch = _bloodGroups.any((g) =>
            g.patientId == patientId && !g.isVoided && (g.abo != abo || g.rh != rh)) ||
        (current != null && current != label);
    _bloodGroups.add(BloodGroupResult(
      id: id,
      patientId: patientId,
      abo: abo,
      rh: rh,
      specimenId: specimen,
      determinedAt: DateTime.now(),
      antibodyScreenPositive: antibodyScreenPositive,
      antibodySpecificity: antibodySpecificity,
    ));
    // As record_blood_group does (20261230300000): the first grouping sets
    // the group; a later one that disagrees disputes it, never changes it.
    if (idx != -1) {
      if (current == null && !mismatch) {
        _patients[idx] = Patient.fromMap({
          ..._patients[idx].toMap(),
          'bloodGroup': label,
        }, docId: patientId);
      } else if (current != null && mismatch) {
        _patients[idx] = Patient.fromMap({
          ..._patients[idx].toMap(),
          'bloodGroupDisputedAt': AppDateTimeUtils.toUtcIso(
              _patients[idx].bloodGroupDisputedAt ?? DateTime.now()),
        }, docId: patientId);
      }
    }
    return id;
  }

  @override
  Stream<List<BloodCrossmatch>> getBloodCrossmatchesStream() async* {
    List<BloodCrossmatch> sorted() => [..._crossmatches]
      ..sort((a, b) => b.performedAt.compareTo(a.performedAt));
    yield sorted();
    await for (final _ in _crossmatches.stream) {
      yield sorted();
    }
  }

  BloodUnit _requireUnit(String id) {
    final idx = _bloodUnits.indexWhere((u) => u.id == id);
    if (idx == -1) throw StateError('Unit $id was not found.');
    return _bloodUnits[idx];
  }

  void _setUnit(BloodUnit updated) {
    final idx = _bloodUnits.indexWhere((u) => u.id == updated.id);
    if (idx != -1) _bloodUnits[idx] = updated;
  }

  BloodUnit _held(BloodUnit unit, BloodUnitStatus status, String? patientId) =>
      BloodUnit.fromMap({
        ...unit.toMap(),
        'status': status.name,
        'reservedForPatientId': patientId,
        if (status == BloodUnitStatus.issued)
          'issuedAt': DateTime.now().toUtc().toIso8601String(),
      });

  @override
  Future<void> reserveBloodUnit(String bloodUnitId, String patientId) async {
    await Future.delayed(const Duration(milliseconds: 150));
    final unit = _requireUnit(bloodUnitId);
    if (unit.status != BloodUnitStatus.available) {
      throw StateError(
        'Unit ${unit.donationNumber} is '
        '${unit.status.displayName.toLowerCase()}, so it cannot be reserved.',
      );
    }
    if (unit.expiredAt(DateTime.now())) {
      throw StateError('Unit ${unit.donationNumber} is past its use-by.');
    }
    _setUnit(_held(unit, BloodUnitStatus.reserved, patientId));
  }

  @override
  Future<void> releaseBloodUnit(String bloodUnitId, {String? reason}) async {
    await Future.delayed(const Duration(milliseconds: 150));
    final unit = _requireUnit(bloodUnitId);
    if (unit.status != BloodUnitStatus.reserved &&
        unit.status != BloodUnitStatus.crossmatched) {
      throw StateError(
        'Unit ${unit.donationNumber} is '
        '${unit.status.displayName.toLowerCase()}, so there is nothing to release.',
      );
    }
    _setUnit(_held(unit, BloodUnitStatus.available, null));
  }

  @override
  Future<String> recordCrossmatch({
    required String bloodUnitId,
    required String patientId,
    required String specimenId,
    required DateTime specimenCollectedAt,
    required bool compatible,
    String? method,
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final specimen = specimenId.trim();
    if (specimen.isEmpty) {
      throw StateError('Name the specimen this crossmatch used.');
    }
    if (!DateTime.now()
        .isBefore(specimenCollectedAt.add(bloodSpecimenValidity))) {
      throw StateError(
        'Specimen $specimen is older than ${bloodSpecimenValidity.inHours} '
        'hours; draw a fresh one.',
      );
    }
    final unit = _requireUnit(bloodUnitId);
    const crossmatchable = {
      BloodUnitStatus.available,
      BloodUnitStatus.reserved,
      BloodUnitStatus.crossmatched,
    };
    if (!crossmatchable.contains(unit.status)) {
      throw StateError(
        'Unit ${unit.donationNumber} is '
        '${unit.status.displayName.toLowerCase()}, so it cannot be crossmatched.',
      );
    }
    if (unit.reservedForPatientId != null &&
        unit.reservedForPatientId != patientId) {
      throw StateError(
        'Unit ${unit.donationNumber} is already held for another patient.',
      );
    }

    final id = 'xm_${DateTime.now().microsecondsSinceEpoch}';
    _crossmatches.add(BloodCrossmatch(
      id: id,
      bloodUnitId: bloodUnitId,
      patientId: patientId,
      specimenId: specimen,
      specimenCollectedAt: specimenCollectedAt,
      compatible: compatible,
      method: method,
      performedAt: DateTime.now(),
    ));
    _setUnit(compatible
        ? _held(unit, BloodUnitStatus.crossmatched, patientId)
        : _held(unit, BloodUnitStatus.available, null));
    return id;
  }

  /// The patient's group, by the two-sample rule, or null.
  ConfirmedGroup? _confirmedGroup(String patientId) =>
      BloodCompatibility.confirm(
        _bloodGroups.where((g) => g.patientId == patientId),
      );

  @override
  Future<void> issueBloodUnit({
    required String bloodUnitId,
    required String patientId,
    String? destination,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final now = DateTime.now();
    final unit = _requireUnit(bloodUnitId);
    if (!_patients.any((p) => p.id == patientId)) {
      throw StateError('Patient $patientId was not found.');
    }

    // The same five checks as issue_blood_unit(), in the same order, so the
    // offline mock refuses exactly what the server refuses.
    if (unit.status != BloodUnitStatus.crossmatched) {
      throw StateError(
        'Unit ${unit.donationNumber} is '
        '${unit.status.displayName.toLowerCase()}, not crossmatched.',
      );
    }
    if (unit.reservedForPatientId != patientId) {
      throw StateError(
        'Unit ${unit.donationNumber} is held for another patient.',
      );
    }
    if (unit.expiredAt(now)) {
      throw StateError('Unit ${unit.donationNumber} is past its use-by.');
    }
    if (!unit.screeningComplete) {
      throw StateError(
        'Unit ${unit.donationNumber} has not completed screening.',
      );
    }

    final crossmatch = _crossmatches
        .where((x) => x.bloodUnitId == bloodUnitId && x.compatible)
        .fold<BloodCrossmatch?>(
            null,
            (latest, x) => latest == null || x.performedAt.isAfter(latest.performedAt)
                ? x
                : latest);
    if (crossmatch == null || crossmatch.patientId != patientId) {
      throw StateError(
        'Unit ${unit.donationNumber} has no compatible crossmatch for this patient.',
      );
    }
    if (!crossmatch.specimenValidAt(now)) {
      throw StateError(
        'The crossmatch specimen for unit ${unit.donationNumber} has expired; '
        'draw a fresh one.',
      );
    }

    final group = _confirmedGroup(patientId);
    if (group == null) {
      if (!isUniversalFor(unit.component, unit.abo, unit.rh)) {
        throw StateError(
          'This patient has no confirmed group (two agreeing samples are '
          'needed), so only O negative red cells or AB plasma may be issued.',
        );
      }
    } else {
      final decision = BloodCompatibility.check(
        component: unit.component,
        recipientAbo: group.abo,
        recipientRh: group.rh,
        donorAbo: unit.abo,
        donorRh: unit.rh,
        recipientChildbearing: _childbearing(patientId),
      );
      if (!decision.allowed) {
        throw StateError(decision.reason ?? 'Incompatible unit.');
      }
    }

    _setUnit(_held(unit, BloodUnitStatus.issued, patientId));
  }

  /// Mirrors patient_childbearing_potential(): female, under 50.
  ///
  /// An unknown patient reads as childbearing, which is the stricter branch.
  /// The server cannot reach this case - reserved_for_patient_id is a foreign
  /// key - but here the safe default is the one that refuses, not the one
  /// that lets an RhD positive unit through.
  bool _childbearing(String patientId) {
    final patient = _patients.firstWhereOrNull((p) => p.id == patientId);
    if (patient == null) return true;
    final age = DateTime.now().difference(patient.dateOfBirth).inDays ~/ 365;
    return patient.mayBePregnant &&
        age < BloodCompatibility.childbearingUpperAge;
  }

  @override
  Future<BloodUnitStatus> returnBloodUnit(String bloodUnitId,
      {String? reason}) async {
    await Future.delayed(const Duration(milliseconds: 150));
    final now = DateTime.now();
    final unit = _requireUnit(bloodUnitId);
    if (unit.status != BloodUnitStatus.issued) {
      throw StateError(
        'Unit ${unit.donationNumber} is '
        '${unit.status.displayName.toLowerCase()}, so it cannot be returned.',
      );
    }
    final out = now.difference(unit.issuedAt ?? now);
    if (out > bloodIssueWindow || unit.expiredAt(now)) {
      _setUnit(_copyWithStatus(unit, BloodUnitStatus.discarded,
          discardReason: 'coldChainExcursion'));
      return BloodUnitStatus.discarded;
    }
    _setUnit(BloodUnit.fromMap({
      ...unit.toMap(),
      'status': BloodUnitStatus.available.name,
      'reservedForPatientId': null,
      'issuedAt': null,
    }));
    return BloodUnitStatus.available;
  }

  final RxList<BloodDonor> _donors = <BloodDonor>[].obs;
  final Map<String, String> _unitDonor = {};

  @override
  Stream<List<BloodDonor>> getBloodDonorsStream() async* {
    List<BloodDonor> sorted() =>
        [..._donors]..sort((a, b) => a.name.compareTo(b.name));
    yield sorted();
    await for (final _ in _donors.stream) {
      yield sorted();
    }
  }

  @override
  Future<String> saveBloodDonor(BloodDonor donor) async {
    await Future.delayed(const Duration(milliseconds: 120));
    if (donor.name.trim().isEmpty) {
      throw StateError('Enter the donor\'s name.');
    }
    if (donor.isDeferred &&
        (donor.deferralReason == null || donor.deferralReason!.trim().isEmpty)) {
      throw StateError('Say why the donor is deferred.');
    }
    final idx = _donors.indexWhere((d) => d.id == donor.id);
    if (idx != -1) {
      _donors[idx] = donor;
      return donor.id;
    }
    final id = donor.id.isEmpty
        ? 'dn_${DateTime.now().microsecondsSinceEpoch}'
        : donor.id;
    _donors.add(BloodDonor(
      id: id,
      name: donor.name,
      abo: donor.abo,
      rh: donor.rh,
      contact: donor.contact,
      isDeferred: donor.isDeferred,
      deferralReason: donor.deferralReason,
      deferredUntil: donor.deferredUntil,
      lastDonatedAt: donor.lastDonatedAt,
      notes: donor.notes,
    ));
    return id;
  }

  @override
  Future<String> recordBloodDonation({
    required String donorId,
    double? volumeMl,
    DateTime? collectedAt,
    List<String> bloodUnitIds = const [],
    String? notes,
  }) async {
    await Future.delayed(const Duration(milliseconds: 120));
    final idx = _donors.indexWhere((d) => d.id == donorId);
    if (idx == -1) throw StateError('Donor $donorId was not found.');
    final at = collectedAt ?? DateTime.now();
    final donor = _donors[idx];
    _donors[idx] = BloodDonor(
      id: donor.id,
      name: donor.name,
      abo: donor.abo,
      rh: donor.rh,
      contact: donor.contact,
      isDeferred: donor.isDeferred,
      deferralReason: donor.deferralReason,
      deferredUntil: donor.deferredUntil,
      lastDonatedAt: at,
      notes: donor.notes,
    );
    final id = 'dnt_${DateTime.now().microsecondsSinceEpoch}';
    for (final unitId in bloodUnitIds) {
      _unitDonor[unitId] = donorId;
    }
    return id;
  }

  @override
  Future<List<({String patientId, String patientName, String donationNumber})>>
      bloodLookbackRecipients(String donorId) async {
    await Future.delayed(const Duration(milliseconds: 120));
    return [
      for (final u in _bloodUnits)
        if (_unitDonor[u.id] == donorId &&
            (u.status == BloodUnitStatus.issued ||
                u.status == BloodUnitStatus.transfused) &&
            u.reservedForPatientId != null)
          (
            patientId: u.reservedForPatientId!,
            patientName: _patients
                    .firstWhereOrNull((p) => p.id == u.reservedForPatientId)
                    ?.name ??
                'Unknown patient',
            donationNumber: u.donationNumber,
          ),
    ];
  }

  /// Mirrors emergency_candidates(): universal for the component, and never
  /// RhD positive to anyone who could be sensitised by it.
  List<BloodUnit> _emergencyCandidates(
      BloodComponent component, String patientId) {
    final now = DateTime.now();
    final childbearing = _childbearing(patientId);
    final matches = [
      for (final u in _bloodUnits)
        if (u.status == BloodUnitStatus.available &&
            !u.expiredAt(now) &&
            u.screeningComplete &&
            u.component == component &&
            switch (component) {
              BloodComponent.prbc || BloodComponent.wholeBlood =>
                u.abo == AboGroup.o &&
                    (u.rh == RhD.negative || !childbearing),
              BloodComponent.ffp ||
              BloodComponent.cryoprecipitate =>
                u.abo == AboGroup.ab,
              BloodComponent.platelets => false,
            })
          u,
    ];
    // O negative first, then soonest to expire.
    matches.sort((a, b) {
      if ((a.rh == RhD.negative) != (b.rh == RhD.negative)) {
        return a.rh == RhD.negative ? -1 : 1;
      }
      return a.useBy.compareTo(b.useBy);
    });
    return matches;
  }

  @override
  Future<List<String>> emergencyRelease({
    required String patientId,
    required BloodComponent component,
    required int count,
    required String reason,
  }) async {
    await Future.delayed(const Duration(milliseconds: 150));
    if (reason.trim().isEmpty) {
      throw StateError('Say why blood is being released uncrossmatched.');
    }
    if (count < 1) {
      throw StateError('Say how many units are needed.');
    }
    if (!_patients.any((p) => p.id == patientId)) {
      throw StateError('Patient $patientId was not found.');
    }
    final taken = _emergencyCandidates(component, patientId).take(count);
    final ids = <String>[];
    for (final unit in taken) {
      _setUnit(BloodUnit.fromMap({
        ..._held(unit, BloodUnitStatus.issued, patientId).toMap(),
        'releasedUncrossmatched': true,
      }));
      ids.add(unit.id);
    }
    return ids;
  }

  @override
  Future<Map<BloodComponent, ({int released, int wanted})>> activateMtp({
    required String patientId,
    required String reason,
  }) async {
    if (reason.trim().isEmpty) {
      throw StateError('Say why the protocol is being activated.');
    }
    // The seeded 1:1:1 pack of blood_mtp_ratios.
    const pack = {
      BloodComponent.prbc: 4,
      BloodComponent.ffp: 4,
      BloodComponent.platelets: 4,
    };
    final result = <BloodComponent, ({int released, int wanted})>{};
    for (final entry in pack.entries) {
      final ids = await emergencyRelease(
        patientId: patientId,
        component: entry.key,
        count: entry.value,
        reason: 'MTP: $reason',
      );
      result[entry.key] = (released: ids.length, wanted: entry.value);
    }
    return result;
  }

  @override
  Future<String?> transfusionStartRefusal({
    required String bloodUnitId,
    required String patientId,
  }) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final unit = _bloodUnits.firstWhereOrNull((u) => u.id == bloodUnitId);
    if (unit == null) return 'That unit is not in the registry.';

    // The same five checks as transfusion_start_refusal_reason(), in order.
    if (unit.status != BloodUnitStatus.issued) {
      return 'Unit ${unit.donationNumber} is '
          '${unit.status.displayName.toLowerCase()}, not issued.';
    }
    if (unit.reservedForPatientId != patientId) {
      return 'Unit ${unit.donationNumber} was issued for another patient.';
    }
    if (unit.expiredAt(DateTime.now())) {
      return 'Unit ${unit.donationNumber} is past its use-by.';
    }
    if (!unit.screeningComplete) {
      return 'Unit ${unit.donationNumber} has not completed screening.';
    }

    final group = _confirmedGroup(patientId);
    if (group == null) {
      return isUniversalFor(unit.component, unit.abo, unit.rh)
          ? null
          : 'This patient has no confirmed group (two agreeing samples are '
              'needed), so only O negative red cells or AB plasma may be given.';
    }
    final decision = BloodCompatibility.check(
      component: unit.component,
      recipientAbo: group.abo,
      recipientRh: group.rh,
      donorAbo: unit.abo,
      donorRh: unit.rh,
      recipientChildbearing: _childbearing(patientId),
    );
    return decision.allowed ? null : decision.reason;
  }

  BloodUnit _copyWithScreening(
    BloodUnit unit,
    Map<BloodScreeningAssay, BloodScreening> screening,
  ) =>
      BloodUnit.fromMap({...unit.toMap(), 'screening': {
        for (final e in screening.entries) e.key.name: e.value.toMap(),
      }});

  BloodUnit _copyWithStatus(
    BloodUnit unit,
    BloodUnitStatus status, {
    String? discardReason,
  }) =>
      BloodUnit.fromMap({
        ...unit.toMap(),
        'status': status.name,
        if (status == BloodUnitStatus.discarded) ...{
          'discardedAt': DateTime.now().toUtc().toIso8601String(),
          'discardReason': discardReason,
        },
        if (status != BloodUnitStatus.discarded) ...{
          'discardedAt': null,
          'discardReason': null,
        },
        'reservedForPatientId':
            status.isHeld ? unit.reservedForPatientId : null,
      });

  @override
  Future<RadiologyActionOrder?> getRadiologyRequest(String id) async =>
      _radiologyRequests.firstWhereOrNull((r) => r.id == id) ??
      _clinicalActions.whereType<RadiologyActionOrder>().toList().firstWhereOrNull((a) => a.id == id);

  @override
  Future<List<RadiologyActionOrder>> getRadiologyDoneBetween(DateTime from, DateTime to) async {
    final all = <String, RadiologyActionOrder>{
      for (final r in _radiologyRequests) r.id: r,
      for (final a in _clinicalActions.whereType<RadiologyActionOrder>()) a.id: a,
    };
    return [
      for (final r in all.values)
        if ((r.isCompleted || r.isWithdrawn) &&
            !(r.completedAt ?? r.updatedAt).isBefore(from) &&
            (r.completedAt ?? r.updatedAt).isBefore(to))
          r,
    ];
  }

  @override
  Future<void> updateRadiologyRequest(RadiologyActionOrder request) async {
    await Future.delayed(const Duration(milliseconds: 300));
    // As the server: written where it is, refused where it is not.
    final idx = _radiologyRequests.indexWhere((r) => r.id == request.id);
    final placed = _clinicalActions.indexWhere((a) => a.id == request.id);
    if (idx == -1 && placed == -1) throw StateError(kActionNotUpdatedMessage);
    if (idx != -1) _radiologyRequests[idx] = request;
    if (placed != -1) _clinicalActions[placed] = request;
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
  Stream<List<DiagnosisModel>> getDiagnosesForEncountersStream(List<String> encounterIds) async* {
    final ids = encounterIds.toSet();
    List<DiagnosisModel> filter() => _diagnoses.where((d) => ids.contains(d.encounterId)).toList();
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
      final list =
          _clinicalPlans.where((p) => p.encounterId == encounterId).toList()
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
      final list =
          _clinicalPlans.where((p) => p.patientId == patientId).toList()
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
    String? requestId,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    // The same save sent again: the plan it already made.
    if (requestId != null && _clinicalPlans.any((p) => p.id == requestId)) {
      return requestId;
    }
    _checkPlanItems(plan.encounterId, actions);
    final planId = requestId ??
        (plan.id.isEmpty ? 'plan_${DateTime.now().millisecondsSinceEpoch}' : plan.id);
    final now = DateTime.now();
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;

    final createdPlan = plan.copyWith(
      id: planId,
      createdById: plan.createdById ?? user?.uid,
      createdAt: now,
      updatedAt: now,
    );
    _clinicalPlans.add(createdPlan);
    await _addPlanItems(planId, actions, user);
    return planId;
  }

  @override
  Future<String> addToClinicalPlan({
    required ClinicalPlan plan,
    required List<ClinicalAction> actions,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    // As add_to_clinical_plan: an open plan only, and all or nothing.
    final idx = _clinicalPlans.indexWhere((p) => p.id == plan.id);
    if (idx == -1) throw StateError('That plan no longer exists.');
    final current = _clinicalPlans[idx];
    if (current.status != PlanStatus.active && current.status != PlanStatus.draft) {
      throw StateError(
        'This plan is ${current.status.name}. Reopen it to add orders to it.',
      );
    }
    _checkPlanItems(current.encounterId, actions);
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    await _addPlanItems(current.id, actions, user);
    _clinicalPlans[idx] = current.copyWith(updatedAt: DateTime.now());
    return current.id;
  }

  /// What create_clinical_plan and add_to_clinical_plan refuse before writing
  /// anything: a second open disposition order, a medication change they do
  /// not know, a drug the allergy record forbids.
  void _checkPlanItems(String encounterId, List<ClinicalAction> actions) {
    _checkOneOpenDisposition(encounterId, actions);
    for (final act in actions.whereType<MedicationActionOrder>()) {
      if (act.planKind == null) {
        throw ArgumentError(
          'Unknown medication change "${act.orderType}" for '
          '${act.medication}.',
        );
      }
      // The allergy gate refuses the whole plan, not the drugs after the
      // first one it saves.
      if (act.planKind == 'start' || act.planKind == 'adjust') {
        _allergyGate(act.toMedicationOrder());
      }
    }
  }

  /// Writes a plan's orders and medication changes into [planId].
  Future<void> _addPlanItems(
    String planId,
    List<ClinicalAction> actions,
    UserProfile? user,
  ) async {
    final now = DateTime.now();
    for (int i = 0; i < actions.length; i++) {
      final act = actions[i];
      if (act is MedicationActionOrder) {
        await _processMockMedicationAction(
          act,
          planId,
          user?.uid,
        );
        continue;
      }

      final actId = act.id.isEmpty
          ? 'act_${now.millisecondsSinceEpoch}_$i'
          : act.id;
      // With what every order carries beside its own fields - its hold - as
      // SupabaseDatabaseService._actionToRow saves it.
      final map = {...act.toMap(), ...act.carriedDetails};
      map['id'] = actId;
      map['planId'] = planId;
      map['requestedBy'] = act.requestedBy.isNotEmpty
          ? act.requestedBy
          : (user?.name ?? 'Clinician');
      map['requestedById'] = act.requestedById ?? user?.uid;
      map['createdAt'] = AppDateTimeUtils.toUtcIsoRequired(now);
      map['updatedAt'] = AppDateTimeUtils.toUtcIsoRequired(now);
      final parsedAction = parseClinicalActionFromMap(map);
      _clinicalActions.add(parsedAction);
    }
  }

  Future<void> _processMockMedicationAction(
    MedicationActionOrder action,
    String planId, [
    String? clinicianId,
  ]) async {
    // Checked for every action before the plan was written.
    final orderType = action.planKind!;
    final targetOrderId = action.toMedicationOrder().id.isNotEmpty
        ? action.toMedicationOrder().id
        : action.id;

    if (orderType == 'start') {
      final order = action.toMedicationOrder().copyWith(planId: planId);
      final newId = order.id.isEmpty
          ? 'med_${DateTime.now().millisecondsSinceEpoch}'
          : order.id;
      // A continuous infusion keeps the on-hold status it was placed with,
      // as create_clinical_plan inserts it, until a nurse starts it.
      final savedOrder = order.copyWith(
        id: newId,
        status: order.status == MedicationOrderStatus.onHold
            ? MedicationOrderStatus.onHold
            : MedicationOrderStatus.active,
      );
      _medicationOrders.add(_asNewOrder(savedOrder));

      final occs = MedicationSchedulerService.calculateDoseOccurrences(
        savedOrder,
      );
      if (occs.isNotEmpty) {
        _doseOccurrences.addAll(occs);
      }
      await logMedicationOrderAction(
        MedicationOrderActionLog(
          id: 'log_${DateTime.now().millisecondsSinceEpoch}',
          medicationOrderId: newId,
          medicationName: savedOrder.medicationName,
          actionType: MedicationOrderActionType.add,
          performedById: clinicianId ?? action.requestedById,
          performedAt: DateTime.now(),
          reason: 'Prescription added via clinical plan',
          planId: planId,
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
            _doseOccurrences[j] = _doseOccurrences[j].copyWith(
              status: DoseOccurrenceStatus.cancelled,
            );
          }
        }
      }

      final newId = newOrder.id.isEmpty
          ? 'med_${DateTime.now().millisecondsSinceEpoch}'
          : newOrder.id;
      final savedOrder = newOrder.copyWith(
        id: newId,
        status: MedicationOrderStatus.active,
      );
      _medicationOrders.add(_asNewOrder(savedOrder));

      final occs = MedicationSchedulerService.calculateDoseOccurrences(
        savedOrder,
      );
      if (occs.isNotEmpty) {
        _doseOccurrences.addAll(occs);
      }
      await logMedicationOrderAction(
        MedicationOrderActionLog(
          id: 'log_${DateTime.now().millisecondsSinceEpoch}',
          medicationOrderId: newId,
          medicationName: savedOrder.medicationName,
          actionType: MedicationOrderActionType.adjust,
          performedById: clinicianId ?? action.requestedById,
          performedAt: DateTime.now(),
          reason: action.indication ?? 'Regimen adjusted in clinical plan',
          planId: planId,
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
            performedById: clinicianId ?? action.requestedById,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Placed on hold via clinical plan',
            planId: planId,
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
            performedById: clinicianId ?? action.requestedById,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Resumed via clinical plan',
            planId: planId,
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
            discontinueReason:
                action.indication ?? 'Discontinued via clinical plan',
          );
        }
        final now = DateTime.now();
        for (int j = 0; j < _doseOccurrences.length; j++) {
          if (_doseOccurrences[j].medicationOrderId == targetOrderId &&
              _doseOccurrences[j].scheduledDateTime.isAfter(now) &&
              _doseOccurrences[j].status == DoseOccurrenceStatus.scheduled) {
            _doseOccurrences[j] = _doseOccurrences[j].copyWith(
              status: DoseOccurrenceStatus.cancelled,
            );
          }
        }
        await logMedicationOrderAction(
          MedicationOrderActionLog(
            id: 'log_${DateTime.now().millisecondsSinceEpoch}',
            medicationOrderId: targetOrderId,
            medicationName: action.medication,
            actionType: MedicationOrderActionType.stop,
            performedById: clinicianId ?? action.requestedById,
            performedAt: DateTime.now(),
            reason: action.indication ?? 'Discontinued via clinical plan',
            planId: planId,
          ),
        );
      }
    }
  }

  /// The follow-up an earlier discharge of [encounterId] left: the one the
  /// encounter points at, else the newest encounter parented to it.
  ClinicalService? _followUpOf(ClinicalService? encounter, String encounterId) {
    final pointedAt = encounter?.followUpEncounterId;
    if (pointedAt != null) {
      final linked = _encounters.where((e) => e.id == pointedAt).firstOrNull;
      if (linked != null) return linked;
    }
    final children = _encounters
        .where((e) => e.parentEncounterId == encounterId)
        .toList()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return children.firstOrNull;
  }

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
  }) async {
    // As sign_off_opd_visit: the order placed, then carried out; when that
    // is refused, the order goes too, as the transaction would take it.
    final before = (await getActionsForEncounterStream(encounterId).first)
        .whereType<DispositionActionOrder>()
        .map((a) => a.id)
        .toSet();
    await placeOrders(patientId: patientId, encounterId: encounterId, actions: [order]);
    final List<ClinicalAction> after = await getActionsForEncounterStream(encounterId).first;
    final placed = after
        .whereType<DispositionActionOrder>()
        .where((a) => !before.contains(a.id))
        .firstOrNull;
    if (placed == null) throw StateError('The disposition order was not placed.');
    try {
      await executeEncounterDischarge(
        encounterId: encounterId,
        patientId: patientId,
        dispositionOrderId: placed.id,
        disposition: order.disposition,
        dischargeDateTime: dischargeDateTime,
        dischargeSummary: dischargeSummary,
        clinicId: clinicId,
        clinicName: clinicName,
        opdFollowUpDate: opdFollowUpDate,
        opdReason: opdReason,
        execution: execution,
        executedById: executedById,
      );
    } catch (_) {
      _clinicalActions.removeWhere((a) => a.id == placed.id);
      _clinicalActions.refresh();
      rethrow;
    }
    // The next visit's tests, held on the return visit until it arrives.
    final next = [
      for (final a in nextVisitOrders)
        if (a.actionCategory == ActionCategory.laboratory ||
            a.actionCategory == ActionCategory.radiology)
          a,
    ];
    if (next.isEmpty) return;
    final followUpId = _encounters.firstWhereOrNull((e) => e.id == encounterId)?.followUpEncounterId;
    if (followUpId == null) {
      throw StateError('Orders for the next visit need a return visit; choose when the patient comes back.');
    }
    await placeOrders(
      patientId: patientId,
      encounterId: followUpId,
      actions: [
        for (final a in next)
          parseClinicalActionFromMap({
            ...a.toMap(),
            'encounterId': followUpId,
            'status': 'held',
            'releaseStatus': a.releaseStatus ?? (a.isHeld ? 'requested' : a.status),
            'holdUntil': a.holdUntil ?? 'Arrival for the next visit',
            'releaseOn': 'arrival',
          }),
      ],
    );
  }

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
  }) async {
    final now = DateTime.now();
    // The facility the order names, for a referral the dialog left blank.
    String? orderedFacility;

    // As apply_follow_up_decisions: every open follow-up this encounter
    // ordered is decided, or nothing is written. An internal transfer
    // leaves the encounter open, and its follow-ups with it.
    final decisions = execution?.followUpDecisions ?? const <FollowUpDecision>[];
    if (disposition != EncounterDisposition.internalTransfer) {
      final open = _clinicalActions
          .whereType<FollowUpActionOrder>()
          .where((f) => f.encounterId == encounterId && !actionStanding(f).isClosed)
          .toList();
      final decided = {for (final d in decisions) d.actionId};
      final undecided = open.where((f) => !decided.contains(f.id)).map((f) => f.title).toList()
        ..sort();
      if (undecided.isNotEmpty) {
        throw StateError(
          'Decide what happens to each open follow-up before the discharge: '
          '${undecided.join(', ')}.',
        );
      }
      final openIds = {for (final f in open) f.id};
      for (final d in decisions) {
        if (!openIds.contains(d.actionId)) {
          throw StateError(
            'A follow-up decision names an order that is not an open follow-up of this encounter.',
          );
        }
        if (d.decision == FollowUpDecisionKind.cancel && (d.note?.trim() ?? '').isEmpty) {
          throw StateError('A follow-up is cancelled with a reason.');
        }
      }
    }

    // 1. The disposition order this discharge carries out - every discharge
    // carries one out. As in Supabase, stop before anything else is written
    // if it cannot be.
    {
      final actIdx = _clinicalActions.indexWhere((a) => a.id == dispositionOrderId);
      final act = actIdx >= 0 ? _clinicalActions[actIdx] : null;
      if (act is! DispositionActionOrder) {
        throw StateError(
          'Disposition order $dispositionOrderId was not found, so the '
          'discharge was not carried out.',
        );
      }
      // The same checks execute_encounter_discharge makes.
      if (act.encounterId != encounterId) {
        throw StateError(
          'Disposition order $dispositionOrderId belongs to another encounter.',
        );
      }
      if (const {'executed', 'completed', 'cancelled', 'discontinued'}
          .contains(act.status)) {
        throw StateError('This disposition order is already ${act.status}.');
      }
      // As checkpoint_forms_hold_discharge: a transfer stays open.
      if (disposition != EncounterDisposition.internalTransfer) {
        final enc = _encounters.firstWhereOrNull((e) => e.id == encounterId);
        final holding = enc == null
            ? const <CheckpointFormDue>[]
            : _checkpointDue(enc).where((d) => d.holds(disposition)).toList();
        if (holding.isNotEmpty) {
          throw StateError(
            'Sign the required care prompts first: '
            '${holding.map((d) => d.title).join(', ')}. '
            'The discharge was not carried out.',
          );
        }
      }
      _clinicalActions[actIdx] = act.copyWith(
        status: 'executed',
        executedById: executedById,
        executedAt: now,
        execution: execution,
      );
      orderedFacility = act.receivingFacility;
      _clinicalActions.refresh();
    }

    if (disposition != EncounterDisposition.internalTransfer) {
      // As execute_encounter_discharge: a draw timed for after the patient
      // has left is cancelled with them.
      for (var i = 0; i < _clinicalActions.length; i++) {
        final a = _clinicalActions[i];
        if (a is LabActionOrder &&
            a.encounterId == encounterId &&
            const {'requested', 'held'}.contains(a.status.toLowerCase()) &&
            (a.drawAt?.isAfter(now) ?? false)) {
          _clinicalActions[i] = parseClinicalActionFromMap({
            ...a.toMap(),
            'status': 'cancelled',
            'cancelReason': 'Patient discharged',
          });
        }
      }
      for (final d in decisions) {
        switch (d.decision) {
          case FollowUpDecisionKind.keep:
            break;
          case FollowUpDecisionKind.done:
            await _closeFollowUp(d.actionId, 'completed', d.note?.trim() ?? '');
          case FollowUpDecisionKind.cancel:
            await _closeFollowUp(d.actionId, 'cancelled', d.note!.trim());
        }
      }
    }

    // 2. Find parent encounter
    final encIdx = _encounters.indexWhere((e) => e.id == encounterId);
    final parentEnc = encIdx >= 0 ? _encounters[encIdx] : null;

    if (disposition == EncounterDisposition.internalTransfer) {
      if (encIdx >= 0) {
        // As execute_encounter_discharge (20261224200001): to another ward
        // the old bed is not a bed there, and the move is kept.
        final from = _encounters[encIdx];
        final key = wardName ?? targetDepartment ?? wardId;
        final ward = _wards.firstWhereOrNull(
            (w) => w.id == wardId || w.id == key || w.name.toLowerCase() == key?.toLowerCase());
        final otherWard = ward != null && !from.isOnWard(ward);
        final moved = _takeBed(ClinicalService.fromMap({
          ...from.toMap(),
          'wardNumber': key ?? from.wardNumber,
          'wardId': ward?.id ?? from.wardId,
          'bedNumber': otherWard ? bedNumber : (bedNumber ?? from.bedNumber),
        }, docId: from.id).copyWith(moduleReasons: from.moduleReasons));
        _encounters[encIdx] = moved;
        _encounters.refresh();
        _bedMoves.add(BedMove(
          id: 'bedmove_${_bedMoves.length + 1}',
          encounterId: from.id,
          fromWardId: from.wardId,
          fromBed: from.bedNumber,
          toWardId: moved.wardId,
          toBed: moved.bedNumber,
          reason: (transferReason ?? '').trim().isEmpty ? 'Internal transfer' : transferReason!.trim(),
          movedAt: now,
        ));
      }

      final handoverContent = StringBuffer();
      handoverContent.writeln('Internal Transfer to: ${wardName ?? targetDepartment ?? "Unit"}${bedNumber != null ? " (Bed $bedNumber)" : ""}');
      if (transferReason != null && transferReason.isNotEmpty) {
        handoverContent.writeln('Reason: $transferReason');
      }
      final entry = ClinicalEntry(
        id: 'entry_${now.millisecondsSinceEpoch}_transfer',
        encounterId: encounterId,
        patientId: patientId,
        type: ClinicalEntryType.genericNote,
        authorId: executedById,
        authorName: 'Staff',
        authorRole: 'Provider',
        createdAt: now,
        genericNote: GenericNoteData(
          title: 'Internal Transfer Handover',
          content: handoverContent.toString(),
          category: 'Transfer Handover',
        ),
      );
      _clinicalEntries.insert(0, entry);
      return;
    }

    // A re-saved end-of-visit form runs this again: keep the follow-up an
    // earlier save made if it is still the right kind, remove it if not, and
    // only create one when there is none.
    final followUpKind = FollowUpKind.of(disposition, isImmediate: isImmediate);
    final existingFollowUp = _followUpOf(parentEnc, encounterId);
    ClinicalService? reusable;
    if (existingFollowUp != null) {
      if (followUpKind.matches(existingFollowUp)) {
        reusable = existingFollowUp;
      } else {
        await deleteEncounter(existingFollowUp.id);
      }
    }

    String? followUpEncId;

    if (reusable != null) {
      // Same kind of follow-up as last time: carry the new details over.
      final updated = switch (followUpKind) {
        FollowUpKind.opd => reusable.copyWith(
          admissionDateTime: opdFollowUpDate,
          clinicId: clinicId,
          clinicName: clinicName,
        ),
        FollowUpKind.scheduledAdmission => reusable.copyWith(
          isDaycare: isDaycare,
          admissionDateTime: scheduledAdmissionDate,
          wardNumber: wardName ?? targetDepartment ?? wardId,
        ),
        _ => reusable.copyWith(
          isDaycare: isDaycare,
          wardNumber: wardName ?? targetDepartment ?? wardId,
          bedNumber: bedNumber,
        ),
      };
      final idx = _encounters.indexWhere((e) => e.id == updated.id);
      if (idx >= 0) _encounters[idx] = updated;
      _encounters.refresh();
      followUpEncId = updated.id;
    } else if (disposition == EncounterDisposition.inpatientAdmission) {
      if (isImmediate) {
        final admEncounter = ClinicalService(
          id: 'enc_adm_${now.millisecondsSinceEpoch}',
          patientId: patientId,
          type: ServiceType.admission,
          isDaycare: isDaycare,
          timestamp: now,
          createdBy: executedById,
          visitId: parentEnc?.visitId,
          admissionDateTime: now,
          wardNumber: wardName ?? targetDepartment ?? wardId,
          bedNumber: bedNumber,
          parentEncounterId: encounterId,
          isAdmissionScheduled: false,
        );
        _encounters.insert(0, admEncounter);
        followUpEncId = admEncounter.id;
      } else {
        final schedEncounter = ClinicalService(
          id: 'enc_sched_${now.millisecondsSinceEpoch}',
          patientId: patientId,
          type: ServiceType.admission,
          isDaycare: isDaycare,
          timestamp: now,
          createdBy: executedById,
          visitId: parentEnc?.visitId,
          admissionDateTime: scheduledAdmissionDate ?? now.add(const Duration(days: 7)),
          wardNumber: wardName ?? targetDepartment ?? wardId,
          parentEncounterId: encounterId,
          isAdmissionScheduled: true,
        );
        _encounters.insert(0, schedEncounter);
        followUpEncId = schedEncounter.id;
      }
    } else if (disposition == EncounterDisposition.scheduleOpd) {
      final opdEncounter = ClinicalService(
        id: 'enc_opd_${now.millisecondsSinceEpoch}',
        patientId: patientId,
        type: ServiceType.opd,
        // Filed on the day it is booked for, as the server does.
        timestamp: opdFollowUpDate ?? now.add(const Duration(days: 3)),
        createdBy: executedById,
        admissionDateTime: opdFollowUpDate ?? now.add(const Duration(days: 3)),
        parentEncounterId: encounterId,
        isAdmissionScheduled: true,
        clinicId: clinicId,
        clinicName: clinicName,
      );
      _encounters.insert(0, opdEncounter);
      followUpEncId = opdEncounter.id;

      if (opdReason != null && opdReason.trim().isNotEmpty) {
        final entry = ClinicalEntry(
          id: 'entry_${now.millisecondsSinceEpoch}_opd',
          encounterId: followUpEncId,
          patientId: patientId,
          type: ClinicalEntryType.initialAssessment,
          authorId: executedById,
          authorName: 'Staff',
          authorRole: 'Provider',
          createdAt: now,
          initialAssessment: InitialAssessmentData(
            chiefComplaint: opdReason.trim(),
            hpi: '',
            pastMedicalHistory: '',
            physicalExam: PhysicalExamData(generalAppearance: ''),
          ),
        );
        _clinicalEntries.insert(0, entry);
        // Tagged, as the server tags it (origin = dischargeFollowUp), for
        // revertEncounterDischarge: the follow-up's own time is its booked day.
        _followUpReasonEntryIds.add(entry.id);
      }
    }

    // Save discharge summary clinical entry
    if (dischargeSummary != null && dischargeSummary.trim().isNotEmpty) {
      final summaryEntry = ClinicalEntry(
        id: 'entry_${now.millisecondsSinceEpoch}_sum',
        encounterId: encounterId,
        patientId: patientId,
        type: ClinicalEntryType.genericNote,
        authorId: executedById,
        authorName: 'Staff',
        authorRole: 'Provider',
        createdAt: now,
        genericNote: GenericNoteData(
          title: 'Discharge Summary',
          content: dischargeSummary.trim(),
          category: 'Discharge Summary',
        ),
      );
      _clinicalEntries.insert(0, summaryEntry);
    }

    // Update parent encounter: set discharge time, disposition, dischargedById.
    // A re-save keeps the time the patient actually left, and the follow-up
    // pointer names whatever the reconciliation above left. The index is
    // looked up again because removing a stale follow-up shifts the list.
    final parentIdx = _encounters.indexWhere((e) => e.id == encounterId);
    if (parentIdx >= 0) {
      final parent = _encounters[parentIdx];
      // As encounters_freeze_checkpoint_forms_owed: what it owes now is
      // what it owes once closed.
      if (parent.dischargeDateTime == null) {
        _checkpointOwedAtClose[encounterId] = _checkpointDueNow(parent);
      }
      _encounters[parentIdx] = parent.copyWith(
        dischargeDateTime: dischargeDateTime ?? parent.dischargeDateTime ?? now,
        disposition: disposition,
        dischargedById: executedById,
        referredHospitalName: disposition == EncounterDisposition.referToHospital
            ? (receivingFacility ?? orderedFacility)
            : null,
        clearReferredHospitalName: disposition != EncounterDisposition.referToHospital,
        followUpEncounterId: followUpEncId,
        clearFollowUpEncounterId: followUpEncId == null,
      );
      _encounters.refresh();
    }
  }

  /// The visit-reason notes discharges wrote onto the follow-ups they booked.
  final Set<String> _followUpReasonEntryIds = {};

  @override
  Future<void> revertEncounterDischarge(String encounterId, {required String reason}) async {
    // The same steps revert_encounter_discharge takes.
    if (reason.trim().isEmpty) {
      throw StateError('Say why the discharge is being reverted.');
    }
    final encIdx = _encounters.indexWhere((e) => e.id == encounterId);
    if (encIdx < 0) {
      throw StateError('Encounter $encounterId was not found.');
    }
    final enc = _encounters[encIdx];
    if (enc.dischargeDateTime == null && enc.disposition == null) {
      throw StateError('This visit has not been ended, so there is nothing to revert.');
    }

    final followUp = _followUpOf(enc, encounterId);
    if (followUp != null) {
      // The visit-reason note the discharge wrote goes with the follow-up;
      // anything else on it stops the revert.
      bool writtenWithIt(ClinicalEntry e) =>
          e.encounterId == followUp.id &&
          e.type == ClinicalEntryType.initialAssessment &&
          (_followUpReasonEntryIds.contains(e.id) ||
              e.createdAt == followUp.timestamp);
      final hasRecords = _clinicalEntries.any(
            (e) => e.encounterId == followUp.id && !writtenWithIt(e),
          ) ||
          _clinicalActions.any((a) => a.encounterId == followUp.id);
      if (hasRecords) {
        throw StateError(
          'The ${followUp.type.displayName} follow-up already has clinical '
          'records, so the visit was not reverted. Handle it from its own '
          'chart first.',
        );
      }
      _clinicalEntries.removeWhere(writtenWithIt);
      _encounters.removeWhere((e) => e.id == followUp.id);
    }

    final idx = _encounters.indexWhere((e) => e.id == encounterId);
    _encounters[idx] = _encounters[idx].copyWith(
      clearDisposition: true,
      clearFollowUpEncounterId: true,
    );
    _encounters.refresh();
    _checkpointOwedAtClose.remove(encounterId);

    final orders = _clinicalActions
        .whereType<DispositionActionOrder>()
        .where((a) => a.encounterId == encounterId)
        .toList();
    final executed = orders.where((a) => a.status == 'executed').toList()
      ..sort((a, b) => (b.executedAt ?? b.updatedAt)
          .compareTo(a.executedAt ?? a.updatedAt));
    if (executed.isNotEmpty && !orders.any((a) => a.isOpen)) {
      final order = executed.first;
      final i = _clinicalActions.indexWhere((a) => a.id == order.id);
      _clinicalActions[i] = parseClinicalActionFromMap({
        ...order.toMap(),
        'status': order.dispatchedAt != null ? 'dispatched' : 'ordered',
        'executedById': null,
        'executedAt': null,
        'execution': null,
        'updatedAt': AppDateTimeUtils.toUtcIsoRequired(DateTime.now()),
      });
      _clinicalActions.refresh();
    }
  }

  /// As actions_one_open_disposition does in Supabase: an encounter holds at
  /// most one disposition order not yet carried out or cancelled.
  void _checkOneOpenDisposition(
    String encounterId,
    List<ClinicalAction> actions,
  ) {
    final incoming =
        actions.whereType<DispositionActionOrder>().where((a) => a.isOpen).length;
    if (incoming == 0) return;
    final open = _clinicalActions
        .whereType<DispositionActionOrder>()
        .where((a) => a.encounterId == encounterId && a.isOpen)
        .length;
    if (incoming + open > 1) {
      throw StateError(
        'This encounter already has an open disposition order. Carry it out '
        'or cancel it first.',
      );
    }
  }

  @override
  Future<void> dispatchDispositionOrder(String dispositionOrderId) async {
    // The same checks dispatch_disposition_order makes.
    final idx = _clinicalActions.indexWhere((a) => a.id == dispositionOrderId);
    final act = idx >= 0 ? _clinicalActions[idx] : null;
    if (act is! DispositionActionOrder) {
      throw StateError('Referral order $dispositionOrderId was not found.');
    }
    if (act.disposition != EncounterDisposition.referToHospital) {
      throw StateError('Only an external referral is dispatched.');
    }
    if (act.status != 'ordered') {
      throw StateError('This referral is already ${act.status}.');
    }
    _clinicalActions[idx] = act.copyWith(
      status: 'dispatched',
      dispatchedAt: DateTime.now(),
      dispatchedById: Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser?.uid
          : null,
    );
    _clinicalActions.refresh();
  }

  @override
  Future<void> updateClinicalPlan(ClinicalPlan plan) async {
    await Future.delayed(const Duration(milliseconds: 200));
    final idx = _clinicalPlans.indexWhere((p) => p.id == plan.id);
    if (idx == -1) throw StateError(kPlanNotUpdatedMessage);
    // As plans_guard_order_list: the list of orders placed outside a plan
    // is never closed or renamed.
    final current = _clinicalPlans[idx];
    if (current.isOrderList &&
        (plan.status != current.status || plan.title != current.title)) {
      throw StateError(
        'Orders placed outside a plan are not completed or cancelled as a '
        'plan is; each order is finished or discontinued on its own.',
      );
    }
    _clinicalPlans[idx] = plan.copyWith(updatedAt: DateTime.now());
  }

  @override
  Future<void> setClinicalPlanStatus(String planId, PlanStatus status) async {
    final idx = _clinicalPlans.indexWhere((p) => p.id == planId);
    if (idx == -1) throw StateError(kPlanNotUpdatedMessage);
    final current = _clinicalPlans[idx];
    // As plans_guard_close: not closed while anything in it is open.
    if ((status == PlanStatus.completed || status == PlanStatus.cancelled) &&
        (current.status == PlanStatus.active || current.status == PlanStatus.draft)) {
      final open = [
        for (final a in _clinicalActions)
          if (a.planId == planId && isActionOpen(a)) a.title,
      ];
      if (open.isNotEmpty) {
        throw StateError(
          '${open.length == 1 ? '1 order is' : '${open.length} orders are'} '
          'still open: ${open.take(3).join(', ')}. Finish or cancel '
          '${open.length == 1 ? 'it' : 'them'} first.',
        );
      }
    }
    await updateClinicalPlan(current.copyWith(status: status));
  }

  @override
  Future<void> deleteClinicalPlan(String id) async {
    await Future.delayed(const Duration(milliseconds: 200));
    _clinicalPlans.removeWhere((p) => p.id == id);
    _clinicalActions.removeWhere((a) => a.planId == id);
  }

  @override
  Future<ClinicalPlan?> getClinicalPlan(String planId) async {
    return _clinicalPlans.firstWhereOrNull((p) => p.id == planId);
  }

  @override
  Future<ClinicalPlan> orderListForEncounter({
    required String patientId,
    required String encounterId,
  }) async {
    final existing = _clinicalPlans.firstWhereOrNull(
      (p) => p.encounterId == encounterId && p.isOrderList,
    );
    if (existing != null) return existing;

    final now = DateTime.now();
    final list = ClinicalPlan(
      id: 'plan_${now.microsecondsSinceEpoch}',
      patientId: patientId,
      encounterId: encounterId,
      title: ClinicalPlan.orderListTitle,
      planType: PlanType.custom,
      createdById: Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser?.uid
          : null,
      createdAt: now,
      updatedAt: now,
      status: PlanStatus.active,
      isOrderList: true,
    );
    _clinicalPlans.add(list);
    return list;
  }

  @override
  Future<String> placeProtocolOrder({
    required String encounterId,
    required String quickOrderId,
  }) async {
    // Mirrors place_protocol_order (20261123100000).
    final enc = _encounters.firstWhereOrNull((e) => e.id == encounterId);
    if (enc == null) throw StateError('That visit no longer exists.');
    if (enc.type != ServiceType.opd) {
      throw StateError('Protocol orders are placed on outpatient visits.');
    }
    if (const {OpdVisitState.done, OpdVisitState.cancelled, OpdVisitState.noShow}
        .contains(enc.opdState)) {
      throw StateError('This visit is not open; a protocol order goes on a visit under way.');
    }
    final entry = _outpatientClinics
        .firstWhereOrNull((c) => c.id == enc.clinicId)
        ?.quickOrders
        .firstWhereOrNull((q) => q.id == quickOrderId);
    if (entry == null) throw StateError("That quick order is not one of this visit's clinic.");
    if (!entry.isNurseProtocol) {
      throw StateError("${entry.label} is not on the clinic's nursing protocol; a doctor orders it.");
    }
    const closed = {'completed', 'reported', 'cancelled', 'discontinued', 'rejected'};
    final List<LabActionOrder> labs = _clinicalActions.whereType<LabActionOrder>().toList();
    final open = labs
        .where((a) =>
            a.encounterId == encounterId &&
            a.protocol?.quickOrderId == quickOrderId &&
            !closed.contains(a.status.toLowerCase()))
        .firstOrNull;
    if (open != null) return open.id;

    final list = await orderListForEncounter(patientId: enc.patientId, encounterId: encounterId);
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final now = DateTime.now();
    final id = 'lab_protocol_${now.microsecondsSinceEpoch}';
    final detail = entry.detail.trim().isEmpty ? null : entry.detail.trim();
    _clinicalActions.add(parseClinicalActionFromMap({
      ...LabActionOrder(
        id: id,
        patientId: enc.patientId,
        encounterId: encounterId,
        planId: list.id,
        requestedById: enc.attendingId ?? user?.uid,
        createdAt: now,
        updatedAt: now,
        tests: entry.tests.isEmpty ? [entry.label] : List.of(entry.tests),
        clinicalNotes: detail,
      ).toMap(),
      'protocol': {
        'clinicId': enc.clinicId,
        'quickOrderId': quickOrderId,
        'label': entry.label,
        'placedBy': user?.name ?? 'Nursing',
        'placedById': user?.uid,
        'placedAt': now.toUtc().toIso8601String(),
      },
    }));
    _clinicalActions.refresh();
    return id;
  }

  @override
  Future<String> placeOrders({
    required String patientId,
    required String encounterId,
    required List<ClinicalAction> actions,
  }) async {
    await Future.delayed(const Duration(milliseconds: 300));
    // As place_orders: checked before the list is made, all or nothing.
    _checkPlanItems(encounterId, actions);
    final list = await orderListForEncounter(
      patientId: patientId,
      encounterId: encounterId,
    );
    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;
    await _addPlanItems(list.id, actions, user);
    final idx = _clinicalPlans.indexWhere((p) => p.id == list.id);
    _clinicalPlans[idx] = list.copyWith(updatedAt: DateTime.now());
    return list.id;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForPlanStream(String planId) {
    late StreamController<List<ClinicalAction>> controller;
    StreamSubscription? sub1;
    StreamSubscription? sub2;
    StreamSubscription? sub3;

    void emitLatest() {
      if (controller.isClosed) return;
      final planActions = _clinicalActions
          .where((a) => a.planId == planId && a is! MedicationActionOrder)
          .toList();
      final medOrders = _medicationOrders.where((m) => m.planId == planId).toList();
      final orderActions = _medicationOrderActions.where((oa) => oa.planId == planId).toList();
      final combined = <ClinicalAction>[...planActions];
      final seenOrderIdsWithActions = <String>{};

      for (final oa in orderActions) {
        seenOrderIdsWithActions.add(oa.medicationOrderId);
        final originOrder = _medicationOrders.firstWhereOrNull((m) => m.id == oa.medicationOrderId);
        final originPlan = originOrder != null
            ? _clinicalPlans.firstWhereOrNull((p) => p.id == originOrder.planId)
            : null;
        combined.add(MedicationActionOrder.fromOrderActionLog(
          oa,
          originOrder: originOrder,
          originPlanTitle: originPlan?.title,
        ));
      }

      for (final m in medOrders) {
        if (!seenOrderIdsWithActions.contains(m.id) && !combined.any((a) => a.id == m.id)) {
          final originPlan = _clinicalPlans.firstWhereOrNull((p) => p.id == m.planId);
          combined.add(MedicationActionOrder.fromMedicationOrder(
            m,
            originPlanTitle: originPlan?.title,
          ));
        }
      }

      combined.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      controller.add(combined);
    }

    controller = StreamController<List<ClinicalAction>>.broadcast(
      onListen: () {
        sub1 = _clinicalActions.stream.listen((_) => emitLatest());
        sub2 = _medicationOrders.stream.listen((_) => emitLatest());
        sub3 = _medicationOrderActions.stream.listen((_) => emitLatest());
        emitLatest();
      },
      onCancel: () {
        sub1?.cancel();
        sub2?.cancel();
        sub3?.cancel();
      },
    );

    return controller.stream;
  }

  @override
  Stream<List<ClinicalAction>> getActionsForEncounterStream(
    String encounterId,
  ) {
    late StreamController<List<ClinicalAction>> controller;
    StreamSubscription? sub1;
    StreamSubscription? sub2;

    void emitLatest() {
      if (controller.isClosed) return;
      final encActions = _clinicalActions
          .where((a) => a.encounterId == encounterId)
          .toList();
      final medOrders = _medicationOrders.where(
        (m) => m.encounterId == encounterId,
      );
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
  Stream<List<FollowUpActionOrder>> getOpenFollowUpsForPatientStream(String patientId) =>
      getActionsForPatientStream(patientId).map((actions) => actions
          .whereType<FollowUpActionOrder>()
          .where((f) => !actionStanding(f).isClosed)
          .toList()
        ..sort(compareFollowUps));

  @override
  Stream<List<ClinicalAction>> getActionsForPatientStream(String patientId) {
    late StreamController<List<ClinicalAction>> controller;
    StreamSubscription? sub1;
    StreamSubscription? sub2;

    void emitLatest() {
      if (controller.isClosed) return;
      final patActions = _clinicalActions
          .where((a) => a.patientId == patientId)
          .toList();
      final medOrders = _medicationOrders.where(
        (m) => m.patientId == patientId,
      );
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
  Stream<List<ConsultationActionOrder>> getDisciplineReferralsStream(
      String specialtyWire) async* {
    final wire = specialtyWire.trim().toLowerCase();
    List<ConsultationActionOrder> queue() => _clinicalActions
        .whereType<ConsultationActionOrder>()
        .where((c) => c.specialty.trim().toLowerCase() == wire)
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    yield queue();
    await for (final _ in _clinicalActions.stream) {
      yield queue();
    }
  }

  @override
  Stream<List<PhysioSession>> getRecentPhysioSessionsStream(
      DateTime since) async* {
    List<PhysioSession> recent() => _physioSessions
        .where((s) => !s.sessionAt.isBefore(since))
        .toList()
      ..sort((a, b) => b.sessionAt.compareTo(a.sessionAt));
    yield recent();
    await for (final _ in _physioSessions.stream) {
      yield recent();
    }
  }

  @override
  Stream<List<MhpssEpisode>> getMhpssEpisodesForPatientStream(
      String patientId) async* {
    List<MhpssEpisode> forPatient() =>
        _mhpssEpisodes.where((e) => e.patientId == patientId).toList();
    yield forPatient();
    await for (final _ in _mhpssEpisodes.stream) {
      yield forPatient();
    }
  }

  @override
  Stream<List<MhpssEpisode>> getOpenMhpssEpisodesStream() async* {
    List<MhpssEpisode> open() => _mhpssEpisodes.where((e) => e.isOpen).toList();
    yield open();
    await for (final _ in _mhpssEpisodes.stream) {
      yield open();
    }
  }

  @override
  Future<String> addMhpssEpisode(MhpssEpisode episode) async {
    final id = episode.id.isEmpty ? _mockId('mhpss') : episode.id;
    _mhpssEpisodes.add(episode.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateMhpssEpisode(MhpssEpisode episode) async {
    final idx = _mhpssEpisodes.indexWhere((e) => e.id == episode.id);
    if (idx != -1) _mhpssEpisodes[idx] = episode;
  }

  @override
  Stream<List<MhpssSession>> getMhpssSessionsStream(String episodeId) async* {
    List<MhpssSession> forEpisode() => _mhpssSessions
        .where((s) => s.episodeId == episodeId)
        .toList()
      ..sort((a, b) => a.contactAt.compareTo(b.contactAt));
    yield forEpisode();
    await for (final _ in _mhpssSessions.stream) {
      yield forEpisode();
    }
  }

  @override
  Future<String> addMhpssSession(MhpssSession session) async {
    final id = session.id.isEmpty ? _mockId('mhpss_contact') : session.id;
    _mhpssSessions.add(session.copyWith(id: id));
    return id;
  }

  @override
  Stream<List<MhpssSafetyPlan>> getMhpssSafetyPlansStream(
      String episodeId) async* {
    List<MhpssSafetyPlan> forEpisode() => _mhpssSafetyPlans
        .where((p) => p.episodeId == episodeId)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    yield forEpisode();
    await for (final _ in _mhpssSafetyPlans.stream) {
      yield forEpisode();
    }
  }

  @override
  Future<String> addMhpssSafetyPlan(MhpssSafetyPlan plan) async {
    final id = plan.id.isEmpty ? _mockId('mhpss_plan') : plan.id;
    _mhpssSafetyPlans.add(plan.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateMhpssSafetyPlan(MhpssSafetyPlan plan) async {
    final idx = _mhpssSafetyPlans.indexWhere((p) => p.id == plan.id);
    if (idx != -1) _mhpssSafetyPlans[idx] = plan;
  }

  @override
  Future<String> recordMhpssContact({
    required MhpssSession contact,
    MhpssSessionNote? note,
  }) async {
    // The database refuses a narrative for a contact whose risk question was
    // left unanswered. The mock refuses it too, so a test cannot pass here
    // and fail in the field.
    if (note != null && !contact.riskWasAssessed) {
      throw StateError(
        'Answer the risk question on this contact before recording what was '
        'said. The seal is around the narrative, not around the danger.',
      );
    }
    final id = contact.id.isEmpty ? _mockId('mhpss_contact') : contact.id;
    _mhpssSessions.add(contact.copyWith(id: id, hasSealedNote: note != null));
    if (note != null) {
      _mhpssNotes.add(MhpssSessionNote(
        id: _mockId('mhpss_note'),
        sessionId: id,
        narrative: note.narrative,
        formulation: note.formulation,
        plan: note.plan,
        containsProtectionDisclosure: note.containsProtectionDisclosure,
        authorId: note.authorId,
        authorName: note.authorName,
        createdAt: DateTime.now(),
      ));
    }
    return id;
  }

  @override
  Future<MhpssSessionNote> readMhpssNote(String noteId,
      {String context = 'chart'}) async {
    mhpssNoteReads.add(noteId);
    for (final n in _mhpssNotes) {
      if (n.id == noteId) return n;
    }
    throw StateError('No MHPSS note $noteId exists.');
  }

  @override
  Future<MhpssSessionNote> readMhpssNoteForContact(String sessionId,
      {String context = 'chart'}) async {
    final note = mhpssNoteForSession(sessionId);
    if (note == null) {
      throw StateError('No MHPSS note is recorded for contact $sessionId.');
    }
    return readMhpssNote(note.id, context: context);
  }

  @override
  Stream<List<TherapyGroupSession>> getTherapyGroupSessionsStream(
      TherapyDiscipline discipline, {DateTime? since}) async* {
    List<TherapyGroupSession> forDiscipline() => _groupSessions
        .where((g) => g.discipline == discipline)
        .where((g) => since == null || !g.heldAt.isBefore(since))
        .toList()
      ..sort((a, b) => b.heldAt.compareTo(a.heldAt));
    yield forDiscipline();
    await for (final _ in _groupSessions.stream) {
      yield forDiscipline();
    }
  }

  @override
  Future<String> addTherapyGroupSession(TherapyGroupSession session) async {
    final id = session.id.isEmpty ? _mockId('group') : session.id;
    _groupSessions.add(session.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateTherapyGroupSession(TherapyGroupSession session) async {
    final idx = _groupSessions.indexWhere((g) => g.id == session.id);
    if (idx != -1) _groupSessions[idx] = session;
  }

  @override
  Stream<List<TherapyGroupAttendance>> getTherapyGroupAttendanceStream(
      String groupSessionId) async* {
    List<TherapyGroupAttendance> roster() => _groupAttendance
        .where((a) => a.groupSessionId == groupSessionId)
        .toList();
    yield roster();
    await for (final _ in _groupAttendance.stream) {
      yield roster();
    }
  }

  @override
  Future<String?> addGroupAttendee({
    required String groupSessionId,
    required String patientId,
    String? episodeId,
    MhpssRiskLevel? riskLevel,
  }) async {
    final group = _groupSessions.firstWhereOrNull((g) => g.id == groupSessionId);
    if (group == null) {
      throw StateError('No group session $groupSessionId exists.');
    }

    // Idempotent, like add_group_attendee(): a facilitator ticking the same
    // name twice must not double that person's contact log.
    final already = _groupAttendance.any(
        (a) => a.groupSessionId == groupSessionId && a.patientId == patientId);
    if (already) {
      if (group.discipline == TherapyDiscipline.physio) {
        return _physioSessions
            .firstWhereOrNull((s) =>
                s.groupSessionId == groupSessionId && s.patientId == patientId)
            ?.id;
      }
      return _mhpssSessions
          .firstWhereOrNull((s) =>
              s.groupSessionId == groupSessionId && s.patientId == patientId)
          ?.id;
    }

    _groupAttendance.add(TherapyGroupAttendance(
      id: _mockId('attendance'),
      groupSessionId: groupSessionId,
      patientId: patientId,
      episodeId: episodeId,
      createdAt: DateTime.now(),
    ));

    if (episodeId == null || episodeId.isEmpty) return null;

    final contactId = _mockId('group_contact');
    if (group.discipline == TherapyDiscipline.physio) {
      _physioSessions.add(PhysioSession(
        id: contactId,
        episodeId: episodeId,
        patientId: patientId,
        groupSessionId: groupSessionId,
        sessionAt: group.heldAt,
        sessionType: PhysioSessionType.group,
        createdAt: DateTime.now(),
      ));
    } else {
      _mhpssSessions.add(MhpssSession(
        id: contactId,
        episodeId: episodeId,
        patientId: patientId,
        groupSessionId: groupSessionId,
        contactAt: group.heldAt,
        contactType: MhpssContactType.group,
        riskLevel: riskLevel ?? MhpssRiskLevel.notAssessed,
        createdAt: DateTime.now(),
      ));
    }
    return contactId;
  }

  /// The note attached to [sessionId], for tests that need its id. Not part
  /// of DatabaseService: the app has no bulk path to these on purpose.
  MhpssSessionNote? mhpssNoteForSession(String sessionId) {
    for (final n in _mhpssNotes) {
      if (n.sessionId == sessionId) return n;
    }
    return null;
  }

  @override
  Future<void> updateActionStatus({
    required String collectionName,
    required String actionId,
    required String newStatus,
    String? notes,
    DateTime? scheduledAt,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));
    if (collectionName == 'medication_orders') {
      final m = _medicationOrders.indexWhere((o) => o.id == actionId);
      if (m == -1) throw StateError(kActionNotUpdatedMessage);
      _medicationOrders[m] = _medicationOrders[m].copyWith(
        status: MedicationOrderStatus.fromString(newStatus),
        updatedAt: DateTime.now(),
      );
      return;
    }
    final idx = _clinicalActions.indexWhere((a) => a.id == actionId);
    // As in Supabase, where a row the caller may not see or change is not
    // updated and that is an error, not a quiet success.
    if (idx == -1) throw StateError(kActionNotUpdatedMessage);
    final item = _clinicalActions[idx];
    // As in Supabase: a disposition order is executed by discharging
    // through it (executeEncounterDischarge), never by setting its status.
    if (item is DispositionActionOrder &&
        (newStatus == 'executed' || newStatus == 'completed')) {
      throw StateError(
        'A disposition order is carried out by discharging through it, not '
        'by setting its status.',
      );
    }
    _holdForConsent(item, newStatus);
    final map = item.toMap();
    map['status'] = newStatus;
    map['updatedAt'] = AppDateTimeUtils.toUtcIsoRequired(DateTime.now());
    if (newStatus == 'completed' ||
        newStatus == 'reviewed' ||
        newStatus == 'performed') {
      map['completedAt'] = AppDateTimeUtils.toUtcIsoRequired(DateTime.now());
    }
    if (notes != null && notes.isNotEmpty) {
      map['technicianNotes'] = notes;
      map['consultantNotes'] = notes;
    }
    if (scheduledAt != null) {
      map['scheduledAt'] = AppDateTimeUtils.toUtcIsoRequired(scheduledAt);
    }
    _clinicalActions[idx] = parseClinicalActionFromMap(map);
  }

  // Medication Orders & MAR Mock Implementations
  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncounterStream(
    String encounterId,
  ) {
    return _medicationOrders.stream.map(
      (list) =>
          list.where((m) => m.encounterId == encounterId).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }

  @override
  Future<List<MedicationOrder>> getMedicationOrdersForEncounterOnce(
    String encounterId,
  ) async {
    final list = _medicationOrders
        .where((m) => m.encounterId == encounterId)
        .toList();
    list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  }

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForPatientStream(
    String patientId,
  ) {
    return _medicationOrders.stream.map(
      (list) =>
          list.where((m) => m.patientId == patientId).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }

  @override
  Future<List<MedicationOrder>> getMedicationOrdersByIds(List<String> ids) async {
    final wanted = ids.toSet();
    return [for (final o in _medicationOrders) if (wanted.contains(o.id)) o];
  }

  @override
  Future<String> createMedicationOrder(MedicationOrder order) async {
    await Future.delayed(const Duration(milliseconds: 150));
    String planId = order.planId;
    if (planId.isEmpty) {
      final plan = await orderListForEncounter(
        patientId: order.patientId,
        encounterId: order.encounterId,
      );
      planId = plan.id;
    }

    final id = order.id.isEmpty
        ? 'med_${DateTime.now().millisecondsSinceEpoch}'
        : order.id;
    final created = _asNewOrder(order.copyWith(id: id, planId: planId));
    _medicationOrders.add(created);
    if (_mockUserId != null) _prescriberOf[id] = _mockUserId!;

    // Also bridge to _clinicalActions so Clinical Plan & Action Center displays it automatically
    final actIdx = _clinicalActions.indexWhere((a) => a.id == created.id);
    if (actIdx != -1) {
      _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(
        created,
      );
    } else {
      _clinicalActions.add(MedicationActionOrder.fromMedicationOrder(created));
    }
    return id;
  }

  /// Who wrote each order, as medication_orders.prescribed_by_id: nobody
  /// checks their own prescription.
  final Map<String, String> _prescriberOf = {};

  /// Names [userId] as who wrote [orderId], for a test with nobody signed in.
  void debugSetPrescriber(String orderId, String userId) => _prescriberOf[orderId] = userId;

  /// medication_orders_guard_verification: an update keeps the check and the
  /// supply, which only their own functions change, and an order changed in
  /// place goes back to be checked (20261220200003).
  MedicationOrder _guardVerification(MedicationOrder old, MedicationOrder next) {
    final changed = [
      (old.medicationName, next.medicationName),
      (old.genericName, next.genericName),
      (old.dose, next.dose),
      (old.unit, next.unit),
      (old.route, next.route),
      (old.drugProductId, next.drugProductId),
      (old.formulation, next.formulation),
      (old.instructions, next.instructions),
      (old.diluentVolumeMl, next.diluentVolumeMl),
      (old.therapyCategory, next.therapyCategory),
    ].any((p) => p.$1 != p.$2) ||
        old.schedule.toMap().toString() != next.schedule.toMap().toString() ||
        old.course.toMap().toString() != next.course.toMap().toString();
    final recheck = changed &&
        (old.verificationStatus == VerificationStatus.verified || old.verificationStatus == VerificationStatus.queried);
    return next.copyWith(
      verificationStatus: recheck ? VerificationStatus.pending : old.verificationStatus,
      verifiedBy: recheck ? null : old.verifiedBy,
      verifiedById: recheck ? null : old.verifiedById,
      verifiedAt: recheck ? null : old.verifiedAt,
      verificationNote: recheck ? null : old.verificationNote,
      supply: old.supply,
    );
  }

  @override
  Future<void> updateMedicationOrder(MedicationOrder order) async {
    await Future.delayed(const Duration(milliseconds: 100));
    final idx = _medicationOrders.indexWhere((m) => m.id == order.id);
    if (idx != -1) {
      order = _guardVerification(_medicationOrders[idx], order);
      _medicationOrders[idx] = order;
      final actIdx = _clinicalActions.indexWhere((a) => a.id == order.id);
      if (actIdx != -1) {
        _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(
          order,
        );
      }
    }
  }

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
  }) async {
    // The same steps record_infusion_event takes.
    await Future.delayed(const Duration(milliseconds: 100));
    final orderId = administration.medicationOrderId;
    final idx = _medicationOrders.indexWhere((m) => m.id == orderId);
    if (idx == -1) {
      throw StateError('Medication order $orderId no longer exists.');
    }
    final existing = _medicationOrders[idx];
    if (existing.status == MedicationOrderStatus.discontinued ||
        existing.status == MedicationOrderStatus.completed ||
        existing.status == MedicationOrderStatus.cancelled) {
      throw StateError(
        'This infusion order has ended (${existing.status.displayName}), so no '
        'further infusion events can be recorded on it.',
      );
    }
    if (requiredCurrentStatuses.isNotEmpty &&
        !requiredCurrentStatuses.contains(existing.status)) {
      throw StateError(
        'Medication order status changed to ${existing.status.displayName} before this '
        'action could be applied — action not applied. Refresh and try again.',
      );
    }
    // The volume run in since it was last counted - negative for an event
    // charted late, timed before the hourly count, which takes that back.
    final prior = existing.infusionState ?? const MedicationInfusionState();
    final countedFrom = prior.countedFrom;
    final delta = prior.volumeSinceCounted(eventTime);
    var total = prior.totalVolumeAt(eventTime);

    // A pump reading replaces the estimate of what has run in from this bag.
    double? correction;
    String? pumpNote;
    final bagAt = prior.bagStartedAt;
    final bagFrom = prior.bagStartedTotalMl;
    if (pumpReadingMl != null) {
      if (pumpReadingMl < 0) throw StateError('A pump reading cannot be negative.');
      if (newBag || (prior.status != 'running' && prior.status != 'paused')) {
        throw StateError('A pump reading is taken from a running or paused infusion.');
      }
      if (bagAt == null || bagFrom == null) {
        throw StateError("This bag's start isn't known - record a bag change before a pump reading.");
      }
      final estimated = (total ?? 0) - bagFrom;
      correction = pumpReadingMl - estimated;
      total = bagFrom + pumpReadingMl;
      pumpNote = 'Pump reading ${pumpReadingMl.round()} mL from this bag; '
          'estimated ${estimated.round()} mL; '
          'difference ${correction >= 0 ? '+' : ''}${correction.round()} mL';
    }

    if (delta != null && delta < 0) _trimAccruals(orderId, eventTime);
    final running = nextState.status == 'running';
    final updated = existing.copyWith(
      status: nextStatus,
      infusionState: MedicationInfusionState(
        currentRate: nextState.currentRate,
        status: nextState.status,
        pausedAtRate: nextState.pausedAtRate,
        totalVolumeInfusedMl: total,
        rateMlPerHr: running ? nextState.rateMlPerHr : null,
        runningSince: running ? eventTime : null,
        bagVolumeMl: newBag ? nextState.bagVolumeMl : prior.bagVolumeMl,
        bagStartedTotalMl: newBag ? (total ?? 0) : prior.bagStartedTotalMl,
        bagStartedAt: newBag ? eventTime : prior.bagStartedAt,
      ),
      stopAt: stop ? eventTime : null,
      discontinuedAt: stop ? eventTime : null,
      discontinuedBy: stop ? discontinuedBy : null,
      discontinuedById: stop ? discontinuedById : null,
      discontinueReason: stop ? discontinueReason : null,
      updatedAt: DateTime.now(),
    );
    _medicationOrders[idx] = updated;
    final actIdx = _clinicalActions.indexWhere((a) => a.id == orderId);
    if (actIdx != -1) {
      _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(
        updated,
      );
    }

    // What this event adds to the balance: the run since it was last
    // counted, and any pump correction.
    final added = (delta != null && delta > 0 ? delta : 0.0) + (correction ?? 0.0);
    final adminId = _insertAdministration(
      administration.copyWith(
        witnessId: _consumeWitness(administration.witnessAttestationId, orderId, 'medication') ??
            administration.witnessId,
        volumeMl: added > 0 ? added : null,
        notes: pumpNote == null
            ? administration.notes
            : [
                if (administration.notes != null && administration.notes!.isNotEmpty) administration.notes!,
                pumpNote,
              ].join(' • '),
      ),
    );
    if (delta != null && delta > 0 && countedFrom != null) {
      _fluidRecords.add(FluidPosting.entry(
        updated,
        volume: delta,
        timestamp: eventTime,
        continuous: true,
        administrationId: adminId,
        coversFrom: countedFrom,
        coversTo: eventTime,
        recordedById: administration.administeredById,
      ).copyWith(id: 'fluid_${DateTime.now().microsecondsSinceEpoch}'));
    }
    if (correction != null && correction != 0) {
      _correctBagPostings(updated, bagAt!, eventTime, correction, adminId);
    }
    await logMedicationOrderAction(actionLog);
    return adminId;
  }

  /// Makes this bag's postings of [order], from [bagAt] to [upTo], add up to
  /// what the pump read: [correction] mL more (onto the latest) or fewer
  /// (taken off the latest first), as record_infusion_event does.
  void _correctBagPostings(
    MedicationOrder order,
    DateTime bagAt,
    DateTime upTo,
    double correction,
    String administrationId,
  ) {
    final rows = [
      for (var i = 0; i < _fluidRecords.length; i++)
        if (_fluidRecords[i] case final r
            when r.medicationOrderId == order.id &&
                r.status == FluidRecordStatus.active &&
                r.coversFrom != null &&
                r.coversTo != null &&
                !r.coversFrom!.isBefore(bagAt) &&
                !r.coversTo!.isAfter(upTo))
          i,
    ]..sort((a, b) => _fluidRecords[b].coversTo!.compareTo(_fluidRecords[a].coversTo!));
    if (correction > 0) {
      if (rows.isNotEmpty) {
        final r = _fluidRecords[rows.first];
        _fluidRecords[rows.first] = r.copyWith(volume: r.volume + correction);
      } else if (bagAt.isBefore(upTo)) {
        _fluidRecords.add(FluidPosting.entry(
          order,
          volume: correction,
          timestamp: upTo,
          continuous: true,
          administrationId: administrationId,
          coversFrom: bagAt,
          coversTo: upTo,
        ).copyWith(id: 'fluid_pump_${upTo.microsecondsSinceEpoch}'));
      } else {
        throw StateError('Nothing has run from this bag yet to check against the pump.');
      }
      return;
    }
    var left = -correction;
    for (final i in rows) {
      if (left <= 0) break;
      final r = _fluidRecords[i];
      if (r.volume <= left) {
        _fluidRecords[i] = r.copyWith(status: FluidRecordStatus.cancelled);
        left -= r.volume;
      } else {
        _fluidRecords[i] = r.copyWith(volume: r.volume - left);
        left = 0;
      }
    }
  }

  @override
  Future<String> recordTransfusionEvent({
    required String medicationOrderId,
    required TransfusionObservation observation,
    MedicationAdministrationRecord? administration,
    VitalEntry? vitals,
    String? holdReason,
  }) async {
    // The same checks and writes record_transfusion_event makes.
    await Future.delayed(const Duration(milliseconds: 100));
    final idx = _medicationOrders.indexWhere((m) => m.id == medicationOrderId);
    if (idx == -1) throw StateError('Medication order $medicationOrderId no longer exists.');
    final order = _medicationOrders[idx];
    if (order.therapyCategory != TherapyCategory.bloodProduct) {
      throw StateError('Medication order $medicationOrderId is not a blood order.');
    }
    if (order.status != MedicationOrderStatus.active) {
      throw StateError(
        'This transfusion order is ${order.status.displayName.toLowerCase()}, so nothing more can be given on it.',
      );
    }
    if (holdReason != null && observation.timepoint != TransfusionTimepoint.reaction) {
      throw StateError('Only a reaction holds a transfusion order.');
    }
    // A start names the bag. The server refuses one without it
    // (record_transfusion_event), because a typed number cannot be checked
    // against anything, and this refuses the same.
    //
    // The five checks behind it run here only when the id resolves to a unit
    // this mock's registry knows. That is a deliberate, narrow divergence:
    // fixtures in transfusion_test.dart use synthetic patient and order ids
    // that were never booked through the blood bank, and the server enforces
    // the checks unconditionally regardless. transfusion_interlock_test.dart
    // covers them against real registry units.
    if (administration?.eventType == TransfusionEvent.start) {
      final unitId = administration?.bloodUnitId?.trim() ?? '';
      if (unitId.isEmpty) {
        throw StateError(
          'Scan or select the unit: a typed number is not enough to start a '
          'transfusion.',
        );
      }
      if (_bloodUnits.any((u) => u.id == unitId)) {
        final refusal = await transfusionStartRefusal(
          bloodUnitId: unitId,
          patientId: order.patientId,
        );
        if (refusal != null) throw StateError(refusal);
      }
    }

    final unit = observation.administrationId;
    if (unit != null &&
        !_medicationAdministrations.any((m) =>
            m.id == unit && m.medicationOrderId == order.id && m.eventType == TransfusionEvent.start)) {
      throw StateError('That unit was not started on this order.');
    }
    _checkTransfusionStart(administration);

    String? vitalsId;
    if (vitals != null) {
      vitalsId = 'vital_${DateTime.now().microsecondsSinceEpoch}';
      _vitals.add(vitals.copyWith(id: vitalsId, patientId: order.patientId, encounterId: order.encounterId));
    }
    // The second check: whoever proved it with their badge and PIN.
    final witness = administration == null
        ? null
        : _consumeWitness(administration.witnessAttestationId, order.id, 'transfusion') ??
            administration.witnessId;
    if (administration?.eventType == TransfusionEvent.start && witness == null) {
      throw StateError('A second nurse must check the unit before it is started: '
          'they scan their badge and enter their PIN.');
    }
    final adminId =
        administration == null ? null : _insertAdministration(administration.copyWith(witnessId: witness));
    final saved = observation.copyWith(
      id: 'tobs_${DateTime.now().microsecondsSinceEpoch}',
      patientId: order.patientId,
      encounterId: order.encounterId,
      administrationId: unit ?? adminId,
      vitalsId: vitalsId,
      createdAt: DateTime.now(),
    );
    _transfusionObservations.add(saved);

    if (holdReason != null) {
      final held = order.copyWith(status: MedicationOrderStatus.onHold, updatedAt: DateTime.now());
      _medicationOrders[idx] = held;
      final actIdx = _clinicalActions.indexWhere((a) => a.id == order.id);
      if (actIdx != -1) {
        _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(held);
      }
      await logMedicationOrderAction(MedicationOrderActionLog(
        id: '',
        medicationOrderId: order.id,
        medicationName: order.medicationName,
        actionType: MedicationOrderActionType.hold,
        performedById: administration?.administeredById ?? observation.recordedById,
        performedAt: observation.observedAt,
        reason: holdReason,
      ));
    }
    return adminId ?? saved.id;
  }

  /// A unit starts only after a second nurse has checked it - the MAR's
  /// medication_administration_transfusion_start_check.
  static void _checkTransfusionStart(MedicationAdministrationRecord? mar) {
    if (mar == null || mar.eventType != TransfusionEvent.start) return;
    final witness = mar.witnessId;
    if (witness == null || witness.isEmpty) {
      throw StateError('A second nurse must check the unit before it is started.');
    }
    if (witness == mar.administeredById) {
      throw StateError('The second check must be by another nurse.');
    }
    if (mar.bloodUnitNumber == null || mar.bloodUnitNumber!.isEmpty) {
      throw StateError("Record the unit's number before starting it.");
    }
  }

  @override
  Stream<List<TransfusionObservation>> getTransfusionObservationsForPatientStream(String patientId) =>
      _createMockStream(
        _transfusionObservations,
        (list) => list.where((o) => o.patientId == patientId).toList()
          ..sort((a, b) => a.observedAt.compareTo(b.observedAt)),
      );

  @override
  Future<void> setMedicationOrderStatus(
    String orderId,
    MedicationOrderStatus to, {
    String? reason,
    String? planId,
  }) async {
    await Future.delayed(const Duration(milliseconds: 120));
    // The same refusals as set_medication_order_status().
    final why = reason?.trim() ?? '';
    if (to != MedicationOrderStatus.onHold &&
        to != MedicationOrderStatus.active &&
        to != MedicationOrderStatus.discontinued) {
      throw StateError('A medication is held, resumed or stopped here.');
    }
    if (to != MedicationOrderStatus.active && why.isEmpty) {
      throw StateError('A medication is ${to == MedicationOrderStatus.onHold ? 'held' : 'stopped'} with a reason.');
    }
    final order = _medicationOrders.firstWhereOrNull((m) => m.id == orderId);
    if (order == null) throw StateError('That order no longer exists.');
    final from = order.status;
    final allowed = switch (to) {
      MedicationOrderStatus.onHold => from == MedicationOrderStatus.active,
      MedicationOrderStatus.active => from == MedicationOrderStatus.onHold,
      _ => from == MedicationOrderStatus.active || from == MedicationOrderStatus.onHold,
    };
    if (!allowed) throw StateError('${order.medicationName} is ${from.name}; that change no longer applies.');
    final now = DateTime.now();
    await _writeOrderStatus(orderId, to,
        reason: why.isEmpty ? null : why,
        planId: planId,
        clinicianName: Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.name : null,
        clinicianId: Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.uid : null);
    if (to == MedicationOrderStatus.discontinued) {
      for (var i = 0; i < _doseOccurrences.length; i++) {
        final o = _doseOccurrences[i];
        if (o.medicationOrderId == orderId &&
            o.scheduledDateTime.isAfter(now) &&
            (o.status == DoseOccurrenceStatus.scheduled || o.status == DoseOccurrenceStatus.due)) {
          _doseOccurrences[i] = o.copyWith(status: DoseOccurrenceStatus.cancelled);
        }
      }
    } else if (to == MedicationOrderStatus.active) {
      _markDosesHeldWhileOnHold(orderId, now);
    }
    _medicationOrderActions.add(MedicationOrderActionLog(
      id: 'mact_${now.microsecondsSinceEpoch}',
      medicationOrderId: orderId,
      medicationName: order.medicationName,
      actionType: switch (to) {
        MedicationOrderStatus.onHold => MedicationOrderActionType.hold,
        MedicationOrderStatus.active => MedicationOrderActionType.resume,
        _ => MedicationOrderActionType.stop,
      },
      performedById: Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.uid : null,
      performedAt: now,
      reason: why.isEmpty ? 'Order resumed' : why,
      planId: planId,
    ));
  }

  /// What _mark_doses_held_while_on_hold() does: the doses that fell due
  /// from the latest hold to [until], not yet charted, become held.
  void _markDosesHeldWhileOnHold(String orderId, DateTime until) {
    final order = _medicationOrders.firstWhereOrNull((m) => m.id == orderId);
    final family = order == null
        ? {orderId}
        : MedicationSchedulerService.lineageOrderIds(order, _medicationOrders.toList());
    final holds = _medicationOrderActions
        .where((a) => family.contains(a.medicationOrderId) && a.actionType == MedicationOrderActionType.hold)
        .map((a) => a.performedAt);
    if (holds.isEmpty) return;
    final from = holds.reduce((a, b) => a.isAfter(b) ? a : b);
    for (var i = 0; i < _doseOccurrences.length; i++) {
      final o = _doseOccurrences[i];
      if (o.medicationOrderId != orderId) continue;
      if (o.status != DoseOccurrenceStatus.scheduled && o.status != DoseOccurrenceStatus.due) continue;
      if (o.scheduledDateTime.isBefore(from) || o.scheduledDateTime.isAfter(until)) continue;
      if (_medicationAdministrations.any((m) => m.doseOccurrenceId == o.id)) continue;
      _doseOccurrences[i] = o.copyWith(status: DoseOccurrenceStatus.held);
    }
  }

  /// Badges a test can hand a witness: badge number to who holds it.
  final Map<String, ({String userId, String name, String pin, String? roleName, bool mayGive})>
      debugWitnessBadges = {};
  final Map<String, ({String witnessId, String requestedBy, String orderId, String purpose, DateTime expires})>
      _witnessAttestations = {};
  final Set<String> _consumedAttestations = {};

  @override
  Future<WitnessCheckResult> attestWitness({
    required String orderId,
    required String purpose,
    required BadgeCredential credential,
    required String pin,
    String deviceId = '',
  }) async {
    await Future.delayed(const Duration(milliseconds: 80));
    final badge = debugWitnessBadges[credential.badgeNo];
    if (badge == null) return const WitnessCheckResult('badge_unknown');
    if (badge.pin != pin) return const WitnessCheckResult('pin_incorrect', attemptsLeft: 4);
    final me = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.uid : null;
    if (badge.userId == me) return const WitnessCheckResult('same_person');
    if (!badge.mayGive) return WitnessCheckResult('not_permitted', name: badge.name);
    final id = 'att_${DateTime.now().microsecondsSinceEpoch}';
    final expires = DateTime.now().add(const Duration(minutes: 10));
    _witnessAttestations[id] =
        (witnessId: badge.userId, requestedBy: me ?? '', orderId: orderId, purpose: purpose, expires: expires);
    return WitnessCheckResult('ok',
        attestation: WitnessAttestation(
          id: id,
          witnessId: badge.userId,
          name: badge.name,
          roleName: badge.roleName,
          badgeNo: credential.badgeNo,
          expiresAt: expires,
        ));
  }

  /// The witness [id] names, once, as _consume_witness_attestation() does.
  String? _consumeWitness(String? id, String orderId, String purpose) {
    if (id == null) return null;
    final a = _witnessAttestations[id];
    final me = _mockUserId;
    if (a == null ||
        a.orderId != orderId ||
        a.purpose != purpose ||
        (me != null && a.requestedBy.isNotEmpty && a.requestedBy != me)) {
      throw StateError('That witness check is not for this.');
    }
    if (_consumedAttestations.contains(id)) {
      throw StateError('That witness check has been used. Ask them to scan their badge again.');
    }
    if (a.expires.isBefore(DateTime.now())) {
      throw StateError('That witness check has expired. Ask them to scan their badge again.');
    }
    _consumedAttestations.add(id);
    return a.witnessId;
  }

  @override
  Future<String> prescribeMedicationOrder(
    MedicationOrder order, {
    required String planId,
    List<DoseOccurrence> occurrences = const [],
    String? reason,
  }) async {
    final id = await createMedicationOrder(order.copyWith(planId: planId));
    if (occurrences.isNotEmpty) {
      await saveDoseOccurrences([
        for (final o in occurrences)
          o.copyWith(
            id: MedicationSchedulerService.generateOccurrenceId(id, o.scheduledDateTime),
            medicationOrderId: id,
          ),
      ]);
    }
    _medicationOrderActions.add(MedicationOrderActionLog(
      id: 'mact_${DateTime.now().microsecondsSinceEpoch}',
      medicationOrderId: id,
      medicationName: order.medicationName,
      actionType: MedicationOrderActionType.add,
      performedById: Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser?.uid : null,
      performedAt: DateTime.now(),
      reason: reason ?? 'Initial prescription activated',
      planId: planId,
    ));
    return id;
  }

  @override
  Future<bool> completeMedicationCourse(String orderId) async {
    await Future.delayed(const Duration(milliseconds: 80));
    final order = _medicationOrders.firstWhereOrNull((m) => m.id == orderId);
    if (order == null || order.status != MedicationOrderStatus.active) return false;
    final done = MedicationSchedulerService.checkAndCompleteOrderCourse(
      order,
      _doseOccurrences.toList(),
      _medicationAdministrations.toList(),
    );
    if (!done) return false;
    await _writeOrderStatus(orderId, MedicationOrderStatus.completed,
        clinicianName: 'Course completed', reason: 'Medication course reached its end.');
    _medicationOrderActions.add(MedicationOrderActionLog(
      id: 'mact_${DateTime.now().microsecondsSinceEpoch}',
      medicationOrderId: orderId,
      medicationName: order.medicationName,
      actionType: MedicationOrderActionType.autoComplete,
      performedAt: DateTime.now(),
      reason: 'Medication course reached its end.',
    ));
    return true;
  }

  /// The order row's status, as the database's functions write it.
  Future<void> _writeOrderStatus(
    String orderId,
    MedicationOrderStatus status, {
    String? clinicianName,
    String? clinicianId,
    String? reason,
    String? planId,
  }) async {
    final idx = _medicationOrders.indexWhere((m) => m.id == orderId);
    if (idx != -1) {
      final current = _medicationOrders[idx];
      final now = DateTime.now();
      final isEnded =
          status == MedicationOrderStatus.discontinued ||
          status == MedicationOrderStatus.completed;
      final updated = current.copyWith(
        status: status,
        planId: (planId != null && planId.isNotEmpty) ? planId : current.planId,
        stopAt: isEnded ? now : current.stopAt,
        discontinuedAt: isEnded ? now : current.discontinuedAt,
        discontinuedBy:
            (isEnded && clinicianName != null && clinicianName.isNotEmpty)
            ? clinicianName
            : current.discontinuedBy,
        discontinuedById: (isEnded && clinicianId != null && clinicianId.isNotEmpty)
            ? clinicianId
            : current.discontinuedById,
        discontinueReason: ((isEnded || status == MedicationOrderStatus.onHold) && reason != null && reason.isNotEmpty)
            ? reason
            : current.discontinueReason,
        infusionState: isEnded
            ? (current.infusionState ?? const MedicationInfusionState()).copyWith(status: 'stopped')
            : current.infusionState,
        updatedAt: now,
      );
      _medicationOrders[idx] = updated;

      // Update clinical action status
      final actIdx = _clinicalActions.indexWhere((a) => a.id == orderId);
      if (actIdx != -1) {
        _clinicalActions[actIdx] = MedicationActionOrder.fromMedicationOrder(
          updated,
        );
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
    await _writeOrderStatus(
      originalOrderId,
      MedicationOrderStatus.discontinued,
      reason: 'Modified to new regimen: ${newOrder.formattedRegimen}',
    );

    // 2. Create new order
    final newId = await createMedicationOrder(
      newOrder.copyWith(
        parentOrderId: originalOrderId,
        startAt: effectiveDate,
      ),
    );

    return newId;
  }

  @override
  Future<String> commitMedicationChanges({
    required ClinicalPlan plan,
    required List<StagedMedicationChange> changes,
  }) async {
    if (changes.isEmpty) {
      throw StateError('There are no medication changes to commit.');
    }
    // As commit_medication_changes refuses before writing anything: a drug
    // the allergy record forbids, an order that is gone or closed.
    for (final c in changes) {
      final target = c.originalOrder;
      if (c.changeType != StagedMedicationChangeType.add &&
          (target == null || !_medicationOrders.any((o) => o.id == target.id))) {
        throw StateError(
          'Medication order ${target?.id ?? ''} was not found, or you may not '
          'change it, so the plan was not saved.',
        );
      }
      if (c.newOrder case final candidate?
          when c.changeType == StagedMedicationChangeType.add ||
              c.changeType == StagedMedicationChangeType.adjust) {
        _allergyGate(candidate);
      }
    }

    final planId = await createClinicalPlanWithActions(plan: plan, actions: const []);
    final now = DateTime.now();
    for (final c in changes) {
      final target = c.originalOrder;
      switch (c.changeType) {
        case StagedMedicationChangeType.add:
          final order = c.newOrder!.copyWith(planId: planId);
          final id = await createMedicationOrder(order);
          await logMedicationOrderAction(MedicationOrderActionLog(
            id: '',
            medicationOrderId: id,
            medicationName: order.medicationName,
            actionType: MedicationOrderActionType.add,
            performedById: c.clinicianId,
            performedAt: now,
            reason: order.indication ?? 'Prescription added via clinical plan',
            planId: planId,
          ));
        case StagedMedicationChangeType.adjust:
          await modifyMedicationOrderAtomic(
            originalOrderId: target!.id,
            newOrder: c.newOrder!.copyWith(planId: planId),
            effectiveDate: c.effectiveDate,
            adjustmentReason: c.reason ?? 'Regimen adjusted via clinical plan',
            changes: c.changes,
          );
        case StagedMedicationChangeType.hold ||
              StagedMedicationChangeType.resume ||
              StagedMedicationChangeType.stop:
          final (status, type) = switch (c.changeType) {
            StagedMedicationChangeType.hold =>
              (MedicationOrderStatus.onHold, MedicationOrderActionType.hold),
            StagedMedicationChangeType.resume =>
              (MedicationOrderStatus.active, MedicationOrderActionType.resume),
            _ => (MedicationOrderStatus.discontinued, MedicationOrderActionType.stop),
          };
          // As add_to_clinical_plan: only to what it was staged against.
          final current = _medicationOrders.firstWhereOrNull((o) => o.id == target!.id)?.status;
          final applies = switch (c.changeType) {
            StagedMedicationChangeType.hold => current == MedicationOrderStatus.active,
            StagedMedicationChangeType.resume => current == MedicationOrderStatus.onHold,
            _ => current == MedicationOrderStatus.active || current == MedicationOrderStatus.onHold,
          };
          if (!applies) {
            throw StateError('Medication order ${target!.id} is no longer what this change was made '
                'from, so the plan was not saved.');
          }
          await _writeOrderStatus(
            target!.id,
            status,
            clinicianName: c.clinicianName,
            clinicianId: c.clinicianId,
            reason: c.reason,
            planId: planId,
          );
          await logMedicationOrderAction(MedicationOrderActionLog(
            id: '',
            medicationOrderId: target.id,
            medicationName: target.medicationName,
            actionType: type,
            performedById: c.clinicianId,
            performedAt: now,
            reason: c.reason,
            planId: planId,
          ));
          if (c.changeType == StagedMedicationChangeType.resume) {
            _markDosesHeldWhileOnHold(target.id, now);
          }
      }
    }
    return planId;
  }

  @override
  Future<String> modifyMedicationOrderAtomic({
    required String originalOrderId,
    required MedicationOrder newOrder,
    required DateTime effectiveDate,
    required String adjustmentReason,
    Map<String, Map<String, String>>? changes,
    String? planTitle,
  }) async {
    await Future.delayed(const Duration(milliseconds: 200));

    // Refused before anything changes, as the database's single transaction
    // would be: the original order stays active.
    _allergyGate(newOrder.copyWith(parentOrderId: originalOrderId));

    final origOrder = _medicationOrders.firstWhereOrNull(
      (o) => o.id == originalOrderId,
    );
    final origMedName = origOrder?.medicationName ?? newOrder.medicationName;
    String planId = newOrder.planId;
    if (planId.isEmpty) {
      final plan = await orderListForEncounter(
        patientId: newOrder.patientId,
        encounterId: newOrder.encounterId,
      );
      planId = plan.id;
    }

    await _writeOrderStatus(
      originalOrderId,
      MedicationOrderStatus.discontinued,
      reason: adjustmentReason,
    );

    final now = DateTime.now();
    final futureOccs = _doseOccurrences
        .where(
          (o) =>
              o.medicationOrderId == originalOrderId &&
              o.scheduledDateTime.isAfter(now) &&
              o.status == DoseOccurrenceStatus.scheduled,
        )
        .toList();
    if (futureOccs.isNotEmpty) {
      await saveDoseOccurrences(
        futureOccs
            .map((o) => o.copyWith(status: DoseOccurrenceStatus.cancelled))
            .toList(),
      );
    }

    final newId = await createMedicationOrder(
      newOrder.copyWith(
        id: '',
        planId: planId,
        parentOrderId: originalOrderId,
        startAt: effectiveDate,
        status: MedicationOrderStatus.active,
      ),
    );

    final createdOrder = _medicationOrders.firstWhereOrNull(
      (o) => o.id == newId,
    );
    if (createdOrder != null) {
      final newOccurrences =
          MedicationSchedulerService.calculateDoseOccurrences(createdOrder);
      if (newOccurrences.isNotEmpty) {
        await saveDoseOccurrences(newOccurrences);
      }
    }

    final user = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser
        : null;

    await logMedicationOrderAction(
      MedicationOrderActionLog(
        id: '',
        medicationOrderId: newId,
        medicationName: origMedName,
        actionType: MedicationOrderActionType.adjust,
        performedById: user?.uid,
        performedAt: now,
        reason: adjustmentReason,
        changes: changes,
        planId: planId.isNotEmpty ? planId : null,
      ),
    );

    return newId;
  }

  Stream<List<T>> _createMockStream<T>(
    RxList<T> source,
    List<T> Function(List<T>) transform,
  ) {
    late StreamController<List<T>> controller;
    StreamSubscription? sub;
    controller = StreamController<List<T>>.broadcast(
      onListen: () {
        controller.add(transform(source.toList()));
        sub = source.stream.listen((list) {
          if (!controller.isClosed) {
            controller.add(transform(list));
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<MedicationAdministrationRecord>>
  getMedicationAdministrationsForEncounterStream(String encounterId) {
    return _createMockStream(
      _medicationAdministrations,
      (list) =>
          list.where((m) => m.encounterId == encounterId).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }

  @override
  Stream<List<MedicationAdministrationRecord>>
  getMedicationAdministrationsForPatientStream(String patientId) {
    return _createMockStream(
      _medicationAdministrations,
      (list) =>
          list.where((m) => m.patientId == patientId).toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
    );
  }

  @override
  Future<String> recordMedicationAdministration(
    MedicationAdministrationRecord record, {
    MedicationDoseOverrides overrides = const MedicationDoseOverrides(),
    String? requestId,
  }) async {
    await Future.delayed(const Duration(milliseconds: 150));
    // The same refusals as record_medication_administration() for what the
    // chart decides on its own; PRN and allergy are checked by the
    // controller before it gets here.
    if (requestId != null && _chartedRequests.containsKey(requestId)) {
      return _chartedRequests[requestId]!;
    }
    final order = _medicationOrders.firstWhereOrNull((o) => o.id == record.medicationOrderId);
    if (order == null) throw const DoseChartingRefused('That order no longer exists.');
    final counts = record.status.countsAsAdministered;
    if (order.status != MedicationOrderStatus.active && order.status != MedicationOrderStatus.onHold) {
      throw DoseChartingRefused(
        '${order.medicationName} is ${order.status.name.toLowerCase()}; a dose is not charted against it.',
        kind: 'order_closed',
      );
    }
    final hold = overrides.holdReason?.trim() ?? '';
    if (order.status == MedicationOrderStatus.onHold && counts && hold.isEmpty) {
      throw DoseChartingRefused('${order.medicationName} is on hold. Giving it needs a reason.',
          kind: 'order_on_hold');
    }
    final at = record.administeredTime ?? DateTime.now();
    if (at.isAfter(DateTime.now().add(const Duration(minutes: 5)))) {
      throw const DoseChartingRefused(
        'A dose is charted at the time it was given, which cannot be later than now.',
        kind: 'future_time',
      );
    }
    final occIdx = record.doseOccurrenceId == null
        ? -1
        : _doseOccurrences.indexWhere((o) =>
            o.id == record.doseOccurrenceId ||
            MedicationSchedulerService.generateOccurrenceId(o.medicationOrderId, o.scheduledDateTime) ==
                record.doseOccurrenceId);
    final slot = record.scheduledTime ?? (occIdx == -1 ? null : _doseOccurrences[occIdx].scheduledDateTime);
    if (counts && record.eventType == null) {
      final already = _medicationAdministrations.firstWhereOrNull((m) =>
          m.medicationOrderId == order.id &&
          m.eventType == null &&
          m.status.countsAsAdministered &&
          ((record.doseOccurrenceId != null && m.doseOccurrenceId == record.doseOccurrenceId) ||
              (slot != null &&
                  m.scheduledTime != null &&
                  m.scheduledTime!.difference(slot).abs() < const Duration(minutes: 30)) ||
              order.isStat ||
              order.course.kind == CourseKind.singleDose));
      if (already != null) {
        throw DoseChartingRefused('This dose is already charted.',
            kind: 'duplicate_dose', existingId: already.id);
      }
    }
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    final attested = _consumeWitness(record.witnessAttestationId, order.id, 'medication');
    if (counts && attested == null && record.witnessId == null && order.drugProductId != null) {
      final product = _drugProducts.firstWhereOrNull((p) => p.id == order.drugProductId);
      if (product?.isControlled == true || product?.isHighAlert == true) {
        throw DoseChartingRefused(
          '${product!.isControlled ? 'A controlled drug' : 'A high-alert drug'} needs a witness: '
          'the second person checks it, scans their badge and enters their PIN.',
          kind: 'witness_required',
        );
      }
    }
    final isPrn = order.schedule.kind == ScheduleKind.prn;
    // As the database: a scheduled dose given before its slot's window says why.
    if (counts && record.eventType == null && slot != null) {
      final window = MedicationSchedulerService.slotMatchWindow(order);
      if (at.isBefore(slot.subtract(window)) && (overrides.earlyReason ?? '').trim().isEmpty) {
        throw DoseChartingRefused(
            'This dose is due at ${slot.hour.toString().padLeft(2, '0')}:${slot.minute.toString().padLeft(2, '0')}; '
            'given ${slot.difference(at).inMinutes} min early it needs a reason.',
            kind: 'early_dose');
      }
    }
    // As the database: a hold parameter met by the last day's latest reading
    // needs a reason to give the dose.
    if (counts && record.eventType == null && order.schedule.holdParameters.isNotEmpty) {
      final dayAgo = DateTime.now().subtract(const Duration(hours: 24));
      final recent = _vitals.where((v) => v.patientId == order.patientId && v.timestamp.isAfter(dayAgo)).toList()
        ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      final met = <String>[];
      for (final h in order.schedule.holdParameters) {
        final reading = recent.map(h.readingIn).whereType<num>().firstOrNull;
        if (reading != null && h.isMetBy(reading)) met.add('${h.vitalLabel} ${h.op} ${h.value} (latest $reading)');
      }
      if (met.isNotEmpty && (overrides.holdParameterReason ?? '').trim().isEmpty) {
        throw DoseChartingRefused('Hold parameter met: ${met.join('; ')}. Hold the dose, or give it with a reason.',
            kind: 'hold_parameter_met');
      }
    }
    if (counts &&
        record.eventType == null &&
        isPrn &&
        ((record.prnReason ?? '').trim().isEmpty || (record.preDoseAssessment ?? '').trim().isEmpty)) {
      throw const DoseChartingRefused(
        'A PRN dose is charted with what it is for and how the patient is before it.',
        kind: 'prn_assessment_required',
      );
    }
    if (counts &&
        record.eventType == null &&
        InjectionSites.isInjection(record.routeUsed ?? order.route) &&
        (record.lineSite ?? '').trim().isEmpty) {
      throw const DoseChartingRefused('An injection is charted with the site it was given in.',
          kind: 'site_required');
    }
    final tags = [
      if (order.status == MedicationOrderStatus.onHold && counts) 'HOLD OVERRIDDEN ($hold)',
      if ((overrides.prnReason ?? '').trim().isNotEmpty) 'PRN LIMIT OVERRIDDEN: ${overrides.prnReason!.trim()}',
      if (overrides.allergyAcknowledged)
        (overrides.allergyReason ?? '').trim().isEmpty
            ? 'ALLERGY ACKNOWLEDGED: prescribed because '
                '"${(order.allergyOverrideReason ?? '').trim().isEmpty ? 'Accepted when prescribed' : order.allergyOverrideReason!.trim()}"'
            : 'ALLERGY OVERRIDDEN: ${overrides.allergyReason!.trim()}',
      if ((record.notes ?? '').trim().isNotEmpty) record.notes!.trim(),
    ];
    final prnDue = counts && record.eventType == null && isPrn
        ? at.add(Duration(minutes: (record.routeUsed ?? order.route).toUpperCase().startsWith('IV') ? 30 : 60))
        : null;
    final id = _insertAdministration(MedicationAdministrationRecord.fromMap({
      ...record.toMap(),
      if (prnDue != null) 'reassessDueAt': prnDue.toUtc().toIso8601String(),
    }, docId: record.id).copyWith(
      patientId: order.patientId,
      encounterId: order.encounterId,
      medicationName: order.medicationName,
      administeredById: user?.uid ?? record.administeredById,
      administeredTime: at,
      scheduledTime: slot,
      witnessId: attested ?? record.witnessId,
      notes: tags.isEmpty ? null : tags.join(' • '),
    ));
    if (occIdx != -1) {
      final occStatus = switch (record.status) {
        AdministrationStatus.given || AdministrationStatus.delayed => DoseOccurrenceStatus.administered,
        AdministrationStatus.held => DoseOccurrenceStatus.held,
        AdministrationStatus.refused => DoseOccurrenceStatus.refused,
        _ => DoseOccurrenceStatus.notGiven,
      };
      _doseOccurrences[occIdx] =
          _doseOccurrences[occIdx].copyWith(status: occStatus, administrationEventId: id);
    }
    for (final (type, reason) in [
      if (order.status == MedicationOrderStatus.onHold && counts) (MedicationOrderActionType.holdOverride, hold),
      if ((overrides.prnReason ?? '').trim().isNotEmpty)
        (MedicationOrderActionType.prnOverride, overrides.prnReason!.trim()),
      if (overrides.allergyAcknowledged)
        (MedicationOrderActionType.allergyOverride,
            (overrides.allergyReason ?? '').trim().isEmpty
                ? 'Given as prescribed, allergy acknowledged'
                : overrides.allergyReason!.trim()),
    ]) {
      _medicationOrderActions.add(MedicationOrderActionLog(
        id: 'mact_${DateTime.now().microsecondsSinceEpoch}_${type.name}',
        medicationOrderId: order.id,
        medicationName: order.medicationName,
        actionType: type,
        performedById: user?.uid,
        performedAt: DateTime.now(),
        reason: reason,
      ));
    }
    if (requestId != null) _chartedRequests[requestId] = id;
    return id;
  }

  /// Doses charted, by the request that charted them.
  final Map<String, String> _chartedRequests = {};

  /// The MAR insert, with what the database's triggers do on it: fill in the
  /// volume a one-off dose puts in, and post it to the fluid balance.
  String _insertAdministration(MedicationAdministrationRecord record) {
    final id = record.id.isEmpty
        ? 'mar_${DateTime.now().microsecondsSinceEpoch}'
        : record.id;
    final order = _medicationOrders.firstWhereOrNull(
      (o) => o.id == record.medicationOrderId,
    );
    if (order != null && AlbuminDose.missingBatch(order, record)) {
      throw StateError("Record the albumin's batch number when giving it.");
    }
    var created = record.copyWith(
      id: id,
      administeredTime: record.administeredTime ?? DateTime.now(),
      createdAt: DateTime.now(),
    );
    if (order != null && created.volumeMl == null) {
      final volume = FluidPosting.discreteVolumeMl(order, created);
      if (volume != null) created = created.copyWith(volumeMl: volume);
    }
    _medicationAdministrations.add(created);
    if (order != null) _postDiscreteAdministration(order, created);
    _takeDoseStock(created);
    return id;
  }

  /// What each counted dose took off the shelf, and from where, to put back
  /// when it is corrected (medication_administration.stock_source/units).
  final Map<String, ({String source, double units})> _doseStock = {};

  /// medication_administration_stock (20261220200002): a dose given comes
  /// off the patient's own supply when it holds enough, else off the ward's
  /// shelf, first to expire first; a ward short of it takes nothing.
  void _takeDoseStock(MedicationAdministrationRecord dose) {
    if (!dose.status.countsAsAdministered || dose.eventType != null) return;
    final oIdx = _medicationOrders.indexWhere((o) => o.id == dose.medicationOrderId);
    if (oIdx == -1) return;
    final order = _medicationOrders[oIdx];
    final product = _drugProducts.firstWhereOrNull((p) => p.id == order.drugProductId);
    if (product == null) return;
    final amount = double.tryParse(RegExp(r'\d+(?:\.\d+)?').firstMatch(dose.doseGiven ?? '')?.group(0) ?? '');
    if (amount == null) return;
    final unit = (dose.administeredDoseUnit ?? '').trim().isEmpty ? order.unit : dose.administeredDoseUnit!.trim();
    final per = PrescriptionQuantity.unitsPerDose(amount, unit, product);
    if (per == null || per <= 0) return;
    final units = (per - 1e-9).ceilToDouble();

    final supply = order.supply;
    if (supply != null &&
        supply.quantityOnWard >= units &&
        supply.unit.trim().toLowerCase() == product.dispensingUnit.trim().toLowerCase()) {
      _medicationOrders[oIdx] = order.copyWith(
        supply: MedicationSupply(
          quantityOnWard: supply.quantityOnWard - units,
          unit: supply.unit,
          lastDispensedAt: supply.lastDispensedAt,
          suppliedUntil: supply.suppliedUntil,
        ),
      );
      _doseStock[dose.id] = (source: 'supply', units: units);
      return;
    }

    final enc = _encounters.firstWhereOrNull((e) => e.id == dose.encounterId);
    final ward = enc?.wardId ?? enc?.wardNumber;
    if (ward == null || ward.trim().isEmpty) return;
    final loc = wardLocation(ward).toLowerCase();
    final now = DateTime.now();
    List<StockItem> onShelf() => _stockItems
        .where((i) =>
            i.drugProductId == product.id &&
            i.location.trim().toLowerCase() == loc &&
            i.quantityOnHand > 0 &&
            !i.isExpiredOn(now))
        .toList()
      ..sort(StockItem.compare);
    if (onShelf().fold(0.0, (sum, i) => sum + i.quantityOnHand) < units) return;
    final witnessName = dose.witnessId == null ? null : _staffName(dose.witnessId!);
    var left = units;
    while (left > 0) {
      final item = onShelf().first;
      final take = left < item.quantityOnHand ? left : item.quantityOnHand;
      _moveStock(item.id, StockMovementKind.administer, -take,
          referenceId: dose.id,
          reason: 'Given to a patient',
          performedById: dose.administeredById,
          witnessId: witnessName == null ? null : dose.witnessId,
          witnessName: witnessName);
      left -= take;
    }
    _doseStock[dose.id] = (source: 'ward', units: units);
  }

  /// _put_dose_back: what [dose] took goes back where it came from.
  void _putDoseStockBack(MedicationAdministrationRecord dose) {
    final taken = _doseStock.remove(dose.id);
    if (taken == null) return;
    if (taken.source == 'supply') {
      final oIdx = _medicationOrders.indexWhere((o) => o.id == dose.medicationOrderId);
      final supply = oIdx == -1 ? null : _medicationOrders[oIdx].supply;
      if (supply == null) return;
      _medicationOrders[oIdx] = _medicationOrders[oIdx].copyWith(
        supply: MedicationSupply(
          quantityOnWard: supply.quantityOnWard + taken.units,
          unit: supply.unit,
          lastDispensedAt: supply.lastDispensedAt,
          suppliedUntil: supply.suppliedUntil,
        ),
      );
      return;
    }
    final net = <String, double>{};
    for (final m in _stockMovements) {
      if (m.referenceId == dose.id && m.kind == StockMovementKind.administer) {
        net[m.stockItemId] = (net[m.stockItemId] ?? 0) + m.quantity;
      }
    }
    for (final e in net.entries) {
      if (e.value < 0) {
        _moveStock(e.key, StockMovementKind.administer, -e.value,
            referenceId: dose.id, reason: 'Dose corrected: back on the shelf');
      }
    }
  }

  /// A given one-off or scheduled dose's volume, to the fluid balance, once.
  void _postDiscreteAdministration(
    MedicationOrder order,
    MedicationAdministrationRecord mar,
  ) {
    final volume = FluidPosting.discreteVolumeMl(order, mar);
    if (volume == null) return;
    if (_fluidRecords.any((r) => r.medicationAdministrationId == mar.id)) return;
    _fluidRecords.add(FluidPosting.entry(
      order,
      volume: volume,
      timestamp: mar.administeredTime ?? DateTime.now(),
      continuous: false,
      administrationId: mar.id,
      recordedById: mar.administeredById,
    ).copyWith(id: 'fluid_${DateTime.now().microsecondsSinceEpoch}'));
  }

  /// What the database's MAR status trigger does: an amendment that stops a
  /// dose counting cancels its fluid entry; one that makes it count again
  /// restores it, or posts it if it never was.
  void _syncFluidPosting(MedicationAdministrationRecord mar) {
    final counts = mar.status.countsAsAdministered;
    final idx = _fluidRecords.indexWhere((r) => r.medicationAdministrationId == mar.id);
    if (idx != -1) {
      _fluidRecords[idx] = _fluidRecords[idx].copyWith(
        status: counts ? FluidRecordStatus.active : FluidRecordStatus.cancelled,
      );
      return;
    }
    if (!counts) return;
    final order = _medicationOrders.firstWhereOrNull((o) => o.id == mar.medicationOrderId);
    if (order != null) _postDiscreteAdministration(order, mar);
  }

  /// Takes back hourly counts of [orderId]'s run booked past [at] - an event
  /// charted late, timed before the last count - as record_infusion_event
  /// does.
  void _trimAccruals(String orderId, DateTime at) {
    for (var i = 0; i < _fluidRecords.length; i++) {
      final r = _fluidRecords[i];
      final from = r.coversFrom;
      final to = r.coversTo;
      if (r.medicationOrderId != orderId ||
          r.medicationAdministrationId != null ||
          r.status != FluidRecordStatus.active ||
          from == null ||
          to == null ||
          !to.isAfter(at)) {
        continue;
      }
      if (!from.isBefore(at)) {
        _fluidRecords[i] = r.copyWith(status: FluidRecordStatus.cancelled);
      } else {
        final kept = at.difference(from).inMilliseconds / to.difference(from).inMilliseconds;
        _fluidRecords[i] = r.copyWith(volume: r.volume * kept, coversTo: at);
      }
    }
  }

  /// What the hourly accrue_running_infusions job does: counts every running
  /// infusion up to [until] into its total and the fluid balance. Returns how
  /// many it counted. Mock only - the database runs it on a schedule.
  int accrueRunningInfusions(DateTime until) {
    var count = 0;
    for (var i = 0; i < _medicationOrders.length; i++) {
      final order = _medicationOrders[i];
      final state = order.infusionState;
      final from = state?.countedFrom;
      if (state == null ||
          from == null ||
          order.status != MedicationOrderStatus.active ||
          order.schedule.kind != ScheduleKind.continuous ||
          !until.isAfter(from)) {
        continue;
      }
      final volume = state.volumeSinceCounted(until);
      if (volume == null || volume <= 0) continue;
      _fluidRecords.add(FluidPosting.entry(
        order,
        volume: volume,
        timestamp: until,
        continuous: true,
        coversFrom: from,
        coversTo: until,
      ).copyWith(id: 'fluid_acc_${i}_${until.microsecondsSinceEpoch}'));
      _medicationOrders[i] = order.copyWith(
        infusionState: state.copyWith(
          totalVolumeInfusedMl: (state.totalVolumeInfusedMl ?? 0) + volume,
          accruedUntil: until,
        ),
      );
      count++;
    }
    return count;
  }

  final List<DoseAmendment> _doseAmendments = [];

  @override
  Future<void> amendMedicationAdministration(
    String adminId, {
    required AdministrationStatus to,
    required String reason,
    String? doseGiven,
  }) async {
    await Future.delayed(const Duration(milliseconds: 150));
    // The same refusals as amend_medication_administration().
    final why = reason.trim();
    if (why.isEmpty) throw StateError('A charted dose is amended with a reason.');
    if (to == AdministrationStatus.scheduled) {
      throw StateError('A charted dose is amended to what happened, not back to scheduled.');
    }
    final idx = _medicationAdministrations.indexWhere((m) => m.id == adminId);
    if (idx == -1) throw StateError('That dose record no longer exists.');
    final old = _medicationAdministrations[idx];
    final dose = (doseGiven ?? '').trim().isEmpty ? old.doseGiven : doseGiven!.trim();
    if (to == old.status && dose == old.doseGiven) throw StateError('Nothing would change.');
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    _doseAmendments.add(DoseAmendment(
      id: 'amend_${DateTime.now().microsecondsSinceEpoch}',
      administrationId: adminId,
      fromStatus: old.status,
      toStatus: to,
      fromDose: old.doseGiven,
      toDose: dose,
      reason: why,
      amendedById: user?.uid,
      amendedByName: user?.name,
      amendedAt: DateTime.now(),
    ));
    final amended = MedicationAdministrationRecord.fromMap({
      ...old.copyWith(
        status: to,
        isAmended: true,
        amendedById: user?.uid,
        amendmentReason: why,
        amendedAt: DateTime.now(),
      ).toMap(),
      'doseGiven': dose,
    }, docId: old.id);
    _medicationAdministrations[idx] = amended;
    _syncFluidPosting(amended);
    // As medication_administration_stock: what the dose took goes back, and
    // the corrected dose takes its own. A dose charted before doses took
    // their own stock is left as it is.
    if (_doseStock.containsKey(old.id)) {
      _putDoseStockBack(old);
      _takeDoseStock(amended);
    } else if (!old.status.countsAsAdministered) {
      _takeDoseStock(amended);
    }
    final occIdx = old.doseOccurrenceId == null
        ? -1
        : _doseOccurrences.indexWhere((o) => o.id == old.doseOccurrenceId);
    if (occIdx != -1) {
      _doseOccurrences[occIdx] = _doseOccurrences[occIdx].copyWith(
        status: switch (to) {
          AdministrationStatus.given || AdministrationStatus.delayed => DoseOccurrenceStatus.administered,
          AdministrationStatus.held => DoseOccurrenceStatus.held,
          AdministrationStatus.refused => DoseOccurrenceStatus.refused,
          AdministrationStatus.enteredInError => DoseOccurrenceStatus.scheduled,
          _ => DoseOccurrenceStatus.notGiven,
        },
      );
    }
  }

  @override
  Future<void> recordPrnReassessment(String adminId, String reassessment) async {
    await Future.delayed(const Duration(milliseconds: 80));
    final text = reassessment.trim();
    if (text.isEmpty) throw StateError('Say how the patient is after the dose.');
    final i = _medicationAdministrations.indexWhere((m) => m.id == adminId);
    if (i == -1) throw StateError('That dose record no longer exists.');
    final m = _medicationAdministrations[i];
    if (m.reassessDueAt == null) throw StateError('That dose is not one that is reassessed.');
    if (m.reassessedAt != null) throw StateError('That dose has been reassessed already.');
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    _medicationAdministrations[i] = MedicationAdministrationRecord.fromMap({
      ...m.toMap(),
      'reassessedAt': DateTime.now().toUtc().toIso8601String(),
      'reassessment': text,
      'reassessedByName': user?.name,
    }, docId: m.id);
  }

  @override
  Future<List<DoseAmendment>> getDoseAmendments(String adminId) async =>
      _doseAmendments.where((a) => a.administrationId == adminId).toList()
        ..sort((a, b) => a.amendedAt.compareTo(b.amendedAt));

  @override
  Future<String> logMedicationOrderAction(
    MedicationOrderActionLog actionLog,
  ) async {
    final id = actionLog.id.isEmpty
        ? 'act_${DateTime.now().millisecondsSinceEpoch}'
        : actionLog.id;
    final log = MedicationOrderActionLog(
      id: id,
      medicationOrderId: actionLog.medicationOrderId,
      medicationName: actionLog.medicationName,
      actionType: actionLog.actionType,
      performedById: actionLog.performedById,
      performedAt: actionLog.performedAt,
      reason: actionLog.reason,
      changes: actionLog.changes,
      notes: actionLog.notes,
      planId: actionLog.planId,
    );
    _medicationOrderActions.add(log);
    return id;
  }

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsStream(
    String medicationOrderId,
  ) {
    return _createMockStream(
      _medicationOrderActions,
      (list) =>
          list.where((a) => a.medicationOrderId == medicationOrderId).toList()
            ..sort((a, b) => b.performedAt.compareTo(a.performedAt)),
    );
  }

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForOrdersStream(
    List<String> medicationOrderIds,
  ) {
    final ids = medicationOrderIds.toSet();
    return _createMockStream(
      _medicationOrderActions,
      (list) => list.where((a) => ids.contains(a.medicationOrderId)).toList()
        ..sort((a, b) => b.performedAt.compareTo(a.performedAt)),
    );
  }

  @override
  Stream<List<MedicationOrderActionLog>> getMedicationOrderActionsForPlanStream(
    String planId,
  ) {
    return _createMockStream(
      _medicationOrderActions,
      (list) =>
          list.where((a) => a.planId == planId).toList()
            ..sort((a, b) => b.performedAt.compareTo(a.performedAt)),
    );
  }

  @override
  Stream<List<MedicationOrder>> getMedicationOrdersForEncountersStream(List<String> encounterIds) {
    final ids = encounterIds.toSet();
    return _createMockStream(_medicationOrders, (list) => list.where((m) => ids.contains(m.encounterId)).toList());
  }

  @override
  Stream<List<MedicationAdministrationRecord>> getMedicationAdministrationsForEncountersStream(
      List<String> encounterIds) {
    final ids = encounterIds.toSet();
    return _createMockStream(
        _medicationAdministrations, (list) => list.where((m) => ids.contains(m.encounterId)).toList());
  }

  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncountersStream(List<String> encounterIds) {
    final ids = encounterIds.toSet();
    return _createMockStream(_doseOccurrences, (list) => list.where((o) => ids.contains(o.encounterId)).toList());
  }

  @override
  Stream<List<DoseOccurrence>> getDoseOccurrencesForEncounterStream(
    String encounterId,
  ) {
    return _createMockStream(
      _doseOccurrences,
      (list) => list.where((o) => o.encounterId == encounterId).toList(),
    );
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
    return _createMockStream(
      _fluidRecords,
      (list) =>
          list.where((r) => r.encounterId == encounterId).toList()
            ..sort((a, b) => b.timestamp.compareTo(a.timestamp)),
    );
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

  // ===========================================================================
  // Duty Roster (Mock)
  //
  // A working in-memory roster rather than a set of stubs: the validation and
  // template-expansion logic is the interesting part of this feature, and tests
  // exercising it should not need Postgres. Behaviours the database enforces
  // with constraints and triggers are reproduced here deliberately —
  // denormalised shift ids, the draft-vs-published audit rule, and the
  // duplicate-person refusal — so a test passing against the mock means the
  // same thing as one passing against Supabase.
  // ===========================================================================

  final RxList<Department> _departments = <Department>[].obs;
  final RxList<ShiftType> _shiftTypes = <ShiftType>[].obs;
  final RxList<DutyRole> _dutyRoles = <DutyRole>[].obs;
  final RxList<DepartmentRole> _departmentRoles = <DepartmentRole>[].obs;
  final RxList<DutyShift> _shifts = <DutyShift>[].obs;
  final RxList<ShiftDepartment> _shiftDepartments = <ShiftDepartment>[].obs;
  final RxList<ShiftAssignment> _shiftAssignments = <ShiftAssignment>[].obs;
  final List<ShiftAssignmentHistoryEntry> _assignmentHistory = [];

  int _rosterSeq = 0;
  String _rosterId(String prefix) => '${prefix}_${++_rosterSeq}';

  /// Emits the current value, then every subsequent change.
  ///
  /// `RxList.stream` fires only on mutation, so a subscriber that arrives after
  /// the data does would hang. Supabase's `.stream()` opens with a snapshot;
  /// this keeps the mock honest about that, and is what lets a caller `await`
  /// the first value.
  Stream<R> _seeded<T, R>(RxList<T> source, R Function(List<T>) project) async* {
    yield project(source);
    yield* source.stream.map(project);
  }

  @override
  Stream<List<Department>> getDepartmentsStream() => _seeded(
        _departments,
        (list) => list.toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
      );

  @override
  Future<String> addDepartment(Department department) async {
    final id = _rosterId('dept');
    _departments.add(department.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateDepartment(Department department) async {
    final i = _departments.indexWhere((d) => d.id == department.id);
    if (i != -1) _departments[i] = department;
  }

  @override
  Future<void> archiveDepartment(String departmentId, {String? reason}) async {
    final i = _departments.indexWhere((d) => d.id == departmentId);
    if (i != -1) _departments[i] = _departments[i].copyWith(isActive: false);
  }

  @override
  Stream<List<ShiftType>> getShiftTypesStream() => _seeded(
        _shiftTypes,
        (list) => list.toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
      );

  @override
  Stream<List<DutyRole>> getDutyRolesStream() => _seeded(
        _dutyRoles,
        (list) => list.toList()..sort((a, b) => a.name.compareTo(b.name)),
      );

  @override
  Future<String> addDutyRole(DutyRole role) async {
    final id = _rosterId('duty_role');
    _dutyRoles.add(role.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateDutyRole(DutyRole role) async {
    final i = _dutyRoles.indexWhere((r) => r.id == role.id);
    if (i != -1) _dutyRoles[i] = role;
  }

  @override
  Future<void> archiveDutyRole(String dutyRoleId, {String? reason}) async {
    final i = _dutyRoles.indexWhere((r) => r.id == dutyRoleId);
    if (i != -1) _dutyRoles[i] = _dutyRoles[i].copyWith(isActive: false);
  }

  @override
  Stream<List<DepartmentRole>> getDepartmentRolesStream() => _seeded(
        _departmentRoles,
        (list) => list.toList()
          ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
      );

  @override
  Future<String> addDepartmentRole(DepartmentRole template) async {
    final id = _rosterId('dept_role');
    _departmentRoles.add(template.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateDepartmentRole(DepartmentRole template) async {
    final i = _departmentRoles.indexWhere((t) => t.id == template.id);
    if (i != -1) _departmentRoles[i] = template;
  }

  @override
  Future<void> deleteDepartmentRole(String id) async {
    _departmentRoles.removeWhere((t) => t.id == id);
  }

  @override
  Stream<List<DutyShift>> getShiftsStream({DateTime? from, DateTime? to}) {
    return _seeded(_shifts, (list) {
      final filtered = list.where((s) {
        if (from != null && s.shiftDate.isBefore(_dayStart(from))) return false;
        if (to != null && s.shiftDate.isAfter(_dayEnd(to))) return false;
        return true;
      }).toList();
      filtered.sort((a, b) => b.startsAt.compareTo(a.startsAt));
      return filtered;
    });
  }

  static DateTime _dayStart(DateTime d) => DateTime(d.year, d.month, d.day);
  static DateTime _dayEnd(DateTime d) =>
      DateTime(d.year, d.month, d.day, 23, 59, 59);

  @override
  Future<DutyShift?> getShift(String shiftId) async {
    final i = _shifts.indexWhere((s) => s.id == shiftId);
    return i == -1 ? null : _shifts[i];
  }

  @override
  Future<String> addShift(DutyShift shift) async {
    final id = _rosterId('shift');
    _shifts.add(shift.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateShift(DutyShift shift) async {
    final i = _shifts.indexWhere((s) => s.id == shift.id);
    if (i != -1) _shifts[i] = shift;
  }

  @override
  Future<void> deleteShift(String shiftId) async {
    final departmentIds = _shiftDepartments
        .where((sd) => sd.shiftId == shiftId)
        .map((sd) => sd.id)
        .toSet();
    _shiftAssignments
        .removeWhere((a) => departmentIds.contains(a.shiftDepartmentId));
    _shiftDepartments.removeWhere((sd) => sd.shiftId == shiftId);
    _shifts.removeWhere((s) => s.id == shiftId);
  }

  @override
  Future<void> setShiftStatus(String shiftId, ShiftStatus status) async {
    final i = _shifts.indexWhere((s) => s.id == shiftId);
    if (i == -1) return;
    final shift = _shifts[i];
    _shifts[i] = shift.copyWith(
      status: status,
      publishedAt: status == ShiftStatus.published
          ? (shift.publishedAt ?? DateTime.now())
          : shift.publishedAt,
    );
  }

  @override
  Stream<List<ShiftDepartment>> getShiftDepartmentsStream(String shiftId) {
    return _seeded(
      _shiftDepartments,
      (list) => list.where((sd) => sd.shiftId == shiftId).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
    );
  }

  @override
  Future<String> addShiftDepartment(ShiftDepartment shiftDepartment) async {
    final duplicate = _shiftDepartments.any((sd) =>
        sd.shiftId == shiftDepartment.shiftId &&
        sd.departmentId == shiftDepartment.departmentId);
    if (duplicate) {
      throw StateError('That department is already on this shift.');
    }
    final id = _rosterId('shift_dept');
    _shiftDepartments.add(shiftDepartment.copyWith(id: id));
    return id;
  }

  @override
  Future<void> updateShiftDepartment(ShiftDepartment shiftDepartment) async {
    final i = _shiftDepartments.indexWhere((sd) => sd.id == shiftDepartment.id);
    if (i != -1) _shiftDepartments[i] = shiftDepartment;
  }

  @override
  Future<void> removeShiftDepartment(String shiftDepartmentId) async {
    _shiftAssignments
        .removeWhere((a) => a.shiftDepartmentId == shiftDepartmentId);
    _shiftDepartments.removeWhere((sd) => sd.id == shiftDepartmentId);
  }

  @override
  Stream<List<ShiftAssignment>> getShiftAssignmentsStream(String shiftId) {
    return _seeded(
      _shiftAssignments,
      (list) => list.where((a) => a.shiftId == shiftId).toList()
        ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder)),
    );
  }

  @override
  Future<String> addShiftAssignment(ShiftAssignment assignment) async {
    final stored = _prepareAssignment(assignment);
    _guardDuplicateStaff(stored);
    _shiftAssignments.add(stored);
    _recordAssignmentChange(
      assignment: stored,
      action: 'assigned',
      previousStaffId: null,
      newStaffId: stored.staffId,
      reason: assignment.changeReason,
    );
    return stored.id;
  }

  @override
  Future<void> addShiftAssignments(List<ShiftAssignment> assignments) async {
    for (final assignment in assignments) {
      await addShiftAssignment(assignment);
    }
  }

  @override
  Future<void> updateShiftAssignment(
    ShiftAssignment assignment, {
    String? changeReason,
  }) async {
    final i = _shiftAssignments.indexWhere((a) => a.id == assignment.id);
    if (i == -1) return;
    final previous = _shiftAssignments[i];
    final stored = _prepareAssignment(assignment);
    if (stored.staffId != previous.staffId) _guardDuplicateStaff(stored);
    _shiftAssignments[i] = stored;

    if (stored.staffId != previous.staffId) {
      _recordAssignmentChange(
        assignment: stored,
        action: stored.staffId == null
            ? 'cleared'
            : (previous.staffId == null ? 'assigned' : 'reassigned'),
        previousStaffId: previous.staffId,
        newStaffId: stored.staffId,
        reason: changeReason,
      );
    }
  }

  @override
  Future<void> deleteShiftAssignment(String assignmentId, {String? reason}) async {
    final i = _shiftAssignments.indexWhere((a) => a.id == assignmentId);
    if (i == -1) return;
    final removed = _shiftAssignments.removeAt(i);
    _recordAssignmentChange(
      assignment: removed,
      action: 'removed',
      previousStaffId: removed.staffId,
      newStaffId: null,
      reason: reason,
    );
  }

  /// Assigns an id where missing and fills the denormalised shift id, matching
  /// what the database trigger does on write.
  ShiftAssignment _prepareAssignment(ShiftAssignment assignment) {
    final parent = _shiftDepartments
        .firstWhereOrNull((sd) => sd.id == assignment.shiftDepartmentId);
    return assignment.copyWith(
      id: assignment.id.isEmpty ? _rosterId('assignment') : assignment.id,
      shiftId: parent?.shiftId,
    );
  }

  /// Mirrors the partial unique index: one person may not hold the same duty
  /// role twice in the same department on the same shift.
  void _guardDuplicateStaff(ShiftAssignment assignment) {
    if (!assignment.isFilled) return;
    final clash = _shiftAssignments.any((a) =>
        a.id != assignment.id &&
        a.shiftDepartmentId == assignment.shiftDepartmentId &&
        a.dutyRoleId == assignment.dutyRoleId &&
        a.staffId == assignment.staffId);
    if (clash) {
      throw StateError(
          'That staff member already holds this duty role in this department.');
    }
  }

  /// Draft rosters are not audited — the same rule the database trigger applies.
  void _recordAssignmentChange({
    required ShiftAssignment assignment,
    required String action,
    String? previousStaffId,
    String? newStaffId,
    String? reason,
  }) {
    if (previousStaffId == null && newStaffId == null) return;
    final shift = _shifts.firstWhereOrNull((s) => s.id == assignment.shiftId);
    if (shift == null || !shift.status.isAudited) return;
    final parent = _shiftDepartments
        .firstWhereOrNull((sd) => sd.id == assignment.shiftDepartmentId);
    _assignmentHistory.add(ShiftAssignmentHistoryEntry(
      id: _rosterId('assignment_history'),
      assignmentId: assignment.id,
      shiftId: assignment.shiftId,
      departmentId: parent?.departmentId,
      dutyRoleId: assignment.dutyRoleId,
      action: action,
      previousStaffId: previousStaffId,
      newStaffId: newStaffId,
      reason: (reason == null || reason.trim().isEmpty) ? null : reason.trim(),
      changedAt: DateTime.now(),
    ));
  }

  @override
  Stream<List<ShiftAssignment>> getAssignmentsForStaffStream(
    String staffId, {
    DateTime? from,
    DateTime? to,
  }) {
    return _seeded(
      _shiftAssignments,
      (list) => list.where((a) => a.staffId == staffId).toList(),
    );
  }

  @override
  Future<List<StaffConflict>> findStaffConflicts({
    required String staffId,
    required DateTime startsAt,
    required DateTime endsAt,
    String? excludeShiftId,
  }) async {
    final conflicts = <StaffConflict>[];
    for (final assignment in _shiftAssignments) {
      if (assignment.staffId != staffId) continue;
      final shift = _shifts.firstWhereOrNull((s) => s.id == assignment.shiftId);
      if (shift == null) continue;
      if (shift.status == ShiftStatus.cancelled) continue;
      if (excludeShiftId != null && shift.id == excludeShiftId) continue;
      if (!shift.overlapsWindow(startsAt, endsAt)) continue;

      final parent = _shiftDepartments
          .firstWhereOrNull((sd) => sd.id == assignment.shiftDepartmentId);
      final department =
          _departments.firstWhereOrNull((d) => d.id == parent?.departmentId);
      final role =
          _dutyRoles.firstWhereOrNull((r) => r.id == assignment.dutyRoleId);
      conflicts.add(StaffConflict(
        staffId: staffId,
        shiftId: shift.id,
        startsAt: shift.startsAt,
        endsAt: shift.endsAt,
        departmentId: department?.id,
        departmentName: department?.name ?? 'another department',
        dutyRoleName: role?.name ?? 'a duty role',
      ));
    }
    return conflicts;
  }

  @override
  Future<List<UserProfile>> getEligibleStaff(String dutyRoleId) async {
    // The mock has no staff directory of its own; callers in tests filter the
    // profiles they injected. Returning empty rather than throwing keeps a
    // widget test that never opens a staff picker working.
    return const [];
  }

  @override
  Future<List<ShiftAssignmentHistoryEntry>> getAssignmentHistory({
    String? shiftId,
    String? assignmentId,
    int limit = 200,
  }) async {
    final matches = _assignmentHistory.where((h) {
      if (shiftId != null && h.shiftId != shiftId) return false;
      if (assignmentId != null && h.assignmentId != assignmentId) return false;
      return true;
    }).toList()
      ..sort((a, b) => b.changedAt.compareTo(a.changedAt));
    return matches.take(limit).toList();
  }

  // Test seams: the mock has no migration to seed it from.
  void seedRosterConfiguration({
    List<Department> departments = const [],
    List<DutyRole> dutyRoles = const [],
    List<DepartmentRole> templates = const [],
    List<ShiftType> shiftTypes = const [],
  }) {
    _departments.addAll(departments);
    _dutyRoles.addAll(dutyRoles);
    _departmentRoles.addAll(templates);
    _shiftTypes.addAll(shiftTypes);
  }

  final RxList<MciIncident> _mciIncidents = <MciIncident>[].obs;

  @override
  Stream<MciIncident?> getLiveMciIncidentStream() {
    late final StreamController<MciIncident?> controller;
    StreamSubscription? sub;
    controller = StreamController<MciIncident?>.broadcast(
      onListen: () {
        controller.add(_mciIncidents.firstWhereOrNull((i) => i.isLive));
        sub = _mciIncidents.listen((_) {
          if (!controller.isClosed) {
            controller.add(_mciIncidents.firstWhereOrNull((i) => i.isLive));
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<MciIncident>> getAllMciIncidentsStream() {
    late final StreamController<List<MciIncident>> controller;
    StreamSubscription? sub;
    controller = StreamController<List<MciIncident>>.broadcast(
      onListen: () {
        controller.add(List<MciIncident>.from(_mciIncidents)
          ..sort((a, b) => b.declaredAt.compareTo(a.declaredAt)));
        sub = _mciIncidents.listen((_) {
          if (!controller.isClosed) {
            controller.add(List<MciIncident>.from(_mciIncidents)
              ..sort((a, b) => b.declaredAt.compareTo(a.declaredAt)));
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Stream<List<ClinicalService>> getIncidentEncountersStream(String incidentId) {
    late final StreamController<List<ClinicalService>> controller;
    StreamSubscription? sub;
    controller = StreamController<List<ClinicalService>>.broadcast(
      onListen: () {
        controller.add(
            _encounters.where((e) => e.mciIncidentId == incidentId).toList());
        sub = _encounters.listen((_) {
          if (!controller.isClosed) {
            controller.add(_encounters
                .where((e) => e.mciIncidentId == incidentId)
                .toList());
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );
    return controller.stream;
  }

  final RxList<MciEvent> _mciEvents = <MciEvent>[].obs;

  @override
  Stream<List<MciEvent>> getMciEventsStream(String mciIncidentId) {
    late final StreamController<List<MciEvent>> controller;
    StreamSubscription? sub;
    controller = StreamController<List<MciEvent>>.broadcast(
      onListen: () {
        controller.add(_mciEvents
            .where((e) => e.mciIncidentId == mciIncidentId)
            .toList());
        sub = _mciEvents.listen((_) {
          if (!controller.isClosed) {
            controller.add(_mciEvents
                .where((e) => e.mciIncidentId == mciIncidentId)
                .toList());
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<String> addMciEvent({
    required String name,
    String incidentType = 'other',
    String? notes,
  }) async {
    final live = _mciIncidents.where((i) => i.isLive).toList()
      ..sort((a, b) => b.declaredAt.compareTo(a.declaredAt));
    if (live.isEmpty) {
      throw Exception('No live MCI to add an incident to');
    }
    final id = 'evt_${DateTime.now().millisecondsSinceEpoch}';
    _mciEvents.add(MciEvent(
      id: id,
      mciIncidentId: live.first.id,
      name: name,
      incidentType: MciIncidentType.fromString(incidentType),
      notes: notes,
      declaredAt: DateTime.now(),
      declaredBy: 'Mock User',
    ));
    return id;
  }

  @override
  Future<String> declareMciIncident({
    required String name,
    String incidentType = 'other',
    String? notes,
    String? tagPrefix,
    List<Map<String, dynamic>>? events,
  }) async {
    final id = 'mci_${DateTime.now().millisecondsSinceEpoch}';
    final now = DateTime.now();
    String effectivePrefix = tagPrefix?.trim() ?? '';
    if (effectivePrefix.isEmpty) {
      final todayCount = _mciIncidents
              .where((i) =>
                  i.declaredAt.year == now.year &&
                  i.declaredAt.month == now.month &&
                  i.declaredAt.day == now.day)
              .length +
          1;
      final monthStr = [
        'JAN',
        'FEB',
        'MAR',
        'APR',
        'MAY',
        'JUN',
        'JUL',
        'AUG',
        'SEP',
        'OCT',
        'NOV',
        'DEC'
      ][now.month - 1];
      effectivePrefix =
          'MCI-${now.day.toString().padLeft(2, '0')}$monthStr-${todayCount.toString().padLeft(2, '0')}-';
    } else if (!effectivePrefix.endsWith('-')) {
      effectivePrefix = '$effectivePrefix-';
    }

    if (events != null && events.isNotEmpty) {
      for (final e in events) {
        _mciEvents.add(MciEvent(
          id: 'ev_${DateTime.now().microsecondsSinceEpoch}_${_mciEvents.length}',
          mciIncidentId: id,
          name: (e['name'] as String?)?.trim().isNotEmpty == true
              ? e['name'] as String
              : name,
          incidentType: MciIncidentType.fromString(
              e['incident_type'] ?? e['incidentType'] ?? incidentType),
          notes: e['notes'],
          declaredAt: now,
          declaredBy: 'Staff',
        ));
      }
    } else {
      _mciEvents.add(MciEvent(
        id: 'ev_${DateTime.now().microsecondsSinceEpoch}',
        mciIncidentId: id,
        name: name,
        incidentType: MciIncidentType.fromString(incidentType),
        notes: notes,
        declaredAt: now,
        declaredBy: 'Staff',
      ));
    }

    final incident = MciIncident(
      id: id,
      name: name,
      incidentType: MciIncidentType.fromString(incidentType),
      notes: notes,
      tagPrefix: effectivePrefix,
      casualtySeq: 0,
      declaredAt: now,
      declaredBy: 'Staff',
    );
    _mciIncidents.add(incident);
    _mciEvents.refresh();

    return id;
  }

  @override
  Future<void> standDownMciIncident(String incidentId) async {
    final idx = _mciIncidents.indexWhere((i) => i.id == incidentId);
    if (idx >= 0) {
      _mciIncidents[idx] = _mciIncidents[idx].copyWith(
        stoodDownAt: DateTime.now(),
        stoodDownById: 'usr_current',
      );
      _mciIncidents.refresh();
    }
  }

  @override
  Future<MciIntakeResult> rapidIntake(MciIntakeDraft draft) async {
    final now = DateTime.now();
    final effectiveAge = draft.effectiveAge;

    String tag = draft.tag?.trim() ?? '';
    if (tag.isEmpty) {
      final incident = _mciIncidents.firstWhereOrNull((i) => i.isLive);
      if (incident != null) {
        final nextSeq = incident.casualtySeq + 1;
        final idx = _mciIncidents.indexWhere((i) => i.id == incident.id);
        if (idx >= 0) {
          _mciIncidents[idx] = incident.copyWith(casualtySeq: nextSeq);
        }
        tag = '${incident.tagPrefix}${nextSeq.toString().padLeft(3, '0')}';
      }
    }

    final encId = 'enc_${DateTime.now().millisecondsSinceEpoch}';
    final incidentId = draft.incidentId ?? _mciIncidents.firstWhereOrNull((i) => i.isLive)?.id;
    final scanned = (draft.tag ?? '').replaceAll(RegExp(r'[\s-]'), '');
    final reserved = _tagStock.containsKey(scanned) ? _claimMockTag(scanned) : null;
    if (reserved != null) tag = reserved;
    final patient = _addUnidentifiedPatient(
      gender: draft.gender,
      ageYears: effectiveAge,
      description: draft.unidentifiedLabel,
      mciIncidentId: incidentId,
      mrn: reserved,
    );
    if (reserved != null) _assignMockTag(reserved, patient.id);
    final patId = patient.id;
    // No live MCI and no typed tag: the alias stands in for the tag.
    if (tag.isEmpty) tag = patient.name.toUpperCase();

    final currentUserId = Get.isRegistered<AuthService>()
        ? Get.find<AuthService>().currentUser?.uid
        : null;

    final encounter = ClinicalService(
      id: encId,
      patientId: patId,
      type: ServiceType.er,
      timestamp: now,
      triageLevel: draft.triageLevel,
      mciIncidentId: incidentId,
      casualtyTag: tag,
      referralSource: draft.chiefComplaint,
      anatomicalInjuries: draft.injuries,
      createdBy: currentUserId ?? 'Triage Staff',
    );
    _encounters.add(encounter);

    if (draft.systolic != null || draft.heartRate != null || draft.respiratoryRate != null || draft.spo2 != null) {
      final vit = VitalEntry(
        id: 'vit_${DateTime.now().millisecondsSinceEpoch}',
        patientId: patId,
        encounterId: encId,
        timestamp: now,
        bloodPressure: draft.systolic != null && draft.diastolic != null ? '${draft.systolic}/${draft.diastolic}' : null,
        heartRate: draft.heartRate,
        respiratoryRate: draft.respiratoryRate,
        spo2: draft.spo2,
        consciousLevel: draft.consciousLevel,
        takenBy: 'Triage Staff',
        createdBy: currentUserId ?? 'Triage Staff',
      );
      _vitals.add(vit);
    }

    return MciIntakeResult(
      patientId: patId,
      encounterId: encId,
      casualtyTag: tag,
      alias: patient.name.toUpperCase(),
    );
  }

  int _aliasSeq = 0;

  /// Mirrors register_unidentified_patient: the next alias, never reused,
  /// is the name ("Unknown 0154").
  Patient _addUnidentifiedPatient({
    required Gender gender,
    required int ageYears,
    String? description,
    String? mciIncidentId,
    String? mrn,
  }) {
    final now = DateTime.now();
    final n = ++_aliasSeq;
    final desc = description?.trim() ?? '';
    final patient = Patient(
      id: 'pat_${now.microsecondsSinceEpoch}',
      mrn: mrn,
      name: 'Unknown ${n.toString().padLeft(4, '0')}',
      dateOfBirth: DateTime(now.year - ageYears, 1, 1),
      nationalId: '',
      gender: gender,
      phoneNumbers: const [],
      createdAt: now,
      updatedAt: now,
      isUnidentified: true,
      dobIsEstimated: true,
      unidentifiedLabel: desc.isEmpty ? null : desc,
      createdViaRapidIntake: true,
      mciIncidentId: mciIncidentId,
      createdBy: Get.isRegistered<AuthService>()
          ? Get.find<AuthService>().currentUser?.uid
          : null,
    );
    _patients.add(patient);
    _refreshCandidates(patient.id);
    return _patients.firstWhere((p) => p.id == patient.id);
  }

  @override
  Future<Patient> registerUnidentifiedPatient({
    required Gender gender,
    required int ageYears,
    String? description,
    String? reservedMrn,
  }) async {
    final tag = _claimMockTag(reservedMrn);
    final patient = _addUnidentifiedPatient(
      gender: gender,
      ageYears: ageYears,
      description: description,
      mrn: tag,
    );
    if (tag != null) _assignMockTag(tag, patient.id);
    return patient;
  }

  final List<MciTagBatch> _tagBatches = [];
  final Map<String, ({String batchId, String status, String? patientId})> _tagStock = {};
  int _tagSerial = 9000000;

  String _nextMockMrn() {
    while (true) {
      final serial = '${++_tagSerial}';
      final check = MedicalRecordNumber.checkDigit(serial);
      if (check != null) return '$serial$check';
    }
  }

  // Mirrors register_unidentified_patient's check of a reserved MRN.
  String? _claimMockTag(String? reserved) {
    final mrn = reserved?.replaceAll(RegExp(r'[\s-]'), '') ?? '';
    if (mrn.isEmpty) return null;
    final tag = _tagStock[mrn];
    if (tag == null) throw StateError('Tag $mrn is not a pre-made tag of this hospital');
    if (tag.status == 'assigned') {
      final who = _patients.firstWhereOrNull((p) => p.id == tag.patientId)?.name ?? 'another patient';
      throw StateError('Tag $mrn is already on $who');
    }
    if (tag.status != 'available') throw StateError('Tag $mrn was ${tag.status}; use another');
    return mrn;
  }

  void _assignMockTag(String mrn, String patientId) {
    final tag = _tagStock[mrn]!;
    _tagStock[mrn] = (batchId: tag.batchId, status: 'assigned', patientId: patientId);
  }

  MciTagBatch _summary(MciTagBatch b) {
    final tags = _tagStock.values.where((t) => t.batchId == b.id);
    return MciTagBatch(
      id: b.id,
      label: b.label,
      tagCount: b.tagCount,
      createdByName: b.createdByName,
      createdAt: b.createdAt,
      available: tags.where((t) => t.status == 'available').length,
      assigned: tags.where((t) => t.status == 'assigned').length,
      cancelled: tags.where((t) => t.status == 'cancelled').length,
    );
  }

  @override
  Future<List<MciTagBatch>> getMciTagBatches() async =>
      [for (final b in _tagBatches.reversed) _summary(b)];

  @override
  Future<List<String>> getAvailableMciTags(String batchId) async => [
        for (final e in _tagStock.entries)
          if (e.value.batchId == batchId && e.value.status == 'available') e.key,
      ]..sort();

  @override
  Future<String> generateMciTagBatch({required int count, required String label}) async {
    if (count < 1 || count > 1000) throw StateError('A batch is 1 to 1000 tags, not $count');
    if (label.trim().isEmpty) throw StateError('Name the batch (where the tags will be kept)');
    final id = 'batch_${DateTime.now().microsecondsSinceEpoch}';
    _tagBatches.add(MciTagBatch(
      id: id,
      label: label.trim(),
      tagCount: count,
      createdByName: _mockActor?.name,
      createdAt: DateTime.now(),
    ));
    for (var i = 0; i < count; i++) {
      _tagStock[_nextMockMrn()] = (batchId: id, status: 'available', patientId: null);
    }
    return id;
  }

  @override
  Future<int> cancelMciTags(List<String> mrns, {required String reason}) async {
    if (reason.trim().isEmpty) throw StateError('Say why the tags are cancelled');
    final codes = mrns.map((m) => m.replaceAll(RegExp(r'[\s-]'), '')).toSet();
    if (codes.any((c) => _tagStock[c]?.status == 'assigned')) {
      throw StateError('A tag on a patient is not cancelled; print that patient a band instead');
    }
    var n = 0;
    for (final c in codes) {
      final t = _tagStock[c];
      if (t != null && t.status == 'available') {
        _tagStock[c] = (batchId: t.batchId, status: 'cancelled', patientId: null);
        n++;
      }
    }
    return n;
  }

  final List<PatientIdentityProposal> _identityProposals = [];

  UserProfile? get _mockActor =>
      Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;

  void _setPatient(Patient patient) {
    final i = _patients.indexWhere((p) => p.id == patient.id);
    if (i >= 0) _patients[i] = patient;
    _patients.refresh();
  }

  // Mirrors identity_refuse_known_national_id: that person has a record.
  void _refuseKnownNationalId(String patientId, String? nationalId) {
    final nid = nationalId?.trim().toUpperCase() ?? '';
    if (nid.isEmpty) return;
    final owner = _patients.firstWhereOrNull(
      (p) => p.id != patientId && !p.isMerged && p.nationalId.trim().toUpperCase() == nid,
    );
    if (owner != null) {
      throw StateError(
        'National ID ${nationalId!.trim()} belongs to ${owner.mrnLabel} (${owner.name}). '
        'This person already has a record: merge into it instead.',
      );
    }
  }

  @override
  Future<PatientIdentityProposal?> getPendingIdentityProposal(String patientId) async =>
      _identityProposals.firstWhereOrNull((p) => p.patientId == patientId && p.isPending);

  final List<IdentityCandidate> _identityCandidates = [];

  // Mirrors refresh_identity_candidates (20261228200000).
  int _refreshCandidates(String patientId) {
    final p = _patients.firstWhereOrNull((x) => x.id == patientId);
    if (p == null || p.isMerged || !p.isUnidentified) {
      for (var i = 0; i < _identityCandidates.length; i++) {
        final c = _identityCandidates[i];
        if (c.isOpen && (c.unknownPatientId == patientId || c.candidatePatientId == patientId) &&
            (p == null || p.isMerged || !c.isDuplicate)) {
          _identityCandidates[i] = c.copyWith(status: 'closed');
        }
      }
      return 0;
    }
    bool paired(String other) => _identityCandidates.any((c) =>
        {c.unknownPatientId, c.candidatePatientId}.containsAll({patientId, other}));
    var found = 0;
    for (final o in _patients) {
      if (o.id == p.id || !o.isUnidentified || o.isMerged || paired(o.id)) continue;
      final sexOk = o.gender == p.gender || o.gender == Gender.other || p.gender == Gender.other;
      final years = (o.dateOfBirth.year - p.dateOfBirth.year).abs();
      final hours = o.createdAt.difference(p.createdAt).inMinutes.abs() / 60;
      if (!sexOk || years > 5 || hours > 6 || o.mciIncidentId != p.mciIncidentId) continue;
      _identityCandidates.add(IdentityCandidate(
        id: 'idc_${DateTime.now().microsecondsSinceEpoch}_${o.id}',
        unknownPatientId: p.id,
        candidatePatientId: o.id,
        kind: 'duplicate_unknown',
        score: (o.gender == p.gender ? 2 : 1) + 5 - years,
        reasons: [
          o.gender == p.gender ? 'same sex' : 'sex not known on one',
          'estimated ages $years years apart',
        ],
      ));
      found++;
    }
    final proposal = _identityProposals
        .where((x) =>
            x.patientId == p.id &&
            (x.status == IdentityProposalStatus.pending || x.status == IdentityProposalStatus.rejected))
        .lastOrNull;
    if (proposal != null) {
      final words = proposal.name.toLowerCase().split(RegExp(r'\s+'));
      for (final k in _patients) {
        if (k.id == p.id || k.isUnidentified || k.isMerged || paired(k.id)) continue;
        final sameNid = (proposal.nationalId ?? '').isNotEmpty &&
            k.nationalId.trim().toUpperCase() == proposal.nationalId!.trim().toUpperCase();
        final name = k.name.toLowerCase();
        final sameName = words.first.length >= 2 &&
            name.contains(words.first) &&
            name.contains(words.last) &&
            (k.dateOfBirth.year - proposal.dateOfBirth.year).abs() <= 2;
        if (!sameNid && !sameName) continue;
        _identityCandidates.add(IdentityCandidate(
          id: 'idc_${DateTime.now().microsecondsSinceEpoch}_${k.id}',
          unknownPatientId: p.id,
          candidatePatientId: k.id,
          kind: 'existing_record',
          score: sameNid ? 10 : 5,
          reasons: [if (sameNid) 'same national ID', if (sameName) 'name ${proposal.name} and born ${k.dateOfBirth.year}'],
        ));
        found++;
      }
    }
    _setCandidateStatus(p.id);
    for (final c in _identityCandidates.where((c) => c.isDuplicate)) {
      if (c.unknownPatientId == p.id) _setCandidateStatus(c.candidatePatientId);
      if (c.candidatePatientId == p.id) _setCandidateStatus(c.unknownPatientId);
    }
    return found;
  }

  void _setCandidateStatus(String patientId) {
    final p = _patients.firstWhereOrNull((x) => x.id == patientId);
    if (p == null || !p.isUnidentified || p.isMerged) return;
    if (p.identityStatus != null &&
        p.identityStatus != PatientIdentityStatus.unidentified &&
        p.identityStatus != PatientIdentityStatus.suspected) {
      return;
    }
    final open = _identityCandidates.any((c) =>
        c.isOpen && (c.unknownPatientId == patientId || c.candidatePatientId == patientId));
    _setPatient(p.copyWith(
      identityStatus: open ? PatientIdentityStatus.suspected : PatientIdentityStatus.unidentified,
      updatedAt: DateTime.now(),
    ));
  }

  @override
  Future<List<IdentityCandidate>> getIdentityCandidates(String patientId) async => [
        for (final c in _identityCandidates)
          if (c.isOpen && (c.unknownPatientId == patientId || c.candidatePatientId == patientId)) c,
      ];

  @override
  Future<int> findIdentityCandidates(String patientId) async => _refreshCandidates(patientId);

  @override
  Future<void> dismissIdentityCandidate(String candidateId, {required String note}) async {
    if (note.trim().isEmpty) throw StateError('Say why these are not the same person');
    final i = _identityCandidates.indexWhere((c) => c.id == candidateId);
    if (i < 0) throw StateError('Match $candidateId not found');
    final c = _identityCandidates[i];
    if (!c.isOpen) throw StateError('This match was already ${c.status}');
    _identityCandidates[i] = c.copyWith(status: 'dismissed');
    _setCandidateStatus(c.unknownPatientId);
    _setCandidateStatus(c.candidatePatientId);
  }

  @override
  Future<List<PatientCodeMatch>> findPatientsByCode(String code) async {
    final raw = code.trim().toUpperCase();
    if (raw.isEmpty) return const [];
    final digits = code.replaceAll(RegExp(r'[\s-]'), '');
    final alias = RegExp(r'^UNKNOWN[\s-]*0*(\d+)$').firstMatch(raw)?.group(1);
    final found = <String, PatientCodeMatch>{};
    String open(Patient p) => p.isMerged ? (p.mergedIntoId ?? p.id) : p.id;
    for (final p in _patients) {
      if (p.mrn != null && p.mrn == digits) {
        found.putIfAbsent(open(p), () => PatientCodeMatch(
            patientId: open(p), matchedBy: p.isMerged ? 'retired_mrn' : 'mrn', value: p.mrn!));
      }
      final name = p.name.toUpperCase();
      final isAlias = name.startsWith('UNKNOWN ') &&
          (name == raw || (alias != null && name == 'UNKNOWN ${alias.padLeft(4, '0')}'));
      if (isAlias) {
        found.putIfAbsent(open(p), () => PatientCodeMatch(patientId: open(p), matchedBy: 'alias', value: name));
      }
    }
    for (final e in _encounters) {
      if ((e.casualtyTag ?? '').trim().toUpperCase() == raw) {
        found.putIfAbsent(e.patientId, () => PatientCodeMatch(patientId: e.patientId, matchedBy: 'casualty_tag', value: e.casualtyTag!));
      }
    }
    return found.values
        .where((m) => _patients.any((p) => p.id == m.patientId && !p.isMerged))
        .toList();
  }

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
  }) async {
    final patient = _patients.firstWhereOrNull((p) => p.id == patientId);
    if (patient == null) throw StateError('Patient $patientId not found');
    if (patient.isMerged) throw StateError('This record was merged into another; identify the surviving record');
    if (!patient.isUnidentified) throw StateError('This patient is already identified');
    if (patient.identityStatus == PatientIdentityStatus.verificationPending) {
      throw StateError('An identity for this patient is already awaiting a second check');
    }
    if (name.trim().isEmpty) throw ArgumentError('A name is required');
    if (evidence.trim().isEmpty) throw ArgumentError('Say how this identity is known');
    _refuseKnownNationalId(patientId, nationalId);
    final actor = _mockActor;
    final nid = nationalId?.trim() ?? '';
    final proposal = PatientIdentityProposal(
      id: 'idp_${DateTime.now().microsecondsSinceEpoch}',
      patientId: patientId,
      name: name.trim(),
      dateOfBirth: dateOfBirth,
      dobIsEstimated: dobIsEstimated,
      gender: gender,
      nationalId: nid.isEmpty ? null : nid,
      phoneNumbers: [for (final n in phoneNumbers) if (n.trim().isNotEmpty) n.trim()],
      source: source,
      evidence: evidence.trim(),
      proposedBy: actor?.uid ?? 'mock_user_id',
      proposedByName: actor?.name ?? 'Staff',
      proposedAt: DateTime.now(),
    );
    _identityProposals.add(proposal);
    _refreshCandidates(patientId);
    _setPatient(_patients.firstWhere((p) => p.id == patientId).copyWith(
      identityStatus: PatientIdentityStatus.verificationPending,
      updatedAt: DateTime.now(),
    ));
    return proposal.id;
  }

  @override
  Future<void> confirmPatientIdentity(String proposalId, {String? note}) async {
    final i = _identityProposals.indexWhere((p) => p.id == proposalId);
    if (i < 0) throw StateError('Identity proposal $proposalId not found');
    final proposal = _identityProposals[i];
    if (!proposal.isPending) throw StateError('This identity was already ${proposal.status.name}');
    final actor = _mockActor;
    if (proposal.proposedBy == (actor?.uid ?? 'mock_user_id')) {
      throw StateError('An identity is confirmed by a second person, not by the one who entered it');
    }
    final patient = _patients.firstWhere((p) => p.id == proposal.patientId);
    if (patient.isMerged || !patient.isUnidentified) {
      throw StateError('This patient is no longer awaiting identification');
    }
    _refuseKnownNationalId(patient.id, proposal.nationalId);
    final now = DateTime.now();
    _setPatient(patient.copyWith(
      name: proposal.name,
      dateOfBirth: proposal.dateOfBirth,
      dobIsEstimated: proposal.dobIsEstimated,
      gender: proposal.gender,
      nationalId: proposal.nationalId ?? patient.nationalId,
      phoneNumbers: {...patient.phoneNumbers, ...proposal.phoneNumbers}.toList(),
      isUnidentified: false,
      identityStatus: PatientIdentityStatus.confirmed,
      identifiedAt: now,
      identifiedById: actor?.uid,
      createdViaRapidIntake: false,
      updatedAt: now,
    ));
    _identityProposals[i] = proposal.copyWith(
      status: IdentityProposalStatus.confirmed,
      decidedByName: actor?.name ?? 'Staff',
      decidedAt: now,
      decisionNote: note,
    );
  }

  @override
  Future<void> rejectPatientIdentity(String proposalId, {required String reason, bool disputed = false}) async {
    final i = _identityProposals.indexWhere((p) => p.id == proposalId);
    if (i < 0) throw StateError('Identity proposal $proposalId not found');
    final proposal = _identityProposals[i];
    if (!proposal.isPending) throw StateError('This identity was already ${proposal.status.name}');
    if (reason.trim().isEmpty) throw ArgumentError('A reason is required');
    final actor = _mockActor;
    final withdraw = proposal.proposedBy == (actor?.uid ?? 'mock_user_id');
    _identityProposals[i] = proposal.copyWith(
      status: withdraw ? IdentityProposalStatus.withdrawn : IdentityProposalStatus.rejected,
      decidedByName: actor?.name ?? 'Staff',
      decidedAt: DateTime.now(),
      decisionNote: reason.trim(),
    );
    final patient = _patients.firstWhereOrNull((p) => p.id == proposal.patientId);
    if (patient != null && patient.identityStatus == PatientIdentityStatus.verificationPending) {
      _setPatient(patient.copyWith(
        identityStatus: disputed ? PatientIdentityStatus.disputed : PatientIdentityStatus.unidentified,
        updatedAt: DateTime.now(),
      ));
    }
  }

  @override
  Stream<List<TriageEvent>> getTriageEventsStream(String encounterId) {
    late final StreamController<List<TriageEvent>> controller;
    StreamSubscription? sub;
    controller = StreamController<List<TriageEvent>>.broadcast(
      onListen: () {
        controller.add(_triageEvents
            .where((e) => e.encounterId == encounterId)
            .toList()
          ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt)));
        sub = _triageEvents.stream.listen((_) {
          if (!controller.isClosed) {
            controller.add(_triageEvents
                .where((e) => e.encounterId == encounterId)
                .toList()
              ..sort((a, b) => b.recordedAt.compareTo(a.recordedAt)));
          }
        });
      },
      onCancel: () {
        sub?.cancel();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> retriageEncounter({
    required String encounterId,
    required ErTriageLevel newLevel,
    String? reason,
  }) async {
    // As retriage_encounter (20261222200001).
    _requireCan('triage_patient', 'change triage');
    final encIdx = _encounters.indexWhere((e) => e.id == encounterId);
    if (encIdx != -1) {
      final enc = _encounters[encIdx];
      if (enc.type != ServiceType.er) throw StateError('Only an ER visit is triaged.');
      if (enc.isClosed) throw StateError('This visit is closed and is kept as it closed.');
    }
    final String patId;
    final String? incidentId;
    ErTriageLevel? prevLevel;

    if (encIdx != -1) {
      final old = _encounters[encIdx];
      prevLevel = old.triageLevel;
      patId = old.patientId;
      incidentId = old.mciIncidentId;
      _encounters[encIdx] = old.copyWith(
        triageLevel: newLevel,
        triagedAt: old.triagedAt ?? DateTime.now(),
      );
      _encounters.refresh();
    } else {
      patId = 'pat_unknown';
      incidentId = null;
    }

    final String resolvedAuthor;
    final String? resolvedUserId;
    if (Get.isRegistered<AuthService>()) {
      final user = Get.find<AuthService>().currentUser;
      resolvedAuthor = user?.displayName ?? user?.email ?? 'Staff';
      resolvedUserId = user?.uid;
    } else {
      resolvedAuthor = 'Staff';
      resolvedUserId = null;
    }

    _triageEvents.insert(
      0,
      TriageEvent(
        id: 'tev_${DateTime.now().millisecondsSinceEpoch}',
        encounterId: encounterId,
        patientId: patId,
        mciIncidentId: incidentId,
        level: newLevel,
        previousLevel: prevLevel,
        reason: reason,
        recordedAt: DateTime.now(),
        recordedById: resolvedUserId,
        recordedBy: resolvedAuthor,
      ),
    );
  }

  @override
  Future<Map<String, dynamic>> mergePatients({
    required String sourcePatientId,
    required String targetPatientId,
    required String reason,
  }) async {
    final sIdx = _patients.indexWhere((p) => p.id == sourcePatientId);
    final tIdx = _patients.indexWhere((p) => p.id == targetPatientId);
    if (sIdx == -1) throw StateError('Source patient $sourcePatientId not found');
    if (tIdx == -1) throw StateError('Target patient $targetPatientId not found');

    final source = _patients[sIdx];
    final target = _patients[tIdx];
    final mergeId = 'merge_${DateTime.now().microsecondsSinceEpoch}';
    // The ledger (20261228400000): what this merge moves, to put back.
    _mergeLedger[mergeId] = (
      merge: PatientMerge(
        id: mergeId,
        sourcePatientId: sourcePatientId,
        targetPatientId: targetPatientId,
        reason: reason.trim(),
        mergedAt: DateTime.now(),
      ),
      encounters: {for (final e in _encounters) if (e.patientId == sourcePatientId) e.id},
      vitals: {for (final v in _vitals) if (v.patientId == sourcePatientId) v.id},
      entries: {for (final c in _clinicalEntries) if (c.patientId == sourcePatientId) c.id},
    );
    // The rules merge_patients keeps (20261226300000).
    if (reason.trim().isEmpty) throw StateError('Say why these records are the same person');
    if (sourcePatientId == targetPatientId) throw StateError('Source patient and target patient must be distinct');
    if (source.isMerged) throw StateError('This record was already merged into another');
    if (target.isMerged) throw StateError('That record has itself been merged; merge into the surviving record instead');
    if (!source.isUnidentified && target.isUnidentified) {
      throw StateError('Merge the unidentified record into the identified one, not the other way round');
    }
    for (var i = 0; i < _identityProposals.length; i++) {
      final p = _identityProposals[i];
      if (p.patientId == sourcePatientId && p.isPending) {
        _identityProposals[i] = p.copyWith(
          status: IdentityProposalStatus.withdrawn,
          decidedAt: DateTime.now(),
          decisionNote: 'Record merged into ${target.mrnLabel}',
        );
      }
    }

    // 1. Re-point encounters
    int encMoved = 0;
    for (int i = 0; i < _encounters.length; i++) {
      if (_encounters[i].patientId == sourcePatientId) {
        _encounters[i] = _encounters[i].copyWith(patientId: targetPatientId);
        encMoved++;
      }
    }
    _encounters.refresh();

    // 2. Re-point vitals
    int vitMoved = 0;
    for (int i = 0; i < _vitals.length; i++) {
      if (_vitals[i].patientId == sourcePatientId) {
        _vitals[i] = _vitals[i].copyWith(patientId: targetPatientId);
        vitMoved++;
      }
    }
    _vitals.refresh();

    // 3. Re-point clinical entries
    for (int i = 0; i < _clinicalEntries.length; i++) {
      if (_clinicalEntries[i].patientId == sourcePatientId) {
        _clinicalEntries[i] = _clinicalEntries[i].copyWith(patientId: targetPatientId);
      }
    }
    _clinicalEntries.refresh();

    // 4b. Allergies move with everything else; one the target already has
    // is folded into the target's row.
    _moveAllergiesOnMerge(sourcePatientId, targetPatientId);

    // 5. Soft deactivate source patient
    _patients[sIdx] = _patients[sIdx].copyWith(
      isMerged: true,
      mergedIntoId: targetPatientId,
      isUnidentified: false,
      mergedAt: DateTime.now(),
      mergeNotes: reason.trim(),
      updatedAt: DateTime.now(),
    );
    _patients.refresh();
    _refreshCandidates(sourcePatientId);
    for (final c in _identityCandidates) {
      _setCandidateStatus(c.unknownPatientId);
      _setCandidateStatus(c.candidatePatientId);
    }

    return {
      'success': true,
      'source_patient_id': sourcePatientId,
      'target_patient_id': targetPatientId,
      'encounters_moved': encMoved,
      'vitals_moved': vitMoved,
      'merge_id': mergeId,
      'merged_at': DateTime.now().toIso8601String(),
    };
  }

  final Map<String, ({PatientMerge merge, Set<String> encounters, Set<String> vitals, Set<String> entries})>
      _mergeLedger = {};

  @override
  Future<PatientMerge?> getUndoableMerge(String sourcePatientId) async => _mergeLedger.values
      .map((l) => l.merge)
      .where((m) => m.sourcePatientId == sourcePatientId && m.isDone)
      .lastOrNull;

  @override
  Future<Map<String, dynamic>> unmergePatients(String mergeId, {required String reason}) async {
    if (reason.trim().isEmpty) throw StateError('Say why the merge is undone');
    final l = _mergeLedger[mergeId];
    if (l == null) throw StateError('Merge $mergeId not found');
    if (!l.merge.isDone) throw StateError('This merge was already undone');
    final m = l.merge;
    final target = _patients.firstWhere((p) => p.id == m.targetPatientId);
    if (target.isMerged) throw StateError('The surviving record has itself been merged since; undo that merge first');
    var moved = 0;
    for (var i = 0; i < _encounters.length; i++) {
      final e = _encounters[i];
      if (l.encounters.contains(e.id) && e.patientId == m.targetPatientId) {
        _encounters[i] = e.copyWith(patientId: m.sourcePatientId);
        moved++;
      }
    }
    for (var i = 0; i < _vitals.length; i++) {
      final v = _vitals[i];
      if (l.vitals.contains(v.id) && v.patientId == m.targetPatientId) {
        _vitals[i] = v.copyWith(patientId: m.sourcePatientId);
        moved++;
      }
    }
    for (var i = 0; i < _clinicalEntries.length; i++) {
      final c = _clinicalEntries[i];
      if (l.entries.contains(c.id) && c.patientId == m.targetPatientId) {
        _clinicalEntries[i] = c.copyWith(patientId: m.sourcePatientId);
        moved++;
      }
    }
    _encounters.refresh();
    _vitals.refresh();
    _clinicalEntries.refresh();
    final source = _patients.firstWhere((p) => p.id == m.sourcePatientId);
    _setPatient(Patient.fromMap({
      ...source.toMap(),
      'is_merged': false,
      'merged_into_id': null,
      'merged_at': null,
      'merged_by_id': null,
      'merge_notes': null,
    }, docId: source.id));
    _mergeLedger[mergeId] = (
      merge: PatientMerge(
        id: m.id,
        sourcePatientId: m.sourcePatientId,
        targetPatientId: m.targetPatientId,
        reason: m.reason,
        mergedAt: m.mergedAt,
        status: 'undone',
      ),
      encounters: l.encounters,
      vitals: l.vitals,
      entries: l.entries,
    );
    _refreshCandidates(m.sourcePatientId);
    return {'source_patient_id': m.sourcePatientId, 'target_patient_id': m.targetPatientId, 'rows_moved_back': moved, 'rows_not_moved': 0};
  }

  @override
  Future<Map<String, dynamic>> enrollEncounterInMci({
    required String encounterId,
    String? incidentId,
    String? tag,
  }) async {
    final incident = _mciIncidents.firstWhereOrNull(
      (i) => i.id == incidentId || (incidentId == null && i.isLive),
    );
    final resolvedIncidentId = incident?.id ?? incidentId ?? 'mock-mci-incident-id';

    String resolvedTag = tag?.trim() ?? '';
    if (resolvedTag.isEmpty) {
      if (incident != null) {
        final nextSeq = incident.casualtySeq + 1;
        final idx = _mciIncidents.indexWhere((i) => i.id == incident.id);
        if (idx >= 0) {
          _mciIncidents[idx] = incident.copyWith(casualtySeq: nextSeq);
        }
        resolvedTag = '${incident.tagPrefix}${nextSeq.toString().padLeft(3, '0')}';
      } else {
        resolvedTag = 'MCI-${DateTime.now().day}-001';
      }
    }

    final encIdx = _encounters.indexWhere((e) => e.id == encounterId);
    if (encIdx >= 0) {
      final updated = _encounters[encIdx].copyWith(
        mciIncidentId: resolvedIncidentId,
        casualtyTag: resolvedTag,
      );
      _encounters[encIdx] = updated;
      _encounters.refresh();
    }

    return {
      'encounter_id': encounterId,
      'incident_id': resolvedIncidentId,
      'casualty_tag': resolvedTag,
    };
  }
}
