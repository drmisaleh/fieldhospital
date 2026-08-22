// hpi_models.dart
// Structured History of Present Illness (HPI) data models.
// Drives the chip-based HPI step in the Full Hx & Ex wizard.

/// Selectable chip for a specific HPI dimension.
class HpiChipOption {
  final String id;
  final String label;
  final String? subText; // optional clarifier shown under the chip

  const HpiChipOption({
    required this.id,
    required this.label,
    this.subText,
  });
}

/// A sub-symptom detail that expands when a parent symptom is selected.
class HpiSymptomDetail {
  final String id;
  final String label;

  const HpiSymptomDetail({required this.id, required this.label});
}

/// A symptom chip that may expand into detail sub-chips when selected.
class HpiAssociatedSymptom {
  final String id;
  final String label;
  final List<HpiSymptomDetail> details; // shown when symptom is selected

  const HpiAssociatedSymptom({
    required this.id,
    required this.label,
    this.details = const [],
  });
}

// ---------------------------------------------------------------------------
// STATIC CHIP DEFINITIONS
// ---------------------------------------------------------------------------

class HpiDefinitions {
  static const List<HpiChipOption> onsetOptions = [
    HpiChipOption(id: 'sudden', label: 'Sudden'),
    HpiChipOption(id: 'gradual', label: 'Gradual'),
    HpiChipOption(id: 'intermittent', label: 'Intermittent'),
    HpiChipOption(id: 'progressive', label: 'Progressive'),
    HpiChipOption(id: 'insidious', label: 'Insidious'),
  ];

  static const List<HpiChipOption> durationOptions = [
    HpiChipOption(id: 'lt6h', label: '< 6 hours'),
    HpiChipOption(id: '6to24h', label: '6–24 hours'),
    HpiChipOption(id: '1day', label: '1 day'),
    HpiChipOption(id: '2days', label: '2 days'),
    HpiChipOption(id: '3days', label: '3 days'),
    HpiChipOption(id: '1week', label: '1 week'),
    HpiChipOption(id: '2weeks', label: '2 weeks'),
    HpiChipOption(id: 'gt2weeks', label: '> 2 weeks'),
    HpiChipOption(id: 'chronic', label: 'Chronic / Ongoing'),
  ];

  static const List<HpiChipOption> painCharacterOptions = [
    HpiChipOption(id: 'sharp', label: 'Sharp'),
    HpiChipOption(id: 'dull', label: 'Dull'),
    HpiChipOption(id: 'burning', label: 'Burning'),
    HpiChipOption(id: 'colicky', label: 'Colicky'),
    HpiChipOption(id: 'cramping', label: 'Cramping'),
    HpiChipOption(id: 'stabbing', label: 'Stabbing'),
    HpiChipOption(id: 'pressure', label: 'Pressure / Squeezing'),
    HpiChipOption(id: 'throbbing', label: 'Throbbing / Pulsating'),
    HpiChipOption(id: 'aching', label: 'Aching'),
    HpiChipOption(id: 'tearing', label: 'Tearing / Ripping'),
  ];

  static const List<HpiChipOption> courseOptions = [
    HpiChipOption(id: 'constant', label: 'Constant'),
    HpiChipOption(id: 'intermittent_c', label: 'Intermittent'),
    HpiChipOption(id: 'worsening', label: 'Worsening'),
    HpiChipOption(id: 'improving', label: 'Improving'),
    HpiChipOption(id: 'unchanged', label: 'Unchanged'),
  ];

  // Aggravating factors by category
  static const List<HpiChipOption> aggravatingOptions = [
    HpiChipOption(id: 'movement', label: 'Movement'),
    HpiChipOption(id: 'eating', label: 'Eating / Food'),
    HpiChipOption(id: 'breathing', label: 'Deep Breathing'),
    HpiChipOption(id: 'lying_flat', label: 'Lying Flat'),
    HpiChipOption(id: 'exertion', label: 'Exertion'),
    HpiChipOption(id: 'palpation', label: 'Palpation / Pressure'),
    HpiChipOption(id: 'coughing', label: 'Coughing / Straining'),
    HpiChipOption(id: 'fasting', label: 'Fasting / Empty Stomach'),
    HpiChipOption(id: 'stress', label: 'Stress / Anxiety'),
    HpiChipOption(id: 'cold', label: 'Cold / Weather'),
  ];

