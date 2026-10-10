import 'clinical_entry.dart';
import 'clinical_module.dart';

/// One section of a note type: the key its text is stored under, the
/// heading a clinician sees, and an optional hint.
///
/// The key is the identity and never changes once notes hold text under
/// it; the title is a label an administrator may rename. Renaming moves no
/// text, which is what makes headings safe to preset.
class NoteSectionSpec {
  final String key;
  final String title;
  final String? hint;

  const NoteSectionSpec(this.key, this.title, {this.hint});

  Map<String, dynamic> toMap() => {'key': key, 'title': title, 'hint': ?hint};

  static NoteSectionSpec? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final key = raw['key']?.toString().trim() ?? '';
    final title = raw['title']?.toString().trim() ?? '';
    if (key.isEmpty) return null;
    final hint = raw['hint']?.toString().trim();
    return NoteSectionSpec(
      key,
      title.isEmpty ? key : title,
      hint: hint == null || hint.isEmpty ? null : hint,
    );
  }

  static List<NoteSectionSpec> listFrom(Object? raw) => [
    if (raw is List)
      for (final item in raw) ?fromMap(item),
  ];

  /// A key for a section an administrator titled [title]: lowerCamelCase
  /// of its words, made unique against [taken] with a numeric suffix.
  /// "Reason for Transfer" becomes `reasonForTransfer`; an empty or
  /// symbol-only title becomes `section`.
  static String keyFromTitle(String title, {Set<String> taken = const {}}) {
    final words = title
        .split(RegExp(r'[^A-Za-z0-9]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    var key = words.isEmpty
        ? 'section'
        : [
            words.first.toLowerCase(),
            for (final w in words.skip(1))
              w[0].toUpperCase() + w.substring(1).toLowerCase(),
          ].join();
    if (RegExp(r'^[0-9]').hasMatch(key)) key = 'section$key';
    var candidate = key;
    var n = 2;
    while (taken.contains(candidate)) {
      candidate = '$key${n++}';
    }
    return candidate;
  }

  /// The sections of a built-in shape that a template may not hide,
  /// because something other than the clinician writes into them: the
  /// chief complaint drives the HPI template and the suggested systems,
  /// and the HPI, ROS and examination sentences are generated from the
  /// structured editors. A generic note's narrative is where every
  /// catalogue-only type documents until it has a shape of its own.
  static Set<String> requiredFor(ClinicalEntryType type) {
    switch (type) {
      case ClinicalEntryType.fullHxEx:
        return const {
          'chiefComplaint',
          'hpi',
          'rosNarrative',
          'physicalExamNarrative',
        };
      case ClinicalEntryType.initialAssessment:
        return const {'chiefComplaint'};
      case ClinicalEntryType.genericNote:
        return const {'content'};
      case ClinicalEntryType.diagnosis:
      case ClinicalEntryType.consultation:
      case ClinicalEntryType.planOrders:
      case ClinicalEntryType.clinicalProgress:
      case ClinicalEntryType.nurseProgress:
        return const {};
    }
  }

  /// The sections of a built-in shape, as the app has always shown them:
  /// the string fields of its payload class, in reading order. The
  /// catalogue is seeded from this and, for these eight codes, may only
  /// retitle, reorder and hide — a key the class does not have would be
  /// dropped on the next save.
  static List<NoteSectionSpec> builtInFor(ClinicalEntryType type) {
    switch (type) {
      case ClinicalEntryType.initialAssessment:
        return const [
          NoteSectionSpec('chiefComplaint', 'Chief Complaint'),
          NoteSectionSpec('hpi', 'History of Present Illness'),
          NoteSectionSpec('pastMedicalHistory', 'Past Medical History'),
          NoteSectionSpec('allergies', 'Allergies'),
          NoteSectionSpec('currentMedications', 'Current Medications'),
          NoteSectionSpec('initialImpression', 'Initial Impression'),
          NoteSectionSpec('differentialDiagnosis', 'Differential Diagnosis'),
        ];
      case ClinicalEntryType.fullHxEx:
        return const [
          NoteSectionSpec('chiefComplaint', 'Chief Complaint'),
          NoteSectionSpec('hpi', 'History of Present Illness'),
          NoteSectionSpec('pastMedicalHistory', 'Past Medical History'),
          NoteSectionSpec('familySocialHistory', 'Family & Social History'),
          NoteSectionSpec('allergies', 'Allergies'),
          NoteSectionSpec('currentMedications', 'Current Medications'),
          NoteSectionSpec('rosNarrative', 'Review of Systems'),
          NoteSectionSpec('physicalExamNarrative', 'Physical Examination'),
          NoteSectionSpec('clinicalImpression', 'Clinical Impression'),
          NoteSectionSpec('differentialDiagnosis', 'Differential Diagnosis'),
          NoteSectionSpec('assessmentAndPlan', 'Assessment & Plan'),
        ];
      case ClinicalEntryType.diagnosis:
        return const [
          NoteSectionSpec('diagnosisName', 'Diagnosis'),
          NoteSectionSpec('icd10Code', 'ICD-10 Code'),
          NoteSectionSpec('notes', 'Notes'),
        ];
      case ClinicalEntryType.consultation:
        return const [
          NoteSectionSpec('specialty', 'Specialty'),
          NoteSectionSpec('consultantName', 'Consultant'),
          NoteSectionSpec('reasonForConsultation', 'Reason for Consultation'),
          NoteSectionSpec('assessment', 'Assessment'),
          NoteSectionSpec('recommendations', 'Recommendations'),
          NoteSectionSpec('followUpDetails', 'Follow-up Details'),
        ];
      case ClinicalEntryType.planOrders:
        return const [
          NoteSectionSpec('nursingInstructions', 'Nursing Instructions'),
          NoteSectionSpec('followUpPlan', 'Follow-up Plan'),
          NoteSectionSpec(
            'admissionDispositionPlan',
            'Admission / Disposition Plan',
          ),
        ];
      case ClinicalEntryType.clinicalProgress:
        return const [
          NoteSectionSpec('subjective', 'Subjective'),
          NoteSectionSpec('objective', 'Objective'),
          NoteSectionSpec('assessment', 'Assessment'),
          NoteSectionSpec('plan', 'Plan'),
          NoteSectionSpec('patientCondition', 'Patient Condition'),
        ];
      case ClinicalEntryType.nurseProgress:
        return const [
          NoteSectionSpec('shift', 'Shift'),
          NoteSectionSpec('nursingAssessment', 'Nursing Assessment'),
          NoteSectionSpec('interventions', 'Interventions'),
          NoteSectionSpec('vitalSignsSummary', 'Vital Signs Summary'),
          NoteSectionSpec('nursingPlanHandover', 'Nursing Plan / Handover'),
          NoteSectionSpec('patientCondition', 'Patient Condition'),
        ];
      case ClinicalEntryType.genericNote:
        return const [
          NoteSectionSpec('title', 'Title'),
          NoteSectionSpec('content', 'Note'),
        ];
    }
  }
}

/// One row of `clinical_note_types`: a note type the facility offers.
///
/// The catalogue is display and policy metadata, not a schema. The eight
/// codes matching [ClinicalEntryType] have bespoke payload shapes in the
/// app; a code added later documents through the generic note shape, a
/// title and a narrative. What the catalogue does decide, as soon as it is
/// saved: whether a signed note of the type waits for a cosignature, and
/// whether reading it needs the sensitive-note permission.
class ClinicalNoteTypeDefinition {
  final String id;

  /// The stable key a note row carries. Never changes once notes hold it.
  final String code;
  final String name;
  final String? description;
  final String? category;

  /// A signed note of this type joins the cosign queue until endorsed.
  final bool requiresCosign;

  /// Reading a note of this type needs `read_sensitive_note`, strictly:
  /// an administrator's role does not inherit it.
  final bool isSensitive;

  /// A permission needed to author this type, or null for the general
  /// progress-note gate.
  final String? allowedPermission;

  /// Whether the facility offers it. Inactive types keep their notes.
  final bool active;
  final int sortOrder;

  /// The sections the composer shows, in order. Empty means the app's
  /// built-in list for the code, which is what every row had before the
  /// column existed.
  final List<NoteSectionSpec> sections;

  /// The module whose page lists notes of this type, and offers to start
  /// one, or null.
  final ClinicalModule? clinicalModule;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const ClinicalNoteTypeDefinition({
    this.id = '',
    required this.code,
    required this.name,
    this.description,
    this.category,
    this.requiresCosign = false,
    this.isSensitive = false,
    this.allowedPermission,
    this.active = true,
    this.sortOrder = 1000,
    this.sections = const [],
    this.clinicalModule,
    this.createdAt,
    this.updatedAt,
  });

  /// Whether the app renders this type with a purpose-built form rather
  /// than the generic title-and-narrative shape.
  bool get hasBespokeShape =>
      ClinicalEntryType.values.any((t) => t.name == code);

  /// The seeded categories, for grouping and for the editor's picker.
  static const List<String> categories = [
    'assessment',
    'consultation',
    'plan',
    'progress',
    'procedure',
    'discharge',
    'other',
  ];

  /// A code is lowerCamelCase, because [ClinicalEntryType.name] is and the
  /// column round-trips both.
  static final RegExp codeShape = RegExp(r'^[a-z][A-Za-z0-9]*$');

  static int compare(
    ClinicalNoteTypeDefinition a,
    ClinicalNoteTypeDefinition b,
  ) => a.sortOrder != b.sortOrder
      ? a.sortOrder.compareTo(b.sortOrder)
      : a.name.toLowerCase().compareTo(b.name.toLowerCase());

  ClinicalNoteTypeDefinition copyWith({
    String? id,
    String? code,
    String? name,
    String? description,
    String? category,
    bool? requiresCosign,
    bool? isSensitive,
    String? allowedPermission,
    bool? active,
    int? sortOrder,
    List<NoteSectionSpec>? sections,
    ClinicalModule? clinicalModule,
    bool clearClinicalModule = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => ClinicalNoteTypeDefinition(
    id: id ?? this.id,
    code: code ?? this.code,
    name: name ?? this.name,
    description: description ?? this.description,
    category: category ?? this.category,
    requiresCosign: requiresCosign ?? this.requiresCosign,
    isSensitive: isSensitive ?? this.isSensitive,
    allowedPermission: allowedPermission ?? this.allowedPermission,
    active: active ?? this.active,
    sortOrder: sortOrder ?? this.sortOrder,
    sections: sections ?? this.sections,
    clinicalModule: clearClinicalModule
        ? null
        : (clinicalModule ?? this.clinicalModule),
    createdAt: createdAt ?? this.createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
  );

  Map<String, dynamic> toMap() => {
    'id': id,
    'code': code,
    'name': name,
    'description': description,
    'category': category,
    'requiresCosign': requiresCosign,
    'isSensitive': isSensitive,
    'allowedPermission': allowedPermission,
    'active': active,
    'sortOrder': sortOrder,
    'sections': [for (final s in sections) s.toMap()],
    // Always sent, so taking the tag off reaches the column.
    'clinicalModule': clinicalModule?.wire,
    'createdAt': createdAt?.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
  };

  factory ClinicalNoteTypeDefinition.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    DateTime? date(Object? v) =>
        v == null ? null : DateTime.tryParse(v.toString());
    String? text(Object? v) {
      final s = v?.toString().trim();
      return s == null || s.isEmpty ? null : s;
    }

    return ClinicalNoteTypeDefinition(
      id: docId ?? map['id']?.toString() ?? '',
      code: map['code']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      description: text(map['description']),
      category: text(map['category']),
      requiresCosign: map['requiresCosign'] == true,
      isSensitive: map['isSensitive'] == true,
      allowedPermission: text(map['allowedPermission']),
      active: map['active'] != false,
      sortOrder: (map['sortOrder'] as num?)?.toInt() ?? 1000,
      sections: NoteSectionSpec.listFrom(map['sections']),
      clinicalModule: ClinicalModule.fromWire(
        (map['clinicalModule'] ?? map['clinical_module'])?.toString(),
      ),
      createdAt: date(map['createdAt']),
      updatedAt: date(map['updatedAt']),
    );
  }

  /// The trauma assessment as 20261231700000 seeds it: the order an injured
  /// patient is assessed in, on the trauma module.
  static final ClinicalNoteTypeDefinition traumaAssessment =
      ClinicalNoteTypeDefinition(
    id: 'nt_$traumaAssessmentCode',
    code: traumaAssessmentCode,
    name: 'Trauma Assessment',
    description:
        "An injured patient's assessment, in the order of the primary survey",
    category: 'assessment',
    sortOrder: 15,
    clinicalModule: ClinicalModule.trauma,
    sections: const [
      NoteSectionSpec('handover', 'Handover (MIST)',
          hint: 'Mechanism, injuries found, signs, treatment so far'),
      NoteSectionSpec('primarySurvey', 'Primary survey'),
      NoteSectionSpec('adjuncts', 'Adjuncts',
          hint: 'eFAST, chest and pelvis films, bloods, gas'),
      NoteSectionSpec('ample', 'AMPLE history',
          hint: 'Allergies, medicines, past history, last meal, events'),
      NoteSectionSpec('secondarySurvey', 'Secondary survey',
          hint: 'Head to toe, front and back'),
      NoteSectionSpec('impression', 'Impression'),
      NoteSectionSpec('plan', 'Plan'),
    ],
    createdAt: DateTime(2026, 12, 31),
  );

  /// The catalogue as seeded by 20260923400000: the eight in-use codes
  /// active, six further ones inactive. What the mock offers, and what the
  /// panel shows before the table has loaded.
  static List<ClinicalNoteTypeDefinition> seeded() {
    ClinicalNoteTypeDefinition t(
      String code,
      String name,
      String description,
      String category,
      int order, {
      bool active = true,
      bool cosign = false,
      List<NoteSectionSpec>? sections,
    }) => ClinicalNoteTypeDefinition(
      id: 'nt_$code',
      code: code,
      name: name,
      description: description,
      category: category,
      sortOrder: order,
      active: active,
      requiresCosign: cosign,
      sections:
          sections ??
          NoteSectionSpec.builtInFor(ClinicalEntryType.fromString(code)),
      createdAt: DateTime(2026, 9, 23),
    );
    const s = NoteSectionSpec.new;
    return [
      t(
        'initialAssessment',
        'Initial Assessment',
        'First clinical assessment of an encounter',
        'assessment',
        10,
      ),
      t(
        'fullHxEx',
        'Full History & Examination',
        'Complete history and physical examination',
        'assessment',
        20,
      ),
      t(
        'diagnosis',
        'Diagnosis',
        'Coded diagnosis with clinical reasoning',
        'assessment',
        30,
      ),
      t(
        'consultation',
        'Consultation',
        'Specialty opinion on a referred question',
        'consultation',
        40,
      ),
      t(
        'planOrders',
        'Plan & Orders',
        'Management plan and the orders carrying it out',
        'plan',
        50,
      ),
      t(
        'clinicalProgress',
        'Progress Note',
        'Interval clinical progress',
        'progress',
        60,
      ),
      t(
        'nurseProgress',
        'Nursing Note',
        'Nursing observations and interventions',
        'progress',
        70,
      ),
      t('genericNote', 'Note', 'Free clinical note', 'other', 80),
      t(
        'procedureNote',
        'Procedure Note',
        'Bedside or minor procedure record',
        'procedure',
        90,
        active: false,
        sections: [
          s('indication', 'Indication'),
          s('consent', 'Consent'),
          s('procedure', 'Procedure'),
          s('findings', 'Findings'),
          s('complications', 'Complications'),
          s('postProcedurePlan', 'Post-procedure Plan'),
        ],
      ),
      t(
        'operativeNote',
        'Operative Note',
        'Operative findings and technique',
        'procedure',
        100,
        active: false,
        sections: [
          s('preoperativeDiagnosis', 'Pre-operative Diagnosis'),
          s('postoperativeDiagnosis', 'Post-operative Diagnosis'),
          s('procedure', 'Procedure'),
          s('findings', 'Findings'),
          s('technique', 'Technique'),
          s('complications', 'Complications'),
          s('postoperativePlan', 'Post-operative Plan'),
        ],
      ),
      t(
        'preoperativeNote',
        'Pre-operative Note',
        'Pre-operative assessment and fitness',
        'procedure',
        110,
        active: false,
        sections: [
          s('plannedProcedure', 'Planned Procedure'),
          s('indication', 'Indication'),
          s('history', 'History'),
          s('examination', 'Examination'),
          s('anaestheticRisk', 'Anaesthetic Risk'),
          s('plan', 'Plan'),
        ],
      ),
      t(
        'postoperativeNote',
        'Post-operative Note',
        'Immediate post-operative course',
        'procedure',
        120,
        active: false,
        sections: [
          s('procedurePerformed', 'Procedure Performed'),
          s('condition', 'Condition'),
          s('analgesia', 'Analgesia'),
          s('instructions', 'Instructions'),
          s('plan', 'Plan'),
        ],
      ),
      t(
        'dischargeSummary',
        'Discharge Summary',
        'Summary of the admission at discharge',
        'discharge',
        130,
        active: false,
        cosign: true,
        sections: [
          s('presentingComplaint', 'Presenting Complaint'),
          s('hospitalCourse', 'Hospital Course'),
          s('diagnoses', 'Diagnoses'),
          s('dischargeMedications', 'Medications on Discharge'),
          s('followUp', 'Follow-up'),
        ],
      ),
      t(
        'transferNote',
        'Transfer Note',
        'Handover on transfer to another facility',
        'discharge',
        140,
        active: false,
        sections: [
          s('reasonForTransfer', 'Reason for Transfer'),
          s('conditionAtTransfer', 'Condition at Transfer'),
          s('treatmentGiven', 'Treatment Given'),
          s('outstandingTasks', 'Outstanding Tasks'),
        ],
      ),
      traumaAssessment,
    ];
  }
}
