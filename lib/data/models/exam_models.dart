// exam_models.dart
// Physical Examination data models — mirrors the ROS widget architecture.
// Supports one-click Normal, structured Abnormal findings, and narrative generation.

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

/// The three states for any examination system card.
enum ExamSystemStatus {
  notExamined,
  normal,
  abnormal;

  String get displayName {
    switch (this) {
      case ExamSystemStatus.notExamined:
        return 'Not Examined';
      case ExamSystemStatus.normal:
        return 'Normal';
      case ExamSystemStatus.abnormal:
        return 'Abnormal';
    }
  }

  Color get color {
    switch (this) {
      case ExamSystemStatus.notExamined:
        return const Color(0xFF94A3B8);
      case ExamSystemStatus.normal:
        return const Color(0xFF10B981);
      case ExamSystemStatus.abnormal:
        return const Color(0xFFEF4444);
    }
  }
}

/// A single selectable finding chip within an abnormal exam category.
class ExamFindingOption {
  final String id;
  final String label;

  const ExamFindingOption({required this.id, required this.label});
}

/// A group of related abnormal findings (e.g., "Tenderness Location").
class ExamAbnormalCategory {
  final String id;
  final String title;
  final List<ExamFindingOption> options;
  final bool multiSelect;

  const ExamAbnormalCategory({
    required this.id,
    required this.title,
    required this.options,
    this.multiSelect = true,
  });
}

/// Defines a full body-system for physical examination.
class ExamSystemDefinition {
  final String id;
  final String name;
  final IconData icon;
  final String normalNarrative; // auto-generated when one-click Normal
  final List<ExamAbnormalCategory> abnormalCategories;
  final List<String> keywordTriggers; // for complaint-based auto-expansion

  const ExamSystemDefinition({
    required this.id,
    required this.name,
    required this.icon,
    required this.normalNarrative,
    required this.abnormalCategories,
    required this.keywordTriggers,
  });

