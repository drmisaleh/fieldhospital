import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum RosSystemStatus {
  unreviewed,
  negative,
  positive;

  String get displayName {
    switch (this) {
      case RosSystemStatus.unreviewed:
        return 'Unreviewed';
      case RosSystemStatus.negative:
        return 'Negative (Normal)';
      case RosSystemStatus.positive:
        return 'Positive (Abnormal)';
    }
  }

  Color get color {
    switch (this) {
      case RosSystemStatus.unreviewed:
        return const Color(0xFF94A3B8); // Slate grey
      case RosSystemStatus.negative:
        return const Color(0xFF10B981); // Emerald green
      case RosSystemStatus.positive:
        return const Color(0xFFEF4444); // Red
    }
  }
}

class RosSymptomOption {
  final String id;
  final String label;

  const RosSymptomOption({
    required this.id,
    required this.label,
  });
}

class RosSystemDefinition {
  final String id;
  final String name;
  final IconData icon;
  final String normalBaselineDescription;
  final List<RosSymptomOption> commonSymptoms;
  final List<String> keywordTriggers;

  const RosSystemDefinition({
    required this.id,
    required this.name,
    required this.icon,
    required this.normalBaselineDescription,
    required this.commonSymptoms,
    required this.keywordTriggers,
  });

  static const List<RosSystemDefinition> allSystems = [
    RosSystemDefinition(
      id: 'constitutional',
      name: 'Constitutional / General',
      icon: LucideIcons.activity,
      normalBaselineDescription: 'Denies fever, chills, fatigue, night sweats, or unexpected weight changes',
      keywordTriggers: [
        'fever', 'chill', 'fatigue', 'sweat', 'weight', 'malaise', 'tired', 'weak', 'weakness', 'body ache', 'chills'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'fever', label: 'Fever'),
        RosSymptomOption(id: 'chills', label: 'Chills / Rigors'),
        RosSymptomOption(id: 'fatigue', label: 'Fatigue / Lethargy'),
        RosSymptomOption(id: 'night_sweats', label: 'Night Sweats'),
        RosSymptomOption(id: 'weight_loss', label: 'Unexplained Weight Loss'),
        RosSymptomOption(id: 'weight_gain', label: 'Unexplained Weight Gain'),
        RosSymptomOption(id: 'anorexia', label: 'Loss of Appetite'),
      ],
    ),
    RosSystemDefinition(
      id: 'cardiovascular',
      name: 'Cardiovascular',
      icon: LucideIcons.heartPulse,
      normalBaselineDescription: 'Denies chest pain, palpitations, orthopnea, dyspnea on exertion, or peripheral edema',
      keywordTriggers: [
        'chest', 'heart', 'cardiac', 'palpitation', 'pulse', 'bp', 'pressure', 'angina', 'edema', 'swelling', 'leg'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'chest_pain', label: 'Chest Pain / Pressure'),
        RosSymptomOption(id: 'palpitations', label: 'Palpitations'),
        RosSymptomOption(id: 'sob_exertion', label: 'Shortness of Breath on Exertion'),
        RosSymptomOption(id: 'orthopnea', label: 'Orthopnea (SOB lying flat)'),
        RosSymptomOption(id: 'pnd', label: 'Paroxysmal Nocturnal Dyspnea'),
        RosSymptomOption(id: 'leg_edema', label: 'Bilateral Leg Swelling / Edema'),
        RosSymptomOption(id: 'claudication', label: 'Leg Cramping / Claudication'),
      ],
    ),
    RosSystemDefinition(
      id: 'respiratory',
      name: 'Respiratory',
      icon: LucideIcons.wind,
      normalBaselineDescription: 'Denies cough, shortness of breath, wheezing, sputum production, or hemoptysis',
      keywordTriggers: [
        'cough', 'breath', 'sob', 'wheeze', 'sputum', 'phlegm', 'asthma', 'lung', 'respiratory', 'stridor', 'gasp'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'cough', label: 'Cough'),
        RosSymptomOption(id: 'shortness_of_breath', label: 'Shortness of Breath'),
        RosSymptomOption(id: 'wheezing', label: 'Wheezing'),
        RosSymptomOption(id: 'sputum', label: 'Sputum Production'),
        RosSymptomOption(id: 'hemoptysis', label: 'Coughing up Blood (Hemoptysis)'),
        RosSymptomOption(id: 'pleuritic_pain', label: 'Pleuritic Chest Pain (Pain with breathing)'),
        RosSymptomOption(id: 'stridor', label: 'Stridor'),
      ],
    ),
    RosSystemDefinition(
      id: 'gastrointestinal',
      name: 'Gastrointestinal',
      icon: LucideIcons.utensils,
      normalBaselineDescription: 'Denies abdominal pain, nausea, vomiting, diarrhea, constipation, hematemesis, or melena',
      keywordTriggers: [
        'abdominal', 'belly', 'stomach', 'nausea', 'vomit', 'diarrhea', 'stool', 'bowel', 'constipation', 'cramp', 'acid', 'reflux'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'abdominal_pain', label: 'Abdominal Pain'),
        RosSymptomOption(id: 'nausea', label: 'Nausea'),
        RosSymptomOption(id: 'vomiting', label: 'Vomiting'),
        RosSymptomOption(id: 'diarrhea', label: 'Diarrhea'),
        RosSymptomOption(id: 'constipation', label: 'Constipation'),
        RosSymptomOption(id: 'heartburn', label: 'Heartburn / Acid Reflux'),
        RosSymptomOption(id: 'dysphagia', label: 'Difficulty Swallowing (Dysphagia)'),
        RosSymptomOption(id: 'hematemesis', label: 'Vomiting Blood (Hematemesis)'),
        RosSymptomOption(id: 'melena', label: 'Dark / Bloody Stools'),
      ],
    ),
    RosSystemDefinition(
      id: 'genitourinary',
      name: 'Genitourinary',
      icon: LucideIcons.droplets,
      normalBaselineDescription: 'Denies dysuria, urinary frequency, urgency, hematuria, pelvic pain, or incontinence',
      keywordTriggers: [
        'urine', 'urinary', 'dysuria', 'peeing', 'kidney', 'flank', 'pelvic', 'vaginal', 'penile', 'discharge', 'hematuria'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'dysuria', label: 'Painful Urination (Dysuria)'),
        RosSymptomOption(id: 'frequency', label: 'Urinary Frequency'),
        RosSymptomOption(id: 'urgency', label: 'Urinary Urgency'),
        RosSymptomOption(id: 'hematuria', label: 'Blood in Urine (Hematuria)'),
        RosSymptomOption(id: 'flank_pain', label: 'Flank / Kidney Pain'),
        RosSymptomOption(id: 'incontinence', label: 'Urinary Incontinence'),
        RosSymptomOption(id: 'discharge', label: 'Genital Discharge'),
      ],
    ),
    RosSystemDefinition(
      id: 'neurological',
      name: 'Neurological',
      icon: LucideIcons.brain,
      normalBaselineDescription: 'Denies headache, dizziness, syncope, numbness, weakness, tremor, or seizures',
      keywordTriggers: [
        'headache', 'dizzy', 'dizziness', 'faint', 'syncope', 'numbness', 'tingling', 'weakness', 'seizure', 'stroke', 'confusion'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'headache', label: 'Headache'),
        RosSymptomOption(id: 'dizziness', label: 'Dizziness / Lightheadedness'),
        RosSymptomOption(id: 'syncope', label: 'Fainting / Syncope'),
        RosSymptomOption(id: 'numbness', label: 'Numbness / Tingling (Paresthesias)'),
        RosSymptomOption(id: 'focal_weakness', label: 'Focal Limb Weakness'),
        RosSymptomOption(id: 'seizures', label: 'Seizures / Convulsions'),
        RosSymptomOption(id: 'confusion', label: 'Confusion / Memory Loss'),
      ],
    ),
    RosSystemDefinition(
      id: 'musculoskeletal',
      name: 'Musculoskeletal',
      icon: LucideIcons.bone,
      normalBaselineDescription: 'Denies joint pain, joint swelling, muscle weakness, back pain, or stiffness',
      keywordTriggers: [
        'joint', 'knee', 'back', 'shoulder', 'bone', 'muscle', 'ache', 'swelling', 'fracture', 'trauma', 'sprain'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'joint_pain', label: 'Joint Pain (Arthralgia)'),
        RosSymptomOption(id: 'joint_swelling', label: 'Joint Swelling'),
        RosSymptomOption(id: 'muscle_pain', label: 'Muscle Aches (Myalgia)'),
        RosSymptomOption(id: 'back_pain', label: 'Back Pain'),
        RosSymptomOption(id: 'neck_pain', label: 'Neck Pain'),
        RosSymptomOption(id: 'stiffness', label: 'Morning Stiffness'),
        RosSymptomOption(id: 'limited_mobility', label: 'Reduced Range of Motion'),
      ],
    ),
    RosSystemDefinition(
      id: 'heent',
      name: 'HEENT (Head, Eyes, Ears, Nose, Throat)',
      icon: LucideIcons.eye,
      normalBaselineDescription: 'Denies visual changes, eye redness, ear discharge, hearing loss, nasal congestion, or sore throat',
      keywordTriggers: [
        'eye', 'vision', 'ear', 'hearing', 'nose', 'sinus', 'throat', 'swallow', 'hoarseness', 'epistaxis', 'bleed'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'vision_changes', label: 'Visual Changes / Blurry Vision'),
        RosSymptomOption(id: 'eye_pain', label: 'Eye Pain / Redness'),
        RosSymptomOption(id: 'ear_pain', label: 'Ear Pain / Otalgia'),
        RosSymptomOption(id: 'hearing_loss', label: 'Hearing Loss / Tinnitus'),
        RosSymptomOption(id: 'nasal_congestion', label: 'Nasal Congestion / Rhinorrhea'),
        RosSymptomOption(id: 'epistaxis', label: 'Nosebleeds (Epistaxis)'),
        RosSymptomOption(id: 'sore_throat', label: 'Sore Throat'),
      ],
    ),
    RosSystemDefinition(
      id: 'dermatological',
      name: 'Dermatological / Skin',
      icon: LucideIcons.sparkles,
      normalBaselineDescription: 'Denies rash, lesions, itching, jaundice, cyanosis, or non-healing skin breakdown',
      keywordTriggers: [
        'skin', 'rash', 'itch', 'wound', 'burn', 'lesion', 'ulcer', 'bite', 'jaundice', 'hives'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'rash', label: 'Rash / Eruption'),
        RosSymptomOption(id: 'pruritus', label: 'Itching (Pruritus)'),
        RosSymptomOption(id: 'skin_lesions', label: 'Skin Lesions / Ulcers'),
        RosSymptomOption(id: 'jaundice', label: 'Yellow Skin / Jaundice'),
        RosSymptomOption(id: 'dryness', label: 'Severe Dryness / Desquamation'),
      ],
    ),
    RosSystemDefinition(
      id: 'psychiatric',
      name: 'Psychiatric / Behavioral',
      icon: LucideIcons.smile,
      normalBaselineDescription: 'Denies anxiety, depressed mood, sleep disturbance, hallucinations, or suicidal ideation',
      keywordTriggers: [
        'anxiety', 'anxious', 'depressed', 'depression', 'mood', 'sleep', 'insomnia', 'hallucination', 'suicidal'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'anxiety', label: 'Anxiety / Agitation'),
        RosSymptomOption(id: 'depressed_mood', label: 'Depressed Mood'),
        RosSymptomOption(id: 'insomnia', label: 'Insomnia / Sleep Disturbance'),
        RosSymptomOption(id: 'hallucinations', label: 'Hallucinations'),
        RosSymptomOption(id: 'suicidal_ideation', label: 'Suicidal / Homicidal Ideation'),
      ],
    ),
    RosSystemDefinition(
      id: 'endocrine',
      name: 'Endocrine',
      icon: LucideIcons.thermometer,
      normalBaselineDescription: 'Denies excessive thirst (polydipsia), frequent urination (polyuria), or heat/cold intolerance',
      keywordTriggers: [
        'thirst', 'drinking', 'polyuria', 'diabetic', 'thyroid', 'cold', 'heat', 'sweating'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'polydipsia', label: 'Excessive Thirst (Polydipsia)'),
        RosSymptomOption(id: 'polyuria', label: 'Frequent Urination (Polyuria)'),
        RosSymptomOption(id: 'heat_intolerance', label: 'Heat Intolerance'),
        RosSymptomOption(id: 'cold_intolerance', label: 'Cold Intolerance'),
        RosSymptomOption(id: 'tremors', label: 'Fine Tremors'),
      ],
    ),
    RosSystemDefinition(
      id: 'hematologic',
      name: 'Hematologic / Lymphatic',
      icon: LucideIcons.shieldAlert,
      normalBaselineDescription: 'Denies easy bruising, abnormal bleeding, swollen lymph nodes, or history of blood clots',
      keywordTriggers: [
        'bleed', 'bruise', 'anemia', 'node', 'swollen', 'gland', 'lymph', 'clot', 'thrombosis'
      ],
      commonSymptoms: [
        RosSymptomOption(id: 'easy_bruising', label: 'Easy Bruising / Ecchymosis'),
        RosSymptomOption(id: 'prolonged_bleeding', label: 'Prolonged Bleeding'),
        RosSymptomOption(id: 'lymphadenopathy', label: 'Swollen Lymph Nodes'),
        RosSymptomOption(id: 'history_clots', label: 'History of DVT / Blood Clots'),
      ],
    ),
  ];
}

