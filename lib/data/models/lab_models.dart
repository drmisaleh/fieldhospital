import 'package:flutter/material.dart';

/// Where the lab test is processed.
enum LabProcessingType {
  inHouse('in_house', 'In-House'),
  sendOut('send_out', 'Send-Out (External Lab)'),
  pointOfCare('point_of_care', 'Point of Care');

  final String dbValue;
  final String label;

  const LabProcessingType(this.dbValue, this.label);

  bool get isSendOut => this == LabProcessingType.sendOut;
  bool get isInHouse => this == LabProcessingType.inHouse;
  bool get isPointOfCare => this == LabProcessingType.pointOfCare;

  static LabProcessingType fromDb(String? value) {
    if (value == null) return LabProcessingType.inHouse;
    for (final t in LabProcessingType.values) {
      if (t.dbValue == value || t.name == value) return t;
    }
    return LabProcessingType.inHouse;
  }
}

/// Clinical flags for laboratory results.
enum LabResultFlag {
  normal('normal', 'Normal', Color(0xFF10B981)),
  low('low', 'Low', Color(0xFF3B82F6)),
  high('high', 'High', Color(0xFFF59E0B)),
  criticalLow('critical_low', 'Critical Low', Color(0xFFEF4444)),
  criticalHigh('critical_high', 'Critical High', Color(0xFFDC2626)),
  abnormal('abnormal', 'Abnormal', Color(0xFFF97316));

  final String dbValue;
  final String label;
  final Color color;

  const LabResultFlag(this.dbValue, this.label, this.color);

  bool get isCritical =>
      this == LabResultFlag.criticalLow || this == LabResultFlag.criticalHigh;
  bool get isAbnormal => this != LabResultFlag.normal;

  static LabResultFlag fromDb(String? value) {
    if (value == null) return LabResultFlag.normal;
    for (final f in LabResultFlag.values) {
      if (f.dbValue == value || f.name == value) return f;
    }
    return LabResultFlag.normal;
  }
}

/// Specification of an individual measurable parameter/analyte within a lab test or panel.
class LabTestComponent {
  final String id;
  final String labTestId;
  final String code;
  final String name;
  final String? unit;
  final double? refRangeLow;
  final double? refRangeHigh;
  final String? refRangeText;
  final double? refMaleLow;
  final double? refMaleHigh;
  final double? refFemaleLow;
  final double? refFemaleHigh;
  final double? criticalLow;
  final double? criticalHigh;
  final String resultType;
  final List<String> options;
  final int decimalPlaces;
  final int sortOrder;
  final bool isRequired;

  const LabTestComponent({
    required this.id,
    required this.labTestId,
    required this.code,
    required this.name,
    this.unit,
    this.refRangeLow,
    this.refRangeHigh,
    this.refRangeText,
    this.refMaleLow,
    this.refMaleHigh,
    this.refFemaleLow,
    this.refFemaleHigh,
    this.criticalLow,
    this.criticalHigh,
    this.resultType = 'numeric',
    this.options = const [],
    this.decimalPlaces = 1,
    this.sortOrder = 0,
    this.isRequired = true,
  });

  /// Evaluates an entered numeric value against the component's reference ranges and panic thresholds.
  LabResultFlag evaluateFlag(num? val, {String? gender}) {
    if (val == null) return LabResultFlag.normal;
    final d = val.toDouble();

    // Check critical panic limits first
    if (criticalLow != null && d <= criticalLow!) {
      return LabResultFlag.criticalLow;
    }
    if (criticalHigh != null && d >= criticalHigh!) {
      return LabResultFlag.criticalHigh;
    }

    // Gender-stratified range if available
    final g = gender?.toLowerCase();
    if (g == 'male' && refMaleLow != null && refMaleHigh != null) {
      if (d < refMaleLow!) return LabResultFlag.low;
      if (d > refMaleHigh!) return LabResultFlag.high;
      return LabResultFlag.normal;
    } else if (g == 'female' && refFemaleLow != null && refFemaleHigh != null) {
      if (d < refFemaleLow!) return LabResultFlag.low;
      if (d > refFemaleHigh!) return LabResultFlag.high;
      return LabResultFlag.normal;
    }

    // Standard reference range
    if (refRangeLow != null && d < refRangeLow!) return LabResultFlag.low;
    if (refRangeHigh != null && d > refRangeHigh!) return LabResultFlag.high;

    return LabResultFlag.normal;
  }

