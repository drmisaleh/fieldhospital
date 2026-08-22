class DiagnosisLibraryItem {
  final String diagnosisName;
  final String icd10Code;
  final String icd10Title;
  final String snomedCode;
  final String snomedTitle;
  final String bodySystem;
  final String category;
  final String? defaultBodySite;
  final String? defaultLaterality;
  final List<String> commonSymptoms;
  final List<String> commonDifferentials;

  const DiagnosisLibraryItem({
    required this.diagnosisName,
    required this.icd10Code,
    required this.icd10Title,
    required this.snomedCode,
    required this.snomedTitle,
    required this.bodySystem,
    required this.category,
    this.defaultBodySite,
    this.defaultLaterality,
    this.commonSymptoms = const [],
    this.commonDifferentials = const [],
  });
}

class SymptomSuggestionRule {
  final String symptomPattern;
  final List<String> suggestedDiagnosisNames;

  const SymptomSuggestionRule({
    required this.symptomPattern,
    required this.suggestedDiagnosisNames,
  });
}

class DiagnosisDictionaryService {
  static final DiagnosisDictionaryService _instance = DiagnosisDictionaryService._internal();
  factory DiagnosisDictionaryService() => _instance;
  DiagnosisDictionaryService._internal();

  static const List<DiagnosisLibraryItem> library = [
    // General Surgery & Abdomen
    DiagnosisLibraryItem(
      diagnosisName: 'Acute Appendicitis',
      icd10Code: 'K35.80',
      icd10Title: 'Unspecified acute appendicitis',
      snomedCode: '85189001',
      snomedTitle: 'Acute appendicitis',
      bodySystem: 'Gastrointestinal',
      category: 'Surgery',
      defaultBodySite: 'Right Lower Quadrant Abdomen',
      commonSymptoms: ['Right Iliac Fossa Pain', 'Anorexia', 'Nausea/Vomiting', 'Fever', 'Rebound Tenderness'],
      commonDifferentials: ['Mesenteric Adenitis', 'Ovarian Torsion', 'Ureteric Stone', 'Meckel\'s Diverticulitis', 'Ectopic Pregnancy'],
    ),
    DiagnosisLibraryItem(
      diagnosisName: 'Acute Cholecystitis',
      icd10Code: 'K81.0',
      icd10Title: 'Acute cholecystitis',
      snomedCode: '76581006',
      snomedTitle: 'Acute cholecystitis',
      bodySystem: 'Gastrointestinal',
      category: 'Surgery',
      defaultBodySite: 'Right Upper Quadrant Abdomen',
      commonSymptoms: ['Right Upper Quadrant Pain', 'Murphy\'s Sign', 'Fever', 'Nausea/Vomiting', 'Leukocytosis'],
      commonDifferentials: ['Symptomatic Cholelithiasis', 'Acute Pancreatitis', 'Peptic Ulcer Disease', 'Acute Hepatitis'],
    ),
    DiagnosisLibraryItem(
      diagnosisName: 'Acute Pancreatitis',
      icd10Code: 'K85.90',
      icd10Title: 'Acute pancreatitis, unspecified',
      snomedCode: '197456007',
      snomedTitle: 'Acute pancreatitis',
      bodySystem: 'Gastrointestinal',
      category: 'Internal Medicine / Surgery',
      defaultBodySite: 'Epigastrium radiating to back',
      commonSymptoms: ['Severe Epigastric Pain', 'Radiation to Back', 'Elevated Serum Lipase/Amylase', 'Nausea', 'Vomiting'],
      commonDifferentials: ['Acute Cholecystitis', 'Perforated Peptic Ulcer', 'Aortic Dissection', 'Intestinal Ischemia'],
    ),
    DiagnosisLibraryItem(
      diagnosisName: 'Inguinal Hernia',
      icd10Code: 'K40.90',
      icd10Title: 'Unilateral inguinal hernia, without obstruction or gangrene',
      snomedCode: '396232000',
      snomedTitle: 'Inguinal hernia',
      bodySystem: 'Gastrointestinal / Musculoskeletal',
      category: 'Surgery',
      defaultBodySite: 'Inguinal Canal',
      defaultLaterality: 'Right',
      commonSymptoms: ['Groin Swelling', 'Pain on Straining', 'Bulge in Inguinal Area'],
      commonDifferentials: ['Femoral Hernia', 'Hydrocele', 'Testicular Torsion', 'Lymphadenopathy'],
    ),

    // Cardiovascular
    DiagnosisLibraryItem(
      diagnosisName: 'Acute Coronary Syndrome (ST-Elevation MI)',
      icd10Code: 'I21.3',
      icd10Title: 'ST elevation (STEMI) myocardial infarction of unspecified site',
      snomedCode: '401303003',
      snomedTitle: 'Acute ST segment elevation myocardial infarction',
      bodySystem: 'Cardiovascular',
      category: 'Cardiology / Emergency',
      defaultBodySite: 'Precordium / Retrosternal',
      commonSymptoms: ['Substernal Chest Pain', 'Radiation to Jaw/Left Arm', 'Diaphoresis', 'Dyspnea', 'Troponin Elevation'],
      commonDifferentials: ['Aortic Dissection', 'Pulmonary Embolism', 'Acute Pericarditis', 'GERD', 'Pneumothorax'],
    ),
    DiagnosisLibraryItem(
      diagnosisName: 'Essential (Primary) Hypertension',
      icd10Code: 'I10',
      icd10Title: 'Essential (primary) hypertension',
      snomedCode: '59621000',
      snomedTitle: 'Essential hypertension',
      bodySystem: 'Cardiovascular',
      category: 'Chronic Conditions',
      commonSymptoms: ['Elevated Blood Pressure', 'Occasional Occipital Headache', 'Asymptomatic'],
      commonDifferentials: ['Secondary Hypertension', 'White Coat Hypertension', 'Renovascular Hypertension'],
    ),
    DiagnosisLibraryItem(
      diagnosisName: 'Congestive Heart Failure',
      icd10Code: 'I50.9',
      icd10Title: 'Heart failure, unspecified',
      snomedCode: '84114007',
      snomedTitle: 'Heart failure',
      bodySystem: 'Cardiovascular',
      category: 'Cardiology / Chronic Conditions',
      commonSymptoms: ['Exertional Dyspnea', 'Orthopnea', 'Paroxysmal Nocturnal Dyspnea', 'Bilateral Pedaldema', 'Elevated BNP'],
      commonDifferentials: ['COPD Exacerbation', 'Chronic Kidney Disease', 'Cirrhosis', 'Acute Pulmonary Embolism'],
    ),

    // Respiratory
    DiagnosisLibraryItem(
      diagnosisName: 'Community-Acquired Pneumonia',
      icd10Code: 'J18.9',
      icd10Title: 'Pneumonia, unspecified organism',
      snomedCode: '385093006',
      snomedTitle: 'Community acquired pneumonia',
      bodySystem: 'Respiratory',
      category: 'Pulmonology / Infectious Disease',
      defaultBodySite: 'Lungs',
      defaultLaterality: 'Bilateral',
      commonSymptoms: ['Productive Cough', 'Fever with Chills', 'Pleuritic Chest Pain', 'Crackles/Rales', 'Lobar Infiltrate on CXR'],
      commonDifferentials: ['Acute Bronchitis', 'COPD Exacerbation', 'Pulmonary Embolism', 'Pulmonary Tuberculosis'],
    ),
    DiagnosisLibraryItem(
      diagnosisName: 'Bronchial Asthma',
      icd10Code: 'J45.909',
      icd10Title: 'Unspecified asthma, uncomplicated',
      snomedCode: '195967001',
      snomedTitle: 'Asthma',
      bodySystem: 'Respiratory',
      category: 'Pulmonology / Chronic Conditions',
      commonSymptoms: ['Wheezing', 'Shortness of Breath', 'Chest Tightness', 'Nocturnal Cough'],
      commonDifferentials: ['COPD', 'Congestive Heart Failure', 'Vocal Cord Dysfunction', 'Foreign Body Aspiration'],
    ),

    // Endocrine / Metabolic
    DiagnosisLibraryItem(
      diagnosisName: 'Type 2 Diabetes Mellitus',
      icd10Code: 'E11.9',
      icd10Title: 'Type 2 diabetes mellitus without complications',
      snomedCode: '44054006',
      snomedTitle: 'Type 2 diabetes mellitus',
      bodySystem: 'Endocrine / Metabolic',
      category: 'Chronic Conditions',
      commonSymptoms: ['Polyuria', 'Polydipsia', 'Unexplained Weight Loss', 'Elevated HbA1c / Fasting Glucose'],
      commonDifferentials: ['Type 1 Diabetes Mellitus', 'Diabetes Insipidus', 'Impaired Glucose Tolerance'],
    ),
    DiagnosisLibraryItem(
      diagnosisName: 'Diabetic Ketoacidosis (DKA)',
      icd10Code: 'E11.10',
      icd10Title: 'Type 2 diabetes mellitus with ketoacidosis without coma',
      snomedCode: '420422005',
      snomedTitle: 'Diabetic ketoacidosis',
      bodySystem: 'Endocrine / Emergency',
      category: 'Endocrine / Emergency',
      commonSymptoms: ['Hyperglycemia', 'Anion Gap Metabolic Acidosis', 'Kussmaul Breathing', 'Fruity Breath Odor', 'Nausea/Vomiting'],
      commonDifferentials: ['Hyperosmolar Hyperglycemic State (HHS)', 'Starvation Ketoacidosis', 'Alcoholic Ketoacidosis'],
    ),

    // Renal / Urology
    DiagnosisLibraryItem(
      diagnosisName: 'Ureteric Stone / Nephrolithiasis',
      icd10Code: 'N20.1',
      icd10Title: 'Calculus of ureter',
      snomedCode: '95570007',
      snomedTitle: 'Calculus of ureter',
      bodySystem: 'Renal / Urinary',
      category: 'Urology / Emergency',
      defaultBodySite: 'Ureter / Flank',
      defaultLaterality: 'Right',
      commonSymptoms: ['Colicky Flank Pain radiating to Groin', 'Microscopic/Macroscopic Hematuria', 'Dysuria', 'Costovertebral Angle Tenderness'],
      commonDifferentials: ['Acute Appendicitis', 'Pyelonephritis', 'Ovarian Torsion', 'Renal Cell Carcinoma', 'Abdominal Aortic Aneurysm'],
    ),
    DiagnosisLibraryItem(
      diagnosisName: 'Acute Pyelonephritis',
      icd10Code: 'N10',
      icd10Title: 'Acute pyelonephritis',
      snomedCode: '9826008',
      snomedTitle: 'Acute pyelonephritis',
      bodySystem: 'Renal / Urinary',
      category: 'Infectious Disease / Urology',
      defaultBodySite: 'Kidneys',
      commonSymptoms: ['High Fever & Rigors', 'Flank Pain', 'CVA Tenderness', 'Pyuria', 'Bacteriuria'],
      commonDifferentials: ['Uncomplicated UTI (Cystitis)', 'Nephrolithiasis', 'Pelvic Inflammatory Disease', 'Perinephric Abscess'],
    ),

    // Obstetrics & Gynecology
    DiagnosisLibraryItem(
      diagnosisName: 'Ectopic Pregnancy',
      icd10Code: 'O00.90',
      icd10Title: 'Unspecified ectopic pregnancy without intrauterine pregnancy',
      snomedCode: '34801009',
      snomedTitle: 'Ectopic pregnancy',
      bodySystem: 'Reproductive / OBGYN',
      category: 'OB/GYN / Emergency',
      defaultBodySite: 'Fallopian Tube',
      commonSymptoms: ['Amenorrhea', 'Pelvic Pain', 'Vaginal Bleeding', 'Positive beta-hCG', 'Adnexal Mass'],
      commonDifferentials: ['Acute Appendicitis', 'Ovarian Cyst Rupture/Torsion', 'Threatened Abortion', 'Pelvic Inflammatory Disease'],
    ),
  ];

