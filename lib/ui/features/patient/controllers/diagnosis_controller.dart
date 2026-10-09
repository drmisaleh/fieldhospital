import 'dart:async';
import 'package:icrc_fieldhospital/ui/features/common/widgets/app_toast.dart';
import 'package:get/get.dart';
import '../../../../data/models/diagnosis_model.dart';
import '../../../../data/models/user_profile.dart';
import '../../../../data/services/database_service.dart';
import '../../../../data/services/live_feeds.dart';
import '../../../../data/services/service_provider.dart';
import '../../auth/controllers/auth_controller.dart';

class DiagnosisController extends GetxController {
  DatabaseService get _db => Get.find<ServiceProvider>().db;
  AuthController get _authController => Get.find<AuthController>();

  String? currentEncounterId;
  String? currentPatientId;

  final RxList<DiagnosisModel> encounterDiagnoses = <DiagnosisModel>[].obs;
  final RxList<DiagnosisModel> patientChronicProblems = <DiagnosisModel>[].obs;
  final RxBool isLoading = false.obs;

  final RxString selectedTab = 'active'.obs; // 'active', 'differential', 'chronic', 'resolved'
  final RxString searchQuery = ''.obs;
  final RxString selectedCategory = 'all'.obs;

  // Through LiveSubscription: a failed feed says so on the banner and
  // reopens, rather than showing "no diagnoses".
  LiveSubscription<List<DiagnosisModel>>? _encounterSub;
  LiveSubscription<List<DiagnosisModel>>? _patientSub;

  /// The encounter whose diagnoses [encounterDiagnoses] holds once they have
  /// arrived; null while they are loading. Observable, so a screen can tell
  /// "this encounter has none" from "still loading" or "another encounter's".
  final RxnString loadedEncounterId = RxnString();

  /// The encounter's diagnoses, or null while they are loading or the
  /// controller holds another encounter's. One controller serves every
  /// chart, so a reader must ask for its own encounter.
  List<DiagnosisModel>? diagnosesOf(String encounterId) =>
      loadedEncounterId.value == encounterId ? encounterDiagnoses.toList() : null;

  /// The patient whose chronic problems [patientChronicProblems] holds once
  /// they have arrived; null while they are loading.
  final RxnString loadedPatientId = RxnString();

  /// The patient's chronic problems, or null while they are loading or the
  /// controller holds another patient's.
  List<DiagnosisModel>? chronicProblemsOf(String patientId) =>
      loadedPatientId.value == patientId ? patientChronicProblems.toList() : null;

  /// Whether a diagnosis is one the encounter still carries: not resolved,
  /// cancelled or ruled out.
  static bool isActive(DiagnosisModel d) =>
      d.status != DiagnosisClinicalStatus.resolved &&
      d.status != DiagnosisClinicalStatus.cancelled &&
      d.status != DiagnosisClinicalStatus.ruledOut &&
      d.stage != DiagnosisStage.ruledOut &&
      d.stage != DiagnosisStage.differential;

  /// The names of [encounterId]'s active diagnoses, for a printed document.
  /// From this controller when it holds that encounter; otherwise read from
  /// the database, so a referral letter never carries another chart's.
  static Future<List<String>> activeDiagnosisNamesFor(String encounterId) async {
    if (Get.isRegistered<DiagnosisController>()) {
      final held = Get.find<DiagnosisController>().diagnosesOf(encounterId);
      if (held != null) {
        return [for (final d in held) if (isActive(d)) d.diagnosisName];
      }
    }
    final db = Get.find<ServiceProvider>().db;
    final rows = await db.getDiagnosesForEncounterStream(encounterId).first;
    return [for (final d in rows) if (isActive(d)) d.diagnosisName];
  }

  void initEncounter(String encounterId, String patientId) {
    if (currentEncounterId == encounterId && currentPatientId == patientId) return;
    currentEncounterId = encounterId;
    currentPatientId = patientId;
    loadedEncounterId.value = null;
    loadedPatientId.value = null;

    _encounterSub?.cancel();
    _patientSub?.cancel();
    // The last chart's diagnoses go with it: until this one's arrive, the
    // lists are empty rather than another patient's.
    encounterDiagnoses.clear();
    patientChronicProblems.clear();

    isLoading.value = true;

    _encounterSub = LiveSubscription('Diagnoses', () => _db.getDiagnosesForEncounterStream(encounterId), (list) {
      encounterDiagnoses.assignAll(list);
      loadedEncounterId.value = encounterId;
      isLoading.value = false;
    }, onFailure: (_) => isLoading.value = false);

    _patientSub = LiveSubscription('Problem list', () => _db.getChronicProblemsForPatientStream(patientId), (list) {
      patientChronicProblems.assignAll(list);
      loadedPatientId.value = patientId;
    });
  }

  List<DiagnosisModel> get activeDiagnoses =>
      encounterDiagnoses.where(isActive).toList();

  List<DiagnosisModel> get differentialDiagnoses {
    return encounterDiagnoses.where((d) {
      return d.stage == DiagnosisStage.differential &&
          d.status != DiagnosisClinicalStatus.ruledOut &&
          d.status != DiagnosisClinicalStatus.resolved;
    }).toList();
  }

  List<DiagnosisModel> get chronicProblems {
    final Map<String, DiagnosisModel> map = {};
    for (final d in patientChronicProblems) {
      map[d.id] = d;
    }
    for (final d in encounterDiagnoses) {
      if (d.scope == DiagnosisScope.chronicProblem || d.stage == DiagnosisStage.chronicCondition) {
        map[d.id] = d;
      }
    }
    return map.values.toList();
  }