  String get displayRefRange {
    if (refRangeText != null && refRangeText!.isNotEmpty) {
      return refRangeText!;
    }
    if (refRangeLow != null && refRangeHigh != null) {
      final u = unit != null ? ' $unit' : '';
      return '$refRangeLow - $refRangeHigh$u';
    }
    if (refRangeLow != null) return '≥ $refRangeLow ${unit ?? ""}';
    if (refRangeHigh != null) return '≤ $refRangeHigh ${unit ?? ""}';
    return 'N/A';
  }

  factory LabTestComponent.fromMap(Map<String, dynamic> map) {
    return LabTestComponent(
      id: map['id']?.toString() ?? '',
      labTestId: map['lab_test_id']?.toString() ?? '',
      code: map['code']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      unit: map['unit']?.toString(),
      refRangeLow: (map['ref_range_low'] as num?)?.toDouble(),
      refRangeHigh: (map['ref_range_high'] as num?)?.toDouble(),
      refRangeText: map['ref_range_text']?.toString(),
      refMaleLow: (map['ref_male_low'] as num?)?.toDouble(),
      refMaleHigh: (map['ref_male_high'] as num?)?.toDouble(),
      refFemaleLow: (map['ref_female_low'] as num?)?.toDouble(),
      refFemaleHigh: (map['ref_female_high'] as num?)?.toDouble(),
      criticalLow: (map['critical_low'] as num?)?.toDouble(),
      criticalHigh: (map['critical_high'] as num?)?.toDouble(),
      resultType: map['result_type']?.toString() ?? 'numeric',
      options: (map['options'] as List?)?.map((e) => e.toString()).toList() ?? const [],
      decimalPlaces: (map['decimal_places'] as num?)?.toInt() ?? 1,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      isRequired: map['is_required'] != false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'lab_test_id': labTestId,
      'code': code,
      'name': name,
      'unit': unit,
      'ref_range_low': refRangeLow,
      'ref_range_high': refRangeHigh,
      'ref_range_text': refRangeText,
      'ref_male_low': refMaleLow,
      'ref_male_high': refMaleHigh,
      'ref_female_low': refFemaleLow,
      'ref_female_high': refFemaleHigh,
      'critical_low': criticalLow,
      'critical_high': criticalHigh,
      'result_type': resultType,
      'options': options,
      'decimal_places': decimalPlaces,
      'sort_order': sortOrder,
      'is_required': isRequired,
    };
  }
}

/// An orderable laboratory test or battery/panel.
class LabTest {
  final String id;
  final String code;
  final String name;
  final String category;
  final String? subcategory;
  final String specimenType;
  final bool isActive;
  final LabProcessingType processingLocation;
  final String? sendOutFacility;
  final int turnaroundHours;
  final bool isPanel;
  final int sortOrder;
  final String? instructions;
  final List<LabTestComponent> components;

  const LabTest({
    required this.id,
    required this.code,
    required this.name,
    required this.category,
    this.subcategory,
    this.specimenType = 'Blood (EDTA)',
    this.isActive = true,
    this.processingLocation = LabProcessingType.inHouse,
    this.sendOutFacility,
    this.turnaroundHours = 2,
    this.isPanel = false,
    this.sortOrder = 0,
    this.instructions,
    this.components = const [],
  });

  bool get isSendOut => processingLocation.isSendOut;

  factory LabTest.fromMap(
    Map<String, dynamic> map, {
    List<LabTestComponent>? components,
  }) {
    return LabTest(
      id: map['id']?.toString() ?? '',
      code: map['code']?.toString() ?? '',
      name: map['name']?.toString() ?? '',
      category: map['category']?.toString() ?? '',
      subcategory: map['subcategory']?.toString(),
      specimenType: map['specimen_type']?.toString() ?? 'Blood (EDTA)',
      isActive: map['is_active'] != false,
      processingLocation: LabProcessingType.fromDb(map['processing_location']?.toString()),
      sendOutFacility: map['send_out_facility']?.toString(),
      turnaroundHours: (map['turnaround_hours'] as num?)?.toInt() ?? 2,
      isPanel: map['is_panel'] == true,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      instructions: map['instructions']?.toString(),
      components: components ?? const [],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'code': code,
      'name': name,
      'category': category,
      'subcategory': subcategory,
      'specimen_type': specimenType,
      'is_active': isActive,
      'processing_location': processingLocation.dbValue,
      'send_out_facility': sendOutFacility,
      'turnaround_hours': turnaroundHours,
      'is_panel': isPanel,
      'sort_order': sortOrder,
      'instructions': instructions,
    };
  }

