/// SmartPhrase definitions and default catalog for clinical documentation.
///
/// Implements dot-phrase shortcuts (e.g. `.vitals`, `.soap`, `.trauma`)
/// with embedded dynamic tokens `@TOKEN@` and picklist placeholders `{a|b|c}`.
library;

class SmartPhrase {
  final String id;
  final String code; // e.g. "soap", "vitals", "trauma"
  final String title;
  final String content;
  final String category;
  final String? description;
  final bool isSystem;
  final String? department;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  const SmartPhrase({
    required this.id,
    required this.code,
    required this.title,
    required this.content,
    this.category = 'General',
    this.description,
    this.isSystem = true,
    this.department,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
  });

  /// The dot-triggered prefix, e.g. ".soap"
  String get trigger => '.$code';

  SmartPhrase copyWith({
    String? id,
    String? code,
    String? title,
    String? content,
    String? category,
    String? description,
    bool? isSystem,
    String? department,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return SmartPhrase(
      id: id ?? this.id,
      code: code ?? this.code,
      title: title ?? this.title,
      content: content ?? this.content,
      category: category ?? this.category,
      description: description ?? this.description,
      isSystem: isSystem ?? this.isSystem,
      department: department ?? this.department,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'code': code,
        'title': title,
        'content': content,
        'category': category,
        'description': description,
        'is_system': isSystem,
        'department': department,
        'created_by': createdBy,
        'created_at': createdAt?.toIso8601String(),
        'updated_at': updatedAt?.toIso8601String(),
      };

  factory SmartPhrase.fromMap(Map<String, dynamic> map) {
    return SmartPhrase(
      id: (map['id'] as String?) ?? '',
      code: (map['code'] as String?) ?? '',
      title: (map['title'] as String?) ?? '',
      content: (map['content'] as String?) ?? '',
      category: (map['category'] as String?) ?? 'General',
      description: map['description'] as String?,
      isSystem: map['is_system'] == true,
      department: map['department'] as String?,
      createdBy: map['created_by'] as String?,
      createdAt: map['created_at'] != null
          ? DateTime.tryParse(map['created_at'].toString())
          : null,
      updatedAt: map['updated_at'] != null
          ? DateTime.tryParse(map['updated_at'].toString())
          : null,
    );
  }
}

/// Standard built-in phrase library tailored for emergency & field hospital care.
abstract final class SmartPhraseCatalog {
  static const SmartPhrase vitals = SmartPhrase(
    id: 'sys-vitals',
    code: 'vitals',
    title: 'Latest Vital Signs',
    category: 'Vitals & Triage',
    description: 'Pulls the most recently recorded vital signs for the patient',
    content: 'Vitals recorded at @TIME@ (@DATE@):\n@VITALS@',
  );

  static const SmartPhrase soap = SmartPhrase(
    id: 'sys-soap',
    code: 'soap',
    title: 'SOAP Progress Note',
    category: 'General',
    description: 'Standard Subjective, Objective, Assessment, Plan format',
    content: '''SUBJECTIVE:
Patient is a @AGE@ @GENDER@ presenting with {acute|gradual|intermittent} symptoms.
Chief Complaint: @CHIEF_COMPLAINT@
History of Present Illness: {onset today|onset 2-3 days ago|chronic worsening}. Pain severity: {none (0/10)|mild (1-3/10)|moderate (4-6/10)|severe (7-10/10)}.
Allergies: @ALLERGIES@

OBJECTIVE:
Vitals: @VITALS@
Physical Exam: Patient is {alert and oriented|lethargic|confused|unresponsive}. Examination findings: {unremarkable|abnormal as documented below}.

ASSESSMENT:
Primary Impression: {trauma injury|acute surgical abdomen|wound infection|respiratory infection|dehydration|pain crisis}.
Triage Priority: @TRIAGE@

PLAN:
1. Resuscitation / Medication: {IV fluid resuscitation|PO analgesia|IV antibiotic therapy|wound debridement|splint immobilization}.
2. Diagnostics / Monitoring: {continuous monitoring|blood crossmatch sent|wound culture sent|observation on ward}.
3. Disposition: {discharge with prescriptions|admit to surgical ward|urgent OR transfer|transfer to intensive care}.''',
  );

  static const SmartPhrase trauma = SmartPhrase(
    id: 'sys-trauma',
    code: 'trauma',
    title: 'ATLS Trauma Survey',
    category: 'Trauma & Emergency',
    description: 'Primary and secondary survey for acute trauma resuscitation',
    content: '''ATLS PRIMARY & SECONDARY SURVEY:
A (Airway): {patent without obstruction|suctioned / oral airway placed|intubated with c-spine precautions|c-spine collar fitted}.
B (Breathing): {bilateral breath sounds clear and equal|tachypneic with accessory muscle use|diminished breath sounds on {left|right}|supplemental O2 administered} (RR: @RR@, SpO2: @SPO2@).
C (Circulation): {strong peripheral pulses|weak/thready pulses|active external bleeding controlled with pressure/tourniquet} (BP: @BP@, HR: @HR@).
D (Disability): GCS {15 (E4V5M6)|13-14 (mild)|9-12 (moderate)|<=8 (severe)}. Pupils {equal and reactive|sluggish|asymmetric/unilateral mydriasis}.
E (Exposure): Temp @TEMP@. {normothermic|active warming applied}. Secondary injury scan: {shrapnel wounds|blunt contusion|open fracture|penetrating laceration|burns}.''',
  );

  static const SmartPhrase normexam = SmartPhrase(
    id: 'sys-normexam',
    code: 'normexam',
    title: 'Normal Physical Examination',
    category: 'Assessment',
    description: 'Standard comprehensive negative physical examination',
    content: '''PHYSICAL EXAMINATION:
General: Well-nourished, @AGE@ @GENDER@, {in no acute distress|mild discomfort}, {alert and cooperative|calm}.
HEENT: Normocephalic, atraumatic. Pupils {equal, round, reactive to light}. Mucous membranes {moist|dry}.
Neck: Supple, non-tender. {no meningismus|no lymphadenopathy|trachea midline}.
Cardiovascular: Regular rate and rhythm. {normal S1/S2, no murmurs|tachycardic, no friction rub}. Peripheral pulses {2+ bilaterally|palpable}.
Pulmonary: Lungs clear to auscultation bilaterally. {no wheezes, rales, or rhonchi|symmetric chest expansion}.
Abdomen: {soft, non-tender, non-distended|no rebound or guarding|normoactive bowel sounds present}.
Extremities: {no deformities, edema, or cyanosis|full active range of motion}. Capillary refill {< 2 seconds|prolonged}.
Neurological: Alert and oriented x 3. Cranial nerves II-XII grossly intact. Sensation and motor strength symmetric in all four limbs.''',
  );

  static const SmartPhrase burn = SmartPhrase(
    id: 'sys-burn',
    code: 'burn',
    title: 'Burn Injury Assessment',
    category: 'Trauma & Emergency',
    description: 'Burn TBSA, inhalation screening, and resuscitation protocol',
    content: '''BURN ASSESSMENT:
TBSA Estimate: {< 10%|10-20%|20-30%|> 30%} total body surface area.
Depth: {superficial partial-thickness|deep partial-thickness|full-thickness}.
Mechanism: {flame/fire|scald/hot liquid|chemical|electrical|blast/flash}.
Inhalation Injury: {no evidence of airway compromise or soot|soot in nares/oropharynx - close airway monitoring indicated}.
Resuscitation: Parkland calculation initiated ({4 mL x kg x %TBSA}). First 8h volume: {titrated to urine output > 0.5 mL/kg/h}.
Local Care: {silver sulfadiazine dressing|sterile saline moist dressings|escharotomy evaluated}.''',
  );

  static const SmartPhrase discharge = SmartPhrase(
    id: 'sys-discharge',
    code: 'discharge',
    title: 'Discharge Summary',
    category: 'Discharge',
    description: 'Standard inpatient/ward discharge summary and instructions',
    content: '''FIELD HOSPITAL DISCHARGE SUMMARY:
Patient: @NAME@ (@AGE@ @GENDER@)
Discharge Date: @DATE@ at @TIME@
Discharge Status: {ambulatory, clinically stable|improved, tolerating oral intake|wound healing appropriately}.
Discharge Medications:
{Oral antibiotics regimen completed|Analgesic prescription provided|No new medications indicated}.
Wound Care & Instructions:
{Dressing change in 48 hours|Keep wound clean and dry|Suture removal scheduled in {5|7|10} days}.
Red Flag Warnings:
Patient instructed to return immediately if experiencing: high fever, progressive swelling, purulent discharge, or escalating pain.
Follow-up: {Return to Outpatient Clinic in 3 days|Community health team follow-up|No scheduled follow-up required}.''',
  );

  /// Default collection of all system phrases.
  static const List<SmartPhrase> defaults = [
    vitals,
    soap,
    trauma,
    normexam,
    burn,
    discharge,
  ];

  /// Find phrase by dot trigger (e.g. "soap" or ".soap")
  static SmartPhrase? find(String codeOrTrigger) {
    final clean = codeOrTrigger.startsWith('.')
        ? codeOrTrigger.substring(1).toLowerCase()
        : codeOrTrigger.toLowerCase();
    for (final phrase in defaults) {
      if (phrase.code.toLowerCase() == clean) return phrase;
    }
    return null;
  }
}
