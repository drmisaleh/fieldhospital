part of '../clinical_plan_form.dart';

/// The diagnoses an order form may offer for one encounter, gathered from
/// every place they are held: the shared [DiagnosisController] (only while it
/// holds this encounter, and this patient's chronic problems), the chart
/// session's clinical entries for this encounter, and any diagnoses the form
/// read from the database itself.
///
/// One controller serves every chart, so it is read through
/// [DiagnosisController.diagnosesOf]: reading its lists directly used to
/// offer, and pre-select as a pre-op diagnosis, another encounter's.
class PlanFormDiagnoses {
  /// This encounter's active diagnoses: the only ones a pre-op diagnosis is
  /// pre-selected from.
  final List<String> encounter;

  /// The patient's chronic problems, offered but never pre-selected.
  final List<String> chronic;

  /// Names handed in by the page, offered as they are.
  final List<String> passed;

  const PlanFormDiagnoses({
    this.encounter = const [],
    this.chronic = const [],
    this.passed = const [],
  });

  /// Everything that may be offered, each name once, this encounter's first.
  List<String> get offered => {...encounter, ...passed, ...chronic}.toList();

  static bool _isChronic(DiagnosisModel d) =>
      d.scope == DiagnosisScope.chronicProblem || d.stage == DiagnosisStage.chronicCondition;

  static PlanFormDiagnoses collect({
    required String patientId,
    required String encounterId,
    Iterable<String> passed = const [],
    Iterable<DiagnosisModel> streamed = const [],
  }) {
    final encounter = <String>{};
    final chronic = <String>{};
    void add(Set<String> into, String name) {
      final n = name.trim();
      if (n.isNotEmpty) into.add(n);
    }

    void consider(DiagnosisModel d) {
      if (d.patientId.isNotEmpty && d.patientId != patientId) return;
      if (d.encounterId == encounterId) {
        if (DiagnosisController.isActive(d)) add(encounter, d.diagnosisName);
      } else if (_isChronic(d) && DiagnosisController.isActive(d)) {
        add(chronic, d.diagnosisName);
      }
    }

    if (Get.isRegistered<DiagnosisController>()) {
      final dx = Get.find<DiagnosisController>();
      // Null until this encounter's have loaded: another chart's are not
      // this encounter's.
      for (final d in dx.diagnosesOf(encounterId) ?? const <DiagnosisModel>[]) {
        if (DiagnosisController.isActive(d)) add(encounter, d.diagnosisName);
      }
      if (dx.currentPatientId == patientId) {
        for (final d in dx.patientChronicProblems) {
          if (d.patientId.isEmpty || d.patientId == patientId) add(chronic, d.diagnosisName);
        }
      }
    }
    if (Get.isRegistered<PatientController>()) {
      try {
        for (final e in PatientScope.sessionFor(patientId).selectedEncounterClinicalEntries) {
          if (e.encounterId == encounterId &&
              e.type == ClinicalEntryType.diagnosis &&
              e.diagnosis != null) {
            add(encounter, e.diagnosis!.diagnosisName);
          }
        }
      } catch (_) {}
    }
    streamed.forEach(consider);
    final handed = <String>{};
    for (final n in passed) {
      add(handed, n);
    }
    return PlanFormDiagnoses(
      encounter: encounter.toList(),
      chronic: chronic.difference(encounter).toList(),
      passed: handed.difference(encounter).difference(chronic).toList(),
    );
  }
}