  static const List<HpiChipOption> relievingOptions = [
    HpiChipOption(id: 'rest', label: 'Rest'),
    HpiChipOption(id: 'analgesics', label: 'Analgesics / Pain Meds'),
    HpiChipOption(id: 'antacids', label: 'Antacids'),
    HpiChipOption(id: 'position_change', label: 'Position Change'),
    HpiChipOption(id: 'eating', label: 'Eating / Food'),
    HpiChipOption(id: 'heat', label: 'Heat Application'),
    HpiChipOption(id: 'vomiting', label: 'After Vomiting'),
    HpiChipOption(id: 'nothing', label: 'Nothing Relieves'),
  ];

  // Associated symptoms — general pool
  static const List<HpiAssociatedSymptom> generalAssociatedSymptoms = [
    HpiAssociatedSymptom(id: 'fever', label: 'Fever'),
    HpiAssociatedSymptom(id: 'chills', label: 'Chills / Rigors'),
    HpiAssociatedSymptom(id: 'fatigue', label: 'Fatigue'),
    HpiAssociatedSymptom(
      id: 'nausea',
      label: 'Nausea',
    ),
    HpiAssociatedSymptom(
      id: 'vomiting',
      label: 'Vomiting',
      details: [
        HpiSymptomDetail(id: 'bilious', label: 'Bilious'),
        HpiSymptomDetail(id: 'bloody', label: 'Bloody'),
        HpiSymptomDetail(id: 'coffee_ground', label: 'Coffee-Ground'),
        HpiSymptomDetail(id: 'projectile', label: 'Projectile'),
        HpiSymptomDetail(id: 'episodes_1', label: '1 episode'),
        HpiSymptomDetail(id: 'episodes_few', label: '2–5 episodes'),
        HpiSymptomDetail(id: 'episodes_many', label: '> 5 episodes'),
      ],
    ),
    HpiAssociatedSymptom(id: 'diarrhea', label: 'Diarrhea'),
    HpiAssociatedSymptom(id: 'constipation', label: 'Constipation'),
    HpiAssociatedSymptom(id: 'bloating', label: 'Bloating'),
    HpiAssociatedSymptom(id: 'rectal_bleeding', label: 'Rectal Bleeding'),
    HpiAssociatedSymptom(id: 'dysuria', label: 'Dysuria'),
    HpiAssociatedSymptom(id: 'chest_pain', label: 'Chest Pain'),
    HpiAssociatedSymptom(id: 'sob', label: 'Shortness of Breath'),
    HpiAssociatedSymptom(
      id: 'cough',
      label: 'Cough',
      details: [
        HpiSymptomDetail(id: 'dry', label: 'Dry'),
        HpiSymptomDetail(id: 'productive', label: 'Productive'),
        HpiSymptomDetail(id: 'blood', label: 'Blood-tinged'),
      ],
    ),
    HpiAssociatedSymptom(id: 'headache', label: 'Headache'),
    HpiAssociatedSymptom(id: 'dizziness', label: 'Dizziness'),
    HpiAssociatedSymptom(id: 'syncope', label: 'Syncope / Fainting'),
    HpiAssociatedSymptom(id: 'anorexia', label: 'Loss of Appetite'),
    HpiAssociatedSymptom(id: 'weight_loss', label: 'Weight Loss'),
    HpiAssociatedSymptom(id: 'night_sweats', label: 'Night Sweats'),
    HpiAssociatedSymptom(id: 'rash', label: 'Rash / Skin Changes'),
    HpiAssociatedSymptom(id: 'jaundice', label: 'Jaundice'),
    HpiAssociatedSymptom(id: 'palpitations', label: 'Palpitations'),
    HpiAssociatedSymptom(id: 'leg_swelling', label: 'Leg Swelling'),
  ];
}