  List<DiagnosisModel> get resolvedDiagnoses {
    return encounterDiagnoses.where((d) {
      return d.status == DiagnosisClinicalStatus.resolved ||
          d.status == DiagnosisClinicalStatus.cancelled ||
          d.status == DiagnosisClinicalStatus.ruledOut ||
          d.stage == DiagnosisStage.ruledOut;
    }).toList();
  }

  DiagnosisModel? get primaryDiagnosis {
    final active = activeDiagnoses;
    if (active.isEmpty) return null;
    return active.firstWhere(
      (d) => d.isPrimary || d.priority == DiagnosisPriority.primary,
      orElse: () => active.first,
    );
  }

  List<DiagnosisModel> get filteredDiagnoses {
    List<DiagnosisModel> source;
    switch (selectedTab.value) {
      case 'differential':
        source = differentialDiagnoses;
        break;
      case 'chronic':
        source = chronicProblems;
        break;
      case 'resolved':
        source = resolvedDiagnoses;
        break;
      case 'active':
      default:
        source = activeDiagnoses;
        break;
    }

    if (searchQuery.value.trim().isEmpty) return source;

    final q = searchQuery.value.trim().toLowerCase();
    return source.where((d) {
      return d.diagnosisName.toLowerCase().contains(q) ||
          (d.icd10Code != null && d.icd10Code!.toLowerCase().contains(q)) ||
          (d.snomedCode != null && d.snomedCode!.toLowerCase().contains(q)) ||
          (d.bodySystem != null && d.bodySystem!.toLowerCase().contains(q)) ||
          d.associatedSymptoms.any((s) => s.toLowerCase().contains(q));
    }).toList();
  }

  Future<void> addDiagnosis(DiagnosisModel diagnosis) async {
    try {
      await _db.addDiagnosis(diagnosis);
      AppToast.snackbar(
        'Diagnosis Logged',
        'Diagnosis "${diagnosis.diagnosisName}" has been successfully saved.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to save diagnosis: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> updateDiagnosisStageAndStatus(
    String diagnosisId, {
    DiagnosisStage? stage,
    DiagnosisClinicalStatus? status,
    String? note,
  }) async {
    try {
      final user = _authController.user.value;
      final userId = user?.uid ?? 'staff_1';
      final userName = user?.name ?? 'Clinician';
      final userRole = user?.role.displayName;

      await _db.updateDiagnosisLifecycle(
        diagnosisId,
        stage: stage,
        status: status,
        userId: userId,
        userName: userName,
        userRole: userRole,
        note: note,
      );
      AppToast.snackbar(
        'Status Updated',
        'Diagnosis lifecycle updated.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to update diagnosis: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> confirmDiagnosis(String id, {String? note}) async {
    await updateDiagnosisStageAndStatus(
      id,
      stage: DiagnosisStage.confirmed,
      status: DiagnosisClinicalStatus.active,
      note: note ?? 'Confirmed diagnosis after clinical review / diagnostic testing',
    );
  }

  Future<void> resolveDiagnosis(String id, {String? note}) async {
    await updateDiagnosisStageAndStatus(
      id,
      status: DiagnosisClinicalStatus.resolved,
      note: note ?? 'Diagnosis marked as resolved',
    );
  }

  Future<void> ruleOutDiagnosis(String id, {String? note}) async {
    await updateDiagnosisStageAndStatus(
      id,
      stage: DiagnosisStage.ruledOut,
      status: DiagnosisClinicalStatus.ruledOut,
      note: note ?? 'Differential diagnosis ruled out',
    );
  }

  Future<void> convertToChronicProblem(String id) async {
    try {
      final user = _authController.user.value;
      final userId = user?.uid ?? 'staff_1';
      final userName = user?.name ?? 'Clinician';
      await _db.convertEncounterToChronicProblem(id, userId, userName);
      AppToast.snackbar(
        'Problem List Updated',
        'Converted encounter diagnosis to patient problem list (chronic).',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to convert to chronic problem: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> attachChronicToEncounter(String diagnosisId) async {
    if (currentEncounterId == null) return;
    try {
      final user = _authController.user.value;
      final userId = user?.uid ?? 'staff_1';
      final userName = user?.name ?? 'Clinician';
      await _db.attachChronicProblemToEncounter(diagnosisId, currentEncounterId!, userId, userName);
      AppToast.snackbar(
        'Attached to Encounter',
        'Chronic problem attached to current encounter.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to attach chronic problem: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> linkActivityToDiagnosis(String diagnosisId, String activityType, String activityId) async {
    try {
      await _db.linkActivityToDiagnosis(diagnosisId, activityType, activityId);
      AppToast.snackbar(
        'Activity Linked',
        'Linked $activityType order to diagnosis.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to link activity: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  Future<void> deleteDiagnosis(String id) async {
    try {
      await _db.deleteDiagnosis(id);
      AppToast.snackbar(
        'Diagnosis Deleted',
        'Diagnosis record removed.',
        snackPosition: SnackPosition.BOTTOM,
      );
    } catch (e) {
      AppToast.snackbar(
        'Error',
        'Failed to delete diagnosis: $e',
        snackPosition: SnackPosition.BOTTOM,
      );
    }
  }

  @override
  void onClose() {
    _encounterSub?.cancel();
    _patientSub?.cancel();
    super.onClose();
  }
}
