// The vocabulary an MHPSS contact is recorded in.
//
// Const registries in the style of RosSystemDefinition.allSystems, and for
// the same reason PhysioCatalog is: the pattern is reused, the class is not.
// The review-of-systems framework is normal-by-default, and a contact where
// the risk question was not asked is not a contact with no risk.
//
// There is no PHQ-9 here, no GAD-7 and no PCL-5. Those instruments were
// validated in populations and languages that are not the ones in front of
// this hospital, they are long, they need training to score, and a total
// travels further than the observation deserves: a clinician reading "18/27"
// a week later knows less than one reading "could not be consoled, is not
// eating, has nobody with her". What is recorded here is what somebody
// observed and what it stops this person doing.

class MhpssCatalog {
  const MhpssCatalog._();

  /// What brought this person to the service. Needs-led, not diagnostic.
  ///
  /// Wire keys are stored in `mhpss_episodes.presenting_concerns`, so they
  /// are stable: renaming one orphans every episode recorded under it.
  static const Map<String, String> concerns = {
    'bereavement': 'Bereavement',
    'adjustmentToInjury': 'Adjustment to injury or disability',
    'separationFromFamily': 'Separation from family',
    'displacement': 'Displacement',
    'detentionRelated': 'Detention-related distress',
    'sgbv': 'Sexual or gender-based violence',
    'sleepDisturbance': 'Sleep disturbance',
    'distressAfterIncident': 'Distress after an incident',
    'childDistress': 'Child distress',
    'carerStrain': 'Carer strain',
    'substanceUse': 'Substance use',
    'preExistingDisorder': 'Pre-existing severe mental disorder',
    'stigma': 'Stigma (including epilepsy)',
    'practicalNeed': 'Practical and material need',
  };

  /// Concerns where the existence of the episode is itself sensitive, and
  /// hiding it should at least be offered.
  ///
  /// Advice to the UI, never an automatic action: whether to hide a record is
  /// the patient's decision to be asked about, not a switch the app throws on
  /// their behalf.
  static const Set<String> concernsSuggestingConfidentiality = {
    'sgbv',
    'detentionRelated',
  };

  /// What this person cannot currently do. Recorded as a list rather than
  /// scored: which parts of life are affected is the finding.
  static const Map<String, String> functionalImpact = {
    'eating': 'Eating',
    'sleeping': 'Sleeping',
    'selfCare': 'Washing and dressing',
    'caringForDependants': 'Caring for dependants',
    'workingOrFarming': 'Working or farming',
    'attendingSchool': 'Attending school',
    'leavingShelter': 'Leaving the shelter',
  };

  /// Where the danger is. Kept separate from the level so that "concern" can
  /// say what the concern is about.
  static const Map<String, String> riskDomains = {
    'selfHarm': 'Self-harm or suicide',
    'harmToOthers': 'Harm to others',
    'harmFromOthers': 'Harm from others / protection concern',
    'neglectOfDependant': 'Neglect of a dependant',
  };

  /// Psychological first aid, in its own vocabulary: Look, Listen, Link.
  static const Map<String, String> pfaActions = {
    'comfortGiven': 'Comfort and grounding given',
    'basicNeedsMet': 'Basic needs met (water, warmth, a place to sit)',
    'familyTracingRequested': 'Family tracing requested',
    'referredToProtection': 'Referred to a protection actor',
    'referredToClinician': 'Referred to a clinician',
    'safetyPlanAgreed': 'Safety plan agreed',
    'followUpArranged': 'Follow-up arranged',
    'companionStayed': 'Someone stayed with them',
  };

  /// The label for a wire value, or the value itself when unknown — the same
  /// fallback rule the rest of the app follows, so a value written by a newer
  /// build still renders as itself.
  static String labelFor(Map<String, String> catalogue, String wire) =>
      catalogue[wire] ?? wire;

  static List<String> labelsFor(
          Map<String, String> catalogue, Iterable<String> wires) =>
      wires.map((w) => labelFor(catalogue, w)).toList();

  /// Whether any of [concerns] is one where hiding the episode should be
  /// offered.
  static bool suggestsConfidentiality(Iterable<String> concerns) =>
      concerns.any(concernsSuggestingConfidentiality.contains);
}