// ---------------------------------------------------------------------------
// COMPLAINT TEMPLATES
// Determines which HPI dimensions are relevant for a given complaint.
// ---------------------------------------------------------------------------

class ComplaintTemplate {
  final String id;
  final String label;
  final List<String> keywords; // lower-case matching
  final bool showPainCharacter;
  final bool showSeveritySlider;
  final List<String> suggestedAssociatedSymptomIds;
  final List<String> radiationOptions; // free labels for radiation chips

  const ComplaintTemplate({
    required this.id,
    required this.label,
    required this.keywords,
    this.showPainCharacter = false,
    this.showSeveritySlider = false,
    this.suggestedAssociatedSymptomIds = const [],
    this.radiationOptions = const [],
  });

  static const List<ComplaintTemplate> all = [
    ComplaintTemplate(
      id: 'abdominal_pain',
      label: 'Abdominal Pain',
      keywords: ['abdom', 'belly', 'stomach', 'epigastr', 'flank', 'umbilical', 'iliac'],
      showPainCharacter: true,
      showSeveritySlider: true,
      radiationOptions: ['Back', 'Right Shoulder', 'Left Shoulder', 'Groin', 'Thighs', 'No Radiation'],
      suggestedAssociatedSymptomIds: [
        'nausea', 'vomiting', 'fever', 'diarrhea', 'constipation',
        'bloating', 'rectal_bleeding', 'dysuria', 'anorexia', 'jaundice',
      ],
    ),
    ComplaintTemplate(
      id: 'chest_pain',
      label: 'Chest Pain',
      keywords: ['chest', 'cardiac', 'angina', 'heart', 'precordial', 'retrosternal'],
      showPainCharacter: true,
      showSeveritySlider: true,
      radiationOptions: ['Left Arm', 'Jaw / Neck', 'Right Arm', 'Back / Interscapular', 'Epigastrium', 'No Radiation'],
      suggestedAssociatedSymptomIds: [
        'sob', 'palpitations', 'nausea', 'vomiting', 'dizziness', 'syncope',
        'fatigue', 'leg_swelling', 'cough', 'fever',
      ],
    ),
    ComplaintTemplate(
      id: 'sob',
      label: 'Shortness of Breath',
      keywords: ['breath', 'sob', 'dyspnea', 'breathless', 'wheez', 'respiratory'],
      showPainCharacter: false,
      showSeveritySlider: true,
      radiationOptions: [],
      suggestedAssociatedSymptomIds: [
        'cough', 'chest_pain', 'fever', 'fatigue', 'leg_swelling',
        'palpitations', 'syncope', 'chills',
      ],
    ),
    ComplaintTemplate(
      id: 'headache',
      label: 'Headache',
      keywords: ['headache', 'head ache', 'migraine', 'cephalgia'],
      showPainCharacter: true,
      showSeveritySlider: true,
      radiationOptions: ['Neck', 'Behind Eyes', 'One-Sided (Left)', 'One-Sided (Right)', 'Bilateral'],
      suggestedAssociatedSymptomIds: [
        'nausea', 'vomiting', 'fever', 'dizziness', 'syncope',
        'fatigue', 'chills', 'rash',
      ],
    ),
    ComplaintTemplate(
      id: 'trauma',
      label: 'Trauma / Injury',
      keywords: ['trauma', 'injury', 'fall', 'accident', 'wound', 'fracture', 'blast'],
      showPainCharacter: true,
      showSeveritySlider: true,
      radiationOptions: ['No Radiation'],
      suggestedAssociatedSymptomIds: [
        'sob', 'chest_pain', 'headache', 'dizziness', 'nausea', 'vomiting',
      ],
    ),
    ComplaintTemplate(
      id: 'fever',
      label: 'Fever',
      keywords: ['fever', 'pyrexia', 'temperature', 'hypertherm'],
      showPainCharacter: false,
      showSeveritySlider: false,
      radiationOptions: [],
      suggestedAssociatedSymptomIds: [
        'chills', 'fatigue', 'nausea', 'vomiting', 'headache',
        'rash', 'diarrhea', 'cough', 'sob', 'night_sweats',
      ],
    ),
    ComplaintTemplate(
      id: 'other',
      label: 'Other',
      keywords: [],
      showPainCharacter: false,
      showSeveritySlider: false,
      suggestedAssociatedSymptomIds: [
        'fever', 'nausea', 'vomiting', 'fatigue', 'dizziness',
      ],
    ),
  ];

