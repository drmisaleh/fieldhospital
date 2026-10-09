import 'dart:async';

import 'package:get/get.dart';

import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../data/models/checkpoint_form.dart';
import '../../../../data/models/consent.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/fluid_record.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/patient_allergy.dart';
import '../../../../data/repositories/patient_repository.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/live_feeds.dart';
import '../../../../data/services/service_provider.dart';
import 'encounter_draft_workspace.dart';
import 'form_draft.dart';
import 'medication_controller.dart';
import 'patient_controller.dart';
import '../../dashboard/controllers/dashboard_controller.dart';

/// One open patient chart: everything that used to be the single-slot
/// `selected*` state on [PatientController], scoped to one patient.
///
/// Before this existed, selecting a patient rebound the app's only set of
/// per-patient Supabase streams, so opening a second chart silently tore the
/// first one down. One instance per open tab is what makes several charts
/// genuinely independent. See `docs/patient-tabs-design.md` §3.4.
///
/// Instances are owned by `PatientSessionRegistry`, which disposes them when
/// the tab closes — [onClose] cancels every subscription this session holds.
class PatientSessionController extends GetxController {
  /// Patient this chart is about. Null only for the detached session the
  /// registry hands out when no chart is focused, which stays permanently
  /// empty so that code reading `selected*` off a dashboard screen sees
  /// nothing rather than another patient's record.
  final String? patientId;

  final PatientRepository _repo;

  // --- per-patient -----------------------------------------------------
  final Rxn<Patient> selectedPatient = Rxn<Patient>();
  final RxList<ClinicalService> selectedPatientEncounters =
      <ClinicalService>[].obs;
  final RxList<AnthropometricMeasurement> selectedPatientAnthropometrics =
      <AnthropometricMeasurement>[].obs;
  final RxList<LabActionOrder> selectedPatientLabRequests =
      <LabActionOrder>[].obs;
  final RxList<RadiologyActionOrder> selectedPatientRadiologyRequests =
      <RadiologyActionOrder>[].obs;
  final RxList<VitalEntry> selectedPatientVitals = <VitalEntry>[].obs;
  final RxList<ClinicalEntry> selectedPatientClinicalEntries =
      <ClinicalEntry>[].obs;

  /// This patient's allergy record, every row whatever its state
  /// (docs/allergy-design.md). [allergiesLoaded] is false until the first
  /// answer: an empty list before then means "not asked yet", not "none".
  final RxList<PatientAllergy> allergies = <PatientAllergy>[].obs;
  final RxBool allergiesLoaded = false.obs;

  /// The record as a whole: the status and review on the patient, and the
  /// rows. What the banner, the prescribing check and @ALLERGIES@ read.
  PatientAllergyProfile get allergyProfile {
    final p = selectedPatient.value;
    return PatientAllergyProfile(
      status: p?.allergyStatus ?? PatientAllergyStatus.unknown,
      highRisk: p?.allergyHighRisk ?? false,
      reviewedAt: p?.allergyReviewedAt,
      reviewedByName: p?.allergyReviewedByName,
      entries: allergies.toList(),
    );
  }

  /// This chart's medications.
  ///
  /// Owned by the session rather than registered globally. One shared
  /// controller meant the second chart opened rebound it and the first chart
  /// then showed the second patient's drug chart — the exact failure the
  /// per-chart sessions exist to prevent, still live in the one place a
  /// mix-up is hardest to notice and most dangerous.
  ///
  /// Built on first use: a chart that never opens medications should not pay
  /// for one, and a test that never asks should not need a DatabaseService.
  MedicationController? _medications;

  MedicationController get medications => _medications ??= MedicationController(
    // Null until the record has loaded, so the check fetches it rather than
    // clearing a drug against an empty list.
    allergyProfile: () => allergiesLoaded.value ? allergyProfile : null,
  );

  /// The note being written on each of this patient's encounters, and where
  /// its composer is showing. Keyed by encounter id.
  ///
  /// Owned here, not by the encounter view or the notes tab, because both of
  /// those are rebuilt on an ordinary tab switch and a draft owned by either
  /// died with them. The session lives until the patient's tab closes, so a
  /// half-written note survives reading the chart, and even leaving for
  /// another patient and coming back. See [EncounterDraftWorkspace].
  ///
  /// A plain map, deliberately. Nothing needs to watch the map itself — the
  /// panel and the notes tab watch each workspace's `composer` — and the
  /// encounter view fills it from `didChangeDependencies`. A reactive map
  /// there notified the tab strip, which reads it through
  /// `hasUnsavedDrafts`, mid-build: "setState() called during build".
  final Map<String, EncounterDraftWorkspace> draftWorkspaces =
      <String, EncounterDraftWorkspace>{};

