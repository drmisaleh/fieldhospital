import 'clinical_service.dart';

class TriageEvent {
  final String id;
  final String encounterId;
  final String patientId;
  final String? mciIncidentId;
  final ErTriageLevel level;
  final ErTriageLevel? previousLevel;
  final String? reason;
  final DateTime recordedAt;
  final String? recordedById;
  final String recordedBy;

  const TriageEvent({
    required this.id,
    required this.encounterId,
    required this.patientId,
    this.mciIncidentId,
    required this.level,
    this.previousLevel,
    this.reason,
    required this.recordedAt,
    this.recordedById,
    required this.recordedBy,
  });

  factory TriageEvent.fromJson(Map<String, dynamic> json) {
    final rawRecordedAt = json['recorded_at'] ?? json['recordedAt'];
    final rawRecordedBy = json['recorded_by'] ?? json['recordedBy'];
    final rawRecordedById = json['recorded_by_id'] ?? json['recordedById'];
    final rawPreviousLevel = json['previous_level'] ?? json['previousLevel'];
    final rawEncounterId = json['encounter_id'] ?? json['encounterId'];
    final rawPatientId = json['patient_id'] ?? json['patientId'];
    final rawMciIncidentId = json['mci_incident_id'] ?? json['mciIncidentId'];

    DateTime parsedDate;
    if (rawRecordedAt is DateTime) {
      parsedDate = rawRecordedAt;
    } else if (rawRecordedAt is String && rawRecordedAt.isNotEmpty) {
      parsedDate = DateTime.tryParse(rawRecordedAt) ?? DateTime.now();
    } else {
      parsedDate = DateTime.now();
    }

    final authorStr = (rawRecordedBy as String?)?.trim();

    return TriageEvent(
      id: json['id'] as String? ?? '',
      encounterId: rawEncounterId as String? ?? '',
      patientId: rawPatientId as String? ?? '',
      mciIncidentId: rawMciIncidentId as String?,
      level: ErTriageLevel.fromString(json['level'] as String?) ??
          ErTriageLevel.nonUrgent,
      previousLevel:
          ErTriageLevel.fromString(rawPreviousLevel as String?),
      reason: json['reason'] as String?,
      recordedAt: parsedDate,
      recordedById: rawRecordedById as String?,
      recordedBy: (authorStr != null && authorStr.isNotEmpty) ? authorStr : 'Staff',
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'encounter_id': encounterId,
      'patient_id': patientId,
      'mci_incident_id': mciIncidentId,
      'level': level.name,
      'previous_level': previousLevel?.name,
      'reason': reason,
      'recorded_at': recordedAt.toIso8601String(),
      'recorded_by_id': recordedById,
      'recorded_by': recordedBy,
    };
  }
}