  /// Matches the most relevant template for a given chief complaint string.
  static ComplaintTemplate match(String chiefComplaint) {
    final lower = chiefComplaint.toLowerCase();
    for (final template in all) {
      for (final kw in template.keywords) {
        if (lower.contains(kw)) return template;
      }
    }
    return all.last; // 'other'
  }
}

// ---------------------------------------------------------------------------
// HPI STATE MODEL
// ---------------------------------------------------------------------------

class HpiData {
  String? onset;
  String? duration;
  List<String> character; // pain character chip ids
  int severity; // 0–10
  String? course;
  String? radiation;
  Set<String> associatedSymptomIds;
  Map<String, Set<String>> symptomDetailIds; // symptomId -> selected detail ids
  List<String> aggravatingFactorIds;
  List<String> relievingFactorIds;
  String freeTextNarrative; // auto-generated, editable override

  HpiData({
    this.onset,
    this.duration,
    List<String>? character,
    this.severity = 0,
    this.course,
    this.radiation,
    Set<String>? associatedSymptomIds,
    Map<String, Set<String>>? symptomDetailIds,
    List<String>? aggravatingFactorIds,
    List<String>? relievingFactorIds,
    this.freeTextNarrative = '',
  })  : character = character ?? [],
        associatedSymptomIds = associatedSymptomIds ?? {},
        symptomDetailIds = symptomDetailIds ?? {},
        aggravatingFactorIds = aggravatingFactorIds ?? [],
        relievingFactorIds = relievingFactorIds ?? [];

  Map<String, dynamic> toMap() {
    return {
      'onset': onset,
      'duration': duration,
      'character': character,
      'severity': severity,
      'course': course,
      'radiation': radiation,
      'associatedSymptomIds': associatedSymptomIds.toList(),
      'symptomDetailIds': symptomDetailIds.map((k, v) => MapEntry(k, v.toList())),
      'aggravatingFactorIds': aggravatingFactorIds,
      'relievingFactorIds': relievingFactorIds,
      'freeTextNarrative': freeTextNarrative,
    };
  }

  factory HpiData.fromMap(Map<String, dynamic> map) {
    return HpiData(
      onset: map['onset'],
      duration: map['duration'],
      character: List<String>.from(map['character'] ?? []),
      severity: map['severity'] ?? 0,
      course: map['course'],
      radiation: map['radiation'],
      associatedSymptomIds: Set<String>.from(map['associatedSymptomIds'] ?? []),
      symptomDetailIds: (map['symptomDetailIds'] as Map?)?.map(
            (k, v) => MapEntry(k as String, Set<String>.from(v as List? ?? [])),
          ) ??
          {},
      aggravatingFactorIds: List<String>.from(map['aggravatingFactorIds'] ?? []),
      relievingFactorIds: List<String>.from(map['relievingFactorIds'] ?? []),
      freeTextNarrative: map['freeTextNarrative'] ?? '',
    );
  }
}

// ---------------------------------------------------------------------------
// HPI NARRATIVE GENERATOR
// ---------------------------------------------------------------------------