class RosSystemState {
  final String systemId;
  RosSystemStatus status;
  final Set<String> positiveSymptomIds;
  String freeTextNotes;

  RosSystemState({
    required this.systemId,
    this.status = RosSystemStatus.unreviewed,
    Set<String>? positiveSymptomIds,
    this.freeTextNotes = '',
  }) : positiveSymptomIds = positiveSymptomIds ?? {};

  Map<String, dynamic> toMap() {
    return {
      'systemId': systemId,
      'status': status.name,
      'positiveSymptomIds': positiveSymptomIds.toList(),
      'freeTextNotes': freeTextNotes,
    };
  }

  factory RosSystemState.fromMap(Map<String, dynamic> map) {
    return RosSystemState(
      systemId: map['systemId'] ?? '',
      status: RosSystemStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => RosSystemStatus.unreviewed,
      ),
      positiveSymptomIds: Set<String>.from(map['positiveSymptomIds'] ?? []),
      freeTextNotes: map['freeTextNotes'] ?? '',
    );
  }
}

class RosContextEngine {
  /// Evaluates chief complaint, patient age, and department specialty to suggest key ROS systems
  static Set<String> getSuggestedSystemIds({
    required String chiefComplaint,
    int? patientAge,
    String? departmentSpecialty,
  }) {
    final suggestions = <String>{};
    final lowerCc = chiefComplaint.toLowerCase().trim();

    // 1. Keyword-based matching against system definitions
    for (final system in RosSystemDefinition.allSystems) {
      for (final keyword in system.keywordTriggers) {
        if (lowerCc.contains(keyword)) {
          suggestions.add(system.id);
          break;
        }
      }
    }

    // 2. Specialty-based defaults if unspecified or specialized
    if (departmentSpecialty != null) {
      final lowerSpec = departmentSpecialty.toLowerCase();
      if (lowerSpec.contains('er') || lowerSpec.contains('triage') || lowerSpec.contains('emergency')) {
        suggestions.addAll(['constitutional', 'cardiovascular', 'respiratory', 'neurological']);
      } else if (lowerSpec.contains('pediatric')) {
        suggestions.addAll(['constitutional', 'respiratory', 'gastrointestinal', 'heent']);
      } else if (lowerSpec.contains('surgical') || lowerSpec.contains('ortho')) {
        suggestions.addAll(['musculoskeletal', 'constitutional', 'dermatological']);
      }
    }

    // 3. Fallback defaults if no keywords matched
    if (suggestions.isEmpty && lowerCc.isNotEmpty) {
      suggestions.addAll(['constitutional', 'respiratory', 'gastrointestinal']);
    }

    return suggestions;
  }
}

