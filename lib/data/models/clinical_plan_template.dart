import 'clinical_action_models.dart';
import 'clinical_module.dart';
import 'clinical_plan_model.dart';
import '../../app/utils/app_datetime_utils.dart';

/// Scope filter for listing clinical plan templates / order sets.
enum ClinicalPlanTemplateFilter {
  all,
  mine,
  shared,
  hospital,
}

/// A reusable clinical management plan template or order set.
///
/// Can be:
/// - A curated hospital standard (`isSystem == true`)
/// - A shared template published by a colleague (`shared == true`)
/// - A personal clinician template (`!isSystem && !shared`)
class ClinicalPlanTemplate {
  final String id;
  final String title;
  final String? description;
  final PlanType planType;
  final String category;
  final ClinicalModule? clinicalModule;
  final List<String> matchingDiagnoses;
  final List<Map<String, dynamic>> actions;
  final bool isSystem;
  final bool shared;
  final String? createdBy;
  final String? authorName;
  final DateTime createdAt;
  final DateTime updatedAt;

  const ClinicalPlanTemplate({
    required this.id,
    required this.title,
    this.description,
    this.planType = PlanType.initialManagement,
    this.category = 'General',
    this.clinicalModule,
    this.matchingDiagnoses = const [],
    this.actions = const [],
    this.isSystem = false,
    this.shared = false,
    this.createdBy,
    this.authorName,
    required this.createdAt,
    required this.updatedAt,
  });

  /// Instantiates concrete [ClinicalAction]s from this template's staged actions.
  List<ClinicalAction> instantiateActions({
    required String patientId,
    required String encounterId,
    required String planId,
    required String clinicianName,
    String? clinicianId,
  }) {
    final now = DateTime.now();
    final result = <ClinicalAction>[];

    for (final raw in actions) {
      final map = Map<String, dynamic>.from(raw);
      map['id'] = '';
      map['patientId'] = patientId;
      map['encounterId'] = encounterId;
      map['planId'] = planId;
      map['requestedBy'] = clinicianName;
      map['requestedById'] = clinicianId;
      map['createdAt'] = now.toIso8601String();
      map['updatedAt'] = now.toIso8601String();
      map['status'] = 'pending';

      try {
        final parsed = parseClinicalActionFromMap(map);
        result.add(parsed);
      } catch (_) {
        // Skip malformed individual template action gracefully
      }
    }

    return result;
  }

  factory ClinicalPlanTemplate.fromMap(
    Map<String, dynamic> map, {
    String? docId,
  }) {
    final id = docId ?? map['id']?.toString() ?? '';
    final title = map['title']?.toString() ?? '';
    final description = map['description']?.toString();
    final planType = PlanType.fromString(map['plan_type'] ?? map['planType']);
    final category = map['category']?.toString() ?? 'General';

    ClinicalModule? module;
    final modStr = (map['clinical_module'] ?? map['clinicalModule'])?.toString();
    if (modStr != null && modStr.isNotEmpty) {
      for (final m in ClinicalModule.values) {
        if (m.name.toLowerCase() == modStr.toLowerCase()) {
          module = m;
          break;
        }
      }
    }

    final rawDiag = map['matching_diagnoses'] ?? map['matchingDiagnoses'];
    final matchingDiagnoses = (rawDiag is List)
        ? rawDiag.map((e) => e.toString()).toList()
        : <String>[];

    final rawActions = map['actions'];
    final actions = <Map<String, dynamic>>[];
    if (rawActions is List) {
      for (final a in rawActions) {
        if (a is Map) {
          actions.add(Map<String, dynamic>.from(a));
        }
      }
    }

    final isSystem = map['is_system'] == true || map['isSystem'] == true;
    final shared = map['shared'] == true;
    final createdBy = (map['created_by'] ?? map['createdBy'])?.toString();
    final authorName = (map['author_name'] ?? map['authorName'])?.toString();

    final createdAt = AppDateTimeUtils.parseToLocal(map['created_at'] ?? map['createdAt']) ?? DateTime.now();
    final updatedAt = AppDateTimeUtils.parseToLocal(map['updated_at'] ?? map['updatedAt']) ?? createdAt;

    return ClinicalPlanTemplate(
      id: id,
      title: title,
      description: description,
      planType: planType,
      category: category,
      clinicalModule: module,
      matchingDiagnoses: matchingDiagnoses,
      actions: actions,
      isSystem: isSystem,
      shared: shared,
      createdBy: createdBy,
      authorName: authorName,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      if (id.isNotEmpty) 'id': id,
      'title': title,
      if (description != null) 'description': description,
      'plan_type': planType.name,
      'category': category,
      if (clinicalModule != null) 'clinical_module': clinicalModule!.name,
      'matching_diagnoses': matchingDiagnoses,
      'actions': actions,
      'is_system': isSystem,
      'shared': shared,
      if (createdBy != null) 'created_by': createdBy,
      if (authorName != null) 'author_name': authorName,
      'created_at': createdAt.toIso8601String(),
      'updated_at': updatedAt.toIso8601String(),
    };
  }

  ClinicalPlanTemplate copyWith({
    String? id,
    String? title,
    String? description,
    PlanType? planType,
    String? category,
    ClinicalModule? clinicalModule,
    List<String>? matchingDiagnoses,
    List<Map<String, dynamic>>? actions,
    bool? isSystem,
    bool? shared,
    String? createdBy,
    String? authorName,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return ClinicalPlanTemplate(
      id: id ?? this.id,
      title: title ?? this.title,
      description: description ?? this.description,
      planType: planType ?? this.planType,
      category: category ?? this.category,
      clinicalModule: clinicalModule ?? this.clinicalModule,
      matchingDiagnoses: matchingDiagnoses ?? this.matchingDiagnoses,
      actions: actions ?? this.actions,
      isSystem: isSystem ?? this.isSystem,
      shared: shared ?? this.shared,
      createdBy: createdBy ?? this.createdBy,
      authorName: authorName ?? this.authorName,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