  /// The workspace for [encounterId], creating it on first use.
  ///
  /// Creating is cheap and opens nothing, so the encounter view may call this
  /// while building its Notes tab; the composer itself starts only on
  /// [EncounterDraftWorkspace.open], which is a tap.
  EncounterDraftWorkspace draftWorkspace(String encounterId) {
    final existing = draftWorkspaces[encounterId];
    if (existing != null) return existing;
    final ws = EncounterDraftWorkspace(
      encounterId: encounterId,
      db: Get.isRegistered<ServiceProvider>()
          ? Get.find<ServiceProvider>().db
          : Get.find<DatabaseService>(),
      isEncounterClosed: () =>
          selectedPatientEncounters
              .firstWhereOrNull((e) => e.id == encounterId)
              ?.isClosed ??
          false,
    );
    ws.onInit();
    draftWorkspaces[encounterId] = ws;
    return ws;
  }

  /// Whether any encounter on this chart has typing the server has not seen.
  bool get hasUnsavedNoteWork =>
      draftWorkspaces.values.any((ws) => ws.hasUnsavedWork);

  // --- per-encounter, within this patient ------------------------------
  final RxList<AnthropometricMeasurement> selectedEncounterAnthropometrics =
      <AnthropometricMeasurement>[].obs;
  final RxList<ClinicalEntry> selectedEncounterClinicalEntries =
      <ClinicalEntry>[].obs;
  final RxList<VitalEntry> selectedEncounterVitals = <VitalEntry>[].obs;
  final RxList<FluidRecord> selectedEncounterFluidRecords = <FluidRecord>[].obs;

  /// The checkpoint forms filled in on the bound encounter, drafts included.
  final RxList<CheckpointFormResponse> selectedEncounterCheckpointResponses =
      <CheckpointFormResponse>[].obs;

  /// The consents recorded on the bound encounter, oldest first.
  final RxList<ConsentRecord> selectedEncounterConsents =
      <ConsentRecord>[].obs;

  /// In-progress form input for this chart, kept across tab switches and
  /// discarded with the chart. See [FormDraftStore].
  ///
  /// Scoped to the patient, so what was typed also survives the process going
  /// away — a refresh, a crash, a flat battery mid-note. A session with no
  /// patient has nothing to key that by and stays in memory.
  late final FormDraftStore drafts = FormDraftStore(scope: patientId);

  /// The patient's follow-ups still open, from every encounter: shown on
  /// each chart until they are done or cancelled (OpenFollowUpsCard).
  final RxList<FollowUpActionOrder> openFollowUps = <FollowUpActionOrder>[].obs;

  /// Patient-scoped subscriptions, opened once in [onInit].
  final List<LiveSubscription<dynamic>> _patientSubs = [];

  /// Encounter-scoped subscriptions, replaced whenever the chart moves to a
  /// different encounter. Keyed by stream kind.
  final Map<String, LiveSubscription<dynamic>> _encounterSubs = {};

  /// Encounter each [_encounterSubs] entry is currently bound to. These were
  /// single fields on the global controller, which is precisely why two open
  /// charts corrupted each other: one slot cannot track two encounters.
  final Map<String, String> _boundEncounterIds = {};

  Worker? _patientsWorker;

  PatientSessionController({required this.patientId, PatientRepository? repo})
    : _repo = repo ?? Get.find<PatientRepository>();

  /// The empty session used when no chart is focused.
  PatientSessionController.detached({PatientRepository? repo})
    : patientId = null,
      _repo = repo ?? Get.find<PatientRepository>();

  bool get isDetached => patientId == null;

  @override
  void onInit() {
    super.onInit();
    if (patientId == null) return;
    _resolvePatient();
    _bindPatientStreams();
  }

  /// Whether this chart's live feeds are paused ([pauseFeeds]).
  bool get feedsPaused => _feedsPaused;
  bool _feedsPaused = false;

  /// Closes this chart's live feeds - its patient's, its encounter's and its
  /// medications' - while its tab is in the background, keeping what they
  /// last showed. Each open chart held some twenty realtime channels, and
  /// past 100 on one connection the server refuses every new one: a few
  /// charts open in tabs left the whole app not live (PatientSessionRegistry
  /// keeps the charts in use live).
  void pauseFeeds() {
    if (_feedsPaused) return;
    _feedsPaused = true;
    for (final f in [..._patientSubs, ..._encounterSubs.values]) {
      f.pause();
    }
    _medications?.pauseFeeds();
  }

