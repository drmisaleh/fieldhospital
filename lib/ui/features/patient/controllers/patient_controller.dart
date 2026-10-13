import 'dart:async';

import '../../../../app/utils/isolate_helper.dart';
import 'package:fieldhospital/ui/features/common/widgets/app_toast.dart';
import '../../../../data/models/drug.dart';
import '../../../../data/services/live_feeds.dart';
import '../../../../data/models/drug_product.dart';
import '../../../../data/models/allergen_catalog.dart';
import '../../../../data/models/presenting_complaint.dart';
import 'package:get/get.dart';
import '../../../../data/models/ward_board.dart';
import '../../../../data/models/patient.dart';
import '../../../../data/models/clinical_service.dart';
import '../../../../data/models/ward.dart';
import '../../../../data/models/outpatient_clinic.dart';
import '../../../../data/models/service_line.dart';
import '../../../../data/models/pregnancy.dart';
import '../../../../data/models/labour_record.dart';
import '../../../../data/models/er_room.dart';
import '../../../../data/models/clinical_entry.dart';
import '../../../../data/models/clinical_note_type.dart';
import '../../../../data/models/checkpoint_form.dart';
import '../../../../data/models/consent.dart';
import '../../../../data/repositories/patient_repository.dart';

import '../../../../data/models/anthropometric_measurement.dart';
import '../../../../data/models/clinical_plan_model.dart';
import '../../../../data/models/clinical_action_models.dart';
import '../../../../data/models/fluid_record.dart';
import '../../../../data/models/master_data_audit_event.dart';
import '../../../../data/models/app_permissions.dart';
import '../../../../data/services/auth_service.dart';
import '../../auth/controllers/auth_controller.dart';
import '../../../../data/services/lexicon/lexicon_service.dart';
import '../../dashboard/controllers/dashboard_controller.dart';
import 'patient_session_controller.dart';
import 'patient_session_registry.dart';
import '../../../../data/models/fluid_calculators.dart';
import '../../../../data/models/clinical_module.dart';
import '../../../../data/models/clinical_module_record.dart';
import '../../../../data/models/fracture.dart';
import '../../../../data/models/module_episode.dart';
import '../../../../data/models/stoma_pathway.dart';
import '../../../../data/models/stump_pathway.dart';
import '../../../../data/models/physio_episode.dart';
import '../../../../data/models/mhpss_episode.dart';
import '../../../../data/models/lab_models.dart';
import '../../../../data/models/imaging_models.dart';

class PatientController extends GetxController {
  final PatientRepository _patientRepo;

  final RxList<Patient> patients = <Patient>[].obs;
  final RxList<Patient> filteredPatients = <Patient>[].obs;
  final RxString searchQuery = ''.obs;
  final RxDouble scrollOffset = 0.0.obs;

  final RxMap<String, Patient> _patientsById = <String, Patient>{}.obs;
  Map<String, Patient> get patientsById => _patientsById;

  final RxList<ClinicalService> _localEncounters = <ClinicalService>[].obs;
  RxList<ClinicalService> get allEncounters {
    if (Get.isRegistered<DashboardController>()) {
      return Get.find<DashboardController>().allEncounters;
    }
    return _localEncounters;
  }

  final RxList<LabActionOrder> allLabRequests = <LabActionOrder>[].obs;
  final RxList<RadiologyActionOrder> allRadiologyRequests = <RadiologyActionOrder>[].obs;
  final RxList<VitalEntry> allVitals = <VitalEntry>[].obs;

  // --- per-patient state, now owned by the focused chart's session ------
  //
  // These used to be single-slot fields here, which meant opening a second
  // patient tore down the first one's streams. They now forward to the
  // PatientSessionController for whichever chart is focused, so existing call
  // sites keep working unchanged while they are migrated to
  // PatientScope.of(context). See docs/patient-tabs-design.md §4 Stage 4.

  /// Session backing the shims below: the focused chart, or a permanently
  /// empty session when none is focused.
  PatientSessionController get session =>
      Get.find<PatientSessionRegistry>().current;

  Rxn<Patient> get selectedPatient => session.selectedPatient;
  RxList<ClinicalService> get selectedPatientEncounters =>
      session.selectedPatientEncounters;
  RxList<AnthropometricMeasurement> get selectedPatientAnthropometrics =>
      session.selectedPatientAnthropometrics;
  RxList<AnthropometricMeasurement> get selectedEncounterAnthropometrics =>
      session.selectedEncounterAnthropometrics;
  RxList<LabActionOrder> get selectedPatientLabRequests =>
      session.selectedPatientLabRequests;
  RxList<RadiologyActionOrder> get selectedPatientRadiologyRequests =>
      session.selectedPatientRadiologyRequests;
  RxList<ClinicalEntry> get selectedEncounterClinicalEntries =>
      session.selectedEncounterClinicalEntries;
  RxList<ClinicalEntry> get selectedPatientClinicalEntries =>
      session.selectedPatientClinicalEntries;
  RxList<VitalEntry> get selectedPatientVitals => session.selectedPatientVitals;
  RxList<VitalEntry> get selectedEncounterVitals =>
      session.selectedEncounterVitals;
  RxList<FluidRecord> get selectedEncounterFluidRecords =>
      session.selectedEncounterFluidRecords;
  RxList<CheckpointFormResponse> get selectedEncounterCheckpointResponses =>
      session.selectedEncounterCheckpointResponses;

  final RxBool isLoading = false.obs;
  final RxList<Ward> wards = <Ward>[].obs;
  final RxList<OutpatientClinic> outpatientClinics = <OutpatientClinic>[].obs;

  /// Every service line and ER room, archived ones included, in sort order.
  final RxList<ServiceLine> serviceLines = <ServiceLine>[].obs;

  /// The clinical module catalogue (20261125200000), as it streams. Each
  /// emission is loaded into ClinicalModuleCatalog before it lands here, so
  /// a builder that reads this list re-reads definitions that are current.
  final RxList<ClinicalModuleRecord> clinicalModules =
      <ClinicalModuleRecord>[].obs;
  final RxList<ErRoom> erRooms = <ErRoom>[].obs;

  /// Active pregnancies, and delivered ones: decides where maternity records
  /// show, and lets ward views show gestation without a query per bed.
  final RxList<Pregnancy> currentPregnancies = <Pregnancy>[].obs;

  /// Every labour still open: the labour board and the "in labour" chips.
  final RxList<LabourRecord> openLabours = <LabourRecord>[].obs;

  /// Every stoma still waiting to be closed, and every residual limb still
  /// being worked on - hospital-wide, the way pregnancies and labours are.
  ///
  /// These two lists ARE the takedown and prosthetic waiting lists. A portal
  /// view over them needs no new plumbing.
  final RxList<StomaPathway> openStomaPathways = <StomaPathway>[].obs;
  final RxList<StumpPathway> openStumpPathways = <StumpPathway>[].obs;

  /// Every fracture still being treated, hospital-wide: what offers the
  /// Orthopaedics module (20261128200000).
  final RxList<Fracture> openFractures = <Fracture>[].obs;

  /// Every device still on with pins and a care interval, hospital-wide:
  /// the ward's pin-site care list (20261129200000).
  final RxList<FractureFixation> pinnedFixations = <FractureFixation>[].obs;

  /// Every open entry on a composed module's register, hospital-wide
  /// (20261208200000): the module pages, the registers and the queue.
  final RxList<ModuleEpisode> openModuleEpisodes = <ModuleEpisode>[].obs;

  /// [patientId]'s open entry on [module]'s register; there is at most one.
  ModuleEpisode? openModuleEpisodeFor(String patientId, ClinicalModule module) =>
      openModuleEpisodes.firstWhereOrNull(
          (e) => e.patientId == patientId && e.module == module);

  /// Every course of physiotherapy still being carried, hospital-wide.
  /// This IS the caseload the portal will read.
  final RxList<PhysioEpisode> openPhysioEpisodes = <PhysioEpisode>[].obs;

  /// Every open MHPSS episode this user is allowed to see.
  ///
  /// Confidential episodes are absent unless this user is MHPSS or the named
  /// safety contact — not filtered here, but never returned by the database.
  /// So a count taken from this list is already the count this user may know
  /// about, which is what keeps a badge from disclosing what a list hides.
  final RxList<MhpssEpisode> openMhpssEpisodes = <MhpssEpisode>[].obs;

  MaternityStatus? maternityStatusFor(String patientId) =>
      MaternityStatus.of(patientId, currentPregnancies, openLabours, DateTime.now());

  /// The postnatal period in which a delivered mother's records stay in view.
  static const postnatalDays = MaternityStatus.postnatalDays;

  Pregnancy? activePregnancyFor(String patientId) =>
      currentPregnancies.firstWhereOrNull((p) => p.patientId == patientId && p.isActive);

  /// Whether [patientId] has an active pregnancy, or delivered within the
  /// postnatal period.
  bool hasCurrentPregnancy(String patientId) => currentPregnancies.any((p) =>
      p.patientId == patientId &&
      (p.isActive ||
          (p.status == PregnancyStatus.delivered &&
              (p.endedAt == null || DateTime.now().difference(p.endedAt!).inDays <= postnatalDays))));

  /// Suggestion chips the clinician waved away, keyed `<encounterId>:<wire>`.
  ///
  /// Deliberately not in the database. A shrug is not a clinical decision: it
  /// should not follow the chart to another device, outlive a restart, or
  /// appear in anyone's audit trail.
  final RxSet<String> dismissedModuleSuggestions = <String>{}.obs;

  static String _suggestionKey(String encounterId, ClinicalModule module) =>
      '$encounterId:${module.wire}';