  static const List<SymptomSuggestionRule> symptomRules = [
    SymptomSuggestionRule(
      symptomPattern: 'right iliac fossa pain',
      suggestedDiagnosisNames: [
        'Acute Appendicitis',
        'Ureteric Stone / Nephrolithiasis',
        'Ectopic Pregnancy',
      ],
    ),
    SymptomSuggestionRule(
      symptomPattern: 'chest pain',
      suggestedDiagnosisNames: [
        'Acute Coronary Syndrome (ST-Elevation MI)',
        'Community-Acquired Pneumonia',
        'Congestive Heart Failure',
      ],
    ),
    SymptomSuggestionRule(
      symptomPattern: 'fever',
      suggestedDiagnosisNames: [
        'Community-Acquired Pneumonia',
        'Acute Pyelonephritis',
        'Acute Appendicitis',
        'Acute Cholecystitis',
      ],
    ),
    SymptomSuggestionRule(
      symptomPattern: 'flank pain',
      suggestedDiagnosisNames: [
        'Ureteric Stone / Nephrolithiasis',
        'Acute Pyelonephritis',
      ],
    ),
    SymptomSuggestionRule(
      symptomPattern: 'shortness of breath',
      suggestedDiagnosisNames: [
        'Community-Acquired Pneumonia',
        'Bronchial Asthma',
        'Congestive Heart Failure',
        'Acute Coronary Syndrome (ST-Elevation MI)',
      ],
    ),
    SymptomSuggestionRule(
      symptomPattern: 'hyperglycemia',
      suggestedDiagnosisNames: [
        'Type 2 Diabetes Mellitus',
        'Diabetic Ketoacidosis (DKA)',
      ],
    ),
  ];