  /// Opens them again, fetched afresh.
  void resumeFeeds() {
    if (!_feedsPaused) return;
    _feedsPaused = false;
    for (final f in [..._patientSubs, ..._encounterSubs.values]) {
      f.resume();
    }
    _medications?.resumeFeeds();
  }

  @override
  void onClose() {
    drafts.discardAll();
    // Cancels this chart's medication streams with the chart, as the tab
    // closing is what used to leave them running.
    _medications?.onClose();
    _medications = null;
    // Each open draft checkpoints before it goes; see
    // EncounterDraftWorkspace.onClose.
    for (final ws in draftWorkspaces.values) {
      ws.onClose();
    }
    draftWorkspaces.clear();
    _patientsWorker?.dispose();
    for (final sub in _patientSubs) {
      sub.cancel();
    }
    for (final sub in _encounterSubs.values) {
      sub.cancel();
    }
    _patientSubs.clear();
    _encounterSubs.clear();
    final id = patientId;
    if (id != null && Get.isRegistered<DashboardController>()) {
      Get.find<DashboardController>().releasePatientEncounters(id);
    }
    super.onClose();
  }

  /// Encounter each per-encounter list is currently following. Mutation code
  /// consults these before writing into an encounter-scoped list.
  String? get boundClinicalEntriesEncounterId =>
      _boundEncounterIds['clinicalEntries'];
  String? get boundVitalsEncounterId => _boundEncounterIds['vitals'];
  String? get boundAnthropometricsEncounterId =>
      _boundEncounterIds['anthropometrics'];
  String? get boundFluidRecordsEncounterId =>
      _boundEncounterIds['fluidRecords'];
  String? get boundCheckpointResponsesEncounterId =>
      _boundEncounterIds['checkpointResponses'];
  String? get boundConsentsEncounterId => _boundEncounterIds['consents'];

  /// The encounter each per-encounter list has had its first answer for, by
  /// kind. Until then an empty list means "not loaded yet", not "none" - and
  /// a chart that says "No vitals recorded" for the seconds before they
  /// arrive is telling the clinician something false.
  final RxMap<String, String> _loadedEncounterIds = <String, String>{}.obs;

  /// Whether the encounter's vitals have arrived at least once.
  bool vitalsLoadedFor(String encounterId) =>
      _loadedEncounterIds['vitals'] == encounterId;

  /// Whether the encounter's notes have arrived at least once.
  bool clinicalEntriesLoadedFor(String encounterId) =>
      _loadedEncounterIds['clinicalEntries'] == encounterId;

  // --- encounter binding -----------------------------------------------

  void bindEncounterClinicalEntries(String encounterId) => _bindEncounter(
    'clinicalEntries',
    encounterId,
    _repo.getClinicalEntriesStream,
    selectedEncounterClinicalEntries,
  );

  void bindEncounterVitals(String encounterId) => _bindEncounter(
    'vitals',
    encounterId,
    _repo.getVitalsForEncounter,
    selectedEncounterVitals,
  );

  void bindEncounterAnthropometrics(String encounterId) => _bindEncounter(
    'anthropometrics',
    encounterId,
    _repo.getEncounterAnthropometricsStream,
    selectedEncounterAnthropometrics,
  );

  void bindEncounterFluidRecords(String encounterId) => _bindEncounter(
    'fluidRecords',
    encounterId,
    _repo.getFluidRecordsForEncounter,
    selectedEncounterFluidRecords,
  );

  void bindEncounterCheckpointResponses(String encounterId) => _bindEncounter(
    'checkpointResponses',
    encounterId,
    _repo.getCheckpointFormResponsesStream,
    selectedEncounterCheckpointResponses,
  );

  void bindEncounterConsents(String encounterId) => _bindEncounter(
    'consents',
    encounterId,
    _repo.getEncounterConsentsStream,
    selectedEncounterConsents,
  );

