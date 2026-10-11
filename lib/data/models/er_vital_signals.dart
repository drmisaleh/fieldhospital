/// Signs in a set of adult vitals that say the patient is in danger now:
/// for the triage asked as a visit starts, and for an opioid ordered into
/// shock. They are prompts beside the clinician's judgement, never a
/// triage chosen for them (an ER visit's triage is the triager's act).
///
/// Adult values, as [ClinicalThresholds] are; a child is triaged by its
/// own scale.
abstract final class ErVitalSignals {
  /// The systolic pressure of "120/80", or null.
  static int? systolic(String? bloodPressure) {
    final bp = bloodPressure?.trim();
    if (bp == null || bp.isEmpty) return null;
    return int.tryParse(bp.split('/').first.trim());
  }

  /// Heart rate over systolic pressure; 1.0 or more is shock, often before
  /// the pressure falls.
  static double? shockIndex({int? heartRate, int? systolic}) =>
      heartRate == null || systolic == null || systolic <= 0 ? null : heartRate / systolic;

  /// Whether these vitals show shock: a systolic under 90, or a shock index
  /// of 1 or more.
  static bool inShock({int? heartRate, int? systolic}) {
    if (systolic != null && systolic < 90) return true;
    final si = shockIndex(heartRate: heartRate, systolic: systolic);
    return si != null && si >= 1.0;
  }

  /// What in these vitals points to RED (immediate), in words; empty when
  /// nothing does. [avpu] is the code the vitals keep: A, V, P or U.
  static List<String> redFlags({
    int? heartRate,
    String? bloodPressure,
    int? spo2,
    int? respiratoryRate,
    String? avpu,
  }) {
    final sbp = systolic(bloodPressure);
    final lowPressure = sbp != null && sbp < 90;
    final si = shockIndex(heartRate: heartRate, systolic: sbp);
    return [
      if (lowPressure) 'Systolic $sbp',
      if (!lowPressure && si != null && si >= 1.0)
        'Shock index ${si.toStringAsFixed(1)} (HR $heartRate, systolic $sbp)',
      if (heartRate != null && (heartRate > 130 || heartRate < 40)) 'Heart rate $heartRate',
      if (spo2 != null && spo2 < 92) 'SpO2 $spo2%',
      if (respiratoryRate != null && (respiratoryRate > 30 || respiratoryRate < 10))
        'Respiratory rate $respiratoryRate',
      ?switch (avpu?.toUpperCase()) {
        'V' => 'Responds to voice only',
        'P' => 'Responds to pain only',
        'U' => 'Unresponsive',
        _ => null,
      },
    ];
  }
}