class HpiNarrativeGenerator {
  /// Generates a structured HPI narrative from chip selections.
  static String generate({
    required String chiefComplaint,
    required HpiData data,
    required ComplaintTemplate template,
  }) {
    if (chiefComplaint.trim().isEmpty) return '';

    final parts = <String>[];

    // Opening: complaint + onset + duration
    String opening = 'The patient presented with';

    if (data.onset != null) {
      final onsetLabel = HpiDefinitions.onsetOptions
          .firstWhere((o) => o.id == data.onset, orElse: () => HpiChipOption(id: '', label: data.onset!))
          .label
          .toLowerCase();
      opening += ' $onsetLabel onset';
    }

    opening += ' ${chiefComplaint.toLowerCase()}';

    if (data.duration != null) {
      final durLabel = HpiDefinitions.durationOptions
          .firstWhere((o) => o.id == data.duration, orElse: () => HpiChipOption(id: '', label: data.duration!))
          .label
          .toLowerCase();
      opening += ' for $durLabel';
    }
    parts.add(opening);

    // Character
    if (data.character.isNotEmpty) {
      final charLabels = data.character.map((id) {
        return HpiDefinitions.painCharacterOptions
            .firstWhere((o) => o.id == id, orElse: () => HpiChipOption(id: id, label: id))
            .label
            .toLowerCase();
      }).toList();
      parts.add('described as ${_joinList(charLabels)} in character');
    }

    // Severity
    if (data.severity > 0) {
      parts.add('with severity rated ${data.severity}/10');
    }

    // Course
    if (data.course != null) {
      final courseLabel = HpiDefinitions.courseOptions
          .firstWhere((o) => o.id == data.course, orElse: () => HpiChipOption(id: '', label: data.course!))
          .label
          .toLowerCase();
      parts.add('the pain was $courseLabel');
    }

    // Radiation
    if (data.radiation != null && data.radiation!.isNotEmpty && !data.radiation!.toLowerCase().contains('no radiation')) {
      parts.add('radiating to the ${data.radiation!.toLowerCase()}');
    }

    // Associated symptoms
    if (data.associatedSymptomIds.isNotEmpty) {
      final posSymptoms = <String>[];

      for (final sym in HpiDefinitions.generalAssociatedSymptoms) {
        if (data.associatedSymptomIds.contains(sym.id)) {
          String label = sym.label.toLowerCase();
          // Add details if any
          final details = data.symptomDetailIds[sym.id] ?? {};
          if (details.isNotEmpty && sym.details.isNotEmpty) {
            final detailLabels = sym.details
                .where((d) => details.contains(d.id))
                .map((d) => d.label.toLowerCase())
                .toList();
            if (detailLabels.isNotEmpty) {
              label += ' (${detailLabels.join(', ')})';
            }
          }
          posSymptoms.add(label);
        }
      }

      if (posSymptoms.isNotEmpty) {
        parts.add('associated with ${_joinList(posSymptoms)}');
      }
    }

    // Aggravating factors
    if (data.aggravatingFactorIds.isNotEmpty) {
      final aggLabels = data.aggravatingFactorIds.map((id) {
        return HpiDefinitions.aggravatingOptions
            .firstWhere((o) => o.id == id, orElse: () => HpiChipOption(id: id, label: id))
            .label
            .toLowerCase();
      }).toList();
      parts.add('aggravated by ${_joinList(aggLabels)}');
    }

    // Relieving factors
    if (data.relievingFactorIds.isNotEmpty) {
      final relLabels = data.relievingFactorIds.map((id) {
        return HpiDefinitions.relievingOptions
            .firstWhere((o) => o.id == id, orElse: () => HpiChipOption(id: id, label: id))
            .label
            .toLowerCase();
      }).toList();
      parts.add('partially relieved by ${_joinList(relLabels)}');
    }

    if (parts.isEmpty) return '';

    // Join all parts into a clean paragraph
    final buffer = StringBuffer();
    for (int i = 0; i < parts.length; i++) {
      final part = parts[i];
      if (i == 0) {
        buffer.write(part[0].toUpperCase() + part.substring(1));
      } else {
        buffer.write(', $part');
      }
    }
    buffer.write('.');

    return buffer.toString();
  }

  static String _joinList(List<String> items) {
    if (items.isEmpty) return '';
    if (items.length == 1) return items.first;
    if (items.length == 2) return '${items.first} and ${items.last}';
    return '${items.take(items.length - 1).join(', ')}, and ${items.last}';
  }
}