class RosNarrativeGenerator {
  /// Compiles structured system states into a professional clinical ROS narrative
  static String generateNarrative(Map<String, RosSystemState> states) {
    if (states.isEmpty) return 'Review of Systems: Not documented.';

    final positiveParts = <String>[];
    final negativeParts = <String>[];
    int totalReviewed = 0;

    for (final sysDef in RosSystemDefinition.allSystems) {
      final state = states[sysDef.id];
      if (state == null || state.status == RosSystemStatus.unreviewed) continue;

      totalReviewed++;

      if (state.status == RosSystemStatus.positive) {
        final symptomLabels = <String>[];
        for (final sym in sysDef.commonSymptoms) {
          if (state.positiveSymptomIds.contains(sym.id)) {
            symptomLabels.add(sym.label.toLowerCase());
          }
        }
        
        var sysText = '${sysDef.name}: Positive for ';
        if (symptomLabels.isNotEmpty) {
          sysText += symptomLabels.join(', ');
        } else {
          sysText += 'reported abnormal symptoms';
        }

        if (state.freeTextNotes.trim().isNotEmpty) {
          sysText += ' (${state.freeTextNotes.trim()})';
        }
        positiveParts.add(sysText);
      } else if (state.status == RosSystemStatus.negative) {
        negativeParts.add(sysDef.name);
      }
    }

    if (totalReviewed == 0) return 'Review of Systems: Not documented.';

    final buffer = StringBuffer('REVIEW OF SYSTEMS:\n');

    if (positiveParts.isNotEmpty) {
      buffer.writeln('• POSITIVE FINDINGS:');
      for (final p in positiveParts) {
        buffer.writeln('  - $p');
      }
    }

    if (negativeParts.isNotEmpty) {
      if (negativeParts.length == RosSystemDefinition.allSystems.length) {
        buffer.writeln('• All 12 organ systems reviewed and negative in detail.');
      } else {
        buffer.writeln('• NEGATIVE (ALL NORMAL): ${negativeParts.join(", ")}.');
      }
    }

    return buffer.toString().trim();
  }
}
