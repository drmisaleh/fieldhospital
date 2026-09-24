import 'clinical_entry.dart';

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
      createdAt: date(map['createdAt']),
      updatedAt: date(map['updatedAt']),
    );
  }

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
    }) => ClinicalNoteTypeDefinition(
      id: 'nt_$code',
      code: code,
      name: name,
      description: description,
      category: category,
      sortOrder: order,
      active: active,
      requiresCosign: cosign,
      createdAt: DateTime(2026, 9, 23),
    );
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
      ),
      t(
        'operativeNote',
        'Operative Note',
        'Operative findings and technique',
        'procedure',
        100,
        active: false,
      ),
      t(
        'preoperativeNote',
        'Pre-operative Note',
        'Pre-operative assessment and fitness',
        'procedure',
        110,
        active: false,
      ),
      t(
        'postoperativeNote',
        'Post-operative Note',
        'Immediate post-operative course',
        'procedure',
        120,
        active: false,
      ),
      t(
        'dischargeSummary',
        'Discharge Summary',
        'Summary of the admission at discharge',
        'discharge',
        130,
        active: false,
        cosign: true,
      ),
      t(
        'transferNote',
        'Transfer Note',
        'Handover on transfer to another facility',
        'discharge',
        140,
        active: false,
      ),
    ];
  }
}