  /// Search library by query string (matching name, ICD, SNOMED, category, symptoms)
  List<DiagnosisLibraryItem> search(String query) {
    if (query.trim().isEmpty) return library;
    final q = query.trim().toLowerCase();
    return library.where((item) {
      return item.diagnosisName.toLowerCase().contains(q) ||
          item.icd10Code.toLowerCase().contains(q) ||
          item.snomedCode.toLowerCase().contains(q) ||
          item.bodySystem.toLowerCase().contains(q) ||
          item.category.toLowerCase().contains(q) ||
          item.commonSymptoms.any((s) => s.toLowerCase().contains(q));
    }).toList();
  }

  /// Get suggested diagnoses given a list of symptoms or chief complaints
  List<DiagnosisLibraryItem> suggestDiagnosesForSymptoms(List<String> symptoms) {
    if (symptoms.isEmpty) return [];
    final Set<String> matchedNames = {};

    for (final sym in symptoms) {
      final sLower = sym.toLowerCase();
      for (final rule in symptomRules) {
        if (sLower.contains(rule.symptomPattern)) {
          matchedNames.addAll(rule.suggestedDiagnosisNames);
        }
      }
      for (final item in library) {
        if (item.commonSymptoms.any((cs) => cs.toLowerCase().contains(sLower))) {
          matchedNames.add(item.diagnosisName);
        }
      }
    }

    return library.where((item) => matchedNames.contains(item.diagnosisName)).toList();
  }

  /// Get list of unique categories
  List<String> getCategories() {
    final set = <String>{};
    for (final item in library) {
      set.add(item.category);
    }
    return set.toList()..sort();
  }

  /// Get list of unique body systems
  List<String> getBodySystems() {
    return [
      'Cardiovascular',
      'Respiratory',
      'Gastrointestinal',
      'Renal / Urinary',
      'Nervous / Neurological',
      'Endocrine / Metabolic',
      'Musculoskeletal',
      'Reproductive / OBGYN',
      'Infectious Disease',
      'Hematology / Oncology',
      'Dermatology',
      'ENT / Ophthalmic',
    ];
  }
}
