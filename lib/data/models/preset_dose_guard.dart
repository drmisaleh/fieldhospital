import 'patient.dart';

// The one-tap drug presets (ER STAT, MCI, OPD) give a fixed adult dose. That
// is right for an adult and wrong for a child: morphine 5 mg, paracetamol
// 1 g. Nothing checked who the patient was. When a fixed dose is not safe as
// it stands, the preset opens the prescribing form instead, for a dose by
// weight or a different drug - never a guessed one.

/// What a preset's drug must not be given to as a fixed dose, beyond
/// childhood, which every adult preset is checked for.
enum PresetCaution {
  /// Avoided in pregnancy, or while it cannot be excluded: doxycycline,
  /// ciprofloxacin.
  notInPregnancy,
}

/// Below either, a fixed adult dose is not given: a child, or a small adult,
/// is dosed by weight.
const adultPresetMinAgeYears = 12;
const adultPresetMinWeightKg = 40.0;

/// The ages across which a pregnancy is not excluded without asking, for a
/// patient recorded as female or other.
const _childbearingYears = (from: 12, to: 50);

/// Why a fixed adult dose from a preset is not to be placed for [patient],
/// in words for the prescriber; null when it may be.
///
/// [weightKg] is the latest weight recorded, if any; [pregnant] whether the
/// chart holds a current pregnancy. Age is worked out at [now].
String? adultPresetRefusal({
  required Patient patient,
  required DateTime now,
  double? weightKg,
  bool pregnant = false,
  Set<PresetCaution> cautions = const {},
}) {
  final age = _ageInYears(patient.dateOfBirth, now);
  if (age < adultPresetMinAgeYears) {
    return 'a fixed adult dose is not given to a child ($age ${age == 1 ? 'year' : 'years'} old)';
  }
  // An age only estimated - an unidentified patient's - is not enough to
  // give a teenager an adult dose: the guess may be years out. Weighed, the
  // weight decides.
  if (patient.dobIsEstimated && weightKg == null && age < 18) {
    return 'the age is only estimated ($age years) and no weight is recorded: '
        'weigh the patient, or dose by weight';
  }
  if (weightKg != null && weightKg < adultPresetMinWeightKg) {
    return 'a fixed adult dose is not given under ${adultPresetMinWeightKg.round()} kg '
        '(${_kg(weightKg)} kg recorded)';
  }
  if (cautions.contains(PresetCaution.notInPregnancy)) {
    if (pregnant) return 'it is avoided in pregnancy, and this patient is pregnant';
    if (patient.mayBePregnant &&
        age >= _childbearingYears.from &&
        age <= _childbearingYears.to) {
      return 'it is avoided in pregnancy, which is not excluded';
    }
  }
  return null;
}

int _ageInYears(DateTime dob, DateTime now) {
  var age = now.year - dob.year;
  if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) age--;
  return age;
}

String _kg(double kg) => kg == kg.roundToDouble() ? kg.round().toString() : kg.toStringAsFixed(1);