  LabTest copyWith({
    String? id,
    String? code,
    String? name,
    String? category,
    String? subcategory,
    String? specimenType,
    bool? isActive,
    LabProcessingType? processingLocation,
    String? sendOutFacility,
    int? turnaroundHours,
    bool? isPanel,
    int? sortOrder,
    String? instructions,
    List<LabTestComponent>? components,
  }) {
    return LabTest(
      id: id ?? this.id,
      code: code ?? this.code,
      name: name ?? this.name,
      category: category ?? this.category,
      subcategory: subcategory ?? this.subcategory,
      specimenType: specimenType ?? this.specimenType,
      isActive: isActive ?? this.isActive,
      processingLocation: processingLocation ?? this.processingLocation,
      sendOutFacility: sendOutFacility ?? this.sendOutFacility,
      turnaroundHours: turnaroundHours ?? this.turnaroundHours,
      isPanel: isPanel ?? this.isPanel,
      sortOrder: sortOrder ?? this.sortOrder,
      instructions: instructions ?? this.instructions,
      components: components ?? this.components,
    );
  }
}

/// An atomic measured patient laboratory observation/result.
class LabResult {
  final String id;
  final String actionId;
  final String patientId;
  final String encounterId;
  final String? componentId;
  final String componentCode;
  final String componentName;
  final String? unit;
  final double? numericValue;
  final String textValue;
  final double? refRangeLow;
  final double? refRangeHigh;
  final String? refRangeText;
  final LabResultFlag flag;
  final String? technicianNotes;
  final String status;
  final String? reportedBy;
  final DateTime reportedAt;
  final DateTime createdAt;

  const LabResult({
    required this.id,
    required this.actionId,
    required this.patientId,
    required this.encounterId,
    this.componentId,
    required this.componentCode,
    required this.componentName,
    this.unit,
    this.numericValue,
    required this.textValue,
    this.refRangeLow,
    this.refRangeHigh,
    this.refRangeText,
    this.flag = LabResultFlag.normal,
    this.technicianNotes,
    this.status = 'final',
    this.reportedBy,
    required this.reportedAt,
    required this.createdAt,
  });

  bool get isAbnormal => flag.isAbnormal;
  bool get isCritical => flag.isCritical;

  factory LabResult.fromMap(Map<String, dynamic> map) {
    return LabResult(
      id: map['id']?.toString() ?? '',
      actionId: map['action_id']?.toString() ?? '',
      patientId: map['patient_id']?.toString() ?? '',
      encounterId: map['encounter_id']?.toString() ?? '',
      componentId: map['component_id']?.toString(),
      componentCode: map['component_code']?.toString() ?? '',
      componentName: map['component_name']?.toString() ?? '',
      unit: map['unit']?.toString(),
      numericValue: (map['numeric_value'] as num?)?.toDouble(),
      textValue: map['text_value']?.toString() ?? '',
      refRangeLow: (map['ref_range_low'] as num?)?.toDouble(),
      refRangeHigh: (map['ref_range_high'] as num?)?.toDouble(),
      refRangeText: map['ref_range_text']?.toString(),
      flag: LabResultFlag.fromDb(map['flag']?.toString()),
      technicianNotes: map['technician_notes']?.toString(),
      status: map['status']?.toString() ?? 'final',
      reportedBy: map['reported_by']?.toString(),
      reportedAt: DateTime.tryParse(map['reported_at']?.toString() ?? '') ?? DateTime.now(),
      createdAt: DateTime.tryParse(map['created_at']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'action_id': actionId,
      'patient_id': patientId,
      'encounter_id': encounterId,
      'component_id': componentId,
      'component_code': componentCode,
      'component_name': componentName,
      'unit': unit,
      'numeric_value': numericValue,
      'text_value': textValue,
      'ref_range_low': refRangeLow,
      'ref_range_high': refRangeHigh,
      'ref_range_text': refRangeText,
      'flag': flag.dbValue,
      'technician_notes': technicianNotes,
      'status': status,
      'reported_by': reportedBy,
      'reported_at': reportedAt.toUtc().toIso8601String(),
      'created_at': createdAt.toUtc().toIso8601String(),
    };
  }
}