  static const List<ExamSystemDefinition> allSystems = [
    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'general',
      name: 'General Appearance',
      icon: LucideIcons.user,
      normalNarrative: 'Alert, awake, and oriented. In no acute distress. Well-nourished and well-hydrated.',
      keywordTriggers: [],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'appearance',
          title: 'Appearance',
          options: [
            ExamFindingOption(id: 'distressed', label: 'In Distress'),
            ExamFindingOption(id: 'ill_appearing', label: 'Ill-Appearing'),
            ExamFindingOption(id: 'pale', label: 'Pale / Pallor'),
            ExamFindingOption(id: 'jaundiced', label: 'Jaundiced'),
            ExamFindingOption(id: 'cyanotic', label: 'Cyanotic'),
            ExamFindingOption(id: 'diaphoretic', label: 'Diaphoretic'),
            ExamFindingOption(id: 'lethargic', label: 'Lethargic / Somnolent'),
            ExamFindingOption(id: 'confused', label: 'Confused / Disoriented'),
            ExamFindingOption(id: 'agitated', label: 'Agitated / Restless'),
            ExamFindingOption(id: 'cachectic', label: 'Cachectic / Malnourished'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'level_of_consciousness',
          title: 'Level of Consciousness',
          multiSelect: false,
          options: [
            ExamFindingOption(id: 'alert', label: 'Alert'),
            ExamFindingOption(id: 'voice', label: 'Responds to Voice'),
            ExamFindingOption(id: 'pain', label: 'Responds to Pain'),
            ExamFindingOption(id: 'unresponsive', label: 'Unresponsive'),
          ],
        ),
      ],
    ),

    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'heent',
      name: 'Head, Eyes, Ears, Nose & Throat',
      icon: LucideIcons.eye,
      normalNarrative: 'Head normocephalic and atraumatic. Eyes: Pupils equal, round, reactive to light. Sclerae non-icteric. ENT: Oropharynx clear, no tonsillar enlargement, tympanic membranes intact.',
      keywordTriggers: ['headache', 'head', 'eye', 'vision', 'ear', 'hearing', 'nose', 'throat', 'sore throat'],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'eyes',
          title: 'Eyes',
          options: [
            ExamFindingOption(id: 'icteric', label: 'Icteric Sclerae'),
            ExamFindingOption(id: 'conjunctival_pallor', label: 'Conjunctival Pallor'),
            ExamFindingOption(id: 'unequal_pupils', label: 'Unequal Pupils'),
            ExamFindingOption(id: 'sluggish_pupils', label: 'Sluggish Pupils'),
            ExamFindingOption(id: 'nystagmus', label: 'Nystagmus'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'ent',
          title: 'ENT',
          options: [
            ExamFindingOption(id: 'pharyngeal_erythema', label: 'Pharyngeal Erythema'),
            ExamFindingOption(id: 'tonsillar_enlargement', label: 'Tonsillar Enlargement'),
            ExamFindingOption(id: 'exudate', label: 'Tonsillar Exudate'),
            ExamFindingOption(id: 'nasal_discharge', label: 'Nasal Discharge / Congestion'),
            ExamFindingOption(id: 'ear_discharge', label: 'Ear Discharge (Otorrhea)'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'neck',
          title: 'Neck',
          options: [
            ExamFindingOption(id: 'lymphadenopathy', label: 'Cervical Lymphadenopathy'),
            ExamFindingOption(id: 'neck_stiffness', label: 'Neck Stiffness / Meningismus'),
            ExamFindingOption(id: 'thyroid_enlarged', label: 'Thyroid Enlargement (Goitre)'),
            ExamFindingOption(id: 'jvp_raised', label: 'Raised JVP'),
            ExamFindingOption(id: 'tracheal_deviation', label: 'Tracheal Deviation'),
          ],
        ),
      ],
    ),

    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'cardiovascular',
      name: 'Cardiovascular',
      icon: LucideIcons.heartPulse,
      normalNarrative: 'Regular rate and rhythm. S1 and S2 heard, no murmurs, rubs, or gallops. Peripheral pulses 2+ bilaterally. No peripheral edema.',
      keywordTriggers: ['chest', 'cardiac', 'heart', 'palpitation', 'edema', 'angina', 'bp'],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'heart_sounds',
          title: 'Heart Sounds',
          options: [
            ExamFindingOption(id: 'murmur', label: 'Murmur'),
            ExamFindingOption(id: 's3', label: 'S3 Gallop'),
            ExamFindingOption(id: 's4', label: 'S4 Gallop'),
            ExamFindingOption(id: 'rub', label: 'Pericardial Rub'),
            ExamFindingOption(id: 'muffled', label: 'Muffled Heart Sounds'),
            ExamFindingOption(id: 'irregular', label: 'Irregular Rhythm'),
            ExamFindingOption(id: 'bradycardia', label: 'Bradycardia'),
            ExamFindingOption(id: 'tachycardia', label: 'Tachycardia'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'peripheral',
          title: 'Peripheral',
          options: [
            ExamFindingOption(id: 'pitting_edema', label: 'Pitting Edema'),
            ExamFindingOption(id: 'weak_pulse', label: 'Weak / Diminished Pulse'),
            ExamFindingOption(id: 'absent_pulse', label: 'Absent Pulse'),
            ExamFindingOption(id: 'capillary_refill', label: 'Slow Capillary Refill (> 2 sec)'),
          ],
        ),
      ],
    ),

    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'respiratory',
      name: 'Respiratory',
      icon: LucideIcons.wind,
      normalNarrative: 'Chest wall symmetric. Equal air entry bilaterally. Vesicular breath sounds, no added sounds. No use of accessory muscles. Percussion resonant throughout.',
      keywordTriggers: ['breath', 'cough', 'sob', 'wheeze', 'respiratory', 'chest', 'lung'],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'breath_sounds',
          title: 'Breath Sounds',
          options: [
            ExamFindingOption(id: 'crackles_right', label: 'Crackles — Right'),
            ExamFindingOption(id: 'crackles_left', label: 'Crackles — Left'),
            ExamFindingOption(id: 'crackles_bilateral', label: 'Crackles — Bilateral'),
            ExamFindingOption(id: 'wheeze', label: 'Wheeze'),
            ExamFindingOption(id: 'stridor', label: 'Stridor'),
            ExamFindingOption(id: 'reduced_air_entry_right', label: 'Reduced Air Entry — Right'),
            ExamFindingOption(id: 'reduced_air_entry_left', label: 'Reduced Air Entry — Left'),
            ExamFindingOption(id: 'absent_right', label: 'Absent Breath Sounds — Right'),
            ExamFindingOption(id: 'absent_left', label: 'Absent Breath Sounds — Left'),
            ExamFindingOption(id: 'bronchial', label: 'Bronchial Breathing'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'work_of_breathing',
          title: 'Work of Breathing',
          options: [
            ExamFindingOption(id: 'accessory_muscles', label: 'Accessory Muscle Use'),
            ExamFindingOption(id: 'nasal_flaring', label: 'Nasal Flaring'),
            ExamFindingOption(id: 'intercostal_retraction', label: 'Intercostal Retractions'),
            ExamFindingOption(id: 'paradoxical', label: 'Paradoxical Breathing'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'percussion',
          title: 'Percussion',
          options: [
            ExamFindingOption(id: 'dull_right', label: 'Dullness — Right'),
            ExamFindingOption(id: 'dull_left', label: 'Dullness — Left'),
            ExamFindingOption(id: 'hyper_resonant', label: 'Hyper-Resonant'),
          ],
        ),
      ],
    ),

    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'abdomen',
      name: 'Abdomen',
      icon: LucideIcons.activity,
      normalNarrative: 'Soft, non-distended, non-tender. No guarding or rigidity. No rebound tenderness. No palpable organomegaly or masses. Bowel sounds present and normal.',
      keywordTriggers: [
        'abdom', 'stomach', 'belly', 'nausea', 'vomit', 'diarrhea',
        'constipation', 'bowel', 'hernia', 'flank', 'epigastr',
      ],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'tenderness',
          title: 'Tenderness Location',
          options: [
            ExamFindingOption(id: 'ruq', label: 'Right Upper Quadrant (RUQ)'),
            ExamFindingOption(id: 'luq', label: 'Left Upper Quadrant (LUQ)'),
            ExamFindingOption(id: 'rlq', label: 'Right Lower Quadrant (RLQ)'),
            ExamFindingOption(id: 'llq', label: 'Left Lower Quadrant (LLQ)'),
            ExamFindingOption(id: 'epigastric', label: 'Epigastric'),
            ExamFindingOption(id: 'periumbilical', label: 'Periumbilical'),
            ExamFindingOption(id: 'suprapubic', label: 'Suprapubic'),
            ExamFindingOption(id: 'diffuse', label: 'Diffuse'),
            ExamFindingOption(id: 'flank', label: 'Flank / Loin'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'peritonism',
          title: 'Peritonism Signs',
          options: [
            ExamFindingOption(id: 'guarding', label: 'Guarding'),
            ExamFindingOption(id: 'rigidity', label: 'Board-like Rigidity'),
            ExamFindingOption(id: 'rebound', label: 'Rebound Tenderness'),
            ExamFindingOption(id: 'rovsing', label: "Rovsing's Sign"),
            ExamFindingOption(id: 'psoas', label: "Psoas Sign"),
            ExamFindingOption(id: 'obturator', label: "Obturator Sign"),
            ExamFindingOption(id: 'murphys', label: "Murphy's Sign"),
          ],
        ),
        ExamAbnormalCategory(
          id: 'organomegaly',
          title: 'Organomegaly / Mass',
          options: [
            ExamFindingOption(id: 'hepatomegaly', label: 'Hepatomegaly'),
            ExamFindingOption(id: 'splenomegaly', label: 'Splenomegaly'),
            ExamFindingOption(id: 'mass', label: 'Palpable Mass'),
            ExamFindingOption(id: 'ascites', label: 'Ascites (Fluid Thrill / Shifting Dullness)'),
            ExamFindingOption(id: 'hernia', label: 'Hernia'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'bowel_sounds',
          title: 'Bowel Sounds',
          multiSelect: false,
          options: [
            ExamFindingOption(id: 'absent', label: 'Absent'),
            ExamFindingOption(id: 'hypoactive', label: 'Hypoactive'),
            ExamFindingOption(id: 'hyperactive', label: 'Hyperactive / Tinkling'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'distension',
          title: 'Distension',
          options: [
            ExamFindingOption(id: 'distended', label: 'Distended'),
          ],
        ),
      ],
    ),

    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'genitourinary',
      name: 'Genitourinary',
      icon: LucideIcons.droplets,
      normalNarrative: 'No costovertebral angle tenderness. No suprapubic tenderness. External genitalia normal.',
      keywordTriggers: ['urine', 'urinary', 'pelvic', 'dysuria', 'kidney', 'testicular', 'vaginal'],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'cva',
          title: 'CVA Tenderness',
          options: [
            ExamFindingOption(id: 'cva_right', label: 'Right CVA Tenderness'),
            ExamFindingOption(id: 'cva_left', label: 'Left CVA Tenderness'),
            ExamFindingOption(id: 'cva_bilateral', label: 'Bilateral CVA Tenderness'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'pelvic',
          title: 'Pelvic',
          options: [
            ExamFindingOption(id: 'suprapubic', label: 'Suprapubic Tenderness'),
            ExamFindingOption(id: 'adnexal', label: 'Adnexal Tenderness'),
            ExamFindingOption(id: 'cervical_motion', label: 'Cervical Motion Tenderness'),
            ExamFindingOption(id: 'vaginal_discharge', label: 'Vaginal Discharge'),
          ],
        ),
      ],
    ),

    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'musculoskeletal',
      name: 'Musculoskeletal',
      icon: LucideIcons.bone,
      normalNarrative: 'Full range of motion in all joints. No joint swelling, erythema, or tenderness. Normal gait and posture.',
      keywordTriggers: ['joint', 'knee', 'back', 'shoulder', 'fracture', 'trauma', 'muscle', 'limb'],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'joint_findings',
          title: 'Joint Findings',
          options: [
            ExamFindingOption(id: 'swelling', label: 'Joint Swelling'),
            ExamFindingOption(id: 'erythema', label: 'Joint Erythema / Warmth'),
            ExamFindingOption(id: 'limited_rom', label: 'Limited Range of Motion'),
            ExamFindingOption(id: 'tenderness', label: 'Bony / Joint Tenderness'),
            ExamFindingOption(id: 'deformity', label: 'Deformity / Malalignment'),
            ExamFindingOption(id: 'crepitus', label: 'Crepitus'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'spine',
          title: 'Spine',
          options: [
            ExamFindingOption(id: 'midline_tenderness', label: 'Midline Spinal Tenderness'),
            ExamFindingOption(id: 'paraspinal_tenderness', label: 'Paraspinal Tenderness'),
            ExamFindingOption(id: 'limited_flexion', label: 'Limited Spinal Flexion'),
            ExamFindingOption(id: 'slrt', label: 'Positive SLR Test'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'skin_integrity',
          title: 'Wounds / Trauma',
          options: [
            ExamFindingOption(id: 'laceration', label: 'Laceration'),
            ExamFindingOption(id: 'contusion', label: 'Contusion / Bruising'),
            ExamFindingOption(id: 'abrasion', label: 'Abrasion'),
            ExamFindingOption(id: 'open_fracture', label: 'Open Fracture'),
          ],
        ),
      ],
    ),

    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'neurological',
      name: 'Neurological',
      icon: LucideIcons.brain,
      normalNarrative: 'Alert and oriented to person, place, and time. Speech fluent and coherent. Cranial nerves II–XII grossly intact. Motor power 5/5 in all limbs. Sensation intact. Reflexes 2+ bilaterally. Gait steady.',
      keywordTriggers: ['headache', 'dizziness', 'seizure', 'numbness', 'weakness', 'confusion', 'stroke'],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'consciousness',
          title: 'Consciousness / Cognition',
          options: [
            ExamFindingOption(id: 'confusion', label: 'Confusion / Disorientation'),
            ExamFindingOption(id: 'agitation', label: 'Agitation'),
            ExamFindingOption(id: 'somnolence', label: 'Somnolence / Drowsy'),
            ExamFindingOption(id: 'stupor', label: 'Stupor'),
            ExamFindingOption(id: 'coma', label: 'Coma / Unresponsive'),
            ExamFindingOption(id: 'dysarthria', label: 'Dysarthria (Slurred Speech)'),
            ExamFindingOption(id: 'aphasia', label: 'Aphasia'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'cranial_nerves',
          title: 'Cranial Nerve Findings',
          options: [
            ExamFindingOption(id: 'facial_droop', label: 'Facial Droop (VII)'),
            ExamFindingOption(id: 'ptosis', label: 'Ptosis (III)'),
            ExamFindingOption(id: 'diplopia', label: 'Diplopia / Gaze Palsy'),
            ExamFindingOption(id: 'hearing_loss', label: 'Hearing Loss (VIII)'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'motor',
          title: 'Motor / Sensory',
          options: [
            ExamFindingOption(id: 'hemiplegia', label: 'Hemiplegia / Hemiparesis'),
            ExamFindingOption(id: 'paraplegia', label: 'Paraplegia / Paraparesis'),
            ExamFindingOption(id: 'monoplegia', label: 'Monoplegia'),
            ExamFindingOption(id: 'sensory_loss', label: 'Sensory Loss / Numbness'),
            ExamFindingOption(id: 'hyperreflexia', label: 'Hyperreflexia'),
            ExamFindingOption(id: 'hyporeflexia', label: 'Hyporeflexia / Absent Reflexes'),
            ExamFindingOption(id: 'babinski', label: 'Positive Babinski'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'meningeal',
          title: 'Meningeal Signs',
          options: [
            ExamFindingOption(id: 'neck_stiffness', label: 'Neck Stiffness'),
            ExamFindingOption(id: 'kernig', label: "Kernig's Sign"),
            ExamFindingOption(id: 'brudzinski', label: "Brudzinski's Sign"),
          ],
        ),
      ],
    ),

    // -----------------------------------------------------------------------
    ExamSystemDefinition(
      id: 'skin',
      name: 'Skin / Dermatological',
      icon: LucideIcons.sparkles,
      normalNarrative: 'Skin warm, dry, and intact. No rashes, lesions, jaundice, or cyanosis.',
      keywordTriggers: ['rash', 'skin', 'wound', 'burn', 'itch', 'jaundice', 'lesion'],
      abnormalCategories: [
        ExamAbnormalCategory(
          id: 'rash',
          title: 'Rash / Skin Lesions',
          options: [
            ExamFindingOption(id: 'macular', label: 'Macular Rash'),
            ExamFindingOption(id: 'papular', label: 'Papular Rash'),
            ExamFindingOption(id: 'vesicular', label: 'Vesicular Rash'),
            ExamFindingOption(id: 'purpura', label: 'Purpura / Petechiae'),
            ExamFindingOption(id: 'urticaria', label: 'Urticaria / Hives'),
            ExamFindingOption(id: 'erythema', label: 'Erythema'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'wounds',
          title: 'Wounds / Trauma',
          options: [
            ExamFindingOption(id: 'laceration', label: 'Laceration'),
            ExamFindingOption(id: 'burn', label: 'Burn'),
            ExamFindingOption(id: 'ulcer', label: 'Pressure Ulcer / Non-healing Wound'),
            ExamFindingOption(id: 'cellulitis', label: 'Cellulitis'),
          ],
        ),
        ExamAbnormalCategory(
          id: 'color',
          title: 'Skin Color',
          options: [
            ExamFindingOption(id: 'pallor', label: 'Pallor'),
            ExamFindingOption(id: 'jaundice', label: 'Jaundice'),
            ExamFindingOption(id: 'cyanosis', label: 'Cyanosis'),
            ExamFindingOption(id: 'mottling', label: 'Mottling'),
          ],
        ),
      ],
    ),
  ];
}

// ---------------------------------------------------------------------------
// EXAM SYSTEM STATE
// ---------------------------------------------------------------------------

class ExamSystemState {
  final String systemId;
  ExamSystemStatus status;
  Map<String, Set<String>> selectedFindings; // categoryId -> selected finding ids
  String freeTextNotes;

  ExamSystemState({
    required this.systemId,
    this.status = ExamSystemStatus.notExamined,
    Map<String, Set<String>>? selectedFindings,
    this.freeTextNotes = '',
  }) : selectedFindings = selectedFindings ?? {};

  Map<String, dynamic> toMap() {
    return {
      'systemId': systemId,
      'status': status.name,
      'selectedFindings':
          selectedFindings.map((k, v) => MapEntry(k, v.toList())),
      'freeTextNotes': freeTextNotes,
    };
  }

  factory ExamSystemState.fromMap(Map<String, dynamic> map) {
    return ExamSystemState(
      systemId: map['systemId'] ?? '',
      status: ExamSystemStatus.values.firstWhere(
        (e) => e.name == map['status'],
        orElse: () => ExamSystemStatus.notExamined,
      ),
      selectedFindings: (map['selectedFindings'] as Map?)?.map(
            (k, v) => MapEntry(k as String, Set<String>.from(v as List? ?? [])),
          ) ??
          {},
      freeTextNotes: map['freeTextNotes'] ?? '',
    );
  }
}

// ---------------------------------------------------------------------------
// EXAM CONTEXT ENGINE
// ---------------------------------------------------------------------------

class ExamContextEngine {
  /// Returns system ids that should be auto-expanded based on chief complaint.
  static Set<String> getSuggestedSystemIds({
    required String chiefComplaint,
    String? departmentSpecialty,
  }) {
    final suggestions = <String>{};
    final lowerCc = chiefComplaint.toLowerCase().trim();

    for (final system in ExamSystemDefinition.allSystems) {
      for (final kw in system.keywordTriggers) {
        if (lowerCc.contains(kw)) {
          suggestions.add(system.id);
          break;
        }
      }
    }

    // Always include general appearance
    suggestions.add('general');

    // Department specialty defaults
    if (departmentSpecialty != null) {
      final lower = departmentSpecialty.toLowerCase();
      if (lower.contains('er') || lower.contains('emergency')) {
        suggestions.addAll(['cardiovascular', 'respiratory', 'neurological']);
      } else if (lower.contains('surgical')) {
        suggestions.addAll(['abdomen', 'musculoskeletal']);
      }
    }

    // Fallback
    if (suggestions.length <= 1) {
      suggestions.addAll(['cardiovascular', 'respiratory', 'abdomen']);
    }

    return suggestions;
  }
}

// ---------------------------------------------------------------------------
// EXAM NARRATIVE GENERATOR
// ---------------------------------------------------------------------------

class ExamNarrativeGenerator {
  static String generate(Map<String, ExamSystemState> states) {
    if (states.isEmpty) return 'Physical examination not documented.';

    final normalSystems = <String>[];
    final abnormalParts = <String>[];
    int totalExamined = 0;

    for (final sysDef in ExamSystemDefinition.allSystems) {
      final state = states[sysDef.id];
      if (state == null || state.status == ExamSystemStatus.notExamined) continue;

      totalExamined++;

      if (state.status == ExamSystemStatus.normal) {
        normalSystems.add(sysDef.name);
      } else if (state.status == ExamSystemStatus.abnormal) {
        final findings = <String>[];

        for (final cat in sysDef.abnormalCategories) {
          final selected = state.selectedFindings[cat.id] ?? {};
          if (selected.isEmpty) continue;
          final labels = cat.options
              .where((o) => selected.contains(o.id))
              .map((o) => o.label)
              .toList();
          if (labels.isNotEmpty) {
            findings.add('${cat.title}: ${labels.join(', ')}');
          }
        }

        if (state.freeTextNotes.trim().isNotEmpty) {
          findings.add(state.freeTextNotes.trim());
        }

        if (findings.isEmpty) {
          abnormalParts.add('${sysDef.name}: Abnormal findings noted.');
        } else {
          abnormalParts.add('${sysDef.name}: ${findings.join('; ')}.');
        }
      }
    }

    if (totalExamined == 0) return 'Physical examination not documented.';

    final buffer = StringBuffer('PHYSICAL EXAMINATION:\n');

    if (abnormalParts.isNotEmpty) {
      buffer.writeln('• ABNORMAL FINDINGS:');
      for (final part in abnormalParts) {
        buffer.writeln('  - $part');
      }
    }

    if (normalSystems.isNotEmpty) {
      buffer.writeln('• NORMAL: ${normalSystems.join(', ')} — unremarkable.');
    }

    return buffer.toString().trim();
  }

  /// Generates the narrative text for the full exam systemExam map
  /// (for backward compat with the existing clinical_entry model).
  static Map<String, String> toSystemExamMap(Map<String, ExamSystemState> states) {
    final result = <String, String>{};

    for (final sysDef in ExamSystemDefinition.allSystems) {
      final state = states[sysDef.id];
      if (state == null || state.status == ExamSystemStatus.notExamined) continue;

      if (state.status == ExamSystemStatus.normal) {
        result[sysDef.name] = sysDef.normalNarrative;
      } else {
        final findings = <String>[];
        for (final cat in sysDef.abnormalCategories) {
          final selected = state.selectedFindings[cat.id] ?? {};
          if (selected.isEmpty) continue;
          final labels = cat.options
              .where((o) => selected.contains(o.id))
              .map((o) => o.label)
              .toList();
          if (labels.isNotEmpty) {
            findings.add('${cat.title}: ${labels.join(', ')}');
          }
        }
        if (state.freeTextNotes.trim().isNotEmpty) {
          findings.add(state.freeTextNotes.trim());
        }
        result[sysDef.name] = findings.isEmpty
            ? 'Abnormal — see notes.'
            : findings.join('; ') + '.';
      }
    }
    return result;
  }
}