  void _bindEncounter<T>(
    String kind,
    String encounterId,
    Stream<List<T>> Function(String) source,
    RxList<T> target,
  ) {
    // Deliberately allowed on the detached session. A location that names only
    // an encounter (`/encounter-details/e1`) has no patient to key a chart on
    // until TabsController resolves one from the encounter list, and that list
    // may still be loading. Refusing to bind here left those screens blank.
    // Patient-scoped state stays empty on the detached session regardless.
    if (_boundEncounterIds[kind] == encounterId) return;
    _boundEncounterIds[kind] = encounterId;
    // Cancel before replacing: the previous encounter's stream would otherwise
    // keep writing into this list behind the new one.
    _encounterSubs.remove(kind)?.cancel();
    _loadedEncounterIds.remove(kind);
    _encounterSubs[kind] = LiveSubscription<List<T>>(_feedNames[kind] ?? kind, () => source(encounterId), (rows) {
      target.assignAll(rows);
      if (_loadedEncounterIds[kind] != encounterId) {
        _loadedEncounterIds[kind] = encounterId;
      }
    });
    if (_feedsPaused) _encounterSubs[kind]!.pause();
  }

  /// What the banner calls each encounter feed when it fails (LiveFeeds).
  static const _feedNames = {
    'clinicalEntries': 'Notes',
    'vitals': 'Vitals',
    'anthropometrics': 'Measurements',
    'fluidRecords': 'Fluid balance',
    'checkpointResponses': 'Checkpoint forms',
    'consents': 'Consents',
  };

  // --- patient binding --------------------------------------------------

  void _bindPatientStreams() {
    final id = patientId!;
    // Each through LiveSubscription: a failed feed says so and reopens,
    // rather than leaving the chart's list as it was with nothing said.
    _patientSubs.addAll([
      LiveSubscription<List<ClinicalService>>('Visits', () => _repo.getEncounters(id), (encs) {
        selectedPatientEncounters.assignAll(encs);
        // The app-wide list holds only recent encounters; this chart's
        // patient has all of theirs in it while the chart is open.
        if (Get.isRegistered<DashboardController>()) {
          Get.find<DashboardController>().offerPatientEncounters(id, encs);
        }
      }),
      LiveSubscription<List<AnthropometricMeasurement>>('Measurements', () => _repo.getAnthropometricsStream(id),
          selectedPatientAnthropometrics.assignAll),
      LiveSubscription<List<LabActionOrder>>('Lab orders', () => _repo.getLabRequestsForPatient(id),
          selectedPatientLabRequests.assignAll),
      LiveSubscription<List<RadiologyActionOrder>>('Imaging orders', () => _repo.getRadiologyRequestsForPatient(id),
          selectedPatientRadiologyRequests.assignAll),
      LiveSubscription<List<VitalEntry>>('Vitals', () => _repo.getVitalsForPatient(id), selectedPatientVitals.assignAll),
      LiveSubscription<List<FollowUpActionOrder>>('Follow-ups', () => _repo.getOpenFollowUpsForPatient(id), openFollowUps.assignAll),
      LiveSubscription<List<ClinicalEntry>>('Notes', () => _repo.getClinicalEntriesForPatient(id),
          selectedPatientClinicalEntries.assignAll),
      LiveSubscription<List<PatientAllergy>>('Allergies', () => _repo.getPatientAllergiesStream(id), (rows) {
        allergies.assignAll(rows);
        allergiesLoaded.value = true;
      }),
    ]);
  }

  /// Seed [selectedPatient] from the shared corpus, and keep it current as that
  /// corpus refreshes. Falls back to a direct fetch for a deep link that names
  /// a patient the list has not loaded yet.
  void _resolvePatient() {
    final id = patientId!;
    if (!Get.isRegistered<PatientController>()) return;
    final patientCtrl = Get.find<PatientController>();

    void adopt(List<Patient> list) {
      final match = list.firstWhereOrNull((p) => p.id == id);
      if (match != null && selectedPatient.value != match) {
        selectedPatient.value = match;
      }
    }

    adopt(patientCtrl.patients);
    _patientsWorker = ever(patientCtrl.patients, adopt);

    if (selectedPatient.value == null) {
      unawaited(_fetchPatient(id, patientCtrl));
    }
  }

  Future<void> _fetchPatient(String id, PatientController patientCtrl) async {
    if (!Get.isRegistered<DatabaseService>()) return;
    final all = await Get.find<DatabaseService>().getPatientsOnce();
    final found = all.firstWhereOrNull((p) => p.id == id);
    if (found == null) return;
    // Publish into the shared corpus too, so the directory and any other tab
    // see the record without a second round trip.
    patientCtrl.mergePatient(found);
    if (selectedPatient.value == null) selectedPatient.value = found;
  }
}