  /// The clinical modules in force on [encounter].
  ///
  /// The chart's own set: resolved by the database when the chart was opened
  /// and kept since (20261205200000), so a later change to the service line
  /// never reaches back into it. Only a chart the database never resolved
  /// (the in-memory test database) follows the line live, plus what the
  /// patient's own record implies - a woman with a pregnancy on file gets
  /// the maternity records whether or not anyone put her on the Maternity
  /// line.
  ///
  /// An open stoma or stump pathway deliberately does NOT imply its module.
  /// A patient admitted with malaria who happens to carry a stoma should not
  /// find a stoma tab on that chart; they get an offer instead, see
  /// [suggestedModulesFor].
  List<ClinicalModule> modulesFor(ClinicalService encounter, Patient? patient) {
    // Read so a reactive caller rebuilds when a module is renamed, rescoped
    // or switched off.
    clinicalModules.length;
    final chosen = encounter.modules;
    final effective = chosen ??
        <ClinicalModule>{
          ...?serviceLineById(encounter.serviceLineId)?.capabilities,
          ..._modulesImpliedBy(patient),
        };
    return ClinicalModule.values
        .where(effective.contains)
        .where((m) => m.definition.isOffered)
        .where((m) => m.definition.supportsService(encounter.type))
        .where((m) =>
            patient == null ||
            m.definition.availableFor(patient) ||
            // Not usually for this patient, but put here with a reason.
            (m.definition.allowsReasonFor(patient) &&
                encounter.moduleReasons.containsKey(m.wire)))
        .toList();
  }

  /// What the patient's own record says they need, regardless of any line.
  Set<ClinicalModule> _modulesImpliedBy(Patient? patient) {
    if (patient == null) return const {};
    if (patient.mayBePregnant && hasCurrentPregnancy(patient.id)) {
      return const {ClinicalModule.maternity};
    }
    return const {};
  }

  /// Modules worth offering on [encounter] that it does not already carry.
  ///
  /// Never one a clinician took off this chart: that decision is not
  /// re-litigated by a chip. Nor anything waved away this session.
  ///
  /// [complaintCodes] are the visit's presenting complaints: a module they
  /// add or suggest is offered too, so MHPSS reaches the clinician as a
  /// chip and a module the desk unticked is offered again.
  List<ClinicalModule> suggestedModulesFor(
      ClinicalService encounter, Patient patient,
      {Iterable<String> complaintCodes = const []}) {
    final active = modulesFor(encounter, patient).toSet();
    final fromComplaints = complaintCodes.isEmpty
        ? const ComplaintModules()
        : complaintCatalog.modulesFor(complaintCodes,
            service: encounter.type, patient: patient);
    return ClinicalModule.values.where((m) {
      if (active.contains(m)) return false;
      if (encounter.moduleSources[m.wire] == ModuleSource.removed) return false;
      if (!m.definition.isOffered) return false;
      if (!m.definition.supportsService(encounter.type)) return false;
      if (!m.definition.availableFor(patient)) return false;
      if (dismissedModuleSuggestions.contains(_suggestionKey(encounter.id, m))) {
        return false;
      }
      if (fromComplaints.attach.contains(m) || fromComplaints.offer.contains(m)) {
        return true;
      }
      return m.definition
          .suggestsFor(patient, _suggestionContextFor(patient, m, encounter));
    }).toList();
  }

  ModuleSuggestionContext _suggestionContextFor(
      Patient patient, ClinicalModule module, ClinicalService encounter) {
    return ModuleSuggestionContext(
      // The window lives in the line's row, so "a child under five" stays
      // configuration rather than a constant in code.
      lineWindowFits: serviceLines
          .any((l) => l.hasCapability(module) && l.suggests(patient)),
      hasCurrentPregnancy: hasCurrentPregnancy(patient.id),
      hasOpenStomaPathway:
          openStomaPathways.any((p) => p.patientId == patient.id),
      hasOpenStumpPathway:
          openStumpPathways.any((p) => p.patientId == patient.id),
      hasOpenPhysioEpisode:
          openPhysioEpisodes.any((e) => e.patientId == patient.id),
      hasOpenMhpssEpisode:
          openMhpssEpisodes.any((e) => e.patientId == patient.id),
      hasOpenFracture: openFractures.any((f) => f.patientId == patient.id),
      // This visit's body map, or the ER visit it was admitted from: the
      // wounded are mapped in the ER, and that visit has usually closed by
      // the time they reach the ward.
      hasRecordedInjuries: [
        encounter,
        if (encounter.parentEncounterId case final parent?)
          ...allEncounters.where((e) => e.id == parent),
      ].any((e) => e.anatomicalInjuries?.isNotEmpty ?? false),
    );
  }

  /// The open pathways [module] is a lens onto, most recently opened first.
  ///
  /// Empty when the patient has none, which is what the tab's "start a
  /// pathway" state is for. More than one is normal rather than exceptional -
  /// a bilateral amputee has two - so this returns a list and the tab asks
  /// which.
  List<StomaPathway> openStomaPathwaysFor(String patientId) =>
      openStomaPathways.where((p) => p.patientId == patientId).toList()
        ..sort((a, b) => b.creationDate.compareTo(a.creationDate));

