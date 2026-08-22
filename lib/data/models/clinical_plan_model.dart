import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

enum PlanType {
  initialManagement,
  consultantPlan,
  wardRoundPlan,
  icuPlan,
  postOpPlan,
  dischargePlan,
  followUpPlan,
  custom;

  String get displayName {
    switch (this) {
      case PlanType.initialManagement:
        return 'Initial Management Plan';
      case PlanType.consultantPlan:
        return 'Consultant Plan';
      case PlanType.wardRoundPlan:
        return 'Ward Round Plan';
      case PlanType.icuPlan:
        return 'ICU Plan';
      case PlanType.postOpPlan:
        return 'Post-operative Plan';
      case PlanType.dischargePlan:
        return 'Discharge Plan';
      case PlanType.followUpPlan:
        return 'Follow-up Plan';
      case PlanType.custom:
        return 'Clinical Management Plan';
    }
  }

  IconData get icon {
    switch (this) {
      case PlanType.initialManagement:
        return LucideIcons.fileText;
      case PlanType.consultantPlan:
        return LucideIcons.userCheck;
      case PlanType.wardRoundPlan:
        return LucideIcons.footprints;
      case PlanType.icuPlan:
        return LucideIcons.heartPulse;
      case PlanType.postOpPlan:
        return LucideIcons.scissors;
      case PlanType.dischargePlan:
        return LucideIcons.logOut;
      case PlanType.followUpPlan:
        return LucideIcons.calendarCheck;
      case PlanType.custom:
        return LucideIcons.clipboardList;
    }
  }

  Color get color {
    switch (this) {
      case PlanType.initialManagement:
        return const Color(0xFF2563EB); // Blue
      case PlanType.consultantPlan:
        return const Color(0xFF7C3AED); // Purple
      case PlanType.wardRoundPlan:
        return const Color(0xFF059669); // Emerald
      case PlanType.icuPlan:
        return const Color(0xFFDC2626); // Red
      case PlanType.postOpPlan:
        return const Color(0xFFD97706); // Amber
      case PlanType.dischargePlan:
        return const Color(0xFF4F46E5); // Indigo
      case PlanType.followUpPlan:
        return const Color(0xFF0891B2); // Cyan
      case PlanType.custom:
        return const Color(0xFF64748B); // Slate
    }
  }

  static PlanType fromString(String? val) {
    if (val == null || val.isEmpty) return PlanType.initialManagement;
    final lower = val.toLowerCase();
    for (final t in PlanType.values) {
      if (t.name.toLowerCase() == lower || t.displayName.toLowerCase() == lower) {
        return t;
      }
    }
    return PlanType.initialManagement;
  }
}

enum PlanStatus {
  active,
  draft,
  completed,
  revised,
  cancelled;

  String get displayName {
    switch (this) {
      case PlanStatus.active:
        return 'Active';
      case PlanStatus.draft:
        return 'Draft';
      case PlanStatus.completed:
        return 'Completed';
      case PlanStatus.revised:
        return 'Revised';
      case PlanStatus.cancelled:
        return 'Cancelled';
    }
  }

  Color get color {
    switch (this) {
      case PlanStatus.active:
        return const Color(0xFF10B981);
      case PlanStatus.draft:
        return const Color(0xFFF59E0B);
      case PlanStatus.completed:
        return const Color(0xFF3B82F6);
      case PlanStatus.revised:
        return const Color(0xFF8B5CF6);
      case PlanStatus.cancelled:
        return const Color(0xFF64748B);
    }
  }

  static PlanStatus fromString(String? val) {
    if (val == null || val.isEmpty) return PlanStatus.active;
    final lower = val.toLowerCase();
    for (final s in PlanStatus.values) {
      if (s.name.toLowerCase() == lower || s.displayName.toLowerCase() == lower) {
        return s;
      }
    }
    return PlanStatus.active;
  }
}

class ClinicalPlan {
  final String id;
  final String patientId;
  final String encounterId;
  final String title;
  final PlanType planType;
  final String? summary;
  final String createdBy;
  final String? createdById;
  final String? authorRole;
  final DateTime createdAt;
  final DateTime updatedAt;
  final PlanStatus status;

  ClinicalPlan({
    required this.id,
    required this.patientId,
    required this.encounterId,
    required this.title,
    required this.planType,
    this.summary,
    required this.createdBy,
    this.createdById,
    this.authorRole,
    required this.createdAt,
    required this.updatedAt,
    this.status = PlanStatus.active,
  });

  ClinicalPlan copyWith({
    String? id,
    String? patientId,
    String? encounterId,
    String? title,
    PlanType? planType,
    String? summary,
    String? createdBy,
    String? createdById,
    String? authorRole,
    DateTime? createdAt,
    DateTime? updatedAt,
    PlanStatus? status,
  }) {
    return ClinicalPlan(
      id: id ?? this.id,
      patientId: patientId ?? this.patientId,
      encounterId: encounterId ?? this.encounterId,
      title: title ?? this.title,
      planType: planType ?? this.planType,
      summary: summary ?? this.summary,
      createdBy: createdBy ?? this.createdBy,
      createdById: createdById ?? this.createdById,
      authorRole: authorRole ?? this.authorRole,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      status: status ?? this.status,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'patientId': patientId,
      'encounterId': encounterId,
      'title': title,
      'planType': planType.name,
      'summary': summary,
      'createdBy': createdBy,
      'createdById': createdById,
      'authorRole': authorRole,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'status': status.name,
    };
  }

  factory ClinicalPlan.fromMap(Map<String, dynamic> map, {String? docId}) {
    return ClinicalPlan(
      id: docId ?? map['id'] ?? '',
      patientId: map['patientId'] ?? '',
      encounterId: map['encounterId'] ?? '',
      title: map['title'] ?? 'Clinical Management Plan',
      planType: PlanType.fromString(map['planType']),
      summary: map['summary'],
      createdBy: map['createdBy'] ?? 'Clinician',
      createdById: map['createdById'],
      authorRole: map['authorRole'],
      createdAt: map['createdAt'] != null
          ? DateTime.parse(map['createdAt'])
          : DateTime.now(),
      updatedAt: map['updatedAt'] != null
          ? DateTime.parse(map['updatedAt'])
          : DateTime.now(),
      status: PlanStatus.fromString(map['status']),
    );
  }
}
