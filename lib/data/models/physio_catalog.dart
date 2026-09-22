import 'physio_session.dart';

// The vocabulary a physiotherapy session is recorded in.
//
// Const registries in the style of `RosSystemDefinition.allSystems`, and
// deliberately NOT an extension of that framework. The review-of-systems and
// examination models are built around normal-by-default: a checklist of
// findings to negate, feeding ExamNarrativeGenerator to produce prose. Two
// things here break that premise.
//
// A joint with no range recorded is not normal, it is unmeasured. A session
// where power was not tested is not "power intact". Inheriting a framework
// whose core assumption is that silence means fine would turn every gap in a
// hurried ward round into a positive statement of normality, which is a
// safety defect rather than a modelling inconvenience.
//
// And the output shape differs: a review of systems produces a sentence,
// while this produces a trend line and a goal review. So the registries are
// reused as a pattern and the classes are not.
//
// The psychiatric block in ros_models.dart stays exactly where it is. It is
// the doctor's review of systems, it is the right instrument for a doctor,
// and its suicidal-ideation option is a legitimate trigger for an MHPSS
// referral. It is not a counsellor's assessment and must not become one.

/// One joint the range of motion form can offer.
class JointDefinition {
  /// The key stored in `physio_sessions.range_of_motion`. Stable: renaming
  /// one orphans every measurement recorded under it.
  final String wire;
  final String displayName;

  /// Roughly how far a healthy joint moves, for the form's hint text. Advice
  /// to the person measuring, never a threshold the app judges against.
  final int? typicalMaxDegrees;

  const JointDefinition(this.wire, this.displayName, {this.typicalMaxDegrees});
}

/// One muscle group the MRC power form can offer.
class MuscleGroupDefinition {
  final String wire;
  final String displayName;

  const MuscleGroupDefinition(this.wire, this.displayName);
}

class PhysioCatalog {
  const PhysioCatalog._();

  /// Upper limb first, then lower, then trunk — the order a physiotherapist
  /// examines in.
  static const List<JointDefinition> allJoints = [
    JointDefinition('shoulder', 'Shoulder', typicalMaxDegrees: 180),
    JointDefinition('elbow', 'Elbow', typicalMaxDegrees: 150),
    JointDefinition('wrist', 'Wrist', typicalMaxDegrees: 80),
    JointDefinition('fingers', 'Fingers', typicalMaxDegrees: 90),
    JointDefinition('hip', 'Hip', typicalMaxDegrees: 120),
    JointDefinition('knee', 'Knee', typicalMaxDegrees: 135),
    JointDefinition('ankle', 'Ankle', typicalMaxDegrees: 50),
    JointDefinition('cervicalSpine', 'Neck'),
    JointDefinition('trunk', 'Trunk'),
  ];

  static const List<MuscleGroupDefinition> allMuscleGroups = [
    MuscleGroupDefinition('shoulderAbductors', 'Shoulder abductors'),
    MuscleGroupDefinition('elbowFlexors', 'Elbow flexors'),
    MuscleGroupDefinition('elbowExtensors', 'Elbow extensors'),
    MuscleGroupDefinition('gripStrength', 'Grip'),
    MuscleGroupDefinition('hipFlexors', 'Hip flexors'),
    MuscleGroupDefinition('hipAbductors', 'Hip abductors'),
    MuscleGroupDefinition('quadriceps', 'Quadriceps'),
    MuscleGroupDefinition('hamstrings', 'Hamstrings'),
    MuscleGroupDefinition('ankleDorsiflexors', 'Ankle dorsiflexors'),
    MuscleGroupDefinition('anklePlantarflexors', 'Ankle plantarflexors'),
  ];

  /// What must not be done to this patient, shown as chips on every session
  /// screen. Wire values, because they are stored in
  /// `physio_episodes.precautions`.
  static const Map<String, String> precautions = {
    'nonWeightBearing': 'Non-weight-bearing',
    'partialWeightBearing': 'Partial weight-bearing',
    'spinalPrecautions': 'Spinal precautions',
    'flapOrGraft': 'Flap / graft — do not stretch',
    'externalFixator': 'External fixator in situ',
    'sternalPrecautions': 'Sternal precautions',
    'seizureRisk': 'Seizure risk',
    'unstableFracture': 'Unstable fracture',
  };

  /// Education and training a session can record having given. Carer training
  /// is on this list because in a field hospital the carer does most of the
  /// rehabilitation, and whether they were taught is the fact that decides
  /// what happens after discharge.
  static const Map<String, String> educationTopics = {
    'homeProgramme': 'Home exercise programme',
    'carerTraining': 'Carer training',
    'stumpCare': 'Stump care and wrapping',
    'wheelchairSkills': 'Wheelchair skills',
    'energyConservation': 'Energy conservation',
    'scarManagement': 'Scar management',
    'fallsPrevention': 'Falls prevention',
    'aidUseAndFitting': 'Use and fitting of the walking aid',
  };

  static const Map<String, String> gaitAids = {
    'none': 'None',
    'frame': 'Walking frame',
    'axillaryCrutches': 'Axillary crutches',
    'elbowCrutches': 'Elbow crutches',
    'stick': 'Walking stick',
    'wheelchair': 'Wheelchair',
    'prosthesis': 'Prosthesis',
    'personAssist': 'Assisted by a person',
  };

  /// The label for a wire value, or the value itself when unknown.
  ///
  /// The fallback matters for the same reason it does in ConsultSpecialty: a
  /// value written by a newer build must still render as itself rather than
  /// vanish from an older one's screen.
  static String labelFor(Map<String, String> catalogue, String wire) =>
      catalogue[wire] ?? wire;

  static JointDefinition? joint(String wire) {
    for (final j in allJoints) {
      if (j.wire == wire) return j;
    }
    return null;
  }

  static MuscleGroupDefinition? muscleGroup(String wire) {
    for (final m in allMuscleGroups) {
      if (m.wire == wire) return m;
    }
    return null;
  }

  /// The mobility rungs, weakest first. The form and the chart both read this
  /// rather than `MobilityLevel.values` directly, so that the presentation
  /// order stays one decision.
  static List<MobilityLevel> get mobilityLadder => MobilityLevel.values;
}