  /// This patient's fractures still being treated, most recent first.
  List<Fracture> openFracturesFor(String patientId) =>
      openFractures.where((f) => f.patientId == patientId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<StumpPathway> openStumpPathwaysFor(String patientId) =>
      openStumpPathways.where((p) => p.patientId == patientId).toList()
        ..sort((a, b) => b.amputationDate.compareTo(a.amputationDate));

  /// This patient's open courses of physiotherapy, most recent first.
  ///
  /// A list rather than a single value: a transtibial amputation and a
  /// contralateral burn contracture are two courses with different goals.
  List<PhysioEpisode> openPhysioEpisodesFor(String patientId) =>
      openPhysioEpisodes.where((e) => e.patientId == patientId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// This patient's open MHPSS episodes, most recent first.
  List<MhpssEpisode> openMhpssEpisodesFor(String patientId) =>
      openMhpssEpisodes.where((e) => e.patientId == patientId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// The highest risk this user can see on [patientId]'s open episodes.
  ///
  /// Null when there is nothing to show — which includes the case where the
  /// only episode is one this user may not see. A chart that said "risk
  /// hidden" would disclose the episode the hiding exists to conceal.
  MhpssRiskLevel? visibleRiskFor(String patientId) {
    MhpssRiskLevel? worst;
    for (final e in openMhpssEpisodesFor(patientId)) {
      if (!e.riskLevel.isActionable) continue;
      if (worst == null || e.riskLevel.severity > worst.severity) {
        worst = e.riskLevel;
      }
    }
    return worst;
  }

  /// The open course attached to [stumpPathwayId], when physiotherapy is
  /// already engaged with that limb. What the stump tab asks so it can show a
  /// mobility level beside the prosthetic decision.
  PhysioEpisode? physioEpisodeForStump(String stumpPathwayId) {
    for (final e in openPhysioEpisodes) {
      if (e.stumpPathwayId == stumpPathwayId) return e;
    }
    return null;
  }

  void dismissModuleSuggestion(String encounterId, ClinicalModule module) {
    dismissedModuleSuggestions.add(_suggestionKey(encounterId, module));
  }

  /// The service line's changed modules, waved away on [encounterId] for
  /// this session. Kept with the suggestions, and for the same reason.
  void dismissLineModuleUpdate(String encounterId) =>
      dismissedModuleSuggestions.add('$encounterId:_line');

  bool isLineModuleUpdateDismissed(String encounterId) =>
      dismissedModuleSuggestions.contains('$encounterId:_line');

  /// Why [module] is on [encounter], or null when it is not.
  ModuleSource? moduleSourceOf(ClinicalService encounter, ClinicalModule module) {
    final stored = encounter.moduleSources[module.wire];
    if (stored != null && stored != ModuleSource.removed) return stored;
    if (encounter.modules != null) {
      // On the chart with no reason: written by a build that sent none.
      return encounter.modules!.contains(module) ? ModuleSource.manual : null;
    }
    final line = serviceLineById(encounter.serviceLineId);
    return (line?.capabilities.contains(module) ?? false)
        ? ModuleSource.line
        : ModuleSource.record;
  }

  /// What applying the service line's modules would change on [encounter]
  /// now: the line's modules the chart lacks, and the ones the chart took
  /// from a line that no longer carries them.
  ///
  /// Empty on a chart that matches its line, and on one that follows its
  /// line live. This is how a change to a line in Settings, or a transfer
  /// to another team, reaches a chart already open: offered, never imposed.
  /// A module a clinician took off is not offered back - it can still be
  /// added by hand - and nothing anybody added by hand is taken away.
  ({List<ClinicalModule> adds, List<ClinicalModule> drops}) lineModuleUpdate(
      ClinicalService encounter, Patient patient) {
    clinicalModules.length;
    final stored = encounter.modules;
    final line = serviceLineById(encounter.serviceLineId);
    if (stored == null || line == null) return (adds: const [], drops: const []);
    bool usable(ClinicalModule m) =>
        m.definition.isOffered &&
        m.definition.supportsService(encounter.type) &&
        m.definition.availableFor(patient);
    final adds = line.capabilities
        .where((m) =>
            !stored.contains(m) &&
            encounter.moduleSources[m.wire] != ModuleSource.removed &&
            usable(m))
        .toList();
    final drops = stored
        .where((m) =>
            !line.capabilities.contains(m) &&
            encounter.moduleSources[m.wire] == ModuleSource.line &&
            usable(m))
        .toList();
    return (adds: adds, drops: drops);
  }

  /// Brings [encounter] in line with its service line's modules, as
  /// [lineModuleUpdate] describes.
  Future<void> applyLineModules(ClinicalService encounter, Patient patient) {
    final update = lineModuleUpdate(encounter, patient);
    final shown = modulesFor(encounter, patient);
    return setEncounterModules(
      encounter,
      [...shown.where((m) => !update.drops.contains(m)), ...update.adds],
      source: ModuleSource.line,
      patient: patient,
    );
  }

  ServiceLine? serviceLineById(String? id) {
    final lines = serviceLines;
    if (id == null || id.isEmpty) return null;
    return lines.firstWhereOrNull((l) => l.id == id);
  }

  ErRoom? erRoomById(String? id) {
    final rooms = erRooms;
    if (id == null || id.isEmpty) return null;
    return rooms.firstWhereOrNull((r) => r.id == id);
  }

  /// The fluid formulary: every fluid, archived ones included.
  final RxList<FluidProduct> fluidProducts = <FluidProduct>[].obs;

  /// The fluids offered when prescribing: the formulary's active ones, or
  /// the built-in list until it has loaded.
  List<FluidProduct> get offeredFluidProducts => FluidFormulary.offered(fluidProducts);

  /// The note-type catalogue: every type, inactive ones included.
  final RxList<ClinicalNoteTypeDefinition> noteTypes =
      <ClinicalNoteTypeDefinition>[].obs;

  /// The checkpoint-form catalogue, inactive forms included.
  final RxList<CheckpointForm> checkpointForms = <CheckpointForm>[].obs;

  /// The consent forms, every version: the sheet offers the active ones, and
  /// a consent recorded on an old version still finds it.
  final RxList<ConsentTemplate> consentTemplates = <ConsentTemplate>[].obs;

  /// The drug formulary: every product, archived ones included. Prescribing
  /// searches its active ones; an order that names an archived product still
  /// finds it here.
  final RxList<DrugProduct> drugProducts = <DrugProduct>[].obs;

  /// The drugs those products are forms of: the name, class, 24-hour
  /// ceiling and reference text they share.
  final RxList<Drug> drugs = <Drug>[].obs;

  /// The allergen catalog (docs/allergy-design.md), its cross-reactions,
  /// and each formulary product's allergen tags.
  final RxList<Allergen> allergens = <Allergen>[].obs;
  final RxList<AllergenCrossReactivity> allergenCrossRules = <AllergenCrossReactivity>[].obs;
  /// A product's own additions (an excipient); what its drug contains is
  /// [drugAllergens], by drug id.
  final RxMap<String, List<String>> drugProductAllergens = <String, List<String>>{}.obs;
  final RxMap<String, List<String>> drugAllergens = <String, List<String>>{}.obs;

  AllergyCatalog? _allergyCatalog;

  /// The complaint list and what each complaint brings
  /// (docs/presenting-complaints-design.md), retired complaints included.
  final RxList<PresentingComplaint> presentingComplaints = <PresentingComplaint>[].obs;
  final RxList<ComplaintModuleLink> complaintModuleLinks = <ComplaintModuleLink>[].obs;

  PresentingComplaintCatalog? _complaintCatalog;

  /// The list and its module links read together, rebuilt when either
  /// changes.
  PresentingComplaintCatalog get complaintCatalog =>
      _complaintCatalog ??= PresentingComplaintCatalog(
        complaints: presentingComplaints,
        links: complaintModuleLinks,
      );

  /// The catalog as loaded, rebuilt when any part of it changes; the seeded
  /// one until the database has answered, so a check never runs against
  /// nothing.
  AllergyCatalog get allergyCatalog => _allergyCatalog ??= AllergyCatalog(
        allergens: allergens.isEmpty ? kAllergenSeed : allergens,
        crossRules: allergens.isEmpty ? kCrossReactivitySeed : allergenCrossRules.toList(),
        // Each product's drug's tags with its own, as the server's check
        // reads them (drug_allergen_codes, 20261113100000).
        productAllergens: DrugFormulary.allergensByProduct(
          drugProducts,
          drugAllergens: Map.of(drugAllergens),
          productAllergens: Map.of(drugProductAllergens),
        ),
      );

  /// The laboratory test & diagnostic catalog: all orderable tests/panels and analytes.
  final RxList<LabTest> labCatalog = <LabTest>[].obs;

  /// The imaging studies, inactive ones included: the ordering screens offer
  /// the active ones, the catalog panel shows them all.
  final RxList<ImagingStudy> imagingCatalog = <ImagingStudy>[].obs;

  // The per-encounter binding guards that used to live here moved into
  // PatientSessionController, one set per open chart. A single slot could
  // never track two charts, which is what made them unsafe.
  bool _streamsBound = false;

  PatientController(this._patientRepo);

  PatientRepository get patientRepo => _patientRepo;

  void _showNotification(String title, String message) {
    if (Get.context != null) {
      AppToast.snackbar(title, message, snackPosition: SnackPosition.BOTTOM);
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

    // A consult to a team names it by code (ConsultSpecialty.forLine); its
    // title names it as the team is called today.
    ever(serviceLines, (List<ServiceLine> lines) {
      ConsultSpecialty.lineNames = {
        for (final l in lines) l.code.trim().toLowerCase(): l.name,
      };
    });

    // The patients, vitals, orders and caseloads are read by permission
    // (20261025100000-20261029100000; see _readerStreams). They follow the
    // signed-in user rather than the session: a badge switch on a shared
    // tablet changes who is reading without signing anybody out.
    if (Get.isRegistered<AuthController>()) {
      final auth = Get.find<AuthController>();
      ever(auth.user, (_) => _syncReaderStreams());
      ever(auth.rolesLoaded, (_) => _syncReaderStreams());
    }

    // Auto-update filtered list and memoized lookup map on patient list change
    // Each open chart keeps its own patient current; see
    // PatientSessionController._resolvePatient.
    if (patients.isNotEmpty) {
      _patientsById.assignAll({for (final p in patients) p.id: p});
    }
    ever(patients, (List<Patient> list) {
      _patientsById.assignAll({for (final p in list) p.id: p});
      _filterPatients();
    });
    ever(searchQuery, (_) => _filterPatients());

    // Per-patient streams are bound by PatientSessionController, one set per
    // open chart. Rebinding a single shared set here is exactly what made a
    // second open patient clobber the first.
  }

  void _bindDataStreams() {
    _streamsBound = true;
    // Note: allEncounters delegates to DashboardController to avoid a duplicate
    // Realtime channel streaming every encounter twice.
    if (!Get.isRegistered<DashboardController>()) {
      _localEncounters.bindStream(_patientRepo.getWorkingEncounters(
          DateTime.now().subtract(DashboardController.workingWindow)));
    }
    _syncReaderStreams();
    wards.bindStream(_patientRepo.getWardsStream());
    outpatientClinics.bindStream(_patientRepo.getOutpatientClinicsStream());
    serviceLines.bindStream(_patientRepo.getServiceLinesStream());
    // Into the catalogue first, so whatever rebuilds on the list reads the
    // definitions it describes.
    clinicalModules.bindStream(
      _patientRepo.getClinicalModulesStream().map((rows) {
        ClinicalModuleCatalog.load(rows);
        return rows;
      }),
    );
    erRooms.bindStream(_patientRepo.getErRoomsStream());
    fluidProducts.bindStream(_patientRepo.getFluidProductsStream());
    noteTypes.bindStream(_patientRepo.getClinicalNoteTypesStream());
    checkpointForms.bindStream(_patientRepo.getCheckpointFormsStream());
    consentTemplates.bindStream(_patientRepo.getConsentTemplatesStream());
    drugProducts.bindStream(_patientRepo.getDrugProductsStream());
    drugs.bindStream(_patientRepo.getDrugsStream());
    allergens.bindStream(_patientRepo.getAllergensStream());
    allergenCrossRules.bindStream(_patientRepo.getAllergenCrossReactivityStream());
    drugProductAllergens.bindStream(_patientRepo.getDrugProductAllergensStream());
    drugAllergens.bindStream(_patientRepo.getDrugAllergensStream());
    everAll(
      [allergens, allergenCrossRules, drugProductAllergens, drugAllergens, drugProducts],
      (_) => _allergyCatalog = null,
    );
    presentingComplaints.bindStream(_patientRepo.getPresentingComplaintsStream());
    complaintModuleLinks.bindStream(_patientRepo.getComplaintModuleLinksStream());
    everAll(
      [presentingComplaints, complaintModuleLinks],
      (_) => _complaintCatalog = null,
    );
    labCatalog.bindStream(_patientRepo.getLabCatalogStream(activeOnly: false));
    imagingCatalog.bindStream(_patientRepo.getImagingCatalogStream(activeOnly: false));
    _feedLexicon();
  }

  /// The hospital-wide lists whose rows depend on who is reading, each with
  /// the permissions that let a reader see it at all - the same ones the
  /// database asks (20261025100000-20261028100000).
  ///
  /// Patients and orders name none: anybody may hold the list, and the
  /// database narrows it to what the reader's department works on. The physiotherapy and MHPSS caseloads are
  /// their teams' as well as the chart's; the MHPSS one also differs between
  /// two readers who may both see it, by which confidential episodes each is
  /// sealed into.
  late final List<_ReaderStream<dynamic>> _readerStreams = [
    // The register for those who may browse it; for the bench, the patients
    // its department has something on (20261029100000).
    _ReaderStream(patients, _patientRepo.getPatientsStream, feed: 'Patients'),
    _ReaderStream(allLabRequests, _patientRepo.getAllLabRequests, feed: 'Lab orders'),
    _ReaderStream(allRadiologyRequests, _patientRepo.getAllRadiologyRequests, feed: 'Imaging orders'),
    _ReaderStream(allVitals, _patientRepo.getAllVitals, feed: 'Vitals',
        readableWith: const [AppPermissions.viewPatientChart]),
    _ReaderStream(currentPregnancies, _patientRepo.getCurrentPregnanciesStream, feed: 'Pregnancies',
        readableWith: const [AppPermissions.viewPatientChart]),
    _ReaderStream(openLabours, _patientRepo.getOpenLabourRecordsStream, feed: 'Labours',
        readableWith: const [AppPermissions.viewPatientChart]),
    _ReaderStream(openStomaPathways, _patientRepo.getOpenStomaPathwaysStream, feed: 'Stoma care',
        readableWith: const [AppPermissions.viewPatientChart]),
    _ReaderStream(openStumpPathways, _patientRepo.getOpenStumpPathwaysStream, feed: 'Stump care',
        readableWith: const [AppPermissions.viewPatientChart]),
    _ReaderStream(openFractures, _patientRepo.getOpenFracturesStream, feed: 'Fractures',
        readableWith: const [AppPermissions.viewPatientChart]),
    _ReaderStream(pinnedFixations, _patientRepo.getPinnedFixationsStream, feed: 'Pin sites',
        readableWith: const [AppPermissions.viewPatientChart]),
    _ReaderStream(openModuleEpisodes, _patientRepo.getOpenModuleEpisodesStream, feed: 'Clinical modules',
        readableWith: const [AppPermissions.viewPatientChart]),
    _ReaderStream(openPhysioEpisodes, _patientRepo.getOpenPhysioEpisodesStream, feed: 'Physiotherapy caseload',
        readableWith: const [
          AppPermissions.viewPatientChart,
          AppPermissions.accessPhysioPortal,
          AppPermissions.recordPhysioSession,
        ]),
    _ReaderStream(openMhpssEpisodes, _patientRepo.getOpenMhpssEpisodesStream, feed: 'MHPSS caseload',
        readableWith: const [
          AppPermissions.viewPatientChart,
          AppPermissions.accessMhpssPortal,
          AppPermissions.recordMhpssSession,
        ]),
  ];

  /// Who the reader streams were last opened for.
  String? _reader;

  /// Open each reader stream the signed-in user may read, close and empty
  /// each one they may not, and reopen them all for a new reader.
  ///
  /// Reopened, not kept, when the reader changes: a stream's first rows are
  /// selected under whoever was signed in when it opened, so on a shared
  /// tablet a doctor taking over from a technician would otherwise inherit
  /// the technician's empty or lab-only lists, and a technician taking over
  /// from a doctor the doctor's full ones. With no AuthController registered
  /// - a test that signs nobody in - every stream opens, as it always did.
  void _syncReaderStreams() {
    if (!_streamsBound) return;
    final auth =
        Get.isRegistered<AuthController>() ? Get.find<AuthController>() : null;
    final reader = auth?.user.value?.uid ?? '';
    final newReader = reader != _reader;
    _reader = reader;
    for (final stream in _readerStreams) {
      final may = auth == null ||
          stream.readableWith.isEmpty ||
          stream.readableWith.any(auth.can);
      if (!newReader && may == stream.isOpen) continue;
      stream.close();
      if (may) stream.start();
    }
  }

  @override
  void onClose() {
    for (final stream in _readerStreams) {
      stream.close();
    }
    super.onClose();
  }

  /// Teaches the note composer's spellcheck the formulary and catalogs this
  /// controller already streams, so a drug added to the formulary is never
  /// underlined. An empty list leaves the built-in seed in place.
  void _feedLexicon() {
    if (!Get.isRegistered<LexiconService>()) return;
    final lexicon = Get.find<LexiconService>();
    ever(drugProducts, (List<DrugProduct> products) {
      lexicon.setLiveTerms('drugs', [
        for (final p in products) ...[p.genericName, if (p.brandName != null) p.brandName!],
      ]);
    });
    ever(allergens, (List<Allergen> list) {
      if (list.isEmpty) return;
      lexicon.setLiveTerms('allergens', [
        for (final a in list) ...[a.name, ...a.synonyms],
      ]);
    });
    ever(labCatalog, (List<LabTest> tests) {
      if (tests.isEmpty) return;
      lexicon.setLiveTerms('labs', [
        for (final t in tests) ...[t.name, for (final c in t.components) c.name],
      ]);
    });
  }

  /// Ensure an open chart exists for [patientId].
  ///
  /// Retained for call sites not yet migrated to `PatientScope.of(context)`.
  /// It deliberately does **not** change which chart is focused: focus follows
  /// the router location, via TabsController, and nothing else. Once tabs keep
  /// background charts mounted, a rebuild of a background patient screen would
  /// otherwise steal focus and point every `selected*` shim at the wrong
  /// patient — the exact hazard in docs/patient-tabs-design.md §5.1.
  Future<void> selectPatientById(String patientId) async {
    Get.find<PatientSessionRegistry>().session(patientId);
  }

  /// Publish [patient] into the shared corpus, inserting or replacing.
  ///
  /// Used by a chart session that had to fetch a patient the directory had not
  /// loaded yet, so the record is available everywhere after one round trip.
  void mergePatient(Patient patient) {
    final idx = patients.indexWhere((p) => p.id == patient.id);
    if (idx >= 0) {
      patients[idx] = patient;
    } else {
      patients.insert(0, patient);
    }
    patients.refresh();
    _filterPatients();
  }

  Future<void> filterPatients() => _filterPatients();

  Future<void> _filterPatients() async {
    final query = searchQuery.value.toLowerCase().trim();
    // Exclude casualties created through rapid intake from the regular patient directory
    final visiblePatients = patients.where((p) => !p.createdViaRapidIntake).toList();
    if (query.isEmpty) {
      filteredPatients.assignAll(visiblePatients);
    } else if (visiblePatients.length > 30) {
      final list = visiblePatients;
      final filtered = await runOffThread(() {
        return list.where((p) => p.matchesSearch(query)).toList();
      });
      filteredPatients.assignAll(filtered);
    } else {
      filteredPatients.assignAll(
        visiblePatients.where((p) => p.matchesSearch(query)),
      );
    }
  }

  Future<Patient?> registerPatient({
    required String name,
    required DateTime dateOfBirth,
    required String nationalId,
    required Gender gender,
    required List<String> phoneNumbers,
    String? createdBy,
    bool isUnidentified = false,
    bool dobIsEstimated = false,
    String? unidentifiedLabel,
    bool createdViaRapidIntake = false,
  }) async {
    try {
      isLoading.value = true;

      final authService =
          Get.isRegistered<AuthService>() ? Get.find<AuthService>() : null;
      final effectiveCreatedBy = createdBy ?? authService?.currentUser?.uid;

      final newPatient = Patient.create(
        name: name,
        dateOfBirth: dateOfBirth,
        nationalId: nationalId,
        gender: gender,
        phoneNumbers: phoneNumbers,
        // No blood group: a grouping from a named specimen sets it
        // (record_blood_group); the database ignores one typed here.
        createdBy: effectiveCreatedBy,
        isUnidentified: isUnidentified,
        dobIsEstimated: dobIsEstimated,
        unidentifiedLabel: unidentifiedLabel,
        createdViaRapidIntake: createdViaRapidIntake,
      );

      final patientId = await _patientRepo.addPatient(newPatient);

      // Immediately add to reactive local state. When the stream has already
      // delivered the row, it is the server's - with the record number the
      // database issued - and the local copy, which has none, must not
      // replace it.
      final existingIndex = patients.indexWhere((p) => p.id == patientId);
      final registered = existingIndex >= 0
          ? patients[existingIndex]
          : newPatient.copyWith(id: patientId);
      if (existingIndex < 0) {
        patients.insert(0, registered);
      }
      patients.refresh();
      _filterPatients();
      // Deliberately does not select the new patient. Selection follows the
      // router location now, and writing it here would land in whichever chart
      // happens to be focused — registering a patient while reading another
      // one's notes would overwrite that chart's patient.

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

  /// Registers an unknown patient; the database names them after a
  /// never-reused alias ("Unknown 0154") and issues the MRN.
  Future<Patient?> registerUnidentifiedPatient({
    required Gender gender,
    required int ageYears,
    String? description,
    String? reservedMrn,
  }) async {
    try {
      isLoading.value = true;
      final registered = await _patientRepo.registerUnidentifiedPatient(
        gender: gender,
        ageYears: ageYears,
        description: description,
        reservedMrn: reservedMrn,
      );
      if (!patients.any((p) => p.id == registered.id)) {
        patients.insert(0, registered);
      }
      patients.refresh();
      _filterPatients();
      _showNotification('Patient Registered', registered.name);
      return registered;
    } catch (e) {
      _showNotification('Registration Failed', e.toString());
      return null;
    } finally {
      isLoading.value = false;
    }
  }

  /// The identity awaiting a second check for [patientId], if any.
  Future<PatientIdentityProposal?> pendingIdentityProposal(String patientId) =>
      _patientRepo.getPendingIdentityProposal(patientId);

  /// Whose a scanned or typed code is (MRN, retired MRN, alias, tag).
  Future<List<PatientCodeMatch>> findPatientsByCode(String code) =>
      _patientRepo.findPatientsByCode(code);

  /// Records that may be the same person as [patientId].
  Future<List<IdentityCandidate>> identityCandidates(String patientId) =>
      _patientRepo.getIdentityCandidates(patientId);

  /// The merge that closed [sourcePatientId], while it can be undone.
  Future<PatientMerge?> undoableMerge(String sourcePatientId) => _patientRepo.getUndoableMerge(sourcePatientId);

  /// Undoes [merge] (administrators only). The record that went reopens at
  /// once here; its rows come back with the live feeds.
  Future<Map<String, dynamic>> unmergePatients(PatientMerge merge, {required String reason}) async {
    final result = await _patientRepo.unmergePatients(merge.id, reason: reason);
    final source = patients.firstWhereOrNull((p) => p.id == merge.sourcePatientId);
    if (source != null) {
      mergePatient(Patient.fromMap({
        ...source.toMap(),
        'is_merged': false,
        'merged_into_id': null,
        'merged_at': null,
        'merged_by_id': null,
        'merge_notes': null,
      }, docId: source.id));
    }
    return result;
  }

  /// Looks again for [patientId]'s possible matches.
  Future<int> findIdentityCandidates(String patientId) => _patientRepo.findIdentityCandidates(patientId);

  /// "Not the same person". With nothing else open, both records go back
  /// to Unidentified; the live feed brings that, and this says it at once.
  Future<void> dismissIdentityCandidate(IdentityCandidate candidate, {required String note}) async {
    await _patientRepo.dismissIdentityCandidate(candidate.id, note: note);
    for (final id in [candidate.unknownPatientId, candidate.candidatePatientId]) {
      final left = await _patientRepo.getIdentityCandidates(id);
      if (left.isEmpty) {
        _patchLocalPatient(id, (p) => p.identityStatus == PatientIdentityStatus.suspected
            ? p.copyWith(identityStatus: PatientIdentityStatus.unidentified, updatedAt: DateTime.now())
            : p);
      }
    }
  }

  void _patchLocalPatient(String id, Patient Function(Patient p) change) {
    final current = patients.firstWhereOrNull((p) => p.id == id);
    if (current == null) return;
    // An open chart's session adopts the change from [patients].
    mergePatient(change(current));
  }

  /// Enters who an unknown patient is; they then await a second check.
  /// Throws with the database's reason when it refuses.
  Future<void> proposePatientIdentity({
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
    await _patientRepo.proposePatientIdentity(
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
    _patchLocalPatient(patientId, (p) => p.copyWith(
          identityStatus: PatientIdentityStatus.verificationPending,
          updatedAt: DateTime.now(),
        ));
  }

  /// A second person confirms [proposal]: the same record takes the name.
  Future<void> confirmPatientIdentity(PatientIdentityProposal proposal, {String? note}) async {
    await _patientRepo.confirmPatientIdentity(proposal.id, note: note);
    _patchLocalPatient(proposal.patientId, (p) => p.copyWith(
          name: proposal.name,
          dateOfBirth: proposal.dateOfBirth,
          dobIsEstimated: proposal.dobIsEstimated,
          gender: proposal.gender,
          nationalId: proposal.nationalId ?? p.nationalId,
          phoneNumbers: {...p.phoneNumbers, ...proposal.phoneNumbers}.toList(),
          isUnidentified: false,
          identityStatus: PatientIdentityStatus.confirmed,
          identifiedAt: DateTime.now(),
          createdViaRapidIntake: false,
          updatedAt: DateTime.now(),
        ));
  }

  /// Rejects [proposal], or withdraws it when the proposer does.
  Future<void> rejectPatientIdentity(
    PatientIdentityProposal proposal, {
    required String reason,
    bool disputed = false,
  }) async {
    await _patientRepo.rejectPatientIdentity(proposal.id, reason: reason, disputed: disputed);
    _patchLocalPatient(proposal.patientId, (p) => p.copyWith(
          identityStatus: disputed ? PatientIdentityStatus.disputed : PatientIdentityStatus.unidentified,
          updatedAt: DateTime.now(),
        ));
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
  String getNextVisitSequence(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = (date.year % 100).toString().padLeft(2, '0');
    final datePrefix = '$day.$month.$year.';

    int maxSeq = 0;
    for (final enc in allEncounters) {
      final visitId = enc.visitId;
      if (visitId != null && visitId.isNotEmpty && visitId.startsWith(datePrefix)) {
        final parts = visitId.split('.');
        final seqNum = int.tryParse(parts.last);
        if (seqNum != null && seqNum > maxSeq) {
          maxSeq = seqNum;
        }
      }
    }

    final nextSeq = maxSeq + 1;
    return nextSeq.toString().padLeft(3, '0');
  }

  /// Generates full Visit ID string (e.g. "31.07.26.001") for the given date.
  String generateNextVisitId(DateTime date) {
    final day = date.day.toString().padLeft(2, '0');
    final month = date.month.toString().padLeft(2, '0');
    final year = (date.year % 100).toString().padLeft(2, '0');
    final seq = getNextVisitSequence(date);
    return '$day.$month.$year.$seq';
  }

  /// Shows a visit just saved at once, before the live list brings it.
  /// The database numbers a visit saved without an Visit ID
  /// (encounters_take_visit_id); the live list brings the number.
  void _keepSavedEncounter(ClinicalService saved) {
    final allIdx = allEncounters.indexWhere((e) => e.id == saved.id);
    if (allIdx >= 0) {
      allEncounters[allIdx] = saved;
    } else {
      allEncounters.insert(0, saved);
    }
    allEncounters.refresh();

    if (selectedPatient.value?.id == saved.patientId) {
      final selIdx = selectedPatientEncounters.indexWhere((e) => e.id == saved.id);
      if (selIdx >= 0) {
        selectedPatientEncounters[selIdx] = saved;
      } else {
        selectedPatientEncounters.insert(0, saved);
      }
      selectedPatientEncounters.refresh();
    }
  }

  /// Marks a booked admission arrived, now by the database's clock, into
  /// [wardId] and [bed] or those it was booked with (check_in_admission).
  /// Throws when refused - a bed taken, the patient already in one.
  Future<void> checkInAdmission({
    required String encounterId,
    String? wardId,
    String? bed,
  }) async {
    try {
      await _patientRepo.checkInAdmission(encounterId: encounterId, wardId: wardId, bed: bed);
      _mergeEncounterChanges(encounterId, {
        'isAdmissionScheduled': false,
        'admissionDateTime': DateTime.now().toUtc().toIso8601String(),
        'wardId': ?wardId,
        'wardNumber': ?wardId,
        if (WardBoard.normaliseBed(bed) case final b?) 'bedNumber': b,
      });
      _showNotification('Checked in', 'The patient is in their bed.');
    } catch (e) {
      _showNotification('Not checked in', '$e'.replaceFirst('Bad state: ', ''));
      rethrow;
    }
  }

  /// Moves a patient in a bed to [bed] on [wardId], keeping the move
  /// (move_bed). Says so either way; throws when refused, so the dialog
  /// stays open.
  Future<void> moveBed({
    required String encounterId,
    required String wardId,
    String? bed,
    String? reason,
  }) async {
    try {
      await _patientRepo.moveBed(encounterId: encounterId, wardId: wardId, bed: bed, reason: reason);
      final placed = WardBoard.normaliseBed(bed);
      _mergeEncounterChanges(encounterId, {'wardId': wardId, 'wardNumber': wardId, 'bedNumber': placed});
      final ward = wards.firstWhereOrNull((w) => w.id == wardId);
      _showNotification(
        'Moved',
        '${ward?.name ?? 'Ward'}${placed == null ? ', no bed yet' : (placed == WardBoard.overflow ? ', overflow' : ', bed $placed')}.',
      );
    } catch (e) {
      _showNotification('Not moved', '$e'.replaceFirst('Bad state: ', ''));
      rethrow;
    }
  }

  /// Records that the signed-in clinician has seen the patient of an open
  /// ER visit (mark_er_seen): the door-to-doctor time.
  Future<void> markErSeen(String encounterId) async {
    try {
      await _patientRepo.markErSeen(encounterId);
      final now = DateTime.now();
      final user = Get.isRegistered<AuthController>() ? Get.find<AuthController>().user.value : null;
      for (final list in [allEncounters, if (Get.isRegistered<PatientSessionRegistry>()) selectedPatientEncounters]) {
        final i = list.indexWhere((e) => e.id == encounterId);
        if (i != -1 && list[i].seenAt == null) {
          list[i] = list[i].copyWith(seenAt: now, seenBy: user?.uid, seenByName: user?.name);
          list.refresh();
        }
      }
    } catch (e) {
      _showNotification('Not recorded', '$e'.replaceFirst('Bad state: ', ''));
      rethrow;
    }
  }

  /// Moves an open ER visit to [roomId] (null: not assigned) and keeps the
  /// move (move_er_room). [ErRoomFull] is passed on without a toast: the
  /// desk is asked whether to move the patient there anyway.
  Future<void> moveErRoom({
    required String encounterId,
    required String? roomId,
    String? reason,
    bool allowFull = false,
  }) async {
    try {
      await _patientRepo.moveErRoom(
        encounterId: encounterId,
        roomId: roomId,
        reason: reason,
        allowFull: allowFull,
      );
      _mergeEncounterChanges(encounterId, {'erRoomId': roomId});
      final room = erRooms.firstWhereOrNull((r) => r.id == roomId);
      _showNotification('Moved', room == null ? 'Not assigned to a room.' : 'Now in ${room.label}.');
    } on ErRoomFull {
      rethrow;
    } catch (e) {
      _showNotification('Not moved', '$e'.replaceFirst('Bad state: ', ''));
      rethrow;
    }
  }

  /// Registers an ER visit with the vitals and measurements taken at the
  /// desk, all in one save (start_er_visit). [OpenErVisitExists] is passed
  /// on without a toast: the desk asks whether to open that visit instead.
  Future<String> startErVisit({
    required ClinicalService visit,
    VitalEntry? vitals,
    AnthropometricMeasurement? measurement,
    bool secondVisit = false,
    List<EncounterComplaint> complaints = const [],
    List<ClinicalModule> complaintModules = const [],
  }) async {
    try {
      isLoading.value = true;
      final id = await _patientRepo.startErVisit(
        visit: visit,
        vitals: vitals,
        measurement: measurement,
        secondVisit: secondVisit,
        complaints: complaints,
        complaintModules: complaintModules,
      );
      // The line as the server composes it, until the visit's row arrives.
      final line = complaints.isEmpty
          ? visit.chiefComplaint
          : EncounterComplaint.summaryLine(complaints, complaintCatalog);
      _keepSavedEncounter(visit.copyWith(id: id, type: ServiceType.er, chiefComplaint: line));
      _showNotification('ER visit started', 'The patient is on the ER board.');
      return id;
    } on OpenErVisitExists {
      rethrow;
    } catch (e) {
      _showNotification(
        'ER visit not started',
        '$e'.replaceFirst('Bad state: ', ''),
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  Future<String> addEncounter(ClinicalService encounter) async {
    try {
      isLoading.value = true;
      final id = await _patientRepo.addEncounter(encounter);
      _keepSavedEncounter(encounter.copyWith(id: id));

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
      final id = await _patientRepo.addEncounter(encounter);
      _keepSavedEncounter(encounter.copyWith(id: id));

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

  /// Saves what [updated] changes from [before] - the copy the edit began
  /// from - and nothing else, so a field somebody else changed since is
  /// kept (ClinicalService.changesFrom). A triage change goes through
  /// [retriageEncounter] with [triageReason], which keeps the history.
  ///
  /// Throws when the save is refused, after saying so: the caller keeps
  /// the form open rather than dropping what was typed.
  Future<void> updateEncounter(
    ClinicalService updated, {
    required ClinicalService before,
    String? triageReason,
  }) async {
    final changes = updated.changesFrom(before);
    changes.remove('triageLevel');
    final triageChanged = updated.triageLevel != before.triageLevel;
    if (changes.isEmpty && !triageChanged) return;
    try {
      isLoading.value = true;
      if (changes.isNotEmpty) {
        await _patientRepo.patchEncounter(updated.id, changes);
        _mergeEncounterChanges(updated.id, changes);
      }
      if (triageChanged && updated.triageLevel != null) {
        await retriageEncounter(
          encounterId: updated.id,
          newLevel: updated.triageLevel!,
          reason: triageReason,
        );
      }
      _showNotification(
        'Success',
        'Clinical encounter updated successfully',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update encounter: ${'$e'.replaceFirst('Bad state: ', '')}',
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Applies saved [changes] to the copies held here, keeping every other
  /// field as the live copy has it.
  void _mergeEncounterChanges(String id, Map<String, dynamic> changes) {
    ClinicalService merged(ClinicalService current) => ClinicalService.fromMap(
          {...current.toMap(), ...changes},
          docId: id,
        ).copyWith(moduleReasons: current.moduleReasons);
    final encIdx = allEncounters.indexWhere((e) => e.id == id);
    if (encIdx != -1) {
      allEncounters[encIdx] = merged(allEncounters[encIdx]);
      allEncounters.refresh();
    }
    if (!Get.isRegistered<PatientSessionRegistry>()) return;
    final selIdx = selectedPatientEncounters.indexWhere((e) => e.id == id);
    if (selIdx != -1) {
      selectedPatientEncounters[selIdx] = merged(selectedPatientEncounters[selIdx]);
      selectedPatientEncounters.refresh();
    }
  }

  Future<void> retriageEncounter({
    required String encounterId,
    required ErTriageLevel newLevel,
    String? reason,
  }) async {
    try {
      isLoading.value = true;
      await _patientRepo.retriageEncounter(
        encounterId: encounterId,
        newLevel: newLevel,
        reason: reason,
      );
      final encIdx = allEncounters.indexWhere((e) => e.id == encounterId);
      if (encIdx != -1) {
        allEncounters[encIdx] =
            allEncounters[encIdx].copyWith(triageLevel: newLevel);
        allEncounters.refresh();
      }
      if (Get.isRegistered<PatientSessionRegistry>()) {
        final selIdx =
            selectedPatientEncounters.indexWhere((e) => e.id == encounterId);
        if (selIdx != -1) {
          selectedPatientEncounters[selIdx] =
              selectedPatientEncounters[selIdx].copyWith(triageLevel: newLevel);
          selectedPatientEncounters.refresh();
        }
      }
      _showNotification(
        'Success',
        'Triage priority updated to ${newLevel.shortName}',
      );
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update triage priority: $e',
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  /// Merges [sourcePatientId] into [targetPatientId] (merge_patient only;
  /// [reason] required). Throws with the database's reason when refused;
  /// the dialog shows it.
  Future<Map<String, dynamic>> mergePatients({
    required String sourcePatientId,
    required String targetPatientId,
    required String reason,
  }) async {
    try {
      isLoading.value = true;
      final result = await _patientRepo.mergePatients(
        sourcePatientId: sourcePatientId,
        targetPatientId: targetPatientId,
        reason: reason,
      );

      // Re-point local in-memory patients
      final sIdx = patients.indexWhere((p) => p.id == sourcePatientId);
      if (sIdx != -1) {
        patients[sIdx] = patients[sIdx].copyWith(
          isMerged: true,
          mergedIntoId: targetPatientId,
          mergedAt: DateTime.now(),
          mergeNotes: reason.trim(),
        );
        patients.refresh();
      }

      // Re-point in-memory encounters
      for (int i = 0; i < allEncounters.length; i++) {
        if (allEncounters[i].patientId == sourcePatientId) {
          allEncounters[i] =
              allEncounters[i].copyWith(patientId: targetPatientId);
        }
      }
      allEncounters.refresh();
      return result;
    } finally {
      isLoading.value = false;
    }
  }

  /// Attaches or detaches this chart's clinical modules; [modules] null puts
  /// it back to following its service line.
  ///
  /// Goes through the narrow writer rather than [updateEncounter]: a whole-row
  /// update cannot express the clear, and it would needlessly re-fire the
  /// trigger that derives `is_outlier`.
  ///
  /// A set the chart already holds may name modules nobody can see here - a
  /// switched-off one, one this build does not know, one the line brought
  /// that does not run on this kind of visit. Every caller builds [modules]
  /// from what it can see (on [patient]'s chart, when given), so those are
  /// carried over: taking a visible module off must not silently take a
  /// hidden one with it.
  ///
  /// A module added is recorded as coming from [source]; one taken off is
  /// recorded as removed, so neither the line nor a suggestion brings it
  /// back. [reason] is kept with each module added - required where the
  /// module is not usually for this patient. The database writes the change
  /// to the audit trail.
  Future<void> setEncounterModules(
    ClinicalService encounter,
    List<ClinicalModule> modules, {
    ModuleSource source = ModuleSource.manual,
    Patient? patient,
    String? reason,
  }) async {
    final shown = patient != null
        ? modulesFor(encounter, patient).toSet()
        : null;
    final hidden = (encounter.modules ?? const <ClinicalModule>[]).where((m) =>
        !modules.contains(m) &&
        (shown != null
            ? !shown.contains(m)
            : !m.definition.isOffered ||
                !m.definition.supportsService(encounter.type)));
    final next = [...modules, ...hidden];

    final sources = Map<String, ModuleSource>.of(encounter.moduleSources);
    for (final m in modules) {
      // On a chart that followed its line live, what it already showed came
      // from the line or the record, not from this call.
      final had = sources[m.wire] ??
          (encounter.modules == null && (shown?.contains(m) ?? false)
              ? moduleSourceOf(encounter, m)
              : null);
      sources[m.wire] =
          (had == null || had == ModuleSource.removed) ? source : had;
    }
    for (final key in sources.keys.toList()) {
      if (!next.any((m) => m.wire == key)) sources[key] = ModuleSource.removed;
    }
    // A chart that followed its line live: what it showed and lost is a
    // removal too, or the next read would put it straight back.
    if (encounter.modules == null && patient != null) {
      for (final m in modulesFor(encounter, patient)) {
        if (!next.contains(m)) sources[m.wire] = ModuleSource.removed;
      }
    }

    final before = encounter.modules ?? const <ClinicalModule>[];
    final reasons = {
      for (final e in encounter.moduleReasons.entries)
        if (next.any((m) => m.wire == e.key)) e.key: e.value,
      if (reason != null && reason.trim().isNotEmpty)
        for (final m in next)
          if (!before.contains(m)) m.wire: reason.trim(),
    };

    try {
      await _patientRepo.setEncounterModules(
          encounter.id, next, sources, reasons);
      final updated = encounter.copyWith(
          modules: next, moduleSources: sources, moduleReasons: reasons);
      final encIdx = allEncounters.indexWhere((e) => e.id == encounter.id);
      if (encIdx != -1) {
        allEncounters[encIdx] = updated;
        allEncounters.refresh();
      }
      final selIdx =
          selectedPatientEncounters.indexWhere((e) => e.id == encounter.id);
      if (selIdx != -1) {
        selectedPatientEncounters[selIdx] = updated;
        selectedPatientEncounters.refresh();
      }
    } catch (e) {
      _showNotification('Error', 'Failed to change the modules: $e');
    }
  }

  // --- Service lines and ER rooms -----------------------------------------

  MasterDataAuditEvent _masterDataAudit(String action, String reason) {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    return MasterDataAuditEvent(
      eventId: 'audit_${DateTime.now().millisecondsSinceEpoch}',
      timestamp: DateTime.now(),
      userId: user?.uid ?? 'system',
      userName: user?.name ?? 'System',
      action: action,
      reason: reason,
    );
  }

  /// Creates [line] when it has no id yet, otherwise updates it. Returns
  /// whether it was saved.
  Future<bool> saveServiceLine(ServiceLine line, {String? reason}) async {
    final isNew = line.id.isEmpty;
    final audit = _masterDataAudit(
      isNew ? 'create' : 'update',
      reason ?? (isNew ? 'Service line created' : 'Service line details updated'),
    );
    final toSave = line.copyWith(history: [...line.history, audit]);
    try {
      isLoading.value = true;
      if (isNew) {
        final id = await _patientRepo.addServiceLine(toSave);
        _upsertLocal(serviceLines, toSave.copyWith(id: id), (l) => l.id == id);
      } else {
        await _patientRepo.updateServiceLine(toSave);
        _upsertLocal(serviceLines, toSave, (l) => l.id == line.id);
      }
      _showNotification('Success', 'Service line "${line.name}" saved');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to save service line: $e');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  // --- Clinical modules (20261125200000) ----------------------------------

  /// The catalogue row for [module]: its own once there is one, otherwise
  /// one built from its definition (a built-in before the catalogue loads).
  ClinicalModuleRecord clinicalModuleRecordFor(ClinicalModule module) {
    final row = ClinicalModuleCatalog.recordOf(module);
    if (row != null) return row;
    final def = module.definition;
    return ClinicalModuleRecord(
      key: module.wire,
      name: def.displayName,
      description: def.description,
      icon: def.iconKey,
      services: def.supportedServices,
      genders: def.genders,
      isBuiltIn: module.isBuiltIn,
      isActive: def.isActive,
      sortOrder: def.sortOrder,
    );
  }

  /// Adds [module] when [isNew], otherwise updates it. Returns whether it
  /// was saved.
  Future<bool> saveClinicalModule(
    ClinicalModuleRecord module, {
    required bool isNew,
    String? reason,
  }) async {
    final audit = _masterDataAudit(
      isNew ? 'create' : 'update',
      reason ?? (isNew ? 'Clinical module created' : 'Clinical module details updated'),
    );
    final toSave = module.copyWith(history: [...module.history, audit]);
    try {
      isLoading.value = true;
      if (isNew) {
        await _patientRepo.addClinicalModule(toSave);
      } else {
        await _patientRepo.updateClinicalModule(toSave);
      }
      _upsertLocal(clinicalModules, toSave, (m) => m.key == module.key);
      ClinicalModuleCatalog.load(clinicalModules);
      clinicalModules.refresh();
      _showNotification('Success', 'Clinical module "${module.name}" saved');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to save the clinical module: $e');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Switches [module] on or off at this facility. Off hides it everywhere
  /// and loses nothing: charts and lines keep naming it.
  Future<bool> setClinicalModuleActive(
    ClinicalModuleRecord module,
    bool active, {
    String? reason,
  }) =>
      saveClinicalModule(
        module.copyWith(isActive: active),
        isNew: false,
        reason: reason ??
            (active ? 'Clinical module switched on' : 'Clinical module switched off'),
      );

  Future<void> setServiceLineActive(ServiceLine line, bool active, {String? reason}) async {
    final audit = _masterDataAudit(
      active ? 'reactivate' : 'archive',
      reason ?? (active ? 'Service line reactivated' : 'Archived via administrative action'),
    );
    final updated = line.copyWith(isActive: active, history: [...line.history, audit]);
    try {
      isLoading.value = true;
      await _patientRepo.updateServiceLine(updated);
      _upsertLocal(serviceLines, updated, (l) => l.id == line.id);
      _showNotification(
        active ? 'Service Line Reactivated' : 'Service Line Archived',
        '"${line.name}" is now ${active ? 'active' : 'archived'}',
      );
    } catch (e) {
      _showNotification('Error', 'Failed to update service line: $e');
    } finally {
      isLoading.value = false;
    }
  }

  /// Creates [room] when it has no id yet, otherwise updates it. Returns
  /// whether it was saved.
  Future<bool> saveErRoom(ErRoom room, {String? reason}) async {
    final isNew = room.id.isEmpty;
    final audit = _masterDataAudit(
      isNew ? 'create' : 'update',
      reason ?? (isNew ? 'ER room created' : 'ER room details updated'),
    );
    final toSave = room.copyWith(history: [...room.history, audit]);
    try {
      isLoading.value = true;
      if (isNew) {
        final id = await _patientRepo.addErRoom(toSave);
        _upsertLocal(erRooms, toSave.copyWith(id: id), (r) => r.id == id);
      } else {
        await _patientRepo.updateErRoom(toSave);
        _upsertLocal(erRooms, toSave, (r) => r.id == room.id);
      }
      _showNotification('Success', 'ER room "${room.name}" saved');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to save ER room: $e');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> setErRoomActive(ErRoom room, bool active, {String? reason}) async {
    final audit = _masterDataAudit(
      active ? 'reactivate' : 'archive',
      reason ?? (active ? 'ER room reactivated' : 'Archived via administrative action'),
    );
    final updated = room.copyWith(isActive: active, history: [...room.history, audit]);
    try {
      isLoading.value = true;
      await _patientRepo.updateErRoom(updated);
      _upsertLocal(erRooms, updated, (r) => r.id == room.id);
      _showNotification(
        active ? 'ER Room Reactivated' : 'ER Room Archived',
        '"${room.name}" is now ${active ? 'active' : 'archived'}',
      );
    } catch (e) {
      _showNotification('Error', 'Failed to update ER room: $e');
    } finally {
      isLoading.value = false;
    }
  }

  /// Shows a save at once rather than waiting for the realtime echo.
  /// Adds [complaint] to the list, or saves an edit to it. The database
  /// writes the audit trail.
  Future<bool> savePresentingComplaint(
    PresentingComplaint complaint, {
    required bool isNew,
  }) async {
    try {
      isLoading.value = true;
      if (isNew) {
        await _patientRepo.addPresentingComplaint(complaint);
      } else {
        await _patientRepo.updatePresentingComplaint(complaint);
      }
      _upsertLocal(presentingComplaints, complaint, (c) => c.code == complaint.code);
      _complaintCatalog = null;
      _showNotification('Success', '"${complaint.name}" saved');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to save the complaint: $e');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// A visit's complaints, live. Each call is a new listener on the one
  /// shared query (the rows ride the encounter's channel and the latest list
  /// is replayed), so a widget keeps its stream in its State.
  Stream<List<EncounterComplaint>> encounterComplaintsOf(String encounterId) =>
      _patientRepo.getEncounterComplaintsStream(encounterId);

  /// Corrects [encounterId]'s complaints, adding the [addModules] the new
  /// complaints add.
  Future<bool> setEncounterComplaints(
    String encounterId,
    List<EncounterComplaint> complaints, {
    List<ClinicalModule> addModules = const [],
  }) async {
    try {
      isLoading.value = true;
      await _patientRepo.setEncounterComplaints(encounterId, complaints, addModules: addModules);
      _showNotification('Saved', 'The presenting complaint is corrected.');
      return true;
    } catch (e) {
      _showNotification('Not saved', '$e'.replaceFirst('Bad state: ', ''));
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  /// Replaces what [complaintCode] brings to a visit with [links].
  Future<bool> setComplaintModuleLinks(
    String complaintCode,
    List<ComplaintModuleLink> links,
  ) async {
    try {
      isLoading.value = true;
      await _patientRepo.setComplaintModuleLinks(complaintCode, links);
      complaintModuleLinks.assignAll([
        ...complaintModuleLinks.where((l) => l.complaintCode != complaintCode),
        ...links,
      ]);
      _complaintCatalog = null;
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to save what the complaint brings: $e');
      return false;
    } finally {
      isLoading.value = false;
    }
  }

  void _upsertLocal<T>(RxList<T> list, T item, bool Function(T) matches) {
    final idx = list.indexWhere(matches);
    if (idx >= 0) {
      list[idx] = item;
    } else {
      list.add(item);
    }
    list.refresh();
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

  /// A failed save is shown and rethrown, so the caller keeps its form and
  /// draft open rather than closing on a reading that was never saved.
  Future<void> addAnthropometricMeasurement(AnthropometricMeasurement measurement) async {
    var written = false;
    try {
      isLoading.value = true;
      final id = await _patientRepo.addAnthropometricMeasurement(measurement);
      written = true;
      final saved = measurement.copyWith(id: id);
      if (selectedPatient.value?.id == saved.patientId) {
        final pIdx = selectedPatientAnthropometrics.indexWhere((a) => a.id == id);
        if (pIdx >= 0) {
          selectedPatientAnthropometrics[pIdx] = saved;
        } else {
          selectedPatientAnthropometrics.insert(0, saved);
        }
        selectedPatientAnthropometrics.refresh();
      }

      if (session.boundAnthropometricsEncounterId == saved.encounterId) {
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written) return;
      _showNotification(
        'Error',
        'Failed to log anthropometrics: $e',
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateAnthropometricMeasurement(AnthropometricMeasurement measurement) async {
    var written = false;
    try {
      isLoading.value = true;
      await _patientRepo.updateAnthropometricMeasurement(measurement);
      written = true;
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written) return;
      _showNotification(
        'Error',
        'Failed to update anthropometrics: $e',
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> deleteAnthropometricMeasurement(String id) async {
    try {
      isLoading.value = true;
      await _patientRepo.deleteAnthropometricMeasurement(id);
      selectedPatientAnthropometrics.removeWhere((a) => a.id == id);
      selectedEncounterAnthropometrics.removeWhere((a) => a.id == id);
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

  MasterDataAuditEvent _fluidProductAudit(
    String action,
    String? reason, [
    Map<String, dynamic>? changes,
  ]) {
    final user = Get.isRegistered<AuthService>() ? Get.find<AuthService>().currentUser : null;
    return MasterDataAuditEvent(
      eventId: 'audit_${DateTime.now().microsecondsSinceEpoch}',
      timestamp: DateTime.now(),
      userId: user?.uid ?? 'system',
      userName: user?.name ?? 'System',
      action: action,
      reason: reason,
      changes: changes == null || changes.isEmpty ? null : changes,
    );
  }

  /// Adds [product] to the fluid formulary. Returns whether it was saved.
  Future<bool> addFluidProduct(FluidProduct product) async {
    try {
      await _patientRepo.addFluidProduct(product.copyWith(
        history: [_fluidProductAudit('create', 'Added to the fluid formulary')],
      ));
      _showNotification('Fluid Added', '"${product.name}" is now offered when prescribing.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to add "${product.name}": ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Saves an edit to a formulary fluid, recording what changed and why.
  Future<bool> updateFluidProduct(FluidProduct product, {required String reason}) async {
    final before = fluidProducts.firstWhereOrNull((p) => p.id == product.id);
    try {
      await _patientRepo.updateFluidProduct(product.copyWith(history: [
        ...product.history,
        _fluidProductAudit('update', reason, before == null ? null : product.changesFrom(before)),
      ]));
      _showNotification('Fluid Updated', '"${product.name}" updated.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to update "${product.name}": ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Adds a note type to the catalogue. Returns whether it was saved.
  Future<bool> addClinicalNoteType(ClinicalNoteTypeDefinition type) async {
    try {
      await _patientRepo.addClinicalNoteType(type);
      _showNotification('Note Type Added', '"${type.name}" is in the catalogue.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to add "${type.name}": ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Saves an edit to a catalogue note type. The code is not editable:
  /// notes carry it.
  Future<bool> updateClinicalNoteType(ClinicalNoteTypeDefinition type) async {
    try {
      await _patientRepo.updateClinicalNoteType(type);
      _showNotification('Note Type Updated', '"${type.name}" updated.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to update "${type.name}": ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Deactivates a note type - it stops being offered, notes of it stay -
  /// or reactivates it.
  Future<bool> setClinicalNoteTypeActive(
    ClinicalNoteTypeDefinition type, {
    required bool active,
  }) async {
    try {
      await _patientRepo.updateClinicalNoteType(type.copyWith(active: active));
      _showNotification(
        active ? 'Note Type Reactivated' : 'Note Type Deactivated',
        active
            ? '"${type.name}" is offered again.'
            : '"${type.name}" is no longer offered. Existing notes keep it.',
      );
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to update "${type.name}": ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Archives a formulary fluid - it stops being offered, but orders that
  /// named it keep it - or reactivates it.
  Future<bool> setFluidProductActive(
    FluidProduct product, {
    required bool active,
    required String reason,
  }) async {
    try {
      await _patientRepo.updateFluidProduct(product.copyWith(
        isActive: active,
        history: [...product.history, _fluidProductAudit(active ? 'reactivate' : 'archive', reason)],
      ));
      _showNotification(
        active ? 'Fluid Reactivated' : 'Fluid Archived',
        active
            ? '"${product.name}" is offered when prescribing again.'
            : '"${product.name}" is no longer offered when prescribing.',
      );
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to update "${product.name}": ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Writes [test] and its parameters to the laboratory catalog. Returns
  /// whether it was saved; the catalog stream carries the change back.
  Future<bool> saveLabTest(LabTest test) async {
    try {
      await _patientRepo.saveLabTest(test);
      _showNotification(
        test.id.isEmpty ? 'Test Added' : 'Test Saved',
        '${test.name} (${test.code}) is in the laboratory catalog.',
      );
      return true;
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to save ${test.name}: ${e is StateError ? e.message : e}',
      );
      return false;
    }
  }

  /// Writes [study] to the imaging catalog. Returns whether it was saved;
  /// the catalog stream carries the change back.
  Future<bool> saveImagingStudy(ImagingStudy study) async {
    try {
      await _patientRepo.saveImagingStudy(study);
      _showNotification(
        study.id.isEmpty ? 'Study Added' : 'Study Saved',
        '${study.name} is in the imaging catalog.',
      );
      return true;
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to save ${study.name}: ${e is StateError ? e.message : e}',
      );
      return false;
    }
  }

  /// Adds [drug] to the formulary, tagged with [allergenCodes]. Returns its
  /// id, or null when it was not saved.
  Future<String?> addDrug(Drug drug, {List<String>? allergenCodes}) async {
    try {
      final id = await _patientRepo.addDrug(drug.copyWith(
        history: [_fluidProductAudit('create', 'Added to the drug formulary')],
      ));
      if (allergenCodes != null && allergenCodes.isNotEmpty) {
        await _patientRepo.setDrugAllergens(id, allergenCodes);
      }
      _showNotification('Drug Added', '${drug.name.trim()} is in the formulary; add the forms you stock.');
      return id;
    } catch (e) {
      _showNotification('Error', 'Failed to add ${drug.name.trim()}: ${e is StateError ? e.message : e}');
      return null;
    }
  }

  /// Saves an edit to a drug, recording what changed and why. A new name or
  /// class reaches its products too. [allergenCodes], when given, replaces
  /// what it contains.
  Future<bool> updateDrug(Drug drug, {required String reason, List<String>? allergenCodes}) async {
    final before = drugs.firstWhereOrNull((d) => d.id == drug.id);
    try {
      final changes = before == null ? null : drug.changesFrom(before);
      final had = [...?drugAllergens[drug.id]]..sort();
      final tagsChanged =
          allergenCodes != null && had.join(',') != ([...allergenCodes]..sort()).join(',');
      // A change to the tags alone goes on the trail through
      // set_drug_allergens, not as an empty edit.
      if (!tagsChanged || changes == null || changes.isNotEmpty) {
        await _patientRepo.updateDrug(drug.copyWith(history: [
          _fluidProductAudit('update', reason, changes),
        ]));
      }
      if (tagsChanged) {
        await _patientRepo.setDrugAllergens(drug.id, allergenCodes);
      }
      _showNotification('Drug Updated', '${drug.name.trim()} updated.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to update ${drug.name.trim()}: ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Adds [product] to the drug formulary, tagged with [allergenCodes].
  /// Returns whether it was saved.
  Future<bool> addDrugProduct(DrugProduct product, {List<String>? allergenCodes}) async {
    try {
      final id = await _patientRepo.addDrugProduct(product.copyWith(
        history: [_fluidProductAudit('create', 'Added to the drug formulary')],
      ));
      if (allergenCodes != null && allergenCodes.isNotEmpty) {
        await _patientRepo.setDrugProductAllergens(id, allergenCodes);
      }
      _showNotification('Product Added', '${product.label} is now offered when prescribing.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to add ${product.label}: ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Saves an edit to a formulary product, recording what changed and why.
  /// [allergenCodes], when given, replaces its allergen tags.
  Future<bool> updateDrugProduct(
    DrugProduct product, {
    required String reason,
    List<String>? allergenCodes,
  }) async {
    final before = drugProducts.firstWhereOrNull((p) => p.id == product.id);
    try {
      final changes = before == null ? null : product.changesFrom(before);
      final had = [...?drugProductAllergens[product.id]]..sort();
      final tagsChanged =
          allergenCodes != null && had.join(',') != ([...allergenCodes]..sort()).join(',');
      // A change to the tags alone goes on the trail through
      // set_drug_product_allergens, not as an empty product edit.
      if (!tagsChanged || changes == null || changes.isNotEmpty) {
        await _patientRepo.updateDrugProduct(product.copyWith(history: [
          ...product.history,
          _fluidProductAudit('update', reason, changes),
        ]));
      }
      if (tagsChanged) {
        await _patientRepo.setDrugProductAllergens(product.id, allergenCodes);
      }
      _showNotification('Product Updated', '${product.label} updated.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to update ${product.label}: ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Lifts [product]'s controlled status, with a reason and a witness's
  /// badge-and-PIN check (release_controlled_product, 20261220200006).
  /// Returns whether it was done.
  Future<bool> releaseControlledProduct(DrugProduct product, {required String reason, required String witnessAttestationId}) async {
    try {
      await _patientRepo.db.releaseControlledProduct(product.id, reason: reason, witnessAttestationId: witnessAttestationId);
      return true;
    } catch (e) {
      _showNotification('Error', '${product.label} is still controlled: ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Adds an entry to the allergen catalog. Returns whether it was saved.
  Future<bool> addAllergen(Allergen allergen) async {
    try {
      await _patientRepo.db.addAllergen(allergen.copyWith(
        history: [_fluidProductAudit('create', 'Added to the allergen catalog').toMap()],
      ));
      _showNotification('Allergen Added', '${allergen.name} can now be recorded and matched.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to add ${allergen.name}: ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Saves an edit to a catalog entry - its name, synonyms, class, or
  /// whether it is offered - with the reason.
  Future<bool> updateAllergen(Allergen allergen, {required String reason}) async {
    try {
      await _patientRepo.db.updateAllergen(allergen.copyWith(
        history: [_fluidProductAudit('update', reason).toMap()],
      ));
      _showNotification('Allergen Updated', '${allergen.name} updated.');
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to update ${allergen.name}: ${e is StateError ? e.message : e}');
      return false;
    }
  }

  /// Archives a formulary product - it stops being offered, but orders that
  /// named it keep it - or reactivates it.
  Future<bool> setDrugProductActive(
    DrugProduct product, {
    required bool active,
    required String reason,
  }) async {
    try {
      await _patientRepo.updateDrugProduct(product.copyWith(
        isActive: active,
        history: [...product.history, _fluidProductAudit(active ? 'reactivate' : 'archive', reason)],
      ));
      _showNotification(
        active ? 'Product Reactivated' : 'Product Archived',
        active
            ? '${product.label} is offered when prescribing again.'
            : '${product.label} is no longer offered when prescribing.',
      );
      return true;
    } catch (e) {
      _showNotification('Error', 'Failed to update ${product.label}: ${e is StateError ? e.message : e}');
      return false;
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
  /// A failed save is shown and rethrown, so the caller keeps its form and
  /// draft open rather than closing on a reading that was never saved.
  Future<String?> addLabRequest(LabActionOrder request) async {
    String? written;
    try {
      isLoading.value = true;
      final requestId = await _patientRepo.addLabRequest(request);
      written = requestId;
      final saved = request.copyWith(id: requestId);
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written != null) return written;
      _showNotification(
        'Error',
        'Failed to save lab request: $e',
      );
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateLabRequest(LabActionOrder request) async {
    var written = false;
    try {
      isLoading.value = true;
      await _patientRepo.updateLabRequest(request);
      written = true;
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written) return;
      _showNotification(
        'Error',
        'Failed to update lab request: $e',
      );
      rethrow;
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
      final saved = request.copyWith(id: requestId);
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

  /// Writes [request] over its order. Returns whether it was saved: a
  /// screen holding what was typed stays open when it was not.
  Future<bool> updateRadiologyRequest(RadiologyActionOrder request) async {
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
      return true;
    } catch (e) {
      _showNotification(
        'Error',
        'Failed to update radiology request: ${e is StateError ? e.message : e}',
      );
      return false;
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

  void bindEncounterClinicalEntries(String encounterId) =>
      session.bindEncounterClinicalEntries(encounterId);

  void bindEncounterVitals(String encounterId) =>
      session.bindEncounterVitals(encounterId);

  void bindEncounterAnthropometrics(String encounterId) =>
      session.bindEncounterAnthropometrics(encounterId);

  /// A failed save is shown and rethrown, so the caller keeps its form and
  /// draft open rather than closing on a reading that was never saved.
  Future<String?> addVitalEntry(VitalEntry entry) async {
    String? written;
    try {
      isLoading.value = true;
      final id = await _patientRepo.addVitalEntry(entry);
      written = id;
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

      if (session.boundVitalsEncounterId == saved.encounterId) {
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written != null) return written;
      _showNotification('Error', 'Failed to record vitals: $e');
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateVitalEntry(VitalEntry entry) async {
    var written = false;
    try {
      isLoading.value = true;
      await _patientRepo.updateVitalEntry(entry);
      written = true;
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written) return;
      _showNotification('Error', 'Failed to update vitals: $e');
      rethrow;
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

  /// A failed save is shown and rethrown, so the caller keeps its form and
  /// draft open rather than closing on a reading that was never saved.
  Future<String?> addClinicalEntry(ClinicalEntry entry) async {
    String? written;
    try {
      isLoading.value = true;
      final id = await _patientRepo.addClinicalEntry(entry);
      written = id;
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written != null) return written;
      _showNotification('Error', 'Failed to add clinical entry: $e');
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateClinicalEntry(ClinicalEntry entry) async {
    var written = false;
    try {
      isLoading.value = true;
      await _patientRepo.updateClinicalEntry(entry);
      written = true;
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written) return;
      _showNotification('Error', 'Failed to update clinical entry: $e');
      rethrow;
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
  void bindEncounterFluidRecords(String encounterId) =>
      session.bindEncounterFluidRecords(encounterId);

  // Checkpoint forms
  void bindEncounterCheckpointResponses(String encounterId) =>
      session.bindEncounterCheckpointResponses(encounterId);

  /// A failed save is shown and rethrown, so the caller keeps its form and
  /// draft open rather than closing on a reading that was never saved.
  Future<String?> addFluidRecord(FluidRecord record) async {
    String? written;
    try {
      isLoading.value = true;
      final id = await _patientRepo.addFluidRecord(record);
      written = id;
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
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written != null) return written;
      _showNotification('Error', 'Failed to save fluid record: $e');
      rethrow;
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> updateFluidRecord(FluidRecord record) async {
    var written = false;
    try {
      isLoading.value = true;
      await _patientRepo.updateFluidRecord(record);
      written = true;
      final idx = selectedEncounterFluidRecords.indexWhere((f) => f.id == record.id);
      if (idx >= 0) {
        selectedEncounterFluidRecords[idx] = record;
        selectedEncounterFluidRecords.refresh();
      }
    } catch (e) {
      // Saved, and only the local copy failed to follow: the stream
      // brings it. Not a failure to save again, which would duplicate it.
      if (written) return;
      _showNotification('Error', 'Failed to update fluid record: $e');
      rethrow;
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

/// One of [PatientController]'s reader streams: a list, how to open it, and
/// who may read it.
class _ReaderStream<T> {
  _ReaderStream(this.target, this.open, {required this.feed, this.readableWith = const []});

  final RxList<T> target;
  final Stream<List<T>> Function() open;

  /// What the banner calls it when it fails (LiveFeeds).
  final String feed;

  /// Any one of these lets the reader see the list. Empty: anybody signed in
  /// may hold it, and the database decides which rows.
  final List<String> readableWith;

  LiveSubscription<List<T>>? _subscription;

  bool get isOpen => _subscription != null;

  /// Opened through [LiveSubscription]: a failure says so and reopens it,
  /// rather than leaving the list as it was with nothing said.
  void start() => _subscription = LiveSubscription(feed, open, target.assignAll);

  void close() {
    _subscription?.cancel();
    _subscription = null;
    target.clear();
  }
}
